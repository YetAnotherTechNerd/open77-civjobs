-- Server Main Entry for open77_civjobs: boot, network RPCs, state sync, commands, exports, and cleanup.

CivJobs = CivJobs or {}

local U = CivJobsUtil
local Bridges = CivJobs.Bridges
local Core = CivJobs.Core

local tickRunning = false

local function safeNotify(playerId, kind, title, message)
    if Open77 and Open77.net and type(Open77.net.emitClient) == "function" then
        pcall(Open77.net.emitClient, "civjobs:notify", playerId, {
            kind = kind or "info",
            title = title or "CivJobs",
            message = message or "",
        })
    end
end

local function buildJobsSnapshot(playerId)
    local list = {}
    local repAll = Core.Reputation.getAllReputation(playerId)
    for _, jobId in ipairs(CivJobsConfig.jobOrder) do
        local cfg = CivJobsConfig.jobs[jobId]
        local eligible, reason = Bridges.JobsIdentity.isEligible(playerId, jobId)
        local rep = repAll[jobId] or {}
        list[#list + 1] = {
            id = cfg.id,
            label = cfg.label,
            category = cfg.category,
            description = cfg.description,
            icon = cfg.icon,
            paycheckBase = cfg.paycheckBase,
            supportsTent = cfg.supportsTent,
            eligible = eligible,
            ineligibleReason = reason,
            fleetTiers = cfg.fleetTiers or {},
            completedJobs = rep.completed_jobs or 0,
            cancelledJobs = rep.cancelled_jobs or 0,
            ratingAvg = rep.rating_avg or 5.0,
            ratingCount = rep.rating_count or 0,
            reliabilityPct = rep.reliability_pct or 100,
            reputationTier = rep.tier or "new",
            reputationBadge = rep.badge or "New",
        }
    end
    return list
end

local function buildPlayerState(playerId)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return {} end
    local charKey = Bridges.JobsIdentity.getCharacterKey(pid)
    local shift = Core.Duty.getShift(pid)
    local activeTent = Core.Stalls.getPlayerActiveTent(pid)
    local merchantStall = activeTent or Core.Stalls.getPlayerStall(pid, shift and shift.job_id or nil)
    local inventory = merchantStall and Core.Stalls.getInventory(merchantStall.stall_id) or {}
    local orders = Bridges.JobsIdentity.getCharacterKey(pid)
        and Core.SupplyChain.getOrders({ merchantKey = charKey })
        or {}

    return {
        playerId = pid,
        displayName = Bridges.JobsIdentity.getDisplayName(pid, pid),
        backend = Bridges.Persistence.getBackend(),
        bridgeModes = {
            economy = Bridges.Economy.getMode(),
            jobs = Bridges.JobsIdentity.getMode(),
            inventory = Bridges.InventoryNeeds.getMode(),
            wardrobe = Bridges.Wardrobe.getMode(),
        },
        balance = {
            cash = Bridges.Economy.getBalance(pid, "cash"),
            bank = Bridges.Economy.getBalance(pid, "bank"),
        },
        shift = shift,
        workEpoch = Core.Duty.getWorkEpoch(pid),
        jobs = buildJobsSnapshot(pid),
        activeTent = activeTent,
        merchantStall = merchantStall,
        stallInventory = inventory,
        supplyOrders = orders,
        fleetVehicle = Core.Fleet.getPlayerVehicle(pid),
        activeNpcClient = Core.NpcClientele.getActiveClient(pid),
        vendorZones = CivJobsLocations.vendorZones,
        infiniteStock = CivJobsConfig.stalls.infiniteStock == true,
        accessibilityMode = CivJobsConfig.minigames.accessibilityMode == true,
    }
end

local function syncPlayerState(playerId, openPanel)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return end
    if Open77 and Open77.net and type(Open77.net.emitClient) == "function" then
        local payload = buildPlayerState(pid)
        payload.openPanel = openPanel
        pcall(Open77.net.emitClient, "civjobs:state:sync", pid, payload)
    end
end

-- =========================================================================
-- Network RPC Handlers
-- =========================================================================

local function registerNetHandlers()
    if not (Open77 and Open77.net and type(Open77.net.on) == "function") then
        return
    end

    Open77.net.on("civjobs:agency:requestState", function(openPanel)
        syncPlayerState(source, openPanel)
    end)

    Open77.net.on("civjobs:duty:clockIn", function(payload)
        local pid = source
        local jobId = type(payload) == "table" and payload.jobId or payload
        local ok, res = Core.Duty.clockIn(pid, jobId)
        if not ok then
            safeNotify(pid, "error", "Clock In Failed", tostring(res))
        else
            local job = CivJobsConfig.jobs[jobId]
            safeNotify(pid, "success", "On Duty", "Clocked in as " .. (job and job.label or tostring(jobId)))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:duty:clockOut", function()
        local pid = source
        local ok, res = Core.Duty.clockOut(pid, "manual")
        if ok then
            safeNotify(pid, "info", "Off Duty", "Shift ended cleanly.")
        else
            safeNotify(pid, "warning", "Clock Out", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stall:deploy", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local shift = Core.Duty.getShift(pid)
        local jobId = req.jobId or (shift and shift.job_id) or "streetfood"
        local ok, res = Core.Stalls.deployTent(pid, jobId, req.pos, req.yaw, req.shopName)
        if ok then
            safeNotify(pid, "success", "Tent Deployed", ("Shop '%s' is open."):format(res.shop_name))
        else
            safeNotify(pid, "error", "Tent Placement", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stall:pack", function(payload)
        local pid = source
        local stallId = type(payload) == "table" and payload.stallId or nil
        local ok, res = Core.Stalls.packTent(pid, stallId, "manual")
        if ok then
            safeNotify(pid, "info", "Tent Packed", "Tent packed. Rack & pantry stock saved.")
        else
            safeNotify(pid, "warning", "Tent Pack", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stall:setPrice", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = Core.Stalls.setRetailPrice(pid, payload.stallId, payload.itemType, payload.itemRecord, payload.price)
        if ok then
            safeNotify(pid, "success", "Price Updated", ("New retail price: $%d"):format(res))
        else
            safeNotify(pid, "error", "Price Update", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:merchant:catalogPage", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local pageData = CivJobsCatalogue.queryWholesale(
            req.category,
            { search = req.search, slot = req.slot, style = req.style },
            req.page or 1,
            math.min(tonumber(req.pageSize) or CivJobsConfig.ui.cataloguePageSize or 64, 64)
        )
        pcall(Open77.net.emitClient, "civjobs:merchant:catalogPageResult", pid, pageData)
    end)

    Open77.net.on("civjobs:supply:createOrder", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = Core.SupplyChain.createOrder(pid, payload.stallId, payload.category, payload.items)
        if ok then
            safeNotify(pid, "success", "Wholesale Order Placed", ("Order %s queued for retrieval."):format(res.order_id))
        else
            safeNotify(pid, "error", "Order Failed", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:supply:unpackOrder", function(payload)
        local pid = source
        local orderId = type(payload) == "table" and payload.orderId or payload
        local ok, res = Core.SupplyChain.unpackOrder(pid, orderId)
        if ok then
            safeNotify(pid, "success", "Crate Unpacked", "Inventory added to your stall.")
        else
            safeNotify(pid, "warning", "Unpack Failed", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:supply:selfPickup", function(payload)
        local pid = source
        local orderId = type(payload) == "table" and payload.orderId or payload
        local ok, res = Core.SupplyChain.selfPickupOrder(pid, orderId)
        if ok then
            safeNotify(pid, "success", "Self-Pickup Complete", "Order unpacked & delivery fee refunded.")
        else
            safeNotify(pid, "warning", "Self-Pickup", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:supply:cancelOrder", function(payload)
        local pid = source
        local orderId = type(payload) == "table" and payload.orderId or payload
        local ok, res = Core.SupplyChain.cancelOrder(pid, orderId, "merchant_cancel")
        if ok then
            safeNotify(pid, "info", "Order Cancelled", "Escrow refunded.")
        else
            safeNotify(pid, "warning", "Cancel Failed", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:fleet:spawn", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local shift = Core.Duty.getShift(pid)
        local jobId = req.jobId or (shift and shift.job_id)
        local ok, res = Core.Fleet.spawnFleetVehicle(pid, jobId, req.tierIndex or 1)
        if ok then
            safeNotify(pid, "success", "Fleet Dispatched", ("%s [%s] ready."):format(res.label, res.plate))
        else
            safeNotify(pid, "error", "Fleet Dispatch", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:fleet:return", function()
        local pid = source
        local ok, res = Core.Fleet.returnFleetVehicle(pid, 1.0)
        if ok then
            safeNotify(pid, "info", "Fleet Returned", ("Deposit refunded: $%d"):format(res.refund or 0))
        else
            safeNotify(pid, "warning", "Fleet Return", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:minigame:start", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, challenge = Core.Minigames.issueChallenge(pid, req.gameType or "grill", req.context)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, challenge)
        else
            safeNotify(pid, "error", "Minigame", tostring(challenge))
        end
    end)

    Open77.net.on("civjobs:minigame:submit", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = Core.Minigames.verifyResult(pid, payload.token, payload)
        if ok then
            safeNotify(pid, res.passed and "success" or "warning", "Skill Check",
                ("Result: %s (%d/100)"):format(tostring(res.tier), res.score))
        else
            safeNotify(pid, "error", "Skill Check", tostring(res))
        end
        pcall(Open77.net.emitClient, "civjobs:minigame:result", pid, { ok = ok, result = res })
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:pos:respond", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = Core.POS.respondOffer(pid, payload.offerId, payload.accepted == true)
        if ok then
            safeNotify(pid, "info", "Point of Sale", "Offer " .. tostring(res.status))
        else
            safeNotify(pid, "error", "Point of Sale", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:rating:submit", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = Core.Reputation.recordRating(pid, payload.targetId, payload.jobId, payload.score, payload.opId, payload.tag)
        if ok then
            safeNotify(pid, "success", "Rating Submitted", "Thank you for rating this service.")
        else
            safeNotify(pid, "warning", "Rating", tostring(res))
        end
    end)

    Open77.net.on("civjobs:npc:requestClient", function()
        local pid = source
        local ok, res = Core.NpcClientele.spawnForWorker(pid, { force = true })
        if ok then
            safeNotify(pid, "info", "NPC Client", res.summary)
        else
            safeNotify(pid, "warning", "NPC Client", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:npc:serveClient", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = Core.NpcClientele.serveClient(pid, req.clientId, req)
        if ok then
            safeNotify(pid, "success", "NPC Client Served",
                ("+$%d (incl. $%d tip)"):format(res.total, res.tip))
        else
            safeNotify(pid, "warning", "NPC Client", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:npc:dismissClient", function()
        local pid = source
        local ok, res = Core.NpcClientele.dismissClient(pid, "manual")
        if ok then
            safeNotify(pid, "info", "NPC Client", "Client dismissed.")
        else
            safeNotify(pid, "warning", "NPC Client", tostring(res))
        end
        syncPlayerState(pid)
    end)
end

-- =========================================================================
-- Commands (/civjobs)
-- =========================================================================

local function registerCommands()
    if type(RegisterCommand) ~= "function" then return end

    RegisterCommand("civjobs", function(source, args)
        local pid = tonumber(source)
        local sub = args and args[1] and tostring(args[1]):lower() or "agency"

        if pid == 0 then
            print(("[open77_civjobs] backend=%s economy=%s jobs=%s"):format(
                Bridges.Persistence.getBackend(),
                Bridges.Economy.getMode(),
                Bridges.JobsIdentity.getMode()
            ))
            return
        end

        if sub == "agency" or sub == "ui" then
            syncPlayerState(pid, "agency")
        elseif sub == "merchant" or sub == "shop" then
            syncPlayerState(pid, "merchant")
        elseif sub == "clockin" then
            local jobId = args[2] and tostring(args[2]):lower() or "streetfood"
            local ok, res = Core.Duty.clockIn(pid, jobId)
            safeNotify(pid, ok and "success" or "error", "Clock In", ok and ("Active: " .. jobId) or tostring(res))
            syncPlayerState(pid)
        elseif sub == "clockout" then
            local ok, res = Core.Duty.clockOut(pid, "command")
            safeNotify(pid, ok and "info" or "warning", "Clock Out", ok and "Off duty." or tostring(res))
            syncPlayerState(pid)
        elseif sub == "tent" then
            local action = args[2] and tostring(args[2]):lower() or "deploy"
            if action == "pack" then
                local ok, res = Core.Stalls.packTent(pid, nil, "command")
                safeNotify(pid, ok and "info" or "warning", "Tent Pack", ok and "Tent packed." or tostring(res))
                syncPlayerState(pid)
            else
                local name = table.concat(args, " ", 3)
                if Open77 and Open77.net and type(Open77.net.emitClient) == "function" then
                    pcall(Open77.net.emitClient, "civjobs:tent:requestDeploy", pid, { shopName = name ~= "" and name or nil })
                end
            end
        elseif sub == "rate" then
            local targetId = tonumber(args[2])
            local score = tonumber(args[3])
            local opId = args[4] or U.generateId("cmdrate")
            local shift = targetId and Core.Duty.getShift(targetId)
            local jobId = (shift and shift.job_id) or (args[5]) or "cab"
            local tag = args[6]
            local ok, res = Core.Reputation.recordRating(pid, targetId, jobId, score, opId, tag)
            safeNotify(pid, ok and "success" or "warning", "Rating", ok and "Submitted." or tostring(res))
        elseif sub == "npc" then
            local action = args[2] and tostring(args[2]):lower() or "spawn"
            if action == "serve" then
                local ok, res = Core.NpcClientele.serveClient(pid, nil, { minigameTier = args[3] or "standard" })
                safeNotify(pid, ok and "success" or "warning", "NPC Client", ok and ("Served +$" .. tostring(res.total)) or tostring(res))
            elseif action == "dismiss" then
                local ok, res = Core.NpcClientele.dismissClient(pid, "command")
                safeNotify(pid, ok and "info" or "warning", "NPC Client", ok and "Dismissed." or tostring(res))
            else
                local ok, res = Core.NpcClientele.spawnForWorker(pid, { force = true })
                safeNotify(pid, ok and "info" or "warning", "NPC Client", ok and res.summary or tostring(res))
            end
            syncPlayerState(pid)
        elseif sub == "status" then
            local shift = Core.Duty.getShift(pid)
            local tent = Core.Stalls.getPlayerActiveTent(pid)
            local msg = ("Backend: %s | Duty: %s | Epoch: %d | Tent: %s"):format(
                Bridges.Persistence.getBackend(),
                shift and shift.job_id or "off-duty",
                Core.Duty.getWorkEpoch(pid),
                tent and tent.shop_name or "none"
            )
            if Open77 and Open77.chat and type(Open77.chat.send) == "function" then
                pcall(Open77.chat.send, pid, msg)
            else
                safeNotify(pid, "info", "CivJobs Status", msg)
            end
        else
            syncPlayerState(pid, "agency")
        end
    end, false)
end

-- =========================================================================
-- Lifecycle & Server Exports
-- =========================================================================

local function startTicker()
    if tickRunning or type(SetTimeout) ~= "function" then return end
    tickRunning = true
    local function loop()
        if not tickRunning then return end
        local now = U.nowUnix()
        pcall(Core.Duty.processPaycheckTick, now)
        pcall(Core.Stalls.tick, now)
        pcall(Core.SupplyChain.tick, now)
        pcall(Core.Fleet.tick, now)
        pcall(Core.NpcClientele.tick, now)
        SetTimeout(1000, loop)
    end
    SetTimeout(1000, loop)
end

local function registerExports()
    if not exports then return end
    exports("getPlayerShift", function(playerId) return Core.Duty.getShift(playerId) end)
    exports("getJobReputation", function(playerId, jobId) return Core.Reputation.getReputation(playerId, jobId) end)
    exports("recordJobRating", function(raterId, targetId, jobId, score, opId, tag)
        return Core.Reputation.recordRating(raterId, targetId, jobId, score, opId, tag)
    end)
    exports("isOnDuty", function(playerId, jobId) return Core.Duty.isOnDuty(playerId, jobId) end)
    exports("createSupplyOrder", function(playerId, stallId, category, items)
        return Core.SupplyChain.createOrder(playerId, stallId, category, items)
    end)
    exports("getSupplyOrders", function(filter) return Core.SupplyChain.getOrders(filter) end)
    exports("getStallInventory", function(stallId) return Core.Stalls.getInventory(stallId) end)
    exports("recordJobActivity", function(playerId, kind) return Core.Duty.recordActivity(playerId, kind) end)
    exports("deployPlayerTent", function(playerId, jobId, pos, yaw, shopName)
        return Core.Stalls.deployTent(playerId, jobId, pos, yaw, shopName)
    end)
    exports("packPlayerTent", function(playerId, stallId)
        return Core.Stalls.packTent(playerId, stallId, "export")
    end)
    exports("getActiveNpcClient", function(playerId)
        return Core.NpcClientele.getActiveClient(playerId)
    end)
    exports("spawnNpcClientForWorker", function(playerId, opts)
        return Core.NpcClientele.spawnForWorker(playerId, opts)
    end)
end

local function onPlayerLeft(playerId)
    local pid = tonumber(playerId)
    if not pid then return end
    Core.NpcClientele.onPlayerDropped(pid)
    Core.POS.cancelByPlayer(pid, "disconnect")
    Core.Dispatcher.releaseByPlayer(pid)
    Core.Fleet.onPlayerDropped(pid)
    Core.Duty.onPlayerDropped(pid)
end

if type(AddEventHandler) == "function" then
    AddEventHandler("onResourceStart", function(resName)
        if type(GetCurrentResourceName) == "function" and resName ~= GetCurrentResourceName() then
            return
        end
        Bridges.Persistence.init()
        Core.Stalls.init()
        registerNetHandlers()
        registerCommands()
        registerExports()
        startTicker()
        print(("[open77_civjobs] Phase 0 started (persistence=%s, economy=%s, jobs=%s)"):format(
            Bridges.Persistence.getBackend(),
            Bridges.Economy.getMode(),
            Bridges.JobsIdentity.getMode()
        ))
    end)

    AddEventHandler("onPlayerReady", function(playerId)
        Core.Stalls.onPlayerReconnected(playerId)
        syncPlayerState(playerId)
    end)

    AddEventHandler("playerDropped", function()
        onPlayerLeft(source)
    end)

    AddEventHandler("onPlayerDisconnected", function(playerId)
        onPlayerLeft(playerId or source)
    end)

    AddEventHandler("onResourceStop", function(resName)
        if type(GetCurrentResourceName) == "function" and resName ~= GetCurrentResourceName() then
            return
        end
        tickRunning = false
        Core.NpcClientele.shutdown()
        Core.Duty.shutdown()
        Core.Fleet.shutdown()
        Core.SupplyChain.shutdown()
        Core.Stalls.shutdown()
    end)
end
