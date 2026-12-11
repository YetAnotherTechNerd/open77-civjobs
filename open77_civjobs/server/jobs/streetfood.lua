-- Track 1: Street Food Stand (cooking, grill VFX, pass tray, customer queue, POS serving, NPC pass-tray serve, catering fallback).

CivJobs = CivJobs or {}
CivJobs.Jobs = CivJobs.Jobs or {}

local SF = {}
CivJobs.Jobs.StreetFood = SF

local U = CivJobsUtil
local pendingCooks = {}      -- [cookId] = { stallId, dish, vfxId, token, workEpoch }
local passTrays = {}         -- [stallId] = { entry, ... }
local orderQueues = {}       -- [stallId] = { ticket, ... }
local pendingDishServes = {} -- [offerId] = { stallId, trayEntryId, ticketId }

local QUALITY_TABLE = {
    fail       = { label = "Scorched",   priceMult = 0.50, needsMult = 0.50 },
    standard   = { label = "Standard",   priceMult = 1.00, needsMult = 1.00 },
    prime      = { label = "Prime",      priceMult = 1.15, needsMult = 1.20 },
    masterwork = { label = "Masterchef", priceMult = 1.30, needsMult = 1.40 },
}

local function Duty() return CivJobs.Core.Duty end
local function Stalls() return CivJobs.Core.Stalls end
local function Economy() return CivJobs.Bridges.Economy end
local function InventoryNeeds() return CivJobs.Bridges.InventoryNeeds end
local function Reputation() return CivJobs.Core.Reputation end
local function Minigames() return CivJobs.Core.Minigames end
local function POS() return CivJobs.Core.POS end
local function NpcClientele() return CivJobs.Core.NpcClientele end

local function findDish(dishId)
    for _, d in ipairs(CivJobsCatalogue.dishes or {}) do
        if d.id == dishId then return d end
    end
    return nil
end

local function removeGrillVfx(vfxId)
    if vfxId and Open77 and Open77.effects and type(Open77.effects.remove) == "function" then
        pcall(Open77.effects.remove, vfxId)
    end
end

local function spawnGrillVfx(tent)
    if not (Open77 and Open77.effects and type(Open77.effects.create) == "function") then
        return nil
    end
    local pos = U.offsetFromYaw({ x = tent.pos_x, y = tent.pos_y, z = tent.pos_z }, tent.yaw or 0, 1.6, 0.0, 0.9)
    local ok, id = pcall(Open77.effects.create, {
        effect = "fire.tiny",
        position = { x = pos.x, y = pos.y, z = pos.z },
        ttlMs = 15000,
    })
    if ok then return id end
    return nil
end

function SF.getMenu(stallId)
    local inv = stallId and Stalls().getInventory(stallId) or {}
    local stockByIng = {}
    for _, row in ipairs(inv) do
        if row.item_type == "ingredient" then
            stockByIng[row.item_record] = tonumber(row.quantity) or 0
        end
    end

    local menu = {}
    for _, dish in ipairs(CivJobsCatalogue.dishes or {}) do
        local qty = CivJobsConfig.stalls.infiniteStock and 999 or (stockByIng[dish.ingredientId] or 0)
        menu[#menu + 1] = {
            id = dish.id,
            label = dish.label,
            ingredientId = dish.ingredientId,
            ingredientUnits = dish.ingredientUnits or 1,
            ingredientStock = qty,
            price = dish.defaultPrice,
            needs = dish.needs,
        }
    end
    return menu
end

function SF.getPassTray(stallId)
    return passTrays[stallId] or {}
end

function SF.getOrderQueue(stallId)
    return orderQueues[stallId] or {}
end

function SF.placeCustomerOrder(customerId, stallId, dishId, tip)
    local stall = Stalls().getStall(stallId)
    if not stall or stall.job_id ~= "streetfood" then
        return false, "invalid_food_stall"
    end
    local dish = findDish(dishId)
    if not dish then
        return false, "unknown_dish"
    end
    orderQueues[stallId] = orderQueues[stallId] or {}
    local ticket = {
        ticketId = U.generateId("tkt"),
        customerId = tonumber(customerId),
        dishId = dish.id,
        dishLabel = dish.label,
        tip = math.max(0, math.floor(tonumber(tip) or 0)),
        createdAt = U.nowUnix(),
    }
    table.insert(orderQueues[stallId], ticket)
    return true, ticket
end

function SF.startCooking(cookId, dishId)
    local pid = tonumber(cookId)
    if not pid or not Duty().isOnDuty(pid, "streetfood") then
        return false, "must_be_on_streetfood_duty"
    end
    if pendingCooks[pid] then
        return false, "already_cooking"
    end
    local tent = Stalls().getPlayerActiveTent(pid)
    if not tent then
        return false, "deployed_tent_required"
    end
    local dish = findDish(dishId)
    if not dish then
        return false, "unknown_dish"
    end

    passTrays[tent.stall_id] = passTrays[tent.stall_id] or {}
    if #passTrays[tent.stall_id] >= 8 then
        return false, "pass_tray_full"
    end

    local stockRes, stockErr = Stalls().consumeStock(tent.stall_id, "ingredient", dish.ingredientId, dish.ingredientUnits or 1)
    if not stockRes then
        return false, stockErr or "insufficient_ingredients"
    end

    local okCh, challenge = Minigames().issueChallenge(pid, "grill", {
        track = "streetfood",
        action = "cook",
        cookId = pid,
        dishId = dish.id,
    })
    if not okCh then
        Stalls().addStock(tent.stall_id, "ingredient", dish.ingredientId, dish.ingredientUnits or 1)
        return false, challenge
    end

    local vfxId = spawnGrillVfx(tent)
    pendingCooks[pid] = {
        stallId = tent.stall_id,
        dish = dish,
        vfxId = vfxId,
        token = challenge.token,
        workEpoch = Duty().getWorkEpoch(pid),
    }

    return true, { challenge = challenge, dish = dish, vfxId = vfxId }
end

function SF.finishCooking(cookId, tokenOrNil, minigameResult)
    local pid = tonumber(cookId)
    local cook = pid and pendingCooks[pid]
    if not cook then
        return false, "no_active_cook"
    end
    pendingCooks[pid] = nil
    removeGrillVfx(cook.vfxId)

    local okEpoch, epochErr = Duty().verifyEpoch(pid, cook.workEpoch)
    if not okEpoch then
        return false, epochErr
    end

    local verified = minigameResult
    if not (type(verified) == "table" and verified.tier and verified.verifiedByServer) then
        local okVer, verRes = Minigames().verifyResult(pid, tokenOrNil or cook.token, minigameResult)
        if not okVer then
            return false, verRes
        end
        verified = verRes
    end

    local tier = verified.tier or "standard"
    local q = QUALITY_TABLE[tier] or QUALITY_TABLE.standard
    local dish = cook.dish
    local price = math.max(5, U.round((dish.defaultPrice or 45) * q.priceMult))
    local needs = {
        hunger = U.round(((dish.needs and dish.needs.hunger) or 0) * q.needsMult),
        thirst = U.round(((dish.needs and dish.needs.thirst) or 0) * q.needsMult),
    }

    passTrays[cook.stallId] = passTrays[cook.stallId] or {}
    local entry = {
        trayEntryId = U.generateId("dish"),
        stallId = cook.stallId,
        dishId = dish.id,
        label = dish.label,
        qualityLabel = q.label,
        minigameTier = tier,
        priceMult = q.priceMult,
        price = price,
        needs = needs,
        cookedAt = U.nowUnix(),
    }
    table.insert(passTrays[cook.stallId], entry)
    Duty().recordActivity(pid, "streetfood_cook")

    return true, entry
end

local function findTrayEntry(stallId, trayEntryId)
    local tray = passTrays[stallId] or {}
    for idx, entry in ipairs(tray) do
        if entry.trayEntryId == trayEntryId then
            return entry, idx
        end
    end
    return nil, nil
end

local function removeTrayEntry(stallId, trayEntryId)
    local tray = passTrays[stallId] or {}
    for idx, entry in ipairs(tray) do
        if entry.trayEntryId == trayEntryId then
            table.remove(tray, idx)
            return entry
        end
    end
    return nil
end

function SF.serveDishToPlayer(cookId, targetId, trayEntryId, tip, ticketId)
    local pid = tonumber(cookId)
    local tent = pid and Stalls().getPlayerActiveTent(pid)
    if not tent then
        return false, "deployed_tent_required"
    end
    local entry = findTrayEntry(tent.stall_id, trayEntryId)
    if not entry then
        return false, "dish_not_on_tray"
    end

    local okOffer, offer = POS().createOffer(pid, targetId, {
        jobId = "streetfood",
        kind = "serve_dish",
        label = ("%s [%s]"):format(entry.label, entry.qualityLabel),
        subtotal = entry.price,
        tip = math.max(0, math.floor(tonumber(tip) or 0)),
    })
    if not okOffer then
        return false, offer
    end

    pendingDishServes[offer.offerId] = {
        stallId = tent.stall_id,
        trayEntryId = entry.trayEntryId,
        ticketId = ticketId,
    }
    return true, offer
end

function SF.onPosSettled(offer, accepted)
    if not offer or not offer.offerId then return end
    local pending = pendingDishServes[offer.offerId]
    if not pending then return end
    pendingDishServes[offer.offerId] = nil
    if not accepted then return end

    local entry = removeTrayEntry(pending.stallId, pending.trayEntryId)
    if entry and entry.needs then
        InventoryNeeds().applyNeeds(offer.buyerId, entry.needs)
    end
    if Open77 and Open77.heldItems and type(Open77.heldItems.hold) == "function" then
        pcall(Open77.heldItems.hold, offer.buyerId, "Items.crowd_soda_can_a")
    end
    if pending.ticketId and orderQueues[pending.stallId] then
        local q = orderQueues[pending.stallId]
        for idx, t in ipairs(q) do
            if t.ticketId == pending.ticketId then
                table.remove(q, idx)
                break
            end
        end
    end
end

function SF.serveDishToNpc(cookId, trayEntryId)
    local pid = tonumber(cookId)
    local tent = pid and Stalls().getPlayerActiveTent(pid)
    if not tent then return false, "deployed_tent_required" end

    local entry = findTrayEntry(tent.stall_id, trayEntryId)
    if not entry then return false, "dish_not_on_tray" end

    local client = NpcClientele().getActiveClient(pid)
    if not client or client.jobId ~= "streetfood" then
        return false, "no_active_food_npc"
    end

    local okServe, res = NpcClientele().serveClient(pid, client.clientId, {
        minigameTier = entry.minigameTier,
        bonusMultiplier = entry.priceMult,
        skipStockConsume = true,
    })
    if not okServe then
        return false, res
    end
    removeTrayEntry(tent.stall_id, trayEntryId)
    return true, res
end

function SF.boxCateringCrate(cookId, dishId)
    local pid = tonumber(cookId)
    if not pid or not Duty().isOnDuty(pid, "streetfood") then
        return false, "must_be_on_streetfood_duty"
    end
    local tent = Stalls().getPlayerActiveTent(pid)
    if not tent then return false, "deployed_tent_required" end
    local dish = findDish(dishId)
    if not dish then return false, "unknown_dish" end

    local units = (dish.ingredientUnits or 1) * 2
    local stockRes, stockErr = Stalls().consumeStock(tent.stall_id, "ingredient", dish.ingredientId, units)
    if not stockRes then
        return false, stockErr or "insufficient_ingredients"
    end

    local payout = math.max(30, U.round((dish.defaultPrice or 45) * 2.2))
    local opId = U.generateId("cater")
    Economy().credit(pid, payout, "civjobs_catering_crate", opId, {
        kind = "catering_crate",
        jobId = "streetfood",
    })
    Duty().recordActivity(pid, "catering_crate")
    Duty().addShiftEarnings(pid, payout, 0)
    Reputation().recordCompletion(pid, "streetfood")
    return true, { payout = payout, dishId = dish.id }
end

function SF.onPlayerClockOut(playerId)
    local pid = tonumber(playerId)
    local cook = pid and pendingCooks[pid]
    if cook then
        pendingCooks[pid] = nil
        removeGrillVfx(cook.vfxId)
    end
end

function SF.shutdown()
    for pid, cook in pairs(pendingCooks) do
        pendingCooks[pid] = nil
        removeGrillVfx(cook.vfxId)
    end
    pendingDishServes = {}
end
