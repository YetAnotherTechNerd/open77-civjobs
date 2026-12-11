-- Client Main Entry for open77_civjobs: WebUI SPA lifecycle, focus ledger, keybinds, and RPC routing.

CivJobsClient = CivJobsClient or {}

local page = nil
local pageReady = false
local focusHolders = {}
local focusActive = false
local latestState = nil
local pendingMessages = {}

local function syncFocus()
    local wantFocus = next(focusHolders) ~= nil
    if not page then
        focusActive = false
        return
    end
    if wantFocus ~= focusActive then
        focusActive = wantFocus
        pcall(function()
            page:setFocus(wantFocus, wantFocus)
        end)
    end
end

local function setFocusHolder(holder, active)
    if active then
        focusHolders[holder] = true
    else
        focusHolders[holder] = nil
    end
    syncFocus()
end

local function clearAllFocus()
    focusHolders = {}
    syncFocus()
end

local function sendToPage(channel, payload)
    if page and pageReady then
        pcall(function()
            page:send(channel, payload)
        end)
    else
        pendingMessages[#pendingMessages + 1] = { channel = channel, payload = payload }
    end
end

local function flushPending()
    if not (page and pageReady) then return end
    local queued = pendingMessages
    pendingMessages = {}
    for _, msg in ipairs(queued) do
        pcall(function()
            page:send(msg.channel, msg.payload)
        end)
    end
end

local function openPanel(panelName)
    if panelName ~= "agency" and panelName ~= "merchant" then
        return
    end
    setFocusHolder("agency", panelName == "agency")
    setFocusHolder("merchant", panelName == "merchant")
    sendToPage("civjobs:ui", { action = "open", panel = panelName })
    if Open77 and Open77.net and type(Open77.net.emitServer) == "function" then
        Open77.net.emitServer("civjobs:agency:requestState", panelName)
    end
end

local function closePanels()
    setFocusHolder("agency", false)
    setFocusHolder("merchant", false)
    sendToPage("civjobs:ui", { action = "close" })
end

local function onWebUiEvent(ev)
    if type(ev) ~= "table" then return end
    local t = ev.type

    if t == "ready" then
        pageReady = true
        flushPending()
        if Open77 and Open77.net and type(Open77.net.emitServer) == "function" then
            Open77.net.emitServer("civjobs:agency:requestState")
        end
        return
    end

    if t == "close" then
        closePanels()
        return
    end

    if t == "clockIn" then
        Open77.net.emitServer("civjobs:duty:clockIn", { jobId = ev.jobId })
    elseif t == "clockOut" then
        Open77.net.emitServer("civjobs:duty:clockOut")
    elseif t == "deployTent" then
        CivJobsClient.TentPlacement.requestDeploy(ev.shopName, ev.jobId)
    elseif t == "packTent" then
        CivJobsClient.TentPlacement.requestPack(ev.stallId)
    elseif t == "setRetailPrice" then
        Open77.net.emitServer("civjobs:stall:setPrice", ev)
    elseif t == "catalogPage" then
        Open77.net.emitServer("civjobs:merchant:catalogPage", ev)
    elseif t == "createOrder" then
        Open77.net.emitServer("civjobs:supply:createOrder", ev)
    elseif t == "unpackOrder" then
        Open77.net.emitServer("civjobs:supply:unpackOrder", ev)
    elseif t == "selfPickupOrder" then
        Open77.net.emitServer("civjobs:supply:selfPickup", ev)
    elseif t == "cancelOrder" then
        Open77.net.emitServer("civjobs:supply:cancelOrder", ev)
    elseif t == "spawnFleet" then
        Open77.net.emitServer("civjobs:fleet:spawn", ev)
    elseif t == "returnFleet" then
        Open77.net.emitServer("civjobs:fleet:return")
    elseif t == "startMinigame" then
        Open77.net.emitServer("civjobs:minigame:start", ev)
    elseif t == "submitMinigame" then
        CivJobsClient.Minigames.handleSubmit(ev, setFocusHolder)
    elseif t == "cancelMinigame" then
        CivJobsClient.Minigames.cancel(sendToPage, setFocusHolder)
    elseif t == "requestNpcClient" then
        Open77.net.emitServer("civjobs:npc:requestClient")
    elseif t == "serveNpcClient" then
        Open77.net.emitServer("civjobs:npc:serveClient", ev)
    elseif t == "dismissNpcClient" then
        Open77.net.emitServer("civjobs:npc:dismissClient")
    elseif t == "sfCook" then
        Open77.net.emitServer("civjobs:streetfood:cookStart", ev)
    elseif t == "sfServeNpc" then
        Open77.net.emitServer("civjobs:streetfood:serveNpc", ev)
    elseif t == "sfCatering" then
        Open77.net.emitServer("civjobs:streetfood:catering", ev)
    elseif t == "stylistLookbookPage" then
        Open77.net.emitServer("civjobs:stylist:lookbookPage", ev)
    elseif t == "stylistPreview" then
        Open77.net.emitServer("civjobs:stylist:preview", ev)
    elseif t == "stylistTailor" then
        Open77.net.emitServer("civjobs:stylist:tailorStart", ev)
    elseif t == "stylistOffer" then
        Open77.net.emitServer("civjobs:stylist:submitOffer", ev)
    elseif t == "stylistEndSession" then
        Open77.net.emitServer("civjobs:stylist:endSession", ev)
    elseif t == "retStart" then
        Open77.net.emitServer("civjobs:retrieval:start", ev)
    elseif t == "retLoad" then
        Open77.net.emitServer("civjobs:retrieval:load", ev)
    elseif t == "retComplete" then
        Open77.net.emitServer("civjobs:retrieval:complete", ev)
    elseif t == "delStart" then
        Open77.net.emitServer("civjobs:delivery:start", ev)
    elseif t == "delHandOff" then
        Open77.net.emitServer("civjobs:delivery:handoff", ev)
    elseif t == "delComplete" then
        Open77.net.emitServer("civjobs:delivery:complete", ev)
    elseif t == "utilClaim" then
        Open77.net.emitServer("civjobs:utility:claim", ev)
    elseif t == "utilCalibrate" then
        Open77.net.emitServer("civjobs:utility:calibrate", ev)
    elseif t == "utilSyncBreaker" then
        Open77.net.emitServer("civjobs:utility:syncBreaker", ev)
    elseif t == "cabToggleAvail" then
        Open77.net.emitServer("civjobs:cab:setAvailable", ev)
    elseif t == "cabAcceptHail" then
        Open77.net.emitServer("civjobs:cab:acceptHail", ev)
    elseif t == "cabStartMeter" then
        Open77.net.emitServer("civjobs:cab:startMeter", ev)
    elseif t == "cabCompleteRide" then
        Open77.net.emitServer("civjobs:cab:completeRide", ev)
    elseif t == "cabCancelRide" then
        Open77.net.emitServer("civjobs:cab:cancelRide", ev)
    elseif t == "indStartSanitation" then
        Open77.net.emitServer("civjobs:industrial:startSanitation", ev)
    elseif t == "indCollectDumpster" then
        Open77.net.emitServer("civjobs:industrial:collectDumpster", ev)
    elseif t == "indTipWaste" then
        Open77.net.emitServer("civjobs:industrial:tipWaste", ev)
    elseif t == "indSalvageCut" then
        Open77.net.emitServer("civjobs:industrial:salvageCut", ev)
    elseif t == "indSellScrap" then
        Open77.net.emitServer("civjobs:industrial:sellScrap", ev)
    elseif t == "indRepairTool" then
        Open77.net.emitServer("civjobs:industrial:repairTool", ev)
    elseif t == "indClaimRecovery" then
        Open77.net.emitServer("civjobs:industrial:claimRecovery", ev)
    elseif t == "indWinchHook" then
        Open77.net.emitServer("civjobs:industrial:winchHook", ev)
    elseif t == "indDeliverRecovery" then
        Open77.net.emitServer("civjobs:industrial:deliverRecovery", ev)
    elseif t == "indRefuel" then
        Open77.net.emitServer("civjobs:industrial:refuel", ev)
    elseif t == "focusZone" and ev.pos then
        CivJobsClient.MapBlips.focusLocation(ev.pos)
    end
end

local function createWebUiSurface()
    local webui = Open77 and Open77.webui
    if not webui or type(webui.create) ~= "function" then
        return
    end
    local ok, created, reason = pcall(webui.create, {
        entry = "web/index.html",
        layer = "hud",
        transparent = true,
        visible = true,
    })
    if ok and created then
        page = created
        pcall(function()
            page:on("civjobs:event", onWebUiEvent)
        end)
    else
        print("[open77_civjobs] failed to create WebUI surface: " .. tostring(reason or created))
    end
end

local function registerNetListeners()
    if not (Open77 and Open77.net and type(Open77.net.on) == "function") then
        return
    end

    Open77.net.on("civjobs:state:sync", function(state)
        latestState = state
        sendToPage("civjobs:state", state)
        if CivJobsClient.Jobs then
            for _, mod in pairs(CivJobsClient.Jobs) do
                if type(mod) == "table" and type(mod.onStateSync) == "function" then
                    pcall(mod.onStateSync, state)
                end
            end
        end
        if type(state) == "table" and state.openPanel then
            openPanel(state.openPanel)
        end
    end)

    Open77.net.on("civjobs:stylist:lookbookResult", function(pageData)
        sendToPage("civjobs:lookbook", pageData)
    end)

    Open77.net.on("civjobs:merchant:catalogPageResult", function(pageData)
        sendToPage("civjobs:catalog", pageData)
    end)

    Open77.net.on("civjobs:notify", function(note)
        if type(note) == "table" then
            CivJobsClient.Notifications.show(note.kind, note.title, note.message)
        end
    end)

    Open77.net.on("civjobs:tent:requestDeploy", function(data)
        CivJobsClient.TentPlacement.requestDeploy(type(data) == "table" and data.shopName or nil)
    end)

    Open77.net.on("civjobs:minigame:open", function(challenge)
        CivJobsClient.Minigames.openChallenge(challenge, sendToPage, setFocusHolder)
    end)

    Open77.net.on("civjobs:minigame:result", function(res)
        sendToPage("civjobs:minigame", { action = "result", payload = res })
    end)
end

local function registerKeybindsAndCommands()
    if Open77 and Open77.input and type(Open77.input.registerKeyMapping) == "function" then
        pcall(Open77.input.registerKeyMapping, {
            id = "civjobs_agency",
            name = "Open77 CivJobs: Job Agency",
            key = CivJobsConfig.ui.agencyKey or "F6",
            onPressed = function()
                if focusHolders.agency then
                    closePanels()
                else
                    openPanel("agency")
                end
            end,
        })
        pcall(Open77.input.registerKeyMapping, {
            id = "civjobs_merchant",
            name = "Open77 CivJobs: Merchant Dashboard",
            key = CivJobsConfig.ui.merchantKey or "F7",
            onPressed = function()
                if focusHolders.merchant then
                    closePanels()
                else
                    openPanel("merchant")
                end
            end,
        })
    end

    if type(RegisterCommand) == "function" then
        RegisterCommand("civjobs_ui", function()
            openPanel("agency")
        end, false)
        RegisterCommand("civjobs_merchant", function()
            openPanel("merchant")
        end, false)
    end
end

if type(AddEventHandler) == "function" then
    AddEventHandler("onClientResourceStart", function(resName)
        if type(GetCurrentResourceName) == "function" and resName ~= GetCurrentResourceName() then
            return
        end
        createWebUiSurface()
        registerNetListeners()
        registerKeybindsAndCommands()
        CivJobsClient.Context.init()
        CivJobsClient.MapBlips.setupStaticZones()
    end)

    AddEventHandler("civjobs:world:openAgency", function()
        openPanel("agency")
    end)

    AddEventHandler("onClientResourceStop", function(resName)
        if type(GetCurrentResourceName) == "function" and resName ~= GetCurrentResourceName() then
            return
        end
        clearAllFocus()
        if Open77 and Open77.input and type(Open77.input.unregisterKeyMapping) == "function" then
            pcall(Open77.input.unregisterKeyMapping, "civjobs_agency")
            pcall(Open77.input.unregisterKeyMapping, "civjobs_merchant")
        end
        CivJobsClient.Context.cleanup()
        CivJobsClient.MapBlips.cleanup()
        if CivJobsClient.Jobs then
            for _, mod in pairs(CivJobsClient.Jobs) do
                if type(mod) == "table" and type(mod.cleanup) == "function" then
                    pcall(mod.cleanup)
                end
            end
        end
    end)
end
