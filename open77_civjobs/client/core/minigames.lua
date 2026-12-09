-- Client Minigame Host Bridge: opens WebUI minigame overlay, manages focus holder, and submits results.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Minigames = CivJobsClient.Minigames or {}

local MG = CivJobsClient.Minigames
local activeToken = nil

function MG.openChallenge(challenge, sendToPage, setFocusHolder)
    if type(challenge) ~= "table" or not challenge.token then
        return false
    end
    activeToken = challenge.token
    if setFocusHolder then
        setFocusHolder("minigame", true)
    end
    if sendToPage then
        sendToPage("civjobs:minigame", {
            action = "open",
            challenge = challenge,
        })
    end
    return true
end

function MG.handleSubmit(payload, setFocusHolder)
    if setFocusHolder then
        setFocusHolder("minigame", false)
    end
    local token = (type(payload) == "table" and payload.token) or activeToken
    activeToken = nil
    if not token then return end
    if Open77 and Open77.net and type(Open77.net.emitServer) == "function" then
        Open77.net.emitServer("civjobs:minigame:submit", {
            token = token,
            score = payload and payload.score or 0,
            completed = payload and payload.completed ~= false,
            elapsedSec = payload and payload.elapsedSec or 0,
        })
    end
end

function MG.cancel(sendToPage, setFocusHolder)
    if activeToken then
        activeToken = nil
        if sendToPage then
            sendToPage("civjobs:minigame", { action = "close" })
        end
    end
    if setFocusHolder then
        setFocusHolder("minigame", false)
    end
end
