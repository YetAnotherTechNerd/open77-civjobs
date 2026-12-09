-- Uber-like Reputation & Rating Manager: 1-5 star ratings, reliability %, service tags, and dynamic tiers.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local Rep = {}
CivJobs.Core.Reputation = Rep

local U = CivJobsUtil
local pairRatingHistory = {} -- [jobId:raterKey|targetKey] = lastAtUnix

local function Persistence()
    return CivJobs.Bridges.Persistence
end

local function Identity()
    return CivJobs.Bridges.JobsIdentity
end

function Rep.computeReliability(completedJobs, cancelledJobs)
    local comp = math.max(0, math.floor(tonumber(completedJobs) or 0))
    local canc = math.max(0, math.floor(tonumber(cancelledJobs) or 0))
    local total = comp + canc
    if total == 0 then
        return 1.0
    end
    return comp / total
end

function Rep.computeTier(ratingAvg, ratingCount, reliability)
    local cfg = CivJobsConfig.reputation
    local tiers = cfg.tiers
    local count = math.max(0, math.floor(tonumber(ratingCount) or 0))
    local avg = tonumber(ratingAvg) or 5.0
    local rel = tonumber(reliability) or 1.0

    if count < (cfg.minRatingsForStatus or 3) then
        return "new", tiers.new
    end

    local prob = tiers.probation
    if count >= (prob.minRatings or 5) and avg < (prob.maxRatingExclusive or 3.50) then
        return "probation", prob
    end

    local prem = tiers.premier
    if count >= (prem.minRatings or 15) and avg >= (prem.minRating or 4.80) and rel >= (prem.minReliability or 0.92) then
        return "premier", prem
    end

    local top = tiers.top_rated
    if count >= (top.minRatings or 5) and avg >= (top.minRating or 4.50) and rel >= (top.minReliability or 0.85) then
        return "top_rated", top
    end

    return "standard", tiers.standard
end

local function enrichReputation(rec)
    local count = math.max(0, math.floor(tonumber(rec.rating_count) or 0))
    local sum = math.max(0, math.floor(tonumber(rec.rating_sum) or 0))
    local avg = count > 0 and (U.round((sum / count) * 100) / 100) or 5.0
    local rel = Rep.computeReliability(rec.completed_jobs, rec.cancelled_jobs)
    local tierKey, tierCfg = Rep.computeTier(avg, count, rel)

    rec.rating_avg = avg
    rec.reliability = rel
    rec.reliability_pct = U.round(rel * 100)
    rec.tier = tierKey
    rec.tier_order = tierCfg.order or 1
    rec.badge = tierCfg.badge or "Verified"
    rec.paycheck_mult = tierCfg.paycheckMult or 1.00
    rec.max_rack_slots = tierCfg.maxRackSlots or 16
    rec.stylist_max_commission = tierCfg.stylistMaxCommission or 0.15
    return rec
end

function Rep.getReputation(playerId, jobId)
    local charKey = Identity().getCharacterKey(playerId)
    if not charKey or not jobId then return nil end
    local rec = Persistence().getReputation(charKey, jobId)
    return enrichReputation(rec)
end

function Rep.getAllReputation(playerId)
    local out = {}
    for _, jobId in ipairs(CivJobsConfig.jobOrder) do
        out[jobId] = Rep.getReputation(playerId, jobId)
    end
    return out
end

function Rep.meetsTier(playerId, jobId, requiredTier)
    if not requiredTier then
        return true
    end
    local tiers = CivJobsConfig.reputation.tiers
    local reqCfg = tiers[requiredTier]
    if not reqCfg then
        return true
    end
    local rec = Rep.getReputation(playerId, jobId)
    if not rec then
        return false
    end
    return (rec.tier_order or 0) >= (reqCfg.order or 1)
end

function Rep.recordCompletion(playerId, jobId)
    local charKey = Identity().getCharacterKey(playerId)
    if not charKey or not jobId then
        return false, "invalid_completion_args"
    end
    local updated, err = Persistence().mutateReputationAtomic(charKey, jobId, function(rec)
        rec.completed_jobs = (tonumber(rec.completed_jobs) or 0) + 1
        return rec
    end)
    if not updated then
        return false, err
    end
    return true, enrichReputation(updated)
end

function Rep.recordCancellation(playerId, jobId)
    local charKey = Identity().getCharacterKey(playerId)
    if not charKey or not jobId then
        return false, "invalid_cancellation_args"
    end
    local updated, err = Persistence().mutateReputationAtomic(charKey, jobId, function(rec)
        rec.cancelled_jobs = (tonumber(rec.cancelled_jobs) or 0) + 1
        return rec
    end)
    if not updated then
        return false, err
    end
    return true, enrichReputation(updated)
end

function Rep.recordRating(raterId, targetId, jobId, score, opId, tag)
    local raterKey = Identity().getCharacterKey(raterId)
    local targetKey = Identity().getCharacterKey(targetId)
    if not raterKey or not targetKey or raterKey == targetKey then
        return false, "invalid_rating_parties"
    end
    if not CivJobsConfig.jobs[jobId] then
        return false, "invalid_job"
    end
    if type(opId) ~= "string" or opId == "" then
        return false, "missing_op_id"
    end
    if Persistence().hasRatingOp(opId) then
        return false, "already_rated"
    end

    local now = U.nowUnix()
    local pairKey = jobId .. ":" .. raterKey .. "|" .. targetKey
    local cooldown = CivJobsConfig.reputation.pairRatingCooldownSec or 300
    local lastAt = pairRatingHistory[pairKey]
    if lastAt and (now - lastAt) < cooldown then
        return false, "rating_pair_cooldown"
    end

    local clampedScore = U.clamp(math.floor(tonumber(score) or 0), 1, 5)
    local cleanTag = U.sanitizeText(tag, 32, nil)

    Persistence().recordRating({
        job_id = jobId,
        target_key = targetKey,
        rater_key = raterKey,
        score = clampedScore,
        op_id = opId,
        tag = cleanTag ~= "" and cleanTag or nil,
    })
    pairRatingHistory[pairKey] = now

    local updated = Persistence().mutateReputationAtomic(targetKey, jobId, function(rec)
        rec.rating_sum = (tonumber(rec.rating_sum) or 0) + clampedScore
        rec.rating_count = (tonumber(rec.rating_count) or 0) + 1
        return rec
    end)
    return true, updated and enrichReputation(updated) or nil
end
