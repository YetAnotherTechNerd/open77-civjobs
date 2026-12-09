-- Persistence Bridge: Open77.database (SQL) with automatic Open77.kvp (compareAndSet) fallback.

CivJobs = CivJobs or {}
CivJobs.Bridges = CivJobs.Bridges or {}

local P = {}
CivJobs.Bridges.Persistence = P

local U = CivJobsUtil
local backend = "kvp"
local initialized = false
local sqlSchemaReady = false

local DDL_STATEMENTS = {
    [[CREATE TABLE IF NOT EXISTS civjobs_profiles (
        character_key       VARCHAR(128) PRIMARY KEY,
        standalone_cash     BIGINT NOT NULL DEFAULT 0,
        standalone_bank     BIGINT NOT NULL DEFAULT 0,
        total_shifts        INT NOT NULL DEFAULT 0,
        total_earned        BIGINT NOT NULL DEFAULT 0,
        updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_job_reputation (
        character_key       VARCHAR(128) NOT NULL,
        job_id              VARCHAR(32) NOT NULL,
        completed_jobs      INT NOT NULL DEFAULT 0,
        cancelled_jobs      INT NOT NULL DEFAULT 0,
        rating_sum          INT NOT NULL DEFAULT 0,
        rating_count        INT NOT NULL DEFAULT 0,
        updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (character_key, job_id)
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_shifts (
        shift_id            VARCHAR(64) PRIMARY KEY,
        character_key       VARCHAR(128) NOT NULL,
        job_id              VARCHAR(32) NOT NULL,
        work_epoch          INT NOT NULL,
        clock_in_at         TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        clock_out_at        TIMESTAMP NULL,
        paycheck_earned     BIGINT NOT NULL DEFAULT 0,
        task_earned         BIGINT NOT NULL DEFAULT 0,
        tips_earned         BIGINT NOT NULL DEFAULT 0,
        status              VARCHAR(16) NOT NULL DEFAULT 'active'
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_stalls (
        stall_id            VARCHAR(64) PRIMARY KEY,
        owner_key           VARCHAR(128) NOT NULL,
        job_id              VARCHAR(32) NOT NULL,
        mode                VARCHAR(16) NOT NULL,
        zone_id             VARCHAR(64) NULL,
        shop_name           VARCHAR(64) NOT NULL,
        pos_x               DOUBLE NOT NULL DEFAULT 0,
        pos_y               DOUBLE NOT NULL DEFAULT 0,
        pos_z               DOUBLE NOT NULL DEFAULT 0,
        yaw                 DOUBLE NOT NULL DEFAULT 0,
        is_deployed         TINYINT(1) NOT NULL DEFAULT 0,
        updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_stall_inventory (
        stall_id            VARCHAR(64) NOT NULL,
        item_type           VARCHAR(16) NOT NULL,
        item_record         VARCHAR(128) NOT NULL,
        quantity            INT NOT NULL DEFAULT 0,
        retail_price        BIGINT NOT NULL DEFAULT 0,
        updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        PRIMARY KEY (stall_id, item_type, item_record)
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_supply_orders (
        order_id            VARCHAR(64) PRIMARY KEY,
        stall_id            VARCHAR(64) NOT NULL,
        merchant_key        VARCHAR(128) NOT NULL,
        category            VARCHAR(16) NOT NULL,
        items_json          TEXT NOT NULL,
        wholesale_cost      BIGINT NOT NULL,
        delivery_fee        BIGINT NOT NULL,
        status              VARCHAR(24) NOT NULL,
        depot_id            VARCHAR(64) NULL,
        retriever_key       VARCHAR(128) NULL,
        courier_key         VARCHAR(128) NULL,
        drop_pos_json       TEXT NULL,
        created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
        updated_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_transactions (
        op_id               VARCHAR(64) PRIMARY KEY,
        kind                VARCHAR(32) NOT NULL,
        job_id              VARCHAR(32) NOT NULL,
        actor_key           VARCHAR(128) NOT NULL,
        counterparty_key    VARCHAR(128) NULL,
        amount              BIGINT NOT NULL,
        tip_amount          BIGINT NOT NULL DEFAULT 0,
        society_cut         BIGINT NOT NULL DEFAULT 0,
        payload_json        TEXT NULL,
        created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_wardrobe_purchases (
        purchase_id         VARCHAR(64) PRIMARY KEY,
        character_key       VARCHAR(128) NOT NULL,
        stylist_key         VARCHAR(128) NULL,
        slot_name           VARCHAR(32) NOT NULL,
        item_record         VARCHAR(128) NOT NULL,
        price_paid          BIGINT NOT NULL,
        purchased_at        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]],
    [[CREATE TABLE IF NOT EXISTS civjobs_ratings (
        rating_id           VARCHAR(64) PRIMARY KEY,
        job_id              VARCHAR(32) NOT NULL,
        target_key          VARCHAR(128) NOT NULL,
        rater_key           VARCHAR(128) NOT NULL,
        score               TINYINT NOT NULL,
        op_id               VARCHAR(64) NOT NULL UNIQUE,
        tag                 VARCHAR(32) NULL,
        created_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
    )]],
}

local function dbAvailable()
    return Open77 and Open77.database and type(Open77.database.isReady) == "function"
end

local function invokeDb(method, sqlOrStatements, params)
    if not (Open77 and Open77.database) then
        return nil, "database_unavailable"
    end
    local fn = Open77.database[method]
    if not fn then
        return nil, "missing_db_method_" .. tostring(method)
    end
    -- Open77 provides .await on database methods when inside a yieldable coroutine.
    if type(fn) == "table" and type(fn.await) == "function" and coroutine.isyieldable() then
        if method == "transaction" then
            return fn.await(sqlOrStatements)
        end
        return fn.await(sqlOrStatements, params or {})
    end
    -- Synchronous / callback-style fallback (supports mock databases and fire-and-forget calls)
    local done, res, err = false, nil, nil
    local ok, retOrErr = pcall(function()
        if method == "transaction" then
            return fn(sqlOrStatements, function(r, e)
                done, res, err = true, r, e
            end)
        end
        return fn(sqlOrStatements, params or {}, function(r, e)
            done, res, err = true, r, e
        end)
    end)
    if not ok then
        return nil, retOrErr
    end
    if done then
        return res, err
    end
    return retOrErr
end

function P.getBackend()
    return backend
end

function P.isSqlReady()
    return backend == "sql" and sqlSchemaReady
end

function P.setBackendForTest(mode)
    backend = mode == "sql" and "sql" or "kvp"
    sqlSchemaReady = (backend == "sql")
end

function P.exec(sql, params)
    return invokeDb("update", sql, params)
end

function P.query(sql, params)
    return invokeDb("query", sql, params)
end

function P.single(sql, params)
    return invokeDb("single", sql, params)
end

function P.transaction(statements)
    return invokeDb("transaction", statements)
end

local function applySqlSchema()
    for _, ddl in ipairs(DDL_STATEMENTS) do
        local _, err = P.exec(ddl, {})
        if err then
            return false, err
        end
    end
    sqlSchemaReady = true
    backend = "sql"
    return true
end

function P.init()
    if initialized then
        return backend
    end
    initialized = true
    backend = "kvp"
    sqlSchemaReady = false

    if dbAvailable() then
        local readyNow = false
        local okReady, isR = pcall(Open77.database.isReady)
        if okReady and isR == true then
            readyNow = true
        end
        if readyNow then
            applySqlSchema()
        elseif type(Open77.database.ready) == "function" then
            pcall(Open77.database.ready, function()
                applySqlSchema()
            end)
        end
    end
    return backend
end

-- =========================================================================
-- KVP Helpers (with compareAndSet atomic mutation)
-- =========================================================================

local function kvpGetTable(key)
    if not (Open77 and Open77.kvp and Open77.kvp.get) then
        return nil, nil
    end
    local raw = Open77.kvp.get(key)
    if type(raw) ~= "string" or raw == "" then
        return nil, nil
    end
    return U.jsonDecode(raw), raw
end

local function kvpSetTable(key, tbl)
    if not (Open77 and Open77.kvp and Open77.kvp.set) then
        return false, "kvp_unavailable"
    end
    local encoded = U.jsonEncode(tbl)
    Open77.kvp.set(key, encoded)
    return true
end

local function kvpMutateAtomic(key, defaultFactory, mutatorFn)
    if not (Open77 and Open77.kvp) then
        return nil, "kvp_unavailable"
    end
    local maxAttempts = 8
    for _ = 1, maxAttempts do
        local curRaw = Open77.kvp.get(key)
        local curObj = (type(curRaw) == "string" and curRaw ~= "") and U.jsonDecode(curRaw) or nil
        if type(curObj) ~= "table" then
            curObj = defaultFactory()
            curRaw = nil
        end
        local updated, extra = mutatorFn(U.deepCopy(curObj))
        if updated == nil then
            return nil, extra
        end
        local nextRaw = U.jsonEncode(updated)
        if type(Open77.kvp.compareAndSet) == "function" and curRaw ~= nil then
            local ok = Open77.kvp.compareAndSet(key, curRaw, nextRaw)
            if ok then
                return updated, extra
            end
        elseif type(Open77.kvp.setIfAbsent) == "function" and curRaw == nil then
            local ok = Open77.kvp.setIfAbsent(key, nextRaw)
            if ok then
                return updated, extra
            end
        else
            Open77.kvp.set(key, nextRaw)
            return updated, extra
        end
    end
    return nil, "kvp_cas_contention"
end

local function kvpFindPrefix(prefix, limit)
    if not (Open77 and Open77.kvp) then
        return {}
    end
    local out = {}
    if type(Open77.kvp.find) == "function" then
        local entries = Open77.kvp.find(prefix, limit or 200)
        if type(entries) == "table" then
            for _, item in ipairs(entries) do
                local val = type(item) == "table" and item.value or nil
                if type(val) == "string" then
                    local decoded = U.jsonDecode(val)
                    if type(decoded) == "table" then
                        out[#out + 1] = decoded
                    end
                end
            end
        end
        return out
    end
    if type(Open77.kvp.keys) == "function" then
        local keys = Open77.kvp.keys(prefix, limit or 200)
        if type(keys) == "table" then
            for _, k in ipairs(keys) do
                local tbl = kvpGetTable(k)
                if tbl then
                    out[#out + 1] = tbl
                end
            end
        end
    end
    return out
end

-- =========================================================================
-- Profiles
-- =========================================================================

local function defaultProfile(charKey)
    return {
        character_key = charKey,
        standalone_cash = CivJobsConfig.standaloneStartingCash or 2500,
        standalone_bank = CivJobsConfig.standaloneStartingBank or 5000,
        total_shifts = 0,
        total_earned = 0,
        updated_at = U.nowUnix(),
    }
end

function P.getProfile(charKey)
    if type(charKey) ~= "string" or charKey == "" then return nil end
    if P.isSqlReady() then
        local row = P.single("SELECT * FROM civjobs_profiles WHERE character_key = ?", { charKey })
        if type(row) == "table" and row.character_key then
            return row
        end
        local fresh = defaultProfile(charKey)
        P.exec(
            "INSERT INTO civjobs_profiles (character_key, standalone_cash, standalone_bank, total_shifts, total_earned) VALUES (?, ?, ?, 0, 0)",
            { charKey, fresh.standalone_cash, fresh.standalone_bank }
        )
        return fresh
    end
    local key = "civjobs:profile:" .. charKey
    local tbl = kvpGetTable(key)
    if tbl then return tbl end
    local fresh = defaultProfile(charKey)
    kvpSetTable(key, fresh)
    return fresh
end

function P.saveProfile(profile)
    if type(profile) ~= "table" or not profile.character_key then return false end
    profile.updated_at = U.nowUnix()
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_profiles (character_key, standalone_cash, standalone_bank, total_shifts, total_earned)
              VALUES (?, ?, ?, ?, ?)
              ON DUPLICATE KEY UPDATE standalone_cash = VALUES(standalone_cash), standalone_bank = VALUES(standalone_bank),
              total_shifts = VALUES(total_shifts), total_earned = VALUES(total_earned)]],
            { profile.character_key, profile.standalone_cash, profile.standalone_bank, profile.total_shifts or 0, profile.total_earned or 0 }
        )
        return true
    end
    return kvpSetTable("civjobs:profile:" .. profile.character_key, profile)
end

function P.mutateProfileAtomic(charKey, mutatorFn)
    if P.isSqlReady() then
        local cur = P.getProfile(charKey)
        local nextVal, extra = mutatorFn(U.deepCopy(cur))
        if nextVal == nil then return nil, extra end
        P.saveProfile(nextVal)
        return nextVal, extra
    end
    return kvpMutateAtomic("civjobs:profile:" .. charKey, function()
        return defaultProfile(charKey)
    end, mutatorFn)
end

-- =========================================================================
-- Job Reputation (Uber-like Ratings & Reliability)
-- =========================================================================

local function defaultReputation(charKey, jobId)
    return {
        character_key = charKey,
        job_id = jobId,
        completed_jobs = 0,
        cancelled_jobs = 0,
        rating_sum = 0,
        rating_count = 0,
        updated_at = U.nowUnix(),
    }
end

function P.getReputation(charKey, jobId)
    if not charKey or not jobId then return nil end
    if P.isSqlReady() then
        local row = P.single(
            "SELECT * FROM civjobs_job_reputation WHERE character_key = ? AND job_id = ?",
            { charKey, jobId }
        )
        if type(row) == "table" and row.job_id then
            return row
        end
        return defaultReputation(charKey, jobId)
    end
    local tbl = kvpGetTable("civjobs:rep:" .. charKey .. ":" .. jobId)
    return tbl or defaultReputation(charKey, jobId)
end

function P.getAllReputation(charKey)
    local out = {}
    for _, jobId in ipairs(CivJobsConfig.jobOrder) do
        out[jobId] = P.getReputation(charKey, jobId)
    end
    return out
end

function P.mutateReputationAtomic(charKey, jobId, mutatorFn)
    if P.isSqlReady() then
        local cur = P.getReputation(charKey, jobId)
        local updated, extra = mutatorFn(U.deepCopy(cur))
        if updated == nil then return nil, extra end
        updated.updated_at = U.nowUnix()
        P.exec(
            [[INSERT INTO civjobs_job_reputation (character_key, job_id, completed_jobs, cancelled_jobs, rating_sum, rating_count)
              VALUES (?, ?, ?, ?, ?, ?)
              ON DUPLICATE KEY UPDATE completed_jobs = VALUES(completed_jobs), cancelled_jobs = VALUES(cancelled_jobs),
              rating_sum = VALUES(rating_sum), rating_count = VALUES(rating_count)]],
            {
                charKey, jobId,
                updated.completed_jobs or 0, updated.cancelled_jobs or 0,
                updated.rating_sum or 0, updated.rating_count or 0,
            }
        )
        return updated, extra
    end
    return kvpMutateAtomic("civjobs:rep:" .. charKey .. ":" .. jobId, function()
        return defaultReputation(charKey, jobId)
    end, function(obj)
        local updated, extra = mutatorFn(obj)
        if updated then updated.updated_at = U.nowUnix() end
        return updated, extra
    end)
end

-- =========================================================================
-- Shifts
-- =========================================================================

function P.saveShift(shift)
    if type(shift) ~= "table" or not shift.shift_id then return false end
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_shifts (shift_id, character_key, job_id, work_epoch, paycheck_earned, task_earned, tips_earned, status)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?)
              ON DUPLICATE KEY UPDATE paycheck_earned = VALUES(paycheck_earned), task_earned = VALUES(task_earned),
              tips_earned = VALUES(tips_earned), status = VALUES(status), clock_out_at = CASE WHEN VALUES(status) <> 'active' THEN CURRENT_TIMESTAMP ELSE clock_out_at END]],
            {
                shift.shift_id, shift.character_key, shift.job_id, shift.work_epoch or 1,
                shift.paycheck_earned or 0, shift.task_earned or 0, shift.tips_earned or 0, shift.status or "active",
            }
        )
        return true
    end
    return kvpSetTable("civjobs:shift:" .. shift.shift_id, shift)
end

-- =========================================================================
-- Stalls & Live Rack / Pantry Inventory
-- =========================================================================

function P.getStall(stallId)
    if not stallId then return nil end
    if P.isSqlReady() then
        local row = P.single("SELECT * FROM civjobs_stalls WHERE stall_id = ?", { stallId })
        if type(row) == "table" and row.stall_id then
            return row
        end
        return nil
    end
    return kvpGetTable("civjobs:stall:" .. stallId)
end

function P.getStallsByOwner(ownerKey)
    if not ownerKey then return {} end
    if P.isSqlReady() then
        local rows = P.query("SELECT * FROM civjobs_stalls WHERE owner_key = ?", { ownerKey })
        return type(rows) == "table" and rows or {}
    end
    local all = kvpFindPrefix("civjobs:stall:", 256)
    local out = {}
    for _, s in ipairs(all) do
        if s.owner_key == ownerKey then
            out[#out + 1] = s
        end
    end
    return out
end

function P.getAllStalls()
    if P.isSqlReady() then
        local rows = P.query("SELECT * FROM civjobs_stalls", {})
        return type(rows) == "table" and rows or {}
    end
    return kvpFindPrefix("civjobs:stall:", 512)
end

function P.saveStall(stall)
    if type(stall) ~= "table" or not stall.stall_id then return false end
    stall.updated_at = U.nowUnix()
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_stalls (stall_id, owner_key, job_id, mode, zone_id, shop_name, pos_x, pos_y, pos_z, yaw, is_deployed)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
              ON DUPLICATE KEY UPDATE zone_id = VALUES(zone_id), shop_name = VALUES(shop_name),
              pos_x = VALUES(pos_x), pos_y = VALUES(pos_y), pos_z = VALUES(pos_z), yaw = VALUES(yaw), is_deployed = VALUES(is_deployed)]],
            {
                stall.stall_id, stall.owner_key, stall.job_id, stall.mode or "tent", stall.zone_id,
                stall.shop_name or "Night City Stall", stall.pos_x or 0, stall.pos_y or 0, stall.pos_z or 0,
                stall.yaw or 0, stall.is_deployed and 1 or 0,
            }
        )
        return true
    end
    return kvpSetTable("civjobs:stall:" .. stall.stall_id, stall)
end

function P.getStallInventory(stallId)
    if not stallId then return {} end
    if P.isSqlReady() then
        local rows = P.query("SELECT * FROM civjobs_stall_inventory WHERE stall_id = ?", { stallId })
        return type(rows) == "table" and rows or {}
    end
    local tbl = kvpGetTable("civjobs:stall_inv:" .. stallId)
    return type(tbl) == "table" and tbl or {}
end

function P.mutateStallStockAtomic(stallId, itemType, itemRecord, deltaQty, defaultRetailPrice)
    local delta = math.floor(tonumber(deltaQty) or 0)
    if P.isSqlReady() then
        local row = P.single(
            "SELECT * FROM civjobs_stall_inventory WHERE stall_id = ? AND item_type = ? AND item_record = ?",
            { stallId, itemType, itemRecord }
        )
        local curQty = row and tonumber(row.quantity) or 0
        local nextQty = curQty + delta
        if nextQty < 0 then
            return nil, "insufficient_stock"
        end
        local price = (row and tonumber(row.retail_price)) or tonumber(defaultRetailPrice) or 0
        P.exec(
            [[INSERT INTO civjobs_stall_inventory (stall_id, item_type, item_record, quantity, retail_price)
              VALUES (?, ?, ?, ?, ?)
              ON DUPLICATE KEY UPDATE quantity = VALUES(quantity), retail_price = VALUES(retail_price)]],
            { stallId, itemType, itemRecord, nextQty, price }
        )
        return {
            stall_id = stallId,
            item_type = itemType,
            item_record = itemRecord,
            quantity = nextQty,
            retail_price = price,
        }
    end

    local invKey = "civjobs:stall_inv:" .. stallId
    local updatedEntry = nil
    local _, err = kvpMutateAtomic(invKey, function() return {} end, function(invList)
        local found = nil
        for _, row in ipairs(invList) do
            if row.item_type == itemType and row.item_record == itemRecord then
                found = row
                break
            end
        end
        if not found then
            if delta < 0 then
                return nil, "insufficient_stock"
            end
            found = {
                stall_id = stallId,
                item_type = itemType,
                item_record = itemRecord,
                quantity = delta,
                retail_price = tonumber(defaultRetailPrice) or 0,
                updated_at = U.nowUnix(),
            }
            invList[#invList + 1] = found
        else
            local nextQty = (tonumber(found.quantity) or 0) + delta
            if nextQty < 0 then
                return nil, "insufficient_stock"
            end
            found.quantity = nextQty
            if (tonumber(found.retail_price) or 0) <= 0 and defaultRetailPrice then
                found.retail_price = tonumber(defaultRetailPrice) or 0
            end
            found.updated_at = U.nowUnix()
        end
        updatedEntry = U.deepCopy(found)
        return invList
    end)
    if not updatedEntry then
        return nil, err
    end
    return updatedEntry
end

function P.setStallItemPrice(stallId, itemType, itemRecord, newPrice)
    local price = math.floor(tonumber(newPrice) or 0)
    if P.isSqlReady() then
        local affected = P.exec(
            "UPDATE civjobs_stall_inventory SET retail_price = ? WHERE stall_id = ? AND item_type = ? AND item_record = ?",
            { price, stallId, itemType, itemRecord }
        )
        return (affected or 0) > 0
    end
    local updated = false
    kvpMutateAtomic("civjobs:stall_inv:" .. stallId, function() return {} end, function(invList)
        for _, row in ipairs(invList) do
            if row.item_type == itemType and row.item_record == itemRecord then
                row.retail_price = price
                row.updated_at = U.nowUnix()
                updated = true
                break
            end
        end
        if not updated then return nil, "item_not_in_stall" end
        return invList
    end)
    return updated
end

-- =========================================================================
-- Supply Chain Orders
-- =========================================================================

local function decodeOrderRow(row)
    if type(row) ~= "table" then return nil end
    local copy = U.deepCopy(row)
    if type(copy.items_json) == "string" and not copy.items then
        copy.items = U.jsonDecode(copy.items_json) or {}
    end
    if type(copy.drop_pos_json) == "string" and copy.drop_pos_json ~= "" and not copy.drop_pos then
        copy.drop_pos = U.jsonDecode(copy.drop_pos_json)
    end
    return copy
end

function P.getSupplyOrder(orderId)
    if not orderId then return nil end
    if P.isSqlReady() then
        local row = P.single("SELECT * FROM civjobs_supply_orders WHERE order_id = ?", { orderId })
        return decodeOrderRow(row)
    end
    return decodeOrderRow(kvpGetTable("civjobs:supply_order:" .. orderId))
end

function P.listSupplyOrders(statusFilter)
    local rows
    if P.isSqlReady() then
        if statusFilter then
            rows = P.query("SELECT * FROM civjobs_supply_orders WHERE status = ?", { statusFilter })
        else
            rows = P.query("SELECT * FROM civjobs_supply_orders", {})
        end
        rows = type(rows) == "table" and rows or {}
    else
        rows = kvpFindPrefix("civjobs:supply_order:", 512)
    end
    local out = {}
    for _, r in ipairs(rows) do
        if not statusFilter or r.status == statusFilter then
            out[#out + 1] = decodeOrderRow(r)
        end
    end
    table.sort(out, function(a, b)
        return (tonumber(a.created_at) or 0) > (tonumber(b.created_at) or 0)
    end)
    return out
end

function P.saveSupplyOrder(order)
    if type(order) ~= "table" or not order.order_id then return false end
    local now = U.nowUnix()
    order.created_at = order.created_at or now
    order.updated_at = now
    local itemsJson = U.jsonEncode(order.items or {})
    local dropJson = order.drop_pos and U.jsonEncode(order.drop_pos) or nil
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_supply_orders
              (order_id, stall_id, merchant_key, category, items_json, wholesale_cost, delivery_fee, status, depot_id, retriever_key, courier_key, drop_pos_json)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
              ON DUPLICATE KEY UPDATE status = VALUES(status), depot_id = VALUES(depot_id),
              retriever_key = VALUES(retriever_key), courier_key = VALUES(courier_key), drop_pos_json = VALUES(drop_pos_json)]],
            {
                order.order_id, order.stall_id, order.merchant_key, order.category, itemsJson,
                order.wholesale_cost or 0, order.delivery_fee or 0, order.status or "ordered",
                order.depot_id, order.retriever_key, order.courier_key, dropJson,
            }
        )
        return true
    end
    local toStore = U.deepCopy(order)
    toStore.items_json = itemsJson
    toStore.drop_pos_json = dropJson
    return kvpSetTable("civjobs:supply_order:" .. order.order_id, toStore)
end

-- =========================================================================
-- Idempotent Transactions, Wardrobe Purchases, and Ratings
-- =========================================================================

function P.getTransaction(opId)
    if type(opId) ~= "string" or opId == "" then return nil end
    if P.isSqlReady() then
        local row = P.single("SELECT * FROM civjobs_transactions WHERE op_id = ?", { opId })
        if type(row) == "table" and row.op_id then return row end
        return nil
    end
    return kvpGetTable("civjobs:tx:" .. opId)
end

function P.hasTransaction(opId)
    return P.getTransaction(opId) ~= nil
end

function P.recordTransaction(tx)
    if type(tx) ~= "table" or not tx.op_id then return false end
    tx.created_at = tx.created_at or U.nowUnix()
    local payloadJson = tx.payload and U.jsonEncode(tx.payload) or tx.payload_json
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_transactions (op_id, kind, job_id, actor_key, counterparty_key, amount, tip_amount, society_cut, payload_json)
              VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)]],
            {
                tx.op_id, tx.kind or "unknown", tx.job_id or "system", tx.actor_key or "system",
                tx.counterparty_key, tx.amount or 0, tx.tip_amount or 0, tx.society_cut or 0, payloadJson,
            }
        )
        return true
    end
    local stored = U.deepCopy(tx)
    stored.payload_json = payloadJson
    return kvpSetTable("civjobs:tx:" .. tx.op_id, stored)
end

function P.recordWardrobePurchase(entry)
    if type(entry) ~= "table" or not entry.character_key then return false end
    entry.purchase_id = entry.purchase_id or U.generateId("ward")
    entry.purchased_at = entry.purchased_at or U.nowUnix()
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_wardrobe_purchases (purchase_id, character_key, stylist_key, slot_name, item_record, price_paid)
              VALUES (?, ?, ?, ?, ?, ?)]],
            {
                entry.purchase_id, entry.character_key, entry.stylist_key,
                entry.slot_name, entry.item_record, entry.price_paid or 0,
            }
        )
        return true
    end
    kvpMutateAtomic("civjobs:wardrobe:" .. entry.character_key, function() return {} end, function(list)
        list[#list + 1] = entry
        return list
    end)
    return true
end

function P.listWardrobePurchases(charKey)
    if not charKey then return {} end
    if P.isSqlReady() then
        local rows = P.query("SELECT * FROM civjobs_wardrobe_purchases WHERE character_key = ?", { charKey })
        return type(rows) == "table" and rows or {}
    end
    local tbl = kvpGetTable("civjobs:wardrobe:" .. charKey)
    return type(tbl) == "table" and tbl or {}
end

function P.hasRatingOp(opId)
    if type(opId) ~= "string" or opId == "" then return false end
    if P.isSqlReady() then
        local row = P.single("SELECT rating_id FROM civjobs_ratings WHERE op_id = ?", { opId })
        return type(row) == "table" and row.rating_id ~= nil
    end
    return kvpGetTable("civjobs:rating_op:" .. opId) ~= nil
end

function P.recordRating(rating)
    if type(rating) ~= "table" or not rating.op_id then return false end
    rating.rating_id = rating.rating_id or U.generateId("rate")
    rating.created_at = rating.created_at or U.nowUnix()
    if P.isSqlReady() then
        P.exec(
            [[INSERT INTO civjobs_ratings (rating_id, job_id, target_key, rater_key, score, op_id, tag)
              VALUES (?, ?, ?, ?, ?, ?, ?)]],
            { rating.rating_id, rating.job_id, rating.target_key, rating.rater_key, rating.score, rating.op_id, rating.tag }
        )
        return true
    end
    return kvpSetTable("civjobs:rating_op:" .. rating.op_id, rating)
end
