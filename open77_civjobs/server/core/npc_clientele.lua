-- NPC Clientele Director: provides NPC customers, passengers, callers, and manifests across all 7 jobs
-- whenever no live players are utilizing the worker's service.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local NC = {}
CivJobs.Core.NpcClientele = NC

local U = CivJobsUtil
local activeClientsByPlayer = {} -- [playerId] = clientSpec
local pendingDespawnNpcs = {}    -- [npcId] = true
local spawnCounter = 0

local function Duty()
    return CivJobs.Core.Duty
end

local function Stalls()
    return CivJobs.Core.Stalls
end

local function Economy()
    return CivJobs.Bridges.Economy
end

local function Reputation()
    return CivJobs.Core.Reputation
end

local function Dispatcher()
    return CivJobs.Core.Dispatcher
end

local function nextSeedIndex(n)
    spawnCounter = spawnCounter + 1
    if not n or n <= 0 then return 1 end
    return ((spawnCounter - 1) % n) + 1
end

local function pickNpcRecord()
    local list = CivJobsConfig.npcClientele and CivJobsConfig.npcClientele.npcRecords
    if type(list) ~= "table" or #list == 0 then
        return "Character.AsianFemale"
    end
    return list[nextSeedIndex(#list)]
end

local function countGlobalActive()
    local total = 0
    for _ in pairs(activeClientsByPlayer) do
        total = total + 1
    end
    return total
end

local function removeNpcEntity(npcId)
    if not npcId then return end
    pendingDespawnNpcs[npcId] = nil
    if Open77 and Open77.npcs and type(Open77.npcs.remove) == "function" then
        pcall(Open77.npcs.remove, npcId)
    end
end

local function releaseNpcAfterServe(npcId)
    if not npcId then return end
    local npcsApi = Open77 and Open77.npcs
    if npcsApi and npcsApi.tasks and type(npcsApi.tasks.traffic) == "function" and type(SetTimeout) == "function" then
        pendingDespawnNpcs[npcId] = true
        pcall(npcsApi.tasks.traffic, npcId, { speed = "walk" })
        SetTimeout(4000, function()
            removeNpcEntity(npcId)
        end)
    else
        removeNpcEntity(npcId)
    end
end

local function spawnNpcEntity(record, spawnPos, yaw, walkToPos)
    local npcsApi = Open77 and Open77.npcs
    if not npcsApi or type(npcsApi.create) ~= "function" then
        return nil
    end
    local invulnerable = (npcsApi.damage and npcsApi.damage.invulnerable) or 2
    local ok, npcId = pcall(npcsApi.create, {
        record = record,
        position = { x = spawnPos.x, y = spawnPos.y, z = spawnPos.z or 0 },
        yaw = yaw or 0.0,
        damagePolicy = invulnerable,
        persistent = false,
        despawnWhenUnobserved = true,
    })
    if not ok or not npcId then
        return nil
    end
    if walkToPos and npcsApi.tasks and type(npcsApi.tasks.moveTo) == "function" then
        pcall(npcsApi.tasks.moveTo, npcId, { x = walkToPos.x, y = walkToPos.y, z = walkToPos.z or 0 }, { speed = "walk" })
    end
    return npcId
end

local function findStockedDishForStall(stallId)
    local dishes = CivJobsCatalogue.dishes or {}
    if #dishes == 0 then return nil end

    if CivJobsConfig.stalls.infiniteStock then
        return dishes[nextSeedIndex(#dishes)]
    end

    local inv = Stalls().getInventory(stallId)
    local stockedMap = {}
    for _, row in ipairs(inv) do
        if row.item_type == "ingredient" and (tonumber(row.quantity) or 0) > 0 then
            stockedMap[row.item_record] = row
        end
    end

    local available = {}
    for _, d in ipairs(dishes) do
        if stockedMap[d.ingredientId] then
            available[#available + 1] = d
        end
    end
    if #available == 0 then
        return nil
    end
    return available[nextSeedIndex(#available)]
end

local function findStockedGarmentForStall(stallId)
    local garments = CivJobsCatalogue.garments or {}
    if #garments == 0 then return nil end

    if CivJobsConfig.stalls.infiniteStock then
        local g = garments[nextSeedIndex(#garments)]
        return {
            itemRecord = g.id,
            slot = g.slot,
            label = g.label,
            retailPrice = g.defaultRetail,
        }
    end

    local inv = Stalls().getInventory(stallId)
    local available = {}
    for _, row in ipairs(inv) do
        if row.item_type == "garment" and (tonumber(row.quantity) or 0) > 0 then
            local cat = CivJobsCatalogue.findWholesaleItem("garment", row.item_record)
            available[#available + 1] = {
                itemRecord = row.item_record,
                slot = cat and cat.slot or "OuterChest",
                label = cat and cat.label or row.item_record,
                retailPrice = (tonumber(row.retail_price) or 0) > 0 and tonumber(row.retail_price) or (cat and cat.defaultRetail or 140),
            }
        end
    end
    if #available == 0 then
        return nil
    end
    return available[nextSeedIndex(#available)]
end

local function buildClientForJob(playerId, jobId, jobCfg, now)
    local zones = CivJobsLocations.vendorZones or {}
    local docks = CivJobsLocations.wholesaleDocks or {}
    local depots = CivJobsLocations.fulfillmentDepots or {}

    if jobId == "streetfood" then
        local tent = Stalls().getPlayerActiveTent(playerId)
        if not tent then
            return nil, "deployed_tent_required"
        end
        local dish = findStockedDishForStall(tent.stall_id)
        if not dish then
            return nil, "stall_out_of_ingredients"
        end
        local origin = { x = tent.pos_x, y = tent.pos_y, z = tent.pos_z }
        local approach = U.offsetFromYaw(origin, tent.yaw or 0, 5.5, 0.5, 0.0)
        local counterPos = U.offsetFromYaw(origin, tent.yaw or 0, 2.4, 0.0, 0.0)
        return {
            summary = ("Hungry local ordering %s"):format(dish.label),
            requestType = "cook_and_serve",
            stallId = tent.stall_id,
            itemType = "ingredient",
            itemRecord = dish.ingredientId,
            dishId = dish.id,
            dishLabel = dish.label,
            payoutBase = dish.defaultPrice or jobCfg.basePayout,
            spawnPos = approach,
            targetPos = counterPos,
            yaw = ((tent.yaw or 0) + 180) % 360,
        }
    end

    if jobId == "stylist" then
        local tent = Stalls().getPlayerActiveTent(playerId)
        if not tent then
            return nil, "deployed_tent_required"
        end
        local garment = findStockedGarmentForStall(tent.stall_id)
        if not garment then
            return nil, "boutique_rack_empty"
        end
        local origin = { x = tent.pos_x, y = tent.pos_y, z = tent.pos_z }
        local approach = U.offsetFromYaw(origin, tent.yaw or 0, 6.0, -0.5, 0.0)
        local fittingPad = U.offsetFromYaw(origin, tent.yaw or 0, 2.2, -1.0, 0.0)
        return {
            summary = ("Walk-in shopper looking for %s (%s)"):format(garment.label, garment.slot),
            requestType = "fitting_sale",
            stallId = tent.stall_id,
            itemType = "garment",
            itemRecord = garment.itemRecord,
            slot = garment.slot,
            itemLabel = garment.label,
            payoutBase = garment.retailPrice or jobCfg.basePayout,
            spawnPos = approach,
            targetPos = fittingPad,
            yaw = ((tent.yaw or 0) + 180) % 360,
        }
    end

    if jobId == "retrieval" then
        local dock = docks[nextSeedIndex(#docks)]
        local depot = depots[nextSeedIndex(#depots)]
        local dockPos = dock and dock.pos or { x = -1815.0, y = 2165.0, z = 8.2 }
        local depotPos = depot and depot.pos or { x = -1440.0, y = 1035.0, z = 22.7 }
        return {
            summary = ("Dock Foreman: Haul wholesale pallets from %s to %s"):format(
                dock and dock.label or "Northside Docks",
                depot and depot.label or "Watson Depot"
            ),
            requestType = "npc_wholesale_haul",
            payoutBase = jobCfg.basePayout,
            spawnPos = dockPos,
            targetPos = depotPos,
            yaw = dock and dock.yaw or 0.0,
            publishContract = true,
        }
    end

    if jobId == "delivery" then
        local depot = depots[nextSeedIndex(#depots)]
        local zone = zones[nextSeedIndex(#zones)]
        local dropPos = zone and zone.center or { x = -1198.0, y = 1236.0, z = 22.8 }
        return {
            summary = ("Resident Parcel: Deliver crate from %s to %s"):format(
                depot and depot.label or "Fulfillment Depot",
                zone and zone.label or "Kabuki Market"
            ),
            requestType = "npc_parcel_drop",
            payoutBase = jobCfg.basePayout,
            spawnPos = dropPos,
            targetPos = dropPos,
            yaw = 0.0,
            publishContract = true,
        }
    end

    if jobId == "utility" then
        local zone = zones[nextSeedIndex(#zones)]
        local sitePos = zone and zone.center or { x = -398.0, y = 716.0, z = 115.0 }
        return {
            summary = ("Shopkeeper Call: Repair sparking SCSM terminal at %s"):format(
                zone and zone.label or "Japantown Promenade"
            ),
            requestType = "npc_scsm_repair",
            payoutBase = jobCfg.basePayout,
            spawnPos = sitePos,
            targetPos = sitePos,
            yaw = 0.0,
            publishContract = true,
        }
    end

    if jobId == "cab" then
        local pickupIdx = nextSeedIndex(#zones)
        local dropIdx = (#zones > 1) and ((pickupIdx % #zones) + 1) or pickupIdx
        local pickup = zones[pickupIdx]
        local dropoff = zones[dropIdx]
        local pickupPos = pickup and pickup.center or { x = -1198.0, y = 1236.0, z = 22.8 }
        return {
            summary = ("Passenger Hail at %s -> %s"):format(
                pickup and pickup.label or "Kabuki",
                dropoff and dropoff.label or "Japantown"
            ),
            requestType = "npc_cab_fare",
            payoutBase = jobCfg.basePayout,
            spawnPos = pickupPos,
            targetPos = dropoff and dropoff.center or pickupPos,
            yaw = 0.0,
            publishContract = true,
        }
    end

    if jobId == "industrial" then
        local zone = zones[nextSeedIndex(#zones)]
        local sitePos = zone and zone.center or { x = 442.0, y = -1820.0, z = 19.6 }
        return {
            summary = ("Motorist / Yard Call: Roadside recovery & scrap clear at %s"):format(
                zone and zone.label or "Rancho Coronado"
            ),
            requestType = "npc_recovery_call",
            payoutBase = jobCfg.basePayout,
            spawnPos = sitePos,
            targetPos = sitePos,
            yaw = 0.0,
            publishContract = true,
        }
    end

    return nil, "unsupported_job_for_npc"
end

function NC.getActiveClient(playerId)
    return activeClientsByPlayer[tonumber(playerId)]
end

function NC.listActiveClients()
    local out = {}
    for _, client in pairs(activeClientsByPlayer) do
        out[#out + 1] = client
    end
    return out
end

function NC.spawnForWorker(playerId, opts)
    local pid = tonumber(playerId)
    local cfg = CivJobsConfig.npcClientele
    if not cfg or not cfg.enabled then
        return false, "npc_clientele_disabled"
    end
    if not pid or pid <= 0 then
        return false, "invalid_player"
    end

    local shift = Duty().getShift(pid)
    if not shift or shift.status ~= "active" then
        return false, "must_be_on_duty"
    end

    local jobId = shift.job_id
    local jobCfg = cfg.perJob and cfg.perJob[jobId]
    if not jobCfg or not jobCfg.enabled then
        return false, "npc_disabled_for_job"
    end
    if activeClientsByPlayer[pid] then
        return false, "npc_client_already_active"
    end
    if countGlobalActive() >= (cfg.maxGlobalNpcs or 24) then
        return false, "global_npc_limit_reached"
    end

    local now = U.nowUnix()
    local spec, err = buildClientForJob(pid, jobId, jobCfg, now)
    if not spec then
        return false, err
    end

    local record = pickNpcRecord()
    local npcId = spawnNpcEntity(record, spec.spawnPos, spec.yaw, spec.targetPos)
    local clientId = U.generateId("npcc")
    local contractId = nil

    if spec.publishContract and Dispatcher() and Dispatcher().publish then
        contractId = "npc:" .. clientId
        Dispatcher().publish({
            contract_id = contractId,
            job_id = jobId,
            kind = spec.requestType,
            title = spec.summary,
            payout = spec.payoutBase,
            npcClientId = clientId,
        })
        Dispatcher().claim(pid, contractId)
    end

    local client = {
        clientId = clientId,
        playerId = pid,
        jobId = jobId,
        workEpoch = shift.work_epoch,
        npcId = npcId,
        npcRecord = record,
        contractId = contractId,
        summary = spec.summary,
        requestType = spec.requestType,
        stallId = spec.stallId,
        itemType = spec.itemType,
        itemRecord = spec.itemRecord,
        slot = spec.slot,
        dishId = spec.dishId,
        dishLabel = spec.dishLabel,
        itemLabel = spec.itemLabel,
        payoutBase = spec.payoutBase or jobCfg.basePayout or 100,
        tipMax = jobCfg.tipMax or 20,
        spawnPos = spec.spawnPos,
        targetPos = spec.targetPos,
        createdAt = now,
        expiresAt = now + (cfg.clientTimeoutSec or 180),
        isManual = opts and opts.force == true or false,
    }
    activeClientsByPlayer[pid] = client
    return true, client
end

function NC.serveClient(playerId, clientId, opts)
    local pid = tonumber(playerId)
    local client = pid and activeClientsByPlayer[pid]
    if not client then
        return false, "no_active_npc_client"
    end
    if clientId and client.clientId ~= clientId then
        return false, "npc_client_mismatch"
    end

    local okEpoch, epochErr = Duty().verifyEpoch(pid, client.workEpoch)
    if not okEpoch then
        NC.dismissClient(pid, "stale_epoch")
        return false, epochErr
    end

    -- Deduct real stall inventory when serving merchant NPCs (unless pass-tray cook already consumed it)
    local skipConsume = type(opts) == "table" and opts.skipStockConsume == true
    if not skipConsume and client.stallId and client.itemType and client.itemRecord then
        local stockRes, stockErr = Stalls().consumeStock(client.stallId, client.itemType, client.itemRecord, 1)
        if not stockRes then
            return false, stockErr or "insufficient_stock"
        end
    end
    if client.jobId == "stylist" and client.npcId and client.slot and client.itemRecord
        and Open77 and Open77.npcs and type(Open77.npcs.setEquipment) == "function" then
        pcall(Open77.npcs.setEquipment, client.npcId, { [client.slot] = client.itemRecord })
    end

    local tier = (type(opts) == "table" and opts.minigameTier) or "standard"
    local bonusMult = (type(opts) == "table" and tonumber(opts.bonusMultiplier)) or 1.0
    local cfg = CivJobsConfig.npcClientele
    local npcMult = (cfg and cfg.npcPayoutMultiplier) or 0.80

    local payout = math.max(1, U.round((client.payoutBase or 100) * npcMult * U.clamp(bonusMult, 0.75, 1.35)))
    local tipFactor = 0.40
    if tier == "masterwork" then
        tipFactor = 1.00
    elseif tier == "prime" then
        tipFactor = 0.75
    elseif tier == "fail" then
        tipFactor = 0.00
    end
    local tip = math.max(0, U.round((client.tipMax or 0) * tipFactor))
    local totalPay = payout + tip

    local opId = "npc_srv:" .. client.clientId
    local okCred, errCred = Economy().credit(pid, totalPay, "civjobs_npc_client", opId, {
        kind = "npc_service",
        jobId = client.jobId,
        tip = tip,
    })
    if not okCred then
        return false, errCred or "payout_failed"
    end

    Duty().recordActivity(pid, "npc_client_served")
    Duty().addShiftEarnings(pid, payout, tip)
    Reputation().recordCompletion(pid, client.jobId)

    if client.contractId and Dispatcher() and Dispatcher().complete then
        Dispatcher().complete(pid, client.contractId)
    end

    activeClientsByPlayer[pid] = nil
    releaseNpcAfterServe(client.npcId)

    return true, {
        clientId = client.clientId,
        jobId = client.jobId,
        payout = payout,
        tip = tip,
        total = totalPay,
        minigameTier = tier,
    }
end

function NC.dismissClient(playerId, reason)
    local pid = tonumber(playerId)
    local client = pid and activeClientsByPlayer[pid]
    if not client then
        return false, "no_active_npc_client"
    end
    activeClientsByPlayer[pid] = nil
    removeNpcEntity(client.npcId)

    if client.contractId and Dispatcher() and Dispatcher().release then
        Dispatcher().release(pid, client.contractId)
    end
    if reason == "abandoned" then
        Reputation().recordCancellation(pid, client.jobId)
    end
    return true, client
end

function NC.tick(nowUnix)
    local cfg = CivJobsConfig.npcClientele
    if not cfg or not cfg.enabled then return end
    local now = nowUnix or U.nowUnix()

    -- Expire ignored NPC clients cleanly
    for pid, client in pairs(activeClientsByPlayer) do
        if now >= (client.expiresAt or (now + 1)) then
            NC.dismissClient(pid, "timeout")
        end
    end

    -- Spawn NPC clients for idle on-duty workers when no live players are keeping them busy
    local idleSec = cfg.idleBeforeSpawnSec or 45
    for pid, shift in pairs(Duty().listActiveShifts()) do
        if shift.status == "active" and not activeClientsByPlayer[pid] then
            local lastLive = math.max(shift.clockInAt or 0, shift.lastActivityAt or 0)
            if (now - lastLive) >= idleSec then
                NC.spawnForWorker(pid)
            end
        end
    end
end

function NC.onPlayerClockOut(playerId)
    NC.dismissClient(playerId, "clock_out")
end

function NC.onTentPacked(playerId)
    local client = activeClientsByPlayer[tonumber(playerId)]
    if client and (client.jobId == "streetfood" or client.jobId == "stylist") then
        NC.dismissClient(playerId, "tent_packed")
    end
end

function NC.onPlayerDropped(playerId)
    NC.dismissClient(playerId, "disconnect")
end

function NC.shutdown()
    for pid in pairs(activeClientsByPlayer) do
        NC.dismissClient(pid, "resource_stop")
    end
    for npcId in pairs(pendingDespawnNpcs) do
        removeNpcEntity(npcId)
    end
end
