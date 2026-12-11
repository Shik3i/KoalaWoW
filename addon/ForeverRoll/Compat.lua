local _, Addon = ...

-- One place for API differences between the clients (Era 1.15.x / Forever 1.60.x) and for values the
-- client may hide from addons. Never keep several return values through "x = F and F(y)": only the first survives.

local type, tonumber = type, tonumber
local match = string.match
local canAccess = canaccessvalue or function() return true end

-- Secret values (chat lockdown, protected units) must not be compared, concatenated or matched
function Addon.SafeRead(val)
    if canAccess(val) then
        return val
    end
    return nil
end
local SafeRead = Addon.SafeRead

-- Item quality from the color code of an item link (works before the item is cached)
local QUALITY_BY_COLOR = {
    ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3,
    ["a335ee"] = 4, ["ff8000"] = 5, ["e6cc80"] = 6, ["00ccff"] = 7,
}

-- name, quality, texture of an item link; every value can be nil
function Addon:GetItemData(itemLink)
    itemLink = SafeRead(itemLink)
    if type(itemLink) ~= "string" then
        return nil
    end
    local name, quality, texture
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local n, _, q, _, _, _, _, _, _, tex = getInfo(itemLink)
        name, quality, texture = n, q, tex
    end
    if not quality then
        local hex = match(itemLink, "|c%x%x(%x%x%x%x%x%x)")
        quality = hex and QUALITY_BY_COLOR[hex:lower()] or tonumber(match(itemLink, "|cnIQ(%d+):") or "") -- Forever: named colour
    end
    if not texture then
        local getInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
        if getInstant then
            local _, _, _, _, icon = getInstant(itemLink)
            texture = icon
        end
    end
    if not name then
        name = match(itemLink, "%[(.-)%]")
    end
    return name, quality, texture
end

local QUALITY_FALLBACK = {
    [0] = { 0.62, 0.62, 0.62 },
    [1] = { 1.00, 1.00, 1.00 },
    [2] = { 0.12, 1.00, 0.00 },
    [3] = { 0.00, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 },
    [5] = { 1.00, 0.50, 0.00 },
}

function Addon:GetQualityColor(quality)
    local q = tonumber(quality) or 1
    local getColor = (C_Item and C_Item.GetItemQualityColor) or GetItemQualityColor
    if getColor then
        local r, g, b = getColor(q)
        if r and g and b then
            return r, g, b
        end
    end
    local c = QUALITY_FALLBACK[q] or QUALITY_FALLBACK[1]
    return c[1], c[2], c[3]
end

function Addon:GetUnitClassFile(unit)
    if not UnitClass then
        return nil
    end
    local _, classFile = UnitClass(unit)
    return SafeRead(classFile)
end

-- Forever has surnames: UnitName() returns first name AND surname (the API documentation calls the second
-- value "unitServer", which is misleading there), and Blizzard's own NameUtil joins them with
-- Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR. That constants table exists only
-- on Forever, so it tells the clients apart: Era's second value is the realm and is never part of the name.
-- Returns the separator on Forever (" " when the constant itself is unreadable), nil on Era.
function Addon.GetSurnameSeparator()
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    if type(consts) ~= "table" then
        return nil
    end
    local sep = SafeRead(consts.CHARACTERNAME_SURNAME_SEPARATOR)
    if type(sep) == "string" and sep ~= "" then
        return sep
    end
    return " "
end

-- Full name of a unit as the chat and the loot history write it ("Koala Baer" on Forever, "Koala" on Era)
function Addon:GetUnitNameSafe(unit)
    if not UnitName then
        return nil
    end
    local name, second = UnitName(unit)
    name, second = SafeRead(name), SafeRead(second)
    if type(name) ~= "string" or name == "" then
        return nil
    end
    local sep = Addon.GetSurnameSeparator()
    if sep and type(second) == "string" and second ~= "" then
        name = name .. sep .. second
    end
    return name
end
