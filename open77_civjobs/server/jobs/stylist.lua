-- Track 2: Boutique & Stylist (Fitting Pad sessions, 64-item stocked Lookbook, live open77_appearance try-on, tailoring, consented purchase).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local Stylist = {}
CivJobs.Jobs.Stylist = Stylist

local U = CivJobsUtil
local sessionsById = {}          -- [sessionId] = session
local activeSessionByStylist = {} -- [stylistId] = sessionId
local activeSessionByCustomer = {} -- [customerId] = sessionId
local pendingOfferSessions = {}  -- [offerId] = sessionId

local function Duty() return CivJobs.Core.Duty end
local function Stalls() return CivJobs.Core.Stalls end
local function Identity() return CivJobs.Bridges.JobsIdentity end
local function Wardrobe() return CivJobs.Bridges.Wardrobe end
local function Reputation() return CivJobs.Core.Reputation end
local function Minigames() return CivJobs.Core.Minigames end
local function POS() return CivJobs.Core.POS end

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function clearCustomerTempOutfit(customerId)
    if isResourceRunning("open77_appearance") and exports and exports.open77_appearance then
        pcall(function()
            exports.open77_appearance:clearTemporaryOutfit(customerId)
        end)
    end
end

local function setCustomerTempOutfit(customerId, slots)
    if not (isResourceRunning("open77_appearance") and exports and exports.open77_appearance) then
        return true
    end
    local ok, res, reason = pcall(function()
        return exports.open77_appearance:setTemporaryOutfit(customerId, slots)
    end)
    if not ok then
        return false, tostring(res)
    end
    if res == false then
        return false, reason or "appearance_rejected"
    end
    return true
end

local function checkProximity(aId, bId)
    if not (Open77 and Open77.players and type(Open77.players.position) == "function") then
        return true
    end
    local okA, posA = pcall(Open77.players.position, aId)
    local okB, posB = pcall(Open77.players.position, bId)
    if not okA or not okB or not posA or not posB then
        return true
    end
    return U.dist3D(posA, posB) <= (CivJobsConfig.pos.maxDistanceMeters or 6.0)
end

local function cleanupSession(session, reason)
    if not session then return end
    sessionsById[session.sessionId] = nil
    if activeSessionByStylist[session.stylistId] == session.sessionId then
        activeSessionByStylist[session.stylistId] = nil
    end
    if activeSessionByCustomer[session.customerId] == session.sessionId then
        activeSessionByCustomer[session.customerId] = nil
    end
    clearCustomerTempOutfit(session.customerId)
    session.status = reason or "closed"
end

function Stylist.getActiveSession(playerId)
    local pid = tonumber(playerId)
    if not pid then return nil end
    local sid = activeSessionByStylist[pid] or activeSessionByCustomer[pid]
    return sid and sessionsById[sid] or nil
end

function Stylist.startFittingInvite(stylistId, customerId)
    local sId = tonumber(stylistId)
    local cId = tonumber(customerId)
    if not sId or not cId or sId == cId then
        return false, "invalid_stylist_parties"
    end
    if not Duty().isOnDuty(sId, "stylist") then
        return false, "must_be_on_stylist_duty"
    end
    local tent = Stalls().getPlayerActiveTent(sId)
    if not tent then
        return false, "deployed_tent_required"
    end
    if not checkProximity(sId, cId) then
        return false, "customer_too_far"
    end

    -- Single-owner temporary outfit pre-check
    if Duty().isOnDuty(cId) then
        return false, "customer_wearing_shift_uniform"
    end
    if activeSessionByStylist[sId] or activeSessionByCustomer[cId] then
        return false, "fitting_session_already_active"
    end

    local interactionId = nil
    if Open77 and Open77.playerInteractions and type(Open77.playerInteractions.request) == "function" then
        local okReq, state, reason = pcall(Open77.playerInteractions.request, sId, cId, "style_session", {
            label = ("Styling Session at %s"):format(tent.shop_name),
            timeoutMs = (CivJobsConfig.pos.offerTimeoutSec or 45) * 1000,
        })
        if not okReq or not state then
            return false, reason or "player_interaction_rejected"
        end
        interactionId = state.id or state.interactionId
    end

    local sessionId = U.generateId("fit")
    local padPos = U.offsetFromYaw({ x = tent.pos_x, y = tent.pos_y, z = tent.pos_z }, tent.yaw or 0, 2.2, -1.0, 0.0)
    local session = {
        sessionId = sessionId,
        stylistId = sId,
        customerId = cId,
        stallId = tent.stall_id,
        shopName = tent.shop_name,
        stylistWorkEpoch = Duty().getWorkEpoch(sId),
        padPos = padPos,
        interactionId = interactionId,
        status = "invited",
        draftSlots = {},
        customTailored = false,
        createdAt = U.nowUnix(),
    }

    sessionsById[sessionId] = session
    activeSessionByStylist[sId] = sessionId
    activeSessionByCustomer[cId] = sessionId
    return true, session
end

function Stylist.respondFittingInvite(customerId, sessionId, accepted)
    local cId = tonumber(customerId)
    local session = sessionsById[sessionId]
    if not session or session.customerId ~= cId then
        return false, "session_not_found"
    end
    if session.status ~= "invited" then
        return false, "session_not_invited"
    end

    if not accepted then
        cleanupSession(session, "declined")
        return true, session
    end

    local okEpoch, epochErr = Duty().verifyEpoch(session.stylistId, session.stylistWorkEpoch)
    if not okEpoch then
        cleanupSession(session, "stale_job_epoch")
        return false, epochErr
    end
    if Duty().isOnDuty(cId) then
        cleanupSession(session, "customer_wearing_shift_uniform")
        return false, "customer_wearing_shift_uniform"
    end

    session.status = "active"
    Duty().recordActivity(session.stylistId, "stylist_session_start")
    return true, session
end

function Stylist.getLookbookPage(stylistId, sessionId, filters, page, pageSize)
    local sId = tonumber(stylistId)
    local session = sessionId and sessionsById[sessionId] or Stylist.getActiveSession(sId)
    local stallId = session and session.stallId
    if not stallId then
        local tent = Stalls().getPlayerActiveTent(sId)
        stallId = tent and tent.stall_id
    end
    if not stallId then
        return false, "no_boutique_stall"
    end

    if CivJobsConfig.stalls.infiniteStock then
        return true, CivJobsCatalogue.queryWholesale("garment", filters, page, pageSize)
    end

    local inv = Stalls().getInventory(stallId)
    local f = type(filters) == "table" and filters or {}
    local search = type(f.search) == "string" and f.search:lower() or ""
    local slotFilter = type(f.slot) == "string" and f.slot ~= "" and f.slot or nil
    local styleFilter = type(f.style) == "string" and f.style ~= "" and f.style or nil

    local stocked = {}
    for _, row in ipairs(inv) do
        if row.item_type == "garment" and (tonumber(row.quantity) or 0) > 0 then
            local cat = CivJobsCatalogue.findWholesaleItem("garment", row.item_record)
            if cat then
                local match = true
                if slotFilter and cat.slot ~= slotFilter then match = false end
                if match and styleFilter and cat.style ~= styleFilter then match = false end
                if match and search ~= "" then
                    local hay = ((cat.label or "") .. " " .. (cat.id or "") .. " " .. (cat.style or "")):lower()
                    if not hay:find(search, 1, true) then match = false end
                end
                if match then
                    stocked[#stocked + 1] = {
                        id = cat.id,
                        itemType = "garment",
                        slot = cat.slot,
                        label = cat.label,
                        style = cat.style,
                        quantity = tonumber(row.quantity) or 0,
                        retailPrice = (tonumber(row.retail_price) or 0) > 0 and tonumber(row.retail_price) or cat.defaultRetail,
                    }
                end
            end
        end
    end

    return true, U.paginate(stocked, page or 1, math.min(tonumber(pageSize) or 64, 64))
end

local function buildStockLookup(stallId)
    local inv = Stalls().getInventory(stallId)
    local map = {}
    for _, row in ipairs(inv) do
        if row.item_type == "garment" and (tonumber(row.quantity) or 0) > 0 then
            map[row.item_record] = row
        end
    end
    return map
end

function Stylist.previewOutfit(stylistId, sessionId, draftSlots)
    local sId = tonumber(stylistId)
    local session = sessionId and sessionsById[sessionId] or Stylist.getActiveSession(sId)
    if not session or session.stylistId ~= sId or session.status ~= "active" then
        return false, "no_active_fitting_session"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(sId, session.stylistWorkEpoch)
    if not okEpoch then
        cleanupSession(session, "stale_job_epoch")
        return false, epochErr
    end
    if type(draftSlots) ~= "table" or next(draftSlots) == nil then
        return false, "empty_draft_outfit"
    end

    local stockMap = CivJobsConfig.stalls.infiniteStock and nil or buildStockLookup(session.stallId)
    local cleanSlots = {}
    for slot, record in pairs(draftSlots) do
        if record and record ~= false then
            local cat = CivJobsCatalogue.findWholesaleItem("garment", record)
            if not cat or cat.slot ~= slot then
                return false, "invalid_garment_slot:" .. tostring(record)
            end
            if stockMap and not stockMap[record] then
                return false, "garment_not_in_stock:" .. tostring(record)
            end
            cleanSlots[slot] = record
        end
    end
    if next(cleanSlots) == nil then
        return false, "empty_draft_outfit"
    end

    local okApp, appErr = setCustomerTempOutfit(session.customerId, cleanSlots)
    if not okApp then
        if appErr == "owned_by_other_resource" then
            cleanupSession(session, "owned_by_other_resource")
        end
        return false, appErr
    end

    session.draftSlots = cleanSlots
    Duty().recordActivity(sId, "stylist_preview")
    return true, session
end

function Stylist.startTailoring(stylistId, sessionId)
    local sId = tonumber(stylistId)
    local session = sessionId and sessionsById[sessionId] or Stylist.getActiveSession(sId)
    if not session or session.stylistId ~= sId or session.status ~= "active" then
        return false, "no_active_fitting_session"
    end
    return Minigames().issueChallenge(sId, "tailoring", {
        track = "stylist",
        action = "tailor",
        sessionId = session.sessionId,
    })
end

function Stylist.finishTailoring(stylistId, sessionId, minigameResult)
    local sId = tonumber(stylistId)
    local session = sessionId and sessionsById[sessionId] or Stylist.getActiveSession(sId)
    if not session or session.stylistId ~= sId or session.status ~= "active" then
        return false, "no_active_fitting_session"
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(sId, minigameResult and minigameResult.token, minigameResult)
        if not okVer then return false, verRes end
        verified = verRes
    end

    if verified.tier == "prime" or verified.tier == "masterwork" then
        session.customTailored = true
    end
    Duty().recordActivity(sId, "stylist_tailor")
    return true, { customTailored = session.customTailored, tier = verified.tier }
end

function Stylist.submitPurchaseOffer(stylistId, sessionId, commissionRate, tip)
    local sId = tonumber(stylistId)
    local session = sessionId and sessionsById[sessionId] or Stylist.getActiveSession(sId)
    if not session or session.stylistId ~= sId or session.status ~= "active" then
        return false, "no_active_fitting_session"
    end
    if not session.draftSlots or next(session.draftSlots) == nil then
        return false, "no_previewed_garments"
    end

    local stockMap = CivJobsConfig.stalls.infiniteStock and nil or buildStockLookup(session.stallId)
    local items = {}
    local retailTotal = 0

    for slot, record in pairs(session.draftSlots) do
        local cat = CivJobsCatalogue.findWholesaleItem("garment", record)
        local row = stockMap and stockMap[record]
        if stockMap and not row then
            return false, "garment_sold_out:" .. tostring(record)
        end
        local price = (row and (tonumber(row.retail_price) or 0) > 0 and tonumber(row.retail_price))
            or (cat and cat.defaultRetail or 100)
        retailTotal = retailTotal + price
        items[#items + 1] = {
            itemType = "garment",
            itemRecord = record,
            slot = slot,
            qty = 1,
            price = price,
        }
    end

    local rep = Reputation().getReputation(sId, "stylist")
    local maxComm = (rep and rep.stylist_max_commission) or 0.15
    if session.customTailored then
        maxComm = maxComm + 0.05
    end
    local rate = U.clamp(tonumber(commissionRate) or 0.10, 0.0, maxComm)
    local commission = math.floor(retailTotal * rate)
    local subtotal = retailTotal + commission

    local okOffer, offer = POS().createOffer(sId, session.customerId, {
        jobId = "stylist",
        kind = "buy_outfit",
        label = ("%s Outfit (%d pcs%s)"):format(session.shopName, #items, session.customTailored and ", Custom Tailored" or ""),
        stallId = session.stallId,
        items = items,
        subtotal = subtotal,
        tip = math.max(0, math.floor(tonumber(tip) or 0)),
    })
    if not okOffer then
        return false, offer
    end

    pendingOfferSessions[offer.offerId] = {
        sessionId = session.sessionId,
        items = items,
        slots = U.deepCopy(session.draftSlots),
    }
    return true, offer
end

function Stylist.onPosSettled(offer, accepted)
    if not offer or not offer.offerId then return end
    local meta = pendingOfferSessions[offer.offerId]
    if not meta then return end
    pendingOfferSessions[offer.offerId] = nil

    local session = sessionsById[meta.sessionId]
    local customerId = offer.buyerId
    local stylistKey = Identity().getCharacterKey(offer.sellerId)

    -- Always clear temporary outfit preview before permanently equipping or reverting
    clearCustomerTempOutfit(customerId)

    if accepted then
        for _, item in ipairs(meta.items or {}) do
            Wardrobe().grantClothingItem(customerId, item.slot, item.itemRecord, item.price, stylistKey)
        end
        if meta.slots and next(meta.slots) ~= nil then
            Wardrobe().applyOutfitSlots(customerId, meta.slots)
        end
    end

    if session then
        cleanupSession(session, accepted and "completed" or "declined")
    end
end

function Stylist.endSession(actorId, sessionId, reason)
    local session = (sessionId and sessionsById[sessionId]) or Stylist.getActiveSession(actorId)
    if not session then
        return false, "session_not_found"
    end
    local pid = tonumber(actorId)
    if pid and pid ~= session.stylistId and pid ~= session.customerId then
        return false, "not_session_participant"
    end
    cleanupSession(session, reason or "ended")
    return true, session
end

function Stylist.onPlayerClockOut(playerId)
    local session = Stylist.getActiveSession(playerId)
    if session then
        cleanupSession(session, "clock_out")
    end
end

function Stylist.onPlayerDropped(playerId)
    local pid = tonumber(playerId)
    if not pid then return end
    for _, session in pairs(sessionsById) do
        if session.stylistId == pid or session.customerId == pid then
            cleanupSession(session, "disconnect")
        end
    end
end

function Stylist.shutdown()
    for _, session in pairs(sessionsById) do
        cleanupSession(session, "resource_stop")
    end
    pendingOfferSessions = {}
end
