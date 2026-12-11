-- Standalone Lua 5.4 Phase 4 Tests: rp_* & opx_infinity Adapters, Conflict Toggling, Disconnect Recovery & Walked Coordinates.
-- Run from open77_civjobs/ directory: lua tests/test_phase4_hardening_adapters.lua

local function loadChunk(path)
    local chunk, err = loadfile(path)
    assert(chunk, ("failed to load %s: %s"):format(path, tostring(err)))
    chunk()
end

local fakeUnix = 1760040000
local fakeMs = 950000
local kvpStore = {}
local runningResources = {}
local tempOutfits = {}
local rpLog = {}
local opxLog = {}
local rpEpochByPlayer = {}
local rpWalletCash = {}
local rpWalletBank = {}
local opxCash = {}
local spawnedProps = {}
local nextPropId = 1

GetCurrentResourceName = function() return "open77_civjobs" end
GetResourceState = function(name) return runningResources[name] or "missing" end
RegisterCommand = function() end
AddEventHandler = function() end
SetTimeout = function() end

local function getRpReqTable(req)
    assert(req == nil or type(req) == "table", "rp_jobs requirement MUST be nil or table (got " .. type(req) .. ")")
    return true
end

exports = setmetatable({}, {
    __call = function() end,
    __index = {
        open77_appearance = {
            setTemporaryOutfit = function(_, pid, owner, spec)
                if tempOutfits[pid] and tempOutfits[pid].owner ~= owner then
                    return false, "owned_by_other_resource"
                end
                tempOutfits[pid] = { owner = owner, spec = spec }
                return true
            end,
            clearTemporaryOutfit = function(_, pid)
                tempOutfits[pid] = nil
                return true
            end,
        },
        rp_economy = {
            walletRead = function(_, pid, kind)
                if kind == "bank" then return rpWalletBank[pid] or 5000 end
                return rpWalletCash[pid] or 2500
            end,
            getBalance = function(_, pid) return rpWalletCash[pid] or 2500 end,
            add = function(_, pid, amt, reason)
                rpWalletCash[pid] = (rpWalletCash[pid] or 2500) + amt
                rpLog[#rpLog + 1] = { op = "rp_economy.add", pid = pid, amt = amt, reason = reason }
                return true
            end,
            remove = function(_, pid, amt, reason)
                if (rpWalletCash[pid] or 2500) < amt then return false end
                rpWalletCash[pid] = (rpWalletCash[pid] or 2500) - amt
                rpLog[#rpLog + 1] = { op = "rp_economy.remove", pid = pid, amt = amt, reason = reason }
                return true
            end,
        },
        rp_bank = {
            getAccount = function(_, pid) return rpWalletBank[pid] or 5000 end,
            societyAdd = function(_, soc, amt, reason)
                rpLog[#rpLog + 1] = { op = "rp_bank.societyAdd", soc = soc, amt = amt, reason = reason }
                return true
            end,
        },
        rp_jobs = {
            eligible = function(_, pid, req)
                assert(type(req) == "table", "rp_jobs:eligible requires table")
                rpLog[#rpLog + 1] = { op = "rp_jobs.eligible", pid = pid, req = req }
                if req.job == "forbidden_role" then
                    return false, "missing_rp_job"
                end
                return true
            end,
            setDuty = function(_, pid, onDuty, req)
                getRpReqTable(req)
                rpLog[#rpLog + 1] = { op = "rp_jobs.setDuty", pid = pid, onDuty = onDuty, req = req }
                return true
            end,
            workEpoch = function(_, pid)
                return rpEpochByPlayer[pid] or 1
            end,
        },
        rp_inventory = {
            has = function() return true end,
            add = function(_, pid, item, qty)
                rpLog[#rpLog + 1] = { op = "rp_inventory.add", pid = pid, item = item, qty = qty }
                return true
            end,
            remove = function(_, pid, item, qty)
                rpLog[#rpLog + 1] = { op = "rp_inventory.remove", pid = pid, item = item, qty = qty }
                return true
            end,
        },
        rp_needs = {
            apply = function(_, pid, delta, label)
                assert(type(delta) == "table", "rp_needs:apply requires delta table")
                assert(type(label) == "string", "rp_needs:apply requires label string")
                rpLog[#rpLog + 1] = { op = "rp_needs.apply", pid = pid, delta = delta, label = label }
                return true
            end,
        },
        rp_identity = {
            fullName = function(_, pid) return "V. Mercer #" .. tostring(pid) end,
        },
        opx_infinity = {
            getCharacterKey = function(_, pid) return "opx:char_" .. tostring(pid) end,
            getRpName = function(_, pid) return "OPX_" .. tostring(pid) end,
            getBalance = function(_, pid) return opxCash[pid] or 3000 end,
            credit = function(_, pid, amt, reason)
                opxCash[pid] = (opxCash[pid] or 3000) + amt
                opxLog[#opxLog + 1] = { op = "opx.credit", pid = pid, amt = amt, reason = reason }
                return true
            end,
            debit = function(_, pid, amt, reason)
                opxCash[pid] = (opxCash[pid] or 3000) - amt
                opxLog[#opxLog + 1] = { op = "opx.debit", pid = pid, amt = amt, reason = reason }
                return true
            end,
            societyCredit = function(_, soc, amt)
                opxLog[#opxLog + 1] = { op = "opx.societyCredit", soc = soc, amt = amt }
                return true
            end,
            hasItem = function() return true end,
            giveItem = function(_, pid, item, qty)
                opxLog[#opxLog + 1] = { op = "opx.giveItem", pid = pid, item = item, qty = qty }
                return true
            end,
            takeItem = function() return true end,
            applyNeeds = function(_, pid, spec)
                opxLog[#opxLog + 1] = { op = "opx.applyNeeds", pid = pid, spec = spec }
                return true
            end,
            grantClothingItem = function(_, pid, slot, rec)
                opxLog[#opxLog + 1] = { op = "opx.grantClothingItem", pid = pid, slot = slot, rec = rec }
                return true
            end,
            setJobDuty = function(_, pid, jobId, onDuty)
                opxLog[#opxLog + 1] = { op = "opx.setJobDuty", pid = pid, jobId = jobId, onDuty = onDuty }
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
        position = function() return { x = -1191.30, y = 2006.88, z = 7.82 } end,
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
    clothing = {
        equip = function() return true end,
        set = function() return true end,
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
}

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
loadChunk("server/jobs/utility.lua")
loadChunk("server/jobs/cab.lua")
loadChunk("server/jobs/industrial.lua")
loadChunk("server/main.lua")

CivJobs.Bridges.Persistence.init()
CivJobs.Core.Stalls.init()

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print(("[PASS] %s"):format(name))
end

local function hasOp(list, opName)
    for _, e in ipairs(list) do
        if e.op == opName then return true end
    end
    return false
end

test("rp_* adapter mode: walletRead/bank, societyAdd, rp_jobs epoch sync, rp_needs 3-arg, and rp_identity", function()
    runningResources = {
        rp_economy = "running",
        rp_bank = "running",
        rp_jobs = "running",
        rp_inventory = "running",
        rp_needs = "running",
        rp_identity = "running",
        open77_appearance = "running",
    }
    rpLog = {}
    rpEpochByPlayer[80] = 3
    rpWalletCash[80] = 4200
    rpWalletBank[80] = 9100

    assert(CivJobs.Bridges.Economy.getMode() == "rp_pack")
    assert(CivJobs.Bridges.JobsIdentity.getMode() == "rp_pack")
    assert(CivJobs.Bridges.InventoryNeeds.getMode() == "rp_pack")
    assert(CivJobs.Bridges.Economy.getBalance(80, "cash") == 4200)
    assert(CivJobs.Bridges.Economy.getBalance(80, "bank") == 9100)

    -- Privacy check: self shows rp_identity fullName; third party remains masked
    assert(CivJobs.Bridges.JobsIdentity.getDisplayName(80, 80) == "V. Mercer #80")
    assert(CivJobs.Bridges.JobsIdentity.getDisplayName(80, 99) == "Citizen #80")

    -- Optional rpJobName requirement check
    CivJobsConfig.jobs.utility.rpJobName = "forbidden_role"
    local okBad, errBad = CivJobs.Bridges.JobsIdentity.isEligible(80, "utility")
    assert(not okBad and errBad == "missing_rp_job")
    CivJobsConfig.jobs.utility.rpJobName = nil

    assert(CivJobs.Core.Duty.clockIn(80, "streetfood"))
    local shift = CivJobs.Core.Duty.getShift(80)
    assert(hasOp(rpLog, "rp_jobs.setDuty"), "rp_jobs:setDuty called with valid requirement table/nil")
    assert(CivJobs.Core.Duty.verifyEpoch(80, shift.work_epoch) == true)

    -- External rp_jobs workEpoch change invalidates active shift epoch immediately
    rpEpochByPlayer[80] = 4
    local okEp, errEp = CivJobs.Core.Duty.verifyEpoch(80, shift.work_epoch)
    assert(not okEp and errEp == "stale_job_epoch", "external rp_jobs epoch bump detected")

    CivJobs.Bridges.Economy.credit(80, 150, "rp_test", "op_rp_1")
    CivJobs.Bridges.Economy.societyCredit("civjobs_hospitality", 25, "tax", "op_rp_soc_1")
    CivJobs.Bridges.InventoryNeeds.giveItem(80, "sf_skewer", 1)
    CivJobs.Bridges.InventoryNeeds.applyNeeds(80, { hunger = 35, thirst = 10, label = "Yakitori Skewer" })
    assert(hasOp(rpLog, "rp_economy.add"))
    assert(hasOp(rpLog, "rp_bank.societyAdd"))
    assert(hasOp(rpLog, "rp_inventory.add"))
    assert(hasOp(rpLog, "rp_needs.apply"))

    CivJobs.Core.Duty.clockOut(80, "test_done")
    runningResources = {}
end)

test("opx_infinity adapter mode routes economy, identity, inventory, needs, and wardrobe", function()
    runningResources = { opx_infinity = "running" }
    opxLog = {}
    opxCash[81] = 3500

    assert(CivJobs.Bridges.Economy.getMode() == "opx_infinity")
    assert(CivJobs.Bridges.JobsIdentity.getMode() == "opx_infinity")
    assert(CivJobs.Bridges.InventoryNeeds.getMode() == "opx_infinity")
    assert(CivJobs.Bridges.Wardrobe.getMode() == "opx_infinity")

    assert(CivJobs.Bridges.JobsIdentity.getCharacterKey(81) == "opx:char_81")
    assert(CivJobs.Bridges.Economy.getBalance(81, "cash") == 3500)
    assert(CivJobs.Core.Duty.clockIn(81, "stylist"))
    CivJobs.Bridges.Economy.credit(81, 200, "opx_test", "op_opx_1")
    CivJobs.Bridges.InventoryNeeds.giveItem(81, "tool_cutting_torch", 1)
    CivJobs.Bridges.InventoryNeeds.applyNeeds(81, { hunger = 20 })
    CivJobs.Bridges.Wardrobe.grantClothingItem(81, "OuterChest", "Items.Jacket_01_basic_01", 320, "opx:char_1")

    assert(hasOp(opxLog, "opx.setJobDuty"))
    assert(hasOp(opxLog, "opx.credit"))
    assert(hasOp(opxLog, "opx.giveItem"))
    assert(hasOp(opxLog, "opx.applyNeeds"))
    assert(hasOp(opxLog, "opx.grantClothingItem"))

    CivJobs.Core.Duty.clockOut(81, "test_done")
    runningResources = {}
end)

test("Conflict-free toggling: rp_streetfood, rp_delamain, and rp_salvage disable only overlapping tracks", function()
    runningResources = {
        rp_streetfood = "running",
        rp_delamain = "running",
        rp_salvage = "running",
    }

    local diag = CivJobs.getDiagnostics()
    assert(diag.version == "1.0.0")
    assert(diag.conflicts.streetfood == "rp_streetfood")
    assert(diag.conflicts.cab == "rp_delamain")
    assert(diag.conflicts.industrial == "rp_salvage")

    local okSf, errSf = CivJobs.Core.Duty.clockIn(82, "streetfood")
    local okCab, errCab = CivJobs.Core.Duty.clockIn(82, "cab")
    local okInd, errInd = CivJobs.Core.Duty.clockIn(82, "industrial")
    assert(not okSf and errSf == "conflict_resource_running:rp_streetfood")
    assert(not okCab and errCab == "conflict_resource_running:rp_delamain")
    assert(not okInd and errInd == "conflict_resource_running:rp_salvage")

    -- Non-overlapping tracks keep running normally
    assert(CivJobs.Core.Duty.clockIn(82, "stylist"))
    CivJobs.Core.Duty.clockOut(82, "test_done")
    runningResources = {}
end)

test("Disconnect & crash recovery cleans up non-duty customers, cab hails/rides, temporary outfits, and tents", function()
    runningResources = { open77_appearance = "running" }
    local stylistId, customerId = 83, 84
    local kabuki = CivJobsLocations.vendorZones[1].center

    assert(CivJobs.Core.Duty.clockIn(stylistId, "stylist"))
    local okTent, tent = CivJobs.Core.Stalls.deployTent(stylistId, "stylist", { x = kabuki.x, y = kabuki.y, z = kabuki.z }, 0, "Recovery Couture")
    assert(okTent and tent)
    CivJobs.Core.Stalls.addStock(tent.stall_id, "garment", "Items.Jacket_01_basic_01", 2, 320)

    local okInv, sess = CivJobs.Jobs.Stylist.startFittingInvite(stylistId, customerId)
    assert(okInv)
    assert(CivJobs.Jobs.Stylist.respondFittingInvite(customerId, sess.sessionId, true))
    assert(CivJobs.Jobs.Stylist.previewOutfit(stylistId, sess.sessionId, { OuterChest = "Items.Jacket_01_basic_01" }))
    assert(tempOutfits[customerId] ~= nil, "customer wearing temporary preview outfit")

    -- Non-duty customer disconnects mid-session -> temporary outfit & session cleaned automatically
    CivJobs.onPlayerLeft(customerId)
    assert(tempOutfits[customerId] == nil, "customer temporary outfit cleared on disconnect")
    assert(CivJobs.Jobs.Stylist.getActiveSession(stylistId) == nil, "stylist fitting session closed cleanly")
    CivJobs.Core.Duty.clockOut(stylistId, "test_done")

    -- Non-duty cab passenger disconnects with open hail and active ride
    local drvId, pax1, pax2 = 85, 86, 87
    assert(CivJobs.Core.Duty.clockIn(drvId, "cab"))
    assert(CivJobs.Jobs.Cab.setAvailable(drvId, true))
    local okH1, hail1 = CivJobs.Jobs.Cab.requestHail(pax1, { x = -1191, y = 2006, z = 7.8 }, { x = -398, y = 715, z = 115 }, "Japantown")
    local okH2, hail2 = CivJobs.Jobs.Cab.requestHail(pax2, { x = -1408, y = 960, z = 23.5 }, { x = -1440, y = 1035, z = 22.7 }, "Afterlife")
    assert(okH1 and okH2)
    assert(CivJobs.Jobs.Cab.acceptHail(drvId, hail1.hailId))

    CivJobs.onPlayerLeft(pax1)
    assert(CivJobs.Jobs.Cab.getActiveRide(drvId) == nil, "active ride cancelled when passenger disconnects")
    CivJobs.onPlayerLeft(pax2)
    assert(#CivJobs.Jobs.Cab.getOpenHails() == 0, "open hail purged when waiting passenger disconnects")
    CivJobs.Core.Duty.clockOut(drvId, "test_done")
    runningResources = {}
end)

test("Walked Night City Coordinate Pack integrity and fixed-stall spacing bounds", function()
    local stats = CivJobsLocations.getCoordinateStats()
    assert(stats.total >= 28 and stats.measured >= 25,
        ("expected >= 25 walked coordinates, got %d/%d"):format(stats.measured, stats.total))

    local zoneById = {}
    for _, z in ipairs(CivJobsLocations.vendorZones) do
        zoneById[z.id] = z
        assert(type(z.center.x) == "number" and type(z.center.y) == "number" and type(z.center.z) == "number")
    end

    local minSpacing = CivJobsConfig.stalls.minTentSpacingMeters or 8.0
    for _, fs in ipairs(CivJobsLocations.fixedStalls) do
        local zone = zoneById[fs.zoneId]
        assert(zone, "fixed stall references valid vendor zone")
        local d = CivJobsUtil.dist2D(fs.pos, zone.center)
        assert(d <= zone.radius, ("fixed stall %s inside zone radius"):format(fs.stallId))
        assert(d >= minSpacing, ("fixed stall %s clear of zone center for player tents"):format(fs.stallId))
    end
end)

print(("All %d open77_civjobs Phase 4 hardening tests passed!"):format(passed))
