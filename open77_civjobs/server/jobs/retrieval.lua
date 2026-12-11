-- Track 3: Goods Retrieval & Wholesale Procurement (docks -> regional fulfillment depots).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local Retrieval = {}
CivJobs.Jobs.Retrieval = Retrieval

local U = CivJobsUtil
local activeRuns = {} -- [playerId] = run
local standingCounter = 0

local function Duty() return CivJobs.Core.Duty end
local function SupplyChain() return CivJobs.Core.SupplyChain end
local function Dispatcher() return CivJobs.Core.Dispatcher end
local function Economy() return CivJobs.Bridges.Economy end
local function Reputation() return CivJobs.Core.Reputation end
local function Minigames() return CivJobs.Core.Minigames end

local function ensureStandingManifest()
    local open = Dispatcher().list("retrieval", "open")
    if #open > 0 then return open end

    standingCounter = standingCounter + 1
    local docks = CivJobsLocations.wholesaleDocks or {}
    local depots = CivJobsLocations.fulfillmentDepots or {}
    local dock = docks[((standingCounter - 1) % math.max(1, #docks)) + 1]
    local depot = depots[((standingCounter - 1) % math.max(1, #depots)) + 1]

    local contract = {
        contract_id = ("stand_ret_%d_%d"):format(U.nowUnix(), standingCounter),
        job_id = "retrieval",
        kind = "standing_restock",
        title = ("Depot Restock: %s -> %s"):format(dock and dock.label or "Northside Docks", depot and depot.label or "Watson Depot"),
        dockPos = dock and dock.pos or { x = -1815.0, y = 2165.0, z = 8.2 },
        depotId = depot and depot.id or "depot_watson_central",
        depotPos = depot and depot.pos or { x = -1440.0, y = 1035.0, z = 22.7 },
        payout = CivJobsConfig.supplyChain.retrieverPayoutBase or 160,
    }
    Dispatcher().publish(contract)
    return Dispatcher().list("retrieval", "open")
end

function Retrieval.getAvailableManifests()
    local orders = SupplyChain().getOrders({ status = "ordered" })
    local list = {}
    for _, ord in ipairs(orders) do
        list[#list + 1] = {
            targetId = ord.order_id,
            kind = "merchant_order",
            orderId = ord.order_id,
            title = ("Merchant Order %s (%s)"):format(ord.order_id, ord.stall_id),
            payout = CivJobsConfig.supplyChain.retrieverPayoutBase or 160,
            depotId = ord.depot_id,
        }
    end
    for _, c in ipairs(ensureStandingManifest()) do
        if not c.order_id then
            list[#list + 1] = {
                targetId = c.contract_id,
                kind = "standing_restock",
                contractId = c.contract_id,
                title = c.title,
                payout = c.payout,
                depotId = c.depotId,
            }
        end
    end
    return list
end

function Retrieval.getActiveRun(playerId)
    return activeRuns[tonumber(playerId)]
end

function Retrieval.startRun(playerId, targetId)
    local pid = tonumber(playerId)
    if not pid or not Duty().isOnDuty(pid, "retrieval") then
        return false, "must_be_on_retrieval_duty"
    end
    if activeRuns[pid] then
        return false, "retrieval_run_already_active"
    end

    local dock = (CivJobsLocations.wholesaleDocks or {})[1]
    local depot = (CivJobsLocations.fulfillmentDepots or {})[1]
    local run = {
        runId = U.generateId("ret"),
        playerId = pid,
        workEpoch = Duty().getWorkEpoch(pid),
        loaded = false,
        bonusMult = 1.0,
        dockPos = dock and dock.pos or { x = -1815.0, y = 2165.0, z = 8.2 },
        depotId = depot and depot.id or "depot_watson_central",
        depotPos = depot and depot.pos or { x = -1440.0, y = 1035.0, z = 22.7 },
    }

    local chosen = targetId
    if not chosen then
        local avail = Retrieval.getAvailableManifests()
        chosen = avail[1] and avail[1].targetId
    end
    if not chosen then
        return false, "no_manifests_available"
    end

    local order = SupplyChain().getOrder(chosen)
    if order then
        local okClaim, errClaim = SupplyChain().claimRetrieval(pid, chosen)
        if not okClaim then return false, errClaim end
        run.kind = "merchant_order"
        run.orderId = chosen
        run.depotId = order.depot_id or run.depotId
        run.title = ("Merchant Haul: %s"):format(chosen)
    else
        local okClaim, contractOrErr = Dispatcher().claim(pid, chosen)
        if not okClaim then return false, contractOrErr end
        run.kind = "standing_restock"
        run.contractId = chosen
        run.dockPos = contractOrErr.dockPos or run.dockPos
        run.depotId = contractOrErr.depotId or run.depotId
        run.depotPos = contractOrErr.depotPos or run.depotPos
        run.payout = contractOrErr.payout or CivJobsConfig.supplyChain.retrieverPayoutBase or 160
        run.title = contractOrErr.title
    end

    activeRuns[pid] = run
    Duty().recordActivity(pid, "retrieval_start")
    return true, run
end

function Retrieval.beginLoadCargo(playerId, runId)
    local pid = tonumber(playerId)
    local run = pid and activeRuns[pid]
    if not run or (runId and run.runId ~= runId) then
        return false, "no_active_retrieval_run"
    end
    return Minigames().issueChallenge(pid, "cargo", {
        track = "retrieval",
        action = "load",
        runId = run.runId,
    })
end

function Retrieval.finishLoadCargo(playerId, runId, minigameResult)
    local pid = tonumber(playerId)
    local run = pid and activeRuns[pid]
    if not run or (runId and run.runId ~= runId) then
        return false, "no_active_retrieval_run"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, run.workEpoch)
    if not okEpoch then
        activeRuns[pid] = nil
        return false, epochErr
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(pid, minigameResult and minigameResult.token, minigameResult)
        if not okVer then return false, verRes end
        verified = verRes
    end

    run.loaded = true
    run.bonusMult = verified.bonusMultiplier or 1.0
    Duty().recordActivity(pid, "retrieval_load")
    return true, run
end

function Retrieval.completeRun(playerId, runId, depotId)
    local pid = tonumber(playerId)
    local run = pid and activeRuns[pid]
    if not run or (runId and run.runId ~= runId) then
        return false, "no_active_retrieval_run"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, run.workEpoch)
    if not okEpoch then
        activeRuns[pid] = nil
        return false, epochErr
    end
    if not run.loaded then
        return false, "cargo_not_loaded"
    end

    activeRuns[pid] = nil
    local destDepot = depotId or run.depotId

    if run.kind == "merchant_order" and run.orderId then
        local okComp, ord = SupplyChain().completeRetrieval(pid, run.orderId, destDepot, run.bonusMult)
        if not okComp then return false, ord end
        return true, { kind = "merchant_order", order = ord, bonusMult = run.bonusMult }
    end

    local payout = math.max(50, U.round((run.payout or 160) * (run.bonusMult or 1.0)))
    Economy().credit(pid, payout, "civjobs_retrieval_restock", "ret_std:" .. run.runId, {
        kind = "standing_restock",
        jobId = "retrieval",
    })
    Duty().recordActivity(pid, "retrieval_complete")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "retrieval")
    if run.contractId then
        Dispatcher().complete(pid, run.contractId)
    end
    return true, { kind = "standing_restock", payout = payout, bonusMult = run.bonusMult }
end

function Retrieval.onPlayerClockOut(playerId)
    local pid = tonumber(playerId)
    local run = pid and activeRuns[pid]
    if run then
        activeRuns[pid] = nil
        if run.contractId then
            Dispatcher().release(pid, run.contractId)
        end
    end
end

function Retrieval.shutdown()
    activeRuns = {}
end
