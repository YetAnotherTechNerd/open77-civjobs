-- Client Track 2: Boutique & Stylist (context invite, fitting-pad ground circle, pad exit monitor).

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local StylistClient = {}
CivJobsClient.Jobs.Stylist = StylistClient

local activePadCircleId = nil

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function clearPadCircle()
    if activePadCircleId and isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
        pcall(function() exports.open77_groundcircle:remove(activePadCircleId) end)
    end
    activePadCircleId = nil
end

function StylistClient.onStateSync(state)
    local shift = type(state) == "table" and state.shift or nil
    if shift and shift.status == "active" and shift.job_id == "stylist" then
        if CivJobsClient.Context then
            CivJobsClient.Context.registerEntry("civjobs_stylist_invite", {
                label = "Offer Styling Session",
                target = "player",
                onSelect = function(targetPlayerId)
                    if Open77 and Open77.net and Open77.net.emitServer then
                        Open77.net.emitServer("civjobs:stylist:invite", { customerId = targetPlayerId })
                    end
                end,
            })
        end

        local tent = state.activeTent
        if tent and not activePadCircleId and isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
            local padPos = CivJobsUtil.offsetFromYaw(
                { x = tent.pos_x, y = tent.pos_y, z = tent.pos_z },
                tent.yaw or 0, 2.2, -1.0, 0.0
            )
            activePadCircleId = "civjobs_fitting_pad"
            pcall(function()
                exports.open77_groundcircle:create({
                    id = activePadCircleId,
                    position = padPos,
                    radius = 2.0,
                    maxDistance = 30.0,
                    style = "solid",
                    color = "#F5C95C",
                })
            end)
        elseif not tent then
            clearPadCircle()
        end
    else
        clearPadCircle()
    end
end

function StylistClient.cleanup()
    clearPadCircle()
end
