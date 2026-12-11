-- Standalone Lua 5.4 Phase 1 Vertical-Slice Tests for open77_civjobs.
-- Run from open77_civjobs/ directory: lua tests/test_phase1_vertical_slice.lua

local function loadChunk(path)
    local chunk, err = loadfile(path)
    assert(chunk, ("failed to load %s: %s"):format(path, tostring(err)))
    chunk()
end

local fakeUnix = 1760010000
local fakeMs = 500000
local kvpStore = {}
local spawnedProps = {}
local nextPropId = 1
local spawnedNpcs = {}
local nextNpcId = 1
local spawnedEffects = {}
local nextEffectId = 1
local tempOutfits = {}
local equippedItems = {}
local appliedOutfitSets = {}
local heldItemCalls = {}
local appliedNeeds = {}
local mockPositions = {}
local runningResources = {
    open77_appearance = "running",
    rp_needs = "running",
}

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
        rp_needs = {
            apply = function(_, playerId, spec)
                appliedNeeds[playerId] = spec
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
    },
    database = {
        isReady = function() return false end,
        ready = function() end,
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
            spawnedProps[id] = nil
            return true
        end,
    },
    effects = {
        create = function(def)
            local id = tostring(nextEffectId)
            nextEffectId = nextEffectId + 1
            spawnedEffects[id] = def
            return id
        end,
        remove = function(id)
            spawnedEffects[id] = nil
            return true
        end,
    },
    heldItems = {
        hold = function(pid, record)
            heldItemCalls[#heldItemCalls + 1] = { playerId = pid, record = record }
            return true
        end,
    },
    clothing = {
        equip = function(pid, record)
            equippedItems[pid] = equippedItems[pid] or {}
            table.insert(equippedItems[pid], record)
            return true
        end,
        set = function(pid, slots)
            appliedOutfitSets[pid] = slots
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
    npcs = {
        damage = { invulnerable = 2 },
        create = function(def)
            local id = nextNpcId
            nextNpcId = nextNpcId + 1
            spawnedNpcs[id] = def
            return id
        end,
        remove = function(id)
            spawnedNpcs[id] = nil
            return true
        end,
        setEquipment = function() return true end,
        tasks = {
            moveTo = function() return true end,
            traffic = function() return true end,
        },
    },
    net = {
        emitClient = function() end,
        on = function() end,
    },
}

-- Load shared, bridges, core, and Phase 1 job tracks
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
loadChunk("server/jobs/streetfood.lua")
loadChunk("server/jobs/stylist.lua")
loadChunk("server/jobs/retrieval.lua")
loadChunk("server/jobs/delivery.lua")

CivJobs.Bridges.Persistence.init()
CivJobs.Core.Stalls.init()

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print(("[PASS] %s"):format(name))
end

test("Full Vertical Slice: Boutique Order -> Retriever -> Courier -> Unpack -> Live Try-On -> Wardrobe Commit", function()
    local kabuki = CivJobsLocations.vendorZones[1].center
    local stylistId, retrieverId, courierId, customerId = 10, 11, 12, 13

    -- 1. Stylist deploys tent and orders wholesale garments
    CivJobs.Core.Duty.clockIn(stylistId, "stylist")
    local okTent, tent = CivJobs.Core.Stalls.deployTent(stylistId, "stylist", { x = kabuki.x, y = kabuki.y, z = kabuki.z }, 0, "Kabuki Threads")
    assert(okTent and tent.is_deployed == 1)

    local okOrd, ord = CivJobs.Core.SupplyChain.createOrder(stylistId, tent.stall_id, "stylist", {
        { itemType = "garment", itemId = "Items.Jacket_01_basic_01", crates = 1 },
        { itemType = "garment", itemId = "Items.Pants_01_basic_01", crates = 1 },
    })
    assert(okOrd and ord.status == "ordered")

    -- 2. Goods Retriever claims order, passes Cargo minigame, stages at depot
    CivJobs.Core.Duty.clockIn(retrieverId, "retrieval")
    local manifests = CivJobs.Jobs.Retrieval.getAvailableManifests()
    assert(#manifests >= 1 and manifests[1].orderId == ord.order_id, "merchant order prioritized in retrieval manifests")
    local okRun, run = CivJobs.Jobs.Retrieval.startRun(retrieverId, ord.order_id)
    assert(okRun)
    local okLoad, chLoad = CivJobs.Jobs.Retrieval.beginLoadCargo(retrieverId, run.runId)
    assert(okLoad)
    fakeMs = fakeMs + 5000
    local okFinLoad = CivJobs.Jobs.Retrieval.finishLoadCargo(retrieverId, run.runId, { token = chLoad.token, score = 92, completed = true })
    assert(okFinLoad)
    local okRetComp = CivJobs.Jobs.Retrieval.completeRun(retrieverId, run.runId, "depot_watson_central")
    assert(okRetComp and CivJobs.Core.SupplyChain.getOrder(ord.order_id).status == "staged_at_depot")

    -- 3. Last-Mile Courier claims staged order, passes Hand-Off minigame, delivers to tent mat (+express bonus)
    CivJobs.Core.Duty.clockIn(courierId, "delivery")
    local courierBefore = CivJobs.Bridges.Economy.getBalance(courierId, "cash")
    local okDel, del = CivJobs.Jobs.Delivery.startDelivery(courierId, ord.order_id)
    assert(okDel)
    local okHo, chHo = CivJobs.Jobs.Delivery.beginHandOff(courierId, del.deliveryId)
    assert(okHo)
    fakeMs = fakeMs + 4500
    assert(CivJobs.Jobs.Delivery.finishHandOff(courierId, del.deliveryId, { token = chHo.token, score = 85, completed = true }))
    local okDelComp, delRes = CivJobs.Jobs.Delivery.completeDelivery(courierId, del.deliveryId, { faceToFace = true })
    assert(okDelComp and delRes.expressBonus == 25)
    assert(CivJobs.Bridges.Economy.getBalance(courierId, "cash") > courierBefore + 25)

    -- 4. Merchant unpacks crate into live rack
    assert(CivJobs.Core.SupplyChain.unpackOrder(stylistId, ord.order_id))

    -- 5. Single-owner temporary outfit check: customer wearing shift uniform is blocked until clocking out
    mockPositions[stylistId] = { x = kabuki.x, y = kabuki.y, z = kabuki.z }
    mockPositions[customerId] = { x = kabuki.x + 1.5, y = kabuki.y, z = kabuki.z }
    CivJobs.Core.Duty.clockIn(customerId, "cab")
    local okBlocked, errBlocked = CivJobs.Jobs.Stylist.startFittingInvite(stylistId, customerId)
    assert(not okBlocked and errBlocked == "customer_wearing_shift_uniform", "blocks try-on while customer wears shift uniform")
    CivJobs.Core.Duty.clockOut(customerId, "for_fitting")

    -- 6. Customer accepts fitting invite, views 64-item stocked Lookbook, tries outfit live, tailors, and buys via POS
    local okInv, session = CivJobs.Jobs.Stylist.startFittingInvite(stylistId, customerId)
    assert(okInv)
    assert(CivJobs.Jobs.Stylist.respondFittingInvite(customerId, session.sessionId, true))

    local okLb, lbPage = CivJobs.Jobs.Stylist.getLookbookPage(stylistId, session.sessionId, {}, 1, 64)
    assert(okLb and #lbPage.items == 2, "lookbook shows only stocked boutique rack garments")

    local okPrev = CivJobs.Jobs.Stylist.previewOutfit(stylistId, session.sessionId, {
        OuterChest = "Items.Jacket_01_basic_01",
        Legs = "Items.Pants_01_basic_01",
    })
    assert(okPrev and tempOutfits[customerId] and tempOutfits[customerId].slots.OuterChest == "Items.Jacket_01_basic_01", "live temporary outfit projected")

    local okTailor, chTailor = CivJobs.Jobs.Stylist.startTailoring(stylistId, session.sessionId)
    assert(okTailor)
    fakeMs = fakeMs + 5000
    local okFinTailor, tRes = CivJobs.Jobs.Stylist.finishTailoring(stylistId, session.sessionId, { token = chTailor.token, score = 95, completed = true })
    assert(okFinTailor and tRes.customTailored == true)

    local okOffer, offer = CivJobs.Jobs.Stylist.submitPurchaseOffer(stylistId, session.sessionId, 0.15, 25)
    assert(okOffer)
    local okPay = CivJobs.Core.POS.respondOffer(customerId, offer.offerId, true)
    assert(okPay, "POS purchase settled")

    -- Temporary outfit cleared and permanent wardrobe committed with snake_case keys
    assert(tempOutfits[customerId] == nil, "temporary outfit cleared after purchase")
    assert(appliedOutfitSets[customerId] and appliedOutfitSets[customerId].outer_chest == "Items.Jacket_01_basic_01", "snake_case clothing.set applied")
    assert(#CivJobs.Bridges.Wardrobe.listOwnedClothing(customerId) == 2, "wardrobe purchases persisted")
end)

test("Stylist fitting decline cleanly restores original outfit without charging or deducting stock", function()
    local kabuki = CivJobsLocations.vendorZones[1].center
    local stylistId, customerId = 10, 14
    mockPositions[customerId] = { x = kabuki.x + 1.0, y = kabuki.y, z = kabuki.z }

    local okInv, session = CivJobs.Jobs.Stylist.startFittingInvite(stylistId, customerId)
    assert(okInv)
    assert(CivJobs.Jobs.Stylist.respondFittingInvite(customerId, session.sessionId, true))
    assert(CivJobs.Jobs.Stylist.previewOutfit(stylistId, session.sessionId, { OuterChest = "Items.Jacket_01_basic_01" }))
    assert(tempOutfits[customerId] ~= nil)

    local okOffer, offer = CivJobs.Jobs.Stylist.submitPurchaseOffer(stylistId, session.sessionId, 0.10, 0)
    assert(okOffer)
    local custBefore = CivJobs.Bridges.Economy.getBalance(customerId, "cash")
    assert(CivJobs.Core.POS.respondOffer(customerId, offer.offerId, false))
    assert(tempOutfits[customerId] == nil, "temporary outfit restored on decline")
    assert(CivJobs.Bridges.Economy.getBalance(customerId, "cash") == custBefore, "customer not charged on decline")
end)

test("Street Food Stand: grill VFX, Masterchef Pass Tray, POS serve with needs/heldItem, NPC serve without double-consume, and catering", function()
    local japantown = CivJobsLocations.vendorZones[2].center
    local cookId, dinerId = 20, 21
    mockPositions[cookId] = { x = japantown.x, y = japantown.y, z = japantown.z }
    mockPositions[dinerId] = { x = japantown.x + 1.5, y = japantown.y, z = japantown.z }

    CivJobs.Core.Duty.clockIn(cookId, "streetfood")
    local okTent, tent = CivJobs.Core.Stalls.deployTent(cookId, "streetfood", { x = japantown.x, y = japantown.y, z = japantown.z }, 0, "Japantown Ramen")
    assert(okTent)
    CivJobs.Core.Stalls.addStock(tent.stall_id, "ingredient", "ing_ramen_pack", 5, 25)

    -- Cook dish #1 -> Masterchef Pass Tray -> Player POS serve
    local okCook, cookInfo = CivJobs.Jobs.StreetFood.startCooking(cookId, "dish_kabuki_ramen")
    assert(okCook and next(spawnedEffects) ~= nil, "grill VFX spawned while cooking")
    fakeMs = fakeMs + 5000
    local okFin, trayEntry = CivJobs.Jobs.StreetFood.finishCooking(cookId, cookInfo.challenge.token, { score = 95, completed = true })
    assert(okFin and trayEntry.qualityLabel == "Masterchef" and next(spawnedEffects) == nil, "grill VFX removed and dish placed on pass tray")

    local okServe, offer = CivJobs.Jobs.StreetFood.serveDishToPlayer(cookId, dinerId, trayEntry.trayEntryId, 15)
    assert(okServe)
    assert(CivJobs.Core.POS.respondOffer(dinerId, offer.offerId, true))
    assert(appliedNeeds[dinerId] and appliedNeeds[dinerId].hunger > 35, "Masterchef hunger buff applied via rp_needs")
    assert(#heldItemCalls == 1 and heldItemCalls[1].record == "Items.crowd_soda_can_a", "held item granted to diner")
    assert(#CivJobs.Jobs.StreetFood.getPassTray(tent.stall_id) == 0, "pass tray cleared on serve")

    -- Cook dish #2 -> Serve to NPC from Pass Tray without double-consuming pantry stock (5 -> 3 total after 2 cooks)
    local okCook2, cookInfo2 = CivJobs.Jobs.StreetFood.startCooking(cookId, "dish_kabuki_ramen")
    assert(okCook2)
    fakeMs = fakeMs + 4500
    local okFin2, trayEntry2 = CivJobs.Jobs.StreetFood.finishCooking(cookId, cookInfo2.challenge.token, { score = 80, completed = true })
    assert(okFin2)

    local okNpc, npcClient = CivJobs.Core.NpcClientele.spawnForWorker(cookId, { force = true })
    assert(okNpc)
    local okServeNpc, npcRes = CivJobs.Jobs.StreetFood.serveDishToNpc(cookId, trayEntry2.trayEntryId)
    assert(okServeNpc and npcRes.total > 0)
    assert(CivJobs.Core.Stalls.getInventory(tent.stall_id)[1].quantity == 3, "no double ingredient deduction when serving pass-tray dish to NPC")

    -- Corporate Catering solo fallback consumes 2 ingredients (3 -> 1)
    local okCater, caterRes = CivJobs.Jobs.StreetFood.boxCateringCrate(cookId, "dish_kabuki_ramen")
    assert(okCater and caterRes.payout > 0)
    assert(CivJobs.Core.Stalls.getInventory(tent.stall_id)[1].quantity == 1)
end)

test("Standing dock restock (Retrieval) and Megabuilding parcel-locker (Delivery) solo fallbacks", function()
    local retId, delId = 30, 31
    CivJobs.Core.Duty.clockIn(retId, "retrieval")
    local manifests = CivJobs.Jobs.Retrieval.getAvailableManifests()
    assert(#manifests >= 1 and manifests[1].kind == "standing_restock", "standing retrieval manifest always available")
    local okR, run = CivJobs.Jobs.Retrieval.startRun(retId, manifests[1].targetId)
    assert(okR)
    local okRL, chRL = CivJobs.Jobs.Retrieval.beginLoadCargo(retId, run.runId)
    assert(okRL)
    fakeMs = fakeMs + 4000
    assert(CivJobs.Jobs.Retrieval.finishLoadCargo(retId, run.runId, { token = chRL.token, score = 75, completed = true }))
    local okRC, rcRes = CivJobs.Jobs.Retrieval.completeRun(retId, run.runId)
    assert(okRC and rcRes.payout > 0)

    CivJobs.Core.Duty.clockIn(delId, "delivery")
    local dels = CivJobs.Jobs.Delivery.getAvailableDeliveries()
    assert(#dels >= 1 and dels[1].kind == "parcel_locker", "standing parcel-locker contract always available")
    local okD, del = CivJobs.Jobs.Delivery.startDelivery(delId, dels[1].targetId)
    assert(okD)
    local okDH, chDH = CivJobs.Jobs.Delivery.beginHandOff(delId, del.deliveryId)
    assert(okDH)
    fakeMs = fakeMs + 4000
    assert(CivJobs.Jobs.Delivery.finishHandOff(delId, del.deliveryId, { token = chDH.token, score = 80, completed = true }))
    local okDC, dcRes = CivJobs.Jobs.Delivery.completeDelivery(delId, del.deliveryId)
    assert(okDC and dcRes.payout > 0)
end)

print(("All %d open77_civjobs Phase 1 vertical-slice tests passed!"):format(passed))
