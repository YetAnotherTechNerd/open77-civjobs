-- Client Track 4: Last-Mile Delivery live tent drop-off mat marker & GPS helper.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local DelClient = {}
CivJobsClient.Jobs.Delivery = DelClient

local activeCircleId = nil
local lastDeliveryId = nil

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

function DelClient.onStateSync(state)
    local delState = type(state) == "table" and state.phase1 and state.phase1.delivery
    local del = delState and delState.activeDelivery
    if del and del.dropPos then
        if del.deliveryId ~= lastDeliveryId then
            lastDeliveryId = del.deliveryId
            if CivJobsClient.MapBlips then
                CivJobsClient.MapBlips.focusLocation(del.dropPos)
            end
        end
        if not activeCircleId and isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
            activeCircleId = "civjobs_delivery_drop"
            pcall(function()
                exports.open77_groundcircle:create({
                    id = activeCircleId,
                    position = del.dropPos,
                    radius = 2.0,
                    maxDistance = 80.0,
                    style = "solid",
                    color = "#4FE3A9",
                })
            end)
        end
    else
        lastDeliveryId = nil
        clearMarker()
    end
end

function DelClient.cleanup()
    clearMarker()
end
