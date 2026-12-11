-- Client Track 5: City Utility Tech fault GPS & repair ring overlay.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local UtilClient = {}
CivJobsClient.Jobs.Utility = UtilClient

local activeCircleId = nil
local lastFaultId = nil

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function clearMarker()
    if activeCircleId and isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
        pcall(function() exports.open77_groundcircle:remove(activeCircleId) end)
    end
    activeCircleId = nil
end

function UtilClient.onStateSync(state)
    local utilState = type(state) == "table" and state.phase2 and state.phase2.utility
    local fault = utilState and utilState.activeFault
    if fault and fault.pos then
        if fault.faultId ~= lastFaultId then
            lastFaultId = fault.faultId
            if CivJobsClient.MapBlips then
                CivJobsClient.MapBlips.focusLocation(fault.pos)
            end
        end
        if not activeCircleId and isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
            activeCircleId = "civjobs_utility_fault"
            pcall(function()
                exports.open77_groundcircle:create({
                    id = activeCircleId,
                    position = fault.pos,
                    radius = 2.5,
                    maxDistance = 80.0,
                    style = "dashed",
                    color = "#F5C95C",
                })
            end)
        end
    else
        lastFaultId = nil
        clearMarker()
    end
end

function UtilClient.cleanup()
    clearMarker()
end
