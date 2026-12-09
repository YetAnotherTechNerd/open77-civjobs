-- Contract Dispatcher: exclusive claiming for supply-chain, utility, cab, and recovery dispatches.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local Dispatcher = {}
CivJobs.Core.Dispatcher = Dispatcher

local U = CivJobsUtil
local contracts = {} -- [contractId] = contract

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

function Dispatcher.publish(contract)
    if type(contract) ~= "table" or not contract.contract_id then
        return false, "invalid_contract"
    end
    local copy = U.deepCopy(contract)
    copy.status = copy.status or "open"
    copy.created_at = copy.created_at or U.nowUnix()
    contracts[copy.contract_id] = copy
    return true, copy
end

function Dispatcher.get(contractId)
    return contracts[contractId]
end

function Dispatcher.list(jobId, statusFilter)
    local out = {}
    for _, c in pairs(contracts) do
        if (not jobId or c.job_id == jobId) and (not statusFilter or c.status == statusFilter) then
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b)
        return (a.created_at or 0) > (b.created_at or 0)
    end)
    return out
end

function Dispatcher.claim(playerId, contractId)
    local pid = tonumber(playerId)
    local c = contracts[contractId]
    if not c then return false, "contract_not_found" end
    if c.status ~= "open" then
        return false, "contract_already_claimed"
    end
    c.status = "claimed"
    c.claimed_by_player = pid
    c.claimed_by_key = Identity().getCharacterKey(pid)
    c.claimed_at = U.nowUnix()
    return true, c
end

function Dispatcher.release(playerId, contractId)
    local pid = tonumber(playerId)
    local c = contracts[contractId]
    if not c then return false, "contract_not_found" end
    if pid and c.claimed_by_player ~= pid then
        return false, "not_contract_holder"
    end
    c.status = "open"
    c.claimed_by_player = nil
    c.claimed_by_key = nil
    c.claimed_at = nil
    return true, c
end

function Dispatcher.complete(playerId, contractId)
    local pid = tonumber(playerId)
    local c = contracts[contractId]
    if not c then return false, "contract_not_found" end
    if pid and c.claimed_by_player and c.claimed_by_player ~= pid then
        return false, "not_contract_holder"
    end
    c.status = "completed"
    c.completed_at = U.nowUnix()
    return true, c
end

function Dispatcher.releaseByPlayer(playerId)
    local pid = tonumber(playerId)
    if not pid then return end
    for _, c in pairs(contracts) do
        if c.status == "claimed" and c.claimed_by_player == pid then
            c.status = "open"
            c.claimed_by_player = nil
            c.claimed_by_key = nil
            c.claimed_at = nil
        end
    end
end

function Dispatcher.getSurgeMultiplier(district)
    if not district or not CivJobsLocations.surgeDistricts then
        return 1.0
    end
    return CivJobsLocations.surgeDistricts[district] or 1.0
end
