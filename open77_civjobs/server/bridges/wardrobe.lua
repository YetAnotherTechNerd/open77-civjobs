-- Wardrobe & Appearance Bridge: standalone (Open77.clothing + persistence), open77_equipment, or opx_infinity.

CivJobs = CivJobs or {}
CivJobs.Bridges = CivJobs.Bridges or {}

local W = {}
CivJobs.Bridges.Wardrobe = W

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function Persistence()
    return CivJobs.Bridges.Persistence
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

function W.getMode()
    local cfgMode = CivJobsConfig and CivJobsConfig.bridgeMode or "auto"
    if cfgMode == "standalone" then return "standalone" end
    if (cfgMode == "auto" or cfgMode == "opx_infinity") and isResourceRunning("opx_infinity") then
        return "opx_infinity"
    end
    if isResourceRunning("open77_wardrobe_ui") then
        return "open77_wardrobe_ui"
    end
    if isResourceRunning("open77_equipment") then
        return "open77_equipment"
    end
    return "standalone"
end

function W.grantClothingItem(playerId, slotName, itemRecord, pricePaid, stylistKey)
    local pid = tonumber(playerId)
    if not pid or not slotName or not itemRecord then
        return false, "invalid_clothing_grant"
    end
    local charKey = Identity().getCharacterKey(pid)
    local mode = W.getMode()
    if mode == "opx_infinity" and exports and exports.opx_infinity then
        pcall(function() exports.opx_infinity:grantClothingItem(pid, slotName, itemRecord) end)
    end
    Persistence().recordWardrobePurchase({
        character_key = charKey,
        stylist_key = stylistKey,
        slot_name = slotName,
        item_record = itemRecord,
        price_paid = tonumber(pricePaid) or 0,
    })
    return true
end

local SLOT_TO_SNAKE = {
    Head = "head",
    Face = "face",
    InnerChest = "inner_chest",
    OuterChest = "outer_chest",
    Legs = "legs",
    Feet = "feet",
    Outfit = "outfit",
    head = "head",
    face = "face",
    inner_chest = "inner_chest",
    outer_chest = "outer_chest",
    legs = "legs",
    feet = "feet",
    outfit = "outfit",
}

function W.equipPurchasedItem(playerId, slotName, itemRecord)
    local pid = tonumber(playerId)
    if not pid or not itemRecord then
        return false, "invalid_equip_args"
    end
    if Open77 and Open77.clothing and type(Open77.clothing.equip) == "function" then
        local ok, err = pcall(Open77.clothing.equip, pid, itemRecord)
        if ok then return true end
        return false, err
    end
    return true
end

function W.applyOutfitSlots(playerId, slots)
    local pid = tonumber(playerId)
    if not pid or type(slots) ~= "table" then
        return false, "invalid_outfit_slots"
    end
    local mapped = {}
    for slot, record in pairs(slots) do
        local key = SLOT_TO_SNAKE[slot]
        if key then
            mapped[key] = record
        end
    end
    if Open77 and Open77.clothing and type(Open77.clothing.set) == "function" then
        local ok, err = pcall(Open77.clothing.set, pid, mapped)
        if ok then return true end
        return false, err
    end
    return true
end

function W.listOwnedClothing(playerId)
    local charKey = Identity().getCharacterKey(playerId)
    if not charKey then return {} end
    return Persistence().listWardrobePurchases(charKey)
end
