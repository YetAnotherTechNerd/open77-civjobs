-- Client Map, Vendor Zone Ground Circles, and World UI Prompts.

CivJobsClient = CivJobsClient or {}
CivJobsClient.MapBlips = CivJobsClient.MapBlips or {}

local MB = CivJobsClient.MapBlips
local createdCircles = {}
local createdWorldPrompts = {}

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

function MB.setupStaticZones()
    MB.cleanup()

    if isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
        for _, zone in ipairs(CivJobsLocations.vendorZones or {}) do
            if zone.center and zone.radius then
                local id = "civjobs_zone_" .. tostring(zone.id)
                local ok = pcall(function()
                    exports.open77_groundcircle:create({
                        id = id,
                        position = zone.center,
                        radius = zone.radius,
                        maxDistance = 120.0,
                        style = "dashed",
                        color = "#22D8E2",
                    })
                end)
                if ok then
                    createdCircles[#createdCircles + 1] = id
                end
            end
        end
    end

    if isResourceRunning("open77_worldui") and exports and exports.open77_worldui then
        for jobId, depot in pairs(CivJobsLocations.jobDepots or {}) do
            local cfg = CivJobsConfig.jobs[jobId]
            if cfg and cfg.enabled and depot.pos then
                local id = "civjobs_depot_" .. tostring(jobId)
                local ok = pcall(function()
                    exports.open77_worldui:create({
                        id = id,
                        position = depot.pos,
                        label = depot.label or cfg.label,
                        description = "Open Job Agency (F6)",
                        key = "E",
                        maxDistance = 4.0,
                        event = "civjobs:world:openAgency",
                    })
                end)
                if ok then
                    createdWorldPrompts[#createdWorldPrompts + 1] = id
                end
            end
        end
    end
end

function MB.focusLocation(pos)
    if type(pos) ~= "table" then return false end
    if Open77 and Open77.map and type(Open77.map.focus) == "function" then
        pcall(Open77.map.focus, { x = pos.x, y = pos.y, z = pos.z or 0 })
        return true
    end
    return false
end

function MB.cleanup()
    if isResourceRunning("open77_groundcircle") and exports and exports.open77_groundcircle then
        for _, id in ipairs(createdCircles) do
            pcall(function() exports.open77_groundcircle:remove(id) end)
        end
    end
    createdCircles = {}

    if isResourceRunning("open77_worldui") and exports and exports.open77_worldui then
        for _, id in ipairs(createdWorldPrompts) do
            pcall(function() exports.open77_worldui:remove(id) end)
        end
    end
    createdWorldPrompts = {}
end
