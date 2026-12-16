local _, Addon = ...

-- Package 7: the small extras of the second audit.
--   Q1 LootAddons  which other loot addon shows its own roll windows (options page "General", /fr status)
--   Q2 Tour        three hint cards on the first start (again: /fr intro or the button on "General")
--   Q3 Broker      session balance as a LibDataBroker text (Titan Panel, ElvUI datatexts ...), only when LDB exists
--   Q7 Gold        gold collected in a run (own share, without vendor, trade and mail) and /fr split
--   Q8 Share       the settings as a text to give to a friend, and back (checked before anything is applied)
--   Q9 Speech      text-to-speech for own wins (off by default)
-- Nothing here rolls, passes or posts: every action is a click or a typed command of the player.

local CreateFrame = CreateFrame
local floor, format, tinsert, concat, sort, lower = math.floor, string.format, table.insert, table.concat, table.sort, string.lower

local function IsLoaded(name)
    local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return f and f(name) and true or false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Q1: other loot addons
-- ---------------------------------------------------------------------------------------------------------------------
local LootAddons = {}
Addon.LootAddons = LootAddons

-- ElvUI keeps its loot roll switch in E.private.general.lootRoll (read only, never written)
local function ElvUIRolls()
    local e = _G.ElvUI
    local E = type(e) == "table" and e[1]
    local p = type(E) == "table" and E.private
    local g = type(p) == "table" and p.general
    if type(g) ~= "table" or g.lootRoll == nil then return nil end
    return g.lootRoll and true or false
end

-- { name, state }: state FLARE_ON | FLARE_IDLE | ROLLS | IDLE | LOADED
function LootAddons:List()
    local out = {}
    if Addon:IsFlareUILoaded() then
        local on = Addon:ItemCardsSuppressed() or Addon:IsFlareUILootRollsActive()
        out[#out + 1] = { name = "FlareUI", state = on and "FLARE_ON" or "FLARE_IDLE" }
    end
    if IsLoaded("ElvUI") then
        local r = ElvUIRolls()
        out[#out + 1] = { name = "ElvUI", state = r == nil and "LOADED" or (r and "ROLLS" or "IDLE") }
    end
    for _, n in ipairs({ "XLoot_Group", "XLootGroup" }) do
        if IsLoaded(n) then
            out[#out + 1] = { name = "XLoot", state = "ROLLS" }
            break
        end
    end
    return out
end

function LootAddons:Text()
    local list = self:List()
    if #list == 0 then return Addon:L("LOOTADDONS_NONE") end
    local lines = { Addon:L("LOOTADDONS_HEAD") }
    for _, a in ipairs(list) do
        lines[#lines + 1] = Addon:L("LOOTADDONS_LINE", a.name, Addon:L("LOOTADDON_" .. a.state))
    end
    return concat(lines, "\n")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Q2: first-start tour
-- ---------------------------------------------------------------------------------------------------------------------
local Tour = { step = 1, autoTried = false }
Addon.Tour = Tour

local STEPS = {
    { text = "TOUR_1", act = "TOUR_ACT_1", run = function()
        if Addon.RollStageUI and Addon.RollStageUI.ToggleMoveMode then Addon.RollStageUI:ToggleMoveMode() end
    end },
    { text = "TOUR_2", act = "TOUR_ACT_2", run = function() if Addon.ConfigUI then Addon.ConfigUI:Open("general") end end },
    { text = "TOUR_3", act = "TOUR_ACT_3", run = function() if Addon.ConfigUI then Addon.ConfigUI:Open() end end },
}
Tour.STEPS = STEPS

function Tour:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "ForeverRollTourFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(400, 176)
    f:SetPoint("TOP", UIParent, "TOP", 0, -140)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.96)
        f:SetBackdropBorderColor(0.20, 0.83, 0.60, 0.95)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 16, -14)
    f.counter = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.counter:SetPoint("TOPRIGHT", -16, -18)
    f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.body:SetPoint("TOPLEFT", 16, -44)
    f.body:SetWidth(368)
    f.body:SetJustifyH("LEFT")
    f.body:SetJustifyV("TOP")
    f.act = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.act:SetSize(150, 24)
    f.act:SetPoint("BOTTOMLEFT", 16, 14)
    f.act:SetScript("OnClick", function() local s = STEPS[Tour.step] if s then s.run() end end)
    f.close = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.close:SetSize(100, 24)
    f.close:SetPoint("BOTTOMRIGHT", -16, 14)
    f.close:SetScript("OnClick", function() Tour:Finish() end)
    f.next = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.next:SetSize(100, 24)
    f.next:SetPoint("RIGHT", f.close, "LEFT", -6, 0)
    f.next:SetScript("OnClick", function() Tour:Next() end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "ForeverRollTourFrame") end
    f:SetScript("OnHide", function() Tour:MarkDone() end) -- ESC counts as "seen"
    self.frame = f
    return f
end

function Tour:Render()
    local f = self.frame
    if not f then return end
    local s = STEPS[self.step]
    f.title:SetText("|cff34d399" .. Addon:L("INTRO_TITLE") .. "|r")
    f.counter:SetText(Addon:L("TOUR_STEP", self.step, #STEPS))
    f.body:SetText(Addon:L(s.text))
    f.act:SetText(Addon:L(s.act))
    f.close:SetText(Addon:L("TOUR_CLOSE"))
    f.next:SetText(Addon:L(self.step < #STEPS and "TOUR_NEXT" or "TOUR_DONE"))
end

function Tour:Start()
    self.step = 1
    self:Build()
    self:Render()
    self.frame:Show()
end

function Tour:Next()
    if self.step >= #STEPS then return self:Finish() end
    self.step = self.step + 1
    self:Render()
end

function Tour:MarkDone() Addon:GetConfig().tourDone = true end

function Tour:Finish()
    self:MarkDone()
    if self.frame then self.frame:Hide() end
end

-- once per session, a few seconds after the first world entry; never in combat or in an instance
function Tour:MaybeAuto()
    if self.autoTried then return end
    self.autoTried = true
    if not (C_Timer and C_Timer.After) then return end
    C_Timer.After(8, function()
        local cfg = Addon:GetConfig()
        if cfg.tourDone or not cfg.enabled then return end
        if InCombatLockdown and InCombatLockdown() then return end
        if IsInInstance and IsInInstance() then return end
        Tour:Start()
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Q3: LibDataBroker text
-- ---------------------------------------------------------------------------------------------------------------------
local Broker = {}
Addon.Broker = Broker

function Broker:OwnStats()
    local pt = Addon.PartyTracker
    local name = Addon:GetUnitNameSafe("player")
    local m = pt and name and pt.members and pt.members[Addon:NormalizePlayerKey(name)]
    return m and (m.wins or 0) or 0, m and (m.totalChoices or 0) or 0
end

function Broker:Text()
    local wins, rolls = self:OwnStats()
    return Addon:L("BROKER_TEXT", wins, rolls)
end

function Broker:Init()
    if self.obj then return true end
    local stub = _G.LibStub
    if not stub then return false end
    local ok, ldb = pcall(stub, "LibDataBroker-1.1", true)
    if not ok or type(ldb) ~= "table" or not ldb.NewDataObject then return false end
    self.obj = ldb:NewDataObject("ForeverRoll", {
        type = "data source",
        label = "ForeverRoll",
        icon = "Interface\\AddOns\\ForeverRoll\\Textures\\d100_body.tga",
        text = self:Text(),
        OnClick = function(_, button)
            if button == "RightButton" then
                if Addon.ConfigUI then Addon.ConfigUI:Toggle() end
            elseif Addon.HistoryUI then
                Addon.HistoryUI:Toggle()
            end
        end,
        OnTooltipShow = function(tt)
            if not tt or not tt.AddLine then return end
            local wins, rolls = Broker:OwnStats()
            tt:AddLine("|cff34d399ForeverRoll|r")
            tt:AddLine(Addon:L("BROKER_TT_SESSION", wins, rolls), 1, 1, 1)
            tt:AddLine(Addon:L("BROKER_TT_CLICK"), 0.6, 0.65, 0.72)
        end,
    })
    return self.obj ~= nil
end

function Broker:Update()
    if self.obj then self.obj.text = self:Text() end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Q9: speech for own wins
-- ---------------------------------------------------------------------------------------------------------------------
local Speech = { last = -100 }
Addon.Speech = Speech

function Speech:Win(session)
    local cfg = Addon:GetConfig()
    if not cfg.speakWins or not session then return false end
    if not (C_VoiceChat and C_VoiceChat.SpeakText) then return false end
    local now = (GetTime and GetTime()) or 0
    if now - self.last < 2 then return false end -- mass loot: one sentence at a time
    self.last = now
    local item = (type(session.itemLink) == "string" and session.itemLink:match("%[(.-)%]")) or session.itemName or "?"
    local tts = C_TTSSettings
    local voice = 0
    if tts and tts.GetVoiceOptionID then
        local ok, v = pcall(tts.GetVoiceOptionID, (Enum and Enum.TtsVoiceType and Enum.TtsVoiceType.Standard) or 0)
        if ok and type(v) == "number" then voice = v end
    end
    local rate = tts and tts.GetSpeechRate and tonumber(tts.GetSpeechRate()) or 0
    local volume = tts and tts.GetSpeechVolume and tonumber(tts.GetSpeechVolume()) or 100
    return (pcall(C_VoiceChat.SpeakText, voice, Addon:L("SPEAK_WIN", item), rate, volume, false))
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Q7: gold collected in a run, /fr split
-- ---------------------------------------------------------------------------------------------------------------------
local Gold = { busy = {} }
Addon.Gold = Gold

function Gold:OnMoney()
    if not GetMoney then return end
    local now = GetMoney()
    local before = self.last
    self.last = now
    if type(before) ~= "number" or type(now) ~= "number" then return end
    local delta = now - before
    if delta <= 0 or next(self.busy) then return end -- vendor, trade and mail are not loot
    local run = Addon.Recap and Addon.Recap.insideRun
    if type(run) ~= "table" then return end
    run.moneyGained = (tonumber(run.moneyGained) or 0) + delta
end

-- "412g 50s 3c", "412g", "412.5g", "1000" (= copper). nil when nothing readable.
function Gold.Parse(text)
    text = lower(tostring(text or "")):gsub(",", ".")
    local total, any = 0, false
    for num, unit in text:gmatch("(%d+%.?%d*)%s*([gsck]?)") do
        local n = tonumber(num)
        if n then
            any = true
            if unit == "g" then total = total + n * 10000
            elseif unit == "s" then total = total + n * 100
            else total = total + n end
        end
    end
    if not any or total <= 0 then return nil end
    return floor(total + 0.5)
end

function Gold:Slash(arg)
    arg = (tostring(arg or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    local people = tonumber(arg:match("%s(%d+)%s*$") or "")
    local amountText = people and arg:gsub("%s%d+%s*$", "") or arg
    local copper = Gold.Parse(amountText)
    if not people then
        people = (GetNumGroupMembers and GetNumGroupMembers()) or 0
        if people < 1 then people = 1 end
    end
    if not copper or people < 1 or people > 40 then
        Addon:Print(Addon:L("SPLIT_USAGE"))
        return nil
    end
    local each = floor(copper / people)
    Addon:Print(Addon:L("SPLIT_RESULT", Addon:FormatMoney(copper), people, Addon:FormatMoney(each)))
    return each
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Q8: share settings as text
-- ---------------------------------------------------------------------------------------------------------------------
local Share = {}
Addon.Share = Share

-- not shared: internal state, positions and the "seen" flags
local SKIP = { schemaVersion = true, contextMigrated = true, groupModeFilter = true, flareUIAsked = true, tourDone = true,
    stagePoint = true, feedPoint = true, actionPoint = true, ownBalancePoint = true, tournamentPoint = true, minimapAngle = true, customAccent = true }
local SUBTABLES = { contextModes = true, soundChoices = true }
Share.SKIP = SKIP

local function Esc(s) return (tostring(s):gsub("[%%;=:]", function(c) return format("%%%02X", c:byte()) end)) end
local function Unesc(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
local function Sum(s)
    local n = 0
    for i = 1, #s do n = (n * 31 + s:byte(i)) % 65521 end
    return format("%04x", n)
end

local function Encode(v)
    local t = type(v)
    if t == "boolean" then return "b" .. (v and "1" or "0") end
    if t == "number" then return "n" .. tostring(v) end
    if t == "string" then return "s" .. Esc(v) end
    return nil
end

local function Decode(s)
    local t, rest = s:sub(1, 1), s:sub(2)
    if t == "b" then
        if rest == "1" then return true elseif rest == "0" then return false end
        return nil
    elseif t == "n" then
        local n = tonumber(rest)
        if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
        return nil
    elseif t == "s" then
        return Unesc(rest)
    end
    return nil
end

-- the shareable keys: "theme", "contextModes.RAID", ... sorted
function Share:Keys()
    local keys = {}
    for k, v in pairs(Addon.DEFAULT_CONFIG) do
        if not SKIP[k] then
            if SUBTABLES[k] and type(v) == "table" then
                for sub in pairs(v) do keys[#keys + 1] = k .. "." .. sub end
            elseif type(v) ~= "table" then
                keys[#keys + 1] = k
            end
        end
    end
    sort(keys)
    return keys
end

local function Get(cfg, key)
    local a, b = key:match("^(.-)%.(.+)$")
    if a then return type(cfg[a]) == "table" and cfg[a][b] or nil end
    return cfg[key]
end

local function Put(cfg, key, value)
    local a, b = key:match("^(.-)%.(.+)$")
    if a then
        if type(cfg[a]) ~= "table" then cfg[a] = {} end
        cfg[a][b] = value
    else
        cfg[key] = value
    end
end

function Share:Export()
    local cfg = Addon:GetConfig()
    local parts = {}
    for _, key in ipairs(self:Keys()) do
        local v = Get(cfg, key)
        if v == nil then v = Get(Addon.DEFAULT_CONFIG, key) end
        local e = Encode(v)
        if e then parts[#parts + 1] = key .. "=" .. e end
    end
    local body = concat(parts, ";")
    return "FR1:" .. body .. ":" .. Sum(body)
end

-- { changes = { {key, value} ... }, ignored = n } or nil, "BAD"
function Share:Parse(text)
    text = tostring(text or ""):gsub("%s+", "")
    local body, sum = text:match("^FR1:(.*):(%x%x%x%x)$")
    if not body or Sum(body) ~= lower(sum) then return nil, "BAD" end
    local known = {}
    for _, k in ipairs(self:Keys()) do known[k] = true end
    local cfg = Addon:GetConfig()
    local changes, ignored = {}, 0
    for entry in body:gmatch("[^;]+") do
        local key, enc = entry:match("^([%w_%.]+)=(.+)$")
        local value = enc and Decode(enc)
        local def = key and Get(Addon.DEFAULT_CONFIG, key)
        if not key or not known[key] or value == nil or type(value) ~= type(def) then
            ignored = ignored + 1
        elseif Get(cfg, key) ~= value then
            changes[#changes + 1] = { key = key, value = value }
        end
    end
    return { changes = changes, ignored = ignored }
end

function Share:Apply(result)
    if not result then return 0 end
    local cfg = Addon:GetConfig()
    for _, c in ipairs(result.changes) do Put(cfg, c.key, c.value) end
    Addon:ApplyConfigEverywhere()
    return #result.changes
end

function Share:Build()
    if self.frame then return self.frame end
    local f = CreateFrame("Frame", "ForeverRollShareFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(520, 300)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    if f.SetBackdrop then
        f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.97)
        f:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("TOPLEFT", 16, -14)
    f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.hint:SetPoint("TOPLEFT", 16, -40)
    f.hint:SetWidth(488)
    f.hint:SetJustifyH("LEFT")
    local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 16, -66)
    sf:SetPoint("BOTTOMRIGHT", -36, 76)
    local eb = CreateFrame("EditBox", nil, sf)
    Addon:RegisterFocusBox(eb)
    eb:SetMultiLine(true)
    eb:SetAutoFocus(false)
    eb:SetFontObject(ChatFontNormal or GameFontHighlightSmall)
    eb:SetWidth(460)
    eb:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    eb:SetScript("OnTextChanged", function(_, user) if user then Share:Disarm() end end)
    sf:SetScrollChild(eb)
    f.edit = eb
    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("BOTTOMLEFT", 16, 48)
    f.status:SetWidth(488)
    f.status:SetJustifyH("LEFT")
    local function Btn(w, onClick)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(w, 24)
        b:SetScript("OnClick", onClick)
        return b
    end
    f.make = Btn(150, function() Share:FillExport() end)
    f.make:SetPoint("BOTTOMLEFT", 16, 14)
    f.check = Btn(170, function() Share:CheckOrApply() end)
    f.check:SetPoint("LEFT", f.make, "RIGHT", 6, 0)
    f.close = Btn(100, function() f:Hide() end)
    f.close:SetPoint("BOTTOMRIGHT", -16, 14)
    f:SetScript("OnHide", function()
        Share:Disarm()
        Addon:DropFocus(f) -- the share box must not keep the keyboard
    end)
    f:Hide()
    if UISpecialFrames then tinsert(UISpecialFrames, "ForeverRollShareFrame") end
    self.frame = f
    return f
end

function Share:Render()
    local f = self.frame
    f.title:SetText("|cff34d399" .. Addon:L("SHARE_TITLE") .. "|r")
    f.hint:SetText(Addon:L("SHARE_HINT"))
    f.make:SetText(Addon:L("SHARE_MAKE"))
    f.close:SetText(Addon:L("SHARE_CLOSE"))
    f.check:SetText(self.pending and Addon:L("SHARE_APPLY", #self.pending.changes) or Addon:L("SHARE_CHECK"))
end

function Share:Disarm()
    self.pending = nil
    if self.frame then self:Render() end
end

function Share:Show()
    self:Build()
    self.pending = nil
    self.frame.status:SetText("")
    self:Render()
    self.frame:Show()
end

function Share:FillExport()
    local f = self:Build()
    local text = self:Export()
    f.edit:SetText(text)
    f.edit:SetFocus()
    f.edit:HighlightText()
    self.pending = nil
    f.status:SetText(Addon:L("SHARE_COPY"))
    self:Render()
    return text
end

-- first click checks and tells what would change, the second one applies exactly that
function Share:CheckOrApply()
    local f = self:Build()
    if self.pending then
        local n = self:Apply(self.pending)
        self.pending = nil
        f.status:SetText(Addon:L("SHARE_DONE", n))
        Addon:Print(Addon:L("SHARE_DONE", n))
        self:Render()
        return n
    end
    local result = self:Parse(f.edit:GetText())
    if not result then
        f.status:SetText("|cfff87171" .. Addon:L("SHARE_BAD") .. "|r")
    elseif #result.changes == 0 then
        f.status:SetText(Addon:L("SHARE_SAME", result.ignored))
    else
        self.pending = result
        f.status:SetText(Addon:L("SHARE_PREVIEW", #result.changes, result.ignored))
    end
    self:Render()
    return nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- events and hooks (this file loads last: every module it hooks exists)
-- ---------------------------------------------------------------------------------------------------------------------
do
    local pt = Addon.PartyTracker
    if pt and pt.RefreshAll then
        local orig = pt.RefreshAll
        pt.RefreshAll = function(...)
            local r = orig(...)
            Broker:Update()
            return r
        end
    end

    local busyOn = { MERCHANT_SHOW = "MERCHANT", TRADE_SHOW = "TRADE", MAIL_SHOW = "MAIL" }
    local busyOff = { MERCHANT_CLOSED = "MERCHANT", TRADE_CLOSED = "TRADE", MAIL_CLOSED = "MAIL" }
    local ev = CreateFrame("Frame")
    for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED",
        "TRADE_SHOW", "TRADE_CLOSED", "MAIL_SHOW", "MAIL_CLOSED" }) do
        pcall(ev.RegisterEvent, ev, e)
    end
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_MONEY" then
            Gold:OnMoney()
        elseif busyOn[event] then
            Gold.busy[busyOn[event]] = true
        elseif busyOff[event] then
            Gold.busy[busyOff[event]] = nil
            if GetMoney then Gold.last = GetMoney() end -- what changed meanwhile was not loot
        else
            if GetMoney and Gold.last == nil then Gold.last = GetMoney() end
            Broker:Init()
            Broker:Update()
            if event == "PLAYER_ENTERING_WORLD" then Tour:MaybeAuto() end
        end
    end)
end
