-- Fleet Manager: Open77.vehicles.create, plate + workEpoch binding, refundable deposits, and idle/disconnect cleanup.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local Fleet = {}
CivJobs.Core.Fleet = Fleet

local U = CivJobsUtil
local activeFleet = {} -- [playerId] = leaseRecord
local plateCounter = 100

local function Duty()
    return CivJobs.Core.Duty
end

local function Economy()
    return CivJobs.Bridges.Economy
end

local function Reputation()
    return CivJobs.Core.Reputation
end

local function generatePlate()
    plateCounter = plateCounter + 1
    local prefix = CivJobsConfig.fleet.platePrefix or "CIV"
    return ("%s%04d"):format(prefix, plateCounter % 10000)
end

function Fleet.getPlayerVehicle(playerId)
    return activeFleet[tonumber(playerId)]
end

function Fleet.spawnFleetVehicle(playerId, jobId, tierIndex, spawnPos, yaw)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return false, "invalid_player" end
    if not Duty().isOnDuty(pid, jobId) then
        return false, "must_be_on_duty"
    end
    if activeFleet[pid] then
        return false, "fleet_vehicle_already_active"
    end

    local job = CivJobsConfig.jobs[jobId]
    if not job or type(job.fleetTiers) ~= "table" or #job.fleetTiers == 0 then
        return false, "no_fleet_for_job"
    end

    local tier = job.fleetTiers[tonumber(tierIndex) or 1] or job.fleetTiers[1]
    if tier.minTier and not Reputation().meetsTier(pid, jobId, tier.minTier) then
        return false, "reputation_tier_required:" .. tostring(tier.minTier)
    end

    local deposit = math.max(0, math.floor(tonumber(CivJobsConfig.fleet.depositAmount) or 0))
    local depositOpId = U.generateId("fleet_dep")
    if deposit > 0 then
        local okDep, depErr = Economy().debit(pid, deposit, "civjobs_fleet_deposit", depositOpId, {
            kind = "fleet_deposit",
            jobId = jobId,
        })
        if not okDep then
            return false, depErr or "insufficient_funds_for_deposit"
        end
    end

    local pos = spawnPos
    if not pos and CivJobsLocations.jobDepots[jobId] then
        pos = CivJobsLocations.jobDepots[jobId].pos
        yaw = yaw or CivJobsLocations.jobDepots[jobId].yaw
    end
    if not pos and Open77 and Open77.players and type(Open77.players.position) == "function" then
        local okP, p = pcall(Open77.players.position, pid)
        if okP and p then
            pos = { x = p.x + 3.0, y = p.y, z = p.z }
        end
    end
    if not pos then
        if deposit > 0 then
            Economy().credit(pid, deposit, "civjobs_fleet_refund", depositOpId .. ":refund", { kind = "fleet_refund", jobId = jobId })
        end
        return false, "missing_spawn_position"
    end

    local plate = generatePlate()
    local vehicleId = nil
    if Open77 and Open77.vehicles and type(Open77.vehicles.create) == "function" then
        local id, reason = Open77.vehicles.create({
            record = tier.model,
            position = { x = pos.x, y = pos.y, z = pos.z or 0 },
            yaw = yaw or 0.0,
        })
        if not id then
            if deposit > 0 then
                Economy().credit(pid, deposit, "civjobs_fleet_refund", depositOpId .. ":refund", { kind = "fleet_refund", jobId = jobId })
            end
            return false, reason or "vehicle_spawn_failed"
        end
        vehicleId = id
        if type(Open77.vehicles.setPlate) == "function" then
            pcall(Open77.vehicles.setPlate, vehicleId, plate)
        end
    else
        vehicleId = math.floor(U.nowMs() % 100000) + plateCounter
    end

    local now = U.nowUnix()
    local lease = {
        leaseId = U.generateId("lease"),
        playerId = pid,
        jobId = jobId,
        workEpoch = Duty().getWorkEpoch(pid),
        vehicleId = vehicleId,
        record = tier.model,
        label = tier.label,
        plate = plate,
        depositPaid = deposit,
        depositOpId = depositOpId,
        spawnedAt = now,
        lastActiveAt = now,
    }
    activeFleet[pid] = lease
    Duty().recordActivity(pid, "fleet_spawn")
    return true, lease
end

function Fleet.touchActivity(playerId)
    local lease = activeFleet[tonumber(playerId)]
    if lease then
        lease.lastActiveAt = U.nowUnix()
    end
end

function Fleet.returnFleetVehicle(playerId, conditionFactor)
    local pid = tonumber(playerId)
    local lease = pid and activeFleet[pid]
    if not lease then
        return false, "no_active_fleet_vehicle"
    end
    activeFleet[pid] = nil

    if Open77 and Open77.vehicles and type(Open77.vehicles.remove) == "function" and lease.vehicleId then
        pcall(Open77.vehicles.remove, lease.vehicleId)
    end

    local cond = U.clamp(tonumber(conditionFactor) or 1.0, 0.0, 1.0)
    local refund = math.floor((lease.depositPaid or 0) * cond)
    if refund > 0 then
        Economy().credit(pid, refund, "civjobs_fleet_return", lease.leaseId .. ":refund", {
            kind = "fleet_deposit_refund",
            jobId = lease.jobId,
        })
    end
    return true, { refund = refund, lease = lease }
end

function Fleet.tick(nowUnix)
    local now = nowUnix or U.nowUnix()
    local idleSec = CivJobsConfig.fleet.idleDespawnSec or 900
    for pid, lease in pairs(activeFleet) do
        if (now - (lease.lastActiveAt or lease.spawnedAt)) >= idleSec then
            Fleet.returnFleetVehicle(pid, 0.5)
        end
    end
end

function Fleet.onPlayerDropped(playerId)
    local pid = tonumber(playerId)
    if pid and activeFleet[pid] then
        Fleet.returnFleetVehicle(pid, 1.0)
    end
end

function Fleet.shutdown()
    for pid in pairs(activeFleet) do
        Fleet.returnFleetVehicle(pid, 1.0)
    end
end
