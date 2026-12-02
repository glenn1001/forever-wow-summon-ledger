-- Settings export/import (#7). Pure Lua, no WoW API: unit-tested in tests/unit.lua.
--
-- Format: "SL1:" .. base64(serialized settings). Base64 keeps the text to letters, digits and
-- + / =, so it survives copy/paste and WoW's edit boxes (which treat "|" as an escape).
-- Serialized values:  s<len>:<bytes>   n<number>;   b0 / b1   t<key><value>...e
-- A pasted text is parsed as data only: it's never run as Lua.
local _, ns = ...

local Transfer = {}
ns.Transfer = Transfer

Transfer.PREFIX = "SL1:"

-- Base64 ------------------------------------------------------------------------------------

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local DECODE = {}
for i = 1, #ALPHABET do
    DECODE[ALPHABET:sub(i, i)] = i - 1
end

local function base64Encode(data)
    local out = {}
    for i = 1, #data, 3 do
        local a, b, c = data:byte(i, i + 2)
        local n = a * 65536 + (b or 0) * 256 + (c or 0)
        local c1 = math.floor(n / 262144) % 64
        local c2 = math.floor(n / 4096) % 64
        local c3 = math.floor(n / 64) % 64
        local c4 = n % 64
        out[#out + 1] = ALPHABET:sub(c1 + 1, c1 + 1) .. ALPHABET:sub(c2 + 1, c2 + 1)
            .. (b and ALPHABET:sub(c3 + 1, c3 + 1) or "=") .. (c and ALPHABET:sub(c4 + 1, c4 + 1) or "=")
    end
    return table.concat(out)
end

local function base64Decode(text)
    if #text % 4 ~= 0 or text:find("[^%w%+/=]") then
        return nil
    end
    local out = {}
    for i = 1, #text, 4 do
        local chunk = text:sub(i, i + 3)
        local pad = select(2, chunk:gsub("=", ""))
        if pad > 2 or (pad > 0 and i + 3 < #text) or chunk:find("=[^=]") then
            return nil
        end
        local n = 0
        for j = 1, 4 do
            local ch = chunk:sub(j, j)
            n = n * 64 + (ch == "=" and 0 or DECODE[ch])
        end
        local bytes = string.char(math.floor(n / 65536) % 256, math.floor(n / 256) % 256, n % 256)
        out[#out + 1] = bytes:sub(1, 3 - pad)
    end
    return table.concat(out)
end

-- Serializer --------------------------------------------------------------------------------

local function serialize(value, out)
    local t = type(value)
    if t == "string" then
        out[#out + 1] = "s" .. #value .. ":" .. value
    elseif t == "number" then
        out[#out + 1] = "n" .. string.format("%.17g", value) .. ";"
    elseif t == "boolean" then
        out[#out + 1] = value and "b1" or "b0"
    elseif t == "table" then
        out[#out + 1] = "t"
        local keys = {}
        for k in pairs(value) do
            if type(k) == "string" or type(k) == "number" then
                keys[#keys + 1] = k
            end
        end
        table.sort(keys, function(a, b)
            if type(a) ~= type(b) then
                return type(a) == "number"
            end
            return a < b
        end)
        for _, k in ipairs(keys) do
            serialize(k, out)
            serialize(value[k], out)
        end
        out[#out + 1] = "e"
    end
end

-- Returns value, nextPosition, or nil on malformed input. depth guards against deep nesting.
local function deserialize(data, pos, depth)
    if depth > 10 then
        return nil
    end
    local tag = data:sub(pos, pos)
    if tag == "s" then
        local len, after = data:match("^(%d+):()", pos + 1)
        len = tonumber(len)
        if not len or after + len - 1 > #data then
            return nil
        end
        return data:sub(after, after + len - 1), after + len
    elseif tag == "n" then
        local num, after = data:match("^([^;]+);()", pos + 1)
        num = tonumber(num)
        if not num then
            return nil
        end
        return num, after
    elseif tag == "b" then
        local flag = data:sub(pos + 1, pos + 1)
        if flag ~= "0" and flag ~= "1" then
            return nil
        end
        return flag == "1", pos + 2
    elseif tag == "t" then
        local result = {}
        pos = pos + 1
        while data:sub(pos, pos) ~= "e" do
            if pos > #data then
                return nil
            end
            local key
            key, pos = deserialize(data, pos, depth + 1)
            if type(key) ~= "string" and type(key) ~= "number" then
                return nil
            end
            local value
            value, pos = deserialize(data, pos, depth + 1)
            if value == nil then
                return nil
            end
            result[key] = value
        end
        return result, pos + 1
    end
    return nil
end

-- Settings --------------------------------------------------------------------------------

local function deepCopy(value)
    if type(value) ~= "table" then
        return value
    end
    local copy = {}
    for k, v in pairs(value) do
        copy[k] = deepCopy(v)
    end
    return copy
end

-- Takes from `source` only what `defaults` knows, with the same type; the rest comes from defaults.
-- Unknown keys and wrong types are dropped, so an import can't add junk to the settings.
local function sanitize(source, defaults)
    local result = {}
    for key, default in pairs(defaults) do
        local value = nil
        if type(source) == "table" then
            value = source[key]
        end
        if type(default) == "table" then
            result[key] = sanitize(value, default)
        elseif type(value) == type(default) then
            result[key] = value
        else
            result[key] = default
        end
    end
    return result
end

function Transfer.export(settings)
    local out = {}
    serialize(settings, out)
    return Transfer.PREFIX .. base64Encode(table.concat(out))
end

-- Upgrades raw saved or imported settings from older versions, in place (before defaults apply).
-- Up to 1.2.0 one setting, minPayment, was both the price in texts and the threshold. It becomes
-- the Price; the new Minimum payment then gets its default (#23).
function Transfer.migrate(raw)
    if type(raw) ~= "table" then
        return raw
    end
    if raw.price == nil and raw.minPayment ~= nil then
        raw.price = raw.minPayment
        raw.minPayment = nil
    end
    return raw
end

-- Keeps the Minimum payment at or below the Price (#23). Returns true when it was lowered.
function Transfer.clampMinimum(settings)
    if (settings.price or 0) > 0 and (settings.minPayment or 0) > settings.price then
        settings.minPayment = settings.price
        return true
    end
    return false
end

-- Returns new settings (a fresh table, complete and sanitized) or nil, error message.
function Transfer.parse(text, defaults, replacedTexts)
    text = tostring(text or ""):gsub("%s", "")
    if text:sub(1, #Transfer.PREFIX) ~= Transfer.PREFIX then
        return nil, "this isn't a SummonLedger settings text (it should start with " .. Transfer.PREFIX .. ")"
    end
    local data = base64Decode(text:sub(#Transfer.PREFIX + 1))
    if not data or data == "" then
        return nil, "the text is damaged (copy it again, all of it)"
    end
    local value, after = deserialize(data, 1, 0)
    if type(value) ~= "table" or after ~= #data + 1 then
        return nil, "the text is damaged (copy it again, all of it)"
    end
    local settings = sanitize(Transfer.migrate(value), defaults)
    Transfer.clampMinimum(settings)
    for key, oldTexts in pairs(replacedTexts or {}) do
        for _, old in ipairs(oldTexts) do
            if settings.texts and settings.texts[key] == old then
                settings.texts[key] = defaults.texts[key]
            end
        end
    end
    return settings
end

-- Number of individual settings (leaf values) that differ between two settings tables.
function Transfer.countChanges(old, new)
    local n = 0
    for key, value in pairs(new) do
        local before = nil
        if type(old) == "table" then
            before = old[key] -- not "and old[key] or nil": that turns false into nil
        end
        if type(value) == "table" then
            n = n + Transfer.countChanges(before, value)
        elseif before ~= value then
            n = n + 1
        end
    end
    return n
end

-- Replace the contents of `target` with `source`, reusing nested tables that exist in both:
-- ns.settings and its sub-tables (e.g. each Stop) are referenced by the settings page.
function Transfer.replace(target, source)
    for key in pairs(target) do
        if source[key] == nil then
            target[key] = nil
        end
    end
    for key, value in pairs(source) do
        if type(value) == "table" and type(target[key]) == "table" then
            Transfer.replace(target[key], value)
        else
            target[key] = deepCopy(value)
        end
    end
end

Transfer.base64Encode, Transfer.base64Decode = base64Encode, base64Decode
