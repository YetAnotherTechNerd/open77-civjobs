-- Track 4: Last-Mile Delivery & Courier (depot -> live tent drop-off mat / parcel lockers).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local Delivery = {}
CivJobs.Jobs.Delivery = Delivery

local U = CivJobsUtil
local activeDeliveries = {} -- [playerId] = delivery
local parcelCounter = 0

local function Duty() return CivJobs.Core.Duty end
local function SupplyChain() return CivJobs.Core.SupplyChain end
local function Dispatcher() return CivJobs.Core.Dispatcher end
local function Economy() return CivJobs.Bridges.Economy end
local function Reputation() return CivJobs.Core.Reputation end
local function Minigames() return CivJobs.Core.Minigames end
local function Stalls() return CivJobs.Core.Stalls end

local function ensureParcelContract()
    local open = Dispatcher().list("delivery", "open")
    if #open > 0 then return open end

    parcelCounter = parcelCounter + 1
    local zones = CivJobsLocations.vendorZones or {}
    local zone = zones[((parcelCounter - 1) % math.max(1, #zones)) + 1]
    local contract = {
        contract_id = ("parcel_%d_%d"):format(U.nowUnix(), parcelCounter),
        job_id = "delivery",
        kind = "parcel_locker",
        title = ("Megabuilding Parcel Drop -> %s"):format(zone and zone.label or "Kabuki Market"),
        dropPos = zone and zone.center or { x = -1198.0, y = 1236.0, z = 22.8 },
        payout = CivJobsConfig.supplyChain.courierPayoutBase or 140,
    }
    Dispatcher().publish(contract)
    return Dispatcher().list("delivery", "open")
end

function Delivery.getAvailableDeliveries()
    local orders = SupplyChain().getOrders({ status = "staged_at_depot" })
    local list = {}
    for _, ord in ipairs(orders) do
        list[#list + 1] = {
            targetId = ord.order_id,
            kind = "merchant_delivery",
            orderId = ord.order_id,
            stallId = ord.stall_id,
            title = ("Tent Crate Drop: %s (%s)"):format(ord.stall_id, ord.order_id),
            payout = math.max(ord.delivery_fee or 60, CivJobsConfig.supplyChain.courierPayoutBase or 140),
            dropPos = ord.drop_pos or Stalls().getDropPosition(ord.stall_id),
        }
    end
    for _, c in ipairs(ensureParcelContract()) do
        if not c.order_id then
            list[#list + 1] = {
                targetId = c.contract_id,
                kind = "parcel_locker",
                contractId = c.contract_id,
                title = c.title,
                payout = c.payout,
                dropPos = c.dropPos,
            }
        end
    end
    return list
end

function Delivery.getActiveDelivery(playerId)
    return activeDeliveries[tonumber(playerId)]
end

function Delivery.startDelivery(playerId, targetId)
    local pid = tonumber(playerId)
    if not pid or not Duty().isOnDuty(pid, "delivery") then
        return false, "must_be_on_delivery_duty"
    end
    if activeDeliveries[pid] then
        return false, "delivery_already_active"
    end

    local chosen = targetId
    if not chosen then
        local avail = Delivery.getAvailableDeliveries()
        chosen = avail[1] and avail[1].targetId
    end
    if not chosen then
        return false, "no_deliveries_available"
    end

    local delivery = {
        deliveryId = U.generateId("del"),
        playerId = pid,
        workEpoch = Duty().getWorkEpoch(pid),
        handoffVerified = false,
        bonusMult = 1.0,
    }

    local order = SupplyChain().getOrder(chosen)
    if order then
        local okClaim, errOrOrd = SupplyChain().claimDelivery(pid, chosen)
        if not okClaim then return false, errOrOrd end
        delivery.kind = "merchant_delivery"
        delivery.orderId = chosen
        delivery.stallId = errOrOrd.stall_id
        delivery.dropPos = errOrOrd.drop_pos or Stalls().getDropPosition(errOrOrd.stall_id)
        delivery.title = ("Tent Drop: %s"):format(errOrOrd.stall_id)
    else
        local okClaim, contractOrErr = Dispatcher().claim(pid, chosen)
        if not okClaim then return false, contractOrErr end
        delivery.kind = "parcel_locker"
        delivery.contractId = chosen
        delivery.dropPos = contractOrErr.dropPos
        delivery.payout = contractOrErr.payout or CivJobsConfig.supplyChain.courierPayoutBase or 140
        delivery.title = contractOrErr.title
    end

    activeDeliveries[pid] = delivery
    Duty().recordActivity(pid, "delivery_start")
    return true, delivery
end

function Delivery.beginHandOff(playerId, deliveryId)
    local pid = tonumber(playerId)
    local del = pid and activeDeliveries[pid]
    if not del or (deliveryId and del.deliveryId ~= deliveryId) then
        return false, "no_active_delivery"
    end
    return Minigames().issueChallenge(pid, "cargo", {
        track = "delivery",
        action = "handoff",
        deliveryId = del.deliveryId,
    })
end

function Delivery.finishHandOff(playerId, deliveryId, minigameResult)
    local pid = tonumber(playerId)
    local del = pid and activeDeliveries[pid]
    if not del or (deliveryId and del.deliveryId ~= deliveryId) then
        return false, "no_active_delivery"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, del.workEpoch)
    if not okEpoch then
        activeDeliveries[pid] = nil
        return false, epochErr
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(pid, minigameResult and minigameResult.token, minigameResult)
        if not okVer then return false, verRes end
        verified = verRes
    end

    del.handoffVerified = true
    del.bonusMult = verified.bonusMultiplier or 1.0
    Duty().recordActivity(pid, "delivery_handoff")
    return true, del
end

function Delivery.completeDelivery(playerId, deliveryId, opts)
    local pid = tonumber(playerId)
    local del = pid and activeDeliveries[pid]
    if not del or (deliveryId and del.deliveryId ~= deliveryId) then
        return false, "no_active_delivery"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, del.workEpoch)
    if not okEpoch then
        activeDeliveries[pid] = nil
        return false, epochErr
    end

    activeDeliveries[pid] = nil

    if del.kind == "merchant_delivery" and del.orderId then
        local okComp, ord = SupplyChain().completeDelivery(pid, del.orderId, del.bonusMult)
        if not okComp then return false, ord end

        local expressBonus = 0
        if type(opts) == "table" and opts.faceToFace == true then
            expressBonus = 25
            Economy().credit(pid, expressBonus, "civjobs_courier_express_tip", "exp_tip:" .. del.orderId, {
                kind = "courier_tip",
                jobId = "delivery",
                tip = expressBonus,
            })
            Duty().addShiftEarnings(pid, 0, expressBonus)
        end
        return true, { kind = "merchant_delivery", order = ord, expressBonus = expressBonus }
    end

    local payout = math.max(50, U.round((del.payout or 140) * (del.bonusMult or 1.0)))
    Economy().credit(pid, payout, "civjobs_parcel_delivery", "del_std:" .. del.deliveryId, {
        kind = "parcel_locker",
        jobId = "delivery",
    })
    Duty().recordActivity(pid, "delivery_complete")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "delivery")
    if del.contractId then
        Dispatcher().complete(pid, del.contractId)
    end
    return true, { kind = "parcel_locker", payout = payout }
end

function Delivery.onPlayerClockOut(playerId)
    local pid = tonumber(playerId)
    local del = pid and activeDeliveries[pid]
    if del then
        activeDeliveries[pid] = nil
        if del.contractId then
            Dispatcher().release(pid, del.contractId)
        end
    end
end

function Delivery.shutdown()
    activeDeliveries = {}
end
