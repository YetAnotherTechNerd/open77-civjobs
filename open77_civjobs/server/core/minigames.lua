-- Minigame Challenge Server Engine: one-shot tokens, timing anti-spoof validation, and accessibility toggle.

CivJobs = CivJobs or {}
CivJobs.Core = CivJobs.Core or {}

local Minigames = {}
CivJobs.Core.Minigames = Minigames

local U = CivJobsUtil
local activeChallenges = {} -- [token] = challenge

local function Duty()
    return CivJobs.Core.Duty
end

function Minigames.issueChallenge(playerId, gameType, context)
    local pid = tonumber(playerId)
    if not pid or pid <= 0 then return false, "invalid_player" end
    if not Duty().isOnDuty(pid) then
        return false, "must_be_on_duty"
    end

    local shift = Duty().getShift(pid)
    local token = U.generateId("mg")
    local seed = (U.nowMs() % 1000000) + pid * 131
    local challenge = {
        token = token,
        playerId = pid,
        gameType = gameType or "grill",
        jobId = shift.job_id,
        workEpoch = shift.work_epoch,
        seed = seed,
        context = type(context) == "table" and context or {},
        issuedAtSec = U.nowUnix(),
        issuedAtMs = U.nowMs(),
        accessibilityMode = (CivJobsConfig.minigames.enabled == false) or (CivJobsConfig.minigames.accessibilityMode == true),
    }

    activeChallenges[token] = challenge
    return true, challenge
end

function Minigames.verifyResult(playerId, token, clientResult)
    local pid = tonumber(playerId)
    local ch = type(token) == "string" and activeChallenges[token] or nil
    if not ch then
        return false, "invalid_or_replayed_token"
    end
    -- Consume immediately (one-shot token anti-replay)
    activeChallenges[token] = nil

    if ch.playerId ~= pid then
        return false, "token_owner_mismatch"
    end
    local okEpoch, epochErr = Duty().verifyEpoch(pid, ch.workEpoch)
    if not okEpoch then
        return false, epochErr
    end

    local nowSec = U.nowUnix()
    local ttl = CivJobsConfig.minigames.tokenTtlSec or 45
    if (nowSec - ch.issuedAtSec) > ttl then
        return false, "challenge_expired"
    end

    local elapsedSec = (U.nowMs() - ch.issuedAtMs) / 1000.0
    if type(clientResult) == "table" and U.isFiniteNumber(clientResult.elapsedSec) and elapsedSec <= 0 then
        elapsedSec = clientResult.elapsedSec
    end

    if not ch.accessibilityMode then
        local minSec = CivJobsConfig.minigames.minDurationSec or 3.0
        local maxSec = CivJobsConfig.minigames.maxDurationSec or 25.0
        if elapsedSec < minSec then
            return false, "minigame_too_fast"
        end
        if elapsedSec > maxSec then
            return false, "minigame_timed_out"
        end
    end

    local score = ch.accessibilityMode and 85 or U.clamp(math.floor(tonumber(clientResult and clientResult.score) or 0), 0, 100)
    local passed = ch.accessibilityMode or (clientResult and clientResult.completed ~= false and score >= 45)
    local tier = "standard"
    local bonusMult = 1.0

    if not passed then
        tier = "fail"
        bonusMult = 0.85
    elseif score >= 90 then
        tier = "masterwork"
        bonusMult = 1.25
    elseif score >= 70 then
        tier = "prime"
        bonusMult = 1.12
    end

    Duty().recordActivity(pid, "minigame:" .. tostring(ch.gameType))
    return true, {
        token = token,
        gameType = ch.gameType,
        score = score,
        passed = passed,
        tier = tier,
        bonusMultiplier = bonusMult,
        context = ch.context,
    }
end
