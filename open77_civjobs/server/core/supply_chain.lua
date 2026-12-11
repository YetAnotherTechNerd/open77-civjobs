-- Supply Chain Orchestrator: Merchant wholesale ordering -> Goods Retrieval -> Depot Staging -> Last-Mile Delivery -> Unpack.
-- Includes escrow, anti-self-deal checks, and low-population fallbacks (autoStageTimeoutSec / selfPickupTimeoutSec).

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local SC = {}
CivJobs.Core.SupplyChain = SC

local U = CivJobsUtil
local cratePropsByOrder = {} -- [orderId] = propId

local function Persistence()
    return CivJobs.Bridges.Persistence
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

local function Economy()
    return CivJobs.Bridges.Economy
end

local function Stalls()
    return CivJobs.Core.Stalls
end

local function Duty()
    return CivJobs.Core.Duty
end

local function Reputation()
    return CivJobs.Core.Reputation
end

local function Dispatcher()
    return CivJobs.Core.Dispatcher
end

local function removeOrderCrateProp(orderId)
    local propId = cratePropsByOrder[orderId]
    cratePropsByOrder[orderId] = nil
    if propId and Open77 and Open77.props and type(Open77.props.remove) == "function" then
        pcall(Open77.props.remove, propId)
    end
end

function SC.getOrder(orderId)
    return Persistence().getSupplyOrder(orderId)
end

function SC.getOrders(filter)
    local status = type(filter) == "table" and filter.status or nil
    local orders = Persistence().listSupplyOrders(status)
    if type(filter) ~= "table" then
        return orders
    end
    local out = {}
    for _, o in ipairs(orders) do
        local keep = true
        if filter.merchantKey and o.merchant_key ~= filter.merchantKey then keep = false end
        if filter.stallId and o.stall_id ~= filter.stallId then keep = false end
        if filter.category and o.category ~= filter.category then keep = false end
        if keep then out[#out + 1] = o end
    end
    return out
end

function SC.createOrder(playerId, stallId, category, rawItems)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return false, "invalid_player" end
    local charKey = Identity().getCharacterKey(pid)

    local stall = Stalls().getStall(stallId)
    if not stall then
        return false, "stall_not_found"
    end
    if stall.owner_key ~= charKey then
        return false, "not_stall_owner"
    end
    if type(rawItems) ~= "table" or #rawItems == 0 then
        return false, "empty_order"
    end

    local validatedItems = {}
    local wholesaleCost = 0
    local totalCrates = 0

    for _, req in ipairs(rawItems) do
        local itemType = req.itemType or (category == "streetfood" and "ingredient" or "garment")
        local itemId = req.itemId or req.id
        local crates = math.floor(tonumber(req.crates or req.quantity) or 0)
        local catItem = CivJobsCatalogue.findWholesaleItem(itemType, itemId)
        if not catItem or crates <= 0 or crates > 20 then
            return false, "invalid_order_item:" .. tostring(itemId)
        end
        local lineCost = catItem.wholesalePrice * crates
        wholesaleCost = wholesaleCost + lineCost
        totalCrates = totalCrates + crates
        validatedItems[#validatedItems + 1] = {
            itemType = itemType,
            itemRecord = catItem.id,
            label = catItem.label,
            crates = crates,
            unitsPerCrate = catItem.unitsPerCrate or 1,
            totalUnits = crates * (catItem.unitsPerCrate or 1),
            unitWholesale = catItem.wholesalePrice,
            defaultRetail = catItem.defaultRetail,
        }
    end

    local cfg = CivJobsConfig.supplyChain
    local deliveryFee = (cfg.baseDeliveryFee or 60) + (totalCrates * (cfg.perUnitDeliveryFee or 8))
    local totalEscrow = wholesaleCost + deliveryFee
    local orderId = U.generateId("ord")

    local okDebit, debitErr = Economy().debit(pid, totalEscrow, "civjobs_supply_escrow", "escrow:" .. orderId, {
        kind = "supply_escrow",
        jobId = stall.job_id,
    })
    if not okDebit then
        return false, debitErr or "insufficient_funds"
    end

    local defaultDepot = CivJobsLocations.fulfillmentDepots and CivJobsLocations.fulfillmentDepots[1]
    local dropPos = Stalls().getDropPosition(stall.stall_id)

    local order = {
        order_id = orderId,
        stall_id = stall.stall_id,
        merchant_key = charKey,
        category = category or stall.job_id,
        items = validatedItems,
        wholesale_cost = wholesaleCost,
        delivery_fee = deliveryFee,
        status = "ordered",
        depot_id = defaultDepot and defaultDepot.id or "depot_watson_central",
        drop_pos = dropPos,
        created_at = U.nowUnix(),
        updated_at = U.nowUnix(),
    }
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "supply_order_create")

    if Dispatcher() and Dispatcher().complete then
        Dispatcher().complete(pid, "ret:" .. orderId)
    end
    if Dispatcher() and Dispatcher().publish then
        Dispatcher().publish({
            contract_id = "ret:" .. orderId,
            job_id = "retrieval",
            kind = "supply_retrieval",
            order_id = orderId,
            title = ("Wholesale Haul: %s (%d crates)"):format(stall.shop_name, totalCrates),
            depot_id = order.depot_id,
            payout = cfg.retrieverPayoutBase or 160,
        })
    end

    return true, order
end

function SC.claimRetrieval(playerId, orderId)
    local pid = tonumber(playerId)
    if not Duty().isOnDuty(pid, "retrieval") then
        return false, "must_be_on_retrieval_duty"
    end
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if order.status ~= "ordered" then
        return false, "invalid_order_status:" .. tostring(order.status)
    end
    order.status = "retrieving"
    order.retriever_key = Identity().getCharacterKey(pid)
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "retrieval_claim")
    return true, order
end

function SC.completeRetrieval(playerId, orderId, depotId, bonusMult)
    local pid = tonumber(playerId)
    if not Duty().isOnDuty(pid, "retrieval") then
        return false, "must_be_on_retrieval_duty"
    end
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if order.status ~= "retrieving" and order.status ~= "ordered" then
        return false, "invalid_order_status:" .. tostring(order.status)
    end

    local charKey = Identity().getCharacterKey(pid)
    if order.status == "retrieving" and order.retriever_key and order.retriever_key ~= charKey then
        return false, "claimed_by_other_hauler"
    end

    order.status = "staged_at_depot"
    order.retriever_key = charKey
    order.depot_id = depotId or order.depot_id
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "retrieval_complete")

    local isSelfDeal = CivJobsConfig.supplyChain.antiSelfDeal and (charKey == order.merchant_key)
    local mult = U.clamp(tonumber(bonusMult) or 1.0, 0.8, 1.5)
    local payout = U.round((CivJobsConfig.supplyChain.retrieverPayoutBase or 160) * (isSelfDeal and 0.5 or mult))

    Economy().credit(pid, payout, "civjobs_retrieval", "ret_pay:" .. orderId, {
        kind = "retrieval_payout",
        jobId = "retrieval",
    })
    Duty().addShiftEarnings(pid, payout, 0)

    if not isSelfDeal then
        Reputation().recordCompletion(pid, "retrieval")
    end

    if Dispatcher() and Dispatcher().complete then
        Dispatcher().complete(pid, "ret:" .. orderId)
    end
    if Dispatcher() and Dispatcher().publish then
        Dispatcher().publish({
            contract_id = "del:" .. orderId,
            job_id = "delivery",
            kind = "supply_delivery",
            order_id = orderId,
            title = ("Courier Drop: %s"):format(order.stall_id),
            depot_id = order.depot_id,
            payout = order.delivery_fee,
        })
    end

    return true, order
end

function SC.claimDelivery(playerId, orderId)
    local pid = tonumber(playerId)
    if not Duty().isOnDuty(pid, "delivery") then
        return false, "must_be_on_delivery_duty"
    end
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if order.status ~= "staged_at_depot" then
        return false, "invalid_order_status:" .. tostring(order.status)
    end
    order.status = "out_for_delivery"
    order.courier_key = Identity().getCharacterKey(pid)
    order.drop_pos = Stalls().getDropPosition(order.stall_id) or order.drop_pos
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "delivery_claim")
    return true, order
end

function SC.completeDelivery(playerId, orderId, bonusMult)
    local pid = tonumber(playerId)
    if not Duty().isOnDuty(pid, "delivery") then
        return false, "must_be_on_delivery_duty"
    end
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if order.status ~= "out_for_delivery" and order.status ~= "staged_at_depot" then
        return false, "invalid_order_status:" .. tostring(order.status)
    end

    local charKey = Identity().getCharacterKey(pid)
    if order.status == "out_for_delivery" and order.courier_key and order.courier_key ~= charKey then
        return false, "claimed_by_other_courier"
    end

    local dropPos = Stalls().getDropPosition(order.stall_id) or order.drop_pos
    order.drop_pos = dropPos
    order.status = "delivered"
    order.courier_key = charKey
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "delivery_complete")

    -- Spawn physical crate on the tent drop-off mat if Open77.props is available
    local stall = Stalls().getStall(order.stall_id)
    if stall and (stall.is_deployed == 1 or stall.is_deployed == true) and dropPos
        and Open77 and Open77.props and type(Open77.props.create) == "function" then
        local ok, propId = pcall(Open77.props.create, {
            model = "crate.cargo",
            position = { x = dropPos.x, y = dropPos.y, z = dropPos.z or 0 },
            yaw = dropPos.yaw or 0,
        })
        if ok and propId then
            cratePropsByOrder[orderId] = propId
        end
    end

    local isSelfDeal = CivJobsConfig.supplyChain.antiSelfDeal and (charKey == order.merchant_key)
    local mult = U.clamp(tonumber(bonusMult) or 1.0, 0.8, 1.5)
    local basePay = math.max(order.delivery_fee or 60, CivJobsConfig.supplyChain.courierPayoutBase or 140)
    local payout = U.round(basePay * (isSelfDeal and 0.5 or mult))

    Economy().credit(pid, payout, "civjobs_delivery", "del_pay:" .. orderId, {
        kind = "delivery_payout",
        jobId = "delivery",
    })
    Duty().addShiftEarnings(pid, payout, 0)

    if not isSelfDeal then
        Reputation().recordCompletion(pid, "delivery")
    end
    if Dispatcher() and Dispatcher().complete then
        Dispatcher().complete(pid, "del:" .. orderId)
    end

    return true, order
end

function SC.unpackOrder(playerId, orderId)
    local pid = tonumber(playerId)
    local charKey = Identity().getCharacterKey(pid)
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if order.merchant_key ~= charKey then
        return false, "not_order_merchant"
    end
    if order.status ~= "delivered" then
        return false, "order_not_delivered"
    end

    for _, item in ipairs(order.items or {}) do
        Stalls().addStock(order.stall_id, item.itemType, item.itemRecord, item.totalUnits, item.defaultRetail)
    end

    removeOrderCrateProp(orderId)
    order.status = "unpacked"
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "unpack_crate")

    local stall = Stalls().getStall(order.stall_id)
    if stall then
        Reputation().recordCompletion(pid, stall.job_id)
    end

    return true, order
end

-- Low-pop fallback: Merchant picks up staged or overdue order directly
function SC.selfPickupOrder(playerId, orderId)
    local pid = tonumber(playerId)
    local charKey = Identity().getCharacterKey(pid)
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if order.merchant_key ~= charKey then
        return false, "not_order_merchant"
    end

    local now = U.nowUnix()
    local age = now - (tonumber(order.created_at) or now)
    local selfTimeout = CivJobsConfig.supplyChain.selfPickupTimeoutSec or 600
    local eligibleStatus = (order.status == "staged_at_depot")
        or (order.status == "ordered" and age >= selfTimeout)
    if not eligibleStatus then
        return false, "self_pickup_not_available_yet"
    end

    for _, item in ipairs(order.items or {}) do
        Stalls().addStock(order.stall_id, item.itemType, item.itemRecord, item.totalUnits, item.defaultRetail)
    end

    order.status = "unpacked"
    Persistence().saveSupplyOrder(order)
    Duty().recordActivity(pid, "self_pickup")

    -- Refund delivery fee since merchant hauled it themselves
    if (order.delivery_fee or 0) > 0 then
        Economy().credit(pid, order.delivery_fee, "civjobs_self_pickup_refund", "sp_refund:" .. orderId, {
            kind = "delivery_fee_refund",
            jobId = "supply_chain",
        })
    end
    return true, order
end

function SC.cancelOrder(playerId, orderId, reason)
    local pid = tonumber(playerId)
    local order = SC.getOrder(orderId)
    if not order then return false, "order_not_found" end
    if pid and order.merchant_key ~= Identity().getCharacterKey(pid) then
        return false, "not_order_merchant"
    end
    if order.status ~= "ordered" and order.status ~= "staged_at_depot" then
        return false, "cannot_cancel_in_transit"
    end

    order.status = reason == "expired" and "refunded" or "cancelled"
    Persistence().saveSupplyOrder(order)

    local refundAmt = (order.wholesale_cost or 0) + (order.delivery_fee or 0)
    if pid and refundAmt > 0 then
        Economy().credit(pid, refundAmt, "civjobs_order_refund", "ord_refund:" .. orderId, {
            kind = "supply_refund",
            jobId = "supply_chain",
        })
    end
    return true, order
end

function SC.tick(nowUnix)
    local now = nowUnix or U.nowUnix()
    local autoStageSec = CivJobsConfig.supplyChain.autoStageTimeoutSec or 300
    local expirySec = CivJobsConfig.supplyChain.expiryRefundSec or 1800

    local openOrders = Persistence().listSupplyOrders()
    for _, order in ipairs(openOrders) do
        local age = now - (tonumber(order.created_at) or now)
        if order.status == "ordered" and age >= autoStageSec then
            order.status = "staged_at_depot"
            Persistence().saveSupplyOrder(order)
        elseif (order.status == "ordered" or order.status == "staged_at_depot") and age >= expirySec then
            order.status = "refunded"
            Persistence().saveSupplyOrder(order)
            -- Refund to profile directly if merchant is offline or online
            local refundAmt = (order.wholesale_cost or 0) + (order.delivery_fee or 0)
            if refundAmt > 0 and not Persistence().hasTransaction("ord_refund:" .. order.order_id) then
                Persistence().mutateProfileAtomic(order.merchant_key, function(prof)
                    prof.standalone_cash = (tonumber(prof.standalone_cash) or 0) + refundAmt
                    return prof
                end)
                Persistence().recordTransaction({
                    op_id = "ord_refund:" .. order.order_id,
                    kind = "supply_refund",
                    job_id = "supply_chain",
                    actor_key = order.merchant_key,
                    amount = refundAmt,
                })
            end
        end
    end
end

function SC.shutdown()
    for orderId in pairs(cratePropsByOrder) do
        removeOrderCrateProp(orderId)
    end
end
