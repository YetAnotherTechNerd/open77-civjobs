-- Client Track 1: Street Food Stand context menu hook & counter helper.

CivJobsClient = CivJobsClient or {}
CivJobsClient.Jobs = CivJobsClient.Jobs or {}

local SFClient = {}
CivJobsClient.Jobs.StreetFood = SFClient

function SFClient.onStateSync(state)
    if not CivJobsClient.Context then return end
    local shift = type(state) == "table" and state.shift or nil
    if shift and shift.status == "active" and shift.job_id == "streetfood" then
        CivJobsClient.Context.registerEntry("civjobs_sf_serve", {
            label = "Serve Pass-Tray Dish",
            target = "player",
            onSelect = function(targetPlayerId)
                local phase1 = state.phase1 and state.phase1.streetfood
                local tray = phase1 and phase1.passTray or {}
                if tray[1] and Open77 and Open77.net and Open77.net.emitServer then
                    Open77.net.emitServer("civjobs:streetfood:servePlayer", {
                        targetId = targetPlayerId,
                        trayEntryId = tray[1].trayEntryId,
                        tip = 0,
                    })
                end
            end,
        })
    end
end
