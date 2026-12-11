-- Social POS & Consent Engine: two-player point-of-sale offers backed by Open77.playerInteractions and atomic rollback.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local POS = {}
CivJobs.Core.POS = POS

local U = CivJobsUtil
local pendingOffers = {} -- [offerId] = offer

local function Duty()
    return CivJobs.Core.Duty
end

local function Economy()
    return CivJobs.Bridges.Economy
end

local function Stalls()
    return CivJobs.Core.Stalls
end

local function Reputation()
    return CivJobs.Core.Reputation
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

local function checkProximity(sellerId, buyerId)
    if not (Open77 and Open77.players and type(Open77.players.position) == "function") then
        return true
    end
    local okA, posA = pcall(Open77.players.position, sellerId)
    local okB, posB = pcall(Open77.players.position, buyerId)
    if not okA or not okB or not posA or not posB then
        return true
    end
    local maxDist = CivJobsConfig.pos.maxDistanceMeters or 6.0
    return U.dist3D(posA, posB) <= maxDist
end

function POS.createOffer(sellerId, buyerId, spec)
    local sId = tonumber(sellerId)
    local bId = tonumber(buyerId)
    if not sId or not bId or sId == bId or type(spec) ~= "table" then
        return false, "invalid_pos_parties"
    end
    if not Duty().isOnDuty(sId, spec.jobId) then
        return false, "seller_not_on_duty"
    end
    if not checkProximity(sId, bId) then
        return false, "buyer_too_far"
    end

    if Open77 and Open77.playerInteractions and type(Open77.playerInteractions.isReserved) == "function" then
        local okRes, reserved = pcall(Open77.playerInteractions.isReserved, bId)
        if okRes and reserved == true then
            return false, "buyer_busy_in_interaction"
        end
    end

    local subtotal = math.max(1, math.floor(tonumber(spec.subtotal) or 0))
    local tip = math.max(0, math.floor(tonumber(spec.tip) or 0))
    local cutRate = CivJobsConfig.pos.societyCutRate or 0.10
    local societyCut = math.floor(subtotal * cutRate)
    local offerId = U.generateId("offer")
    local opId = spec.opId or ("pos:" .. offerId)

    local interactionId = nil
    if Open77 and Open77.playerInteractions and type(Open77.playerInteractions.request) == "function" then
        local okReq, state, reason = pcall(Open77.playerInteractions.request, sId, bId, spec.kind or "civjobs_pos", {
            label = spec.label or "Civilian Service Offer",
            amount = subtotal + tip,
            timeoutMs = (CivJobsConfig.pos.offerTimeoutSec or 45) * 1000,
        })
        if not okReq or not state then
            return false, reason or "player_interaction_rejected"
        end
        interactionId = state.id or state.interactionId
    end

    local offer = {
        offerId = offerId,
        opId = opId,
        interactionId = interactionId,
        sellerId = sId,
        buyerId = bId,
        sellerWorkEpoch = Duty().getWorkEpoch(sId),
        jobId = spec.jobId,
        kind = spec.kind or "sale",
        label = spec.label or "Civilian Service",
        items = spec.items or {},
        stallId = spec.stallId,
        subtotal = subtotal,
        tip = tip,
        societyCut = societyCut,
        societyAccount = spec.societyAccount or (CivJobsConfig.jobs[spec.jobId] and CivJobsConfig.jobs[spec.jobId].societyAccount),
        status = "pending",
        createdAt = U.nowUnix(),
    }
    pendingOffers[offerId] = offer

    if Open77 and Open77.net and type(Open77.net.emitClient) == "function" then
        pcall(Open77.net.emitClient, "civjobs:pos:offerReceived", bId, offer)
    end
    return true, offer
end

function POS.respondOffer(buyerId, offerId, accepted)
    local bId = tonumber(buyerId)
    local offer = pendingOffers[offerId]
    if not offer then return false, "offer_not_found" end
    if offer.buyerId ~= bId then return false, "not_offer_recipient" end
    if offer.status ~= "pending" then return false, "offer_not_pending" end

    if not accepted then
        offer.status = "declined"
        pendingOffers[offerId] = nil
        if offer.interactionId and Open77 and Open77.playerInteractions and type(Open77.playerInteractions.cancel) == "function" then
            pcall(Open77.playerInteractions.cancel, offer.interactionId, "declined")
        end
        if CivJobs.Jobs and CivJobs.Jobs.StreetFood and CivJobs.Jobs.StreetFood.onPosSettled then
            CivJobs.Jobs.StreetFood.onPosSettled(offer, false)
        end
        if CivJobs.Jobs and CivJobs.Jobs.Stylist and CivJobs.Jobs.Stylist.onPosSettled then
            CivJobs.Jobs.Stylist.onPosSettled(offer, false)
        end
        return true, offer
    end

    -- Verify seller workEpoch is still live
    local okEpoch, epochErr = Duty().verifyEpoch(offer.sellerId, offer.sellerWorkEpoch)
    if not okEpoch then
        offer.status = "cancelled"
        pendingOffers[offerId] = nil
        return false, epochErr
    end
    if not checkProximity(offer.sellerId, offer.buyerId) then
        return false, "buyer_too_far"
    end

    -- Consume stall stock first (rollback if economy transfer fails)
    local consumed = {}
    if offer.stallId and type(offer.items) == "table" then
        for _, item in ipairs(offer.items) do
            local qty = math.max(1, math.floor(tonumber(item.qty or item.quantity) or 1))
            local res, err = Stalls().consumeStock(offer.stallId, item.itemType, item.itemRecord, qty)
            if not res then
                for _, prev in ipairs(consumed) do
                    Stalls().addStock(offer.stallId, prev.itemType, prev.itemRecord, prev.qty)
                end
                offer.status = "failed"
                pendingOffers[offerId] = nil
                return false, err or "insufficient_stall_stock"
            end
            consumed[#consumed + 1] = { itemType = item.itemType, itemRecord = item.itemRecord, qty = qty }
        end
    end

    local okPay, payResOrErr = Economy().transferP2P(
        offer.buyerId,
        offer.sellerId,
        offer.subtotal,
        offer.tip,
        offer.societyAccount,
        offer.societyCut,
        offer.opId,
        { jobId = offer.jobId, stallId = offer.stallId, label = offer.label }
    )
    if not okPay then
        for _, prev in ipairs(consumed) do
            Stalls().addStock(offer.stallId, prev.itemType, prev.itemRecord, prev.qty)
        end
        offer.status = "failed"
        pendingOffers[offerId] = nil
        return false, payResOrErr or "payment_failed"
    end

    offer.status = "settled"
    pendingOffers[offerId] = nil

    Duty().recordActivity(offer.sellerId, "pos_sale")
    Duty().addShiftEarnings(offer.sellerId, math.max(0, offer.subtotal - offer.societyCut), offer.tip)
    Reputation().recordCompletion(offer.sellerId, offer.jobId)

    if CivJobs.Jobs and CivJobs.Jobs.StreetFood and CivJobs.Jobs.StreetFood.onPosSettled then
        CivJobs.Jobs.StreetFood.onPosSettled(offer, true)
    end
    if CivJobs.Jobs and CivJobs.Jobs.Stylist and CivJobs.Jobs.Stylist.onPosSettled then
        CivJobs.Jobs.Stylist.onPosSettled(offer, true)
    end

    return true, offer
end

function POS.getOffer(offerId)
    return pendingOffers[offerId]
end

function POS.cancelByPlayer(playerId, reason)
    local pid = tonumber(playerId)
    if not pid then return end
    for offerId, offer in pairs(pendingOffers) do
        if offer.sellerId == pid or offer.buyerId == pid then
            offer.status = "cancelled"
            pendingOffers[offerId] = nil
            if offer.interactionId and Open77 and Open77.playerInteractions and type(Open77.playerInteractions.cancel) == "function" then
                pcall(Open77.playerInteractions.cancel, offer.interactionId, reason or "cancelled")
            end
        end
    end
end
