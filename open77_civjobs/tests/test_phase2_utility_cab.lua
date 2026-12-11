-- Standalone Lua 5.4 Phase 2 Tests: City Utility Tech & Cab / Chauffeur.
-- Run from open77_civjobs/ directory: lua tests/test_phase2_utility_cab.lua

local function loadChunk(path)
    local chunk, err = loadfile(path)
    assert(chunk, ("failed to load %s: %s"):format(path, tostring(err)))
    chunk()
end

local fakeUnix = 1760020000
local fakeMs = 800000
local kvpStore = {}
local spawnedProps = {}
local nextPropId = 1
local spawnedEffects = {}
local playedEffects = {}
local nextEffectId = 1
local disabledDevices = {}
local clearedDevices = 0
local mockPositions = {}
local mockSeats = {}
local mockVehPos = {}
local runningResources = {
    open77_devices = "running",
}

GetCurrentResourceName = function() return "open77_civjobs" end
GetResourceState = function(name) return runningResources[name] or "missing" end
RegisterCommand = function() end
AddEventHandler = function() end
SetTimeout = function() end

exports = setmetatable({}, {
    __call = function() end,
    __index = {
        open77_devices = {
            disable = function(_, target, opts)
                disabledDevices[#disabledDevices + 1] = { target = target, opts = opts }
                return true
            end,
            clear = function(_, target)
                clearedDevices = clearedDevices + 1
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
        play = function(name, opts)
            playedEffects[#playedEffects + 1] = { name = name, opts = opts }
            return true
        end,
    },
    vehicles = {
        getPlayerSeat = function(pid) return mockSeats[pid] end,
        getPosition = function(vehId) return mockVehPos[vehId] end,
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
loadChunk("server/jobs/utility.lua")
loadChunk("server/jobs/cab.lua")

CivJobs.Bridges.Persistence.init()
CivJobs.Core.Stalls.init()

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print(("[PASS] %s"):format(name))
end

test("Utility Tech: SCSM device override, spark slip retry, and surge payout", function()
    local techId = 40
    CivJobs.Core.Duty.clockIn(techId, "utility")
    local faults = CivJobs.Jobs.Utility.getAvailableFaults()
    assert(#faults >= 2, "municipal utility faults seeded")
    assert(#disabledDevices >= 1, "open77_devices:disable invoked for SCSM faults")
    assert(next(spawnedEffects) ~= nil, "electric.arc VFX spawned for open faults")

    local scsmFault = nil
    for _, f in ipairs(faults) do
        if f.kind == "scsm" then scsmFault = f; break end
    end
    assert(scsmFault, "SCSM fault present")

    local okClaim = CivJobs.Jobs.Utility.claimFault(techId, scsmFault.faultId)
    assert(okClaim)

    -- Failed calibration triggers spark VFX and leaves fault open for retry
    local okCh1, ch1 = CivJobs.Jobs.Utility.beginCalibration(techId, scsmFault.faultId)
    assert(okCh1)
    fakeMs = fakeMs + 4000
    local okFail, errFail = CivJobs.Jobs.Utility.finishCalibration(techId, scsmFault.faultId, { token = ch1.token, score = 20, completed = false })
    assert(not okFail and errFail == "calibration_failed_retry")
    assert(#playedEffects >= 1 and playedEffects[1].name == "electric.industrial_arm", "slip triggers electric.industrial_arm spark")
    assert(CivJobs.Jobs.Utility.getActiveFault(techId) ~= nil, "fault remains active after failed attempt")

    -- Successful calibration clears VFX + open77_devices override and pays tech
    local cashBefore = CivJobs.Bridges.Economy.getBalance(techId, "cash")
    local okCh2, ch2 = CivJobs.Jobs.Utility.beginCalibration(techId, scsmFault.faultId)
    assert(okCh2)
    fakeMs = fakeMs + 4500
    local okPass, res = CivJobs.Jobs.Utility.finishCalibration(techId, scsmFault.faultId, { token = ch2.token, score = 94, completed = true })
    assert(okPass and res.payout > 0)
    assert(clearedDevices >= 1, "open77_devices:clear called on SCSM repair")
    assert(CivJobs.Bridges.Economy.getBalance(techId, "cash") == cashBefore + res.payout)
    CivJobs.Core.Duty.clockOut(techId, "test_done")
end)

test("Utility Tech: Co-Op Substation dual-terminal synchronization and Merchant stall service call", function()
    local tech1, tech2, merchantId = 41, 42, 43
    CivJobs.Core.Duty.clockIn(tech1, "utility")
    CivJobs.Core.Duty.clockIn(tech2, "utility")

    local coopFault = nil
    for _, f in ipairs(CivJobs.Jobs.Utility.getAvailableFaults()) do
        if f.kind == "coop_substation" then coopFault = f; break end
    end
    assert(coopFault, "coop_substation fault available")

    assert(CivJobs.Jobs.Utility.claimFault(tech1, coopFault.faultId))
    assert(CivJobs.Jobs.Utility.claimFault(tech2, coopFault.faultId))

    local okT1, resT1 = CivJobs.Jobs.Utility.syncSubstationBreaker(tech1, coopFault.faultId, 1)
    assert(okT1 and resT1.synced == false and resT1.waitingForPartner == true, "terminal 1 waits for partner")

    local cash1Before = CivJobs.Bridges.Economy.getBalance(tech1, "cash")
    local cash2Before = CivJobs.Bridges.Economy.getBalance(tech2, "cash")
    fakeUnix = fakeUnix + 5
    local okT2, resT2 = CivJobs.Jobs.Utility.syncSubstationBreaker(tech2, coopFault.faultId, 2)
    assert(okT2 and resT2.synced == true and resT2.payoutEach > CivJobsConfig.utility.basePayout, "synced breakers pay co-op bonus to both techs")
    assert(CivJobs.Bridges.Economy.getBalance(tech1, "cash") == cash1Before + resT2.payoutEach)
    assert(CivJobs.Bridges.Economy.getBalance(tech2, "cash") == cash2Before + resT2.payoutEach)

    -- Merchant stall service call
    local kabuki = CivJobsLocations.vendorZones[1].center
    CivJobs.Core.Duty.clockIn(merchantId, "streetfood")
    local okTent, tent = CivJobs.Core.Stalls.deployTent(merchantId, "streetfood", { x = kabuki.x, y = kabuki.y, z = kabuki.z }, 0, "Spark Grill")
    assert(okTent)
    local okCall, stallFault = CivJobs.Jobs.Utility.requestStallServiceCall(merchantId, tent.stall_id)
    assert(okCall and stallFault.kind == "stall_repair" and stallFault.stallId == tent.stall_id)
end)

test("Cab / Chauffeur: hail, driver seat check, 2s meter sampling, anti-teleport spike filter, P2P settlement, and rating", function()
    local driverId, paxId = 50, 51
    local vehId = 9001

    CivJobs.Core.Duty.clockIn(driverId, "cab")
    local okAvail = CivJobs.Jobs.Cab.setAvailable(driverId, true)
    assert(okAvail and CivJobs.Jobs.Cab.isAvailable(driverId))

    local okHail, hail = CivJobs.Jobs.Cab.requestHail(paxId, { x = -1198, y = 1236, z = 22.8 }, { x = -398, y = 716, z = 115.0 }, "Japantown")
    assert(okHail and hail.hailId)
    local okAcc, ride = CivJobs.Jobs.Cab.acceptHail(driverId, hail.hailId)
    assert(okAcc and ride.status == "en_route")

    -- Must be in driver seat to start meter
    mockSeats[driverId] = { vehicleId = vehId, seat = "seat_front_right" }
    local okNoDriver, errNoDriver = CivJobs.Jobs.Cab.startMeter(driverId, ride.rideId)
    assert(not okNoDriver and errNoDriver == "driver_must_be_in_driver_seat")

    mockSeats[driverId] = { vehicleId = vehId, seat = "seat_front_left" }
    mockVehPos[vehId] = { x = 0.0, y = 0.0, z = 0.0 }
    local okStart = CivJobs.Jobs.Cab.startMeter(driverId, ride.rideId)
    assert(okStart)

    -- Cannot complete ride below minBillableMeters (100 m)
    local okShort, errShort = CivJobs.Jobs.Cab.completeRide(driverId, ride.rideId, 10)
    assert(not okShort and errShort == "ride_too_short")

    -- Teleport spike (> 120 m in single 2s tick) MUST be ignored
    fakeUnix = fakeUnix + 2
    mockVehPos[vehId] = { x = 300.0, y = 0.0, z = 0.0 }
    CivJobs.Jobs.Cab.tick(fakeUnix)
    assert(ride.distanceMeters == 0, "teleport jump > 120m ignored by meter")

    -- Normal driving ticks (80m + 80m = 160m) are metered accurately
    fakeUnix = fakeUnix + 2
    mockVehPos[vehId] = { x = 380.0, y = 0.0, z = 0.0 }
    CivJobs.Jobs.Cab.tick(fakeUnix)
    fakeUnix = fakeUnix + 2
    mockVehPos[vehId] = { x = 460.0, y = 0.0, z = 0.0 }
    CivJobs.Jobs.Cab.tick(fakeUnix)
    assert(math.abs(ride.distanceMeters - 160.0) < 0.01, "valid driving distance metered")
    assert(ride.currentFare > CivJobsConfig.cab.baseFare, "fare scales above base fare")

    local paxBefore = CivJobs.Bridges.Economy.getBalance(paxId, "cash")
    local drvBefore = CivJobs.Bridges.Economy.getBalance(driverId, "cash")
    local okDone, doneRes = CivJobs.Jobs.Cab.completeRide(driverId, ride.rideId, 20)
    assert(okDone and doneRes.distanceMeters == 160)
    assert(CivJobs.Bridges.Economy.getBalance(paxId, "cash") == paxBefore - (doneRes.fare + 20))
    assert(CivJobs.Bridges.Economy.getBalance(driverId, "cash") > drvBefore)

    -- Passenger submits 5-star Uber rating linked to ride opId
    local okRate, rep = CivJobs.Core.Reputation.recordRating(paxId, driverId, "cab", 5, doneRes.opId, "Smooth Ride")
    assert(okRate and rep.rating_count == 1 and rep.rating_sum == 5)

    -- Shutdown cleans all remaining fault VFX and device overrides
    CivJobs.Jobs.Utility.shutdown()
    assert(next(spawnedEffects) == nil, "Utility.shutdown removes all remaining VFX")
end)

print(("All %d open77_civjobs Phase 2 tests passed!"):format(passed))
