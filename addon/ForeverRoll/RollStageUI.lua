local _, Addon = ...

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local pairs, ipairs, tostring, tonumber = pairs, ipairs, tostring, tonumber
local floor, max, min, cos, sin, rad = math.floor, math.max, math.min, math.cos, math.sin, math.rad
local format = string.format

local RollStageUI = {
    anchor = nil,
    cardPool = {},
    activeCards = {}, -- ordered list of visible card frames
    hideTimers = {},  -- [sessionId] = token
    minimapBtn = nil,
}
Addon.RollStageUI = RollStageUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

local ROLL_TAG_COLORS = {
    NEED = "|cff38bdf8",
    GREED = "|cfffbbf24",
    DE = "|cffc084fc",
    PASS = "|cff94a3b8",
}

local function GetRollLabel(rollType)
    if rollType == "NEED" then return Addon:L("ROLL_NEED")
    elseif rollType == "GREED" then return Addon:L("ROLL_GREED")
    elseif rollType == "DE" then return Addon:L("ROLL_DE")
    elseif rollType == "PASS" then return Addon:L("ROLL_PASS")
    end
    return "?"
end

local function CreateRollActionButton(parent, labelText, colorRgb, tooltipKey, rollChoice)
    local btn = CreateFrame("Button", nil, parent, BACKDROP_TPL)
    btn:SetSize(70, 22)
    if btn.SetBackdrop then
        btn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 8, edgeSize = 8,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
        btn:SetBackdropColor(colorRgb[1] * 0.25, colorRgb[2] * 0.25, colorRgb[3] * 0.25, 0.92)
        btn:SetBackdropBorderColor(colorRgb[1], colorRgb[2], colorRgb[3], 0.85)
    end

    local txt = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    txt:SetPoint("CENTER", btn, "CENTER", 0, 0)
    txt:SetText(labelText)
    btn.text = txt
    btn.baseColor = colorRgb
    btn.tooltipKey = tooltipKey
    btn.rollChoice = rollChoice

    btn:SetScript("OnEnter", function(self)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.text:GetText(), self.baseColor[1], self.baseColor[2], self.baseColor[3])
            if self:IsEnabled() then
                GameTooltip:AddLine(Addon:L(self.tooltipKey), 0.9, 0.92, 0.96, true)
            else
                local card = self:GetParent()
                local s = card and card.session
                local reasonCode = nil
                if s then
                    if self.rollChoice == 1 then reasonCode = s.reasonNeed
                    elseif self.rollChoice == 2 then reasonCode = s.reasonGreed
                    elseif self.rollChoice == 3 then reasonCode = s.reasonDisenchant
                    end
                end
                local reasonText = reasonCode and _G and _G["LOOT_ROLL_INELIGIBLE_REASON" .. tostring(reasonCode)]
                GameTooltip:AddLine(reasonText or Addon:L("BTN_UNAVAILABLE"), 0.95, 0.35, 0.35, true)
            end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)

    btn:SetScript("OnClick", function(self)
        local card = self:GetParent()
        -- a card that just slid into place under the mouse must not take a click meant for its neighbour
        if card and RollStageUI:IsClickLocked(card) then
            return
        end
        if card and card.session and card.session.rollID then
            Addon.RollEngine:CastLootRoll(card.session.rollID, self.rollChoice)
        end
    end)

    return btn
end

local function CreateCard(parent)
    local card = CreateFrame("Frame", nil, parent, BACKDROP_TPL)
    card:SetSize(360, 118)
    card:EnableMouse(true)

    if card.SetBackdrop then
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 12, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
    end

    -- Hover pauses auto-hide via card:IsMouseOver() in AttemptHide

    -- Close (X) button
    local closeBtn = CreateFrame("Button", nil, card)
    closeBtn:SetSize(16, 16)
    closeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -5, -5)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    closeTxt:SetPoint("CENTER", 0, 0)
    closeTxt:SetText("|cff94a3b8x|r")
    closeBtn:SetScript("OnClick", function()
        if card.session then
            RollStageUI:CloseCard(card.session.id)
        end
    end)
    closeBtn:SetScript("OnEnter", function(self)
        closeTxt:SetText("|cffffffffx|r")
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local pending = RollStageUI:IsPendingRealRoll(card)
            GameTooltip:SetText(Addon:L(pending and "BTN_CLOSE_PENDING" or "BTN_CLOSE"))
            GameTooltip:Show()
        end
    end)
    closeBtn:SetScript("OnLeave", function()
        closeTxt:SetText("|cff94a3b8x|r")
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    card.closeBtn = closeBtn

    -- Item Icon Button
    local iconBtn = CreateFrame("Button", nil, card, BACKDROP_TPL)
    iconBtn:SetSize(38, 38)
    iconBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
    if iconBtn.SetBackdrop then
        iconBtn:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 2,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
        iconBtn:SetBackdropColor(0, 0, 0, 0.8)
    end
    local iconTex = iconBtn:CreateTexture(nil, "ARTWORK")
    iconTex:SetPoint("TOPLEFT", 2, -2)
    iconTex:SetPoint("BOTTOMRIGHT", -2, 2)
    iconBtn.tex = iconTex
    iconBtn:SetScript("OnEnter", function(self)
        if not GameTooltip or not GameTooltip.SetOwner or not card.session then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if card.session.rollID and not card.session.isSimulated and GameTooltip.SetLootRollItem then
            pcall(GameTooltip.SetLootRollItem, GameTooltip, card.session.rollID)
        elseif card.session.itemLink and GameTooltip.SetHyperlink then
            pcall(GameTooltip.SetHyperlink, GameTooltip, card.session.itemLink)
        end
        GameTooltip:Show()
    end)
    iconBtn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    iconBtn:SetScript("OnClick", function()
        if card.session and card.session.itemLink and HandleModifiedItemClick then
            HandleModifiedItemClick(card.session.itemLink)
        end
    end)
    card.iconBtn = iconBtn

    -- Title & Subtitle
    local titleText = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleText:SetPoint("TOPLEFT", iconBtn, "TOPRIGHT", 8, -1)
    titleText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
    titleText:SetJustifyH("LEFT")
    titleText:SetWordWrap(false)
    card.titleText = titleText

    local subText = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subText:SetPoint("TOPLEFT", titleText, "BOTTOMLEFT", 0, -3)
    subText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
    subText:SetJustifyH("LEFT")
    subText:SetWordWrap(false)
    card.subText = subText

    -- Timer bar
    local timerBg = card:CreateTexture(nil, "BACKGROUND")
    timerBg:SetPoint("TOPLEFT", subText, "BOTTOMLEFT", 0, -4)
    timerBg:SetSize(200, 4)
    timerBg:SetColorTexture(0.15, 0.18, 0.25, 0.85)
    card.timerBg = timerBg

    local timerFill = card:CreateTexture(nil, "ARTWORK")
    timerFill:SetPoint("TOPLEFT", timerBg, "TOPLEFT", 0, 0)
    timerFill:SetSize(200, 4)
    timerFill:SetColorTexture(0.22, 0.74, 0.97, 0.95)
    card.timerFill = timerFill

    -- Animated d100 DiceWidget on the right
    local dice = Addon.DiceWidget:Create(card, 50)
    dice:SetPoint("TOPRIGHT", card, "TOPRIGHT", -14, -14)
    card.dice = dice

    -- Replacement Roll Action Buttons
    card.btnNeed = CreateRollActionButton(card, Addon:L("ROLL_NEED"), Addon.ROLL_COLORS.NEED, "BTN_NEED_TT", 1)
    card.btnGreed = CreateRollActionButton(card, Addon:L("ROLL_GREED"), Addon.ROLL_COLORS.GREED, "BTN_GREED_TT", 2)
    card.btnDE = CreateRollActionButton(card, Addon:L("ROLL_DE"), Addon.ROLL_COLORS.DE, "BTN_DE_TT", 3)
    card.btnPass = CreateRollActionButton(card, Addon:L("ROLL_PASS"), Addon.ROLL_COLORS.PASS, "BTN_PASS_TT", 0)

    card.btnNeed:SetPoint("TOPLEFT", iconBtn, "BOTTOMLEFT", 0, -8)
    card.btnGreed:SetPoint("LEFT", card.btnNeed, "RIGHT", 4, 0)
    card.btnDE:SetPoint("LEFT", card.btnGreed, "RIGHT", 4, 0)
    card.btnPass:SetPoint("LEFT", card.btnDE, "RIGHT", 4, 0)

    -- Participant lines (up to 5 shown cleanly)
    card.lines = {}
    for i = 1, 5 do
        local fs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        card.lines[i] = fs
    end

    return card
end

-- Winner first, then Need > Greed > Disenchant > Pass by roll. At most `limit` lines in total: when
-- some are left out the last line is the "+N" summary and the local player always stays visible.
local CHOICE_RANK = { NEED = 4, GREED = 3, DE = 2, PASS = 1 }
local function SelectParticipantLines(participants, limit)
    local sorted = {}
    for i, p in ipairs(participants) do
        sorted[i] = p
    end
    sort(sorted, function(a, b)
        if (a.isWinner and 1 or 0) ~= (b.isWinner and 1 or 0) then
            return a.isWinner and true or false
        end
        local ra, rb = CHOICE_RANK[a.rollType] or 0, CHOICE_RANK[b.rollType] or 0
        if ra ~= rb then return ra > rb end
        local va, vb = a.rollValue or 0, b.rollValue or 0
        if va ~= vb then return va > vb end
        return (a.name or "") < (b.name or "")
    end)
    if #sorted <= limit then
        return sorted, 0
    end
    local shown = limit - 1
    local result = {}
    for i = 1, shown do
        result[i] = sorted[i]
    end
    local mineIdx
    for i, p in ipairs(sorted) do
        if Addon:IsLocalPlayer(p.name) then mineIdx = i break end
    end
    if mineIdx and mineIdx > shown then
        result[shown] = sorted[mineIdx]
    end
    return result, #sorted - shown
end

function RollStageUI:AcquireCard()
    for _, card in ipairs(self.cardPool) do
        if not card.inUse then
            card.inUse = true
            return card
        end
    end
    local card = CreateCard(self.anchor)
    card.inUse = true
    tinsert(self.cardPool, card)
    return card
end

function RollStageUI:ReleaseCard(card)
    if not card then return end
    if card.dice then card.dice:StopAll() end
    card:SetScript("OnUpdate", nil)
    card.inUse = false
    card.session = nil
    card.timerElapsed = nil
    card.lastShownSec = nil
    card.slotOffset = nil
    card.slotCol = nil
    card.clickLockUntil = nil
    card:Hide()
end

-- A card awaits the local player's Need/Greed/DE/Pass choice (its Blizzard frame is muted meanwhile)
local function IsAwaitingLocalChoice(card)
    local s = card and card.session
    if not s or s.kind ~= "ITEM" or s.settled or s.localRolled then
        return false
    end
    if s.expiresAt and GetTime and GetTime() > s.expiresAt then
        return false -- roll timer ran out; nothing left to click
    end
    return Addon:GetConfig().replaceBlizzardRollFrames and true or false
end

function RollStageUI:HasPendingChoiceCard()
    for _, card in ipairs(self.activeCards) do
        if IsAwaitingLocalChoice(card) then
            return true
        end
    end
    return false
end

function RollStageUI:FindActiveCard(sessionId)
    for idx, card in ipairs(self.activeCards) do
        if card.session and card.session.id == sessionId then
            return card, idx
        end
    end
    return nil, nil
end

function RollStageUI:DismissCard(sessionId)
    local card, idx = self:FindActiveCard(sessionId)
    if card then
        tremove(self.activeCards, idx)
        self:ReleaseCard(card)
        self:ReflowCards()
        self:UpdateCombatVisibility()
        Addon:ApplyBlizzardRollFrameVisibility()
    end
end

function RollStageUI:IsPendingRealRoll(card)
    return IsAwaitingLocalChoice(card) and not card.session.isSimulated
end

function RollStageUI:OffersRollButtons(sessionId)
    local card = self:FindActiveCard(sessionId)
    return card and self.anchor:IsShown() and card:IsShown() and card.btnPass:IsShown() and true or false
end

-- X button: closing an undecided roll hands it over to its Blizzard frame. Without one (Blizzard only
-- has four) the card stays, otherwise the roll would silently time out.
function RollStageUI:CloseCard(sessionId)
    local card = self:FindActiveCard(sessionId)
    if not card then return end
    if self:IsPendingRealRoll(card) then
        if not Addon:HasBlizzardRollFrame(card.session.rollID) then
            Addon:Print(Addon:L("ROLL_CARD_KEPT"))
            return
        end
        card.session.handedToBlizzard = true
    end
    self:DismissCard(sessionId)
end

function RollStageUI:ScheduleAutoHide(sessionId)
    local cfg = Addon:GetConfig()
    local delay = cfg.autoHideSeconds or 12
    if delay <= 0 or not C_Timer or not C_Timer.After then
        return
    end
    local token = (self.hideTimers[sessionId] or 0) + 1
    self.hideTimers[sessionId] = token

    local function AttemptHide()
        if self.hideTimers[sessionId] ~= token then
            return
        end
        local card = self:FindActiveCard(sessionId)
        if not card then
            return
        end
        if card:IsMouseOver() then
            C_Timer.After(2.0, AttemptHide)
            return
        end
        self:DismissCard(sessionId)
    end

    C_Timer.After(delay, AttemptHide)
end

-- Module-level throttled OnUpdate for item roll countdowns (zero closure allocation)
local function CardTimerOnUpdate(self, elapsed)
    if not self.session or self.session.settled then
        self:SetScript("OnUpdate", nil)
        return
    end
    self.timerElapsed = (self.timerElapsed or 0) + elapsed
    if self.timerElapsed < 0.1 then
        return
    end
    self.timerElapsed = 0

    local left = 0
    if self.session.rollID and not self.session.isSimulated and GetLootRollTimeLeft then
        left = (GetLootRollTimeLeft(self.session.rollID) or 0) / 1000
    elseif self.session.expiresAt and GetTime then
        left = max(0, self.session.expiresAt - GetTime())
    end
    local total = max(1, self.session.rollTime or 60)
    local frac = min(1, max(0, left / total))
    self.timerFill:SetWidth(max(1, self.timerBg:GetWidth() * frac))

    local sec = floor(left + 0.5)
    if self.lastShownSec ~= sec then
        self.lastShownSec = sec
        self.subText:SetText("|cffcbd5e1" .. Addon:L("ROLL_SECONDS_LEFT", sec) .. "|r")
    end
end

-- Overflow mode: one slim row per card (icon, name, buttons or result) so that every open card stays on screen.
local CONDENSED_HEIGHT = 30

local function RestoreFullLayout(card)
    card.condensedApplied = false
    card.iconBtn:SetSize(38, 38)
    card.iconBtn:ClearAllPoints()
    card.iconBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
    card.subText:ClearAllPoints()
    card.subText:SetPoint("TOPLEFT", card.titleText, "BOTTOMLEFT", 0, -3)
    card.subText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
    card.subText:Show()
    card.timerBg:ClearAllPoints()
    card.timerBg:SetPoint("TOPLEFT", card.subText, "BOTTOMLEFT", 0, -4)
    card.timerBg:SetHeight(4)
    card.timerFill:SetHeight(4)
    card.btnNeed:ClearAllPoints()
    card.btnNeed:SetPoint("TOPLEFT", card.iconBtn, "BOTTOMLEFT", 0, -8)
    card.btnGreed:ClearAllPoints()
    card.btnGreed:SetPoint("LEFT", card.btnNeed, "RIGHT", 4, 0)
    card.btnDE:ClearAllPoints()
    card.btnDE:SetPoint("LEFT", card.btnGreed, "RIGHT", 4, 0)
    card.btnPass:ClearAllPoints()
    card.btnPass:SetPoint("LEFT", card.btnDE, "RIGHT", 4, 0)
    card.dice:Show()
    card.closeBtn:ClearAllPoints()
    card.closeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -5, -5)
end

local function ApplyDensity(card, session)
    if not RollStageUI.condensed then
        if card.condensedApplied then
            RestoreFullLayout(card)
        end
        return
    end
    card.condensedApplied = true
    local width = Addon:GetConfig().cardWidth or 360
    card:SetSize(width, CONDENSED_HEIGHT)
    for i = 1, #card.lines do
        card.lines[i]:Hide()
    end
    card.dice:Hide()
    card.closeBtn:ClearAllPoints()
    card.closeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -4, -7)

    local isItem = session.kind == "ITEM"
    local left = 8
    if isItem then
        card.iconBtn:Show()
        card.iconBtn:SetSize(22, 22)
        card.iconBtn:ClearAllPoints()
        card.iconBtn:SetPoint("LEFT", card, "LEFT", 6, 0)
        left = 34
    else
        card.iconBtn:Hide()
    end
    card.titleText:ClearAllPoints()
    card.titleText:SetPoint("LEFT", card, "LEFT", left, 0)

    card.subText:ClearAllPoints()
    if isItem and card.btnNeed:IsShown() then
        local btns = { card.btnNeed, card.btnGreed, card.btnDE, card.btnPass }
        for _, b in ipairs(btns) do
            b:SetSize(46, 22)
        end
        card.btnPass:ClearAllPoints()
        card.btnPass:SetPoint("RIGHT", card, "RIGHT", -24, 0)
        for i = 3, 1, -1 do
            btns[i]:ClearAllPoints()
            btns[i]:SetPoint("RIGHT", btns[i + 1], "LEFT", -3, 0)
        end
        card.titleText:SetPoint("RIGHT", card.btnNeed, "LEFT", -6, 0)
        card.subText:Hide()
    else
        card.titleText:SetPoint("RIGHT", card, "CENTER", 30, 0)
        card.subText:SetPoint("LEFT", card, "CENTER", 36, 0)
        card.subText:SetPoint("RIGHT", card, "RIGHT", -24, 0)
        card.subText:Show()
    end
    card.timerBg:ClearAllPoints()
    card.timerBg:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 6, 3)
    card.timerBg:SetSize(width - 12, 2)
    card.timerFill:SetHeight(2)
end

function RollStageUI:PopulateCard(card, session, animateRollValue)
    local cfg = Addon:GetConfig()
    local theme = Addon:GetTheme()
    local width = cfg.cardWidth or 360
    local compact = cfg.compactMode
    card.session = session

    local isMyWin = Addon:IsLocalPlayer(session.winner)

    -- Style card backdrop (green highlight ONLY when YOU win!)
    if card.SetBackdrop then
        if session.kind == "ITEM" and session.settled and session.outcome == "WON" and isMyWin then
            card:SetBackdropColor(theme.winBg[1], theme.winBg[2], theme.winBg[3], cfg.alpha or 0.94)
            card:SetBackdropBorderColor(theme.winBorder[1], theme.winBorder[2], theme.winBorder[3], 0.95)
        elseif session.kind == "DEATHROLL" and session.finished then
            card:SetBackdropColor(0.18, 0.06, 0.08, cfg.alpha or 0.94)
            card:SetBackdropBorderColor(0.92, 0.28, 0.30, 0.95)
        else
            card:SetBackdropColor(theme.bg[1], theme.bg[2], theme.bg[3], cfg.alpha or 0.94)
            card:SetBackdropBorderColor(theme.border[1], theme.border[2], theme.border[3], 0.92)
        end
    end

    local padY = compact and 6 or 10
    card.timerBg:SetWidth(max(120, width - 150))

    if session.kind == "ITEM" then
        card.iconBtn:Show()
        card.iconBtn.tex:SetTexture(session.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
        local qr, qg, qb = Addon:GetQualityColor(session.quality)
        if card.iconBtn.SetBackdropBorderColor then
            card.iconBtn:SetBackdropBorderColor(qr, qg, qb, 0.95)
        end
        card.titleText:ClearAllPoints()
        card.titleText:SetPoint("TOPLEFT", card.iconBtn, "TOPRIGHT", 8, -1)
        card.titleText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
        card.titleText:SetText(session.itemName or session.itemLink or "Item")
        card.titleText:SetTextColor(qr, qg, qb, 1)

        if session.settled then
            card.timerBg:Hide()
            card.timerFill:Hide()
            card:SetScript("OnUpdate", nil)
            if session.outcome == "ALL_PASSED" then
                local guess = session.inferred and (" (" .. Addon:L("HIST_INFERRED") .. ")") or ""
                card.subText:SetText("|cff94a3b8" .. Addon:L("ROLL_ALL_PASSED") .. guess .. "|r")
            elseif session.winner then
                local wName = Addon:FormatPlayerName(session.winner, session.winnerClass)
                local reason = GetRollLabel(session.winType)
                local prefixColor = isMyWin and "|cff34d399" or "|cffcbd5e1"
                local guess = session.inferred and (" |cff94a3b8(" .. Addon:L("HIST_INFERRED") .. ")|r") or ""
                card.subText:SetText(prefixColor .. Addon:L("ROLL_WON_BY", wName, reason) .. "|r" .. guess)
            end
        else
            card.timerBg:Show()
            card.timerFill:Show()
            card.timerElapsed = 0.1
            card.lastShownSec = nil
            card.subText:SetText("|cffcbd5e1" .. Addon:L("ROLL_PENDING") .. "|r")
            card:SetScript("OnUpdate", CardTimerOnUpdate)
        end

        -- Show/Hide Need/Greed/DE/Pass buttons (dynamically sized to never overlap the d100 die)
        local showButtons = cfg.replaceBlizzardRollFrames and not session.settled and not session.localRolled
        if showButtons then
            card.btnNeed.text:SetText(Addon:L("ROLL_NEED"))
            card.btnGreed.text:SetText(Addon:L("ROLL_GREED"))
            card.btnDE.text:SetText(Addon:L("ROLL_DE"))
            card.btnPass.text:SetText(Addon:L("ROLL_PASS"))

            local availW = max(160, width - 102)
            local gap = 4
            local btnW = floor((availW - gap * 3) / 4)
            card.btnNeed:SetWidth(btnW)
            card.btnGreed:SetWidth(btnW)
            card.btnDE:SetWidth(btnW)
            card.btnPass:SetWidth(btnW)

            card.btnNeed:SetEnabled(session.canNeed ~= false)
            card.btnNeed:SetAlpha(session.canNeed ~= false and 1.0 or 0.35)
            card.btnGreed:SetEnabled(session.canGreed ~= false)
            card.btnGreed:SetAlpha(session.canGreed ~= false and 1.0 or 0.35)
            card.btnDE:SetEnabled(session.canDisenchant == true)
            card.btnDE:SetAlpha(session.canDisenchant == true and 1.0 or 0.35)
            card.btnPass:SetEnabled(true)
            card.btnPass:SetAlpha(1.0)

            card.btnNeed:Show()
            card.btnGreed:Show()
            card.btnDE:Show()
            card.btnPass:Show()
        else
            card.btnNeed:Hide()
            card.btnGreed:Hide()
            card.btnDE:Hide()
            card.btnPass:Hide()
        end

        -- Find local player's roll for pending display
        local myRoll = nil
        local myRollType = nil
        for _, p in ipairs(session.participants or {}) do
            if Addon:IsLocalPlayer(p.name) then
                myRoll = p.rollValue
                myRollType = p.rollType
                break
            end
        end

        -- Dice animation or static display (always show YOUR roll; green ONLY when YOU win)
        if animateRollValue then
            local color = (session.settled and isMyWin) and Addon.ROLL_COLORS.WIN or (Addon.ROLL_COLORS[myRollType] or Addon.ROLL_COLORS.NEED)
            if animateRollValue == 100 then color = Addon.ROLL_COLORS.CRIT100 end
            card.dice:PlayRoll(animateRollValue, 1, 100, color, (session.settled and isMyWin) and 0.70 or 0.30)
        elseif session.settled then
            if isMyWin then
                local displayVal = myRoll or session.winRoll or "-"
                local c = (displayVal == 100) and Addon.ROLL_COLORS.CRIT100 or Addon.ROLL_COLORS.WIN
                card.dice:SetStaticState(displayVal, c, 0.65)
            elseif myRoll then
                local neutral = { 0.42, 0.47, 0.56, 1.0 }
                card.dice:SetStaticState(myRoll, neutral, 0)
            else
                card.dice:SetStaticState("-", Addon.ROLL_COLORS.PASS, 0)
            end
        elseif myRoll then
            local c = Addon.ROLL_COLORS[myRollType] or Addon.ROLL_COLORS.NEED
            card.dice:SetStaticState(myRoll, c, 0.20)
        else
            card.dice:SetStaticState("d100", Addon.ROLL_COLORS.NEED, 0.12)
        end

        -- Participant lines
        local anchorPrev = showButtons and card.btnNeed or card.iconBtn
        local lineCount = 0
        if cfg.showParticipantList and #(session.participants or {}) > 0 then
            local shown, hidden = SelectParticipantLines(session.participants, 5)
            for i, p in ipairs(shown) do
                lineCount = i
                local fs = card.lines[i]
                fs:ClearAllPoints()
                if i == 1 then
                    fs:SetPoint("TOPLEFT", anchorPrev, "BOTTOMLEFT", 0, -6)
                else
                    fs:SetPoint("TOPLEFT", card.lines[i - 1], "BOTTOMLEFT", 0, -2)
                end
                fs:SetPoint("RIGHT", card, "RIGHT", -72, 0)
                local tagColor = ROLL_TAG_COLORS[p.rollType] or "|cffcbd5e1"
                local valStr = p.rollValue and (" " .. tostring(p.rollValue)) or ""
                local winBadge = p.isWinner and " |cff34d399[" .. Addon:L("ROLL_WINNER") .. "]|r" or ""
                fs:SetText(Addon:FormatPlayerName(p.name, p.classFile) .. " - " .. tagColor .. GetRollLabel(p.rollType) .. valStr .. "|r" .. winBadge)
                fs:Show()
            end
            if hidden > 0 then
                lineCount = lineCount + 1
                local fs = card.lines[lineCount]
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", card.lines[lineCount - 1], "BOTTOMLEFT", 0, -2)
                fs:SetPoint("RIGHT", card, "RIGHT", -72, 0)
                fs:SetText("|cff94a3b8" .. Addon:L("ROLL_MORE_PARTICIPANTS", hidden) .. "|r")
                fs:Show()
            end
        end
        for i = lineCount + 1, 5 do
            card.lines[i]:Hide()
        end

        local baseH = showButtons and 84 or 62
        local listH = lineCount > 0 and (lineCount * 14 + 8) or 0
        card.fullHeight = max(76, baseH + listH + (compact and 0 or 6))
        card:SetSize(width, card.fullHeight)

    else
        -- CUSTOM or DEATHROLL card
        card.iconBtn:Hide()
        card.btnNeed:Hide()
        card.btnGreed:Hide()
        card.btnDE:Hide()
        card.btnPass:Hide()
        card.timerBg:Hide()
        card.timerFill:Hide()
        card:SetScript("OnUpdate", nil)

        card.titleText:ClearAllPoints()
        card.titleText:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -padY)
        card.titleText:SetPoint("RIGHT", card, "RIGHT", -72, 0)

        if session.kind == "DEATHROLL" then
            card.titleText:SetText("|cfff87171" .. Addon:L("ROLL_DEATHROLL") .. "|r (" .. tostring(session.minVal) .. "-" .. tostring(session.maxVal) .. ")")
            if session.aborted then
                card.subText:SetText("|cff94a3b8" .. Addon:L("ROLL_DEATHROLL_ABORTED") .. "|r")
            elseif session.finished and session.loser then
                card.subText:SetText("|cfffca5a5" .. Addon:L("ROLL_LOST_DEATHROLL", Addon:StripRealm(session.loser)) .. "|r")
            else
                card.subText:SetText("|cfffbbf24" .. Addon:L("ROLL_NEXT_LIMIT", session.nextMax or session.maxVal) .. "|r")
            end
        else
            card.titleText:SetText("|cff38bdf8" .. Addon:L("ROLL_CUSTOM") .. "|r (" .. tostring(session.minVal) .. "-" .. tostring(session.maxVal) .. ")")
            if session.winner then
                card.subText:SetText("|cff34d399" .. Addon:L("ROLL_WON_SIMPLE", Addon:StripRealm(session.winner)) .. "|r")
            else
                card.subText:SetText("")
            end
        end

        local lastRoll = session.rolls and session.rolls[#session.rolls]
        local myCustomRoll = nil
        if session.kind == "CUSTOM" then
            for _, r in ipairs(session.rolls or {}) do
                if Addon:IsLocalPlayer(r.player) then
                    myCustomRoll = r.value
                end
            end
        end
        local showVal = animateRollValue or myCustomRoll or (lastRoll and lastRoll.value) or "?"
        local dieColor = Addon.ROLL_COLORS.CUSTOM
        local glowA = 0.15
        if session.kind == "DEATHROLL" then
            dieColor = (showVal == 1) and Addon.ROLL_COLORS.FAIL1 or Addon.ROLL_COLORS.DEATHROLL
            glowA = (showVal == 1) and 0.85 or 0.35
        elseif showVal == session.maxVal and session.maxVal >= 100 then
            dieColor = Addon.ROLL_COLORS.CRIT100
            glowA = 0.85
        elseif isMyWin and lastRoll and Addon:IsLocalPlayer(lastRoll.player) then
            dieColor = Addon.ROLL_COLORS.WIN
            glowA = 0.65
        end

        if animateRollValue then
            local lo = lastRoll and lastRoll.minVal or session.minVal or 1
            local hi = lastRoll and lastRoll.maxVal or session.maxVal or 100
            card.dice:PlayRoll(animateRollValue, lo, hi, dieColor, glowA)
        else
            card.dice:SetStaticState(showVal, dieColor, glowA)
        end

        -- Show up to 5 latest rolls
        local rolls = session.rolls or {}
        local startIdx = max(1, #rolls - 4)
        local lineIdx = 0
        for i = startIdx, #rolls do
            lineIdx = lineIdx + 1
            local r = rolls[i]
            local fs = card.lines[lineIdx]
            fs:ClearAllPoints()
            if lineIdx == 1 then
                fs:SetPoint("TOPLEFT", card.subText, "BOTTOMLEFT", 0, -6)
            else
                fs:SetPoint("TOPLEFT", card.lines[lineIdx - 1], "BOTTOMLEFT", 0, -2)
            end
            fs:SetPoint("RIGHT", card, "RIGHT", -84, 0)
            local badge = ""
            if session.kind == "DEATHROLL" and r.value == 1 then
                badge = " |cfff87171[" .. Addon:L("ROLL_BOOM") .. "]|r"
            elseif session.kind == "CUSTOM" and session.winner == r.player then
                badge = " |cff34d399[" .. Addon:L("ROLL_WINNER") .. "]|r"
            end
            fs:SetText(format("%s: |cffffffff%d|r (%d-%d)%s", Addon:FormatPlayerName(r.player, r.classFile), r.value, r.minVal, r.maxVal, badge))
            fs:Show()
        end
        for i = lineIdx + 1, 5 do
            card.lines[i]:Hide()
        end

        card.fullHeight = max(78, 52 + lineIdx * 14 + (compact and 0 or 8))
        card:SetSize(width, card.fullHeight)
    end
    ApplyDensity(card, session)
end

function RollStageUI:ShowCard(session, animateRollValue)
    if session.kind == "ITEM" and Addon:ItemCardsSuppressed() then
        return -- FlareUI's window offers the roll; history and counters still run
    end
    if not self.anchor then self:Initialize() end
    local cfg = Addon:GetConfig()
    local existing = self:FindActiveCard(session.id)
    if existing then
        self:PopulateCard(existing, session, animateRollValue)
        self:ReflowCards()
        self:UpdateCombatVisibility()
        Addon:ApplyBlizzardRollFrameVisibility()
        return
    end

    -- Evict oldest cards over the limit, but never one still awaiting the player's roll choice
    -- (the limit may be exceeded temporarily rather than losing a clickable roll)
    local maxCards = cfg.maxVisibleCards or 4
    local idx = 1
    while #self.activeCards >= maxCards and idx <= #self.activeCards do
        local candidate = self.activeCards[idx]
        if IsAwaitingLocalChoice(candidate) then
            idx = idx + 1
        else
            tremove(self.activeCards, idx)
            self:ReleaseCard(candidate)
        end
    end

    local card = self:AcquireCard()
    self:PopulateCard(card, session, animateRollValue)
    card:Show()
    tinsert(self.activeCards, card)
    self:ReflowCards()
    self:UpdateCombatVisibility()
    Addon:ApplyBlizzardRollFrameVisibility()
end

function RollStageUI:UpdateCard(session, animateRollValue)
    if session.kind == "ITEM" and Addon:ItemCardsSuppressed() then
        return
    end
    local card = self:FindActiveCard(session.id)
    if card then
        self:PopulateCard(card, session, animateRollValue)
        self:ReflowCards()
        self:UpdateCombatVisibility()
        Addon:ApplyBlizzardRollFrameVisibility()
    end
end

local CLICK_LOCK_SECONDS = 0.25
local STAGE_CHECK_INTERVAL = 0.2

function RollStageUI:IsClickLocked(card)
    return card and card.clickLockUntil ~= nil and GetTime() < card.clickLockUntil
end

-- the mouse is on the stage (anchor or any card): cards must not move away from it
function RollStageUI:IsMouseOnStage()
    local function over(frame)
        return frame and frame.IsMouseOver and frame:IsMouseOver() and frame:IsShown()
    end
    if over(self.anchor) then
        return true
    end
    for _, card in ipairs(self.activeCards) do
        if over(card) then
            return true
        end
    end
    return false
end

-- waits for the mouse to leave the stage, then closes the gaps; no closure, removes itself when done
local function StageOnUpdate(anchor, elapsed)
    anchor.idle = (anchor.idle or 0) + elapsed
    if anchor.idle < STAGE_CHECK_INTERVAL then
        return
    end
    anchor.idle = 0
    if not RollStageUI:IsMouseOnStage() then
        RollStageUI:ReflowCards()
    end
end

-- Free room around the anchor in anchor units: along the growth direction, and to the right / left
function RollStageUI:MeasureSpace(up)
    local anchor = self.anchor
    local bottom, top, left, right = anchor:GetBottom(), anchor:GetTop(), anchor:GetLeft(), anchor:GetRight()
    if not (bottom and top and left and right and UIParent) then
        return nil
    end
    local es = anchor:GetEffectiveScale()
    if not es or es <= 0 then
        return nil
    end
    local screenH = UIParent:GetHeight() * UIParent:GetEffectiveScale() / es
    local screenW = UIParent:GetWidth() * UIParent:GetEffectiveScale() / es
    return up and (screenH - top) or bottom, screenW - right, left
end

local COLUMN_GAP = 8

-- Every card hangs on the anchor at its own (column, offset). Normally the stack is compact. While the
-- mouse is on the stage placed cards keep their slot (never move up) and new cards are appended after
-- them. A stack that does not fit the screen switches to slim rows and then to further columns.
function RollStageUI:ReflowCards()
    if not self.anchor then return end
    local cfg = Addon:GetConfig()
    local up = (cfg.growDirection or "DOWN") == "UP"
    local gap = cfg.compactMode and 4 or 8
    local width = cfg.cardWidth or 360
    local paused = self:IsMouseOnStage()
    local room, roomRight, roomLeft = self:MeasureSpace(up)

    if room then
        local fullSum = 0
        for _, card in ipairs(self.activeCards) do
            fullSum = fullSum + (card.fullHeight or card:GetHeight() or 0) + gap
        end
        local want = fullSum + gap > room
        if want ~= (self.condensed and true or false) and (want or not paused) then
            self.condensed = want
            -- the rows change their height, so the buttons move inside EVERY card (also those whose slot stays)
            local lockUntil = GetTime() + CLICK_LOCK_SECONDS
            for _, card in ipairs(self.activeCards) do
                if card.session then
                    self:PopulateCard(card, card.session, nil)
                    if card:IsShown() then
                        card.clickLockUntil = lockUntil
                    end
                end
            end
        end
    end

    local rowGap = self.condensed and 2 or gap
    -- columns go to the side with more room first and continue on the other side when that is full
    local step = width + COLUMN_GAP
    local nRight = roomRight and (1 + floor(max(0, roomRight) / step)) or 99
    local nLeft = roomLeft and (1 + floor(max(0, roomLeft) / step)) or 99
    local firstSide = (roomRight and roomLeft and roomRight < roomLeft and roomRight < step) and -1 or 1
    local nFirst, nSecond = nRight, nLeft
    if firstSide == -1 then nFirst, nSecond = nLeft, nRight end
    local function ColumnX(c)
        if c < nFirst then
            return firstSide * c * step
        end
        return -firstSide * (c - nFirst + 1) * step
    end
    local limit = room and (room - gap) or nil

    -- compact positions (what the stack would be without the pause) and the positions really used
    local cCol, cOff = 0, 0
    local col, off = 0, 0
    local deferred = false
    local now = GetTime()

    for _, card in ipairs(self.activeCards) do
        local h = card:GetHeight() or 0
        if limit and cOff > 0 and cOff + h > limit then
            cCol, cOff = cCol + 1, 0
        end
        local wantCol, wantOff = col, off
        if paused and card.slotOffset and (card.slotCol or 0) * 1e6 + card.slotOffset > col * 1e6 + off then
            wantCol, wantOff = card.slotCol or 0, card.slotOffset
        end
        if limit and wantOff > 0 and wantOff + h > limit then
            wantCol, wantOff = wantCol + 1, 0
        end
        if wantCol ~= cCol or wantOff ~= cOff then
            deferred = true
        end
        if card.slotOffset and (card.slotOffset ~= wantOff or (card.slotCol or 0) ~= wantCol) and card:IsShown() then
            card.clickLockUntil = now + CLICK_LOCK_SECONDS
        end
        card.slotCol, card.slotOffset = wantCol, wantOff
        card:ClearAllPoints()
        local x = ColumnX(wantCol)
        if up then
            card:SetPoint("BOTTOMLEFT", self.anchor, "TOPLEFT", x, gap + wantOff)
        else
            card:SetPoint("TOPLEFT", self.anchor, "BOTTOMLEFT", x, -gap - wantOff)
        end
        col, off = wantCol, wantOff + h + rowGap
        cOff = cOff + h + rowGap
    end

    if deferred then
        self.anchor:SetScript("OnUpdate", StageOnUpdate)
    else
        self.anchor:SetScript("OnUpdate", nil)
        self.anchor.idle = nil
    end
end

function RollStageUI:RefreshLocale()
    if self.anchor and self.anchor.label then
        self.anchor.label:SetText(Addon:L("STAGE_ANCHOR"))
    end
    for _, card in ipairs(self.activeCards) do
        if card.session then
            self:PopulateCard(card, card.session, nil)
        end
    end
    self:ReflowCards()
end

function RollStageUI:ApplyLayout()
    if not self.anchor then return end
    local cfg = Addon:GetConfig()
    self.anchor:SetScale(cfg.scale or 1.0)
    self.anchor:SetWidth(cfg.cardWidth or 360)

    self.anchor:ClearAllPoints()
    if cfg.stagePoint and cfg.stagePoint.point then
        self.anchor:SetPoint(
            cfg.stagePoint.point,
            UIParent,
            cfg.stagePoint.relPoint or cfg.stagePoint.point,
            cfg.stagePoint.x or 0,
            cfg.stagePoint.y or 0
        )
    else
        self.anchor:SetPoint("CENTER", UIParent, "CENTER", 0, 140)
    end

    if cfg.stageLocked then
        self.anchor:EnableMouse(false)
        self.anchor.bg:Hide()
        self.anchor.label:Hide()
    else
        self.anchor:EnableMouse(true)
        self.anchor.bg:Show()
        self.anchor.label:Show()
    end

    for _, card in ipairs(self.activeCards) do
        if card.session then
            self:PopulateCard(card, card.session, nil)
        end
    end
    self:ReflowCards()
end

function RollStageUI:NudgePosition(dx, dy)
    local cfg = Addon:GetConfig()
    if not cfg.stagePoint then
        local point, _, relPoint, x, y = self.anchor:GetPoint(1)
        cfg.stagePoint = { point = point or "CENTER", relPoint = relPoint or "CENTER", x = x or 0, y = y or 140 }
    end
    cfg.stagePoint.x = (cfg.stagePoint.x or 0) + dx
    cfg.stagePoint.y = (cfg.stagePoint.y or 0) + dy
    self:ApplyLayout()
end

-- PLAYER_REGEN_DISABLED fires while InCombatLockdown() still reports false, so the events set the state
function RollStageUI:SetCombatState(inCombat)
    self.inCombat = inCombat
    self:UpdateCombatVisibility()
end

function RollStageUI:UpdateCombatVisibility()
    if not self.anchor then return end
    local cfg = Addon:GetConfig()
    local inCombat = self.inCombat
    if inCombat == nil then
        inCombat = InCombatLockdown and InCombatLockdown() or false
    end
    -- Never hide the stage while a roll still needs the player's choice
    if cfg.hideInCombat and inCombat and not self:HasPendingChoiceCard() then
        self.anchor:Hide()
    else
        self.anchor:Show()
    end
end

function RollStageUI:UpdateMinimapButton()
    if not self.minimapBtn then return end
    local cfg = Addon:GetConfig()
    if not cfg.minimapButtonEnabled then
        self.minimapBtn:Hide()
        return
    end
    self.minimapBtn:Show()
    local angle = rad(cfg.minimapAngle or 220)
    local radius = 80
    self.minimapBtn:ClearAllPoints()
    if Minimap then
        self.minimapBtn:SetPoint("CENTER", Minimap, "CENTER", cos(angle) * radius, sin(angle) * radius)
    end
end

function RollStageUI:CreateMinimapButton()
    if self.minimapBtn or not Minimap then return end
    local btn = CreateFrame("Button", "ForeverRollMinimapButton", Minimap)
    btn:SetSize(32, 32)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(24, 24)
    bg:SetPoint("CENTER", 0, 0)
    bg:SetTexture("Interface\\AddOns\\ForeverRoll\\Textures\\d100_body.tga")
    bg:SetVertexColor(0.20, 0.84, 0.56, 1.0)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetSize(54, 54)
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    btn:SetScript("OnClick", function(_, mouseButton)
        if IsShiftKeyDown and IsShiftKeyDown() then
            local cfg = Addon:GetConfig()
            cfg.stageLocked = not cfg.stageLocked
            RollStageUI:ApplyLayout()
            if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
            Addon:Print(Addon:L(cfg.stageLocked and "STAGE_LOCKED_MSG" or "STAGE_UNLOCKED_MSG"))
        elseif mouseButton == "RightButton" then
            if Addon.ConfigUI then Addon.ConfigUI:Toggle() end
        else
            if Addon.HistoryUI then Addon.HistoryUI:Toggle() end
        end
    end)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            cx, cy = cx / scale, cy / scale
            local deg = math.deg(math.atan2(cy - my, cx - mx))
            Addon:GetConfig().minimapAngle = deg
            RollStageUI:UpdateMinimapButton()
        end)
    end)
    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(self)
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText(Addon:L("MINIMAP_TT_TITLE"), 0.20, 0.84, 0.56)
            GameTooltip:AddLine(Addon:L("MINIMAP_TT_LMB"), 0.9, 0.92, 0.96)
            GameTooltip:AddLine(Addon:L("MINIMAP_TT_RMB"), 0.9, 0.92, 0.96)
            GameTooltip:AddLine(Addon:L("MINIMAP_TT_SHIFT"), 0.7, 0.75, 0.82)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)

    self.minimapBtn = btn
    self:UpdateMinimapButton()
end

function RollStageUI:Initialize()
    if self.anchor then return end

    local anchor = CreateFrame("Frame", "ForeverRollStageAnchor", UIParent)
    anchor:SetSize(360, 22)
    anchor:SetFrameStrata("MEDIUM")
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    anchor:RegisterForDrag("LeftButton")

    local bg = anchor:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(anchor)
    bg:SetColorTexture(0.08, 0.36, 0.24, 0.85)
    anchor.bg = bg

    local label = anchor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER", anchor, "CENTER", 0, 0)
    label:SetText(Addon:L("STAGE_ANCHOR"))
    anchor.label = label

    anchor:SetScript("OnDragStart", function(self)
        if not Addon:GetConfig().stageLocked then
            self:StartMoving()
        end
    end)
    anchor:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        Addon:GetConfig().stagePoint = {
            point = point,
            relPoint = relPoint,
            x = floor((x or 0) + 0.5),
            y = floor((y or 0) + 0.5),
        }
    end)

    self.anchor = anchor
    self:ApplyLayout()
    self:CreateMinimapButton()
end
