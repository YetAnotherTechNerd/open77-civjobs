-- Track 5: City Utility & Tech Maintenance (SCSM device overrides, spark VFX, circuit calibration, co-op substations, stall repairs).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local Utility = {}
CivJobs.Jobs.Utility = Utility

local U = CivJobsUtil
local openFaults = {}        -- [faultId] = fault
local activeFaultByTech = {} -- [playerId] = faultId

local function Duty() return CivJobs.Core.Duty end
local function Dispatcher() return CivJobs.Core.Dispatcher end
local function Economy() return CivJobs.Bridges.Economy end
local function Reputation() return CivJobs.Core.Reputation end
local function Minigames() return CivJobs.Core.Minigames end
local function Stalls() return CivJobs.Core.Stalls end

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function disableScsmDevice(fault)
    if fault.kind ~= "scsm" then return end
    if isResourceRunning("open77_devices") and exports and exports.open77_devices then
        local target = { position = fault.pos, radius = 3.0 }
        local ok = pcall(function()
            exports.open77_devices:disable(target, { reason = "civjobs_utility_fault" })
        end)
        if ok then
            fault.deviceTarget = target
        end
    end
end

local function clearScsmDevice(fault)
    if fault and fault.deviceTarget and isResourceRunning("open77_devices") and exports and exports.open77_devices then
        pcall(function()
            exports.open77_devices:clear(fault.deviceTarget)
        end)
        fault.deviceTarget = nil
    end
end

local function spawnFaultVfx(pos)
    if not (Open77 and Open77.effects and type(Open77.effects.create) == "function") then
        return nil
    end
    local ok, id = pcall(Open77.effects.create, {
        effect = "electric.arc",
        position = { x = pos.x, y = pos.y, z = (pos.z or 0) + 0.8 },
        ttlMs = 120000,
    })
    if ok then return id end
    return nil
end

local function removeFaultVfx(fault)
    if fault and fault.vfxId and Open77 and Open77.effects and type(Open77.effects.remove) == "function" then
        pcall(Open77.effects.remove, fault.vfxId)
        fault.vfxId = nil
    end
end

local function playSlipSpark(pos)
    if Open77 and Open77.effects and type(Open77.effects.play) == "function" then
        pcall(Open77.effects.play, "electric.industrial_arm", {
            position = { x = pos.x, y = pos.y, z = (pos.z or 0) + 0.8 },
        })
    end
end

local function createFaultFromNode(node, customId)
    local faultId = customId or U.generateId("flt")
    local surge = Dispatcher().getSurgeMultiplier(node.district)
    local basePay = CivJobsConfig.utility.basePayout or 175
    local fault = {
        faultId = faultId,
        nodeId = node.id,
        kind = node.kind or "relay",
        label = node.label or "City Relay Fault",
        district = node.district or "Watson / Kabuki",
        pos = U.deepCopy(node.pos),
        surgeMult = surge,
        payout = U.round(basePay * surge),
        status = "open",
        contractId = "util:" .. faultId,
        coopTechs = {},
        breakers = {},
        createdAt = U.nowUnix(),
    }
    fault.vfxId = spawnFaultVfx(fault.pos)
    disableScsmDevice(fault)

    openFaults[faultId] = fault
    Dispatcher().publish({
        contract_id = fault.contractId,
        job_id = "utility",
        kind = fault.kind,
        title = fault.label,
        payout = fault.payout,
        faultId = faultId,
    })
    return fault
end

function Utility.ensureMunicipalFaults()
    local openCount = 0
    for _, f in pairs(openFaults) do
        if f.status == "open" or f.status == "claimed" then
            openCount = openCount + 1
        end
    end
    if openCount > 0 then
        return openFaults
    end
    local maxOpen = CivJobsConfig.utility.maxOpenFaults or 4
    local nodes = CivJobsLocations.utilityFaultNodes or {}
    for idx, node in ipairs(nodes) do
        if idx > maxOpen and node.kind ~= "coop_substation" then
            break
        end
        createFaultFromNode(node)
    end
    return openFaults
end

function Utility.getAvailableFaults()
    Utility.ensureMunicipalFaults()
    local list = {}
    for _, f in pairs(openFaults) do
        if f.status == "open" or f.kind == "coop_substation" then
            list[#list + 1] = f
        end
    end
    table.sort(list, function(a, b)
        return (a.createdAt or 0) > (b.createdAt or 0)
    end)
    return list
end

function Utility.getActiveFault(playerId)
    local fid = activeFaultByTech[tonumber(playerId)]
    return fid and openFaults[fid] or nil
end

function Utility.requestStallServiceCall(merchantId, stallId)
    local stall = Stalls().getStall(stallId)
    if not stall or (stall.is_deployed ~= 1 and stall.is_deployed ~= true) then
        return false, "deployed_stall_required"
    end
    local fault = createFaultFromNode({
        id = "stall_" .. stall.stall_id,
        kind = "stall_repair",
        label = ("Merchant Service Call: %s"):format(stall.shop_name),
        district = "Watson / Kabuki",
        pos = { x = stall.pos_x, y = stall.pos_y, z = stall.pos_z },
    })
    fault.stallId = stall.stall_id
    fault.merchantId = tonumber(merchantId)
    return true, fault
end

function Utility.claimFault(techId, faultId)
    local pid = tonumber(techId)
    if not pid or not Duty().isOnDuty(pid, "utility") then
        return false, "must_be_on_utility_duty"
    end
    if activeFaultByTech[pid] then
        return false, "utility_fault_already_active"
    end
    Utility.ensureMunicipalFaults()

    local fault
    if faultId then
        fault = openFaults[faultId]
    else
        fault = Utility.getAvailableFaults()[1]
    end
    if not fault then
        return false, "fault_not_found"
    end

    if fault.kind == "coop_substation" then
        local count = 0
        for _ in pairs(fault.coopTechs) do count = count + 1 end
        if count >= 2 and not fault.coopTechs[pid] then
            return false, "substation_crew_full"
        end
        fault.coopTechs[pid] = Duty().getWorkEpoch(pid)
        activeFaultByTech[pid] = fault.faultId
        Duty().recordActivity(pid, "utility_claim_coop")
        return true, fault
    end

    if fault.status ~= "open" then
        return false, "fault_already_claimed"
    end
    local okClaim, claimErr = Dispatcher().claim(pid, fault.contractId)
    if not okClaim then
        return false, claimErr
    end
    fault.status = "claimed"
    fault.claimedBy = pid
    fault.workEpoch = Duty().getWorkEpoch(pid)
    activeFaultByTech[pid] = fault.faultId
    Duty().recordActivity(pid, "utility_claim")
    return true, fault
end

function Utility.beginCalibration(techId, faultId)
    local pid = tonumber(techId)
    local fid = faultId or activeFaultByTech[pid]
    local fault = fid and openFaults[fid]
    if not fault then
        return false, "no_active_fault"
    end
    if fault.kind == "coop_substation" then
        return false, "use_sync_breaker_for_substation"
    end
    if fault.claimedBy ~= pid then
        return false, "not_fault_owner"
    end
    return Minigames().issueChallenge(pid, "circuit", {
        track = "utility",
        action = "calibrate",
        faultId = fault.faultId,
    })
end

function Utility.finishCalibration(techId, faultId, minigameResult)
    local pid = tonumber(techId)
    local fid = faultId or activeFaultByTech[pid]
    local fault = fid and openFaults[fid]
    if not fault or fault.claimedBy ~= pid then
        return false, "no_active_fault"
    end

    local okEpoch, epochErr = Duty().verifyEpoch(pid, fault.workEpoch)
    if not okEpoch then
        activeFaultByTech[pid] = nil
        fault.status = "open"
        fault.claimedBy = nil
        return false, epochErr
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(pid, minigameResult and minigameResult.token, minigameResult)
        if not okVer then return false, verRes end
        verified = verRes
    end

    if not verified.passed then
        playSlipSpark(fault.pos)
        return false, "calibration_failed_retry"
    end

    -- Resolve fault cleanly
    openFaults[fid] = nil
    activeFaultByTech[pid] = nil
    removeFaultVfx(fault)
    clearScsmDevice(fault)

    local payout = math.max(50, U.round((fault.payout or 175) * (verified.bonusMultiplier or 1.0)))
    Economy().credit(pid, payout, "civjobs_utility_repair", "util_rep:" .. fid, {
        kind = "utility_repair",
        jobId = "utility",
    })
    Duty().recordActivity(pid, "utility_repair")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "utility")
    Dispatcher().complete(pid, fault.contractId)

    return true, { faultId = fid, payout = payout, tier = verified.tier }
end

function Utility.syncSubstationBreaker(techId, faultId, terminalIndex)
    local pid = tonumber(techId)
    local idx = tonumber(terminalIndex)
    if idx ~= 1 and idx ~= 2 then
        return false, "invalid_breaker_terminal"
    end
    if not pid or not Duty().isOnDuty(pid, "utility") then
        return false, "must_be_on_utility_duty"
    end
    local fid = faultId or activeFaultByTech[pid]
    local fault = fid and openFaults[fid]
    if not fault or fault.kind ~= "coop_substation" then
        return false, "substation_not_found"
    end
    if not fault.coopTechs[pid] then
        local okJoin, errJoin = Utility.claimFault(pid, fid)
        if not okJoin then return false, errJoin end
    end

    local now = U.nowUnix()
    fault.breakers[idx] = { techId = pid, at = now, workEpoch = Duty().getWorkEpoch(pid) }
    Duty().recordActivity(pid, "utility_breaker_sync")

    local b1 = fault.breakers[1]
    local b2 = fault.breakers[2]
    local window = CivJobsConfig.utility.coopSyncWindowSec or 15
    if b1 and b2 and b1.techId ~= b2.techId and math.abs(b1.at - b2.at) <= window then
        openFaults[fid] = nil
        removeFaultVfx(fault)
        local coopPayout = U.round((fault.payout or 175) * (CivJobsConfig.utility.coopMultiplier or 1.50))
        local paidTechs = {}
        for _, tId in ipairs({ b1.techId, b2.techId }) do
            activeFaultByTech[tId] = nil
            Economy().credit(tId, coopPayout, "civjobs_utility_coop", ("util_coop:%s:%d"):format(fid, tId), {
                kind = "utility_coop",
                jobId = "utility",
            })
            Duty().recordActivity(tId, "utility_coop_complete")
            Duty().addShiftEarnings(tId, coopPayout, 0)
            Reputation().recordCompletion(tId, "utility")
            paidTechs[#paidTechs + 1] = tId
        end
        Dispatcher().complete(pid, fault.contractId)
        return true, { synced = true, faultId = fid, payoutEach = coopPayout, techs = paidTechs }
    end

    return true, { synced = false, terminal = idx, waitingForPartner = true }
end

function Utility.tick(nowUnix)
    Utility.ensureMunicipalFaults()
end

function Utility.onPlayerClockOut(playerId)
    local pid = tonumber(playerId)
    local fid = pid and activeFaultByTech[pid]
    if not fid then return end
    activeFaultByTech[pid] = nil
    local fault = openFaults[fid]
    if not fault then return end
    if fault.kind == "coop_substation" then
        fault.coopTechs[pid] = nil
        for k, b in pairs(fault.breakers) do
            if b.techId == pid then fault.breakers[k] = nil end
        end
    elseif fault.claimedBy == pid then
        fault.status = "open"
        fault.claimedBy = nil
        Dispatcher().release(pid, fault.contractId)
    end
end

function Utility.shutdown()
    for _, fault in pairs(openFaults) do
        removeFaultVfx(fault)
        clearScsmDevice(fault)
    end
    if isResourceRunning("open77_devices") and exports and exports.open77_devices then
        pcall(function() exports.open77_devices:clear() end)
    end
    openFaults = {}
    activeFaultByTech = {}
end
