-- Economy Bridge: standalone (SQL/KVP ledger), rp_economy + rp_bank, or opx_infinity.
-- All mutating calls support opId idempotency via Persistence.

CivJobs = CivJobs or {}
CivJobs.Bridges = CivJobs.Bridges or {}

local E = {}
CivJobs.Bridges.Economy = E

local U = CivJobsUtil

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

function E.getMode()
    local cfgMode = CivJobsConfig and CivJobsConfig.bridgeMode or "auto"
    if cfgMode == "standalone" then return "standalone" end
    if (cfgMode == "auto" or cfgMode == "opx_infinity") and isResourceRunning("opx_infinity") then
        return "opx_infinity"
    end
    if (cfgMode == "auto" or cfgMode == "rp_pack") and isResourceRunning("rp_economy") then
        return "rp_pack"
    end
    return "standalone"
end

function E.getBalance(playerId, account)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return 0 end
    local mode = E.getMode()
    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, bal = pcall(function() return exports.opx_infinity:getBalance(pid, account or "cash") end)
        if ok and type(bal) == "number" then return bal end
    elseif mode == "rp_pack" and exports and exports.rp_economy then
        if type(exports.rp_economy.walletRead) == "function" then
            local okW, wRes = pcall(function() return exports.rp_economy:walletRead(pid, account or "cash") end)
            if okW then
                if type(wRes) == "number" then return wRes end
                if type(wRes) == "table" and type(wRes.balance) == "number" then return wRes.balance end
            end
        end
        if account == "bank" and isResourceRunning("rp_bank") and exports.rp_bank then
            local okB, bRes = pcall(function() return exports.rp_bank:getAccount(pid) end)
            if okB then
                if type(bRes) == "number" then return bRes end
                if type(bRes) == "table" and type(bRes.balance) == "number" then return bRes.balance end
            end
        end
        local ok, bal = pcall(function() return exports.rp_economy:getBalance(pid) end)
        if ok and type(bal) == "number" then return bal end
    end

    local charKey = Identity().getCharacterKey(pid)
    if not charKey then return 0 end
    local prof = Persistence().getProfile(charKey)
    if account == "bank" then
        return tonumber(prof.standalone_bank) or 0
    end
    return tonumber(prof.standalone_cash) or 0
end

function E.canAfford(playerId, amount, account)
    local amt = math.floor(tonumber(amount) or 0)
    if amt < 0 then return false end
    if amt == 0 then return true end
    return E.getBalance(playerId, account) >= amt
end

function E.societyCredit(societyAccount, amount, reason, opId)
    local amt = math.floor(tonumber(amount) or 0)
    if amt <= 0 or not societyAccount then return true end
    if opId and Persistence().hasTransaction(opId) then
        return true, "idempotent_replay"
    end
    local mode = E.getMode()
    if mode == "rp_pack" and isResourceRunning("rp_bank") and exports and exports.rp_bank then
        pcall(function() exports.rp_bank:societyAdd(societyAccount, amt, reason or "civjobs") end)
    elseif mode == "opx_infinity" and exports and exports.opx_infinity then
        pcall(function() exports.opx_infinity:societyCredit(societyAccount, amt, reason or "civjobs") end)
    end
    if opId then
        Persistence().recordTransaction({
            op_id = opId,
            kind = "society_credit",
            job_id = "society",
            actor_key = tostring(societyAccount),
            amount = amt,
            payload = { reason = reason },
        })
    end
    return true
end

function E.credit(playerId, amount, reason, opId, meta)
    local pid = tonumber(playerId)
    local amt = math.floor(tonumber(amount) or 0)
    if not pid or pid <= 0 or amt <= 0 then
        return false, "invalid_credit_args"
    end
    if opId then
        local existing = Persistence().getTransaction(opId)
        if existing then
            return true, existing
        end
    end

    local charKey = Identity().getCharacterKey(pid)
    local account = meta and meta.account or "cash"
    local mode = E.getMode()
    local okExternal = true

    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, res = pcall(function() return exports.opx_infinity:credit(pid, amt, reason, opId) end)
        okExternal = ok and res ~= false
    elseif mode == "rp_pack" and exports and exports.rp_economy then
        local ok, res = pcall(function() return exports.rp_economy:add(pid, amt, reason or "civjobs") end)
        okExternal = ok and res ~= false
    else
        local updated, err = Persistence().mutateProfileAtomic(charKey, function(prof)
            if account == "bank" then
                prof.standalone_bank = (tonumber(prof.standalone_bank) or 0) + amt
            else
                prof.standalone_cash = (tonumber(prof.standalone_cash) or 0) + amt
            end
            prof.total_earned = (tonumber(prof.total_earned) or 0) + amt
            return prof
        end)
        if not updated then
            return false, err or "profile_update_failed"
        end
    end

    if not okExternal then
        return false, "external_economy_credit_failed"
    end

    local tx = {
        op_id = opId or U.generateId("txc"),
        kind = (meta and meta.kind) or "credit",
        job_id = (meta and meta.jobId) or "civjobs",
        actor_key = charKey,
        counterparty_key = meta and meta.counterpartyKey or nil,
        amount = amt,
        tip_amount = (meta and meta.tip) or 0,
        society_cut = (meta and meta.societyCut) or 0,
        payload = { reason = reason, account = account },
    }
    Persistence().recordTransaction(tx)
    return true, tx
end

function E.debit(playerId, amount, reason, opId, meta)
    local pid = tonumber(playerId)
    local amt = math.floor(tonumber(amount) or 0)
    if not pid or pid <= 0 or amt <= 0 then
        return false, "invalid_debit_args"
    end
    if opId then
        local existing = Persistence().getTransaction(opId)
        if existing then
            return true, existing
        end
    end
    if not E.canAfford(pid, amt, meta and meta.account) then
        return false, "insufficient_funds"
    end

    local charKey = Identity().getCharacterKey(pid)
    local account = meta and meta.account or "cash"
    local mode = E.getMode()
    local okExternal = true

    if mode == "opx_infinity" and exports and exports.opx_infinity then
        local ok, res = pcall(function() return exports.opx_infinity:debit(pid, amt, reason, opId) end)
        okExternal = ok and res ~= false
    elseif mode == "rp_pack" and exports and exports.rp_economy then
        local ok, res = pcall(function() return exports.rp_economy:remove(pid, amt, reason or "civjobs") end)
        okExternal = ok and res ~= false
    else
        local updated, err = Persistence().mutateProfileAtomic(charKey, function(prof)
            local field = account == "bank" and "standalone_bank" or "standalone_cash"
            local cur = tonumber(prof[field]) or 0
            if cur < amt then
                return nil, "insufficient_funds"
            end
            prof[field] = cur - amt
            return prof
        end)
        if not updated then
            return false, err or "insufficient_funds"
        end
    end

    if not okExternal then
        return false, "external_economy_debit_failed"
    end

    local tx = {
        op_id = opId or U.generateId("txd"),
        kind = (meta and meta.kind) or "debit",
        job_id = (meta and meta.jobId) or "civjobs",
        actor_key = charKey,
        counterparty_key = meta and meta.counterpartyKey or nil,
        amount = -amt,
        payload = { reason = reason, account = account },
    }
    Persistence().recordTransaction(tx)
    return true, tx
end

function E.transferP2P(fromPlayerId, toPlayerId, subtotal, tip, societyAccount, societyCut, opId, meta)
    local fromId = tonumber(fromPlayerId)
    local toId = tonumber(toPlayerId)
    local sub = math.max(0, math.floor(tonumber(subtotal) or 0))
    local tipAmt = math.max(0, math.floor(tonumber(tip) or 0))
    local cut = math.max(0, math.floor(tonumber(societyCut) or 0))
    local totalCharge = sub + tipAmt
    local sellerPayout = math.max(0, (sub - cut) + tipAmt)

    if not fromId or not toId or totalCharge <= 0 then
        return false, "invalid_transfer_args"
    end
    if opId then
        local existing = Persistence().getTransaction(opId)
        if existing then
            return true, existing
        end
    end

    local debitOp = (opId or U.generateId("pos")) .. ":debit"
    local okDebit, errDebit = E.debit(fromId, totalCharge, "civjobs_pos_purchase", debitOp, {
        kind = "pos_debit",
        jobId = meta and meta.jobId,
        counterpartyKey = Identity().getCharacterKey(toId),
    })
    if not okDebit then
        return false, errDebit
    end

    if sellerPayout > 0 then
        local creditOp = (opId or U.generateId("pos")) .. ":credit"
        local okCredit, errCredit = E.credit(toId, sellerPayout, "civjobs_pos_sale", creditOp, {
            kind = "pos_credit",
            jobId = meta and meta.jobId,
            counterpartyKey = Identity().getCharacterKey(fromId),
            tip = tipAmt,
            societyCut = cut,
        })
        if not okCredit then
            -- Rollback buyer charge on credit failure
            E.credit(fromId, totalCharge, "civjobs_pos_rollback", (opId or U.generateId("pos")) .. ":rollback", {
                kind = "pos_rollback",
                jobId = meta and meta.jobId,
            })
            return false, errCredit
        end
    end

    if cut > 0 and societyAccount then
        E.societyCredit(societyAccount, cut, "civjobs_pos_tax", (opId or U.generateId("pos")) .. ":soc")
    end

    local receipt = {
        op_id = opId or U.generateId("pos"),
        kind = "p2p_sale",
        job_id = (meta and meta.jobId) or "civjobs",
        actor_key = Identity().getCharacterKey(toId),
        counterparty_key = Identity().getCharacterKey(fromId),
        amount = totalCharge,
        tip_amount = tipAmt,
        society_cut = cut,
        payload = meta,
    }
    Persistence().recordTransaction(receipt)
    return true, receipt
end
