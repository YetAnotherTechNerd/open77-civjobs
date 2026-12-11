-- Duty & Uniform Manager: clock-in/out, monotonic workEpoch, temporary uniforms, and AFK-gated paychecks.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local Duty = {}
CivJobs.Core.Duty = Duty

local U = CivJobsUtil
local activeShifts = {} -- [playerId] = shiftState

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function Persistence()
    return CivJobs.Bridges.Persistence
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

local function Economy()
    return CivJobs.Bridges.Economy
end

local function Reputation()
    return CivJobs.Core.Reputation
end

local function applyUniform(playerId, jobId)
    if not CivJobsConfig.duty.applyUniform then return true end
    local uniform = CivJobsUniforms[jobId]
    if not uniform or not isResourceRunning("open77_appearance") or not (exports and exports.open77_appearance) then
        return true
    end
    local ok, res, reason = pcall(function()
        return exports.open77_appearance:setTemporaryOutfit(playerId, uniform)
    end)
    if not ok then
        return false, tostring(res)
    end
    if res == false then
        return false, reason or "uniform_rejected"
    end
    return true
end

local function clearUniform(playerId)
    if not isResourceRunning("open77_appearance") or not (exports and exports.open77_appearance) then
        return true
    end
    pcall(function()
        exports.open77_appearance:clearTemporaryOutfit(playerId)
    end)
    return true
end

function Duty.getShift(playerId)
    local pid = tonumber(playerId)
    if not pid then return nil end
    return activeShifts[pid]
end

function Duty.listActiveShifts()
    return activeShifts
end

function Duty.isOnDuty(playerId, jobId)
    local shift = Duty.getShift(playerId)
    if not shift or shift.status ~= "active" then
        return false
    end
    if jobId and shift.job_id ~= jobId then
        return false
    end
    return true
end

function Duty.countOnDuty(jobId)
    local count = 0
    for _, shift in pairs(activeShifts) do
        if shift and shift.status == "active" and (not jobId or shift.job_id == jobId) then
            count = count + 1
        end
    end
    return count
end

function Duty.getWorkEpoch(playerId)
    return Identity().getWorkEpoch(playerId)
end

function Duty.verifyEpoch(playerId, expectedEpoch)
    local current = Duty.getWorkEpoch(playerId)
    if not expectedEpoch or tonumber(expectedEpoch) ~= current then
        return false, "stale_job_epoch"
    end
    return true
end

function Duty.recordActivity(playerId, activityKind)
    local shift = Duty.getShift(playerId)
    if not shift then return false end
    shift.lastActivityAt = U.nowUnix()
    shift.lastActivityKind = activityKind or "task"
    return true
end

function Duty.addShiftEarnings(playerId, taskAmount, tipAmount)
    local shift = Duty.getShift(playerId)
    if not shift then return end
    shift.task_earned = (shift.task_earned or 0) + (tonumber(taskAmount) or 0)
    shift.tips_earned = (shift.tips_earned or 0) + (tonumber(tipAmount) or 0)
    Persistence().saveShift(shift)
end

function Duty.clockIn(playerId, jobId)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then
        return false, "invalid_player"
    end
    local eligible, err = Identity().isEligible(pid, jobId)
    if not eligible then
        return false, err
    end

    -- End any active shift cleanly before switching jobs
    if activeShifts[pid] then
        Duty.clockOut(pid, "switch_job")
    end

    local charKey = Identity().getCharacterKey(pid)
    local epoch = Identity().bumpWorkEpoch(pid)
    local now = U.nowUnix()

    local okUniform, uniformErr = applyUniform(pid, jobId)
    if not okUniform and uniformErr == "owned_by_other_resource" then
        -- Non-fatal: warn caller if another resource owns temporary outfit, still allow duty
        if CivJobsConfig.debug then
            print(("[open77_civjobs] uniform deferred for player %d: %s"):format(pid, tostring(uniformErr)))
        end
    end

    Identity().setJobDuty(pid, jobId, true)

    local shift = {
        shift_id = U.generateId("shift"),
        playerId = pid,
        character_key = charKey,
        job_id = jobId,
        work_epoch = epoch,
        clockInAt = now,
        lastPaycheckAt = now,
        paycheckTick = 0,
        -- New shift starts without verified job activity (prevents instant AFK paycheck farming)
        lastActivityAt = 0,
        lastConsumedActivityAt = 0,
        lastActivityKind = nil,
        paycheck_earned = 0,
        task_earned = 0,
        tips_earned = 0,
        status = "active",
        uniformWarning = (not okUniform) and uniformErr or nil,
    }
    activeShifts[pid] = shift
    Persistence().saveShift(shift)

    Persistence().mutateProfileAtomic(charKey, function(prof)
        prof.total_shifts = (tonumber(prof.total_shifts) or 0) + 1
        return prof
    end)

    return true, shift
end

function Duty.clockOut(playerId, reason)
    local pid = tonumber(playerId)
    local shift = pid and activeShifts[pid]
    if not shift then
        return false, "not_on_duty"
    end

    -- Increment workEpoch immediately so any in-flight offers/actions fail stale_job_epoch
    Identity().bumpWorkEpoch(pid)
    Identity().setJobDuty(pid, shift.job_id, false)
    clearUniform(pid)

    shift.status = reason == "disconnect" and "disconnected" or "completed"
    shift.clockOutAt = U.nowUnix()
    Persistence().saveShift(shift)
    activeShifts[pid] = nil

    -- Clean up dependent shift resources
    if CivJobs.Core.POS and CivJobs.Core.POS.cancelByPlayer then
        CivJobs.Core.POS.cancelByPlayer(pid, "clock_out")
    end
    if CivJobs.Core.Dispatcher and CivJobs.Core.Dispatcher.releaseByPlayer then
        CivJobs.Core.Dispatcher.releaseByPlayer(pid)
    end
    if CivJobs.Core.Fleet and CivJobs.Core.Fleet.returnFleetVehicle then
        CivJobs.Core.Fleet.returnFleetVehicle(pid, 1.0)
    end
    if CivJobs.Core.Stalls and CivJobs.Core.Stalls.onPlayerClockOut then
        CivJobs.Core.Stalls.onPlayerClockOut(pid, reason)
    end
    if CivJobs.Core.NpcClientele and CivJobs.Core.NpcClientele.onPlayerClockOut then
        CivJobs.Core.NpcClientele.onPlayerClockOut(pid)
    end
    if CivJobs.Jobs then
        for _, mod in pairs(CivJobs.Jobs) do
            if type(mod) == "table" and type(mod.onPlayerClockOut) == "function" then
                pcall(mod.onPlayerClockOut, pid)
            end
        end
    end

    return true, shift
end

function Duty.processPaycheckTick(nowUnix)
    local now = nowUnix or U.nowUnix()
    local activityWindow = CivJobsConfig.duty.activityWindowSec or 600
    local paidList = {}

    for pid, shift in pairs(activeShifts) do
        local job = CivJobsConfig.jobs[shift.job_id]
        local interval = (job and job.paycheckIntervalSec) or CivJobsConfig.duty.paycheckIntervalSec or 600
        local windowStart = shift.lastPaycheckAt or shift.clockInAt
        if (now - windowStart) >= interval then
            local lastAct = shift.lastActivityAt or 0
            local unconsumed = lastAct > (shift.lastConsumedActivityAt or 0) and lastAct >= windowStart
            local withinCustomCap = (activityWindow >= interval) or ((now - lastAct) <= activityWindow)
            local activeRecently = unconsumed and withinCustomCap

            shift.lastPaycheckAt = now
            shift.paycheckTick = (shift.paycheckTick or 0) + 1
            if activeRecently then
                shift.lastConsumedActivityAt = lastAct
                local rep = Reputation().getReputation(pid, shift.job_id)
                local mult = (rep and rep.paycheck_mult) or 1.0
                local basePay = (job and job.paycheckBase) or 150
                local amount = math.max(1, U.round(basePay * mult))
                local opId = ("paycheck:%s:%d"):format(shift.shift_id, shift.paycheckTick)
                local ok = Economy().credit(pid, amount, "civjobs_paycheck", opId, {
                    kind = "paycheck",
                    jobId = shift.job_id,
                    workEpoch = shift.work_epoch,
                })
                if ok then
                    shift.paycheck_earned = (shift.paycheck_earned or 0) + amount
                    Persistence().saveShift(shift)
                    paidList[#paidList + 1] = { playerId = pid, amount = amount, jobId = shift.job_id }
                end
            end
        end
    end

    return paidList
end

function Duty.onPlayerDropped(playerId)
    local pid = tonumber(playerId)
    if pid and activeShifts[pid] then
        Duty.clockOut(pid, "disconnect")
    end
    clearUniform(pid)
    Identity().clearPlayer(pid)
end

function Duty.shutdown()
    for pid in pairs(activeShifts) do
        Duty.clockOut(pid, "resource_stop")
    end
end
