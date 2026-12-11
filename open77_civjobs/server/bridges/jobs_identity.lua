-- Jobs & Identity Bridge: standalone, rp_jobs, or opx_infinity.
-- Enforces RP identity privacy (never exposes raw account GUIDs or stranger names).

CivJobs = CivJobs or {}
CivJobs.Bridges = CivJobs.Bridges or {}

local J = {}
CivJobs.Bridges.JobsIdentity = J

local workEpochs = {}

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

function J.getMode()
    local cfgMode = CivJobsConfig and CivJobsConfig.bridgeMode or "auto"
    if cfgMode == "standalone" then return "standalone" end
    if (cfgMode == "auto" or cfgMode == "opx_infinity") and isResourceRunning("opx_infinity") then
        return "opx_infinity"
    end
    if (cfgMode == "auto" or cfgMode == "rp_pack") and isResourceRunning("rp_jobs") then
        return "rp_pack"
    end
    return "standalone"
end

function J.getCharacterKey(playerId)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return nil end

    local mode = J.getMode()
    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, key = pcall(function() return exports.opx_infinity:getCharacterKey(pid) end)
        if ok and type(key) == "string" and key ~= "" then
            return key
        end
    end

    if Open77 and Open77.players and type(Open77.players.identifier) == "function" then
        local ok, ident = pcall(Open77.players.identifier, pid)
        if ok and type(ident) == "string" and ident ~= "" then
            return ident
        end
    end
    if Open77 and Open77.players and type(Open77.players.identity) == "function" then
        local ok, identity = pcall(Open77.players.identity, pid)
        if ok and type(identity) == "table" then
            local charId = identity.characterId or identity.character or identity.id or identity.account
            if charId ~= nil and tostring(charId) ~= "" then
                return "char:" .. tostring(charId)
            end
        end
    end
    return "player:" .. tostring(pid)
end

function J.getDisplayName(playerId, viewerId)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return "Citizen" end
    -- RP Privacy: do not leak raw account/character keys; use masked badge for third-party viewers when appropriate.
    if viewerId and tonumber(viewerId) ~= pid then
        local mode = J.getMode()
        if mode == "opx_infinity" and exports and exports.opx_infinity then
            local ok, rpName = pcall(function() return exports.opx_infinity:getRpName(pid) end)
            if ok and type(rpName) == "string" and rpName ~= "" then
                return rpName
            end
        end
        return ("Citizen #%d"):format(pid)
    end
    if isResourceRunning("rp_identity") and exports and exports.rp_identity then
        local ok, fullName = pcall(function() return exports.rp_identity:fullName(pid) end)
        if ok and type(fullName) == "string" and fullName ~= "" then
            return CivJobsUtil.sanitizeText(fullName, 48, ("Citizen #%d"):format(pid))
        end
    end
    if Open77 and Open77.players and type(Open77.players.name) == "function" then
        local ok, name = pcall(Open77.players.name, pid)
        if ok and type(name) == "string" and name ~= "" then
            return CivJobsUtil.sanitizeText(name, 48, ("Citizen #%d"):format(pid))
        end
    end
    return ("Citizen #%d"):format(pid)
end

function J.getWorkEpoch(playerId)
    local pid = tonumber(playerId)
    if not pid then return 0 end
    local localEpoch = workEpochs[pid] or 0
    if J.getMode() == "rp_pack" and exports and exports.rp_jobs then
        local ok, rpEpoch = pcall(function() return exports.rp_jobs:workEpoch(pid) end)
        if ok and type(rpEpoch) == "number" then
            return (localEpoch * 10000) + math.floor(rpEpoch)
        end
    end
    return localEpoch
end

function J.bumpWorkEpoch(playerId)
    local pid = tonumber(playerId)
    if not pid then return 0 end
    workEpochs[pid] = (workEpochs[pid] or 0) + 1
    return J.getWorkEpoch(pid)
end

function J.clearPlayer(playerId)
    local pid = tonumber(playerId)
    if pid then
        workEpochs[pid] = nil
    end
end

function J.isEligible(playerId, jobId)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return false, "invalid_player" end
    local job = CivJobsConfig.jobs[jobId]
    if not job or not job.enabled then
        return false, "job_disabled"
    end
    if job.autoDisableOnConflict and job.conflictResource and isResourceRunning(job.conflictResource) then
        return false, "conflict_resource_running:" .. job.conflictResource
    end
    if J.getMode() == "rp_pack" and exports and exports.rp_jobs and job.rpJobName then
        local ok, allowed, reason = pcall(function() return exports.rp_jobs:eligible(pid, { job = job.rpJobName }) end)
        if ok and allowed == false then
            return false, reason or "rp_jobs_ineligible"
        end
    end
    return true
end

function J.setJobDuty(playerId, jobId, onDuty)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return false, "invalid_player" end
    local mode = J.getMode()
    if mode == "rp_pack" and exports and exports.rp_jobs then
        local job = CivJobsConfig and CivJobsConfig.jobs and CivJobsConfig.jobs[jobId]
        local req = (job and job.rpJobName) and { job = job.rpJobName } or nil
        pcall(function() exports.rp_jobs:setDuty(pid, onDuty == true, req) end)
    elseif mode == "opx_infinity" and exports and exports.opx_infinity then
        pcall(function() exports.opx_infinity:setJobDuty(pid, jobId, onDuty == true) end)
    end
    return true
end
