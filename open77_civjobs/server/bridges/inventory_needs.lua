-- Inventory & Needs Bridge: standalone lightweight pocket ledger, rp_inventory + rp_needs, or opx_infinity.

CivJobs = CivJobs or {}
CivJobs.Bridges = CivJobs.Bridges or {}

local IN = {}
CivJobs.Bridges.InventoryNeeds = IN

local standalonePockets = {}

local function isResourceRunning(name)
    if type(GetResourceState) ~= "function" then return false end
    local ok, state = pcall(GetResourceState, name)
    return ok and state == "running"
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

function IN.getMode()
    local cfgMode = CivJobsConfig and CivJobsConfig.bridgeMode or "auto"
    if cfgMode == "standalone" then return "standalone" end
    if (cfgMode == "auto" or cfgMode == "opx_infinity") and isResourceRunning("opx_infinity") then
        return "opx_infinity"
    end
    if (cfgMode == "auto" or cfgMode == "rp_pack") and isResourceRunning("rp_inventory") then
        return "rp_pack"
    end
    return "standalone"
end

function IN.hasItem(playerId, itemId, count)
    local pid = tonumber(playerId)
    local qty = math.max(1, math.floor(tonumber(count) or 1))
    if not pid or not itemId then return false end
    local mode = IN.getMode()
    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, has = pcall(function() return exports.opx_infinity:hasItem(pid, itemId, qty) end)
        if ok then return has == true end
    elseif mode == "rp_pack" and exports and exports.rp_inventory then
        local ok, has = pcall(function() return exports.rp_inventory:has(pid, itemId, qty) end)
        if ok then return has == true end
    end
    local key = Identity().getCharacterKey(pid) or ("p:" .. tostring(pid))
    local bag = standalonePockets[key] or {}
    return (bag[itemId] or 0) >= qty
end

function IN.giveItem(playerId, itemId, count, meta)
    local pid = tonumber(playerId)
    local qty = math.max(1, math.floor(tonumber(count) or 1))
    if not pid or not itemId then return false, "invalid_item" end
    local mode = IN.getMode()
    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, res = pcall(function() return exports.opx_infinity:giveItem(pid, itemId, qty, meta) end)
        if ok and res ~= false then return true end
    elseif mode == "rp_pack" and exports and exports.rp_inventory then
        local ok, res = pcall(function() return exports.rp_inventory:add(pid, itemId, qty, meta) end)
        if ok and res ~= false then return true end
    end
    local key = Identity().getCharacterKey(pid) or ("p:" .. tostring(pid))
    standalonePockets[key] = standalonePockets[key] or {}
    standalonePockets[key][itemId] = (standalonePockets[key][itemId] or 0) + qty
    return true
end

function IN.takeItem(playerId, itemId, count)
    local pid = tonumber(playerId)
    local qty = math.max(1, math.floor(tonumber(count) or 1))
    if not pid or not itemId then return false, "invalid_item" end
    local mode = IN.getMode()
    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, res = pcall(function() return exports.opx_infinity:takeItem(pid, itemId, qty) end)
        return ok and res ~= false
    elseif mode == "rp_pack" and exports and exports.rp_inventory then
        local ok, res = pcall(function() return exports.rp_inventory:remove(pid, itemId, qty) end)
        return ok and res ~= false
    end
    local key = Identity().getCharacterKey(pid) or ("p:" .. tostring(pid))
    local bag = standalonePockets[key]
    if not bag or (bag[itemId] or 0) < qty then
        return false, "missing_item"
    end
    bag[itemId] = bag[itemId] - qty
    return true
end

function IN.applyNeeds(playerId, needsSpec)
    local pid = tonumber(playerId)
    if not pid or type(needsSpec) ~= "table" then return true end
    if isResourceRunning("rp_needs") and exports and exports.rp_needs then
        local delta = {
            hunger = needsSpec.hunger,
            thirst = needsSpec.thirst,
            fatigue = needsSpec.fatigue,
        }
        local applied = pcall(function()
            exports.rp_needs:apply(pid, delta, needsSpec.label or "Street Food")
        end)
        if not applied and needsSpec.itemId then
            pcall(function()
                exports.rp_needs:consume(pid, needsSpec.itemId)
            end)
        end
    elseif IN.getMode() == "opx_infinity" and exports and exports.opx_infinity then
        pcall(function() exports.opx_infinity:applyNeeds(pid, needsSpec) end)
    end
    return true
end
