-- Client Track 6: Cab / Chauffeur waypoint hail & driver GPS sync.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local CabClient = {}
CivJobsClient.Jobs.Cab = CabClient

local lastRideId = nil
local lastStatus = nil

function CabClient.requestHailWithWaypoint(destLabel)
    local destPos = nil
    if Open77 and Open77.map and type(Open77.map.getWaypoint) == "function" then
        local ok, wp = pcall(Open77.map.getWaypoint)
        if ok and type(wp) == "table" and wp.position then
            destPos = wp.position
        end
    end
    if Open77 and Open77.net and type(Open77.net.emitServer) == "function" then
        Open77.net.emitServer("civjobs:cab:hail", {
            destPos = destPos,
            destLabel = destLabel,
        })
        return true
    end
    return false
end

function CabClient.onStateSync(state)
    local cabState = type(state) == "table" and state.phase2 and state.phase2.cab
    local ride = cabState and cabState.activeRide
    if ride then
        if ride.rideId ~= lastRideId or ride.status ~= lastStatus then
            lastRideId = ride.rideId
            lastStatus = ride.status
            local target = (ride.status == "in_progress") and ride.destPos or ride.pickupPos
            if target and CivJobsClient.MapBlips then
                CivJobsClient.MapBlips.focusLocation(target)
            end
        end
    else
        lastRideId = nil
        lastStatus = nil
    end
end
