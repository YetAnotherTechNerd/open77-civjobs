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
        phase1 = {
            streetfood = CivJobs.Jobs and CivJobs.Jobs.StreetFood and {
                menu = CivJobs.Jobs.StreetFood.getMenu(merchantStall and merchantStall.stall_id),
                passTray = merchantStall and CivJobs.Jobs.StreetFood.getPassTray(merchantStall.stall_id) or {},
                orderQueue = merchantStall and CivJobs.Jobs.StreetFood.getOrderQueue(merchantStall.stall_id) or {},
            } or {},
            stylist = CivJobs.Jobs and CivJobs.Jobs.Stylist and {
                activeSession = CivJobs.Jobs.Stylist.getActiveSession(pid),
            } or {},
            retrieval = CivJobs.Jobs and CivJobs.Jobs.Retrieval and {
                activeRun = CivJobs.Jobs.Retrieval.getActiveRun(pid),
                manifests = CivJobs.Jobs.Retrieval.getAvailableManifests(),
            } or {},
            delivery = CivJobs.Jobs and CivJobs.Jobs.Delivery and {
                activeDelivery = CivJobs.Jobs.Delivery.getActiveDelivery(pid),
                deliveries = CivJobs.Jobs.Delivery.getAvailableDeliveries(),
            } or {},
        },
        phase2 = {
            utility = CivJobs.Jobs and CivJobs.Jobs.Utility and {
                activeFault = CivJobs.Jobs.Utility.getActiveFault(pid),
                faults = CivJobs.Jobs.Utility.getAvailableFaults(),
            } or {},
            cab = CivJobs.Jobs and CivJobs.Jobs.Cab and {
                available = CivJobs.Jobs.Cab.isAvailable(pid),
                activeRide = CivJobs.Jobs.Cab.getActiveRide(pid),
                hails = CivJobs.Jobs.Cab.getOpenHails(),
            } or {},
        },
        phase3 = {
            industrial = CivJobs.Jobs and CivJobs.Jobs.Industrial and {
                activeRoute = CivJobs.Jobs.Industrial.getActiveRoute(pid),
                routes = CivJobs.Jobs.Industrial.getSanitationRoutes(),
                wrecks = CivJobs.Jobs.Industrial.getSalvageWrecks(),
                toolState = CivJobs.Jobs.Industrial.getTools(pid),
                activeRecovery = CivJobs.Jobs.Industrial.getActiveRecovery(pid),
                recoveryCalls = CivJobs.Jobs.Industrial.getRecoveryCalls(),
            } or {},
        },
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
            res.verifiedByServer = true
            local ctx = res.context or {}
            if ctx.track == "streetfood" and ctx.action == "cook" and CivJobs.Jobs.StreetFood then
                CivJobs.Jobs.StreetFood.finishCooking(pid, res.token, res)
            elseif ctx.track == "stylist" and ctx.action == "tailor" and CivJobs.Jobs.Stylist then
                CivJobs.Jobs.Stylist.finishTailoring(pid, ctx.sessionId, res)
            elseif ctx.track == "retrieval" and ctx.action == "load" and CivJobs.Jobs.Retrieval then
                CivJobs.Jobs.Retrieval.finishLoadCargo(pid, ctx.runId, res)
            elseif ctx.track == "delivery" and ctx.action == "handoff" and CivJobs.Jobs.Delivery then
                CivJobs.Jobs.Delivery.finishHandOff(pid, ctx.deliveryId, res)
            elseif ctx.track == "utility" and ctx.action == "calibrate" and CivJobs.Jobs.Utility then
                local okUtil, utilErr = CivJobs.Jobs.Utility.finishCalibration(pid, ctx.faultId, res)
                if not okUtil and utilErr == "calibration_failed_retry" then
                    safeNotify(pid, "warning", "Grid Spark", "Calibration slipped! Retry circuit check.")
                end
            elseif ctx.track == "industrial" and CivJobs.Jobs.Industrial then
                if ctx.action == "salvage_cut" then
                    local okInd, indErr = CivJobs.Jobs.Industrial.finishSalvageCut(pid, ctx.wreckId, res, ctx.toolId)
                    if not okInd and indErr == "salvage_cut_failed_retry" then
                        safeNotify(pid, "warning", "Torch Slip", "Cut slipped! Tool took extra wear, retry torch.")
                    end
                elseif ctx.action == "winch" then
                    local okWinch, winchErr = CivJobs.Jobs.Industrial.finishWinchHook(pid, ctx.callId, res)
                    if not okWinch and winchErr == "winch_slip_retry" then
                        safeNotify(pid, "warning", "Winch Slip", "Winch cable slipped! Retry hook tension.")
                    end
                end
            end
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

    -- Phase 1: Street Food Stand
    Open77.net.on("civjobs:streetfood:cookStart", function(payload)
        local pid = source
        local dishId = type(payload) == "table" and payload.dishId or payload
        local ok, res = CivJobs.Jobs.StreetFood.startCooking(pid, dishId)
        if ok and res.challenge then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, res.challenge)
        else
            safeNotify(pid, "warning", "Street Food", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:streetfood:servePlayer", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = CivJobs.Jobs.StreetFood.serveDishToPlayer(pid, payload.targetId, payload.trayEntryId, payload.tip, payload.ticketId)
        safeNotify(pid, ok and "info" or "warning", "Serve Dish", ok and "Offer sent." or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:streetfood:serveNpc", function(payload)
        local pid = source
        local trayEntryId = type(payload) == "table" and payload.trayEntryId or payload
        local ok, res = CivJobs.Jobs.StreetFood.serveDishToNpc(pid, trayEntryId)
        safeNotify(pid, ok and "success" or "warning", "Serve NPC", ok and ("+$" .. tostring(res.total)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:streetfood:catering", function(payload)
        local pid = source
        local dishId = type(payload) == "table" and payload.dishId or payload
        local ok, res = CivJobs.Jobs.StreetFood.boxCateringCrate(pid, dishId)
        safeNotify(pid, ok and "success" or "warning", "Catering Crate", ok and ("+$" .. tostring(res.payout)) or tostring(res))
        syncPlayerState(pid)
    end)

    -- Phase 1: Boutique & Stylist
    Open77.net.on("civjobs:stylist:invite", function(payload)
        local pid = source
        local custId = type(payload) == "table" and payload.customerId or payload
        local ok, res = CivJobs.Jobs.Stylist.startFittingInvite(pid, custId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:stylist:inviteReceived", custId, res)
            safeNotify(pid, "info", "Stylist", "Fitting session invite sent.")
        else
            safeNotify(pid, "warning", "Stylist", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stylist:respondInvite", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = CivJobs.Jobs.Stylist.respondFittingInvite(pid, payload.sessionId, payload.accepted == true)
        if ok and res.stylistId then syncPlayerState(res.stylistId) end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stylist:lookbookPage", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, pageData = CivJobs.Jobs.Stylist.getLookbookPage(pid, req.sessionId, req, req.page, req.pageSize)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:stylist:lookbookResult", pid, pageData)
        end
    end)

    Open77.net.on("civjobs:stylist:preview", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = CivJobs.Jobs.Stylist.previewOutfit(pid, payload.sessionId, payload.slots)
        if not ok then safeNotify(pid, "warning", "Stylist Preview", tostring(res)) end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stylist:tailorStart", function(payload)
        local pid = source
        local sessionId = type(payload) == "table" and payload.sessionId or nil
        local ok, ch = CivJobs.Jobs.Stylist.startTailoring(pid, sessionId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, ch)
        else
            safeNotify(pid, "warning", "Tailoring", tostring(ch))
        end
    end)

    Open77.net.on("civjobs:stylist:submitOffer", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = CivJobs.Jobs.Stylist.submitPurchaseOffer(pid, payload.sessionId, payload.commissionRate, payload.tip)
        safeNotify(pid, ok and "info" or "warning", "Stylist POS", ok and "Outfit offer sent to customer." or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:stylist:endSession", function(payload)
        local pid = source
        local sessionId = type(payload) == "table" and payload.sessionId or nil
        local ok, res = CivJobs.Jobs.Stylist.endSession(pid, sessionId, "manual")
        if ok and res.stylistId then syncPlayerState(res.stylistId) end
        syncPlayerState(pid)
    end)

    -- Phase 1: Goods Retrieval & Last-Mile Delivery
    Open77.net.on("civjobs:retrieval:start", function(payload)
        local pid = source
        local targetId = type(payload) == "table" and payload.targetId or payload
        local ok, res = CivJobs.Jobs.Retrieval.startRun(pid, targetId)
        safeNotify(pid, ok and "info" or "warning", "Goods Retrieval", ok and res.title or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:retrieval:load", function(payload)
        local pid = source
        local runId = type(payload) == "table" and payload.runId or nil
        local ok, ch = CivJobs.Jobs.Retrieval.beginLoadCargo(pid, runId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, ch)
        else
            safeNotify(pid, "warning", "Cargo Load", tostring(ch))
        end
    end)

    Open77.net.on("civjobs:retrieval:complete", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = CivJobs.Jobs.Retrieval.completeRun(pid, req.runId, req.depotId)
        safeNotify(pid, ok and "success" or "warning", "Retrieval Complete", ok and "Cargo staged at depot." or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:delivery:start", function(payload)
        local pid = source
        local targetId = type(payload) == "table" and payload.targetId or payload
        local ok, res = CivJobs.Jobs.Delivery.startDelivery(pid, targetId)
        safeNotify(pid, ok and "info" or "warning", "Courier Delivery", ok and res.title or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:delivery:handoff", function(payload)
        local pid = source
        local deliveryId = type(payload) == "table" and payload.deliveryId or nil
        local ok, ch = CivJobs.Jobs.Delivery.beginHandOff(pid, deliveryId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, ch)
        else
            safeNotify(pid, "warning", "Hand-Off", tostring(ch))
        end
    end)

    Open77.net.on("civjobs:delivery:complete", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = CivJobs.Jobs.Delivery.completeDelivery(pid, req.deliveryId, req)
        safeNotify(pid, ok and "success" or "warning", "Delivery Complete", ok and "Crate delivered." or tostring(res))
        syncPlayerState(pid)
    end)

    -- Phase 2: City Utility Tech & Cab / Chauffeur
    Open77.net.on("civjobs:utility:claim", function(payload)
        local pid = source
        local faultId = type(payload) == "table" and payload.faultId or payload
        local ok, res = CivJobs.Jobs.Utility.claimFault(pid, faultId)
        safeNotify(pid, ok and "info" or "warning", "Utility Dispatch", ok and res.label or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:utility:calibrate", function(payload)
        local pid = source
        local faultId = type(payload) == "table" and payload.faultId or nil
        local ok, ch = CivJobs.Jobs.Utility.beginCalibration(pid, faultId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, ch)
        else
            safeNotify(pid, "warning", "Circuit Check", tostring(ch))
        end
    end)

    Open77.net.on("civjobs:utility:syncBreaker", function(payload)
        local pid = source
        if type(payload) ~= "table" then return end
        local ok, res = CivJobs.Jobs.Utility.syncSubstationBreaker(pid, payload.faultId, payload.terminalIndex)
        if ok and res.synced then
            safeNotify(pid, "success", "Substation Restored", ("Co-op sync payout: $%d"):format(res.payoutEach))
        elseif ok then
            safeNotify(pid, "info", "Breaker Locked", "Waiting for partner tech on other terminal...")
        else
            safeNotify(pid, "warning", "Substation", tostring(res))
        end
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:utility:requestStallService", function(payload)
        local pid = source
        local stallId = type(payload) == "table" and payload.stallId or payload
        local ok, res = CivJobs.Jobs.Utility.requestStallServiceCall(pid, stallId)
        safeNotify(pid, ok and "info" or "warning", "Service Call", ok and "Utility Techs dispatched." or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:cab:setAvailable", function(payload)
        local pid = source
        local avail = type(payload) == "table" and payload.available or payload
        local ok, res = CivJobs.Jobs.Cab.setAvailable(pid, avail == true)
        safeNotify(pid, ok and "info" or "warning", "Cab Dispatch", ok and (res and "Available for hails." or "Dispatch paused.") or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:cab:hail", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = CivJobs.Jobs.Cab.requestHail(pid, req.pickupPos, req.destPos, req.destLabel)
        safeNotify(pid, ok and "info" or "warning", "Cab Hail", ok and "Hail broadcast to Night City drivers." or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:cab:acceptHail", function(payload)
        local pid = source
        local hailId = type(payload) == "table" and payload.hailId or payload
        local ok, res = CivJobs.Jobs.Cab.acceptHail(pid, hailId)
        safeNotify(pid, ok and "success" or "warning", "Cab Dispatch", ok and ("Picking up " .. tostring(res.destLabel)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:cab:startMeter", function(payload)
        local pid = source
        local rideId = type(payload) == "table" and payload.rideId or nil
        local ok, res = CivJobs.Jobs.Cab.startMeter(pid, rideId)
        safeNotify(pid, ok and "info" or "warning", "Taxi Meter", ok and "Meter running." or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:cab:completeRide", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = CivJobs.Jobs.Cab.completeRide(pid, req.rideId, req.tip)
        safeNotify(pid, ok and "success" or "warning", "Ride Complete", ok and ("Fare settled: $" .. tostring(res.fare)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:cab:cancelRide", function(payload)
        local pid = source
        local rideId = type(payload) == "table" and payload.rideId or nil
        local ok, res = CivJobs.Jobs.Cab.cancelRide(pid, rideId, "manual")
        safeNotify(pid, ok and "info" or "warning", "Cab Ride", ok and "Ride cancelled." or tostring(res))
        syncPlayerState(pid)
    end)

    -- Phase 3: Industrial Operations (Sanitation, Salvage & Vehicle Recovery)
    Open77.net.on("civjobs:industrial:startSanitation", function(payload)
        local pid = source
        local routeId = type(payload) == "table" and payload.routeId or payload
        local ok, res = CivJobs.Jobs.Industrial.startSanitationRoute(pid, routeId)
        safeNotify(pid, ok and "info" or "warning", "Sanitation", ok and ("Route: " .. tostring(res.label)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:collectDumpster", function(payload)
        local pid = source
        local stopId = type(payload) == "table" and payload.stopId or payload
        local ok, res = CivJobs.Jobs.Industrial.collectDumpster(pid, stopId)
        safeNotify(pid, ok and "success" or "warning", "Sanitation", ok and ("Collected stop (" .. tostring(res.bags) .. "/" .. tostring(res.totalStops) .. ")") or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:tipWaste", function()
        local pid = source
        local ok, res = CivJobs.Jobs.Industrial.tipAtReclamation(pid)
        safeNotify(pid, ok and "success" or "warning", "Reclamation Drop", ok and ("+$" .. tostring(res.payout)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:salvageCut", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, ch = CivJobs.Jobs.Industrial.beginSalvageCut(pid, req.wreckId, req.toolId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, ch)
        else
            safeNotify(pid, "warning", "Salvage Cut", tostring(ch))
        end
    end)

    Open77.net.on("civjobs:industrial:sellScrap", function()
        local pid = source
        local ok, res = CivJobs.Jobs.Industrial.sellScrap(pid)
        safeNotify(pid, ok and "success" or "warning", "Scrap Sale", ok and ("Sold " .. tostring(res.units) .. " units for $" .. tostring(res.payout)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:repairTool", function(payload)
        local pid = source
        local toolId = type(payload) == "table" and payload.toolId or payload
        local ok, res = CivJobs.Jobs.Industrial.repairTool(pid, toolId)
        safeNotify(pid, ok and "success" or "warning", "Tool Repair", ok and (tostring(res.label) .. " restored to 100%") or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:requestRecovery", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = CivJobs.Jobs.Industrial.requestRecoveryCall(pid, req.vehicleId, req.kind, req.pos, req.label)
        safeNotify(pid, ok and "info" or "warning", "Vehicle Recovery", ok and ("Call broadcast: " .. tostring(res.label)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:claimRecovery", function(payload)
        local pid = source
        local callId = type(payload) == "table" and payload.callId or payload
        local ok, res = CivJobs.Jobs.Industrial.claimRecovery(pid, callId)
        safeNotify(pid, ok and "info" or "warning", "Recovery Dispatch", ok and res.label or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:winchHook", function(payload)
        local pid = source
        local callId = type(payload) == "table" and payload.callId or nil
        local ok, ch = CivJobs.Jobs.Industrial.beginWinchHook(pid, callId)
        if ok then
            pcall(Open77.net.emitClient, "civjobs:minigame:open", pid, ch)
        else
            safeNotify(pid, "warning", "Winch Hook", tostring(ch))
        end
    end)

    Open77.net.on("civjobs:industrial:deliverRecovery", function(payload)
        local pid = source
        local callId = type(payload) == "table" and payload.callId or nil
        local ok, res = CivJobs.Jobs.Industrial.deliverRecoveredVehicle(pid, callId)
        safeNotify(pid, ok and "success" or "warning", "Impound Delivery", ok and ("+$" .. tostring(res.payout)) or tostring(res))
        syncPlayerState(pid)
    end)

    Open77.net.on("civjobs:industrial:refuel", function(payload)
        local pid = source
        local req = type(payload) == "table" and payload or {}
        local ok, res = CivJobs.Jobs.Industrial.deliverRoadsideFuel(pid, req.callId, req.amount)
        safeNotify(pid, ok and "success" or "warning", "Roadside Refuel", ok and ("+$" .. tostring(res.payout)) or tostring(res))
        syncPlayerState(pid)
    end)
end

-- =========================================================================
-- Commands (/civjobs)
-- =========================================================================

local function buildDiagnostics()
    local conflicts = {}
    for _, jobId in ipairs(CivJobsConfig.jobOrder or {}) do
        local cfg = CivJobsConfig.jobs[jobId]
        if cfg and cfg.autoDisableOnConflict and cfg.conflictResource and type(GetResourceState) == "function" then
            local ok, state = pcall(GetResourceState, cfg.conflictResource)
            if ok and state == "running" then
                conflicts[jobId] = cfg.conflictResource
            end
        end
    end
    return {
        version = "1.0.0",
        backend = Bridges.Persistence.getBackend(),
        bridgeModes = {
            economy = Bridges.Economy.getMode(),
            jobs = Bridges.JobsIdentity.getMode(),
            inventory = Bridges.InventoryNeeds.getMode(),
            wardrobe = Bridges.Wardrobe.getMode(),
        },
        onDutyCount = Core.Duty.countOnDuty(),
        conflicts = conflicts,
        coordinates = CivJobsLocations.getCoordinateStats and CivJobsLocations.getCoordinateStats() or {},
    }
end

CivJobs.getDiagnostics = buildDiagnostics

local function registerCommands()
    if type(RegisterCommand) ~= "function" then return end

    RegisterCommand("civjobs", function(source, args)
        local pid = tonumber(source)
        local sub = args and args[1] and tostring(args[1]):lower() or "agency"

        if pid == 0 then
            if sub == "diag" then
                local d = buildDiagnostics()
                print(("[open77_civjobs] v%s backend=%s econ=%s jobs=%s inv=%s ward=%s onDuty=%d coords=%d/%d"):format(
                    d.version, d.backend, d.bridgeModes.economy, d.bridgeModes.jobs,
                    d.bridgeModes.inventory, d.bridgeModes.wardrobe, d.onDutyCount,
                    d.coordinates.measured or 0, d.coordinates.total or 0
                ))
            else
                print(("[open77_civjobs] backend=%s economy=%s jobs=%s"):format(
                    Bridges.Persistence.getBackend(),
                    Bridges.Economy.getMode(),
                    Bridges.JobsIdentity.getMode()
                ))
            end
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
        elseif sub == "hail" then
            local label = table.concat(args, " ", 2)
            local ok, res = CivJobs.Jobs.Cab.requestHail(pid, nil, nil, label ~= "" and label or "City Destination")
            safeNotify(pid, ok and "info" or "warning", "Cab Hail", ok and "Hail sent." or tostring(res))
            syncPlayerState(pid)
        elseif sub == "tow" then
            local kind = args[2] and tostring(args[2]):lower() or "breakdown"
            local vehId = args[3]
            local ok, res = CivJobs.Jobs.Industrial.requestRecoveryCall(pid, vehId, kind)
            safeNotify(pid, ok and "info" or "warning", "Vehicle Recovery", ok and ("Dispatch created (" .. tostring(res.kind) .. ").") or tostring(res))
            syncPlayerState(pid)
        elseif sub == "diag" then
            local d = buildDiagnostics()
            local msg = ("v%s | %s | econ=%s jobs=%s inv=%s ward=%s | onDuty=%d | coords=%d/%d"):format(
                d.version, d.backend, d.bridgeModes.economy, d.bridgeModes.jobs,
                d.bridgeModes.inventory, d.bridgeModes.wardrobe, d.onDutyCount,
                d.coordinates.measured or 0, d.coordinates.total or 0
            )
            if Open77 and Open77.chat and type(Open77.chat.send) == "function" then
                pcall(Open77.chat.send, pid, msg)
            else
                safeNotify(pid, "info", "CivJobs Diagnostics", msg)
            end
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
        if CivJobs.Jobs and CivJobs.Jobs.Utility then pcall(CivJobs.Jobs.Utility.tick, now) end
        if CivJobs.Jobs and CivJobs.Jobs.Cab then pcall(CivJobs.Jobs.Cab.tick, now) end
        if CivJobs.Jobs and CivJobs.Jobs.Industrial then pcall(CivJobs.Jobs.Industrial.tick, now) end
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
    exports("getDiagnostics", function()
        return buildDiagnostics()
    end)
end

local function onPlayerLeft(playerId)
    local pid = tonumber(playerId)
    if not pid then return end
    if CivJobs.Jobs then
        for _, mod in pairs(CivJobs.Jobs) do
            if type(mod) == "table" and type(mod.onPlayerDropped) == "function" then
                pcall(mod.onPlayerDropped, pid)
            end
        end
    end
    Core.NpcClientele.onPlayerDropped(pid)
    Core.POS.cancelByPlayer(pid, "disconnect")
    Core.Dispatcher.releaseByPlayer(pid)
    Core.Fleet.onPlayerDropped(pid)
    Core.Duty.onPlayerDropped(pid)
end

CivJobs.onPlayerLeft = onPlayerLeft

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
        print(("[open77_civjobs] v1.0.0 started (persistence=%s, economy=%s, jobs=%s)"):format(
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
        if CivJobs.Jobs then
            for _, mod in pairs(CivJobs.Jobs) do
                if type(mod) == "table" and type(mod.shutdown) == "function" then
                    pcall(mod.shutdown)
                end
            end
        end
        Core.NpcClientele.shutdown()
        Core.Duty.shutdown()
        Core.Fleet.shutdown()
        Core.SupplyChain.shutdown()
        Core.Stalls.shutdown()
    end)
end
