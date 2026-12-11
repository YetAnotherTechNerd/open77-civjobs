-- Stall & Deployable Street Tent Manager: vendor zones, spacing, prop spawning, and persistent rack/pantry stock.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local Stalls = {}
CivJobs.Core.Stalls = Stalls

local U = CivJobsUtil
local propHandlesByStall = {}     -- [stallId] = { propId1, ... }
local disconnectTimers = {}       -- [charKey] = { deadline = unix, stallId = id }

local function Persistence()
    return CivJobs.Bridges.Persistence
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

local function Duty()
    return CivJobs.Core.Duty
end

function Stalls.init()
    -- Reset stale deployed tent flags from prior server runs (props do not survive hard restarts)
    local all = Persistence().getAllStalls()
    for _, stall in ipairs(all) do
        if stall.mode == "tent" and (stall.is_deployed == 1 or stall.is_deployed == true) then
            stall.is_deployed = 0
            Persistence().saveStall(stall)
        end
    end
    -- Ensure fixed stalls exist in persistence
    for _, fixed in ipairs(CivJobsLocations.fixedStalls or {}) do
        local existing = Persistence().getStall(fixed.stallId)
        if not existing then
            Persistence().saveStall({
                stall_id = fixed.stallId,
                owner_key = "system:fixed",
                job_id = fixed.jobId,
                mode = "fixed",
                zone_id = fixed.zoneId,
                shop_name = fixed.shopName,
                pos_x = fixed.pos.x,
                pos_y = fixed.pos.y,
                pos_z = fixed.pos.z,
                yaw = fixed.yaw or 0,
                is_deployed = 1,
            })
        end
    end
end

function Stalls.findVendorZone(pos)
    if type(pos) ~= "table" then return nil end
    for _, zone in ipairs(CivJobsLocations.vendorZones or {}) do
        if zone.shape == "polygon" and zone.vertices then
            if U.pointInPolygon(pos, zone.vertices) then
                return zone
            end
        elseif zone.center and zone.radius then
            if U.pointInCircle(pos, zone.center, zone.radius) then
                return zone
            end
        end
    end
    return nil
end

function Stalls.getStall(stallId)
    return Persistence().getStall(stallId)
end

function Stalls.listDeployedStalls()
    local all = Persistence().getAllStalls()
    local out = {}
    for _, s in ipairs(all) do
        if s.is_deployed == 1 or s.is_deployed == true then
            out[#out + 1] = s
        end
    end
    return out
end

function Stalls.getPlayerStall(playerId, jobId)
    local charKey = Identity().getCharacterKey(playerId)
    if not charKey then return nil end
    local owned = Persistence().getStallsByOwner(charKey)
    for _, s in ipairs(owned) do
        if not jobId or s.job_id == jobId then
            return s
        end
    end
    return nil
end

function Stalls.getPlayerActiveTent(playerId)
    local charKey = Identity().getCharacterKey(playerId)
    if not charKey then return nil end
    local owned = Persistence().getStallsByOwner(charKey)
    for _, s in ipairs(owned) do
        if s.mode == "tent" and (s.is_deployed == 1 or s.is_deployed == true) then
            return s
        end
    end
    return nil
end

local function removeStallProps(stallId)
    local handles = propHandlesByStall[stallId]
    propHandlesByStall[stallId] = nil
    if not handles then return end
    if Open77 and Open77.props and type(Open77.props.remove) == "function" then
        for _, propId in ipairs(handles) do
            pcall(Open77.props.remove, propId)
        end
    end
end

local function spawnTentProps(stallId, jobId, pos, yaw)
    removeStallProps(stallId)
    local blueprint = CivJobsConfig.stalls.tentBlueprints[jobId] or CivJobsConfig.stalls.tentBlueprints.streetfood
    local handles = {}
    local dropPos = U.offsetFromYaw(pos, yaw, 0.0, 2.0, 0.0)

    if Open77 and Open77.props and type(Open77.props.create) == "function" then
        for _, piece in ipairs(blueprint) do
            local pPos = U.offsetFromYaw(pos, yaw, piece.forward, piece.right, piece.up)
            if piece.role == "drop_mat" then
                dropPos = pPos
            end
            local ok, propId = pcall(Open77.props.create, {
                model = piece.model,
                position = { x = pPos.x, y = pPos.y, z = pPos.z },
                yaw = (yaw or 0) + (piece.yawOffset or 0),
                pitch = 0.0,
                roll = 0.0,
            })
            if ok and propId then
                handles[#handles + 1] = propId
            end
        end
    else
        for _, piece in ipairs(blueprint) do
            if piece.role == "drop_mat" then
                dropPos = U.offsetFromYaw(pos, yaw, piece.forward, piece.right, piece.up)
            end
        end
    end

    propHandlesByStall[stallId] = handles
    return dropPos
end

function Stalls.getDropPosition(stallId)
    local stall = Stalls.getStall(stallId)
    if not stall then return nil end
    local origin = { x = stall.pos_x, y = stall.pos_y, z = stall.pos_z }
    return U.offsetFromYaw(origin, stall.yaw or 0, 0.0, 2.0, 0.0)
end

function Stalls.deployTent(playerId, jobId, pos, yaw, shopName)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then
        return false, "invalid_player"
    end
    local job = CivJobsConfig.jobs[jobId]
    if not job or not job.supportsTent then
        return false, "job_does_not_support_tent"
    end
    if not Duty().isOnDuty(pid, jobId) then
        return false, "must_be_on_duty"
    end

    local targetPos = pos
    if not targetPos and Open77 and Open77.players and type(Open77.players.position) == "function" then
        local ok, p = pcall(Open77.players.position, pid)
        if ok and p then targetPos = p end
    end
    if type(targetPos) ~= "table" or not U.isFiniteNumber(targetPos.x) then
        return false, "missing_position"
    end

    local zone = Stalls.findVendorZone(targetPos)
    if not zone then
        return false, "outside_vendor_zone"
    end
    if zone.allowedJobs and not zone.allowedJobs[jobId] then
        return false, "zone_disallows_job"
    end

    local charKey = Identity().getCharacterKey(pid)
    disconnectTimers[charKey] = nil

    local deployed = Stalls.listDeployedStalls()
    local zoneCount = 0
    local activeForPlayer = 0
    local minSpacing = CivJobsConfig.stalls.minTentSpacingMeters or 8.0

    for _, other in ipairs(deployed) do
        if other.owner_key == charKey and other.mode == "tent" then
            activeForPlayer = activeForPlayer + 1
        end
        if other.zone_id == zone.id and other.mode == "tent" then
            zoneCount = zoneCount + 1
        end
        if other.owner_key ~= charKey then
            local d = U.dist2D(targetPos, { x = other.pos_x, y = other.pos_y })
            if d < minSpacing then
                return false, "too_close_to_another_stall"
            end
        end
    end

    if activeForPlayer >= (CivJobsConfig.stalls.maxActiveTentsPerPlayer or 1) then
        return false, "tent_limit_reached"
    end
    if zone.maxTents and zoneCount >= zone.maxTents then
        return false, "vendor_zone_full"
    end

    local stallId = "tent:" .. charKey .. ":" .. jobId
    local existing = Persistence().getStall(stallId)
    local cleanName = U.sanitizeText(shopName, 48, (existing and existing.shop_name) or (job.label .. " Tent"))
    local yawVal = tonumber(yaw) or 0

    local stall = {
        stall_id = stallId,
        owner_key = charKey,
        job_id = jobId,
        mode = "tent",
        zone_id = zone.id,
        shop_name = cleanName,
        pos_x = targetPos.x,
        pos_y = targetPos.y,
        pos_z = targetPos.z or 0,
        yaw = yawVal,
        is_deployed = 1,
    }
    Persistence().saveStall(stall)

    local dropPos = spawnTentProps(stallId, jobId, targetPos, yawVal)
    stall.drop_pos = dropPos
    Duty().recordActivity(pid, "tent_deploy")

    return true, stall
end

function Stalls.packTent(playerId, stallId, reason)
    local pid = tonumber(playerId)
    local stall
    if stallId then
        stall = Persistence().getStall(stallId)
    elseif pid then
        stall = Stalls.getPlayerActiveTent(pid)
    end
    if not stall then
        return false, "no_active_tent"
    end
    if pid and stall.owner_key ~= Identity().getCharacterKey(pid) and reason ~= "system" then
        return false, "not_stall_owner"
    end

    removeStallProps(stall.stall_id)
    stall.is_deployed = 0
    -- All civjobs_stall_inventory records remain untouched so stock persists across pack-up/redeploy!
    Persistence().saveStall(stall)
    disconnectTimers[stall.owner_key] = nil
    if pid and CivJobs.Core.NpcClientele and CivJobs.Core.NpcClientele.onTentPacked then
        CivJobs.Core.NpcClientele.onTentPacked(pid)
    end
    return true, stall
end

function Stalls.getInventory(stallId)
    return Persistence().getStallInventory(stallId)
end

function Stalls.addStock(stallId, itemType, itemRecord, qty, defaultRetailPrice)
    local amount = math.floor(tonumber(qty) or 0)
    if amount <= 0 then return nil, "invalid_quantity" end
    local catItem = CivJobsCatalogue.findWholesaleItem(itemType, itemRecord)
    local price = defaultRetailPrice or (catItem and catItem.defaultRetail) or 50
    return Persistence().mutateStallStockAtomic(stallId, itemType, itemRecord, amount, price)
end

function Stalls.consumeStock(stallId, itemType, itemRecord, qty)
    local amount = math.floor(tonumber(qty) or 0)
    if amount <= 0 then return nil, "invalid_quantity" end
    if CivJobsConfig.stalls.infiniteStock then
        return { stall_id = stallId, item_type = itemType, item_record = itemRecord, quantity = 999 }
    end
    return Persistence().mutateStallStockAtomic(stallId, itemType, itemRecord, -amount)
end

function Stalls.setRetailPrice(playerId, stallId, itemType, itemRecord, newPrice)
    local pid = tonumber(playerId)
    local stall = Stalls.getStall(stallId)
    if not stall then return false, "stall_not_found" end
    if stall.owner_key ~= Identity().getCharacterKey(pid) then
        return false, "not_stall_owner"
    end
    local catItem = CivJobsCatalogue.findWholesaleItem(itemType, itemRecord)
    if not catItem then
        return false, "unknown_catalogue_item"
    end
    local clamped = U.clamp(math.floor(tonumber(newPrice) or catItem.defaultRetail), catItem.minPrice, catItem.maxPrice)
    local ok = Persistence().setStallItemPrice(stallId, itemType, itemRecord, clamped)
    if not ok then
        return false, "item_not_stocked"
    end
    return true, clamped
end

function Stalls.onPlayerClockOut(playerId, reason)
    local active = Stalls.getPlayerActiveTent(playerId)
    if not active then return end
    if reason == "disconnect" then
        local delay = CivJobsConfig.stalls.disconnectAutoPackSec or 300
        if delay <= 0 then
            Stalls.packTent(playerId, active.stall_id, "disconnect_immediate")
        else
            disconnectTimers[active.owner_key] = {
                deadline = U.nowUnix() + delay,
                stallId = active.stall_id,
            }
        end
    else
        Stalls.packTent(playerId, active.stall_id, reason or "clock_out")
    end
end

function Stalls.onPlayerReconnected(playerId)
    local charKey = Identity().getCharacterKey(playerId)
    if charKey then
        disconnectTimers[charKey] = nil
    end
end

function Stalls.tick(nowUnix)
    local now = nowUnix or U.nowUnix()
    for charKey, timer in pairs(disconnectTimers) do
        if now >= timer.deadline then
            disconnectTimers[charKey] = nil
            Stalls.packTent(nil, timer.stallId, "system")
        end
    end
end

function Stalls.shutdown()
    for stallId in pairs(propHandlesByStall) do
        removeStallProps(stallId)
    end
    for _, stall in ipairs(Stalls.listDeployedStalls()) do
        if stall.mode == "tent" then
            stall.is_deployed = 0
            Persistence().saveStall(stall)
        end
    end
end
