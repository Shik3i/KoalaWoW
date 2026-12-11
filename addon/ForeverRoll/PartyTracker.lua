local _, Addon = ...

local floor, max = math.floor, math.max
local format = string.format
local ipairs, pairs, tostring, type, pcall = ipairs, pairs, tostring, type, pcall
local time = time
local SafeRead = Addon.SafeRead

-- counters survive /reload when the same group is still around
local RESTORE_MAX_AGE = 6 * 3600

local PartyTracker = {
    initialized = false,
    wasInGroup = false,
    members = {},
    badges = {}, -- [unit] = Frame
    frameCache = {}, -- [unit] = unit frame the badge hangs on
}
Addon.PartyTracker = PartyTracker

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil
local TRACKED_UNITS = { "party1", "party2", "party3", "party4", "player" }

local function EnsureMember(name)
    local key = Addon:NormalizePlayerKey(name)
    if not key or key == "" then
        return nil
    end
    local m = PartyTracker.members[key]
    if not m then
        m = {
            wins = 0,
            directLoot = 0,
            need = 0,
            greed = 0,
            de = 0,
            pass = 0,
            totalChoices = 0,
            rollSum = 0,
            rollCount = 0,
        }
        PartyTracker.members[key] = m
    end
    return m
end

local function Pct(part, total)
    if not total or total <= 0 then
        return 0
    end
    return floor(((part / total) * 100) + 0.5)
end

local SearchUnitFrame

-- The frame found for a unit is kept; it is searched again only when it is gone or the roster changed
-- (the search walks every click-cast frame, which must not happen for five units at every roll).
local function FindUnitFrame(unit)
    local cache = PartyTracker.frameCache
    local f = cache[unit]
    if f and f.IsVisible and f:IsVisible() then
        return f
    end
    f = SearchUnitFrame(unit)
    cache[unit] = f
    return f
end

SearchUnitFrame = function(unit)
    if not _G then return nil end

    if unit == "player" then
        if PlayerFrame and PlayerFrame.IsVisible and PlayerFrame:IsVisible() then
            return PlayerFrame
        end
    end

    local idx = string.match(unit, "^party(%d+)$")
    if idx then
        -- 1. Classic PartyMemberFrame1..4
        local classicFrame = _G["PartyMemberFrame" .. idx]
        if classicFrame and classicFrame.IsVisible and classicFrame:IsVisible() then
            return classicFrame
        end

        -- 2. Modern Dragonflight/Retail/Forever PartyFrame.MemberFrame1..4
        if PartyFrame then
            local modernFrame = PartyFrame["MemberFrame" .. idx]
            if modernFrame and modernFrame.IsVisible and modernFrame:IsVisible() then
                return modernFrame
            end
        end
    end

    -- 3. Raid-style party frames (CompactPartyFrameMember1..5)
    for i = 1, 5 do
        local cf = _G["CompactPartyFrameMember" .. i]
        if cf and cf.IsVisible and cf:IsVisible() then
            local cfUnit = cf.displayedUnit or cf.unit
            if cfUnit == unit then
                return cf
            end
        end
    end

    -- 4. Universal fallback for FlareUI / ElvUI / Cell / Grid2 / oUF / VuhDo via ClickCastFrames
    -- Pick the widest matching visible frame so portraits/sub-buttons never override the main unit bar
    if _G.ClickCastFrames then
        local bestFrame = nil
        local bestWidth = 0
        for f, enabled in pairs(_G.ClickCastFrames) do
            if enabled and type(f) == "table" and f.IsVisible and f:IsVisible() then
                local fUnit = SafeRead(f.fuiUnit) or SafeRead(f.displayedUnit) or SafeRead(f.unit)
                if not fUnit and f.GetAttribute then
                    local ok, attr = pcall(f.GetAttribute, f, "unit")
                    if ok then fUnit = SafeRead(attr) end
                end
                if fUnit == unit then
                    local okW, w = pcall(f.GetWidth, f)
                    local okH, h = pcall(f.GetHeight, f)
                    local fw = (okW and w) or 0
                    local fh = (okH and h) or 0
                    if fw >= 30 and fh >= 14 and fw > bestWidth then
                        bestWidth = fw
                        bestFrame = f
                    end
                end
            end
        end
        if bestFrame then
            return bestFrame
        end
    end

    return nil
end

local function CreateBadge(unit)
    local badge = CreateFrame("Frame", "ForeverRollPartyBadge_" .. unit, UIParent, BACKDROP_TPL)
    badge:SetSize(130, 18)
    badge:SetFrameStrata("MEDIUM")
    badge:EnableMouse(true)
    badge.unit = unit

    if badge.SetBackdrop then
        badge:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 1,
        })
    end

    local text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", badge, "CENTER", 0, 0)
    text:SetJustifyH("CENTER")
    badge.text = text

    badge:SetScript("OnEnter", function(self)
        if not GameTooltip or not GameTooltip.SetOwner then return end
        local name = Addon:GetUnitNameSafe(self.unit)
        if not name then return end
        local clean = Addon:StripRealm(name)
        local key = Addon:NormalizePlayerKey(name)
        local classFile = Addon:GetUnitClassFile(self.unit)
        local stats = PartyTracker.members[key]

        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(Addon:FormatPlayerName(clean, classFile) .. " - " .. Addon:L("PARTY_TT_TITLE"), 0.20, 0.84, 0.56)

        if not stats or (stats.totalChoices == 0 and stats.wins == 0 and stats.directLoot == 0) then
            GameTooltip:AddLine(Addon:L("PARTY_NO_ROLLS"), 0.75, 0.80, 0.88, true)
        else
            GameTooltip:AddLine(Addon:L("PARTY_TT_WINS", stats.wins), 0.20, 0.90, 0.52)
            if stats.directLoot > 0 then
                GameTooltip:AddLine(Addon:L("PARTY_TT_DIRECT", stats.directLoot), 0.75, 0.88, 0.96)
            end
            local tot = stats.totalChoices
            if tot >= 5 then
                GameTooltip:AddLine(
                    Addon:L(
                        "PARTY_TT_ROLLS",
                        stats.need, Pct(stats.need, tot),
                        stats.greed, Pct(stats.greed, tot),
                        stats.de, Pct(stats.de, tot),
                        stats.pass, Pct(stats.pass, tot)
                    ),
                    0.92, 0.94, 0.98, true
                )
            else
                -- a handful of rolls say nothing in percent
                GameTooltip:AddLine(Addon:L("PARTY_TT_ROLLS_FEW", stats.need, stats.greed, stats.de, stats.pass), 0.92, 0.94, 0.98, true)
            end
            if stats.rollCount > 0 then
                GameTooltip:AddLine(Addon:L("PARTY_TT_AVG", stats.rollSum / stats.rollCount), 0.55, 0.82, 0.98)
            end
        end
        GameTooltip:Show()
    end)
    badge:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)

    badge:Hide()
    return badge
end

-- keys of the other group members (names the client hides are skipped)
local function CurrentRosterKeys()
    local keys = {}
    for _, unit in ipairs(TRACKED_UNITS) do
        if unit ~= "player" and UnitExists and UnitExists(unit) then
            local name = Addon:GetUnitNameSafe(unit)
            if name then
                keys[Addon:NormalizePlayerKey(name)] = true
            end
        end
    end
    return keys
end

-- counters live in ForeverRollDB.partySession so a /reload keeps them
function PartyTracker:StartSession()
    Addon:EnsureDB()
    ForeverRollDB.partySession = { members = {}, roster = {}, savedAt = time and time() or 0 }
    self.members = ForeverRollDB.partySession.members
end

function PartyTracker:Initialize()
    if self.initialized or not CreateFrame then
        return
    end
    self.initialized = true
    Addon:EnsureDB()
    local saved = ForeverRollDB.partySession
    if type(saved) == "table" and type(saved.members) == "table" and type(saved.roster) == "table"
        and (time and time() or 0) - (saved.savedAt or 0) < RESTORE_MAX_AGE then
        self.restorable = saved
    end
    self:StartSession()
    for _, unit in ipairs(TRACKED_UNITS) do
        self.badges[unit] = CreateBadge(unit)
    end
    self:OnGroupRosterUpdate()
end

function PartyTracker:ResetSession(announce)
    self:StartSession()
    self:RefreshAll()
    if announce then
        Addon:Print(Addon:L("MSG_PARTY_RESET"))
    end
end

function PartyTracker:OnGroupRosterUpdate()
    self.frameCache = {}
    local numMembers = GetNumGroupMembers and GetNumGroupMembers() or 0
    local inGroup = numMembers > 0

    if not inGroup then
        self.wasInGroup = false
        self:RefreshAll()
        return
    end

    local roster = CurrentRosterKeys()
    if not self.wasInGroup then
        -- Joined a new party: reset session counters automatically, unless this is the group
        -- the saved counters belong to (/reload, relog)
        self.wasInGroup = true
        local saved = self.restorable
        self.restorable = nil
        local sameGroup = false
        if saved then
            for key in pairs(roster) do
                if saved.roster[key] then
                    sameGroup = true
                    break
                end
            end
        end
        if sameGroup then
            ForeverRollDB.partySession = saved
            self.members = saved.members
        else
            self:StartSession()
        end
    end
    if ForeverRollDB.partySession then
        ForeverRollDB.partySession.roster = roster
        ForeverRollDB.partySession.savedAt = time and time() or 0
    end

    self:RefreshAll()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.5, function()
            PartyTracker:RefreshAll()
        end)
        C_Timer.After(1.5, function()
            PartyTracker:RefreshAll()
        end)
    end
end

local function ApplyChoice(m, rollType, rollValue, sign)
    if rollType == "NEED" then
        m.need = m.need + sign
    elseif rollType == "GREED" then
        m.greed = m.greed + sign
    elseif rollType == "DE" then
        m.de = m.de + sign
    elseif rollType == "PASS" then
        m.pass = m.pass + sign
    else
        return
    end
    m.totalChoices = m.totalChoices + sign
    if rollValue and rollValue > 0 then
        m.rollSum = m.rollSum + sign * rollValue
        m.rollCount = m.rollCount + sign
    end
end

-- May run again for the same session when a late result line corrects a guess: the earlier
-- contribution is taken back first
function PartyTracker:RecordItemRollResult(session)
    if not session or session.isSimulated then
        return
    end
    for key, counted in pairs(session.partyCounted or {}) do
        local m = self.members[key]
        if m then
            ApplyChoice(m, counted.rollType, counted.rollValue, -1)
        end
    end
    if session.partyWinnerKey and self.members[session.partyWinnerKey] then
        local wm = self.members[session.partyWinnerKey]
        wm.wins = wm.wins - 1
    end
    session.partyCounted = {}
    session.partyWinnerKey = nil

    for _, p in ipairs(session.participants or {}) do
        local m = EnsureMember(p.name)
        if m then
            ApplyChoice(m, p.rollType, p.rollValue, 1)
            session.partyCounted[Addon:NormalizePlayerKey(p.name)] = { rollType = p.rollType, rollValue = p.rollValue }
        end
    end

    if session.outcome == "WON" and session.winner then
        local wm = EnsureMember(session.winner)
        if wm then
            wm.wins = wm.wins + 1
            session.partyWinnerKey = Addon:NormalizePlayerKey(session.winner)
        end
    end

    self:RefreshAll()
end

function PartyTracker:RecordDirectLoot(playerName)
    if not playerName then return end
    local m = EnsureMember(playerName)
    if m then
        m.directLoot = m.directLoot + 1
        self:RefreshAll()
    end
end

local BADGE_ICON = "|TInterface\\AddOns\\ForeverRoll\\Textures\\d100_body.tga:12:12|t"

-- compact by default: "[d100] 3 · 12 rolls"; percentages only on request (and in the tooltip from 5 rolls on)
function PartyTracker:BadgeLabel(stats, style)
    if not stats or (stats.totalChoices == 0 and stats.wins == 0) then
        return BADGE_ICON .. " |cff34d3990|r |cff94a3b8-|r"
    end
    if style == "PERCENT" then
        local tot = stats.totalChoices
        return format("|cff34d399%d|r | |cff38bdf8%s:%d%%|r |cfffbbf24%s:%d%%|r |cff94a3b8%s:%d%%|r", stats.wins,
            Addon:L("BADGE_LETTER_NEED"), Pct(stats.need, tot), Addon:L("BADGE_LETTER_GREED"), Pct(stats.greed, tot),
            Addon:L("BADGE_LETTER_PASS"), Pct(stats.pass, tot))
    elseif style == "WINS" then
        return format("%s |cff34d399%d|r", BADGE_ICON, stats.wins)
    end
    return format("%s |cff34d399%d|r |cff94a3b8·|r %s", BADGE_ICON, stats.wins, Addon:L("BADGE_ROLLS", stats.totalChoices))
end

function PartyTracker:UpdateBadge(unit)
    local badge = self.badges[unit]
    if not badge then return end

    local cfg = Addon:GetConfig()
    if not cfg.enabled or not cfg.showPartyCounters then
        badge:Hide()
        return
    end

    local numMembers = GetNumGroupMembers and GetNumGroupMembers() or 0
    local inRaid = IsInRaid and IsInRaid() or false
    if numMembers <= 0 or inRaid then
        badge:Hide()
        return
    end

    if unit == "player" and not cfg.showPlayerCounter then
        badge:Hide()
        return
    end

    if not UnitExists or not UnitExists(unit) then
        badge:Hide()
        return
    end

    local targetFrame = FindUnitFrame(unit)
    if not targetFrame then
        badge:Hide()
        return
    end

    local name = Addon:GetUnitNameSafe(unit)
    if not name then
        badge:Hide()
        return
    end
    local key = Addon:NormalizePlayerKey(name)
    local stats = self.members[key]

    local label = self:BadgeLabel(stats, cfg.badgeStyle)

    badge.text:SetText(label)
    local textW = badge.text.GetStringWidth and badge.text:GetStringWidth() or 96
    badge:SetSize(max(44, floor(textW + 12)), 18)

    local theme = Addon:GetTheme()
    if badge.SetBackdropColor then
        badge:SetBackdropColor(theme.bg[1], theme.bg[2], theme.bg[3], cfg.alpha or 0.92)
        badge:SetBackdropBorderColor(theme.border[1], theme.border[2], theme.border[3], 0.90)
    end

    local ox = cfg.partyCounterOffsetX or 6
    local oy = cfg.partyCounterOffsetY or 0
    if targetFrame.GetFrameStrata then
        badge:SetFrameStrata(targetFrame:GetFrameStrata() or "MEDIUM")
    end
    if targetFrame.GetFrameLevel then
        badge:SetFrameLevel((targetFrame:GetFrameLevel() or 5) + 10)
    end
    badge:ClearAllPoints()
    if cfg.partyCounterSide == "LEFT" then
        badge:SetPoint("RIGHT", targetFrame, "LEFT", -ox, oy)
    else
        badge:SetPoint("LEFT", targetFrame, "RIGHT", ox, oy)
    end

    badge:Show()
end

function PartyTracker:RefreshAll()
    for _, unit in ipairs(TRACKED_UNITS) do
        self:UpdateBadge(unit)
    end
end

function PartyTracker:RefreshLocale()
    self:RefreshAll()
end
