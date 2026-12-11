-- Client Track 7: Industrial Operations (vehicle recovery ALT+click context, GPS & target ground circle).

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local IndClient = {}
CivJobsClient.Jobs.Industrial = IndClient

local activeCircleId = nil
local lastTargetKey = nil
local registeredContext = false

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

local function setMarker(pos)
    if not pos then
        clearMarker()
        return
    end
    if not isResourceRunning("open77_groundcircle") or not (exports and exports.open77_groundcircle) then
        return
    end
    activeCircleId = "civjobs_industrial_target"
    pcall(function()
        exports.open77_groundcircle:create({
            id = activeCircleId,
            position = pos,
            radius = 3.0,
            maxDistance = 90.0,
            style = "dashed",
            color = "#FF7A2F",
        })
    end)
end

local function ensureVehicleContextEntries()
    if registeredContext or not CivJobsClient.Context then
        return
    end
    registeredContext = true

    CivJobsClient.Context.registerEntry("civjobs_industrial_tow", {
        label = "Hook / Recover Vehicle",
        target = "vehicle",
        onSelect = function(vehicleId)
            if Open77 and Open77.net and Open77.net.emitServer then
                Open77.net.emitServer("civjobs:industrial:winchHook", { vehicleId = vehicleId })
            end
        end,
    })

    CivJobsClient.Context.registerEntry("civjobs_industrial_refuel", {
        label = "Roadside Refuel",
        target = "vehicle",
        onSelect = function(vehicleId)
            if Open77 and Open77.net and Open77.net.emitServer then
                Open77.net.emitServer("civjobs:industrial:refuel", { vehicleId = vehicleId })
            end
        end,
    })
end

local function pickActiveTarget(indState)
    if not indState then return nil, nil end

    local rec = indState.activeRecovery
    if rec then
        if rec.status == "loaded" and rec.depotPos then
            return "rec_depot:" .. tostring(rec.callId), rec.depotPos
        elseif rec.pickupPos then
            return "rec_pickup:" .. tostring(rec.callId), rec.pickupPos
        end
    end

    local route = indState.activeRoute
    if route then
        for _, stop in ipairs(route.stops or {}) do
            if not (route.collectedStops and route.collectedStops[stop.id]) and stop.pos then
                return "san_stop:" .. tostring(route.runId) .. ":" .. tostring(stop.id), stop.pos
            end
        end
        if (route.bags or 0) > 0 and route.reclamationPos then
            return "san_tip:" .. tostring(route.runId), route.reclamationPos
        end
    end

    return nil, nil
end

function IndClient.onStateSync(state)
    local shift = type(state) == "table" and state.shift or nil
    if shift and shift.status == "active" and shift.job_id == "industrial" then
        ensureVehicleContextEntries()
        local indState = state.phase3 and state.phase3.industrial
        local targetKey, targetPos = pickActiveTarget(indState)
        if targetKey and targetPos then
            if targetKey ~= lastTargetKey then
                lastTargetKey = targetKey
                if CivJobsClient.MapBlips then
                    CivJobsClient.MapBlips.focusLocation(targetPos)
                end
                setMarker(targetPos)
            end
        else
            lastTargetKey = nil
            clearMarker()
        end
    else
        lastTargetKey = nil
        clearMarker()
    end
end

function IndClient.cleanup()
    lastTargetKey = nil
    clearMarker()
end
