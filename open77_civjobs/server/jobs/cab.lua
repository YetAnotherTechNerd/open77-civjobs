-- Track 6: Cab / Chauffeur & Transit (hail dispatch, server-authoritative 2s meter, anti-teleport, P2P settlement, ratings).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local Cab = {}
CivJobs.Jobs.Cab = Cab

local U = CivJobsUtil
local availableDrivers = {} -- [driverId] = true
local openHails = {}        -- [hailId] = hail
local activeRides = {}      -- [rideId] = ride
local rideByPlayer = {}     -- [playerId] = rideId

local function Duty() return CivJobs.Core.Duty end
local function Economy() return CivJobs.Bridges.Economy end
local function Reputation() return CivJobs.Core.Reputation end
local function Identity() return CivJobs.Bridges.JobsIdentity end

local function isDriverSeat(seatInfo)
    if type(seatInfo) ~= "table" then return false end
    local s = seatInfo.seat
    return s == "seat_front_left" or s == "driver" or s == -1
end

local function readDriverSeat(driverId)
    if Open77 and Open77.vehicles and type(Open77.vehicles.getPlayerSeat) == "function" then
        local ok, seat = pcall(Open77.vehicles.getPlayerSeat, driverId)
        if ok then return seat end
    end
    return nil
end

local function readVehiclePos(vehicleId, fallbackPlayerId)
    if vehicleId and Open77 and Open77.vehicles and type(Open77.vehicles.getPosition) == "function" then
        local ok, pos = pcall(Open77.vehicles.getPosition, vehicleId)
        if ok and pos then return pos end
    end
    if fallbackPlayerId and Open77 and Open77.players and type(Open77.players.position) == "function" then
        local ok, pos = pcall(Open77.players.position, fallbackPlayerId)
        if ok and pos then return pos end
    end
    return nil
end

function Cab.isAvailable(driverId)
    return availableDrivers[tonumber(driverId)] == true
end

function Cab.setAvailable(driverId, available)
    local pid = tonumber(driverId)
    if not pid or not Duty().isOnDuty(pid, "cab") then
        availableDrivers[pid] = nil
        return false, "must_be_on_cab_duty"
    end
    availableDrivers[pid] = available == true and true or nil
    Duty().recordActivity(pid, "cab_availability")
    return true, availableDrivers[pid] == true
end

function Cab.getOpenHails()
    local list = {}
    for _, h in pairs(openHails) do
        list[#list + 1] = h
    end
    table.sort(list, function(a, b)
        return (a.createdAt or 0) > (b.createdAt or 0)
    end)
    return list
end

function Cab.getActiveRide(playerId)
    local rid = rideByPlayer[tonumber(playerId)]
    return rid and activeRides[rid] or nil
end

function Cab.requestHail(passengerId, pickupPos, destPos, destLabel)
    local pid = tonumber(passengerId)
    if not pid or pid <= 0 then return false, "invalid_passenger" end
    if rideByPlayer[pid] then
        return false, "already_in_ride"
    end
    local pos = pickupPos
    if not pos and Open77 and Open77.players and type(Open77.players.position) == "function" then
        local ok, p = pcall(Open77.players.position, pid)
        if ok then pos = p end
    end
    if not pos then
        pos = { x = -1198.0, y = 1236.0, z = 22.8 }
    end

    local hailId = U.generateId("hail")
    local hail = {
        hailId = hailId,
        passengerId = pid,
        passengerName = Identity().getDisplayName(pid, nil),
        pickupPos = pos,
        destPos = destPos,
        destLabel = U.sanitizeText(destLabel, 48, "Map Waypoint"),
        createdAt = U.nowUnix(),
    }
    openHails[hailId] = hail

    if Open77 and Open77.net and type(Open77.net.emitClient) == "function" then
        for driverId in pairs(availableDrivers) do
            pcall(Open77.net.emitClient, "civjobs:cab:hailIncoming", driverId, hail)
        end
    end
    return true, hail
end

function Cab.acceptHail(driverId, hailId)
    local dId = tonumber(driverId)
    if not dId or not Duty().isOnDuty(dId, "cab") then
        return false, "must_be_on_cab_duty"
    end
    if rideByPlayer[dId] then
        return false, "driver_already_in_ride"
    end

    local hail = hailId and openHails[hailId] or Cab.getOpenHails()[1]
    if not hail then
        return false, "hail_not_found"
    end
    if hail.passengerId == dId then
        return false, "cannot_hail_self"
    end

    openHails[hail.hailId] = nil
    availableDrivers[dId] = nil

    local rideId = U.generateId("ride")
    local ride = {
        rideId = rideId,
        driverId = dId,
        passengerId = hail.passengerId,
        driverWorkEpoch = Duty().getWorkEpoch(dId),
        pickupPos = hail.pickupPos,
        destPos = hail.destPos,
        destLabel = hail.destLabel,
        status = "en_route",
        distanceMeters = 0.0,
        currentFare = CivJobsConfig.cab.baseFare or 35,
        createdAt = U.nowUnix(),
    }
    activeRides[rideId] = ride
    rideByPlayer[dId] = rideId
    rideByPlayer[hail.passengerId] = rideId
    Duty().recordActivity(dId, "cab_accept_hail")
    return true, ride
end

function Cab.startMeter(driverId, rideId)
    local dId = tonumber(driverId)
    local rid = rideId or rideByPlayer[dId]
    local ride = rid and activeRides[rid]
    if not ride or ride.driverId ~= dId then
        return false, "ride_not_found"
    end
    if ride.status == "in_progress" then
        return true, ride
    end

    local driverSeat = readDriverSeat(dId)
    if not isDriverSeat(driverSeat) then
        return false, "driver_must_be_in_driver_seat"
    end
    local pos = readVehiclePos(driverSeat.vehicleId, dId)
    if not pos then
        return false, "vehicle_position_unavailable"
    end

    ride.vehicleId = driverSeat.vehicleId
    ride.lastPos = { x = pos.x, y = pos.y, z = pos.z or 0 }
    ride.lastSampleAt = U.nowUnix()
    ride.status = "in_progress"
    ride.currentFare = CivJobsConfig.cab.baseFare or 35
    Duty().recordActivity(dId, "cab_meter_start")
    return true, ride
end

function Cab.tick(nowUnix)
    local now = nowUnix or U.nowUnix()
    local cfg = CivJobsConfig.cab
    local interval = cfg.meterIntervalSec or 2
    local maxJump = cfg.maxTickJumpMeters or 120.0
    local baseFare = cfg.baseFare or 35
    local per100m = cfg.farePer100m or 18

    for _, ride in pairs(activeRides) do
        if ride.status == "in_progress" and (now - (ride.lastSampleAt or 0)) >= interval then
            ride.lastSampleAt = now
            local seat = readDriverSeat(ride.driverId)
            if isDriverSeat(seat) and (not ride.vehicleId or seat.vehicleId == ride.vehicleId) then
                local pos = readVehiclePos(ride.vehicleId, ride.driverId)
                if pos and ride.lastPos then
                    local delta = U.dist3D(ride.lastPos, pos)
                    -- Anti-teleport spike filter: ignore jumps > 120 m in a single 2s tick
                    if delta <= maxJump then
                        ride.distanceMeters = ride.distanceMeters + delta
                    end
                    ride.lastPos = { x = pos.x, y = pos.y, z = pos.z or 0 }

                    local isPremier = Reputation().meetsTier(ride.driverId, "cab", "premier")
                    local mult = isPremier and (cfg.premierMultiplier or 1.35) or 1.0
                    ride.currentFare = baseFare + U.round((ride.distanceMeters / 100.0) * per100m * mult)
                end
            end
        end
    end
end

function Cab.completeRide(driverId, rideId, tip)
    local dId = tonumber(driverId)
    local rid = rideId or rideByPlayer[dId]
    local ride = rid and activeRides[rid]
    if not ride or ride.driverId ~= dId then
        return false, "ride_not_found"
    end

    local okEpoch, epochErr = Duty().verifyEpoch(dId, ride.driverWorkEpoch)
    if not okEpoch then
        Cab.cancelRide(dId, rid, "stale_job_epoch")
        return false, epochErr
    end

    local minMeters = CivJobsConfig.cab.minBillableMeters or 100.0
    if (ride.distanceMeters or 0) < minMeters then
        return false, "ride_too_short"
    end

    local tipAmt = math.max(0, math.floor(tonumber(tip) or 0))
    local cutRate = CivJobsConfig.pos.societyCutRate or 0.10
    local societyCut = math.floor(ride.currentFare * cutRate)
    local opId = "cab:" .. ride.rideId

    local okPay, payErr = Economy().transferP2P(
        ride.passengerId,
        ride.driverId,
        ride.currentFare,
        tipAmt,
        CivJobsConfig.jobs.cab.societyAccount,
        societyCut,
        opId,
        { jobId = "cab", rideId = ride.rideId, distanceMeters = U.round(ride.distanceMeters) }
    )
    if not okPay then
        return false, payErr or "fare_payment_failed"
    end

    activeRides[rid] = nil
    rideByPlayer[ride.driverId] = nil
    rideByPlayer[ride.passengerId] = nil

    Duty().recordActivity(ride.driverId, "cab_ride_complete")
    Duty().addShiftEarnings(ride.driverId, math.max(0, ride.currentFare - societyCut), tipAmt)
    Reputation().recordCompletion(ride.driverId, "cab")

    if Open77 and Open77.net and type(Open77.net.emitClient) == "function" then
        pcall(Open77.net.emitClient, "civjobs:cab:promptRating", ride.passengerId, {
            driverId = ride.driverId,
            jobId = "cab",
            opId = opId,
            fare = ride.currentFare,
            distanceMeters = U.round(ride.distanceMeters),
        })
    end

    return true, {
        rideId = ride.rideId,
        opId = opId,
        fare = ride.currentFare,
        tip = tipAmt,
        distanceMeters = U.round(ride.distanceMeters),
    }
end

function Cab.cancelRide(actorId, rideId, reason)
    local pid = tonumber(actorId)
    local rid = rideId or (pid and rideByPlayer[pid])
    local ride = rid and activeRides[rid]
    if not ride then return false, "ride_not_found" end
    if pid and pid ~= ride.driverId and pid ~= ride.passengerId then
        return false, "not_ride_participant"
    end
    activeRides[rid] = nil
    rideByPlayer[ride.driverId] = nil
    rideByPlayer[ride.passengerId] = nil
    if reason == "driver_cancelled" then
        Reputation().recordCancellation(ride.driverId, "cab")
    end
    return true, ride
end

function Cab.onPlayerClockOut(playerId)
    local pid = tonumber(playerId)
    availableDrivers[pid] = nil
    local rid = pid and rideByPlayer[pid]
    if rid then
        Cab.cancelRide(pid, rid, "clock_out")
    end
end

function Cab.onPlayerDropped(playerId)
    local pid = tonumber(playerId)
    if not pid then return end
    availableDrivers[pid] = nil
    for hailId, hail in pairs(openHails) do
        if hail.passengerId == pid then
            openHails[hailId] = nil
        end
    end
    local rid = rideByPlayer[pid]
    if rid then
        Cab.cancelRide(pid, rid, "disconnect")
    end
end

function Cab.shutdown()
    availableDrivers = {}
    openHails = {}
    activeRides = {}
    rideByPlayer = {}
end
