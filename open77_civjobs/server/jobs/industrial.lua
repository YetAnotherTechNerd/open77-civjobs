-- Track 7: Industrial Operations (Sanitation Routes, Salvage Yards with Tool Wear, Vehicle Recovery & Roadside Refuel).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local Industrial = {}
CivJobs.Jobs.Industrial = Industrial

local U = CivJobsUtil
local activeRoutesByWorker = {} -- [playerId] = routeState
local salvageWrecks = {}        -- [wreckId] = wreckState
local workerToolState = {}      -- [playerId] = { tools = { ... }, scrapUnits = 0 }
local recoveryCalls = {}        -- [callId] = callState
local activeRecoveryByWorker = {} -- [playerId] = callId

local function Duty() return CivJobs.Core.Duty end
local function Dispatcher() return CivJobs.Core.Dispatcher end
local function Economy() return CivJobs.Bridges.Economy end
local function Identity() return CivJobs.Bridges.JobsIdentity end
local function Reputation() return CivJobs.Core.Reputation end
local function Minigames() return CivJobs.Core.Minigames end

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function ensureSalvageWrecks()
    if next(salvageWrecks) ~= nil then
        return salvageWrecks
    end
    for _, w in ipairs(CivJobsLocations.salvageWrecks or {}) do
        salvageWrecks[w.id] = {
            id = w.id,
            label = w.label,
            district = w.district or "Santo Domingo / Rancho Coronado",
            pos = U.deepCopy(w.pos),
            scrapBase = tonumber(w.scrapBase) or 3,
            status = "ready",
            regrowsAt = 0,
        }
    end
    return salvageWrecks
end

local function ensureWorkerState(playerId)
    local pid = tonumber(playerId)
    if not pid then return nil end
    if not workerToolState[pid] then
        local tools = {}
        for _, def in ipairs(CivJobsCatalogue.tools or {}) do
            if def.id == "tool_cutting_torch" or def.id == "tool_crowbar" then
                tools[def.id] = {
                    id = def.id,
                    label = def.label,
                    durability = tonumber(def.maxDurability) or 100,
                    maxDurability = tonumber(def.maxDurability) or 100,
                    wearPerUse = tonumber(def.wearPerUse) or 8,
                }
            end
        end
        workerToolState[pid] = {
            tools = tools,
            scrapUnits = 0,
        }
    end
    return workerToolState[pid]
end

local function consumeDumpsterContainer(stop)
    if not stop or not stop.pos then return end
    if isResourceRunning("open77_containers") and exports and exports.open77_containers then
        pcall(function()
            exports.open77_containers:consume(stop.id, 1, { position = stop.pos })
        end)
    end
end

local function playTorchSpark(pos)
    if pos and Open77 and Open77.effects and type(Open77.effects.play) == "function" then
        pcall(Open77.effects.play, "electric.industrial_arm", {
            position = { x = pos.x, y = pos.y, z = (pos.z or 0) + 0.6 },
        })
    end
end

-- =========================================================================
-- Sanitation Routes
-- =========================================================================

function Industrial.getSanitationRoutes()
    return U.deepCopy(CivJobsLocations.sanitationRoutes or {})
end

function Industrial.getActiveRoute(workerId)
    return activeRoutesByWorker[tonumber(workerId)]
end

function Industrial.startSanitationRoute(workerId, routeId)
    local pid = tonumber(workerId)
    if not pid or not Duty().isOnDuty(pid, "industrial") then
        return false, "must_be_on_industrial_duty"
    end
    if activeRoutesByWorker[pid] then
        return false, "sanitation_route_already_active"
    end

    local routes = CivJobsLocations.sanitationRoutes or {}
    local template = nil
    if routeId then
        for _, r in ipairs(routes) do
            if r.id == routeId then
                template = r
                break
            end
        end
    else
        template = routes[1]
    end
    if not template then
        return false, "sanitation_route_not_found"
    end

    local runId = U.generateId("san")
    local route = {
        runId = runId,
        routeId = template.id,
        label = template.label,
        district = template.district or "Watson / Kabuki",
        stops = U.deepCopy(template.stops or {}),
        reclamationPos = U.deepCopy(template.reclamationPos),
        collectedStops = {},
        bags = 0,
        totalStops = #(template.stops or {}),
        workEpoch = Duty().getWorkEpoch(pid),
        startedAt = U.nowUnix(),
    }
    activeRoutesByWorker[pid] = route
    Duty().recordActivity(pid, "industrial_sanitation_start")
    return true, route
end

function Industrial.collectDumpster(workerId, stopId)
    local pid = tonumber(workerId)
    local route = pid and activeRoutesByWorker[pid]
    if not route then
        return false, "no_active_sanitation_route"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, route.workEpoch)
    if not okEpoch then
        activeRoutesByWorker[pid] = nil
        return false, epochErr
    end

    local chosenStop = nil
    if stopId then
        for _, s in ipairs(route.stops) do
            if s.id == stopId then
                chosenStop = s
                break
            end
        end
    else
        for _, s in ipairs(route.stops) do
            if not route.collectedStops[s.id] then
                chosenStop = s
                break
            end
        end
    end

    if not chosenStop then
        return false, "stop_not_found"
    end
    if route.collectedStops[chosenStop.id] then
        return false, "dumpster_already_collected"
    end

    consumeDumpsterContainer(chosenStop)
    route.collectedStops[chosenStop.id] = true
    route.bags = (route.bags or 0) + 1
    Duty().recordActivity(pid, "industrial_dumpster_collect")

    return true, {
        runId = route.runId,
        stopId = chosenStop.id,
        bags = route.bags,
        totalStops = route.totalStops,
    }
end

function Industrial.tipAtReclamation(workerId)
    local pid = tonumber(workerId)
    local route = pid and activeRoutesByWorker[pid]
    if not route then
        return false, "no_active_sanitation_route"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, route.workEpoch)
    if not okEpoch then
        activeRoutesByWorker[pid] = nil
        return false, epochErr
    end
    if (route.bags or 0) <= 0 then
        return false, "no_waste_collected"
    end

    local cfg = CivJobsConfig.industrial or {}
    local allCollected = (route.totalStops > 0) and (route.bags >= route.totalStops)
    local basePay = route.bags * (cfg.dumpsterPayout or 65) + (allCollected and (cfg.routeCompletionBonus or 80) or 0)
    local surge = Dispatcher().getSurgeMultiplier(route.district)
    local payout = math.max(1, U.round(basePay * surge))

    Economy().credit(pid, payout, "civjobs_sanitation_tip", "san:" .. route.runId, {
        kind = "sanitation_tip",
        jobId = "industrial",
    })
    Duty().recordActivity(pid, "industrial_sanitation_tip")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "industrial")

    activeRoutesByWorker[pid] = nil
    return true, {
        runId = route.runId,
        bags = route.bags,
        allCollected = allCollected,
        payout = payout,
    }
end

-- =========================================================================
-- Salvage Yards & Tool Durability
-- =========================================================================

function Industrial.getTools(workerId)
    local state = ensureWorkerState(workerId)
    if not state then return { tools = {}, scrapUnits = 0 } end
    return U.deepCopy(state)
end

function Industrial.repairTool(workerId, toolId)
    local pid = tonumber(workerId)
    if not pid or pid <= 0 then return false, "invalid_player" end
    local state = ensureWorkerState(pid)
    local chosenId = toolId or "tool_cutting_torch"
    local tool = state and state.tools[chosenId]
    if not tool then
        return false, "unknown_tool"
    end
    if tool.durability >= tool.maxDurability then
        return false, "tool_already_full"
    end

    local cost = (CivJobsConfig.industrial and CivJobsConfig.industrial.toolRepairCost) or 40
    local okDebit, debitErr = Economy().debit(pid, cost, "civjobs_tool_repair", U.generateId("trep"), {
        kind = "tool_repair",
        jobId = "industrial",
        toolId = chosenId,
    })
    if not okDebit then
        return false, debitErr or "insufficient_funds"
    end

    tool.durability = tool.maxDurability
    return true, U.deepCopy(tool)
end

function Industrial.getSalvageWrecks()
    ensureSalvageWrecks()
    local list = {}
    for _, w in pairs(salvageWrecks) do
        list[#list + 1] = w
    end
    table.sort(list, function(a, b)
        return tostring(a.id) < tostring(b.id)
    end)
    return list
end

local function findWreck(wreckId)
    ensureSalvageWrecks()
    if wreckId then
        return salvageWrecks[wreckId]
    end
    for _, w in pairs(salvageWrecks) do
        if w.status == "ready" then
            return w
        end
    end
    return nil
end

function Industrial.beginSalvageCut(workerId, wreckId, toolId)
    local pid = tonumber(workerId)
    if not pid or not Duty().isOnDuty(pid, "industrial") then
        return false, "must_be_on_industrial_duty"
    end

    local wreck = findWreck(wreckId)
    if not wreck then
        return false, "wreck_not_found"
    end
    if wreck.status ~= "ready" then
        return false, "wreck_depleted"
    end

    local chosenToolId = toolId or "tool_cutting_torch"
    local state = ensureWorkerState(pid)
    local tool = state and state.tools[chosenToolId]
    if not tool then
        return false, "unknown_tool"
    end
    if (tool.durability or 0) <= 0 then
        return false, "tool_broken_repair_required"
    end

    return Minigames().issueChallenge(pid, "torch_winch", {
        track = "industrial",
        action = "salvage_cut",
        wreckId = wreck.id,
        toolId = chosenToolId,
    })
end

function Industrial.finishSalvageCut(workerId, wreckId, minigameResult, toolId)
    local pid = tonumber(workerId)
    if not pid or not Duty().isOnDuty(pid, "industrial") then
        return false, "must_be_on_industrial_duty"
    end

    local wreck = findWreck(wreckId)
    if not wreck then
        return false, "wreck_not_found"
    end
    if wreck.status ~= "ready" then
        return false, "wreck_depleted"
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(pid, minigameResult and minigameResult.token, minigameResult)
        if not okVer then return false, verRes end
        verified = verRes
    end

    local chosenToolId = toolId or (verified.context and verified.context.toolId) or "tool_cutting_torch"
    local state = ensureWorkerState(pid)
    local tool = state and state.tools[chosenToolId]
    if not tool then
        return false, "unknown_tool"
    end
    if (tool.durability or 0) <= 0 then
        return false, "tool_broken_repair_required"
    end

    local baseWear = tool.wearPerUse or 8
    local wear = baseWear
    local scrapGained = wreck.scrapBase or 3
    if not verified.passed or verified.tier == "fail" then
        wear = math.max(1, U.round(baseWear * 1.75))
        tool.durability = math.max(0, tool.durability - wear)
        playTorchSpark(wreck.pos)
        return false, "salvage_cut_failed_retry"
    elseif verified.tier == "masterwork" then
        wear = math.max(1, U.round(baseWear * 0.50))
        scrapGained = scrapGained + 2
    elseif verified.tier == "prime" then
        wear = math.max(1, U.round(baseWear * 0.75))
        scrapGained = scrapGained + 1
    end

    tool.durability = math.max(0, tool.durability - wear)
    state.scrapUnits = (state.scrapUnits or 0) + scrapGained
    wreck.status = "depleted"
    local regrowSec = (CivJobsConfig.industrial and CivJobsConfig.industrial.wreckRegrowSec) or 300
    wreck.regrowsAt = U.nowUnix() + regrowSec

    Duty().recordActivity(pid, "industrial_salvage_cut")
    return true, {
        wreckId = wreck.id,
        scrapGained = scrapGained,
        totalScrap = state.scrapUnits,
        toolId = chosenToolId,
        toolDurability = tool.durability,
        wearApplied = wear,
        tier = verified.tier,
    }
end

function Industrial.sellScrap(workerId)
    local pid = tonumber(workerId)
    if not pid or not Duty().isOnDuty(pid, "industrial") then
        return false, "must_be_on_industrial_duty"
    end

    local state = ensureWorkerState(pid)
    local units = state and state.scrapUnits or 0
    if units <= 0 then
        return false, "no_scrap_to_sell"
    end

    local cfg = CivJobsConfig.industrial or {}
    local activeYardCrew = Duty().countOnDuty("industrial")
    local coopBonusApplied = activeYardCrew >= 2
    local mult = coopBonusApplied and (cfg.coopCrewBonus or 1.25) or 1.0
    local unitVal = cfg.salvageScrapValue or 45
    local payout = math.max(1, U.round(units * unitVal * mult))

    state.scrapUnits = 0
    Economy().credit(pid, payout, "civjobs_salvage_sale", U.generateId("scrap"), {
        kind = "salvage_sale",
        jobId = "industrial",
        units = units,
    })
    Duty().recordActivity(pid, "industrial_sell_scrap")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "industrial")

    return true, {
        units = units,
        payout = payout,
        coopBonusApplied = coopBonusApplied,
    }
end

-- =========================================================================
-- Vehicle Recovery / Impound Towing & Roadside Refuel
-- =========================================================================

local function createRecoveryCall(opts)
    local o = type(opts) == "table" and opts or {}
    local callId = o.callId or U.generateId("rec")
    local kind = o.kind or "breakdown"
    local depot = CivJobsLocations.recoveryDepot or {
        id = "depot_rancho_impound",
        label = "Rancho Salvage & Impound Depot",
        district = "Santo Domingo / Rancho Coronado",
        pos = { x = 1380.0, y = -1664.0, z = 49.3 },
        yaw = 90.0,
    }
    local call = {
        callId = callId,
        kind = kind,
        callerId = o.callerId and tonumber(o.callerId) or nil,
        callerName = o.callerName or (o.callerId and Identity().getDisplayName(o.callerId) or "Night City Dispatch"),
        vehicleId = o.vehicleId or ("npc_veh_" .. callId),
        label = o.label or (kind == "refuel" and "Stranded Motorist (Out of Fuel)" or kind == "impound" and "NCPD Impound Tag" or "Breakdown Tow Request"),
        district = o.district or "Santo Domingo / Rancho Coronado",
        pickupPos = U.deepCopy(o.pos or { x = 442.0, y = -1820.0, z = 19.6 }),
        depotPos = U.deepCopy(depot.pos),
        depotYaw = depot.yaw or 90.0,
        depotId = depot.id,
        isNpcWreck = o.isNpcWreck == true,
        status = "open",
        contractId = "ind:" .. callId,
        createdAt = U.nowUnix(),
    }
    recoveryCalls[callId] = call
    Dispatcher().publish({
        contract_id = call.contractId,
        job_id = "industrial",
        kind = call.kind,
        title = call.label,
        callId = callId,
    })
    return call
end

function Industrial.ensureRecoveryCalls()
    local openCount = 0
    for _, c in pairs(recoveryCalls) do
        if c.status == "open" or c.status == "claimed" or c.status == "loaded" then
            openCount = openCount + 1
        end
    end
    if openCount > 0 then
        return recoveryCalls
    end

    createRecoveryCall({
        kind = "breakdown",
        label = "Rancho Abandoned Villefort (Tow)",
        district = "Santo Domingo / Rancho Coronado",
        pos = { x = 450.0, y = -1810.0, z = 19.6 },
        isNpcWreck = true,
    })
    createRecoveryCall({
        kind = "refuel",
        label = "Watson Roadside Fuel Assist",
        district = "Watson / Kabuki",
        pos = { x = -1206.0, y = 1230.0, z = 22.8 },
        isNpcWreck = true,
    })
    return recoveryCalls
end

function Industrial.requestRecoveryCall(callerId, vehicleId, kind, pos, label)
    local cid = callerId and tonumber(callerId) or nil
    local chosenKind = (kind == "impound" or kind == "refuel" or kind == "breakdown") and kind or "breakdown"
    local callPos = pos
    if not callPos and cid and Open77 and Open77.players and type(Open77.players.position) == "function" then
        local ok, p = pcall(Open77.players.position, cid)
        if ok and type(p) == "table" then
            callPos = p
        end
    end
    local call = createRecoveryCall({
        callerId = cid,
        callerName = cid and Identity().getDisplayName(cid) or "NCPD Dispatch",
        vehicleId = vehicleId,
        kind = chosenKind,
        pos = callPos,
        label = label,
        isNpcWreck = (cid == nil),
    })
    return true, call
end

function Industrial.getRecoveryCalls()
    Industrial.ensureRecoveryCalls()
    local list = {}
    for _, c in pairs(recoveryCalls) do
        if c.status == "open" then
            list[#list + 1] = c
        end
    end
    table.sort(list, function(a, b)
        return (a.createdAt or 0) > (b.createdAt or 0)
    end)
    return list
end

function Industrial.getActiveRecovery(workerId)
    local cid = activeRecoveryByWorker[tonumber(workerId)]
    return cid and recoveryCalls[cid] or nil
end

function Industrial.claimRecovery(driverId, callId)
    local pid = tonumber(driverId)
    if not pid or not Duty().isOnDuty(pid, "industrial") then
        return false, "must_be_on_industrial_duty"
    end
    if activeRecoveryByWorker[pid] then
        return false, "recovery_already_active"
    end

    Industrial.ensureRecoveryCalls()
    local call
    if callId then
        call = recoveryCalls[callId]
    else
        call = Industrial.getRecoveryCalls()[1]
    end
    if not call then
        return false, "recovery_call_not_found"
    end
    if call.status ~= "open" then
        return false, "recovery_already_claimed"
    end

    local okClaim, claimErr = Dispatcher().claim(pid, call.contractId)
    if not okClaim then
        return false, claimErr
    end

    call.status = "claimed"
    call.claimedBy = pid
    call.workEpoch = Duty().getWorkEpoch(pid)
    activeRecoveryByWorker[pid] = call.callId
    Duty().recordActivity(pid, "industrial_recovery_claim")
    return true, call
end

function Industrial.beginWinchHook(driverId, callId)
    local pid = tonumber(driverId)
    local cid = callId or activeRecoveryByWorker[pid]
    local call = cid and recoveryCalls[cid]
    if not call or call.claimedBy ~= pid then
        return false, "no_active_recovery"
    end
    if call.kind == "refuel" then
        return false, "refuel_call_no_winch"
    end
    return Minigames().issueChallenge(pid, "torch_winch", {
        track = "industrial",
        action = "winch",
        callId = call.callId,
    })
end

function Industrial.finishWinchHook(driverId, callId, minigameResult)
    local pid = tonumber(driverId)
    local cid = callId or activeRecoveryByWorker[pid]
    local call = cid and recoveryCalls[cid]
    if not call or call.claimedBy ~= pid then
        return false, "no_active_recovery"
    end

    local okEpoch, epochErr = Duty().verifyEpoch(pid, call.workEpoch)
    if not okEpoch then
        activeRecoveryByWorker[pid] = nil
        call.status = "open"
        call.claimedBy = nil
        return false, epochErr
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(pid, minigameResult and minigameResult.token, minigameResult)
        if not okVer then return false, verRes end
        verified = verRes
    end

    if not verified.passed then
        return false, "winch_slip_retry"
    end

    call.status = "loaded"
    call.towMode = (CivJobsConfig.industrial and CivJobsConfig.industrial.towMode) or "winch_load"
    call.winchTier = verified.tier
    call.winchBonusMult = verified.bonusMultiplier or 1.0
    Duty().recordActivity(pid, "industrial_winch_hook")
    return true, call
end

function Industrial.deliverRecoveredVehicle(driverId, callId)
    local pid = tonumber(driverId)
    local cid = callId or activeRecoveryByWorker[pid]
    local call = cid and recoveryCalls[cid]
    if not call or call.claimedBy ~= pid then
        return false, "no_active_recovery"
    end
    if call.status ~= "loaded" then
        return false, "winch_hook_required"
    end

    local okEpoch, epochErr = Duty().verifyEpoch(pid, call.workEpoch)
    if not okEpoch then
        activeRecoveryByWorker[pid] = nil
        call.status = "open"
        call.claimedBy = nil
        return false, epochErr
    end

    local depot = CivJobsLocations.recoveryDepot or {
        id = "depot_rancho_impound",
        pos = call.depotPos,
        yaw = call.depotYaw or 90.0,
    }
    if call.vehicleId and Open77 and Open77.vehicles then
        if call.isNpcWreck and type(Open77.vehicles.remove) == "function" then
            pcall(Open77.vehicles.remove, call.vehicleId)
        elseif type(Open77.vehicles.setTransform) == "function" then
            pcall(Open77.vehicles.setTransform, call.vehicleId, depot.pos, depot.yaw or 90.0)
        end
    end

    recoveryCalls[cid] = nil
    activeRecoveryByWorker[pid] = nil

    local basePay = (CivJobsConfig.industrial and CivJobsConfig.industrial.towBasePayout) or 210
    local surge = Dispatcher().getSurgeMultiplier(call.district)
    local payout = math.max(50, U.round(basePay * surge * (call.winchBonusMult or 1.0)))

    Economy().credit(pid, payout, "civjobs_vehicle_recovery", "rec:" .. cid, {
        kind = "vehicle_recovery",
        jobId = "industrial",
        recoveryKind = call.kind,
    })
    Duty().recordActivity(pid, "industrial_recovery_deliver")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "industrial")
    Dispatcher().complete(pid, call.contractId)

    return true, {
        callId = cid,
        payout = payout,
        depotId = depot.id,
        towMode = call.towMode or "winch_load",
    }
end

function Industrial.deliverRoadsideFuel(driverId, callId, amount)
    local pid = tonumber(driverId)
    local cid = callId or activeRecoveryByWorker[pid]
    local call = cid and recoveryCalls[cid]
    if not call or call.claimedBy ~= pid then
        return false, "no_active_recovery"
    end
    if call.kind ~= "refuel" then
        return false, "not_a_refuel_call"
    end

    local okEpoch, epochErr = Duty().verifyEpoch(pid, call.workEpoch)
    if not okEpoch then
        activeRecoveryByWorker[pid] = nil
        call.status = "open"
        call.claimedBy = nil
        return false, epochErr
    end

    local fuelAmount = tonumber(amount) or 40
    if call.vehicleId and isResourceRunning("open77_fuel") and exports and exports.open77_fuel then
        if type(exports.open77_fuel.refuel) == "function" then
            pcall(function() exports.open77_fuel:refuel(call.vehicleId, fuelAmount) end)
        elseif type(exports.open77_fuel.set) == "function" then
            pcall(function() exports.open77_fuel:set(call.vehicleId, fuelAmount) end)
        end
    end

    recoveryCalls[cid] = nil
    activeRecoveryByWorker[pid] = nil

    local basePay = (CivJobsConfig.industrial and CivJobsConfig.industrial.refuelPayout) or 95
    local surge = Dispatcher().getSurgeMultiplier(call.district)
    local payout = math.max(25, U.round(basePay * surge))

    Economy().credit(pid, payout, "civjobs_roadside_refuel", "fuel:" .. cid, {
        kind = "roadside_refuel",
        jobId = "industrial",
    })
    Duty().recordActivity(pid, "industrial_roadside_refuel")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "industrial")
    Dispatcher().complete(pid, call.contractId)

    return true, {
        callId = cid,
        payout = payout,
        fuelAdded = fuelAmount,
    }
end

-- =========================================================================
-- Lifecycle
-- =========================================================================

function Industrial.tick(nowUnix)
    local now = nowUnix or U.nowUnix()
    ensureSalvageWrecks()
    for _, w in pairs(salvageWrecks) do
        if w.status == "depleted" and (w.regrowsAt or 0) > 0 and now >= w.regrowsAt then
            w.status = "ready"
            w.regrowsAt = 0
        end
    end
    Industrial.ensureRecoveryCalls()
end

function Industrial.onPlayerClockOut(playerId)
    local pid = tonumber(playerId)
    if not pid then return end
    activeRoutesByWorker[pid] = nil
    local cid = activeRecoveryByWorker[pid]
    if cid then
        activeRecoveryByWorker[pid] = nil
        local call = recoveryCalls[cid]
        if call and call.claimedBy == pid then
            call.status = "open"
            call.claimedBy = nil
            call.winchTier = nil
            call.winchBonusMult = nil
            Dispatcher().release(pid, call.contractId)
        end
    end
end

function Industrial.shutdown()
    activeRoutesByWorker = {}
    salvageWrecks = {}
    workerToolState = {}
    recoveryCalls = {}
    activeRecoveryByWorker = {}
end
