local _, Addon = ...

-- Package 6b: the look. Dice skins, roll and win animations, card border, contrast for light cards.
-- Every value read from the settings goes through Pick: an unknown value (old or hand-edited SavedVariables)
-- falls back to the default, which is the look from before this package.
local min, max = math.min, math.max
local type, tonumber = type, tonumber

local Look = {}
Addon.Look = Look

Look.DICE_SKINS = { "CLASSIC", "GOLD", "OBSIDIAN", "ICE", "FIRE", "CLASS", "NEON" }
Look.ROLL_ANIMS = { "SPIN", "TUMBLE", "FLIP", "SHORT", "OFF" }
Look.WIN_ANIMS = { "GLOW", "PULSE", "CONFETTI", "SHIMMER", "OFF" }
Look.BORDERS = { "TOOLTIP", "THIN", "NONE" }

local function SetOf(list)
    local s = {}
    for _, v in ipairs(list) do s[v] = true end
    return s
end
local SETS = {
    skin = SetOf(Look.DICE_SKINS), roll = SetOf(Look.ROLL_ANIMS), win = SetOf(Look.WIN_ANIMS), border = SetOf(Look.BORDERS),
}

function Look.Pick(value, set, default)
    if type(value) == "string" and set[value] then return value end
    return default
end

-- the value as it takes effect: an unknown one shows (and acts) as the default
function Look.Norm(list, value, default)
    for _, v in ipairs(list) do
        if v == value then return v end
    end
    return default
end

function Look:GetRollAnim()
    return self.Pick(Addon:GetConfig().rollAnimation, SETS.roll, "SPIN")
end

function Look:GetWinAnim()
    return self.Pick(Addon:GetConfig().winAnimation, SETS.win, "GLOW")
end

function Look:GetBorder()
    return self.Pick(Addon:GetConfig().cardBorder, SETS.border, "TOOLTIP")
end

function Look:GetDiceSkinId()
    return self.Pick(Addon:GetConfig().diceSkin, SETS.skin, "CLASSIC")
end

-- Class colours: RAID_CLASS_COLORS exists in both clients, C_ClassColor too (Forever fills the first one late).
-- No class (or none known to the client) = nil: the caller falls back to the neutral look.
function Addon:GetClassRGB(classFile)
    if type(classFile) ~= "string" then return nil end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if type(c) ~= "table" and C_ClassColor and C_ClassColor.GetClassColor then
        local ok, cc = pcall(C_ClassColor.GetClassColor, classFile)
        c = ok and cc or nil
    end
    if type(c) ~= "table" then return nil end
    local r, g, b = tonumber(c.r), tonumber(c.g), tonumber(c.b)
    if not (r and g and b) then return nil end
    return max(0, min(1, r)), max(0, min(1, g)), max(0, min(1, b))
end

function Addon:GetPlayerClassRGB()
    return self:GetClassRGB(self.GetUnitClassFile and self:GetUnitClassFile("player"))
end

-- A skin tints the three layers of the die (body, ring, glow). The colour of the result (need, win, 100, 1 ...)
-- is mixed in by `mix`, so a gold die still shows what happened. CLASSIC is the old look: the result colour alone.
local SKINS = {
    CLASSIC = { id = "CLASSIC" },
    GOLD = { id = "GOLD", body = { 1.00, 0.80, 0.28 }, ring = { 1.00, 0.92, 0.55 }, mix = 0.30 },
    OBSIDIAN = { id = "OBSIDIAN", body = { 0.20, 0.18, 0.27 }, ring = { 0.62, 0.52, 0.86 }, mix = 0.30, desat = true },
    ICE = { id = "ICE", body = { 0.60, 0.85, 1.00 }, ring = { 0.86, 0.96, 1.00 }, mix = 0.25 },
    FIRE = { id = "FIRE", body = { 1.00, 0.42, 0.10 }, ring = { 1.00, 0.76, 0.26 }, mix = 0.25 },
    NEON = { id = "NEON", body = { 0.07, 0.08, 0.12 }, ring = { 0.15, 1.00, 0.85 }, mix = 0.30, desat = true, ringAdd = true },
}
local classSkin = { id = "CLASS", body = { 1, 1, 1 }, ring = { 1, 1, 1 }, mix = 0.25 } -- refilled in place, no garbage per tint

function Look:GetDiceSkin()
    local id = self:GetDiceSkinId()
    if id == "CLASS" then
        local r, g, b = Addon:GetPlayerClassRGB()
        if not r then return SKINS.CLASSIC end
        local body, ring = classSkin.body, classSkin.ring
        body[1], body[2], body[3] = r, g, b
        ring[1], ring[2], ring[3] = r + (1 - r) * 0.45, g + (1 - g) * 0.45, b + (1 - b) * 0.45
        return classSkin
    end
    return SKINS[id]
end

-- contrast (WCAG): relative luminance of sRGB colours and the ratio of two of them
local function Lin(c)
    if c <= 0.03928 then return c / 12.92 end
    return ((c + 0.055) / 1.055) ^ 2.4
end
function Look.Luminance(r, g, b)
    return 0.2126 * Lin(r) + 0.7152 * Lin(g) + 0.0722 * Lin(b)
end
function Look.Contrast(r1, g1, b1, r2, g2, b2)
    local a, b = Look.Luminance(r1, g1, b1), Look.Luminance(r2, g2, b2)
    if a < b then a, b = b, a end
    return (a + 0.05) / (b + 0.05)
end
Look.MIN_CONTRAST = 4.5

-- a text colour that reads on a light background: darkened (hue kept) until the contrast is enough
function Look.InkColor(r, g, b, bg)
    if Look.Contrast(r, g, b, bg[1], bg[2], bg[3]) >= Look.MIN_CONTRAST then return r, g, b end
    for i = 1, 20 do
        local s = 1 - i * 0.05
        if Look.Contrast(r * s, g * s, b * s, bg[1], bg[2], bg[3]) >= Look.MIN_CONTRAST then return r * s, g * s, b * s end
    end
    return 0, 0, 0
end

local inkBg
local function InkEscape(rr, gg, bb)
    local r, g, b = Look.InkColor(tonumber(rr, 16) / 255, tonumber(gg, 16) / 255, tonumber(bb, 16) / 255, inkBg)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end
-- the colour escapes of a text, made readable on the background bg = { r, g, b }
function Look.InkText(text, bg)
    inkBg = bg
    local out = text:gsub("|cff(%x%x)(%x%x)(%x%x)", InkEscape)
    return out
end

-- opacity of the card background: the player's slider, scaled by a template that is see-through (minimal) and
-- raised by one that needs a solid ground for its dark text (light)
function Look.BgAlpha(cfg, theme)
    local a = tonumber(cfg.alpha) or 0.94
    a = max(0, min(1, a))
    if theme.alphaMul then a = a * theme.alphaMul end
    if theme.minAlpha and a < theme.minAlpha then a = theme.minAlpha end
    return a
end
