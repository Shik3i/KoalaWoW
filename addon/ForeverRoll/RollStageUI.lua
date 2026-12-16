local _, Addon = ...

local tinsert, tremove, sort = table.insert, table.remove, table.sort
local pairs, ipairs, tostring, tonumber = pairs, ipairs, tostring, tonumber
local floor, max, min, cos, sin, rad, ceil = math.floor, math.max, math.min, math.cos, math.sin, math.rad, math.ceil
local format = string.format

local RollStageUI = {
    anchor = nil,
    cardPool = {},
    activeCards = {}, -- ordered list of visible card frames
    hideTimers = {},  -- [sessionId] = token
    minimapBtn = nil,
    queuedMini = {},  -- [sessionId] = true: a waiting roll shown as a mini row under the action field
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

local CLICK_LOCK_SECONDS = 0.25
local GLIDE_SECONDS = 0.2
local ARM_SECONDS = 3
local ARM_DELAY = 0.35 -- a fast double click is not a confirmation
local FADE_IN, FADE_OUT = 0.15, 0.25
local REVEAL_TOTAL = 0.3 -- all participant lines are in within this time, however many there are
local SUSPENSE_SECONDS = 0.3 -- a 95+ takes a moment longer to settle

-- reduced motion: no spin, bounce, fades, slides or reveal; results are complete at once
local function Motion()
    return not Addon:GetConfig().reducedMotion
end

-- 6b: the border styles of a card (the tooltip border is the one that was always there). Only textures that both
-- clients have: Backdrop.lua of both defines "Interface\\Tooltips\\UI-Tooltip-Border" and UI-Tooltip-Background.
local BACKDROPS = {
    TOOLTIP = {
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 12, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    },
    THIN = {
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 12, edgeSize = 8,
        insets = { left = 2, right = 2, top = 2, bottom = 2 },
    },
    NONE = {
        bgFile = "Interface\\Buttons\\WHITE8X8",
        tile = true, tileSize = 12, edgeSize = 0,
        insets = { left = 0, right = 0, top = 0, bottom = 0 },
    },
}
local LOSE_BG, LOSE_BORDER = { 0.18, 0.06, 0.08 }, { 0.92, 0.28, 0.30 }
local WISH_BORDER = { 1.0, 0.82, 0.20 }
local INK_TEXT, INK_MUTED = { 0.10, 0.13, 0.18 }, { 0.30, 0.34, 0.40 }

-- 6b: a colour for text that stands directly on the card: on a light card it is darkened until it reads
local function InkRGB(card, r, g, b)
    if Addon:GetTheme().light then r, g, b = Addon.Look.InkColor(r, g, b, card.bgc) end
    return r, g, b, 1
end
local function InkIf(card, text)
    if Addon:GetTheme().light then return Addon.Look.InkText(text, card.bgc) end
    return text
end

local function Locked(card)
    return card and card.clickLockUntil ~= nil and GetTime() < card.clickLockUntil
end

-- F4: a Need on a bind-on-pickup item needs a second click on the same card when auto-confirm is on
local function NeedsSecondClick(session)
    return session and session.bop and Addon:GetConfig().autoConfirmBoP and true or false
end

local FitLabel -- defined with the layout code below
local CHOICE_OF_BUTTON = { [1] = "NEED", [2] = "GREED", [3] = "DE", [0] = "PASS" } -- a button's rollChoice
local MarkPass -- F3, defined with the layout code below

function RollStageUI:Disarm()
    local card = self.armedCard
    self.armedCard = nil
    if card then
        card.armUntil = nil
        if card.btnNeed then
            FitLabel(card, card.btnNeed, card.btnNeed:GetWidth() or 70)
        end
    end
end

function RollStageUI:Arm(card)
    self:Disarm()
    self.armedCard = card
    card.armUntil = GetTime() + ARM_SECONDS
    card.armedAt = GetTime()
    FitLabel(card, card.btnNeed, card.btnNeed:GetWidth() or 70)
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
            GameTooltip:SetText(Addon:L(self.labelKey or "ROLL_NEED"), self.baseColor[1], self.baseColor[2], self.baseColor[3])
            local owner = self:GetParent()
            local chosen = owner and RollStageUI.OthersChose(owner.session, CHOICE_OF_BUTTON[self.rollChoice]) or nil
            if chosen and #chosen > 0 then
                GameTooltip:AddLine(Addon:L("CHOSEN_BY", Addon:L(self.labelKey or "ROLL_NEED"), table.concat(chosen, ", ")), 0.98, 0.75, 0.14, true)
            end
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
        RollStageUI:Press(self:GetParent(), self)
    end)

    return btn
end

-- one path for a click and for a key (F1): the same lock, the same two-step safeguard, exactly one roll
function RollStageUI:Press(card, btn)
    -- a card that just slid into place under the mouse must not take a click meant for its neighbour
    if not card or not btn or Locked(card) then
        return false
    end
    if card.session and card.session.rollID then
        if btn.rollChoice == 1 and NeedsSecondClick(card.session) and not card.session.isSimulated then
            if RollStageUI.armedCard ~= card or GetTime() > (card.armUntil or 0) then
                RollStageUI:Arm(card)
                return false
            end
            if GetTime() < (card.armedAt or 0) + ARM_DELAY then
                return false
            end
        end
        RollStageUI:Disarm()
        Addon.RollEngine:CastLootRoll(card.session.rollID, btn.rollChoice)
        return true
    end
    return false
end

-- C5: the duel button rolls (or notes the debt) on a click only; never from a timer or an event
local function DuelButtonClick(self)
    local card = self:GetParent()
    if not card or Locked(card) or not card.session then return end
    local s = card.session
    if s.kind == "RECAP" then
        Addon.Recap:Post(s) -- C4: one click = one message (the state is checked again there)
        RollStageUI:UpdateCard(s, nil)
        return
    end
    if s.kind == "RAID" then
        Addon.RaidRoll:Post(s) -- C10: the announcement or the result, one message per click
        RollStageUI:UpdateCard(s, nil)
        return
    end
    if s.finished then
        if s.duel and not s.aborted and (s.bet or 0) > 0 and not s.debtNoted and Addon.Ledger then
            Addon.Ledger:NoteFromDuel(s)
            RollStageUI:UpdateCard(s, nil)
        end
        return
    end
    Addon.RollEngine:DuelRoll(s)
end

-- C11: "give to <winner>" on the card of a finished raid roll (master looter with the loot window open). A click opens the
-- confirmation of MasterLoot; nothing is given from here.
local function GiveButtonClick(self)
    local card = self:GetParent()
    if not card or Locked(card) or not card.session or card.session.kind ~= "RAID" then return end
    Addon.MasterLoot:OnGiveClick(card.session)
    RollStageUI:UpdateCard(card.session, nil)
end

local function CreateGiveButton(card)
    local btn = CreateFrame("Button", nil, card, BACKDROP_TPL)
    btn:SetSize(200, 22)
    btn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 36)
    if btn.SetBackdrop then
        btn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        btn:SetBackdropColor(0.05, 0.20, 0.14, 0.95)
        btn:SetBackdropBorderColor(0.20, 0.83, 0.60, 0.9)
    end
    btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.text:SetPoint("CENTER")
    btn.text:SetWordWrap(false)
    btn:SetScript("OnClick", GiveButtonClick)
    btn:Hide()
    card.giveBtn = btn
end

local function CreateDuelParts(card)
    local btn = CreateFrame("Button", nil, card, BACKDROP_TPL)
    btn:SetSize(150, 24)
    btn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 8)
    if btn.SetBackdrop then
        btn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        btn:SetBackdropColor(0.25, 0.08, 0.08, 0.95)
        btn:SetBackdropBorderColor(0.97, 0.44, 0.44, 0.9)
    end
    btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    btn.text:SetPoint("CENTER")
    btn:SetScript("OnClick", DuelButtonClick)
    btn:Hide()
    card.duelBtn = btn
    local rival = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rival:SetJustifyH("LEFT")
    rival:SetWordWrap(false)
    rival:Hide()
    card.rivalText = rival
    -- F1: a bar on the edge of the card that the keys act on
    local mark = card:CreateTexture(nil, "OVERLAY")
    mark:SetColorTexture(0.20, 0.84, 0.56, 0.95)
    mark:SetPoint("TOPLEFT", card, "TOPLEFT", 1, -3)
    mark:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 1, 3)
    mark:SetWidth(3)
    mark:Hide()
    card.keyMark = mark
end

local function ShowItemTooltip(card, owner)
    if not GameTooltip or not GameTooltip.SetOwner or not card.session then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    -- the item's own link first: the roll item of the client answers nothing once the roll is over (and on some
    -- clients not even while it runs), the link always gives the normal item tooltip
    local s = card.session
    local shown = false
    if type(s.itemLink) == "string" and GameTooltip.SetHyperlink then
        shown = pcall(GameTooltip.SetHyperlink, GameTooltip, s.itemLink)
        if shown and GameTooltip.NumLines then shown = (tonumber(GameTooltip:NumLines()) or 0) > 0 end
    end
    if not shown and s.rollID and not s.isSimulated and GameTooltip.SetLootRollItem then
        pcall(GameTooltip.SetLootRollItem, GameTooltip, s.rollID)
    end
    -- F5: Shift next to the item shows the equipped one (Blizzard's own compare tooltip)
    if IsShiftKeyDown and IsShiftKeyDown() and GameTooltip_ShowCompareItem then
        pcall(GameTooltip_ShowCompareItem, GameTooltip)
    end
    GameTooltip:Show()
end

-- Moving the stage from a card (package 6a): Alt anywhere on the card, without Alt only from the header strip or the
-- border of the card. Buttons take the mouse themselves, so a drag never starts on one and a click without movement
-- stays a click (no OnDragStart comes without movement). A locked stage does not move at all.
local DRAG_HEADER_H, DRAG_EDGE, DRAG_CLICK_GRACE = 32, 6, 0.2
local downCard, downX, downY -- where the left button went down on a card

local function CardMouseDown(self, button)
    if button == "LeftButton" and GetCursorPosition then
        downCard = self
        downX, downY = GetCursorPosition()
    end
end

local function LineMouseDown(self, button) CardMouseDown(self.card, button) end

local function InDragZone(card)
    if not GetCursorPosition or not card.GetTop then return false end
    local cx, cy
    if downCard == card and downX then cx, cy = downX, downY else cx, cy = GetCursorPosition() end
    local es = card:GetEffectiveScale()
    local top, bottom, left, right = card:GetTop(), card:GetBottom(), card:GetLeft(), card:GetRight()
    if not cx or not es or es <= 0 or not top or not bottom or not left or not right then return false end
    cx, cy = cx / es, cy / es
    if cx < left or cx > right or cy > top or cy < bottom then return false end
    return (top - cy) <= DRAG_HEADER_H or (cx - left) <= DRAG_EDGE or (right - cx) <= DRAG_EDGE or (cy - bottom) <= DRAG_EDGE
end

local function StartStageDrag(card)
    local anchor = RollStageUI:AnchorOf(card)
    local ok = anchor and not Addon:GetConfig().stageLocked
        and ((IsAltKeyDown and IsAltKeyDown()) or InDragZone(card))
    downCard, downX, downY = nil, nil, nil
    if ok then
        anchor.dragging = true
        anchor.dragCard = card
        RollStageUI.dragAnchor = anchor
        anchor:StartMoving()
    end
end

local function StopStageDrag()
    local anchor = RollStageUI.dragAnchor
    downCard, downX, downY = nil, nil, nil
    if anchor and anchor.dragging then
        anchor.dragging, anchor.dragCard = nil, nil
        RollStageUI.dragAnchor = nil
        anchor:StopMovingOrSizing()
        RollStageUI.dragEndedAt = GetTime()
        if anchor == RollStageUI.actionAnchor then
            RollStageUI:SaveActionPosition()
        else
            RollStageUI:SaveStagePosition()
        end
    end
end

-- a click that ends a drag is no click (the client may still send the mouse-up to the card)
local function JustDragged()
    return RollStageUI.dragEndedAt ~= nil and GetTime() - RollStageUI.dragEndedAt < DRAG_CLICK_GRACE
end

-- Module-level handlers (no closure per frame)
local function RevealOnUpdate(frame, elapsed)
    local card = frame:GetParent()
    if not card or not card.revealing then
        frame:SetScript("OnUpdate", nil)
        return
    end
    card.revealT = (card.revealT or 0) + elapsed
    local n = card.revealCount or 0
    local interval = REVEAL_TOTAL / max(1, n)
    interval = min(0.08, interval)
    local want = min(n, floor(card.revealT / interval) + 1)
    if want > (card.revealShown or 0) then
        card.revealShown = want
        for i = 1, want do
            if card.lines[i].revealable then card.lines[i]:Show() end
        end
    end
    if card.revealShown >= n and card.revealT >= n * interval then
        RollStageUI:EndReveal(card)
    end
end

local function CardMouseUp(self, button)
    local s = self.session
    downCard, downX, downY = nil, nil, nil
    if button ~= "LeftButton" or not s or Locked(self) or JustDragged() then return end
    if RollStageUI.queuedMini[s.id] and not s.settled then
        RollStageUI:BringToFront(s.id)
    elseif s.minimized and not s.settled then
        RollStageUI:ExpandCard(s.id)
    elseif s.kind == "ITEM" and s.settled and IsShiftKeyDown and IsShiftKeyDown() then
        RollStageUI:InsertResultIntoChat(s)
    end
end

-- F11: a participant line shows what is known about the player. The line only listens to the mouse over it: a click or a
-- drag on it goes to the card exactly as if the line were not there, so it never swallows a click.
local function LineEnter(self)
    local card, p = self.card, self.p
    local cfg = Addon:GetConfig()
    if not cfg.playerTooltips or not p or not self.fs:IsShown() or not GameTooltip or not GameTooltip.SetOwner then return end
    local lines = Addon.Notes and Addon.Notes:TooltipLines(p.name)
    if not lines then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(Addon:FormatPlayerName(p.name, p.classFile), 1, 1, 1)
    for _, text in ipairs(lines) do GameTooltip:AddLine(text, 0.8, 0.84, 0.9, true) end
    if self.unusual then GameTooltip:AddLine(Addon:L("CLASSHINT_TT"), 0.58, 0.64, 0.72, true) end
    GameTooltip:AddLine(Addon:L("PTIP_ALT"), 0.45, 0.5, 0.58, true)
    GameTooltip:Show()
end

local function LineLeave()
    if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
end

local function LineMouseUp(self, button)
    -- Alt-click: the note command for this player is put into the chat edit box (never sent)
    if button == "LeftButton" and self.p and IsAltKeyDown and IsAltKeyDown() and ChatFrameUtil and ChatFrameUtil.OpenChat
        and not Addon:IsLocalPlayer(self.p.name) then
        ChatFrameUtil.OpenChat("/fr note \"" .. tostring(self.p.name) .. "\" ")
        return
    end
    CardMouseUp(self.card, button)
end

local function LineDragStart(self) StartStageDrag(self.card) end
local function LineDragStop() StopStageDrag() end

local function CreateLineButtons(card)
    card.lineBtns = {}
    for i = 1, #card.lines do
        local b = CreateFrame("Button", nil, card)
        b.card, b.fs = card, card.lines[i]
        b:SetScript("OnEnter", LineEnter)
        b:SetScript("OnLeave", LineLeave)
        b:SetScript("OnMouseUp", LineMouseUp)
        b:SetScript("OnMouseDown", LineMouseDown)
        if b.RegisterForDrag then
            b:RegisterForDrag("LeftButton")
            b:SetScript("OnDragStart", LineDragStart)
            b:SetScript("OnDragStop", LineDragStop)
        end
        b:Hide()
        card.lineBtns[i] = b
    end
end

-- A short word ("EPIC!", "CLOSE!") that pops up over the die, drifts up and is gone after about a second. It stays
-- inside its own card (a stack of cards is never covered), below the close button and above the button row. It takes
-- no mouse and leaves the layout alone. WinFx:Callout sets word, size and timing.
local CALLOUT_GLOW = "Interface\\AddOns\\ForeverRoll\\Textures\\d100_glow.tga"
local function CreateCallout(card)
    local frame = CreateFrame("Frame", nil, card)
    frame:SetSize(112, 18)
    frame:SetPoint("CENTER", card, "TOPRIGHT", -39, -36)
    frame:SetFrameLevel(card:GetFrameLevel() + 20) -- above the die and the buttons
    frame:Hide()
    local glow = frame:CreateTexture(nil, "BACKGROUND")
    glow:SetTexture(CALLOUT_GLOW)
    glow:SetBlendMode("ADD")
    glow:SetPoint("CENTER", frame, "CENTER", 0, 0)
    glow:SetSize(100, 36)
    glow:Hide()
    local text = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    text:SetPoint("CENTER", frame, "CENTER", 0, 0)
    local face, size = text:GetFont()
    if face then text:SetFont(face, size, "OUTLINE") end
    local group = frame:CreateAnimationGroup()
    local function Alpha(order, from, to, duration)
        local a = group:CreateAnimation("Alpha")
        a:SetOrder(order)
        a:SetFromAlpha(from)
        a:SetToAlpha(to)
        a:SetDuration(duration)
        return a
    end
    -- the same two steps as the settle bounce of the die, so the pop works with SetScale as well (DiceWidget)
    local function Scale(order, duration)
        local a = group:CreateAnimation("Scale")
        a:SetOrder(order)
        a:SetDuration(duration)
        a:SetOrigin("CENTER", 0, 0)
        return a
    end
    local wait = Alpha(1, 0, 0, 0.01) -- unseen while the words of other cards go first
    local grow = Scale(2, 0.12)
    Alpha(2, 0, 1, 0.12)
    local settle = Scale(3, 0.18)
    local rise = group:CreateAnimation("Translation")
    rise:SetOrder(4)
    rise:SetDuration(0.35)
    rise:SetOffset(0, 10)
    local fadeOut = Alpha(4, 1, 0, 0.35)
    group:SetScript("OnFinished", function() frame:Hide() end)
    card.callout = { frame = frame, text = text, glow = glow, group = group, wait = wait, grow = grow, settle = settle,
        rise = rise, fadeOut = fadeOut, delay = 0 }
end

local function CreateCard(parent)
    local card = CreateFrame("Frame", nil, parent, BACKDROP_TPL)
    card:SetSize(360, 118)
    card:EnableMouse(true)
    card:SetMovable(false)
    if card.RegisterForDrag then
        card:RegisterForDrag("LeftButton")
        card:SetScript("OnDragStart", StartStageDrag)
        card:SetScript("OnDragStop", StopStageDrag)
    end
    card:SetScript("OnMouseDown", CardMouseDown)

    if card.SetBackdrop then
        card:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 12, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
    end
    card.borderStyle = "TOOLTIP"
    card.bgc = { 0, 0, 0 } -- the colour of the card ground (what the text has to stand out against)

    -- plain click on the card body: a minimized roll opens again (F7: Shift-click on a finished card
    -- puts its result into the chat edit box; nothing is ever sent)
    card:SetScript("OnMouseUp", CardMouseUp)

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
    -- D1: stack size at the icon, a lock for bind-on-pickup
    local countText = iconBtn:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    countText:SetPoint("BOTTOMRIGHT", iconBtn, "BOTTOMRIGHT", -3, 3)
    iconBtn.countText = countText
    local lock = iconBtn:CreateTexture(nil, "OVERLAY")
    lock:SetSize(12, 14)
    lock:SetPoint("TOPLEFT", iconBtn, "TOPLEFT", 2, -2)
    if lock.SetAtlas then
        lock:SetAtlas("AdventureMapIcon-Lock")
    end
    lock:Hide()
    iconBtn.lock = lock
    iconBtn:SetScript("OnEnter", function(self)
        ShowItemTooltip(card, self)
        if self.RegisterEvent then self:RegisterEvent("MODIFIER_STATE_CHANGED") end
    end)
    iconBtn:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
        if self.UnregisterEvent then self:UnregisterEvent("MODIFIER_STATE_CHANGED") end
    end)
    iconBtn:SetScript("OnEvent", function(self)
        if self:IsMouseOver() then ShowItemTooltip(card, self) end
    end)
    iconBtn:SetScript("OnClick", function()
        if card.session and card.session.itemLink then
            if IsAltKeyDown and IsAltKeyDown() and card.session.kind == "ITEM" then
                RollStageUI:ToggleWish(card.session) -- C14
            elseif HandleModifiedItemClick then
                HandleModifiedItemClick(card.session.itemLink)
            end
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

    -- F6: the whole title row is clickable (Shift = chat link, Ctrl = try on), not only the icon
    local titleBtn = CreateFrame("Button", nil, card)
    titleBtn:SetPoint("TOPLEFT", titleText, "TOPLEFT", 0, 0)
    titleBtn:SetPoint("BOTTOMRIGHT", titleText, "BOTTOMRIGHT", 0, 0)
    titleBtn:SetScript("OnEnter", function(self)
        ShowItemTooltip(card, self)
        if self.RegisterEvent then self:RegisterEvent("MODIFIER_STATE_CHANGED") end
    end)
    titleBtn:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
        if self.UnregisterEvent then self:UnregisterEvent("MODIFIER_STATE_CHANGED") end
    end)
    titleBtn:SetScript("OnEvent", function(self)
        if self:IsMouseOver() then ShowItemTooltip(card, self) end
    end)
    titleBtn.card = card
    titleBtn:SetScript("OnMouseDown", LineMouseDown)
    if titleBtn.RegisterForDrag then
        titleBtn:RegisterForDrag("LeftButton")
        titleBtn:SetScript("OnDragStart", LineDragStart)
        titleBtn:SetScript("OnDragStop", LineDragStop)
    end
    titleBtn:SetScript("OnClick", function()
        local s = card.session
        if JustDragged() then return end
        if s and s.minimized and not s.settled then
            RollStageUI:ExpandCard(s.id)
        elseif s and s.itemLink and IsAltKeyDown and IsAltKeyDown() and s.kind == "ITEM" then
            RollStageUI:ToggleWish(s) -- C14
        elseif s and s.itemLink and HandleModifiedItemClick then
            HandleModifiedItemClick(s.itemLink)
        end
    end)
    card.titleBtn = titleBtn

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
    dice.onFinished = function()
        RollStageUI:OnDiceFinished(card)
    end
    card.dice = dice

    -- Anchor of the button row; the chip with the own choice and the participant list hang on it
    local rowAnchor = CreateFrame("Frame", nil, card)
    rowAnchor:SetSize(1, 22)
    rowAnchor:SetPoint("TOPLEFT", iconBtn, "BOTTOMLEFT", 0, -8)
    card.rowAnchor = rowAnchor
    local deja = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    deja:SetPoint("TOPLEFT", rowAnchor, "BOTTOMLEFT", 0, -4)
    deja:SetJustifyH("LEFT")
    deja:SetWordWrap(false)
    deja:Hide()
    card.dejaText = deja
    -- C12: who reserved the item (loot cards) / what the reservation of the round is (raid card); one or two lines
    local sr = card:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sr:SetPoint("TOPLEFT", rowAnchor, "BOTTOMLEFT", 0, -4)
    sr:SetJustifyH("LEFT")
    sr:SetJustifyV("TOP")
    sr:SetWordWrap(true)
    if sr.SetMaxLines then sr:SetMaxLines(2) end
    sr:Hide()
    card.srText = sr
    local chip = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    chip:SetPoint("LEFT", rowAnchor, "LEFT", 0, 0)
    chip:SetJustifyH("LEFT")
    chip:Hide()
    card.choiceChip = chip

    -- Replacement Roll Action Buttons
    card.btnNeed = CreateRollActionButton(card, Addon:L("ROLL_NEED"), Addon.ROLL_COLORS.NEED, "BTN_NEED_TT", 1)
    card.btnGreed = CreateRollActionButton(card, Addon:L("ROLL_GREED"), Addon.ROLL_COLORS.GREED, "BTN_GREED_TT", 2)
    card.btnDE = CreateRollActionButton(card, Addon:L("ROLL_DE"), Addon.ROLL_COLORS.DE, "BTN_DE_TT", 3)
    card.btnPass = CreateRollActionButton(card, Addon:L("ROLL_PASS"), Addon.ROLL_COLORS.PASS, "BTN_PASS_TT", 0)
    card.btnNeed.labelKey, card.btnGreed.labelKey, card.btnDE.labelKey, card.btnPass.labelKey = "ROLL_NEED", "ROLL_GREED", "ROLL_DE", "ROLL_PASS"
    CreateDuelParts(card)
    CreateGiveButton(card)

    -- Participant lines (up to 5 shown cleanly; the raid roll card has a sixth one for "+N")
    card.lines = {}
    for i = 1, 6 do
        local fs = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        card.lines[i] = fs
    end

    CreateLineButtons(card)

    -- C14: a golden glow behind the card of a wish list item; it pulses (pre-allocated, played only with motion)
    local glow = card:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("TOPLEFT", card, "TOPLEFT", 2, -2)
    glow:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -2, 2)
    glow:SetColorTexture(1.0, 0.82, 0.20, 0.22)
    glow:Hide()
    card.wishGlow = glow
    local pulse = glow:CreateAnimationGroup()
    pulse:SetLooping("BOUNCE")
    local pa = pulse:CreateAnimation("Alpha")
    pa:SetFromAlpha(0.35)
    pa:SetToAlpha(1.0)
    pa:SetDuration(0.9)
    card.wishPulse = pulse

    -- reveal of the participant lines after the die has settled (D2)
    local revealer = CreateFrame("Frame", nil, card)
    card.revealer = revealer

    -- transitions (D3): pre-allocated, played only with motion
    local fadeIn = card:CreateAnimationGroup()
    local fi = fadeIn:CreateAnimation("Alpha")
    fi:SetFromAlpha(0)
    fi:SetToAlpha(1)
    fi:SetDuration(FADE_IN)
    card.fadeIn = fadeIn
    local fadeOut = card:CreateAnimationGroup()
    local fo = fadeOut:CreateAnimation("Alpha")
    fo:SetFromAlpha(1)
    fo:SetToAlpha(0)
    fo:SetDuration(FADE_OUT)
    fadeOut:SetScript("OnFinished", function()
        if card.fadingOut then
            RollStageUI:ReleaseCard(card)
        end
    end)
    card.fadeOut = fadeOut
    CreateCallout(card)

    return card
end

function RollStageUI:AcquireCard()
    for _, card in ipairs(self.cardPool) do
        if not card.inUse then
            card.inUse = true
            card:EnableMouse(true)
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
    if self.armedCard == card then self.armedCard = nil end
    -- a hidden card gets no OnDragStop: without this the stage would stick to the cursor
    local held = self.dragAnchor
    if held and held.dragCard == card then StopStageDrag() end
    if card.queuedState or card.queueBadge then
        card.queuedState = nil
        if card.queueBadge then card.queueBadge:Hide() end
        if self.frontCard == card then self.frontCard = nil end
    end
    if card.session then self.queuedMini[card.session.id] = nil end
    card.fadingOut = false
    if card.fadeOut and card.fadeOut:IsPlaying() then card.fadeOut:Stop() end
    if card.fadeIn and card.fadeIn:IsPlaying() then card.fadeIn:Stop() end
    if card.dice then card.dice:StopAll() end
    Addon.WinFx:Stop(card) -- 6b: a reused card carries nothing of the last win animation
    card.winFxFor, card.inBegin = nil, nil
    card.revealing, card.deferResult = false, false
    card.revealer:SetScript("OnUpdate", nil)
    card:SetScript("OnUpdate", nil)
    card.inUse = false
    card.session = nil
    card.timerElapsed = nil
    card.lastShownSec = nil
    card.slotOffset = nil
    card.slotCol = nil
    card.drawOff, card.drawCol, card.tgtOff, card.glideT = nil, nil, nil, nil
    card.clickLockUntil = nil
    card.armUntil = nil
    card.duelBtn:Hide()
    card.duelBtn:SetEnabled(true)
    card.duelBtn:SetWidth(150)
    card.duelBtn:ClearAllPoints()
    card.duelBtn:SetPoint("BOTTOMRIGHT", card, "BOTTOMRIGHT", -10, 8)
    card.giveBtn:Hide() -- C11: a reused card carries nothing of its last raid roll
    card.giveBtn:SetEnabled(true)
    card.giveBtn.text:SetText("")
    card.rivalText:Hide()
    card.keyMark:Hide()
    card.wishGlow:Hide() -- a reused card carries nothing of its last roll
    card.srText:Hide()
    card.srText:SetText("")
    if card.wishPulse:IsPlaying() then card.wishPulse:Stop() end
    for _, b in ipairs(card.lineBtns) do b.p, b.unusual = nil, nil b:Hide() end
    MarkPass(card, false) -- the next roll on this card does not inherit a marked Pass button
    card:SetAlpha(1)
    card:Hide()
end

-- a card leaves the stage: with motion it fades out first (its buttons are inert meanwhile)
function RollStageUI:RetireCard(card)
    if Motion() and card.fadeOut and card:IsVisible() and C_Timer and C_Timer.After then
        card.fadingOut = true
        card.clickLockUntil = GetTime() + FADE_OUT + 1
        card:EnableMouse(false)
        card.fadeOut:Play()
        -- an animation on a hidden stage (combat) never reports its end: release the card anyway
        local token = (card.retireToken or 0) + 1
        card.retireToken = token
        C_Timer.After(FADE_OUT + 0.1, function()
            if card.fadingOut and card.retireToken == token then
                RollStageUI:ReleaseCard(card)
            end
        end)
    else
        self:ReleaseCard(card)
    end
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
        if card.session and (card.session.settled or card.session.kind == "RAID") then
            self.lastDismissed = card.session -- F8 (a raid roll goes on counting without its card, /fr last brings it back)
        end
        self:RetireCard(card)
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
    if card and card.queuedState and IsAwaitingLocalChoice(card) then return true end -- waits in the action field
    return card and self.anchor:IsShown() and card:IsShown() and card.btnPass:IsShown() and true or false
end

-- X button: closing an undecided roll minimizes it to a chip and hands it over to its Blizzard frame.
-- Without such a frame (Blizzard only has four) the card stays, otherwise the roll would silently time out.
function RollStageUI:CloseCard(sessionId)
    local card = self:FindActiveCard(sessionId)
    if not card then return end
    if self:IsPendingRealRoll(card) then
        if not Addon:HasBlizzardRollFrame(card.session.rollID) then
            Addon:Print(Addon:L("ROLL_CARD_KEPT"))
            return
        end
        card.session.handedToBlizzard = true
        card.session.minimized = true
        self:PopulateCard(card, card.session, nil)
        self:ReflowCards()
        Addon:ApplyBlizzardRollFrameVisibility()
        return
    end
    Addon.RollEngine:CancelDuel(card.session)
    self:DismissCard(sessionId)
end

-- the chip opens again: the card takes the roll back from Blizzard's frame
function RollStageUI:ExpandCard(sessionId)
    local card = self:FindActiveCard(sessionId)
    if not card or not card.session.minimized then return end
    card.session.minimized = false
    card.session.handedToBlizzard = false
    self:PopulateCard(card, card.session, nil)
    card.clickLockUntil = GetTime() + CLICK_LOCK_SECONDS
    self:ReflowCards()
    Addon:ApplyBlizzardRollFrameVisibility()
end

-- how long a finished card stays: own win and "anything else" use autoHideSeconds, a roll somebody
-- else won and a roll everybody passed have their own times (0 = stays)
function RollStageUI:AutoHideDelay(session)
    local cfg = Addon:GetConfig()
    if session and session.kind == "RECAP" then
        return 120 -- time to read it and to click "post"; the mouse over the card holds it back
    end
    if session and session.kind == "RAID" then
        -- a running round keeps its card; the result stays long enough for the button (0 = stays)
        if not session.finished or (cfg.autoHideSeconds or 12) <= 0 then return 0 end
        return 120
    end
    if session and session.settled then
        if session.outcome == "ALL_PASSED" then
            return cfg.autoHideAllPassed or 3
        elseif session.outcome == "WON" and session.winner and not Addon:IsLocalPlayer(session.winner) then
            return cfg.autoHideLost or 5
        end
    end
    return cfg.autoHideSeconds or 12
end

function RollStageUI:ScheduleAutoHide(sessionId)
    local card = self:FindActiveCard(sessionId)
    local delay = self:AutoHideDelay(card and card.session)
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

-- Timer bar colour: blue, yellow below half, red below a fifth; the last 5 s pulse (not with reduced motion)
local TIMER_COLORS = {
    { 0.22, 0.74, 0.97, 0.95 },
    { 0.98, 0.80, 0.20, 0.95 },
    { 0.96, 0.28, 0.28, 0.95 },
}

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
    local c = TIMER_COLORS[(frac > 0.5 and 1) or (frac > 0.2 and 2) or 3]
    local a = c[4]
    if left <= 5 and left > 0 and Motion() then
        a = 0.55 + 0.4 * (0.5 + 0.5 * sin(GetTime() * 8))
    end
    self.timerFill:SetColorTexture(c[1], c[2], c[3], a)

    -- F4: an armed second click runs out
    if self.armUntil and GetTime() > self.armUntil then
        RollStageUI:Disarm()
    end
    -- D9: a tone shortly before an unanswered roll runs out, once per roll
    if left <= 5 and left > 0 and not self.session.warnPlayed and IsAwaitingLocalChoice(self) and not self.session.isSimulated then
        self.session.warnPlayed = true
        Addon:PlayRollSound("WARN", true)
    end

    local sec = floor(left + 0.5)
    if self.lastShownSec ~= sec then
        self.lastShownSec = sec
        local text = "|cffcbd5e1" .. (Addon:CardText("cardTextTimer", "ROLL_SECONDS_LEFT", sec) or "") .. "|r"
        self.subText:SetText(InkIf(self, text))
    end
end

-- C10: the countdown of a raid roll card. Only the display: the round ends by the timer of RaidRoll, whether this card is
-- visible, hidden or closed.
local function RaidTimerOnUpdate(self, elapsed)
    local s = self.session
    if not s or s.kind ~= "RAID" or s.phase ~= "RUNNING" then
        self:SetScript("OnUpdate", nil)
        return
    end
    self.timerElapsed = (self.timerElapsed or 0) + elapsed
    if self.timerElapsed < 0.1 then
        return
    end
    self.timerElapsed = 0
    local left = max(0, s.endsAtGT - GetTime())
    local frac = min(1, left / max(1, s.seconds or 15))
    self.timerFill:SetWidth(max(1, self.timerBg:GetWidth() * frac))
    local c = TIMER_COLORS[(frac > 0.5 and 1) or (frac > 0.2 and 2) or 3]
    local a = c[4]
    if left <= 5 and left > 0 and Motion() then
        a = 0.55 + 0.4 * (0.5 + 0.5 * sin(GetTime() * 8))
    end
    self.timerFill:SetColorTexture(c[1], c[2], c[3], a)
    local sec = ceil(left)
    if self.lastShownSec ~= sec then
        self.lastShownSec = sec
        if self.condensedApplied then
            self.titleText:SetText(InkIf(self, Addon.RaidRoll:Title(s, true)))
        else
            self.subText:SetText(InkIf(self, Addon.RaidRoll:SubText(s)))
        end
    end
end

-- ---------------------------------------------------------------------------------------------------
-- Model (pure data, testable): everything a card shows, without touching a frame
-- ---------------------------------------------------------------------------------------------------
local CHOICE_LABEL_KEY = { NEED = "ROLL_NEED", GREED = "ROLL_GREED", DE = "ROLL_DE", PASS = "ROLL_PASS" }

local function FindMine(session)
    for _, p in ipairs(session.participants or {}) do
        if Addon:IsLocalPlayer(p.name) then
            return p
        end
    end
    return nil
end

-- which of the four buttons a card offers, and whether each is enabled (E17 for Disenchant)
local function BuildButtons(session, cfg)
    local b = {
        need = { show = session.canNeed ~= false, enabled = true },
        greed = { show = session.canGreed ~= false, enabled = true },
        de = { show = false, enabled = false },
        pass = { show = true, enabled = true },
    }
    local mode = cfg.showDisenchantButton or "AUTO"
    if session.canDisenchant == true then
        b.de.show = mode ~= "NEVER"
        b.de.enabled = true
    elseif mode == "ALWAYS" then
        b.de.show = true
        b.de.enabled = false
    end
    return b
end

-- Participant lines for the list: sorted, passes folded into one summary line when there are several,
-- at most `limit` lines with a "+N more" summary. Returns { {p = participant | text = string} }, hiddenCount.
-- The lines of a card: the winner and the player himself keep their own line, everybody else is folded by choice — four
-- people who all picked greed become one line ("Greed ×4"), plus who never picked at all. With five people and one line
-- per pick the results pile grew over the screen for a single item; one line per choice keeps it readable.
local CHOICE_ORDER = { "NEED", "GREED", "DE", "PASS" }

-- group members that have no entry for this roll at all: the roster minus the participants (the player himself is his own
-- line, so he is not repeated here)
local function NonRollers(session)
    local seen = {}
    for _, p in ipairs(session.participants or {}) do
        seen[Addon:NormalizePlayerKey(p.name)] = true
    end
    local out = {}
    local function add(unit)
        if not (UnitExists and UnitExists(unit)) then return end
        local name = Addon:GetUnitNameSafe(unit)
        if not name then return end
        local key = Addon:NormalizePlayerKey(name)
        if key ~= "" and not seen[key] then
            out[#out + 1] = Addon:StripRealm(name)
        end
    end
    add("player")
    for i = 1, 4 do add("party" .. i) end
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do add("raid" .. i) end
    end
    return out
end

local function BuildLines(session, limit)
    local mine = FindMine(session)
    local lines, groups = {}, {}
    -- C3: only when switched on; a hint for the player, never shown to anybody else
    local classHints = Addon:GetConfig().classHints and Addon.ItemRules
    local function unusual(p)
        if not (classHints and p.rollType == "NEED" and session.itemLink) then return nil end
        local class = p.classFile or (Addon.History and Addon.History:FindClassInActiveRun(p.name))
        return classHints:UnusualNeed(class, session.itemLink) and true or nil
    end
    for _, p in ipairs(session.participants or {}) do
        local own = p.isWinner or (mine and p == mine) or nil
        -- a class hint means one name: with hints switched on, Need picks keep their own line so the mark can point at
        -- the player who wears the wrong thing
        if not own and classHints and p.rollType == "NEED" then own = true end
        if own then
            lines[#lines + 1] = { p = p, unusual = unusual(p) }
        else
            local key = p.rollType or "PASS"
            local g = groups[key]
            if not g then
                g = { list = {} }
                groups[key] = g
            end
            g.list[#g.list + 1] = p
            if unusual(p) then g.unusual = true end
        end
    end
    local list = {}
    for _, key in ipairs(CHOICE_ORDER) do list[#list + 1] = key end
    for key in pairs(groups) do
        local known = false
        for _, k in ipairs(CHOICE_ORDER) do if k == key then known = true end end
        if not known then list[#list + 1] = key end
    end
    for _, key in ipairs(list) do
        local g = groups[key]
        if g and #g.list == 1 then
            lines[#lines + 1] = { p = g.list[1] }
        elseif g then
            local names, extra = {}, 0
            for i, p in ipairs(g.list) do
                if i <= 4 then names[#names + 1] = Addon:StripRealm(p.name or "?") else extra = extra + 1 end
            end
            local label = Addon:L(CHOICE_LABEL_KEY[key] or "ROLL_PASS")
            local text = Addon:L("ROLL_CHOICE_COUNT", label, #g.list) .. ": " .. table.concat(names, ", ")
            if extra > 0 then text = text .. Addon:L("ROLL_MORE_NAMES", extra) end
            lines[#lines + 1] = { text = "|cff94a3b8" .. text .. "|r", unusual = g.unusual }
        end
    end
    -- who never picked: only once the roll is over, and only when more than one person took part (with a single pick
    -- "everybody else did nothing" is noise and it would change the card's height under the mouse)
    if session.settled and #(session.participants or {}) >= 2 then
        local missing = NonRollers(session)
        if #missing > 0 then
            local names, extra = {}, 0
            for i, name in ipairs(missing) do
                if i <= 4 then names[#names + 1] = name else extra = extra + 1 end
            end
            local text = Addon:L("ROLL_NOT_ROLLED", table.concat(names, ", "))
            if extra > 0 then text = text .. Addon:L("ROLL_MORE_NAMES", extra) end
            lines[#lines + 1] = { text = "|cff94a3b8" .. text .. "|r" }
        end
    end
    -- the card can only show so many lines; the last one says how many were left out
    if limit and limit > 0 and #lines > limit then
        local shown = {}
        for i = 1, limit - 1 do shown[i] = lines[i] end
        shown[limit] = { text = "|cff94a3b8" .. Addon:L("ROLL_MORE_PARTICIPANTS", #lines - (limit - 1)) .. "|r" }
        return shown, #lines - (limit - 1)
    end
    return lines, 0
end

function RollStageUI:BuildCardModel(session)
    local cfg = Addon:GetConfig()
    local m = { kind = session.kind }
    m.isMyWin = Addon:IsLocalPlayer(session.winner)
    if session.kind ~= "ITEM" then
        return m
    end
    local mine = FindMine(session)
    m.myRoll = mine and mine.rollValue or nil
    m.myRollType = mine and mine.rollType or nil
    m.settled = session.settled and true or false
    m.minimized = (session.minimized or self.queuedMini[session.id]) and not session.settled and not session.localRolled and true or false
    m.title = session.itemName or session.itemLink or "Item"
    m.quality = session.quality
    m.texture = session.texture
    m.count = tonumber(session.count) or 1
    m.bop = session.bop and true or false

    if m.settled then
        if session.outcome == "ALL_PASSED" then
            local guess = session.inferred and (" (" .. Addon:L("HIST_INFERRED") .. ")") or ""
            m.sub = "|cff94a3b8" .. (Addon:CardText("cardTextAllPassed", "ROLL_ALL_PASSED") or "") .. guess .. "|r"
        elseif session.winner then
            local wName = Addon:FormatPlayerName(session.winner, session.winnerClass)
            local reason = GetRollLabel(session.winType)
            local prefixColor = m.isMyWin and "|cff34d399" or "|cffcbd5e1"
            local guess = session.inferred and (" |cff94a3b8(" .. Addon:L("HIST_INFERRED") .. ")|r") or ""
            m.sub = prefixColor .. (Addon:CardText("cardTextWon", "ROLL_WON_BY", wName, reason) or "") .. "|r" .. guess
        end
        m.win = session.outcome == "WON" and m.isMyWin
    else
        m.sub = "|cffcbd5e1" .. (Addon:CardText("cardTextPending", "ROLL_PENDING") or "") .. "|r"
    end

    -- C13: the vendor price and the auction value next to the status line (BoP items have no auction value)
    if Addon.PriceSource and session.itemID and not session.isSimulated then
        local price = Addon.PriceSource:CardText(session.itemID, m.count, m.bop)
        if price and m.sub then
            m.sub = m.sub .. "  " .. price
        end
    end

    m.showButtons = cfg.replaceBlizzardRollFrames and not session.settled and not session.localRolled and not m.minimized
    m.buttons = BuildButtons(session, cfg)

    -- the own choice stays visible after the click: "You: Need"
    local choice = session.myChoice or m.myRollType
    if not session.settled and session.localRolled and choice and CHOICE_LABEL_KEY[choice] then
        m.chip = Addon:L("CHIP_YOU", Addon:L(CHOICE_LABEL_KEY[choice]))
        m.chipColor = Addon.ROLL_COLORS[choice] or Addon.ROLL_COLORS.NEED
    end

    -- the die: what it shows when nothing is animated
    if m.settled then
        if m.isMyWin then
            local displayVal = m.myRoll or session.winRoll or "-"
            m.dice = { displayVal, (displayVal == 100) and Addon.ROLL_COLORS.CRIT100 or Addon.ROLL_COLORS.WIN, 0.65 }
        elseif m.myRoll then
            m.dice = { m.myRoll, { 0.42, 0.47, 0.56, 1.0 }, 0 }
        else
            m.dice = { "-", Addon.ROLL_COLORS.PASS, 0 }
        end
    elseif m.myRoll then
        m.dice = { m.myRoll, Addon.ROLL_COLORS[m.myRollType] or Addon.ROLL_COLORS.NEED, 0.20 }
    else
        m.dice = { Addon:DieIdleText(), Addon.ROLL_COLORS.NEED, 0.12 }
    end

    -- the line under the buttons: wish list (C14), pass suggestion (F3), upgrade (C15), what this item has been so far (C2;
    -- the index is built once, never per frame). Computed once per roll, nothing here asks the client.
    local parts = {}
    if not session.settled and not session.isSimulated then
        if session.wish then
            local tag = session.wishSource == "LEVELING_BIS" and Addon:L("WISH_TAG_SRC", "Leveling BiS") or Addon:L("WISH_TAG")
            parts[#parts + 1] = "|cffffd24d" .. tag .. "|r"
        end
        if session.passReason then parts[#parts + 1] = "|cffffffff" .. Addon:L("PASSHINT_" .. session.passReason) .. "|r" end
        if session.upgrade ~= nil and Addon.ItemRules then parts[#parts + 1] = Addon.ItemRules:UpgradeText(session.upgrade) end
        if session.itemID and Addon.History and Addon.History.GetItemStat then
            local st = Addon.History:GetItemStat(session.itemID)
            if st and st.seen > 0 then
                parts[#parts + 1] = Addon:L("DEJA_LINE", st.seen, st.rolled, st.won)
            end
        end
    end
    if #parts > 0 then m.deja = table.concat(parts, "  |  ") end

    -- C12: who reserved the item. Only a hint: it never touches the buttons, the keys, "pass the rest" or the result.
    if not session.settled and not session.isSimulated and session.itemID and Addon.SoftRes then
        local info = Addon.SoftRes:CardInfo(session.itemID)
        if info then m.reserve, m.reserveOwn = info.text, info.own end
    end

    m.lines = {}
    m.hidden = 0
    if cfg.showParticipantList and #(session.participants or {}) > 0 and not m.minimized then
        m.lines, m.hidden = BuildLines(session, 5)
    end
    return m
end

-- ---------------------------------------------------------------------------------------------------
-- Layout: put a model onto the card's frames
-- ---------------------------------------------------------------------------------------------------
local CONDENSED_HEIGHT = 30
local CHIP_HEIGHT = 26
local PASS_GAP = 12

local function VisibleButtons(card)
    local list = {}
    for _, b in ipairs({ card.btnNeed, card.btnGreed, card.btnDE }) do
        if b:IsShown() then list[#list + 1] = b end
    end
    return list
end

-- the other players who chose Need, Greed, Disenchant or Pass while the own choice is still open (from the chat
-- lines and the loot history, as far as the client tells them before the roll ends)
function RollStageUI.OthersChose(session, rollType)
    if type(session) ~= "table" or session.kind ~= "ITEM" or session.settled or not rollType then return nil end
    local names = {}
    for _, p in ipairs(session.participants or {}) do
        if p.rollType == rollType and p.name and not Addon:IsLocalPlayer(p.name) then
            names[#names + 1] = Addon:StripRealm(p.name)
        end
    end
    return names
end

-- the label of a button for the width it has: the full word, or its first letters with a dot (the tooltip
-- always has the full word). UTF-8 safe, never below two characters. Each button carries the number of players
-- who already chose it, so it is seen before the own click.
FitLabel = function(card, btn, w)
    local label
    local armed = RollStageUI.armedCard == card and btn == card.btnNeed
    if armed then
        label = Addon:L("BTN_NEED_SURE")
    else
        label = Addon:L(btn.labelKey or "ROLL_NEED")
    end
    local badge, count = "", 0
    if not armed then
        local others = RollStageUI.OthersChose(card.session, CHOICE_OF_BUTTON[btn.rollChoice])
        count = others and #others or 0
        if count > 0 then badge = " |cfffbbf24" .. count .. "|r" end
    end
    btn.choiceCount = count
    local chars = {}
    for ch in label:gmatch("[%z\1-\127\194-\244][\128-\191]*") do chars[#chars + 1] = ch end
    local text = label
    local keep = #chars
    btn.text:SetText(text .. badge)
    while keep > 1 and btn.text:GetStringWidth() + 8 > w do
        keep = keep - 1
        text = table.concat(chars, "", 1, keep) .. "."
        btn.text:SetText(text .. badge)
    end
    if armed then
        btn.text:SetText("|cfffbbf24" .. text .. "|r")
    end
end

-- full density: Need / Greed / Disenchant on the left, Pass set apart
local function LayoutButtonsFull(card, width)
    local list = VisibleButtons(card)
    local n = #list + 1
    local availW = max(160, width - 102)
    local gap = 4
    local extra = #list > 0 and PASS_GAP or 0
    local btnW = max(40, floor((availW - gap * (n - 1) - extra) / n))
    local prev
    for _, b in ipairs(list) do
        b:SetWidth(btnW)
        b:ClearAllPoints()
        if prev then
            b:SetPoint("LEFT", prev, "RIGHT", gap, 0)
        else
            b:SetPoint("TOPLEFT", card.rowAnchor, "TOPLEFT", 0, 0)
        end
        prev = b
    end
    card.btnPass:SetWidth(btnW)
    card.btnPass:ClearAllPoints()
    if prev then
        card.btnPass:SetPoint("LEFT", prev, "RIGHT", gap + PASS_GAP, 0)
    else
        card.btnPass:SetPoint("TOPLEFT", card.rowAnchor, "TOPLEFT", 0, 0)
    end
    for _, b in ipairs(list) do FitLabel(card, b, btnW) end
    FitLabel(card, card.btnPass, btnW)
end

-- slim row: the whole stack is crowded (overflow) or this roll is small by the player's own rules (E2/E3)
local function Dense(session)
    return RollStageUI.condensed or (session and session.compactRow) or false
end

local function RestoreFullLayout(card)
    card.condensedApplied = false
    card.iconBtn:SetSize(38, 38)
    card.iconBtn:ClearAllPoints()
    card.iconBtn:SetPoint("TOPLEFT", card, "TOPLEFT", 10, -10)
    card.dice:Show()
    card.subText:SetJustifyH("LEFT")
    card.titleText:ClearAllPoints()
    card.titleText:SetPoint("TOPLEFT", card.iconBtn, "TOPRIGHT", 8, -1)
    card.titleText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
    card.subText:ClearAllPoints()
    card.subText:SetPoint("TOPLEFT", card.titleText, "BOTTOMLEFT", 0, -3)
    card.subText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
    card.subText:Show()
    card.timerBg:ClearAllPoints()
    card.timerBg:SetPoint("TOPLEFT", card.subText, "BOTTOMLEFT", 0, -4)
    card.timerBg:SetHeight(4)
    card.timerFill:SetHeight(4)
    card.choiceChip:ClearAllPoints()
    card.choiceChip:SetPoint("LEFT", card.rowAnchor, "LEFT", 0, 0)
    card.closeBtn:ClearAllPoints()
    card.closeBtn:SetPoint("TOPRIGHT", card, "TOPRIGHT", -5, -5)
end

-- Overflow mode: one slim row per card (icon, name, buttons or result) so that every open card stays on screen.
local function ApplyDensity(card, session, model)
    if not Dense(session) then
        if card.condensedApplied then
            RestoreFullLayout(card)
        end
        return
    end
    card.condensedApplied = true
    local width = Addon:GetConfig().cardWidth or 360
    card:SetSize(width, CONDENSED_HEIGHT)
    if session.compactRow then card.fullHeight = CONDENSED_HEIGHT end
    for i = 1, #card.lines do
        card.lines[i]:Hide()
        card.lines[i].revealable = false
    end
    card.dice:Hide()
    card.dejaText:Hide()
    card.srText:Hide()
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
    card.choiceChip:ClearAllPoints()
    if isItem and card.btnPass:IsShown() then
        local list = VisibleButtons(card)
        list[#list + 1] = card.btnPass
        -- width from the text, shrunk evenly when the row does not fit next to a minimal title (E5)
        local room = width - 34 - 24 - 60 - 3 * #list - PASS_GAP / 2
        local widths, total = {}, 0
        for i, b in ipairs(list) do
            b.text:SetText(Addon:L(b.labelKey or "ROLL_NEED"))
            widths[i] = max(34, min(84, ceil(b.text:GetStringWidth()) + 12))
            total = total + widths[i]
        end
        local factor = total > room and room / total or 1
        for i, b in ipairs(list) do
            local w = max(28, floor(widths[i] * factor))
            b:SetSize(w, 22)
            FitLabel(card, b, w)
        end
        card.btnPass:ClearAllPoints()
        card.btnPass:SetPoint("RIGHT", card, "RIGHT", -24, 0)
        for i = #list - 1, 1, -1 do
            list[i]:ClearAllPoints()
            list[i]:SetPoint("RIGHT", list[i + 1], "LEFT", i == #list - 1 and -(3 + PASS_GAP / 2) or -3, 0)
        end
        card.titleText:SetPoint("RIGHT", list[1], "LEFT", -6, 0)
        card.subText:Hide()
    elseif isItem and model and model.chip then
        card.choiceChip:SetPoint("RIGHT", card, "RIGHT", -24, 0)
        card.choiceChip:Show()
        card.titleText:SetPoint("RIGHT", card.choiceChip, "LEFT", -6, 0)
        card.subText:Hide()
    else
        card.titleText:SetPoint("RIGHT", card, "CENTER", 30, 0)
        card.subText:SetPoint("LEFT", card, "CENTER", 36, 0)
        card.subText:SetPoint("RIGHT", card, "RIGHT", -24, 0)
        card.subText:Show()
    end
    if card.duelBtn:IsShown() then
        card.duelBtn:ClearAllPoints()
        card.duelBtn:SetPoint("RIGHT", card, "RIGHT", -24, 0)
        card.subText:Hide()
        card.rivalText:Hide()
        card.titleText:SetPoint("RIGHT", card.duelBtn, "LEFT", -6, 0)
    end
    card.timerBg:ClearAllPoints()
    card.timerBg:SetPoint("BOTTOMLEFT", card, "BOTTOMLEFT", 6, 3)
    card.timerBg:SetSize(width - 12, 2)
    card.timerFill:SetHeight(2)
end

local function LineText(entry)
    if entry.text then
        return entry.text
    end
    local p = entry.p
    local tagColor = ROLL_TAG_COLORS[p.rollType] or "|cffcbd5e1"
    local valStr = p.rollValue and (" " .. tostring(p.rollValue)) or ""
    local winBadge = p.isWinner and " |cff34d399[" .. Addon:L("ROLL_WINNER") .. "]|r" or ""
    local mark = entry.unusual and " |cff94a3b8(*)|r" or ""
    return Addon:FormatPlayerName(p.name, p.classFile) .. " - " .. tagColor .. GetRollLabel(p.rollType) .. valStr .. "|r" .. mark .. winBadge
end

-- the minimized roll: icon, name and remaining time on one slim chip; the Blizzard frame has the buttons
local function LayoutChip(card, session, model)
    local width = min(Addon:GetConfig().cardWidth or 360, 230)
    card:SetSize(width, CHIP_HEIGHT)
    card.fullHeight = CHIP_HEIGHT
    card.condensedApplied = true
    for i = 1, #card.lines do
        card.lines[i]:Hide()
        card.lines[i].revealable = false
    end
    card.dice:Hide()
    card.closeBtn:Hide()
    card.btnNeed:Hide()
    card.btnGreed:Hide()
    card.btnDE:Hide()
    card.btnPass:Hide()
    card.choiceChip:Hide()
    card.dejaText:Hide()
    card.timerBg:Hide()
    card.timerFill:Hide()
    card.iconBtn:Show()
    card.iconBtn:SetSize(20, 20)
    card.iconBtn:ClearAllPoints()
    card.iconBtn:SetPoint("LEFT", card, "LEFT", 5, 0)
    card.titleText:ClearAllPoints()
    card.titleText:SetPoint("LEFT", card.iconBtn, "RIGHT", 6, 0)
    card.titleText:SetPoint("RIGHT", card, "RIGHT", -60, 0)
    card.subText:ClearAllPoints()
    card.subText:SetPoint("RIGHT", card, "RIGHT", -8, 0)
    card.subText:SetJustifyH("RIGHT")
    card.subText:Show()
    card:SetScript("OnUpdate", CardTimerOnUpdate)
    card.timerElapsed = 0.1
    card.lastShownSec = nil
end

-- E5: line and title height follow the font scale (14 px per participant line at 100 %)
local function LineHeight()
    return floor(14 * Addon:GetFontScale() + 0.5)
end

local function TitleExtra()
    return max(0, floor((Addon:GetFontScale() - 1) * 18 + 0.5))
end

-- a text of the reservation takes one line, or two when it is wider than the room it has
local function WrapLines(fs, avail)
    local w = fs:GetStringWidth()
    return (type(w) == "number" and w > avail) and 2 or 1
end

local function ApplyCardFonts(card)
    local A = Addon
    A:ApplyFont(card.titleText)
    A:ApplyFont(card.subText)
    A:ApplyFont(card.dejaText)
    A:ApplyFont(card.srText)
    A:ApplyFont(card.rivalText)
    A:ApplyFont(card.duelBtn.text)
    A:ApplyFont(card.giveBtn.text)
    A:ApplyFont(card.choiceChip)
    A:ApplyFont(card.iconBtn.countText)
    for _, fs in ipairs(card.lines) do A:ApplyFont(fs) end
    for _, b in ipairs({ card.btnNeed, card.btnGreed, card.btnDE, card.btnPass }) do A:ApplyFont(b.text) end
end

-- F3: "Pass" is marked (a bright border) when a rule suggests it; only a mark, the click and the keys are the player's
MarkPass = function(card, on)
    local btn = card.btnPass
    on = on and true or false
    if (btn.passMarked or false) == on then return end
    btn.passMarked = on
    if btn.SetBackdropBorderColor then
        local c = btn.baseColor
        if on then
            btn:SetBackdropBorderColor(1, 1, 1, 1)
            btn:SetBackdropColor(c[1] * 0.5, c[2] * 0.5, c[3] * 0.5, 0.98)
        else
            btn:SetBackdropBorderColor(c[1], c[2], c[3], 0.85)
            btn:SetBackdropColor(c[1] * 0.25, c[2] * 0.25, c[3] * 0.25, 0.92)
        end
    end
end

-- F11: the participant lines that are shown get a line button (hover only; clicks and drags go on to the card)
local function SyncLineButtons(card, session, model, hideResult)
    if session.kind ~= "ITEM" or model.minimized or hideResult or Dense(session) or not Addon:GetConfig().playerTooltips then return end
    for i, entry in ipairs(model.lines or {}) do
        local b = card.lineBtns[i]
        if b and entry.p and card.lines[i] and i <= (card.revealCount or 0) then
            b.p, b.unusual = entry.p, entry.unusual
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", card.lines[i], "TOPLEFT", 0, 0)
            b:SetPoint("BOTTOMRIGHT", card.lines[i], "BOTTOMRIGHT", 0, 0)
            b:Show()
        end
    end
end

-- C10: the raid roll card: title, countdown, the top five (Main spec before Off spec) with "+N", one button
local function LayoutRaid(card, session, width, compact)
    local R = Addon.RaidRoll
    local running = session.phase == "RUNNING"
    local dense = Dense(session)
    local rows = R:Rows(session)
    card.titleText:SetText(R:Title(session, dense))
    card.subText:SetText(R:SubText(session))
    if session.itemLink then card.titleBtn:Show() else card.titleBtn:Hide() end
    if running then
        card.timerBg:Show()
        card.timerFill:Show()
        card.timerElapsed = 0.1
        card.lastShownSec = nil
        card:SetScript("OnUpdate", RaidTimerOnUpdate)
    end

    local topAnchor = running and card.timerBg or card.subText
    -- C12: what the reservation of this round is (full cards only; a slim row has no room for a line)
    local resText = (not dense) and R:ReserveLine(session) or nil
    local resLines = 0
    if resText then
        card.srText:ClearAllPoints()
        card.srText:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -4)
        card.srText:SetPoint("RIGHT", card, "RIGHT", -84, 0)
        card.srText:SetText(resText)
        resLines = WrapLines(card.srText, width - 96)
        card.srText:SetHeight(resLines * LineHeight())
        card.srText:Show()
        topAnchor = card.srText
    else
        card.srText:Hide()
    end
    local top = R.TOP_ROWS
    local shown = min(#rows, top)
    local lineIdx = 0
    if not dense then
        for i = 1, shown + (#rows > top and 1 or 0) do
            lineIdx = i
            local fs = card.lines[i]
            fs:ClearAllPoints()
            if i == 1 then
                fs:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
            else
                fs:SetPoint("TOPLEFT", card.lines[i - 1], "BOTTOMLEFT", 0, -2)
            end
            fs:SetPoint("RIGHT", card, "RIGHT", -84, 0)
            if i <= shown then
                fs:SetText(R:LineText(rows[i], session))
            else
                fs:SetText("|cff94a3b8" .. Addon:L("ROLL_MORE_PARTICIPANTS", #rows - shown) .. "|r")
            end
            fs:Show()
            fs.revealable = false
        end
    end
    for i = lineIdx + 1, #card.lines do
        card.lines[i]:Hide()
    end

    local key, enabled = R:ButtonState(session)
    card.duelBtn.text:SetText(Addon:L("RAID_BTN_" .. key))
    card.duelBtn:SetWidth(max(150, ceil(card.duelBtn.text:GetStringWidth()) + 16))
    card.duelBtn:SetEnabled(enabled)
    card.duelBtn:Show()

    -- C11: the master looter's button sits in a row of its own above the announcement button (full cards only)
    local giveText, giveEnabled = nil, false
    if not dense and Addon.MasterLoot then giveText, giveEnabled = Addon.MasterLoot:CardButton(session) end
    if giveText then
        card.giveBtn.text:SetText(giveText)
        card.giveBtn:SetWidth(min(width - 20, max(150, ceil(card.giveBtn.text:GetStringWidth()) + 16)))
        card.giveBtn:SetEnabled(giveEnabled)
        card.giveBtn:Show()
    else
        card.giveBtn:Hide()
    end

    card.fullHeight = max(78, 52 + TitleExtra() + lineIdx * LineHeight() + (compact and 0 or 8) + (running and 8 or 0) + 30
        + (giveText and 28 or 0)
        + (resLines > 0 and (resLines * LineHeight() + 4) or 0))
    card:SetSize(width, card.fullHeight)
end

-- 6b: on a light card every text that stands directly on it is made dark enough (colour escapes of the texts and the
-- base colour of the lines); with a dark card the base colours are those of the font objects again
local function InkOne(fs, bg, base)
    local t = fs:GetText()
    if type(t) == "string" and t ~= "" then
        local n = Addon.Look.InkText(t, bg)
        if n ~= t then fs:SetText(n) end
    end
    if base then fs:SetTextColor(base[1], base[2], base[3], 1) end
end

local function ApplyInk(card)
    local light = Addon:GetTheme().light and true or false
    if not light and not card.inkLight then return end
    if light then
        local bg = card.bgc
        -- an item title and the chip have a colour of their own (quality, choice); the others only their escapes
        local own = card.session and card.session.kind ~= "ITEM"
        InkOne(card.titleText, bg, own and INK_TEXT or nil)
        InkOne(card.choiceChip, bg, nil)
        InkOne(card.subText, bg, INK_TEXT)
        InkOne(card.dejaText, bg, INK_MUTED)
        InkOne(card.srText, bg, INK_MUTED)
        InkOne(card.rivalText, bg, INK_MUTED)
        for _, fs in ipairs(card.lines) do InkOne(fs, bg, INK_TEXT) end
    else
        if card.session and card.session.kind ~= "ITEM" then card.titleText:SetTextColor(1, 0.82, 0, 1) end
        card.subText:SetTextColor(1, 1, 1, 1)
        card.dejaText:SetTextColor(0.5, 0.5, 0.5, 1)
        card.srText:SetTextColor(0.5, 0.5, 0.5, 1)
        card.rivalText:SetTextColor(0.5, 0.5, 0.5, 1)
        for _, fs in ipairs(card.lines) do fs:SetTextColor(1, 1, 1, 1) end
    end
    card.inkLight = light
end

function RollStageUI:LayoutCard(card, session, model, animating)
    self:LayoutCardBody(card, session, model, animating)
    ApplyInk(card)
end

function RollStageUI:LayoutCardBody(card, session, model, animating)
    local cfg = Addon:GetConfig()
    ApplyCardFonts(card)
    local theme = Addon:GetTheme()
    local width = cfg.cardWidth or 360
    local compact = cfg.compactMode
    local padY = compact and 6 or 10
    local hideResult = card.deferResult and session.kind == "ITEM"
    card.duelBtn:Hide()
    card.giveBtn:Hide()
    card.rivalText:Hide()
    card.srText:Hide()
    for _, b in ipairs(card.lineBtns) do b.p, b.unusual = nil, nil b:Hide() end
    -- C14: the card of a wish list item has a golden border and a glow (pulsing with motion)
    local wishNow = session.kind == "ITEM" and session.wish and not session.settled and true or false
    if wishNow then
        card.wishGlow:Show()
        if Motion() then
            if not card.wishPulse:IsPlaying() then card.wishPulse:Play() end
        elseif card.wishPulse:IsPlaying() then
            card.wishPulse:Stop()
        end
    else
        card.wishGlow:Hide()
        if card.wishPulse:IsPlaying() then card.wishPulse:Stop() end
    end

    -- Style card backdrop (green highlight ONLY when YOU win, and not before the die has settled)
    if card.SetBackdrop then
        local style = Addon.Look:GetBorder()
        local tex = Addon:ResolveCardTexture() -- M6: a LibSharedMedia texture instead of the plain colour
        if card.borderStyle ~= style or card.bgTexture ~= tex then
            local bd = BACKDROPS[style]
            if tex then
                local copy = {}
                for k, v in pairs(bd) do copy[k] = v end
                copy.bgFile, copy.tile = tex, false
                bd = copy
            end
            card:SetBackdrop(bd)
            card.borderStyle, card.bgTexture = style, tex
        end
        local bgT, boT, boA
        if model.kind == "ITEM" and model.win and not hideResult then
            bgT, boT, boA = theme.winBg, theme.winBorder, 0.95
        elseif session.kind == "DEATHROLL" and session.finished then
            bgT, boT, boA = theme.loseBg or LOSE_BG, theme.loseBorder or LOSE_BORDER, 0.95
        elseif wishNow then
            bgT, boT, boA = theme.bg, WISH_BORDER, 1.0
        else
            bgT, boT, boA = theme.bg, theme.border, 0.92
        end
        card:SetBackdropColor(bgT[1], bgT[2], bgT[3], Addon.Look.BgAlpha(cfg, theme))
        card:SetBackdropBorderColor(boT[1], boT[2], boT[3], style == "NONE" and 0 or boA)
        local bc = card.bgc
        bc[1], bc[2], bc[3] = bgT[1], bgT[2], bgT[3]
    end
    card.timerBg:SetWidth(max(120, width - 150))
    card.subText:SetJustifyH("LEFT")
    card.closeBtn:Show()

    if session.kind == "ITEM" then
        if model.minimized then
            card.iconBtn.tex:SetTexture(model.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            local qr, qg, qb = Addon:GetQualityColor(model.quality)
            card.titleText:SetText(model.title)
            card.titleText:SetTextColor(InkRGB(card, qr, qg, qb))
            card.iconBtn.countText:SetText("")
            card.iconBtn.lock:Hide()
            LayoutChip(card, session, model)
            return
        end
        card.iconBtn:Show()
        card.titleBtn:Show()
        card.iconBtn.tex:SetTexture(model.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
        local qr, qg, qb = Addon:GetQualityColor(model.quality)
        if card.iconBtn.SetBackdropBorderColor then
            card.iconBtn:SetBackdropBorderColor(qr, qg, qb, 0.95)
        end
        card.iconBtn.countText:SetText(model.count > 1 and ("x" .. model.count) or "")
        if model.bop then card.iconBtn.lock:Show() else card.iconBtn.lock:Hide() end
        card.titleText:ClearAllPoints()
        card.titleText:SetPoint("TOPLEFT", card.iconBtn, "TOPRIGHT", 8, -1)
        card.titleText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
        card.titleText:SetText(model.title)
        card.titleText:SetTextColor(InkRGB(card, qr, qg, qb))

        if model.settled then
            card.timerBg:Hide()
            card.timerFill:Hide()
            card:SetScript("OnUpdate", nil)
            card.subText:SetText(hideResult and ("|cffcbd5e1" .. Addon:L("ROLL_PENDING") .. "|r") or (model.sub or ""))
        else
            card.timerBg:Show()
            card.timerFill:Show()
            card.timerElapsed = 0.1
            card.lastShownSec = nil
            card.subText:SetText(model.sub)
            card:SetScript("OnUpdate", CardTimerOnUpdate)
        end

        -- Need / Greed / Disenchant / Pass: what is not available is not shown (Pass always is)
        local showButtons = model.showButtons
        if showButtons then
            card.btnNeed.text:SetText(Addon:L("ROLL_NEED"))
            card.btnGreed.text:SetText(Addon:L("ROLL_GREED"))
            card.btnDE.text:SetText(Addon:L("ROLL_DE"))
            card.btnPass.text:SetText(Addon:L("ROLL_PASS"))
            local b = model.buttons
            card.btnNeed:SetEnabled(b.need.enabled)
            card.btnNeed:SetAlpha(1.0)
            card.btnGreed:SetEnabled(b.greed.enabled)
            card.btnGreed:SetAlpha(1.0)
            card.btnDE:SetEnabled(b.de.enabled)
            card.btnDE:SetAlpha(b.de.enabled and 1.0 or 0.35)
            card.btnPass:SetEnabled(true)
            card.btnPass:SetAlpha(1.0)
            if b.need.show then card.btnNeed:Show() else card.btnNeed:Hide() end
            if b.greed.show then card.btnGreed:Show() else card.btnGreed:Hide() end
            if b.de.show then card.btnDE:Show() else card.btnDE:Hide() end
            card.btnPass:Show()
            MarkPass(card, session.passReason ~= nil)
            LayoutButtonsFull(card, width)
            if RollStageUI.armedCard == card then
                card.btnNeed.text:SetText("|cfffbbf24" .. Addon:L("BTN_NEED_SURE") .. "|r")
            end
        else
            card.btnNeed:Hide()
            card.btnGreed:Hide()
            card.btnDE:Hide()
            card.btnPass:Hide()
            MarkPass(card, false)
        end
        if not showButtons and RollStageUI.armedCard == card then
            RollStageUI:Disarm()
        end
        if model.chip then
            card.choiceChip:SetText(model.chip)
            local c = model.chipColor
            card.choiceChip:SetTextColor(InkRGB(card, c[1], c[2], c[3]))
            card.choiceChip:Show()
        else
            card.choiceChip:Hide()
        end

        local rowVisible = showButtons or model.chip ~= nil
        local hasDeja = model.deja ~= nil and rowVisible
        if hasDeja then
            card.dejaText:SetText(model.deja)
            card.dejaText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
            card.dejaText:Show()
        else
            card.dejaText:Hide()
        end
        -- C12: who reserved the item (a hint; the line takes one or two lines of its own)
        local hasRes = model.reserve ~= nil
        local resLines = 0
        if hasRes then
            card.srText:ClearAllPoints()
            card.srText:SetPoint("TOPLEFT", hasDeja and card.dejaText or (rowVisible and card.rowAnchor or card.iconBtn), "BOTTOMLEFT", 0, -3)
            card.srText:SetPoint("RIGHT", card, "RIGHT", -72, 0)
            card.srText:SetText(model.reserve)
            resLines = WrapLines(card.srText, width - 82)
            card.srText:SetHeight(resLines * LineHeight())
            card.srText:Show()
        end
        -- Participant lines (hidden while the die still rolls; revealed one after the other afterwards)
        local anchorPrev = hasRes and card.srText or (hasDeja and card.dejaText or (rowVisible and card.rowAnchor or card.iconBtn))
        local lineCount = 0
        local lines = hideResult and {} or model.lines
        for i, entry in ipairs(lines) do
            lineCount = i
            local fs = card.lines[i]
            fs:ClearAllPoints()
            if i == 1 then
                fs:SetPoint("TOPLEFT", anchorPrev, "BOTTOMLEFT", 0, -6)
            else
                fs:SetPoint("TOPLEFT", card.lines[i - 1], "BOTTOMLEFT", 0, -2)
            end
            fs:SetPoint("RIGHT", card, "RIGHT", -72, 0)
            fs:SetText(LineText(entry))
            fs.revealable = true
            if card.revealing and i > (card.revealShown or 0) then
                fs:Hide()
            else
                fs:Show()
            end
        end
        card.revealCount = lineCount
        for i = lineCount + 1, #card.lines do
            card.lines[i]:Hide()
            card.lines[i].revealable = false
        end

        local baseH = (rowVisible and 84 or 62) + (hasDeja and LineHeight() or 0) + TitleExtra() + (hasRes and (resLines * LineHeight() + 3) or 0)
        local listH = #(model.lines or {}) > 0 and (#model.lines * LineHeight() + 8) or 0
        card.fullHeight = max(76, baseH + listH + (compact and 0 or 6))
        card:SetSize(width, card.fullHeight)
    else
        -- CUSTOM or DEATHROLL card
        card.iconBtn:Hide()
        card.titleBtn:Hide()
        card.btnNeed:Hide()
        card.btnGreed:Hide()
        card.btnDE:Hide()
        card.btnPass:Hide()
        card.choiceChip:Hide()
        card.dejaText:Hide()
        card.timerBg:Hide()
        card.timerFill:Hide()
        card:SetScript("OnUpdate", nil)

        card.titleText:ClearAllPoints()
        card.titleText:SetPoint("TOPLEFT", card, "TOPLEFT", 12, -padY)
        card.titleText:SetPoint("RIGHT", card, "RIGHT", -72, 0)

        if session.kind == "RAID" then
            LayoutRaid(card, session, width, compact)
            ApplyDensity(card, session, model)
            return
        end
        if session.kind == "RECAP" then
            card.titleText:SetText("|cfffbbf24" .. Addon:L("RECAP_TITLE", session.instanceName or "?") .. "|r")
            card.subText:SetText("")
        elseif session.kind == "DEATHROLL" then
            card.titleText:SetText("|cfff87171" .. Addon:L("ROLL_DEATHROLL") .. "|r (" .. tostring(session.minVal) .. "-" .. tostring(session.maxVal) .. ")")
            if session.aborted then
                card.subText:SetText("|cff94a3b8" .. Addon:L("ROLL_DEATHROLL_ABORTED") .. "|r")
            elseif session.finished and session.loser then
                card.subText:SetText("|cfffca5a5" .. Addon:L("ROLL_LOST_DEATHROLL", Addon:DisplayName(session.loser)) .. "|r")
            else
                card.subText:SetText("|cfffbbf24" .. Addon:L("ROLL_NEXT_LIMIT", session.nextMax or session.maxVal) .. "|r")
            end
        else
            card.titleText:SetText("|cff38bdf8" .. Addon:L("ROLL_CUSTOM") .. "|r (" .. tostring(session.minVal) .. "-" .. tostring(session.maxVal) .. ")")
            if session.winner then
                card.subText:SetText("|cff34d399" .. Addon:L("ROLL_WON_SIMPLE", Addon:DisplayName(session.winner)) .. "|r")
            else
                card.subText:SetText("")
            end
        end

        -- C9a: a tie is settled by the tied players only
        if session.kind ~= "DEATHROLL" and session.tie and not session.winner then
            card.subText:SetText("|cfffbbf24" .. Addon:L("ROLL_TIEBREAK_VS", table.concat(session.tie.players, " vs ")) .. "|r")
        end
        -- C7/C5: the record against this opponent, and the duel stake
        local topAnchor = card.subText
        local extra = 0
        local text
        if session.kind == "DEATHROLL" then
            text = Addon.Rivals and Addon.Rivals:CardLine(session)
            if session.duel and (session.bet or 0) > 0 then
                local stake = Addon:L("DUEL_STAKE", Addon:FormatMoney(session.bet))
                text = text and (stake .. "  |  " .. text) or stake
            end
            if text then
                card.rivalText:ClearAllPoints()
                card.rivalText:SetPoint("TOPLEFT", card.subText, "BOTTOMLEFT", 0, -2)
                card.rivalText:SetPoint("RIGHT", card, "RIGHT", -84, 0)
                card.rivalText:SetText(text)
                card.rivalText:Show()
                topAnchor = card.rivalText
                extra = LineHeight()
            end
        end
        if session.kind == "DEATHROLL" and (session.duel or session.localIn) then -- C9b: also a duel of the tournament
            local label
            if not session.finished and not session.aborted and Addon.RollEngine:IsMyDuelTurn(session) then
                label = Addon:L("DUEL_ROLL", session.nextMax or session.maxVal)
            elseif session.finished and not session.aborted and (session.bet or 0) > 0 and not session.debtNoted then
                label = Addon:L("DUEL_NOTE_DEBT")
            elseif not session.finished and not session.aborted then
                card.rivalText:SetText((text and (text .. "  |  ") or "") .. Addon:L("DUEL_WAITING", Addon:DisplayName(session.opponent or "?")))
                card.rivalText:Show()
                if topAnchor == card.subText then
                    card.rivalText:ClearAllPoints()
                    card.rivalText:SetPoint("TOPLEFT", card.subText, "BOTTOMLEFT", 0, -2)
                    card.rivalText:SetPoint("RIGHT", card, "RIGHT", -84, 0)
                    topAnchor = card.rivalText
                    extra = LineHeight()
                end
            end
            if label then
                card.duelBtn.text:SetText(label)
                card.duelBtn:Show()
                extra = extra + 30
            end
        end

        local rolls = session.rolls or {}
        local startIdx = max(1, #rolls - 4)
        local lineIdx = 0
        if session.kind == "RECAP" then
            -- C4: the lines are made from the data each time, so a change of language is followed
            for _, text in ipairs(Addon.Recap:Lines(session.recapData or { items = 0 })) do
                if lineIdx >= 5 then break end
                lineIdx = lineIdx + 1
                local fs = card.lines[lineIdx]
                fs:ClearAllPoints()
                if lineIdx == 1 then
                    fs:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
                else
                    fs:SetPoint("TOPLEFT", card.lines[lineIdx - 1], "BOTTOMLEFT", 0, -2)
                end
                fs:SetPoint("RIGHT", card, "RIGHT", -84, 0)
                fs:SetText(text)
                fs:Show()
                fs.revealable = false
            end
            rolls = {}
            local st = Addon.Recap:PostState(session)
            card.duelBtn.text:SetText(Addon:L(st == "OK" and "RECAP_POST" or ("RECAP_" .. st)))
            card.duelBtn:SetWidth(190)
            card.duelBtn:SetEnabled(st == "OK")
            card.duelBtn:Show()
            extra = extra + 30
        end
        for i = startIdx, #rolls do
            lineIdx = lineIdx + 1
            local r = rolls[i]
            local fs = card.lines[lineIdx]
            fs:ClearAllPoints()
            if lineIdx == 1 then
                fs:SetPoint("TOPLEFT", topAnchor, "BOTTOMLEFT", 0, -6)
            else
                fs:SetPoint("TOPLEFT", card.lines[lineIdx - 1], "BOTTOMLEFT", 0, -2)
            end
            fs:SetPoint("RIGHT", card, "RIGHT", -84, 0)
            local badge = ""
            if session.kind == "DEATHROLL" and r.value == 1 then
                badge = " |cfff87171[" .. Addon:L("ROLL_BOOM") .. "]|r"
            elseif r.ignored then
                badge = " |cff94a3b8[" .. Addon:L("ROLL_TAG_IGNORED") .. "]|r"
            elseif session.kind == "CUSTOM" and session.winner == r.player then
                badge = " |cff34d399[" .. Addon:L("ROLL_WINNER") .. "]|r"
            end
            fs:SetText(format("%s: |cffffffff%d|r (%d-%d)%s", Addon:FormatPlayerName(r.player, r.classFile), r.value, r.minVal, r.maxVal, badge))
            fs:Show()
            fs.revealable = false
        end
        for i = lineIdx + 1, #card.lines do
            card.lines[i]:Hide()
        end

        card.fullHeight = max(78, 52 + TitleExtra() + lineIdx * LineHeight() + (compact and 0 or 8) + extra)
        card:SetSize(width, card.fullHeight)
    end
    ApplyDensity(card, session, model)
    SyncLineButtons(card, session, model, hideResult)
end

-- ---------------------------------------------------------------------------------------------------
-- Animation: the die. A data update never cuts a running roll short (DiceWidget keeps the latest state)
-- ---------------------------------------------------------------------------------------------------
function RollStageUI:AnimateCard(card, session, model, animateRollValue)
    local dice = card.dice
    if Dense(session) then
        animateRollValue = nil
    end
    if session.kind == "ITEM" then
        if model.minimized then
            return
        end
        if animateRollValue then
            local color = (session.settled and model.isMyWin) and Addon.ROLL_COLORS.WIN or (Addon.ROLL_COLORS[model.myRollType] or Addon.ROLL_COLORS.NEED)
            if animateRollValue == 100 then color = Addon.ROLL_COLORS.CRIT100 end
            dice:PlayRoll(animateRollValue, 1, 100, color, (session.settled and model.isMyWin) and 0.70 or 0.30)
        else
            dice:SetStaticState(model.dice[1], model.dice[2], model.dice[3])
        end
        return
    end

    if session.kind == "RAID" then
        -- the die shows the roll of the local player that counts; green when it won
        local mine = Addon.RaidRoll:MyRoll(session)
        local color = mine and (mine.spec == "OFF" and Addon.ROLL_COLORS.GREED or Addon.ROLL_COLORS.NEED) or Addon.ROLL_COLORS.PASS
        if mine and session.winnerKey and mine.key == session.winnerKey then color = Addon.ROLL_COLORS.WIN end
        if animateRollValue then
            dice:PlayRoll(animateRollValue, 1, mine and mine.maxVal or 100, color, 0.30)
        else
            dice:SetStaticState(mine and mine.value or "-", color, 0.15)
        end
        return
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
    if session.kind == "RECAP" then
        local best = session.recapData and session.recapData.best -- the die shows the highest roll of the run
        dice:SetStaticState(best and best.value or "-", Addon.ROLL_COLORS.CUSTOM, 0.15)
        return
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
    elseif model.isMyWin and lastRoll and Addon:IsLocalPlayer(lastRoll.player) then
        dieColor = Addon.ROLL_COLORS.WIN
        glowA = 0.65
    end
    if animateRollValue then
        local lo = lastRoll and lastRoll.minVal or session.minVal or 1
        local hi = lastRoll and lastRoll.maxVal or session.maxVal or 100
        dice:PlayRoll(animateRollValue, lo, hi, dieColor, glowA)
    else
        dice:SetStaticState(showVal, dieColor, glowA)
    end
end

-- will the die roll for this update (and so keep the result back until it has settled)?
local function WillRoll(card, animateRollValue)
    -- slim rows hide the die, and a hidden die never gets to its end
    if Dense(card.session) or not Motion() or not Addon:GetConfig().showDieSpin then
        return false
    end
    -- 6b: "short" and "off" have no roll to wait for
    local rm = Addon.Look:GetRollAnim()
    if rm == "OFF" or rm == "SHORT" then
        return false
    end
    if animateRollValue and max(0.15, Addon:GetConfig().animDuration or 1.15) > 0.20 then
        return true
    end
    return card.dice.scrambleActive and true or false
end

function RollStageUI:PopulateCard(card, session, animateRollValue)
    card.session = session
    if Dense(session) and card.dice.scrambleActive then
        card.dice:Complete()
    end
    local model = self:BuildCardModel(session)
    if session.kind == "ITEM" and session.settled then
        card.deferResult = WillRoll(card, animateRollValue)
    else
        card.deferResult = false
        if card.revealing then
            card.revealing = false
            card.revealer:SetScript("OnUpdate", nil)
        end
    end
    self:LayoutCard(card, session, model, animateRollValue)
    self:AnimateCard(card, session, model, animateRollValue)
    -- the die did not start (or finished on the spot): nothing to wait for
    if card.deferResult and not card.dice.scrambleActive then
        card.deferResult = false
        self:BeginReveal(card)
    end
    self:TryWinEffect(card) -- a decided roll whose die is at rest (the win of someone else, a roll without animation)
end

-- The die has settled: the result text and border appear, the participant lines turn up one by one
function RollStageUI:OnDiceFinished(card)
    if card.session and card.deferResult then
        card.deferResult = false
        self:BeginReveal(card)
    elseif card.session then
        self:TryWinEffect(card) -- the die of a deathroll or a raid roll has settled
    end
end

function RollStageUI:BeginReveal(card)
    local session = card.session
    if not session or not card.inUse then return end
    card.revealing = false
    card.inBegin = true -- the win animation starts when the lines are in (below, or in EndReveal)
    self:PopulateCard(card, session, nil)
    card.inBegin = nil
    if Motion() and (card.revealCount or 0) > 0 and not Dense(session) then
        card.revealing = true
        card.revealShown, card.revealT = 0, 0
        for i = 1, #card.lines do
            card.lines[i]:Hide()
        end
        card.revealer:SetScript("OnUpdate", RevealOnUpdate)
    else
        self:TryWinEffect(card)
    end
end

function RollStageUI:EndReveal(card)
    card.revealing = false
    card.revealer:SetScript("OnUpdate", nil)
    for i = 1, (card.revealCount or 0) do
        card.lines[i]:Show()
    end
    -- the winner lights up
    self:TryWinEffect(card)
end

-- 6b: who won on this card: "OWN", "OTHER" or nil (not decided, nobody)
local function WinOwner(session)
    local k = session.kind
    if k == "ITEM" then
        if not session.settled or not session.winner then return nil end
        return Addon:IsLocalPlayer(session.winner) and "OWN" or "OTHER"
    elseif k == "DEATHROLL" then
        if not session.finished or session.aborted or not session.winner then return nil end
        return Addon:IsLocalPlayer(session.winner) and "OWN" or "OTHER"
    elseif k == "RAID" then
        if not session.finished or not session.winnerKey then return nil end
        local mine = Addon.RaidRoll:MyRoll(session)
        return (mine and mine.key == session.winnerKey) and "OWN" or "OTHER"
    end
    return nil
end

-- The words on a card. Returns the key of the moment (said once per roll), the word and its colour.
local CLOSE_COLOR = { 1.00, 0.55, 0.15 }
local QUALITY_CALLOUT = { [3] = "RARE", [4] = "EPIC", [5] = "LEGENDARY" }
local TIE_COLOR = { 0.75, 0.55, 1.00 }
local QUALITY_WINDOW = 3 -- an item is new for this long: no "EPIC!" after a fight or a /reload
local RESULT_WINDOW = 6 -- a result is news for this long (the die and the lines take their time): none after a fight

-- Greed and disenchant roll against each other
local function Tier(rollType) return rollType == "DE" and "GREED" or rollType end

-- did the winner lead the best other roll of the same kind by exactly one?
local function WonByOne(rolls, winValue, counts)
    local second
    for _, r in ipairs(rolls or {}) do
        local v = counts(r)
        if v and (not second or v > second) then second = v end
    end
    return winValue ~= nil and second ~= nil and winValue - second == 1
end

-- returns the key of the moment, the word, its colour and whether it is a big one (larger, with a light behind it)
-- M9: every word is the player's own; empty keeps the shipped one
local WORDS = {
    RARE = { "calloutRare", "CALLOUT_RARE" },
    EPIC = { "calloutEpic", "CALLOUT_EPIC" },
    LEGENDARY = { "calloutLegendary", "CALLOUT_LEGENDARY" },
    CLOSE = { "calloutClose", "CALLOUT_CLOSE" },
    TIE = { "calloutTie", "CALLOUT_TIE" },
    OUCH = { "calloutOuch", "CALLOUT_OUCH" },
    BOOM = { "calloutBoom", "CALLOUT_BOOM" },
    HUNDRED = { "calloutHundred", "CALLOUT_100" },
    WISH = { "calloutWish", "CALLOUT_WISH" },
}
local function Word(name)
    local w = WORDS[name]
    return (w and Addon:CardText(w[1], w[2])) or ""
end
local function ResultCallout(s)
    local k = s.kind
    if k == "ITEM" then
        if not s.settled or not s.winner or s.inferred or s.outcome ~= "WON" then return nil end
        if s.winRoll == 100 then return "result", Word("HUNDRED"), Addon.ROLL_COLORS.CRIT100, true end
        for _, p in ipairs(s.participants) do
            if p.rollValue == 1 and Addon:IsLocalPlayer(p.name) then
                return "result", Word("OUCH"), Addon.ROLL_COLORS.FAIL1
            end
        end
        if WonByOne(s.participants, s.winRoll, function(p)
            return not p.isWinner and Tier(p.rollType) == Tier(s.winType) and p.rollValue or nil
        end) then
            -- "close" is about the player's own roll. If he rolled and lost by sixty, the drop was decided one point
            -- apart between two others and calling that close on his card is just wrong. If he did not roll at all,
            -- the margin is news he has no other way of seeing.
            local mine
            for _, p in ipairs(s.participants or {}) do
                if Addon:IsLocalPlayer(p.name) and not p.isWinner then mine = p break end
            end
            local ownClose = not mine
                or (Tier(mine.rollType) == Tier(s.winType) and (s.winRoll - (mine.rollValue or 0)) == 1)
            if ownClose then
                return "result", Word("CLOSE"), CLOSE_COLOR
            end
        end
    elseif k == "RAID" then
        if s.phase == "TIEBREAK" and s.tie then
            return "tie" .. (s.tie.round or 1), Word("TIE"), TIE_COLOR, true
        end
        if not s.finished or not s.winnerKey then return nil end
        if s.winValue == 100 then return "result", Word("HUNDRED"), Addon.ROLL_COLORS.CRIT100, true end
        if WonByOne(s.rolls, s.winValue, function(r)
            return r.spec == s.winSpec and r.key ~= s.winnerKey and not r.ignored and r.value or nil
        end) then
            -- same rule as on a loot roll: the word is about the player's own roll when he rolled
            local mine
            for _, r in ipairs(s.rolls or {}) do
                if Addon:IsLocalPlayer(r.player) and not r.ignored and not r.tie then mine = r break end
            end
            local ownClose = not mine
                or (mine.spec == s.winSpec and (s.winValue - (mine.value or 0)) == 1)
            if ownClose then
                return "result", Word("CLOSE"), CLOSE_COLOR
            end
        end
    elseif k == "DEATHROLL" then
        local last = s.rolls and s.rolls[#s.rolls]
        if not last or s.aborted then return nil end
        if s.finished then
            if last.value == 1 then return "result", Word("BOOM"), Addon.ROLL_COLORS.FAIL1, true end
        elseif last.value == 2 then
            return "roll" .. #s.rolls, Word("CLOSE"), CLOSE_COLOR
        end
    elseif k == "CUSTOM" then
        -- an open round has no end: the word is about the roll that has just come in
        local rolls = s.rolls or {}
        local last = rolls[#rolls]
        if s.tie and not s.winner then
            return "tie" .. (s.tie.round or 1), Word("TIE"), TIE_COLOR, true
        end
        if not last or last.ignored or last.tie then return nil end
        if last.value == last.maxVal and last.maxVal >= 100 then
            return "roll" .. #rolls, last.value .. "!", Addon.ROLL_COLORS.CRIT100, true
        end
        if last.value == 1 and last.maxVal >= 100 and Addon:IsLocalPlayer(last.player) then
            return "roll" .. #rolls, Word("OUCH"), Addon.ROLL_COLORS.FAIL1
        end
        local best
        for i = 1, #rolls - 1 do
            local r = rolls[i]
            if not r.ignored and not r.tie and (not best or r.value > best) then best = r.value end
        end
        -- "close" only means something at the top of the range. A 9 after an 8 in a /roll 100 is two low rolls, not a
        -- round decided by one point — that word was reported sitting next to a 69 that came in afterwards. The bar
        -- has to be nearly the whole range for the word to be true.
        local topBar = best and last.maxVal and last.maxVal >= 2 and best >= math.floor(last.maxVal * 0.9)
        if topBar and (best - last.value == 1 or last.value - best == 1) then
            return "roll" .. #rolls, Word("CLOSE"), CLOSE_COLOR
        end
    end
    return nil
end

-- what was said on a roll, and when a moment was first seen: kept here, not in the session (sessions are copied and saved)
local said = setmetatable({}, { __mode = "k" })
local function Memo(s)
    local m = said[s]
    if not m then
        m = { done = {}, seen = {} }
        said[s] = m
    end
    return m
end

local function Say(card, key, word, color, big)
    local m = Memo(card.session)
    if m.done[key] then return end
    m.done[key] = true
    Addon.WinFx:Callout(card, word, color, big)
end

-- The quality of an item as soon as its roll is offered; a result only once it is on the card (die at rest, lines in).
function RollStageUI:TryCallout(card)
    local s = card.session
    local cfg = Addon:GetConfig()
    if not s or not card.inUse or not cfg.rollCallouts or cfg.reducedMotion or Dense(s) then return end
    if s.kind == "ITEM" and not s.settled then
        if not card:IsVisible() then return end
        if s.minimized or self.queuedMini[s.id] then return end
        if s.expiresAt and s.rollTime and GetTime() - (s.expiresAt - s.rollTime) > QUALITY_WINDOW then return end
        local q = min(s.quality or 0, 5)
        if s.wish then
            Say(card, "quality", Word("WISH"), WISH_BORDER, true)
        elseif QUALITY_CALLOUT[q] then
            Say(card, "quality", Word(QUALITY_CALLOUT[q]), { Addon:GetQualityColor(q) }, q >= 4)
        end
        return
    end
    local key, word, color, big = ResultCallout(s)
    if not key then return end
    local m = Memo(s)
    if m.done[key] then return end
    m.seen[key] = m.seen[key] or GetTime()
    if not card:IsVisible() or card.revealing or card.inBegin or card.deferResult or card.dice.scrambleActive then return end
    if GetTime() - m.seen[key] > RESULT_WINDOW then
        m.done[key] = true -- it happened while nobody looked
        return
    end
    Say(card, key, word, color, big)
end

-- The win animation of a card, once per roll: when the result is there (die at rest, lines in). Own wins always,
-- the wins of others only with the option. Reduced motion plays none (WinFx).
function RollStageUI:TryWinEffect(card)
    self:TryCallout(card) -- the same moments, with a guard of its own
    local s = card.session
    if not s or not card.inUse or card.winFxFor == s or card.revealing or card.inBegin or card.deferResult then return end
    if card.dice.scrambleActive or not card:IsVisible() then return end
    local who = WinOwner(s)
    if not who then return end
    card.winFxFor = s
    if Dense(s) then return end
    if who == "OTHER" and not Addon:GetConfig().winEffectOthers then return end
    Addon.WinFx:Play(card)
end

-- 6b: the look changed (skin, animations, border, profile): what is running ends on the spot, every die is tinted in
-- the new skin and the cards are laid out again. A win animation that has not played is not started by this.
function RollStageUI:ApplyLook()
    if not self.anchor then return end
    for _, card in ipairs(self.cardPool) do
        card.dice:Complete()
        Addon.WinFx:Stop(card)
        card.dice:ReapplySkin()
        if card.inUse and card.session and WinOwner(card.session) then card.winFxFor = card.session end
    end
    self:ApplyLayout()
end

-- 6b: the "Preview" button: a test card of the look as chosen (item card, own win). Nothing is rolled, nothing is
-- sent to the chat, nothing is recorded.
function RollStageUI:ShowLookPreview()
    if not Addon.RollEngine then return end
    return Addon.RollEngine:SimulateItemRoll(true)
end

-- everything that is moving finishes on the spot (reduced motion switched on, or a stage reset)
function RollStageUI:FinishAllMotion()
    for _, card in ipairs(self.cardPool) do
        if card.inUse then
            card.dice:Complete()
            Addon.WinFx:Stop(card) -- 6b
            if card.fadeIn:IsPlaying() then card.fadeIn:Stop() end
            card.revealing, card.deferResult = false, false
            card.revealer:SetScript("OnUpdate", nil)
            if card.fadingOut then
                self:ReleaseCard(card)
            end
        end
    end
    for _, card in ipairs(self.activeCards) do
        if card.session then
            self:PopulateCard(card, card.session, nil)
        end
    end
    self:ReflowCards()
end

function RollStageUI:ShowCard(session, animateRollValue)
    if Addon.Achievements and (session.kind == "ITEM" or session.kind == "DEATHROLL") then Addon.Achievements:Interrupt() end -- C8
    if session.kind == "ITEM" and (Addon:ItemCardsSuppressed() or session.noCard) then
        return -- FlareUI's window / the Blizzard frame (E2) offers the roll; history and counters still run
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
    -- the recap and the raid roll never make room by removing a card: an open roll keeps its window (C4, C10)
    if session.kind == "RECAP" or session.kind == "RAID" then idx = #self.activeCards + 1 end
    local function Count()
        if not self:IsSplit() then return #self.activeCards end
        local n = 0
        for _, c in ipairs(self.activeCards) do
            if not IsAwaitingLocalChoice(c) then n = n + 1 end
        end
        return n
    end
    while Count() >= maxCards and idx <= #self.activeCards do
        local candidate = self.activeCards[idx]
        local cs = candidate.session
        if IsAwaitingLocalChoice(candidate) or (cs and cs.wish and not cs.settled) or (cs and cs.kind == "RAID" and not cs.finished) then
            idx = idx + 1
        else
            tremove(self.activeCards, idx)
            if cs and cs.kind == "RAID" then self.lastDismissed = cs end
            self:ReleaseCard(candidate)
        end
    end

    local card = self:AcquireCard()
    self:PopulateCard(card, session, animateRollValue)
    card:Show()
    if Motion() and card.fadeIn then
        card.fadeIn:Play()
    end
    self:TryWinEffect(card) -- a decided roll that is shown for the first time
    tinsert(self.activeCards, card)
    self:OrderForWish()
    self:ReflowCards()
    self:UpdateCombatVisibility()
    Addon:ApplyBlizzardRollFrameVisibility()
end

-- C14: cards of wish list items take the top place; the order inside both groups stays as it was. The slots that
-- change get the same click and key pause as any other moved card (ReflowCards).
function RollStageUI:OrderForWish()
    local up = (Addon:GetConfig().growDirection or "DOWN") == "UP"
    local wish, rest = {}, {}
    for _, card in ipairs(self.activeCards) do
        local s = card.session
        if s and s.wish and not s.settled then wish[#wish + 1] = card else rest[#rest + 1] = card end
    end
    if #wish == 0 or #rest == 0 then return end
    local first, second = wish, rest
    if up then first, second = rest, wish end -- "top" is the far end when the stack grows upward
    local n = 0
    for _, card in ipairs(first) do n = n + 1 self.activeCards[n] = card end
    for _, card in ipairs(second) do n = n + 1 self.activeCards[n] = card end
end

-- Alt-click on the icon or the title: the item goes onto the wish list or off it again
function RollStageUI:ToggleWish(session)
    if not session or not session.itemLink or not Addon.Wishlist then return end
    local result = Addon.Wishlist:Toggle(session.itemLink)
    local name = tostring(session.itemLink)
    if result == "ADDED" then Addon:Print(Addon:L("WISH_ADDED", name))
    elseif result == "REMOVED" then Addon:Print(Addon:L("WISH_REMOVED_UNDO", name))
    else Addon:Print(Addon:L("WISH_ERR")) end
    if result then
        session.wishSource = Addon.Wishlist:WishSource(session.itemID)
        session.wish = session.wishSource and true or nil
        if session.wish and session.compactRow and not session.noCard then session.compactRow = nil end
        self:UpdateCard(session, nil)
        self:OrderForWish()
        self:ReflowCards()
    end
end

-- the item roll owner changed (/fr owner, the question, the setting): open item rolls get their cards back, or the
-- cards of item rolls leave when FlareUI takes over (cards of tests and of other kinds stay)
function RollStageUI:RefreshCards()
    if not self.anchor then return end
    if Addon:ItemCardsSuppressed() then
        for i = #self.activeCards, 1, -1 do
            local s = self.activeCards[i].session
            if s and s.kind == "ITEM" and not s.isSimulated then
                self:DismissCard(s.id)
            end
        end
    elseif Addon.RollEngine and Addon.RollEngine.activeItemRolls then
        for _, s in pairs(Addon.RollEngine.activeItemRolls) do
            if s.kind == "ITEM" and not s.settled and not s.noCard and not self:FindActiveCard(s.id) then
                self:ShowCard(s)
            end
        end
    end
    self:ReflowCards()
end

-- M9: the card texts and the die face are read when a card is filled: a change shows on the cards that are already on
-- screen (nothing is re-rolled, no roll state is touched).
function RollStageUI:RefreshTexts()
    if not self.anchor then return end
    for _, card in ipairs(self.activeCards) do
        if card.session then
            self:PopulateCard(card, card.session, nil)
        end
    end
    self:ReflowCards()
end

function RollStageUI:UpdateCard(session, animateRollValue)
    if session.kind == "ITEM" and (Addon:ItemCardsSuppressed() or session.noCard) then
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

local STAGE_CHECK_INTERVAL = 0.2

function RollStageUI:IsClickLocked(card)
    return Locked(card)
end

-- the mouse is on the stage (anchor or any card): cards must not move away from it
function RollStageUI:IsMouseOnStage()
    local function over(frame)
        return frame and frame.IsMouseOver and frame:IsMouseOver() and frame:IsShown()
    end
    -- the bar only counts while it is visible and takes the mouse (an invisible bar must not hold the cards back)
    if self.anchor and self.anchor:IsMouseEnabled() and over(self.anchor) then
        return true
    end
    if self.actionAnchor and self.actionAnchor:IsMouseEnabled() and over(self.actionAnchor) then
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
    if anchor.idle >= STAGE_CHECK_INTERVAL then
        anchor.idle = 0
        if not RollStageUI:IsMouseOnStage() then
            RollStageUI:ReflowCards()
        end
    end
    RollStageUI:StepGlide(elapsed)
end

-- cards slide to their new place instead of jumping (D3); the draw position follows the target
function RollStageUI:PlaceCard(card, x, off)
    local gap = Addon:GetConfig().compactMode and 4 or 8
    card:ClearAllPoints()
    if card.queuedState then
        card:SetPoint("TOPLEFT", self.actionAnchor, "BOTTOMLEFT", x, -gap - off)
    elseif self:GrowsUp() then
        card:SetPoint("BOTTOMLEFT", self.anchor, "TOPLEFT", x, gap + off)
    else
        card:SetPoint("TOPLEFT", self.anchor, "BOTTOMLEFT", x, -gap - off)
    end
end

function RollStageUI:StepGlide(elapsed)
    local moving = false
    for _, card in ipairs(self.activeCards) do
        if card.glideT then
            card.glideT = card.glideT + elapsed
            local f = min(1, card.glideT / GLIDE_SECONDS)
            local e = 1 - (1 - f) * (1 - f)
            card.drawOff = card.glideFrom + (card.tgtOff - card.glideFrom) * e
            self:PlaceCard(card, card.drawX or 0, card.drawOff)
            if f >= 1 then
                card.glideT, card.drawOff = nil, card.tgtOff
            else
                moving = true
            end
        end
    end
    if not moving and not self.stageDeferred then
        self.anchor:SetScript("OnUpdate", nil)
        self.anchor.idle = nil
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

-- ---------------------------------------------------------------------------------------------------
-- The split stage (default): an action field shows one roll that waits for the player's choice, the others wait
-- behind it (a "+N" mark, or mini rows under it). After the choice the card goes to the results list, which hangs on
-- the stage anchor in a top corner and grows away from the edge. Off: one stack as before.
-- ---------------------------------------------------------------------------------------------------
function RollStageUI:IsSplit()
    return Addon:GetConfig().splitStage ~= false
end

function RollStageUI:PointKey()
    return self:IsSplit() and "feedPoint" or "stagePoint"
end

function RollStageUI:AnchorOf(card)
    if card and card.queuedState and self.actionAnchor then return self.actionAnchor end
    return self.anchor
end

-- the results list grows away from the screen edge it sits at; the single stack follows the option
function RollStageUI:GrowsUp()
    if not self:IsSplit() then
        return (Addon:GetConfig().growDirection or "DOWN") == "UP"
    end
    local a = self.anchor
    local top = a and a.GetTop and a:GetTop()
    local es = a and a.GetEffectiveScale and a:GetEffectiveScale()
    if not top or not es or es <= 0 or not UIParent then return false end
    local screenH = UIParent:GetHeight() * UIParent:GetEffectiveScale() / es
    return top < screenH / 2
end

-- the order of the waiting rolls: the one in the field stays until it is answered; then wish list items, then the
-- roll that runs out first
local function QueueOrder(a, b)
    local sa, sb = a.session, b.session
    if (sa.wish and true or false) ~= (sb.wish and true or false) then return sa.wish and true or false end
    local ea, eb = sa.expiresAt or sa.startedAt or 0, sb.expiresAt or sb.startedAt or 0
    if ea ~= eb then return ea < eb end
    return (sa.rollID or 0) < (sb.rollID or 0)
end

function RollStageUI:BringToFront(sessionId)
    self.frontPick = sessionId
    self:ReflowCards()
end

-- the "+N" mark: a click shows the next waiting roll, the one in the field goes to the end of the line
function RollStageUI:SkipFront()
    local q = self.queue or {}
    if #q >= 2 then self:BringToFront(q[2].session.id) end
end

local function QueueBadge(card)
    if card.queueBadge then return card.queueBadge end
    local b = CreateFrame("Button", nil, card, BACKDROP_TPL)
    b:SetSize(30, 16)
    b:SetFrameLevel((card:GetFrameLevel() or 1) + 4)
    if b.SetBackdrop then
        b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
        b:SetBackdropColor(0.35, 0.25, 0.02, 0.95)
        b:SetBackdropBorderColor(0.98, 0.75, 0.14, 0.9)
    end
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
    b:SetScript("OnClick", function() RollStageUI:SkipFront() end)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip or not GameTooltip.SetOwner then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(Addon:L("QUEUE_TT"), 0.98, 0.75, 0.14)
        for i, c in ipairs(RollStageUI.queue or {}) do
            if i > 1 then GameTooltip:AddLine(c.session.itemLink or c.session.itemName or "?", 1, 1, 1) end
        end
        GameTooltip:AddLine(Addon:L("QUEUE_TT_CLICK"), 0.7, 0.75, 0.82, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    card.queueBadge = b
    return b
end

-- a waiting roll that ran out or was answered somewhere else leaves the queue without a click on the stage
local function ActionOnUpdate(anchor, elapsed)
    anchor.tick = (anchor.tick or 0) + elapsed
    if anchor.tick < 0.5 then return end
    anchor.tick = 0
    for _, card in ipairs(RollStageUI.queue or {}) do
        if not IsAwaitingLocalChoice(card) then
            RollStageUI:ReflowCards()
            return
        end
    end
end

-- places the action field; returns the cards that go to the results list
function RollStageUI:LayoutActionField(cards)
    local queue, rest = {}, {}
    for _, card in ipairs(cards) do
        if IsAwaitingLocalChoice(card) and not card.session.minimized then
            queue[#queue + 1] = card
        else
            rest[#rest + 1] = card
        end
    end
    sort(queue, QueueOrder)
    -- the roll in the field stays in front until it is answered (nothing moves under the cursor); a picked one comes first
    local keep = self.frontPick or (self.frontCard and self.frontCard.session and self.frontCard.session.id)
    for i, card in ipairs(queue) do
        if card.session.id == keep then
            if i > 1 then tremove(queue, i) tinsert(queue, 1, card) end
            break
        end
    end
    self.frontPick = nil
    self.queue = queue
    local mini = (Addon:GetConfig().queueStyle or "BADGE") == "MINI"
    local gap = Addon:GetConfig().compactMode and 4 or 8
    local off = 0
    local newFront = queue[1]
    if newFront ~= self.frontCard and newFront then
        newFront.clickLockUntil = GetTime() + CLICK_LOCK_SECONDS -- a click meant for the last roll does not hit this one
    end
    self.frontCard = newFront
    for i, card in ipairs(queue) do
        local state = i == 1 and "FRONT" or (mini and "MINI" or "HIDDEN")
        local wasMini = self.queuedMini[card.session.id] and true or false
        self.queuedMini[card.session.id] = state == "MINI" or nil
        local changed = card.queuedState ~= state or wasMini ~= (state == "MINI")
        card.queuedState = state
        card.slotCol, card.slotOffset, card.glideT, card.drawOff = nil, nil, nil, nil
        if changed then self:PopulateCard(card, card.session, nil) end
        if state == "HIDDEN" then
            card:Hide()
        else
            if not card:IsShown() then card:Show() end
            self:PlaceCard(card, 0, off)
            off = off + (card:GetHeight() or 0) + (state == "FRONT" and gap or 2)
        end
        if card.queueBadge then card.queueBadge:Hide() end
    end
    if newFront and #queue > 1 and not mini then
        local b = QueueBadge(newFront)
        b.text:SetText("+" .. (#queue - 1))
        b:ClearAllPoints()
        b:SetPoint("TOPRIGHT", newFront, "TOPRIGHT", -28, -6)
        b:Show()
    end
    -- the cards that left the field start fresh in the list
    for _, card in ipairs(rest) do
        if card.queuedState then
            card.queuedState = nil
            self.queuedMini[card.session.id] = nil
            if card.queueBadge then card.queueBadge:Hide() end
            if not card:IsShown() and card.inUse and not card.fadingOut then card:Show() end
            self:PopulateCard(card, card.session, nil)
        end
    end
    if #queue > 0 then
        self.actionAnchor:SetScript("OnUpdate", ActionOnUpdate)
    else
        self.actionAnchor:SetScript("OnUpdate", nil)
    end
    return rest
end

-- the split stage switched off: every card back on the one stack
function RollStageUI:LeaveSplit()
    for _, card in ipairs(self.activeCards) do
        if card.queuedState then
            card.queuedState = nil
            if card.session then self.queuedMini[card.session.id] = nil end
            if card.queueBadge then card.queueBadge:Hide() end
            if card.inUse and not card.fadingOut then card:Show() end
            if card.session then self:PopulateCard(card, card.session, nil) end
        end
    end
    self.queue, self.frontCard = nil, nil
    if self.actionAnchor then self.actionAnchor:SetScript("OnUpdate", nil) end
end

-- Every card hangs on the anchor at its own (column, offset). Normally the stack is compact. While the
-- mouse is on the stage placed cards keep their slot (never move up) and new cards are appended after
-- them. A stack that does not fit the screen switches to slim rows and then to further columns.
function RollStageUI:ReflowCards()
    if not self.anchor then return end
    self:UpdateHandle() -- test cards on the stage show the bar
    local cfg = Addon:GetConfig()
    local stack = self.activeCards
    if self:IsSplit() then
        stack = self:LayoutActionField(self.activeCards)
    elseif self.queue then
        self:LeaveSplit()
    end
    local up = self:GrowsUp()
    local gap = cfg.compactMode and 4 or 8
    local width = cfg.cardWidth or 360
    local paused = self:IsMouseOnStage()
    local room, roomRight, roomLeft = self:MeasureSpace(up)

    if room then
        local fullSum = 0
        for _, card in ipairs(stack) do
            fullSum = fullSum + (card.fullHeight or card:GetHeight() or 0) + gap
        end
        local want = fullSum + gap > room
        if want ~= (self.condensed and true or false) and (want or not paused) then
            self.condensed = want
            -- the rows change their height, so the buttons move inside EVERY card (also those whose slot stays)
            local lockUntil = GetTime() + CLICK_LOCK_SECONDS
            for _, card in ipairs(stack) do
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
    local reordered, gliding = false, false
    local motion = Motion()
    local now = GetTime()

    for _, card in ipairs(stack) do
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
        local moved = card.slotOffset and (card.slotOffset ~= wantOff or (card.slotCol or 0) ~= wantCol)
        if moved and card:IsShown() then
            card.clickLockUntil = now + CLICK_LOCK_SECONDS
            reordered = true
        end
        local x = ColumnX(wantCol)
        -- same column and visible: slide there; otherwise jump
        if moved and motion and card:IsShown() and (card.slotCol or 0) == wantCol and card.drawOff ~= nil and card.drawOff ~= wantOff then
            card.glideFrom = card.drawOff
            card.glideT = 0
            gliding = true
        elseif card.glideT and card.tgtOff == wantOff then
            gliding = true -- still sliding to this very place
        else
            card.glideT, card.drawOff = nil, wantOff
        end
        card.slotCol, card.slotOffset = wantCol, wantOff
        card.tgtOff, card.drawX = wantOff, x
        self:PlaceCard(card, x, card.drawOff or wantOff)
        col, off = wantCol, wantOff + h + rowGap
        cOff = cOff + h + rowGap
    end

    -- a changed order or place resets a pending second click (F4)
    if reordered then
        self:Disarm()
    end
    self.stageDeferred = deferred
    if deferred or gliding then
        self.anchor:SetScript("OnUpdate", StageOnUpdate)
    else
        self.anchor:SetScript("OnUpdate", nil)
        self.anchor.idle = nil
    end
    self:UpdatePassAllButton()
    self:UpdateKeyTarget()
end

-- ---------------------------------------------------------------------------------------------------
-- F2: "Pass the rest" - one click passes exactly the open rolls that are on screen at that moment
-- ---------------------------------------------------------------------------------------------------
-- ---------------------------------------------------------------------------------------------------
-- F1: key bindings (Bindings.xml). A key acts on one marked card, only when the player really could click.
-- ---------------------------------------------------------------------------------------------------
local KEY_ACTIONS = { NEED = "btnNeed", GREED = "btnGreed", DE = "btnDE", PASS = "btnPass" }

-- the card that offers buttons, is not minimized, not running out and not in the middle of a fade
function RollStageUI:IsKeyEligible(card)
    local s = card and card.session
    if not s or s.kind ~= "ITEM" or s.settled or s.localRolled or s.minimized or s.myChoice then return false end
    if not card.inUse or card.fadingOut or not card:IsShown() or not card.btnPass:IsShown() then return false end
    if not self.anchor or not self.anchor:IsShown() then return false end
    return IsAwaitingLocalChoice(card)
end

-- "top" follows the way the stack grows: the first card when it grows down, the last one when it grows up.
-- With the action field it is the roll in the field.
function RollStageUI:GetKeyTarget()
    if self:IsSplit() then
        local front = self.frontCard
        return front and self:IsKeyEligible(front) and front or nil
    end
    local up = self:GrowsUp()
    local found
    for _, card in ipairs(self.activeCards) do
        if self:IsKeyEligible(card) then
            found = card
            if not up then break end
        end
    end
    return found
end

local function AnyKeyBound()
    if not GetBindingKey then return false end
    for action in pairs(KEY_ACTIONS) do
        if GetBindingKey("FOREVERROLL_" .. action) then return true end
    end
    return false
end

-- marks the target and locks the keys briefly whenever the target changes (the same pause as after a click)
function RollStageUI:UpdateKeyTarget()
    local target = self:GetKeyTarget()
    local id = target and target.session.id or nil
    if id ~= self.keyTargetId then
        self.keyTargetId = id
        self.keyLockUntil = GetTime() + ARM_DELAY
    end
    local show = AnyKeyBound()
    for _, card in ipairs(self.activeCards) do
        if show and card == target then card.keyMark:Show() else card.keyMark:Hide() end
    end
end

function RollStageUI:KeyPress(action)
    local field = KEY_ACTIONS[action]
    if not field then return false end
    local now = GetTime()
    -- one press, one roll: a held key or a quick second press is dropped
    if self.keyLastPress and now < self.keyLastPress + CLICK_LOCK_SECONDS then return false end
    local target = self:GetKeyTarget()
    if not target or target.session.id ~= self.keyTargetId or now < (self.keyLockUntil or 0) then
        self:UpdateKeyTarget()
        return false
    end
    local btn = target[field]
    if not btn:IsShown() or not btn:IsEnabled() then return false end
    self.keyLastPress = now
    local rolled = self:Press(target, btn)
    self:UpdateKeyTarget() -- the answered roll is no target any more: the marker moves on and the keys pause
    return rolled
end

function RollStageUI:CollectPassable()
    local list = {}
    for _, card in ipairs(self.activeCards) do
        local s = card.session
        local offered = (card:IsShown() and card.btnPass:IsShown()) or card.queuedState ~= nil
        if s and offered and s.kind == "ITEM" and not s.isSimulated and s.rollID
            and not s.wish and not s.settled and not s.localRolled and not s.minimized and IsAwaitingLocalChoice(card) then
            list[#list + 1] = card
        end
    end
    return list
end

function RollStageUI:UpdatePassAllButton()
    local btn = self.passAllBtn
    if not btn then return end
    local list = self:CollectPassable()
    local sig = ""
    for _, card in ipairs(list) do
        sig = sig .. card.session.rollID .. ","
    end
    -- the list under the cursor changed: the button waits a moment so a click meant for the old list is dropped
    if sig ~= self.passAllSig then
        self.passAllSig = sig
        self.passAllLockUntil = GetTime() + CLICK_LOCK_SECONDS
    end
    if #list >= 2 and Addon:GetConfig().showPassAllButton ~= false then
        btn.text:SetText(Addon:L("BTN_PASS_ALL", #list))
        btn:Show()
    else
        btn:Hide()
    end
end

function RollStageUI:PassAllVisible()
    if GetTime() < (self.passAllLockUntil or 0) then
        return 0
    end
    -- one pass over the list as it is now; rolls that appear later are not touched
    local ids = {}
    for _, card in ipairs(self:CollectPassable()) do
        ids[#ids + 1] = card.session.rollID
    end
    for _, rollID in ipairs(ids) do -- the client may answer at once and change the cards meanwhile
        Addon.RollEngine:CastLootRoll(rollID, 0)
    end
    self:Disarm()
    return #ids
end

function RollStageUI:ShowPassAllTooltip(owner)
    if not GameTooltip or not GameTooltip.SetOwner then return end
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(Addon:L("BTN_PASS_ALL_TT"), 0.9, 0.92, 0.96)
    for _, card in ipairs(self:CollectPassable()) do
        GameTooltip:AddLine(card.session.itemLink or card.session.itemName or "?", 1, 1, 1)
    end
    GameTooltip:Show()
end

-- ---------------------------------------------------------------------------------------------------
-- F7 / F8
-- ---------------------------------------------------------------------------------------------------
-- "[Item]: Mira, Need 84" into the chat edit box. Never sent.
function RollStageUI:ResultText(session)
    if not session or not session.settled or not session.itemLink then return nil end
    if session.outcome == "ALL_PASSED" then
        return Addon:L("RESULT_LINK_PASSED", session.itemLink)
    elseif session.winner then
        local label = session.winType and GetRollLabel(session.winType) or ""
        return Addon:L("RESULT_LINK", session.itemLink, Addon:StripRealm(session.winner), label, tostring(session.winRoll or "-"))
    end
    return nil
end

function RollStageUI:InsertResultIntoChat(session)
    local text = self:ResultText(session)
    if not text then return false end
    local util = ChatFrameUtil
    if util and util.InsertLink and util.InsertLink(text) then
        return true
    end
    if util and util.OpenChat then
        util.OpenChat(text) -- opens the edit box with the text in it; the player decides whether to send
        return true
    end
    return false
end

function RollStageUI:RestoreLastCard()
    local session = self.lastDismissed
    local raid = Addon.RaidRoll and Addon.RaidRoll.active
    if raid and Addon.RaidRoll:IsOpen(raid) and not self:FindActiveCard(raid.id) then
        session = raid -- C10: a round that still runs comes first, whatever was closed after it
    end
    if not session or not (session.settled or session.kind == "RAID") or self:FindActiveCard(session.id) then
        Addon:Print(Addon:L("LAST_NONE"))
        return false
    end
    self:ShowCard(session, nil)
    self:ScheduleAutoHide(session.id)
    return true
end

-- E11 switched while rolls are running: everything in motion ends on the spot
function RollStageUI:ApplyMotionSetting()
    if Addon:GetConfig().reducedMotion then
        self:FinishAllMotion()
    end
end

function RollStageUI:RefreshLocale()
    Addon:SetBindingLabels()
    if self.anchor and self.anchor.label then
        self.anchor.label:SetText(Addon:L(self:IsSplit() and "FEED_ANCHOR" or "STAGE_ANCHOR"))
    end
    if self.actionAnchor then self.actionAnchor.label:SetText(Addon:L("ACTION_ANCHOR")) end
    if self.doneBtn then self.doneBtn.text:SetText(Addon:L("BTN_DONE")) end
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
    self.actionAnchor:SetScale(cfg.scale or 1.0)
    self.actionAnchor:SetWidth(cfg.cardWidth or 360)

    -- The position is kept in UIParent units and divided by the scale when applied, so changing the
    -- scale scales the stage around its place instead of letting it wander. Data saved by older versions
    -- (offsets in the scaled space, no `ui` mark) are converted once.
    local scale = cfg.scale or 1.0
    if scale <= 0 then scale = 1.0 end
    local split = self:IsSplit()
    local sp = cfg[self:PointKey()]
    if sp and sp.point and not sp.ui then
        sp.x, sp.y, sp.ui = (sp.x or 0) * (self.lastScale or scale), (sp.y or 0) * (self.lastScale or scale), true
    end
    self.lastScale = scale
    self.anchor:ClearAllPoints()
    if sp and sp.point then
        self.anchor:SetPoint(sp.point, UIParent, sp.relPoint or sp.point, (sp.x or 0) / scale, (sp.y or 0) / scale)
    elseif split then
        -- the results: a top corner, the list grows down (under the minimap)
        self.anchor:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40 / scale, -230 / scale)
    else
        self.anchor:SetPoint("CENTER", UIParent, "CENTER", 0 / scale, 140 / scale)
    end
    -- the action field: one roll at a time, in the middle a little below the centre
    local ap = cfg.actionPoint
    self.actionAnchor:ClearAllPoints()
    if ap and ap.point then
        self.actionAnchor:SetPoint(ap.point, UIParent, ap.relPoint or ap.point, (ap.x or 0) / scale, (ap.y or 0) / scale)
    else
        self.actionAnchor:SetPoint("CENTER", UIParent, "CENTER", 0, -110 / scale)
    end
    if split then self.actionAnchor:Show() else self.actionAnchor:Hide() end
    self.anchor.label:SetText(Addon:L(split and "FEED_ANCHOR" or "STAGE_ANCHOR"))

    self:UpdateHandle()

    if self.passAllBtn then
        self.passAllBtn:ClearAllPoints()
        if split then
            self.passAllBtn:SetPoint("BOTTOMRIGHT", self.actionAnchor, "TOPRIGHT", 0, 4)
        elseif self:GrowsUp() then
            self.passAllBtn:SetPoint("TOPRIGHT", self.anchor, "BOTTOMRIGHT", 0, -4)
        else
            self.passAllBtn:SetPoint("BOTTOMRIGHT", self.anchor, "TOPRIGHT", 0, 4)
        end
    end

    for _, card in ipairs(self.activeCards) do
        if card.session then
            self:PopulateCard(card, card.session, nil)
        end
    end
    self:ReflowCards()
end

-- The green bar is only there to be moved: visible and draggable while Edit Mode is open, after /fr move and
-- while test cards are on the stage. In all other cases it is invisible and takes no mouse (the "pass all"
-- button hangs on the anchor and does not depend on it). A locked stage never shows it.
function RollStageUI:IsHandleWanted()
    if Addon:GetConfig().stageLocked then return false end
    if self.moveMode or (Addon.EditMode and Addon.EditMode:IsActive()) then return true end
    for _, card in ipairs(self.activeCards) do
        if card.session and card.session.isSimulated then return true end
    end
    return false
end

function RollStageUI:UpdateHandle()
    local anchor = self.anchor
    if not anchor then return end
    if Addon:GetConfig().stageLocked then self.moveMode = false end
    local show = self:IsHandleWanted()
    local action = self.actionAnchor
    if action then
        if show and self:IsSplit() then
            action:EnableMouse(true) action.bg:Show() action.label:Show()
        else
            if action.barDragging then
                action.barDragging = nil
                action:StopMovingOrSizing()
                self:SaveActionPosition()
            end
            action:EnableMouse(false) action.bg:Hide() action.label:Hide()
        end
    end
    if show then
        anchor:EnableMouse(true)
        anchor.bg:Show()
        anchor.label:Show()
    else
        if anchor.barDragging then
            anchor.barDragging = nil
            anchor:StopMovingOrSizing()
            self:SaveStagePosition()
        end
        anchor:EnableMouse(false)
        anchor.bg:Hide()
        anchor.label:Hide()
    end
    if self.doneBtn then
        if self.moveMode then self.doneBtn:Show() else self.doneBtn:Hide() end
    end
end

-- /fr move: the bar stays until the player says "Done", presses ESC or uses /fr move again
function RollStageUI:SetMoveMode(on)
    on = on and true or false
    if self.moveMode == on then return end
    if on and Addon:GetConfig().stageLocked then
        Addon:Print(Addon:L("STAGE_MOVE_LOCKED"))
        return
    end
    self.moveMode = on
    self:UpdateHandle()
    if Addon.PartyTracker then Addon.PartyTracker:RefreshAll() end -- the free own badge can be placed meanwhile
    Addon:Print(Addon:L(on and "STAGE_MOVE_ON" or "STAGE_MOVE_OFF"))
end

function RollStageUI:ToggleMoveMode()
    self:SetMoveMode(not self.moveMode)
end

local function StageEditModeChanged()
    RollStageUI:UpdateHandle()
end

-- reads the anchor's place after the player moved it and stores it in UIParent units (the results list of the
-- split stage has a place of its own)
function RollStageUI:SaveStagePosition()
    local scale = Addon:GetConfig().scale or 1.0
    local point, _, relPoint, x, y = self.anchor:GetPoint(1)
    Addon:GetConfig()[self:PointKey()] = {
        point = point,
        relPoint = relPoint,
        x = floor((x or 0) * scale + 0.5),
        y = floor((y or 0) * scale + 0.5),
        ui = true,
    }
end

function RollStageUI:SaveActionPosition()
    local scale = Addon:GetConfig().scale or 1.0
    local point, _, relPoint, x, y = self.actionAnchor:GetPoint(1)
    Addon:GetConfig().actionPoint = {
        point = point,
        relPoint = relPoint,
        x = floor((x or 0) * scale + 0.5),
        y = floor((y or 0) * scale + 0.5),
        ui = true,
    }
end

function RollStageUI:NudgePosition(dx, dy)
    local cfg = Addon:GetConfig()
    local key = self:PointKey()
    if not cfg[key] then
        local point, _, relPoint, x, y = self.anchor:GetPoint(1)
        local scale = cfg.scale or 1.0
        cfg[key] = { point = point or "CENTER", relPoint = relPoint or "CENTER", x = (x or 0) * scale, y = (y or 140) * scale, ui = true }
    end
    cfg[key].x = (cfg[key].x or 0) + dx
    cfg[key].y = (cfg[key].y or 0) + dy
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

-- Which quadrants of a minimap shape are round (right-bottom, left-bottom, right-top, left-top): the
-- shape comes from GetMinimapShape(), which minimap addons define; without it the minimap is round.
local MINIMAP_ROUND_QUADRANTS = {
    ["ROUND"] = { true, true, true, true },
    ["SQUARE"] = { false, false, false, false },
    ["CORNER-TOPLEFT"] = { false, false, false, true },
    ["CORNER-TOPRIGHT"] = { false, false, true, false },
    ["CORNER-BOTTOMLEFT"] = { false, true, false, false },
    ["CORNER-BOTTOMRIGHT"] = { true, false, false, false },
    ["SIDE-LEFT"] = { false, true, false, true },
    ["SIDE-RIGHT"] = { true, false, true, false },
    ["SIDE-TOP"] = { false, false, true, true },
    ["SIDE-BOTTOM"] = { true, true, false, false },
    ["TRICORNER-TOPLEFT"] = { false, true, true, true },
    ["TRICORNER-TOPRIGHT"] = { true, false, true, true },
    ["TRICORNER-BOTTOMLEFT"] = { true, true, false, true },
    ["TRICORNER-BOTTOMRIGHT"] = { true, true, true, false },
}

-- offset of the button from the minimap's centre for an angle in degrees (D8)
function RollStageUI:MinimapOffset(degrees)
    local w = ((Minimap and Minimap.GetWidth and Minimap:GetWidth()) or 140) / 2 + 10
    local angle = rad(degrees)
    local x, y = cos(angle), sin(angle)
    local shape = GetMinimapShape and GetMinimapShape() or "ROUND"
    local quads = MINIMAP_ROUND_QUADRANTS[shape] or MINIMAP_ROUND_QUADRANTS.ROUND
    local q = 1
    if x < 0 then q = q + 1 end
    if y > 0 then q = q + 2 end
    if quads[q] then
        return x * w, y * w
    end
    local diag = math.sqrt(2 * w * w)
    return max(-w, min(w, x * diag)), max(-w, min(w, y * diag))
end

function RollStageUI:UpdateMinimapButton()
    if not self.minimapBtn then return end
    local cfg = Addon:GetConfig()
    if not cfg.minimapButtonEnabled then
        self.minimapBtn:Hide()
        return
    end
    self.minimapBtn:Show()
    self.minimapBtn:ClearAllPoints()
    if Minimap then
        local x, y = self:MinimapOffset(cfg.minimapAngle or 220)
        self.minimapBtn:SetPoint("CENTER", Minimap, "CENTER", x, y)
    end
end

-- module-level (no closure per drag)
local function MinimapDragOnUpdate()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    cx, cy = cx / scale, cy / scale
    -- Lua 5.1 has math.atan2; later versions only have the two-argument math.atan
    local dy, dx = cy - my, cx - mx
    local rad2 = math.atan2 and math.atan2(dy, dx) or math.atan(dy, dx)
    Addon:GetConfig().minimapAngle = math.deg(rad2)
    RollStageUI:UpdateMinimapButton()
end

-- Forever only: entry in the addon compartment (the menu of the minimap addon button). Runtime registration,
-- so no global function is needed; every missing piece just means no entry.
function RollStageUI:RegisterCompartment()
    if self.compartmentDone then return end
    local comp = _G.AddonCompartmentFrame
    if type(comp) ~= "table" or type(comp.RegisterAddon) ~= "function" then return end
    self.compartmentDone = true
    pcall(comp.RegisterAddon, comp, {
        text = "ForeverRoll",
        icon = "Interface\\AddOns\\ForeverRoll\\Textures\\d100_body.tga",
        notCheckable = true,
        registerForAnyClick = true,
        func = function()
            if Addon.ConfigUI then Addon.ConfigUI:Toggle() end
        end,
    })
end

function RollStageUI:CreateMinimapButton()
    self:RegisterCompartment()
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
        self:SetScript("OnUpdate", MinimapDragOnUpdate)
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
            if Addon.History and Addon.History.GetTodayStats then
                local t = Addon.History:GetTodayStats()
                local open = Addon.RollEngine and Addon.RollEngine:CountOpenRolls() or 0
                GameTooltip:AddLine(Addon:L("MINIMAP_TT_TODAY", t.wins, t.rolls, open), 0.20, 0.84, 0.56)
            end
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
    Addon:ApplyColorMode()
    if self.anchor then return end

    -- F1: Bindings.xml calls ForeverRollKeyFrame:Press("NEED" | "GREED" | "DE" | "PASS")
    local keys = CreateFrame("Frame", "ForeverRollKeyFrame", UIParent)
    keys.Press = function(_, action) RollStageUI:KeyPress(action) end
    Addon:SetBindingLabels()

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
            self.barDragging = true
            self:StartMoving()
        end
    end)
    anchor:SetScript("OnDragStop", function(self)
        self.barDragging = nil
        self:StopMovingOrSizing()
        RollStageUI:SaveStagePosition()
    end)
    -- F8: right click on the bar brings the last finished card back
    anchor:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            RollStageUI:RestoreLastCard()
        end
    end)

    -- the action field of the split stage: one roll at a time; its bar shows while the stage can be moved
    local action = CreateFrame("Frame", "ForeverRollActionAnchor", UIParent)
    action:SetSize(360, 22)
    action:SetFrameStrata("MEDIUM")
    action:SetMovable(true)
    action:SetClampedToScreen(true)
    action:RegisterForDrag("LeftButton")
    action.bg = action:CreateTexture(nil, "BACKGROUND")
    action.bg:SetAllPoints(action)
    action.bg:SetColorTexture(0.42, 0.30, 0.04, 0.85)
    action.label = action:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    action.label:SetPoint("CENTER", action, "CENTER", 0, 0)
    action.label:SetText(Addon:L("ACTION_ANCHOR"))
    action:SetScript("OnDragStart", function(self)
        if not Addon:GetConfig().stageLocked then
            self.barDragging = true
            self:StartMoving()
        end
    end)
    action:SetScript("OnDragStop", function(self)
        self.barDragging = nil
        self:StopMovingOrSizing()
        RollStageUI:SaveActionPosition()
    end)
    action:EnableMouse(false)
    action.bg:Hide()
    action.label:Hide()
    self.actionAnchor = action

    -- F2 button: on the free side of the bar, only while two or more rolls wait
    local passAll = CreateFrame("Button", nil, anchor, BACKDROP_TPL)
    passAll:SetSize(120, 20)
    if passAll.SetBackdrop then
        passAll:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 8, edgeSize = 8,
            insets = { left = 2, right = 2, top = 2, bottom = 2 },
        })
        passAll:SetBackdropColor(0.18, 0.2, 0.26, 0.95)
        passAll:SetBackdropBorderColor(0.55, 0.58, 0.64, 0.9)
    end
    passAll.text = passAll:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    passAll.text:SetPoint("CENTER", passAll, "CENTER", 0, 0)
    passAll:SetScript("OnClick", function()
        RollStageUI:PassAllVisible()
    end)
    passAll:SetScript("OnEnter", function(self)
        RollStageUI:ShowPassAllTooltip(self)
    end)
    passAll:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
    passAll:Hide()
    self.passAllBtn = passAll
    anchor.passAllBtn = passAll

    -- "Done" ends /fr move; the frame is in UISpecialFrames, so ESC ends it too
    local done = CreateFrame("Button", "ForeverRollMoveDone", anchor, BACKDROP_TPL)
    done:SetSize(56, 18)
    done:SetPoint("RIGHT", anchor, "RIGHT", -2, 0)
    done:SetFrameLevel((anchor:GetFrameLevel() or 1) + 5)
    if done.SetBackdrop then
        done:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            tile = false, edgeSize = 1,
        })
        done:SetBackdropColor(0.04, 0.2, 0.14, 0.95)
        done:SetBackdropBorderColor(0.20, 0.84, 0.56, 0.9)
    end
    done.text = done:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    done.text:SetPoint("CENTER", done, "CENTER", 0, 0)
    done.text:SetText(Addon:L("BTN_DONE"))
    done:SetScript("OnClick", function()
        RollStageUI:SetMoveMode(false)
    end)
    done:SetScript("OnHide", function()
        RollStageUI:SetMoveMode(false)
    end)
    done:Hide()
    self.doneBtn = done
    if UISpecialFrames then tinsert(UISpecialFrames, "ForeverRollMoveDone") end

    self.anchor = anchor
    self:ApplyLayout()
    self:CreateMinimapButton()
    if Addon.EditMode then
        Addon.EditMode:OnChange(StageEditModeChanged)
        Addon.EditMode:Watch()
    end
end
