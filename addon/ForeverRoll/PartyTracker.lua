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

-- allowed (optional) is the set of keys that may get an entry: the session is persisted, so a name from a chat line or a
-- loot message of somebody outside the group must not create anything (the table only ever grew)
local function EnsureMember(name, allowed)
    local key = Addon:NormalizePlayerKey(name)
    if not key or key == "" then
        return nil
    end
    if allowed and not allowed[key] then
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

-- A number read from a foreign frame. Forever hands out secret values there (the alpha of a unit frame out of range,
-- for instance): those must never be compared or calculated with, so they count as unknown.
local function Num(ok, v)
    v = ok and SafeRead(v) or nil
    return type(v) == "number" and v or nil
end

-- A frame is usable when it is shown, not faded out (some UI replacements hide the Blizzard frames by alpha), has a
-- body worth hanging a badge on and lies on the screen. What cannot be read is not held against the frame, except
-- its visibility.
local function UsableFrame(f)
    if type(f) ~= "table" or not f.IsVisible then return false end
    local ok, vis = pcall(f.IsVisible, f)
    if not ok or SafeRead(vis) ~= true then return false end
    if f.GetAlpha then
        local a = Num(pcall(f.GetAlpha, f))
        if a and a <= 0.05 then return false end
    end
    if f.GetLeft and f.GetRight and f.GetTop and f.GetBottom and f.GetEffectiveScale and UIParent and UIParent.GetWidth then
        local l, r = Num(pcall(f.GetLeft, f)), Num(pcall(f.GetRight, f))
        local t, b = Num(pcall(f.GetTop, f)), Num(pcall(f.GetBottom, f))
        local es = Num(pcall(f.GetEffectiveScale, f))
        local ues = Num(pcall(UIParent.GetEffectiveScale, UIParent))
        local uw, uh = Num(pcall(UIParent.GetWidth, UIParent)), Num(pcall(UIParent.GetHeight, UIParent))
        if l and r and t and b and es and ues and uw and uh then
            local sw, sh = uw * ues, uh * ues
            if r * es <= 0 or l * es >= sw or t * es <= 0 or b * es >= sh then return false end
        end
    end
    return true
end

-- The frame found for a unit is kept; it is searched again only when it is gone or the roster changed
-- (the search walks every click-cast frame, which must not happen for five units at every roll).
local function FindUnitFrame(unit)
    local cache = PartyTracker.frameCache
    local f = cache[unit]
    if f and UsableFrame(f) then
        return f
    end
    f = SearchUnitFrame(unit)
    cache[unit] = f
    return f
end

-- Unit frames of other UIs by their well-known names (the main player frame of ElvUI, Shadowed Unit Frames, oUF layouts)
local PLAYER_FRAME_NAMES = { "ElvUF_Player", "SUFUnitplayer", "oUF_Player" }

-- Universal fallback for FlareUI / ElvUI / Cell / Grid2 / oUF / VuhDo through the click-cast list. Their frames carry
-- the unit as a field (fuiUnit, displayedUnit, unit) or as the "unit" attribute. The widest matching visible frame wins
-- so that portraits and sub-buttons never override the main unit bar. Nothing here changes a foreign frame.
local function SearchClickCast(unit)
    if not _G.ClickCastFrames then return nil end
    local bestFrame, bestWidth = nil, 0
    for f, enabled in pairs(_G.ClickCastFrames) do
        if enabled and UsableFrame(f) then
            local fUnit = SafeRead(f.fuiUnit) or SafeRead(f.displayedUnit) or SafeRead(f.unit)
            if not fUnit and f.GetAttribute then
                local ok, attr = pcall(f.GetAttribute, f, "unit")
                if ok then fUnit = SafeRead(attr) end
            end
            if fUnit == unit then
                local fw, fh = Num(pcall(f.GetWidth, f)), Num(pcall(f.GetHeight, f))
                if not fw or not fh then
                    -- size unknown: only when no frame of a known size fits
                    bestFrame = bestFrame or f
                elseif fw >= 30 and fh >= 14 and fw > bestWidth then
                    bestWidth = fw
                    bestFrame = f
                end
            end
        end
    end
    return bestFrame
end

local function SearchCompactParty(unit)
    for i = 1, 5 do
        local cf = _G["CompactPartyFrameMember" .. i]
        if UsableFrame(cf) then
            local cfUnit = SafeRead(cf.displayedUnit) or SafeRead(cf.unit)
            if cfUnit == unit then
                return cf
            end
        end
    end
    return nil
end

SearchUnitFrame = function(unit)
    if not _G then return nil end

    if unit == "player" then
        -- Blizzard's PlayerFrame (both clients), then the known replacement UIs, then the click-cast list; the
        -- compact party frame that shows the player comes last
        if UsableFrame(_G.PlayerFrame) then
            return _G.PlayerFrame
        end
        for _, name in ipairs(PLAYER_FRAME_NAMES) do
            local f = _G[name]
            if UsableFrame(f) then return f end
        end
        return SearchClickCast(unit) or SearchCompactParty(unit)
    end

    local idx = string.match(unit, "^party(%d+)$")
    if idx then
        -- 1. Classic PartyMemberFrame1..4
        local classicFrame = _G["PartyMemberFrame" .. idx]
        if UsableFrame(classicFrame) then
            return classicFrame
        end

        -- 2. Modern Dragonflight/Retail/Forever PartyFrame.MemberFrame1..4
        if PartyFrame then
            local modernFrame = PartyFrame["MemberFrame" .. idx]
            if UsableFrame(modernFrame) then
                return modernFrame
            end
        end
    end

    -- 3. Raid-style party frames (CompactPartyFrameMember1..5), 4. click-cast frames of replacement UIs
    return SearchCompactParty(unit) or SearchClickCast(unit)
end

-- the lines of the badge tooltip (party members and the own balance share them)
local function FillStatsTooltip(stats, emptyKey)
    if not stats or (stats.totalChoices == 0 and stats.wins == 0 and stats.directLoot == 0) then
        GameTooltip:AddLine(Addon:L(emptyKey), 0.75, 0.80, 0.88, true)
        return
    end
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

local function BadgeEnter(self)
    if not GameTooltip or not GameTooltip.SetOwner then return end
    local name = Addon:GetUnitNameSafe(self.unit)
    if not name then return end
    local clean = Addon:StripRealm(name)
    local key = Addon:NormalizePlayerKey(name)
    local classFile = Addon:GetUnitClassFile(self.unit)
    local stats = PartyTracker.members[key]
    local own = self.unit == "player"

    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(Addon:FormatPlayerName(clean, classFile) .. " - " .. Addon:L(own and "OWN_TT_TITLE" or "PARTY_TT_TITLE"), 0.20, 0.84, 0.56)
    FillStatsTooltip(stats, own and "OWN_NO_ROLLS" or "PARTY_NO_ROLLS")
    if own then
        GameTooltip:AddLine(Addon:L("OWN_TT_CLICK"), 0.58, 0.64, 0.72, true)
        if self.movable then
            GameTooltip:AddLine(Addon:L("OWN_TT_DRAG"), 0.98, 0.75, 0.14, true)
        end
    end
    GameTooltip:Show()
end

local function BadgeLeave()
    if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
end

-- own badge: a click opens the history (not right after a drag of the free badge)
local function BadgeMouseUp(self, button)
    if self.unit ~= "player" or button ~= "LeftButton" then return end
    if self.dragEndedAt and GetTime and GetTime() - self.dragEndedAt < 0.2 then return end
    if Addon.HistoryUI and Addon.HistoryUI.Toggle then Addon.HistoryUI:Toggle() end
end

-- the free own badge (no unit frame found) can be moved while Edit Mode or /fr move is on
local function BadgeDragStart(self)
    if self.movable then
        self.moving = true
        self:StartMoving()
    end
end

local function BadgeDragStop(self)
    if not self.moving then return end
    self.moving = nil
    self:StopMovingOrSizing()
    self.dragEndedAt = GetTime and GetTime() or 0
    local point, _, relPoint, x, y = self:GetPoint(1)
    if point then
        Addon:GetConfig().ownBalancePoint = { point = point, relPoint = relPoint or point, x = x or 0, y = y or 0 }
    end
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

    badge:SetScript("OnEnter", BadgeEnter)
    badge:SetScript("OnLeave", BadgeLeave)
    if unit == "player" then
        badge:SetMovable(true)
        badge:SetClampedToScreen(true)
        badge:RegisterForDrag("LeftButton")
        badge:SetScript("OnDragStart", BadgeDragStart)
        badge:SetScript("OnDragStop", BadgeDragStop)
        badge:SetScript("OnMouseUp", BadgeMouseUp)
    end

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

-- A session that is taken over after a /reload only keeps the players that are in the group now: it is written into the
-- SavedVariables, so nothing may pile up in it over the evening. The own character always stays (the own balance of the
-- last dungeon stays readable alone).
local function PruneMembers(members, roster)
    if type(members) ~= "table" then return end
    local keep = roster or CurrentRosterKeys()
    local own = Addon:GetPlayerName()
    local ownKey = own and Addon:NormalizePlayerKey(own) or nil
    for key in pairs(members) do
        if not keep[key] and key ~= ownKey then members[key] = nil end
    end
end

-- who may get an entry: a player of the group right now (a raid included), or the own character
local function MemberKeys()
    local keys = {}
    local own = Addon:GetPlayerName()
    if own then keys[Addon:NormalizePlayerKey(own)] = true end
    local num = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if num > 0 then
        local prefix = (IsInRaid and IsInRaid()) and "raid" or "party"
        for i = 1, num do
            local unit = prefix .. i
            if UnitExists and UnitExists(unit) then
                local name = Addon:GetUnitNameSafe(unit)
                if name then keys[Addon:NormalizePlayerKey(name)] = true end
            end
        end
    end
    return keys
end

-- Counters live in ForeverRollDB.partySession so a /reload keeps them. The session is the one of the last group: it
-- starts when a new group is joined (and after /fr resetparty) and goes on being shown after the group is left, also
-- alone, so the own balance of the last dungeon stays readable. After a /reload or a relog it is taken up again when it
-- is younger than RESTORE_MAX_AGE (the clock runs from the last roster event); an older one is dropped.
function PartyTracker:StartSession()
    Addon:EnsureDB()
    ForeverRollDB.partySession = { members = {}, roster = {}, savedAt = time and time() or 0 }
    self.members = ForeverRollDB.partySession.members
end

local function OnEditModeChanged()
    PartyTracker:RefreshAll()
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
    if Addon.EditMode then
        Addon.EditMode:OnChange(OnEditModeChanged)
    end
    self:HookUnitTooltip()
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
        -- first look after the start and not in a group: the saved session goes on (the saved roster is kept, so a
        -- group that turns out to be the same one later still matches)
        local saved = self.restorable
        if saved and not self.soloRestored then
            self.soloRestored = true
            ForeverRollDB.partySession = saved
            self.members = saved.members
        end
        if ForeverRollDB.partySession then
            ForeverRollDB.partySession.savedAt = time and time() or 0
        end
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
            -- a session taken over after a /reload may hold players who left meanwhile: it only keeps this group
            PruneMembers(self.members, roster)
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

    local allowed = MemberKeys()
    for _, p in ipairs(session.participants or {}) do
        local m = EnsureMember(p.name, allowed)
        if m then
            ApplyChoice(m, p.rollType, p.rollValue, 1)
            session.partyCounted[Addon:NormalizePlayerKey(p.name)] = { rollType = p.rollType, rollValue = p.rollValue }
        end
    end

    if session.outcome == "WON" and session.winner then
        local wm = EnsureMember(session.winner, allowed)
        if wm then
            wm.wins = wm.wins + 1
            session.partyWinnerKey = Addon:NormalizePlayerKey(session.winner)
        end
    end

    self:RefreshAll()
end

function PartyTracker:RecordDirectLoot(playerName)
    if not playerName then return end
    local m = EnsureMember(playerName, MemberKeys())
    if m then
        m.directLoot = m.directLoot + 1
        self:RefreshAll()
    end
end

local BADGE_ICON = "|TInterface\\AddOns\\ForeverRoll\\Textures\\d100_body.tga:12:12|t"

-- compact by default: "[d100] 3 · 12 rolls"; percentages only on request (and in the tooltip from 5 rolls on)
function PartyTracker:BadgeLabel(stats, style)
    local wins = stats and tonumber(stats.wins) or 0
    local tot = stats and tonumber(stats.totalChoices) or 0
    if not stats or (tot == 0 and wins == 0) then
        return BADGE_ICON .. " |cff34d3990|r |cff94a3b8-|r"
    end
    if style == "PERCENT" then
        local need = tonumber(stats.need) or 0
        local greed = tonumber(stats.greed) or 0
        local pass = tonumber(stats.pass) or 0
        return format("|cff34d399%d|r | |cff38bdf8%s:%d%%|r |cfffbbf24%s:%d%%|r |cff94a3b8%s:%d%%|r", wins,
            Addon:L("BADGE_LETTER_NEED"), Pct(need, tot), Addon:L("BADGE_LETTER_GREED"), Pct(greed, tot),
            Addon:L("BADGE_LETTER_PASS"), Pct(pass, tot))
    elseif style == "WINS" then
        return format("%s |cff34d399%d|r", BADGE_ICON, wins)
    elseif style == "WINS_ROLLS_SHORT" then
        -- the same numbers without the word: a narrower badge
        return format("%s |cff34d399%d|r |cff94a3b8·|r %d", BADGE_ICON, wins, tot)
    end
    return format("%s |cff34d399%d|r |cff94a3b8·|r %s", BADGE_ICON, wins, Addon:L("BADGE_ROLLS", tot))
end

-- size, colours and text of a badge
local function StyleBadge(badge, cfg, stats)
    badge.text:SetText(PartyTracker:BadgeLabel(stats, cfg.badgeStyle))
    local textW = badge.text.GetStringWidth and badge.text:GetStringWidth() or 96
    badge:SetSize(max(44, floor(textW + 12)), 18)

    local theme = Addon:GetTheme()
    if badge.SetBackdropColor then
        local bgc = theme.badgeBg or theme.bg -- a light card theme keeps the small counter dark (its text is light)
        badge:SetBackdropColor(bgc[1], bgc[2], bgc[3], cfg.alpha or 0.92)
        badge:SetBackdropBorderColor(theme.border[1], theme.border[2], theme.border[3], 0.90)
    end
end

-- Hangs the badge next to a unit frame with SetPoint only (no SetParent, nothing on the foreign frame). A frame that
-- refuses the anchor (protected, dependent) is skipped: the badge hides instead of standing in the wrong place.
local function PlaceBesideFrame(badge, targetFrame, cfg)
    local ox = cfg.partyCounterOffsetX or 6
    local oy = cfg.partyCounterOffsetY or 0
    if targetFrame.GetFrameStrata then
        local ok, strata = pcall(targetFrame.GetFrameStrata, targetFrame)
        badge:SetFrameStrata(ok and strata or "MEDIUM")
    end
    if targetFrame.GetFrameLevel then
        local ok, level = pcall(targetFrame.GetFrameLevel, targetFrame)
        badge:SetFrameLevel(((ok and level) or 5) + 10)
    end
    badge:ClearAllPoints()
    local ok
    if cfg.partyCounterSide == "LEFT" then
        ok = pcall(badge.SetPoint, badge, "RIGHT", targetFrame, "LEFT", -ox, oy)
    else
        ok = pcall(badge.SetPoint, badge, "LEFT", targetFrame, "RIGHT", ox, oy)
    end
    return ok
end

local function Positioning()
    return (Addon.EditMode and Addon.EditMode:IsActive())
        or (Addon.RollStageUI and Addon.RollStageUI.moveMode) or false
end

function PartyTracker:UpdateBadge(unit)
    local badge = self.badges[unit]
    if not badge then return end
    if unit == "player" then
        return self:UpdateOwnBadge(badge)
    end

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
    StyleBadge(badge, cfg, self.members[key])
    if PlaceBesideFrame(badge, targetFrame, cfg) then
        badge:Show()
    else
        badge:Hide()
    end
end

-- Own session balance (own option, on by default): next to the own unit frame, alone, in a party and in a raid.
-- Without any unit frame to hang on (a UI that none of the searches knows) the badge is a small free plaque: it stands
-- where the player put it in Edit Mode or after /fr move and is hidden as long as it was never placed.
function PartyTracker:UpdateOwnBadge(badge)
    local cfg = Addon:GetConfig()
    badge.movable = false
    if not cfg.enabled or not cfg.showOwnBalance then
        badge:Hide()
        return
    end
    local name = Addon:GetUnitNameSafe("player")
    if not name then
        badge:Hide()
        return
    end
    StyleBadge(badge, cfg, self.members[Addon:NormalizePlayerKey(name)])

    local targetFrame = FindUnitFrame("player")
    if targetFrame then
        if PlaceBesideFrame(badge, targetFrame, cfg) then
            badge:Show()
        else
            badge:Hide()
        end
        return
    end

    local pt = cfg.ownBalancePoint
    local positioning = Positioning()
    if type(pt) ~= "table" and not positioning then
        badge:Hide()
        return
    end
    badge:SetFrameStrata("MEDIUM")
    badge:ClearAllPoints()
    local ok
    if type(pt) == "table" and pt.point then
        ok = pcall(badge.SetPoint, badge, pt.point, UIParent, pt.relPoint or pt.point, pt.x or 0, pt.y or 0)
    else
        ok = pcall(badge.SetPoint, badge, "CENTER", UIParent, "CENTER", 0, -160)
    end
    badge.movable = positioning
    if ok then badge:Show() else badge:Hide() end
end

-- keys that make "is this unit in my group" true without asking the client about a secret value
local function InMyGroup(unit)
    if type(unit) ~= "string" then return false end
    if unit == "player" or unit:find("^party%d+$") or unit:find("^raid%d+$") then return true end
    if UnitInRaid and IsInRaid and IsInRaid() then
        local ok, idx = pcall(UnitInRaid, unit)
        return ok and SafeRead(idx) ~= nil and SafeRead(idx) ~= false
    end
    if UnitInParty then
        local ok, inParty = pcall(UnitInParty, unit)
        return ok and SafeRead(inParty) == true
    end
    return false
end

-- "ForeverRoll: <counter>" in the unit tooltip of a group member (the plaques do not exist in a raid). Only with a
-- counter, only for members of the own group, raid and party by their own option.
local function FindGroupUnitByGUID(guid)
    if type(guid) ~= "string" or guid == "" or not UnitGUID then return nil end
    local okSelf, selfGuid = pcall(UnitGUID, "player")
    if okSelf and SafeRead(selfGuid) == guid then return "player" end
    local num = GetNumGroupMembers and tonumber(SafeRead(GetNumGroupMembers())) or 0
    if num <= 0 then return nil end
    local prefix = (IsInRaid and SafeRead(IsInRaid())) and "raid" or "party"
    local limit = prefix == "party" and 4 or num
    for i = 1, limit do
        local u = prefix .. i
        local ok, g = pcall(UnitGUID, u)
        if ok and SafeRead(g) == guid then return u end
    end
    return nil
end

local function ResolveTooltipUnit(tooltip, data)
    if tooltip and tooltip.GetUnit then
        local okU, _, unit = pcall(tooltip.GetUnit, tooltip)
        unit = okU and SafeRead(unit) or nil
        if type(unit) == "string" and unit ~= "" then return unit end
    end
    if type(data) == "table" then
        local unit = SafeRead(data.unit)
        if type(unit) == "string" and unit ~= "" then return unit end
        local guid = SafeRead(data.guid)
        if type(guid) == "string" and guid ~= "" then
            if UnitTokenFromGUID then
                local okT, tok = pcall(UnitTokenFromGUID, guid)
                tok = okT and SafeRead(tok) or nil
                if type(tok) == "string" and tok ~= "" then return tok end
            end
            return FindGroupUnitByGUID(guid)
        end
    end
    return nil
end

function PartyTracker:AddUnitTooltipLine(tooltip, data)
    if tooltip ~= GameTooltip or not tooltip.AddLine then return end
    local cfg = Addon:GetConfig()
    if not cfg.enabled then return end
    local numMembers = GetNumGroupMembers and tonumber(SafeRead(GetNumGroupMembers())) or 0
    if numMembers <= 0 then return end
    local inRaid = IsInRaid and SafeRead(IsInRaid()) and true or false
    if inRaid and not cfg.raidTooltip then return end
    if not inRaid and not cfg.partyTooltip then return end

    local unit = ResolveTooltipUnit(tooltip, data)
    if not InMyGroup(unit) then return end
    local name = Addon:GetUnitNameSafe(unit)
    if not name then return end
    local stats = self.members[Addon:NormalizePlayerKey(name)]
    if not stats then return end
    local wins = tonumber(stats.wins) or 0
    local tot = tonumber(stats.totalChoices) or 0
    if tot == 0 and wins == 0 then return end
    local label = self:BadgeLabel(stats, cfg.badgeStyle)
    -- show Need% directly in the unit hover tooltip while keeping the badge itself compact
    if tot > 0 and cfg.badgeStyle ~= "PERCENT" then
        local need = tonumber(stats.need) or 0
        label = label .. format(" |cff94a3b8·|r |cff38bdf8%s|r", Addon:L("RAID_TT_NEED", Pct(need, tot)))
    end
    tooltip:AddLine(Addon:L("RAID_TT_LINE", label), 0.92, 0.94, 0.98)
end

local function OnUnitTooltip(tooltip, data)
    pcall(PartyTracker.AddUnitTooltipLine, PartyTracker, tooltip, data)
end

-- one hook for the lifetime of the addon. Both clients ship TooltipDataProcessor (Blizzard_SharedXMLGame/Tooltip/
-- TooltipDataHandler.lua) and Blizzard itself adds its unit rules with it; the script OnTooltipSetUnit (Era's
-- GameTooltip.xml) is only the fallback when the processor is missing, never both (the line would stand twice).
function PartyTracker:HookUnitTooltip()
    if self.tooltipHooked then return end
    local TDP = _G.TooltipDataProcessor
    local unitType = _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Unit
    if TDP and TDP.AddTooltipPostCall and unitType ~= nil then
        self.tooltipHooked = pcall(TDP.AddTooltipPostCall, unitType, OnUnitTooltip) and "PROCESSOR" or nil
    end
    if not self.tooltipHooked and GameTooltip and GameTooltip.HookScript then
        self.tooltipHooked = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", OnUnitTooltip) and "SCRIPT" or nil
    end
end

function PartyTracker:RefreshAll()
    for _, unit in ipairs(TRACKED_UNITS) do
        self:UpdateBadge(unit)
    end
end

function PartyTracker:RefreshLocale()
    self:RefreshAll()
end
