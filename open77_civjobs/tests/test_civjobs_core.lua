-- Standalone Lua 5.4 unit & integration tests for open77_civjobs Phase 0.
-- Run from open77_civjobs/ directory: lua tests/test_civjobs_core.lua

local function loadChunk(path)
    local chunk, err = loadfile(path)
    assert(chunk, ("failed to load %s: %s"):format(path, tostring(err)))
    chunk()
end

-- =========================================================================
-- Mock OPEN//77 Server Runtime
-- =========================================================================

local fakeUnix = 1760000000
local mockSqlCalls = {}
local fakeMs = 100000
local kvpStore = {}
local spawnedProps = {}
local nextPropId = 1
local spawnedVehicles = {}
local nextVehId = 1
local tempOutfits = {}
local runningResources = { open77_appearance = "running" }
local mockPositions = {}
local mockSqlReady = false
local spawnedNpcs = {}
local nextNpcId = 1
local npcEquipmentLog = {}

GetCurrentResourceName = function() return "open77_civjobs" end
GetResourceState = function(name) return runningResources[name] or "missing" end
RegisterCommand = function() end
AddEventHandler = function() end
SetTimeout = function() end

exports = setmetatable({}, {
    __call = function() end,
    __index = {
        open77_appearance = {
            setTemporaryOutfit = function(_, playerId, slots)
                if tempOutfits[playerId] and tempOutfits[playerId].owner ~= "open77_civjobs" then
                    return false, "owned_by_other_resource"
                end
                tempOutfits[playerId] = { owner = "open77_civjobs", slots = slots }
                return true
            end,
            clearTemporaryOutfit = function(_, playerId)
                tempOutfits[playerId] = nil
                return true
            end,
        },
    },
})

Open77 = {
    time = {
        unix = function() return fakeUnix end,
        monotonic = function() return fakeMs end,
    },
    kvp = {
        get = function(k) return kvpStore[k] end,
        set = function(k, v) kvpStore[k] = v; return true end,
        setIfAbsent = function(k, v)
            if kvpStore[k] ~= nil then return false end
            kvpStore[k] = v
            return true
        end,
        compareAndSet = function(k, expected, replacement)
            if kvpStore[k] ~= expected then return false end
            kvpStore[k] = replacement
            return true
        end,
        find = function(prefix)
            local out = {}
            for k, v in pairs(kvpStore) do
                if k:sub(1, #prefix) == prefix then
                    out[#out + 1] = { key = k, value = v }
                end
            end
            return out
        end,
        delete = function(k) kvpStore[k] = nil; return true end,
    },
    database = {
        isReady = function() return mockSqlReady end,
        ready = function(cb)
            if mockSqlReady and cb then cb() end
        end,
        update = function(sql, params, cb)
            mockSqlCalls[#mockSqlCalls + 1] = { op = "update", sql = sql, params = params }
            if cb then cb(1) end
            return 1
        end,
        query = function(sql, params, cb)
            mockSqlCalls[#mockSqlCalls + 1] = { op = "query", sql = sql, params = params }
            if cb then cb({}) end
            return {}
        end,
        single = function(sql, params, cb)
            mockSqlCalls[#mockSqlCalls + 1] = { op = "single", sql = sql, params = params }
            if cb then cb(nil) end
            return nil
        end,
    },
    players = {
        identifier = function(pid) return "open77:char_" .. tostring(pid) end,
        name = function(pid) return "Merc_" .. tostring(pid) end,
        position = function(pid) return mockPositions[pid] end,
    },
    props = {
        create = function(def)
            local id = tostring(nextPropId)
            nextPropId = nextPropId + 1
            spawnedProps[id] = def
            return id
        end,
        remove = function(id)
            local existed = spawnedProps[id] ~= nil
            spawnedProps[id] = nil
            return existed
        end,
    },
    vehicles = {
        create = function(def)
            local id = nextVehId
            nextVehId = nextVehId + 1
            spawnedVehicles[id] = def
            return id
        end,
        setPlate = function(id, plate)
            if spawnedVehicles[id] then
                spawnedVehicles[id].plate = plate
                return true
            end
            return false
        end,
        remove = function(id)
            spawnedVehicles[id] = nil
            return true
        end,
    },
    playerInteractions = {
        isReserved = function() return false end,
        request = function(a, b, kind, opts)
            return { id = "int_" .. tostring(a) .. "_" .. tostring(b), kind = kind, opts = opts }
        end,
        cancel = function() return true end,
    },
    net = {
        emitClient = function() end,
        on = function() end,
    },
    npcs = {
        damage = { invulnerable = 2 },
        create = function(def)
            local id = nextNpcId
            nextNpcId = nextNpcId + 1
            spawnedNpcs[id] = def
            return id
        end,
        remove = function(id)
            local existed = spawnedNpcs[id] ~= nil
            spawnedNpcs[id] = nil
            return existed
        end,
        setEquipment = function(id, eq)
            npcEquipmentLog[id] = eq
            return true
        end,
        tasks = {
            moveTo = function() return true end,
            traffic = function() return true end,
        },
    },
}

-- Load all shared, bridge, and server core modules in manifest order
loadChunk("shared/util.lua")
loadChunk("shared/config.lua")
loadChunk("shared/uniforms.lua")
loadChunk("shared/locations.lua")
loadChunk("shared/items_catalogue.lua")
loadChunk("server/bridges/persistence.lua")
loadChunk("server/bridges/jobs_identity.lua")
loadChunk("server/bridges/economy.lua")
loadChunk("server/bridges/inventory_needs.lua")
loadChunk("server/bridges/wardrobe.lua")
loadChunk("server/core/reputation.lua")
loadChunk("server/core/duty.lua")
loadChunk("server/core/stalls.lua")
loadChunk("server/core/supply_chain.lua")
loadChunk("server/core/fleet.lua")
loadChunk("server/core/dispatcher.lua")
loadChunk("server/core/npc_clientele.lua")
loadChunk("server/core/pos.lua")
loadChunk("server/core/minigames.lua")

CivJobs.Bridges.Persistence.init()
CivJobs.Core.Stalls.init()

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print(("[PASS] %s"):format(name))
end

-- =========================================================================
-- Phase 0 Test Cases
-- =========================================================================

test("Duty clock-in increments workEpoch, applies uniform, and AFK-gates paychecks", function()
    local ok, shift = CivJobs.Core.Duty.clockIn(1, "streetfood")
    assert(ok and shift.work_epoch == 1, "first clock-in should set workEpoch=1")
    assert(tempOutfits[1] and tempOutfits[1].slots.OuterChest == CivJobsUniforms.streetfood.OuterChest, "uniform applied")

    local startCash = CivJobs.Bridges.Economy.getBalance(1, "cash")
    fakeUnix = fakeUnix + 650
    local paidIdle = CivJobs.Core.Duty.processPaycheckTick(fakeUnix)
    assert(#paidIdle == 0, "idle player without verified activity must not receive paycheck")
    assert(CivJobs.Bridges.Economy.getBalance(1, "cash") == startCash, "cash unchanged while AFK")

    CivJobs.Core.Duty.recordActivity(1, "grill_cook")
    fakeUnix = fakeUnix + 650
    local paidActive = CivJobs.Core.Duty.processPaycheckTick(fakeUnix)
    assert(#paidActive == 1 and paidActive[1].amount > 0, "active player receives paycheck")
    assert(CivJobs.Bridges.Economy.getBalance(1, "cash") == startCash + paidActive[1].amount, "cash credited")

    -- Next window without new activity must not pay out again from prior window's action
    fakeUnix = fakeUnix + 650
    local paidNextIdle = CivJobs.Core.Duty.processPaycheckTick(fakeUnix)
    assert(#paidNextIdle == 0, "prior window activity cannot double-pay a subsequent AFK window")

    local okOut = CivJobs.Core.Duty.clockOut(1, "manual")
    assert(okOut, "clockOut succeeds")
    assert(CivJobs.Core.Duty.getWorkEpoch(1) == 2, "clockOut bumps workEpoch")
    assert(tempOutfits[1] == nil, "temporary outfit cleared on clockOut")
    assert(not CivJobs.Core.Duty.verifyEpoch(1, 1), "old epoch rejected after clockOut")
end)

test("Deployable tent enforces vendor zones, spacing, max 1/player, and preserves stock on pack", function()
    CivJobs.Core.Duty.clockIn(1, "stylist")
    local kabuki = CivJobsLocations.vendorZones[1].center

    local okOutside, errOutside = CivJobs.Core.Stalls.deployTent(1, "stylist", { x = 0, y = 0, z = 0 }, 0, "Bad Spot")
    assert(not okOutside and errOutside == "outside_vendor_zone", "reject outside vendor zone")

    local okDeploy, tent = CivJobs.Core.Stalls.deployTent(1, "stylist", { x = kabuki.x, y = kabuki.y, z = kabuki.z }, 45, "Neon Threads")
    assert(okDeploy and tent.is_deployed == 1, "deploy inside Kabuki plaza succeeds")
    assert(next(spawnedProps) ~= nil, "tent props spawned")

    local okDup, errDup = CivJobs.Core.Stalls.deployTent(1, "stylist", { x = kabuki.x + 12, y = kabuki.y, z = kabuki.z }, 0, "Second Tent")
    assert(not okDup and errDup == "tent_limit_reached", "enforce max 1 active tent per player")

    CivJobs.Core.Duty.clockIn(2, "streetfood")
    local okClose, errClose = CivJobs.Core.Stalls.deployTent(2, "streetfood", { x = kabuki.x + 2, y = kabuki.y, z = kabuki.z }, 0, "Too Close")
    assert(not okClose and errClose == "too_close_to_another_stall", "enforce minimum inter-tent spacing")

    -- Stock an item directly, pack tent, verify props removed and stock preserved across re-deploy
    CivJobs.Core.Stalls.addStock(tent.stall_id, "garment", "Items.Jacket_01_basic_01", 3, 320)
    local okPack = CivJobs.Core.Stalls.packTent(1, tent.stall_id, "manual")
    assert(okPack and next(spawnedProps) == nil, "packTent removes world props")

    local okRedeploy, tent2 = CivJobs.Core.Stalls.deployTent(1, "stylist", { x = kabuki.x + 1, y = kabuki.y, z = kabuki.z }, 90, "Neon Threads")
    assert(okRedeploy and tent2.stall_id == tent.stall_id, "redeploy reuses deterministic stall_id")
    local inv = CivJobs.Core.Stalls.getInventory(tent.stall_id)
    assert(#inv == 1 and inv[1].quantity == 3, "stall stock persists across pack/redeploy")
end)

test("End-to-end Supply Chain: Merchant order -> Retriever -> Courier -> Unpack -> Low-Pop Fallback", function()
    local tent = CivJobs.Core.Stalls.getPlayerActiveTent(1)
    assert(tent, "stylist tent active")
    local merchantCashBefore = CivJobs.Bridges.Economy.getBalance(1, "cash")

    local okOrd, order = CivJobs.Core.SupplyChain.createOrder(1, tent.stall_id, "stylist", {
        { itemType = "garment", itemId = "Items.Cap_01_basic_01", crates = 2 },
    })
    assert(okOrd and order.status == "ordered", "order created and escrowed")
    assert(CivJobs.Bridges.Economy.getBalance(1, "cash") == merchantCashBefore - (order.wholesale_cost + order.delivery_fee), "escrow debited")

    CivJobs.Core.Duty.clockIn(3, "retrieval")
    local okClaimRet = CivJobs.Core.SupplyChain.claimRetrieval(3, order.order_id)
    assert(okClaimRet, "retriever claimed order")
    local okCompRet, stagedOrder = CivJobs.Core.SupplyChain.completeRetrieval(3, order.order_id, "depot_watson_central", 1.0)
    assert(okCompRet and stagedOrder.status == "staged_at_depot", "order staged at depot")

    CivJobs.Core.Duty.clockIn(4, "delivery")
    local okClaimDel = CivJobs.Core.SupplyChain.claimDelivery(4, order.order_id)
    assert(okClaimDel, "courier claimed staged order")
    local okCompDel, deliveredOrder = CivJobs.Core.SupplyChain.completeDelivery(4, order.order_id, 1.0)
    assert(okCompDel and deliveredOrder.status == "delivered", "order delivered to tent drop mat")

    local okUnpack, unpackedOrder = CivJobs.Core.SupplyChain.unpackOrder(1, order.order_id)
    assert(okUnpack and unpackedOrder.status == "unpacked", "merchant unpacked crate")

    local inv = CivJobs.Core.Stalls.getInventory(tent.stall_id)
    local capFound = nil
    for _, r in ipairs(inv) do
        if r.item_record == "Items.Cap_01_basic_01" then capFound = r end
    end
    assert(capFound and capFound.quantity == 8, "2 crates x 4 units = 8 caps stocked")

    -- Low-pop fallback auto-stage timeout test
    local okOrd2, order2 = CivJobs.Core.SupplyChain.createOrder(1, tent.stall_id, "stylist", {
        { itemType = "garment", itemId = "Items.TShirt_01_basic_01", crates = 1 },
    })
    assert(okOrd2)
    fakeUnix = fakeUnix + 350
    CivJobs.Core.SupplyChain.tick(fakeUnix)
    local promoted = CivJobs.Core.SupplyChain.getOrder(order2.order_id)
    assert(promoted.status == "staged_at_depot", "low-pop autoStageTimeoutSec promotes ordered -> staged_at_depot")

    local okSelf = CivJobs.Core.SupplyChain.selfPickupOrder(1, order2.order_id)
    assert(okSelf, "merchant self-pickup succeeds when staged")
end)

test("Social POS offer settles atomically and rejects stale workEpoch", function()
    local tent = CivJobs.Core.Stalls.getPlayerActiveTent(1)
    mockPositions[1] = { x = tent.pos_x, y = tent.pos_y, z = tent.pos_z }
    mockPositions[5] = { x = tent.pos_x + 1.5, y = tent.pos_y, z = tent.pos_z }

    local okOffer, offer = CivJobs.Core.POS.createOffer(1, 5, {
        jobId = "stylist",
        kind = "buy_outfit",
        label = "Neon Threads Fitting",
        stallId = tent.stall_id,
        items = { { itemType = "garment", itemRecord = "Items.Jacket_01_basic_01", qty = 1 } },
        subtotal = 320,
        tip = 30,
        opId = "pos_unique_1",
    })
    assert(okOffer and offer.status == "pending", "POS offer created")

    local buyerBefore = CivJobs.Bridges.Economy.getBalance(5, "cash")
    local sellerBefore = CivJobs.Bridges.Economy.getBalance(1, "cash")
    local okResp, settled = CivJobs.Core.POS.respondOffer(5, offer.offerId, true)
    assert(okResp and settled.status == "settled", "POS offer settled")
    assert(CivJobs.Bridges.Economy.getBalance(5, "cash") == buyerBefore - 350, "buyer debited subtotal + tip")
    assert(CivJobs.Bridges.Economy.getBalance(1, "cash") > sellerBefore, "seller credited net + tip")

    -- Stale workEpoch rejection
    local okOffer2, offer2 = CivJobs.Core.POS.createOffer(1, 5, {
        jobId = "stylist",
        label = "Stale Test",
        subtotal = 100,
        tip = 0,
    })
    assert(okOffer2)
    -- Simulate seller clock out without clearing offer manually to test epoch guard
    CivJobs.Bridges.JobsIdentity.bumpWorkEpoch(1)
    local okStale, staleErr = CivJobs.Core.POS.respondOffer(5, offer2.offerId, true)
    assert(not okStale and staleErr == "stale_job_epoch", "stale workEpoch rejected")
end)

test("Minigame challenge enforces timing bounds and one-shot anti-replay", function()
    CivJobs.Core.Duty.clockIn(6, "utility")
    local okCh, ch = CivJobs.Core.Minigames.issueChallenge(6, "circuit")
    assert(okCh and ch.token, "challenge issued")

    -- Too fast (< 3s)
    fakeMs = fakeMs + 500
    local okFast, errFast = CivJobs.Core.Minigames.verifyResult(6, ch.token, { score = 95, completed = true })
    assert(not okFast and errFast == "minigame_too_fast", "too fast submission rejected")

    -- Replay of consumed token
    local okReplay, errReplay = CivJobs.Core.Minigames.verifyResult(6, ch.token, { score = 95, completed = true })
    assert(not okReplay and errReplay == "invalid_or_replayed_token", "consumed token cannot be replayed")

    -- Valid 5s completion
    local okCh2, ch2 = CivJobs.Core.Minigames.issueChallenge(6, "circuit")
    assert(okCh2)
    fakeMs = fakeMs + 5000
    local okPass, res = CivJobs.Core.Minigames.verifyResult(6, ch2.token, { score = 92, completed = true })
    assert(okPass and res.tier == "masterwork" and res.bonusMultiplier == 1.25, "masterwork tier rewarded")
end)

test("Fleet spawn/return, 64-item catalogue pagination, and SQL bridge mode", function()
    local okFleet, lease = CivJobs.Core.Fleet.spawnFleetVehicle(6, "utility", 1)
    assert(okFleet and lease.plate:sub(1, 3) == "CIV", "fleet vehicle spawned with CIV plate")
    local okRet, retInfo = CivJobs.Core.Fleet.returnFleetVehicle(6, 1.0)
    assert(okRet and retInfo.refund == CivJobsConfig.fleet.depositAmount, "full deposit refunded")

    local page1 = CivJobsCatalogue.queryWholesale("all", {}, 1, 64)
    assert(#page1.items <= 64 and #page1.items > 0, "catalogue paginated within 64-item WebUI batch cap")

    -- Verify SQL persistence mode runs parameterized queries without error
    mockSqlReady = true
    CivJobs.Bridges.Persistence.setBackendForTest("sql")
    assert(CivJobs.Bridges.Persistence.isSqlReady(), "SQL backend active")
    CivJobs.Bridges.Persistence.getProfile("open77:sql_user")
    assert(#mockSqlCalls > 0, "SQL queries invoked")
    CivJobs.Bridges.Persistence.setBackendForTest("kvp")
end)

test("Uber-like reputation tiers, rating safeguards, reliability, and fleet tier gating", function()
    local repNew = CivJobs.Core.Reputation.getReputation(7, "cab")
    assert(repNew.tier == "new" and repNew.rating_avg == 5.0 and repNew.reliability_pct == 100, "fresh worker starts as New 5.00*")

    -- Self-rating must fail
    local okSelf, errSelf = CivJobs.Core.Reputation.recordRating(7, 7, "cab", 5, "self_op")
    assert(not okSelf and errSelf == "invalid_rating_parties", "self-rating rejected")

    -- Duplicate opId rejected & pair cooldown enforced
    local okR1, r1 = CivJobs.Core.Reputation.recordRating(8, 7, "cab", 5, "cab_op_1", "Smooth Ride")
    assert(okR1 and r1.rating_count == 1 and r1.rating_sum == 5, "first rating recorded")
    local okDup, errDup = CivJobs.Core.Reputation.recordRating(8, 7, "cab", 1, "cab_op_1")
    assert(not okDup and errDup == "already_rated", "duplicate rating opId rejected")
    local okPair, errPair = CivJobs.Core.Reputation.recordRating(8, 7, "cab", 5, "cab_op_2")
    assert(not okPair and errPair == "rating_pair_cooldown", "same rater/target inside cooldown rejected")

    -- Advance across 5 distinct raters -> promotes to Top Rated (1.15x) & unlocks tier 2 cab (Thrax)
    for idx = 1, 4 do
        local raterId = 100 + idx
        local okR = CivJobs.Core.Reputation.recordRating(raterId, 7, "cab", 5, "cab_op_top_" .. idx, "On Time")
        assert(okR)
    end
    local repTop = CivJobs.Core.Reputation.getReputation(7, "cab")
    assert(repTop.tier == "top_rated" and repTop.paycheck_mult == 1.15, "5x 5-star ratings promote to Top Rated")

    -- Premier tier requires >= 15 ratings (>= 4.80) and >= 92% reliability
    CivJobs.Core.Duty.clockIn(7, "cab")
    local okPremierDenied, errPrem = CivJobs.Core.Fleet.spawnFleetVehicle(7, "cab", 3)
    assert(not okPremierDenied and errPrem == "reputation_tier_required:premier", "Emperor Chauffeur locked until Premier")

    for idx = 5, 14 do
        local raterId = 100 + idx
        local okR = CivJobs.Core.Reputation.recordRating(raterId, 7, "cab", 5, "cab_op_prem_" .. idx)
        assert(okR)
    end
    local repPrem = CivJobs.Core.Reputation.getReputation(7, "cab")
    assert(repPrem.tier == "premier" and repPrem.paycheck_mult == 1.25, "15x 5-star ratings promote to Premier")
    local okPremFleet = CivJobs.Core.Fleet.spawnFleetVehicle(7, "cab", 3)
    assert(okPremFleet, "Premier tier unlocks Emperor Chauffeur")
    CivJobs.Core.Duty.clockOut(7, "test_done")

    -- Cancellations drop reliability %
    CivJobs.Core.Reputation.recordCompletion(9, "delivery")
    local _, repRel = CivJobs.Core.Reputation.recordCancellation(9, "delivery")
    assert(repRel.reliability_pct == 50, "1 completion + 1 cancellation yields 50% reliability")

    -- Low ratings (< 3.50 over >= 5 ratings) drop worker to Low Rated / probation (0.85x)
    for idx = 1, 5 do
        local okLow = CivJobs.Core.Reputation.recordRating(200 + idx, 9, "delivery", 2, "del_low_" .. idx)
        assert(okLow)
    end
    local repProb = CivJobs.Core.Reputation.getReputation(9, "delivery")
    assert(repProb.tier == "probation" and repProb.paycheck_mult == 0.85, "low average drops to probation")
    assert(not CivJobs.Core.Reputation.meetsTier(9, "delivery", "top_rated"), "probation cannot access top_rated fleet")
end)

test("Disconnect auto-pack preserves stock, and server/main.lua + client/* boot & teardown cleanly", function()
    -- Player 1 still has an active tent with stocked caps; simulate disconnect + timeout
    local tentBefore = CivJobs.Core.Stalls.getPlayerActiveTent(1)
    assert(tentBefore ~= nil, "player 1 has active tent before disconnect")
    CivJobs.Core.Duty.onPlayerDropped(1)
    fakeUnix = fakeUnix + (CivJobsConfig.stalls.disconnectAutoPackSec or 300) + 5
    CivJobs.Core.Stalls.tick(fakeUnix)
    assert(CivJobs.Core.Stalls.getPlayerActiveTent(1) == nil, "tent auto-packed after disconnect timeout")
    local invAfter = CivJobs.Core.Stalls.getInventory(tentBefore.stall_id)
    assert(#invAfter >= 2, "stall inventory preserved across disconnect auto-pack")

    -- Boot and shut down server/main.lua + verify registered exports
    local eventHandlers = {}
    local registeredExports = {}
    AddEventHandler = function(name, fn)
        eventHandlers[name] = eventHandlers[name] or {}
        table.insert(eventHandlers[name], fn)
    end
    exports = setmetatable(registeredExports, {
        __call = function(_, name, fn) registeredExports[name] = fn end,
    })

    loadChunk("server/main.lua")
    for _, fn in ipairs(eventHandlers["onResourceStart"] or {}) do fn("open77_civjobs") end
    assert(type(registeredExports.getPlayerShift) == "function", "getPlayerShift export registered")
    assert(type(registeredExports.getJobReputation) == "function", "getJobReputation export registered")
    assert(type(registeredExports.recordJobRating) == "function", "recordJobRating export registered")
    assert(type(registeredExports.getActiveNpcClient) == "function", "getActiveNpcClient export registered")
    assert(type(registeredExports.spawnNpcClientForWorker) == "function", "spawnNpcClientForWorker export registered")
    assert(type(registeredExports.createSupplyOrder) == "function", "createSupplyOrder export registered")
    assert(type(registeredExports.getStallInventory) == "function", "getStallInventory export registered")
    for _, fn in ipairs(eventHandlers["onResourceStop"] or {}) do fn("open77_civjobs") end

    -- Boot and shut down client scripts + verify WebUI focus ledger releases focus on stop
    local focusHeld = false
    local pageInbound = nil
    Open77.webui = {
        create = function()
            return {
                setFocus = function(_, cursor, kb) focusHeld = (cursor == true or kb == true); return true end,
                on = function(_, _, cb) pageInbound = cb end,
                send = function() end,
            }
        end,
    }
    Open77.input = {
        registerKeyMapping = function() return true end,
        unregisterKeyMapping = function() return true end,
    }

    loadChunk("client/core/notifications.lua")
    loadChunk("client/core/map_blips.lua")
    loadChunk("client/core/context.lua")
    loadChunk("client/core/tent_placement.lua")
    loadChunk("client/core/minigames.lua")
    loadChunk("client/main.lua")

    for _, fn in ipairs(eventHandlers["onClientResourceStart"] or {}) do fn("open77_civjobs") end
    assert(type(pageInbound) == "function", "client WebUI inbound handler attached")
    pageInbound({ type = "ready" })
    for _, fn in ipairs(eventHandlers["civjobs:world:openAgency"] or {}) do fn() end
    assert(focusHeld == true, "opening Job Agency acquires WebUI focus")
    pageInbound({ type = "close" })
    assert(focusHeld == false, "closing modal releases WebUI focus")

    -- Re-open and verify onClientResourceStop releases focus unconditionally
    for _, fn in ipairs(eventHandlers["civjobs:world:openAgency"] or {}) do fn() end
    assert(focusHeld == true)
    for _, fn in ipairs(eventHandlers["onClientResourceStop"] or {}) do fn("open77_civjobs") end
    assert(focusHeld == false, "onClientResourceStop releases WebUI focus ledger")
end)

test("NPC Clientele supports all 7 jobs, deducts merchant stock, equips stylist NPCs, and cleans up on clock-out", function()
    -- Ensure clean NPC slate
    for id in pairs(spawnedNpcs) do spawnedNpcs[id] = nil end
    local plaza = CivJobsLocations.vendorZones[2].center -- Japantown Promenade

    -- 1. Street Food Stand: requires deployed tent + stocked ingredient
    CivJobs.Core.Duty.clockIn(11, "streetfood")
    local okFoodNoTent, errFoodNoTent = CivJobs.Core.NpcClientele.spawnForWorker(11, { force = true })
    assert(not okFoodNoTent and errFoodNoTent == "deployed_tent_required", "streetfood NPC requires deployed tent")

    local okDeployFood, foodTent = CivJobs.Core.Stalls.deployTent(11, "streetfood", { x = plaza.x, y = plaza.y, z = plaza.z }, 0, "Noodle Bar")
    assert(okDeployFood)
    local okNoStock, errNoStock = CivJobs.Core.NpcClientele.spawnForWorker(11, { force = true })
    assert(not okNoStock and errNoStock == "stall_out_of_ingredients", "streetfood NPC requires stocked ingredients")

    CivJobs.Core.Stalls.addStock(foodTent.stall_id, "ingredient", "ing_ramen_pack", 2, 25)
    local okFoodNpc, foodClient = CivJobs.Core.NpcClientele.spawnForWorker(11, { force = true })
    assert(okFoodNpc and foodClient.npcId and spawnedNpcs[foodClient.npcId], "streetfood NPC spawned")

    local cashBeforeFood = CivJobs.Bridges.Economy.getBalance(11, "cash")
    local okServeFood, foodRes = CivJobs.Core.NpcClientele.serveClient(11, foodClient.clientId, { minigameTier = "masterwork" })
    assert(okServeFood and foodRes.tip == CivJobsConfig.npcClientele.perJob.streetfood.tipMax and CivJobs.Bridges.Economy.getBalance(11, "cash") == cashBeforeFood + foodRes.total, "food NPC served with full masterwork tip")
    assert(CivJobs.Core.Reputation.getReputation(11, "streetfood").rating_count == 0, "NPC clients must not affect star ratings")
    local foodInvAfter = CivJobs.Core.Stalls.getInventory(foodTent.stall_id)
    assert(foodInvAfter[1].quantity == 1, "serving streetfood NPC deducts 1 ingredient unit from pantry")
    CivJobs.Core.Duty.clockOut(11, "test_done")

    -- 2. Boutique & Stylist: picks stocked garment and equips it onto the NPC
    CivJobs.Core.Duty.clockIn(12, "stylist")
    local okDeploySty, styTent = CivJobs.Core.Stalls.deployTent(12, "stylist", { x = plaza.x + 12, y = plaza.y, z = plaza.z }, 0, "Chrome Couture")
    assert(okDeploySty)
    CivJobs.Core.Stalls.addStock(styTent.stall_id, "garment", "Items.Jacket_01_basic_01", 2, 320)
    local okStyNpc, styClient = CivJobs.Core.NpcClientele.spawnForWorker(12, { force = true })
    assert(okStyNpc and styClient.itemRecord == "Items.Jacket_01_basic_01", "stylist NPC requests stocked rack garment")
    local okServeSty, styRes = CivJobs.Core.NpcClientele.serveClient(12, styClient.clientId, { minigameTier = "fail" })
    assert(okServeSty and styRes.tip == 0, "failed minigame grants 0 NPC tip")
    assert(CivJobs.Core.Reputation.getReputation(12, "stylist").rating_count == 0, "stylist NPC must not affect star ratings")
    assert(npcEquipmentLog[styClient.npcId] and npcEquipmentLog[styClient.npcId].OuterChest == "Items.Jacket_01_basic_01", "purchased garment equipped on NPC")
    CivJobs.Core.Duty.clockOut(12, "test_done")

    -- 3. Remaining 5 jobs (retrieval, delivery, utility, cab, industrial) + idle auto-spawn & clock-out cleanup
    for idx, jobId in ipairs({ "retrieval", "delivery", "utility", "cab", "industrial" }) do
        local workerId = 20 + idx
        local okIn = CivJobs.Core.Duty.clockIn(workerId, jobId)
        assert(okIn, "clock in " .. jobId)

        -- Simulate worker waiting without live player customers -> NpcClientele.tick spawns NPC client automatically
        fakeUnix = fakeUnix + (CivJobsConfig.npcClientele.idleBeforeSpawnSec or 45) + 2
        CivJobs.Core.NpcClientele.tick(fakeUnix)
        local active = CivJobs.Core.NpcClientele.getActiveClient(workerId)
        assert(active and active.jobId == jobId and spawnedNpcs[active.npcId], "idle tick spawned NPC client for " .. jobId)

        local okSrv, srvRes = CivJobs.Core.NpcClientele.serveClient(workerId, active.clientId, { minigameTier = "standard" })
        assert(okSrv and srvRes.total > 0 and srvRes.tip > 0, "served NPC client with standard tip for " .. jobId)
        assert(CivJobs.Core.Reputation.getReputation(workerId, jobId).rating_count == 0, "NPC client must not alter rating_count for " .. jobId)

        -- Spawn a second NPC and verify clockOut cleans up NPC entity with zero leaks
        local okSecond, secondClient = CivJobs.Core.NpcClientele.spawnForWorker(workerId, { force = true })
        assert(okSecond and spawnedNpcs[secondClient.npcId], "second NPC spawned for " .. jobId)
        CivJobs.Core.Duty.clockOut(workerId, "test_done")
        assert(spawnedNpcs[secondClient.npcId] == nil, "clockOut despawned NPC entity cleanly for " .. jobId)
    end
end)

print(("All %d open77_civjobs Phase 0 tests passed!"):format(passed))
