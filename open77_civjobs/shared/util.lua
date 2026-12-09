-- Shared utilities for open77_civjobs (Lua 5.4, server + client + unit tests).

CivJobsUtil = CivJobsUtil or {}

local U = CivJobsUtil
local idCounter = 0

function U.deepCopy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for k, v in pairs(value) do
        copy[U.deepCopy(k)] = U.deepCopy(v)
    end
    return copy
end

function U.clamp(value, minVal, maxVal)
    if value < minVal then return minVal end
    if value > maxVal then return maxVal end
    return value
end

function U.round(value)
    if type(value) ~= "number" then return 0 end
    if value >= 0 then
        return math.floor(value + 0.5)
    end
    return math.ceil(value - 0.5)
end

function U.isFiniteNumber(value)
    return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

function U.dist2D(a, b)
    if not a or not b then return math.huge end
    local dx = (tonumber(a.x) or 0) - (tonumber(b.x) or 0)
    local dy = (tonumber(a.y) or 0) - (tonumber(b.y) or 0)
    return math.sqrt(dx * dx + dy * dy)
end

function U.dist3D(a, b)
    if not a or not b then return math.huge end
    local dx = (tonumber(a.x) or 0) - (tonumber(b.x) or 0)
    local dy = (tonumber(a.y) or 0) - (tonumber(b.y) or 0)
    local dz = (tonumber(a.z) or 0) - (tonumber(b.z) or 0)
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function U.pointInCircle(pos, center, radius)
    if not pos or not center or not radius then return false end
    return U.dist2D(pos, center) <= radius
end

function U.pointInPolygon(pos, vertices)
    if not pos or type(vertices) ~= "table" or #vertices < 3 then
        return false
    end
    local px = tonumber(pos.x) or 0
    local py = tonumber(pos.y) or 0
    local inside = false
    local j = #vertices
    for i = 1, #vertices do
        local vi = vertices[i]
        local vj = vertices[j]
        local xi, yi = vi.x, vi.y
        local xj, yj = vj.x, vj.y
        local intersect = ((yi > py) ~= (yj > py))
            and (px < (xj - xi) * (py - yi) / ((yj - yi) ~= 0 and (yj - yi) or 1e-9) + xi)
        if intersect then
            inside = not inside
        end
        j = i
    end
    return inside
end

function U.offsetFromYaw(origin, yawDeg, forward, right, up)
    local rad = math.rad(tonumber(yawDeg) or 0)
    local sinY = math.sin(rad)
    local cosY = math.cos(rad)
    local f = tonumber(forward) or 0
    local r = tonumber(right) or 0
    local u = tonumber(up) or 0
    -- Cyberpunk / REDengine yaw=0 faces +Y; +X is right.
    local dx = (-sinY * f) + (cosY * r)
    local dy = (cosY * f) + (sinY * r)
    return {
        x = (tonumber(origin.x) or 0) + dx,
        y = (tonumber(origin.y) or 0) + dy,
        z = (tonumber(origin.z) or 0) + u,
        yaw = tonumber(yawDeg) or 0,
    }
end

function U.sanitizeText(value, maxLen, fallback)
    if type(value) ~= "string" then
        return fallback or ""
    end
    local cleaned = value:gsub("[%c]", " "):gsub("%s+", " "):match("^%s*(.-)%s*$") or ""
    if cleaned == "" then
        return fallback or ""
    end
    if maxLen and #cleaned > maxLen then
        cleaned = cleaned:sub(1, maxLen)
    end
    return cleaned
end

function U.nowUnix()
    if Open77 and Open77.time and Open77.time.unix then
        local ok, ts = pcall(Open77.time.unix)
        if ok and type(ts) == "number" then
            return math.floor(ts)
        end
    end
    return os.time()
end

function U.nowMs()
    if Open77 and Open77.time and Open77.time.monotonic then
        local ok, ms = pcall(Open77.time.monotonic)
        if ok and type(ms) == "number" then
            return math.floor(ms)
        end
    end
    return math.floor(os.clock() * 1000)
end

function U.generateId(prefix)
    idCounter = idCounter + 1
    local t = U.nowUnix()
    local m = U.nowMs() % 100000
    return string.format("%s_%d_%05d_%d", prefix or "id", t, m, idCounter)
end

function U.paginate(items, page, pageSize)
    local list = type(items) == "table" and items or {}
    local cap = U.clamp(tonumber(pageSize) or 64, 1, 64)
    local total = #list
    local totalPages = math.max(1, math.ceil(total / cap))
    local currentPage = U.clamp(math.floor(tonumber(page) or 1), 1, totalPages)
    local startIdx = (currentPage - 1) * cap + 1
    local endIdx = math.min(total, startIdx + cap - 1)
    local slice = {}
    for i = startIdx, endIdx do
        slice[#slice + 1] = list[i]
    end
    return {
        items = slice,
        page = currentPage,
        pageSize = cap,
        total = total,
        totalPages = totalPages,
    }
end

-- Pure-Lua JSON fallback (used only when neither server `json` nor client `Open77.json` exists).
local function escapeJsonStr(s)
    return s:gsub('[\\"\b\f\n\r\t]', {
        ["\\"] = "\\\\",
        ['"'] = '\\"',
        ["\b"] = "\\b",
        ["\f"] = "\\f",
        ["\n"] = "\\n",
        ["\r"] = "\\r",
        ["\t"] = "\\t",
    })
end

local function isArray(tbl)
    local maxIdx = 0
    local count = 0
    for k in pairs(tbl) do
        if type(k) ~= "number" or k < 1 or k % 1 ~= 0 then
            return false
        end
        if k > maxIdx then maxIdx = k end
        count = count + 1
    end
    return maxIdx == count
end

local function fallbackEncode(val)
    local tv = type(val)
    if val == nil then return "null" end
    if tv == "boolean" then return val and "true" or "false" end
    if tv == "number" then
        if not U.isFiniteNumber(val) then return "null" end
        return tostring(val)
    end
    if tv == "string" then
        return '"' .. escapeJsonStr(val) .. '"'
    end
    if tv == "table" then
        if isArray(val) then
            local parts = {}
            for i = 1, #val do
                parts[#parts + 1] = fallbackEncode(val[i])
            end
            return "[" .. table.concat(parts, ",") .. "]"
        else
            local parts = {}
            local keys = {}
            for k in pairs(val) do
                keys[#keys + 1] = tostring(k)
            end
            table.sort(keys)
            for _, k in ipairs(keys) do
                local v = val[k]
                if v == nil then v = val[tonumber(k)] end
                if v ~= nil then
                    parts[#parts + 1] = '"' .. escapeJsonStr(k) .. '":' .. fallbackEncode(v)
                end
            end
            return "{" .. table.concat(parts, ",") .. "}"
        end
    end
    return "null"
end

local function fallbackDecode(str)
    if type(str) ~= "string" or str == "" then return nil end
    local pos = 1
    local len = #str

    local function skipWs()
        while pos <= len do
            local b = str:byte(pos)
            if b == 32 or b == 9 or b == 10 or b == 13 then
                pos = pos + 1
            else
                break
            end
        end
    end

    local parseValue

    local function parseString()
        pos = pos + 1 -- skip opening "
        local out = {}
        while pos <= len do
            local ch = str:sub(pos, pos)
            if ch == '"' then
                pos = pos + 1
                return table.concat(out)
            elseif ch == "\\" then
                pos = pos + 1
                local esc = str:sub(pos, pos)
                local map = { ['"'] = '"', ["\\"] = "\\", ["/"] = "/", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t" }
                if map[esc] then
                    out[#out + 1] = map[esc]
                    pos = pos + 1
                elseif esc == "u" then
                    local hex = str:sub(pos + 1, pos + 4)
                    local cp = tonumber(hex, 16)
                    if cp then
                        out[#out + 1] = utf8.char(cp)
                        pos = pos + 5
                    else
                        error("invalid unicode escape")
                    end
                else
                    error("invalid escape: " .. tostring(esc))
                end
            else
                out[#out + 1] = ch
                pos = pos + 1
            end
        end
        error("unterminated string")
    end

    local function parseArray()
        pos = pos + 1
        local arr = {}
        skipWs()
        if str:sub(pos, pos) == "]" then
            pos = pos + 1
            return arr
        end
        while pos <= len do
            arr[#arr + 1] = parseValue()
            skipWs()
            local ch = str:sub(pos, pos)
            if ch == "]" then
                pos = pos + 1
                return arr
            elseif ch == "," then
                pos = pos + 1
            else
                error("expected , or ] in array")
            end
        end
        error("unterminated array")
    end

    local function parseObject()
        pos = pos + 1
        local obj = {}
        skipWs()
        if str:sub(pos, pos) == "}" then
            pos = pos + 1
            return obj
        end
        while pos <= len do
            skipWs()
            if str:sub(pos, pos) ~= '"' then
                error("expected string key")
            end
            local key = parseString()
            skipWs()
            if str:sub(pos, pos) ~= ":" then
                error("expected :")
            end
            pos = pos + 1
            obj[key] = parseValue()
            skipWs()
            local ch = str:sub(pos, pos)
            if ch == "}" then
                pos = pos + 1
                return obj
            elseif ch == "," then
                pos = pos + 1
            else
                error("expected , or } in object")
            end
        end
        error("unterminated object")
    end

    parseValue = function()
        skipWs()
        local ch = str:sub(pos, pos)
        if ch == '"' then return parseString() end
        if ch == "{" then return parseObject() end
        if ch == "[" then return parseArray() end
        if str:sub(pos, pos + 3) == "true" then pos = pos + 4; return true end
        if str:sub(pos, pos + 4) == "false" then pos = pos + 5; return false end
        if str:sub(pos, pos + 3) == "null" then pos = pos + 4; return nil end
        local numStr = str:match("^-?%d+%.?%d*[eE]?[+-]?%d*", pos)
        if numStr and #numStr > 0 then
            pos = pos + #numStr
            return tonumber(numStr)
        end
        error("unexpected character at " .. pos)
    end

    local ok, res = pcall(parseValue)
    if ok then return res end
    return nil
end

function U.jsonEncode(value)
    if json and type(json.encode) == "function" then
        local ok, res = pcall(json.encode, value)
        if ok and type(res) == "string" then return res end
    end
    if Open77 and Open77.json and type(Open77.json.encode) == "function" then
        local ok, res = pcall(Open77.json.encode, value)
        if ok and type(res) == "string" then return res end
    end
    return fallbackEncode(value)
end

function U.jsonDecode(str)
    if type(str) ~= "string" or str == "" then return nil end
    if json and type(json.decode) == "function" then
        local ok, res = pcall(json.decode, str)
        if ok then return res end
    end
    if Open77 and Open77.json and type(Open77.json.decode) == "function" then
        local ok, res = pcall(Open77.json.decode, str)
        if ok then return res end
    end
    return fallbackDecode(str)
end
