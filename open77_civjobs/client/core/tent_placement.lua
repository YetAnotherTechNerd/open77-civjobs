-- Client Tent Placement Helper: samples local character position/heading and sends deploy/pack requests.

CivJobsClient = CivJobsClient or {}
CivJobsClient.TentPlacement = CivJobsClient.TentPlacement or {}

local TP = CivJobsClient.TentPlacement
local U = CivJobsUtil

function TP.getLocalTransform()
    if Open77 and Open77.character and type(Open77.character.state) == "function" then
        local ok, st = pcall(Open77.character.state)
        if ok and type(st) == "table" and st.position then
            return st.position, tonumber(st.yaw) or 0.0
        end
    end
    return nil, 0.0
end

function TP.findNearestZone(pos)
    if not pos then return nil end
    for _, zone in ipairs(CivJobsLocations.vendorZones or {}) do
        if zone.center and zone.radius and U.pointInCircle(pos, zone.center, zone.radius) then
            return zone
        end
    end
    return nil
end

function TP.requestDeploy(shopName, jobId)
    local pos, yaw = TP.getLocalTransform()
    if not pos then
        CivJobsClient.Notifications.show("error", "Tent Placement", "Character position is not ready yet.")
        return false
    end
    local targetPos = U.offsetFromYaw(pos, yaw, 2.0, 0.0, 0.0)
    local zone = TP.findNearestZone(targetPos)
    if not zone then
        CivJobsClient.Notifications.show("warning", "Outside Vendor Zone", "Move inside an approved vendor plaza to pitch your tent.")
        return false
    end
    if Open77 and Open77.net and type(Open77.net.emitServer) == "function" then
        Open77.net.emitServer("civjobs:stall:deploy", {
            jobId = jobId,
            pos = targetPos,
            yaw = yaw,
            shopName = shopName,
        })
        return true
    end
    return false
end

function TP.requestPack(stallId)
    if Open77 and Open77.net and type(Open77.net.emitServer) == "function" then
        Open77.net.emitServer("civjobs:stall:pack", { stallId = stallId })
        return true
    end
    return false
end
