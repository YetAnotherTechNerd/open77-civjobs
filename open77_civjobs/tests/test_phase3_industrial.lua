-- Standalone Lua 5.4 Phase 3 Tests: Track 7 Industrial Operations (Sanitation, Salvage, Towing & Refuel).
-- Run from open77_civjobs/ directory: lua tests/test_phase3_industrial.lua

local function loadChunk(path)
    local chunk, err = loadfile(path)
    assert(chunk, ("failed to load %s: %s"):format(path, tostring(err)))
    chunk()
end

local fakeUnix = 1760030000
local fakeMs = 900000
local kvpStore = {}
local consumedContainers = {}
local refueledVehicles = {}
local transformedVehicles = {}
local removedVehicles = {}
local playedEffects = {}
local runningResources = {
    open77_containers = "running",
    open77_fuel = "running",
}

GetCurrentResourceName = function() return "open77_civjobs" end
GetResourceState = function(name) return runningResources[name] or "missing" end
RegisterCommand = function() end
AddEventHandler = function() end
SetTimeout = function() end

exports = setmetatable({}, {
    __call = function() end,
    __index = {
        open77_containers = {
            consume = function(_, containerId, amount, opts)
                consumedContainers[#consumedContainers + 1] = { id = containerId, amount = amount, opts = opts }
                return true
            end,
        },
        open77_fuel = {
            refuel = function(_, vehId, amount)
                refueledVehicles[#refueledVehicles + 1] = { vehId = vehId, amount = amount }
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
        position = function(pid) return { x = 440.0 + pid, y = -1815.0, z = 19.6 } end,
    },
    effects = {
        play = function(name, opts)
            playedEffects[#playedEffects + 1] = { name = name, opts = opts }
            return true
        end,
    },
    vehicles = {
        setTransform = function(vehId, pos, yaw)
            transformedVehicles[#transformedVehicles + 1] = { vehId = vehId, pos = pos, yaw = yaw }
            return true
        end,
        remove = function(vehId)
            removedVehicles[#removedVehicles + 1] = vehId
            return true
        end,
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
loadChunk("server/jobs/industrial.lua")

CivJobs.Bridges.Persistence.init()
CivJobs.Core.Stalls.init()

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print(("[PASS] %s"):format(name))
end

test("Sanitation Route: collect all stops with open77_containers, duplicate guard, and reclamation tip payout", function()
    local workerId = 60
    assert(CivJobs.Core.Duty.clockIn(workerId, "industrial"))

    local okStart, route = CivJobs.Jobs.Industrial.startSanitationRoute(workerId, "watson_waste_loop")
    assert(okStart and route.totalStops == 3)

    -- Collect stop 1 and confirm duplicate collection fails
    local firstStopId = route.stops[1].id
    local okCol1, col1 = CivJobs.Jobs.Industrial.collectDumpster(workerId, firstStopId)
    assert(okCol1 and col1.bags == 1)
    local okDup, errDup = CivJobs.Jobs.Industrial.collectDumpster(workerId, firstStopId)
    assert(not okDup and errDup == "dumpster_already_collected")

    -- Collect remaining 2 stops automatically
    assert(CivJobs.Jobs.Industrial.collectDumpster(workerId))
    local okCol3, col3 = CivJobs.Jobs.Industrial.collectDumpster(workerId)
    assert(okCol3 and col3.bags == 3)
    assert(#consumedContainers == 3, "open77_containers:consume called per dumpster stop")

    local cashBefore = CivJobs.Bridges.Economy.getBalance(workerId, "cash")
    local okTip, tipRes = CivJobs.Jobs.Industrial.tipAtReclamation(workerId)
    assert(okTip and tipRes.allCollected == true and tipRes.bags == 3)
    assert(tipRes.payout >= 3 * CivJobsConfig.industrial.dumpsterPayout + CivJobsConfig.industrial.routeCompletionBonus)
    assert(CivJobs.Bridges.Economy.getBalance(workerId, "cash") == cashBefore + tipRes.payout)
    assert(CivJobs.Jobs.Industrial.getActiveRoute(workerId) == nil, "route cleared after tipping")

    CivJobs.Core.Duty.clockOut(workerId, "test_done")
end)

test("Salvage Yard: torch_winch wear, fail spark retry, masterwork bonus, tick regrowth, tool repair, and co-op scrap sale", function()
    local w1, w2 = 61, 62
    assert(CivJobs.Core.Duty.clockIn(w1, "industrial"))

    local wrecks = CivJobs.Jobs.Industrial.getSalvageWrecks()
    assert(#wrecks >= 3, "salvage wrecks seeded")
    local targetWreck = wrecks[1]

    -- Fail torch cut: heavy durability wear (14), spark VFX, 0 scrap, wreck stays ready
    local okChFail, chFail = CivJobs.Jobs.Industrial.beginSalvageCut(w1, targetWreck.id, "tool_cutting_torch")
    assert(okChFail)
    fakeMs = fakeMs + 4000
    local okCutFail, errCutFail = CivJobs.Jobs.Industrial.finishSalvageCut(w1, targetWreck.id, { token = chFail.token, score = 20, completed = false })
    assert(not okCutFail and errCutFail == "salvage_cut_failed_retry")
    assert(#playedEffects >= 1 and playedEffects[1].name == "electric.industrial_arm")
    local toolsAfterFail = CivJobs.Jobs.Industrial.getTools(w1)
    assert(toolsAfterFail.tools.tool_cutting_torch.durability == 86, "failed torch cut applies 1.75x wear (14)")
    assert(toolsAfterFail.scrapUnits == 0)

    -- Masterwork pass: 50% wear (4 -> durability 82), bonus scrap, wreck depleted
    local okChPass, chPass = CivJobs.Jobs.Industrial.beginSalvageCut(w1, targetWreck.id, "tool_cutting_torch")
    assert(okChPass)
    fakeMs = fakeMs + 4200
    local okCutPass, cutRes = CivJobs.Jobs.Industrial.finishSalvageCut(w1, targetWreck.id, { token = chPass.token, score = 95, completed = true })
    assert(okCutPass and cutRes.tier == "masterwork")
    assert(cutRes.scrapGained == targetWreck.scrapBase + 2)
    assert(cutRes.toolDurability == 82, "masterwork torch cut applies 50% wear (4)")

    local okDepl, errDepl = CivJobs.Jobs.Industrial.beginSalvageCut(w1, targetWreck.id, "tool_cutting_torch")
    assert(not okDepl and errDepl == "wreck_depleted")

    -- Regrowth after wreckRegrowSec
    fakeUnix = fakeUnix + CivJobsConfig.industrial.wreckRegrowSec
    CivJobs.Jobs.Industrial.tick(fakeUnix)
    local refreshed = nil
    for _, w in ipairs(CivJobs.Jobs.Industrial.getSalvageWrecks()) do
        if w.id == targetWreck.id then refreshed = w; break end
    end
    assert(refreshed and refreshed.status == "ready", "wreck regrows on Industrial.tick")

    -- Repair torch
    local cashBeforeRepair = CivJobs.Bridges.Economy.getBalance(w1, "cash")
    local okRep, repTool = CivJobs.Jobs.Industrial.repairTool(w1, "tool_cutting_torch")
    assert(okRep and repTool.durability == 100)
    assert(CivJobs.Bridges.Economy.getBalance(w1, "cash") == cashBeforeRepair - CivJobsConfig.industrial.toolRepairCost)

    -- Clock in second industrial worker for co-op yard scrap bonus (1.25x)
    assert(CivJobs.Core.Duty.clockIn(w2, "industrial"))
    local cashBeforeSale = CivJobs.Bridges.Economy.getBalance(w1, "cash")
    local expectedSale = CivJobsUtil.round(cutRes.scrapGained * CivJobsConfig.industrial.salvageScrapValue * CivJobsConfig.industrial.coopCrewBonus)
    local okSell, sellRes = CivJobs.Jobs.Industrial.sellScrap(w1)
    assert(okSell and sellRes.coopBonusApplied == true and sellRes.payout == expectedSale)
    assert(CivJobs.Bridges.Economy.getBalance(w1, "cash") == cashBeforeSale + expectedSale)

    CivJobs.Core.Duty.clockOut(w1, "test_done")
    CivJobs.Core.Duty.clockOut(w2, "test_done")
end)

test("Vehicle Recovery & Roadside Refuel: winch-load fallback setTransform, open77_fuel:refuel, and rp_salvage conflict", function()
    local driverId, motorist1, motorist2 = 70, 71, 72
    assert(CivJobs.Core.Duty.clockIn(driverId, "industrial"))

    -- 1. Breakdown vehicle recovery
    local okReq1, towCall = CivJobs.Jobs.Industrial.requestRecoveryCall(motorist1, "veh_player_42", "breakdown", { x = 445, y = -1815, z = 19.6 }, "Stalled Cortes")
    assert(okReq1 and towCall.kind == "breakdown")

    assert(CivJobs.Jobs.Industrial.claimRecovery(driverId, towCall.callId))
    local okW1, chW1 = CivJobs.Jobs.Industrial.beginWinchHook(driverId, towCall.callId)
    assert(okW1)
    fakeMs = fakeMs + 4000
    local okWFail, errWFail = CivJobs.Jobs.Industrial.finishWinchHook(driverId, towCall.callId, { token = chW1.token, score = 20, completed = false })
    assert(not okWFail and errWFail == "winch_slip_retry")

    local okW2, chW2 = CivJobs.Jobs.Industrial.beginWinchHook(driverId, towCall.callId)
    assert(okW2)
    fakeMs = fakeMs + 4200
    local okWPass, loadedCall = CivJobs.Jobs.Industrial.finishWinchHook(driverId, towCall.callId, { token = chW2.token, score = 92, completed = true })
    assert(okWPass and loadedCall.status == "loaded" and loadedCall.towMode == "winch_load")

    local drvCashBefore = CivJobs.Bridges.Economy.getBalance(driverId, "cash")
    local okDeliv, delivRes = CivJobs.Jobs.Industrial.deliverRecoveredVehicle(driverId, towCall.callId)
    assert(okDeliv and delivRes.depotId == CivJobsLocations.recoveryDepot.id)
    assert(#transformedVehicles == 1 and transformedVehicles[1].vehId == "veh_player_42", "Open77.vehicles.setTransform moves recovered vehicle to depot")
    assert(CivJobs.Bridges.Economy.getBalance(driverId, "cash") == drvCashBefore + delivRes.payout)

    -- 2. Roadside Refuel
    local okReq2, fuelCall = CivJobs.Jobs.Industrial.requestRecoveryCall(motorist2, "veh_dry_99", "refuel", { x = -1195, y = 1235, z = 22.8 }, "Dry Apollo")
    assert(okReq2 and fuelCall.kind == "refuel")
    assert(CivJobs.Jobs.Industrial.claimRecovery(driverId, fuelCall.callId))
    local drvCashBeforeFuel = CivJobs.Bridges.Economy.getBalance(driverId, "cash")
    local okFuel, fuelRes = CivJobs.Jobs.Industrial.deliverRoadsideFuel(driverId, fuelCall.callId, 40)
    assert(okFuel and fuelRes.fuelAdded == 40)
    assert(#refueledVehicles == 1 and refueledVehicles[1].vehId == "veh_dry_99" and refueledVehicles[1].amount == 40)
    assert(CivJobs.Bridges.Economy.getBalance(driverId, "cash") == drvCashBeforeFuel + fuelRes.payout)

    CivJobs.Core.Duty.clockOut(driverId, "test_done")

    -- 3. rp_salvage conflict disables industrial cleanly
    runningResources.rp_salvage = "running"
    local okConflict, errConflict = CivJobs.Core.Duty.clockIn(driverId, "industrial")
    assert(not okConflict and type(errConflict) == "string" and errConflict:find("rp_salvage", 1, true),
        "rp_salvage running blocks industrial clock-in")
    runningResources.rp_salvage = nil
end)

print(("All %d open77_civjobs Phase 3 tests passed!"):format(passed))
