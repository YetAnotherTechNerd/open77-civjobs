-- Client Context Menu Integration: registers ALT+click context targets cleanly when open77_contextmenu runs.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Context = CivJobsClient.Context or {}

local Ctx = CivJobsClient.Context
local registeredIds = {}

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

function Ctx.init()
    -- Phase 0 registers clean teardown hooks; Phase 1-3 job tracks register player/vehicle actions here.
    registeredIds = {}
end

function Ctx.registerEntry(id, spec)
    if not isResourceRunning("open77_contextmenu") or not (exports and exports.open77_contextmenu) then
        return false
    end
    local ok = pcall(function()
        exports.open77_contextmenu:register(id, spec)
    end)
    if ok then
        registeredIds[#registeredIds + 1] = id
    end
    return ok
end

function Ctx.cleanup()
    if isResourceRunning("open77_contextmenu") and exports and exports.open77_contextmenu then
        for _, id in ipairs(registeredIds) do
            pcall(function() exports.open77_contextmenu:unregister(id) end)
        end
    end
    registeredIds = {}
end
