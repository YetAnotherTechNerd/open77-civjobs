-- Client Notifications Wrapper: delegates to open77_notifications when available.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Notifications = CivJobsClient.Notifications or {}

local N = CivJobsClient.Notifications

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

function N.show(kind, title, message, durationMs)
    local msg = tostring(message or "")
    local ttl = tonumber(durationMs) or 4500

    if isResourceRunning("open77_notifications") and exports and exports.open77_notifications then
        local ok = pcall(function()
            exports.open77_notifications:show({
                kind = kind or "info",
                title = title or "CivJobs",
                message = msg,
                durationMs = ttl,
                position = "top_right",
            })
        end)
        if ok then return true end
    end

    if Open77 and Open77.chat and type(Open77.chat.addMessage) == "function" then
        pcall(Open77.chat.addMessage, ("[%s] %s"):format(tostring(title or "CivJobs"), msg))
    else
        print(("[open77_civjobs] [%s] %s: %s"):format(tostring(kind or "info"), tostring(title or "CivJobs"), msg))
    end
    return true
end
