local _, Addon = ...

-- Package 6b: the win animations. Everything is made once per card and played again and again: a fixed pool of
-- confetti pieces (textures with their own AnimationGroup, no OnUpdate) and one light beam. Nothing is created
-- during a roll after the first use of an effect. Reduced motion plays none of it.
local random = math.random

local WinFx = {}
Addon.WinFx = WinFx

local PIECES = 14 -- confetti pieces per card (the pool: a burst never takes more)
-- UI-CastingBar-Spark: Forever Blizzard_NamePlates/Blizzard_NamePlateCastingBar.lua, Era Blizzard_ArenaUI.xml + Blizzard_NamePlateCastingBar.lua
local SPARK = "Interface\\CastingBar\\UI-CastingBar-Spark"
local PALETTE = {
    { 1.00, 0.82, 0.20 }, { 0.25, 0.85, 0.55 }, { 0.35, 0.70, 1.00 },
    { 0.95, 0.40, 0.55 }, { 0.75, 0.55, 1.00 }, { 1.00, 1.00, 1.00 },
}

local function Fx(card)
    local fx = card.fx
    if not fx then
        fx = {}
        card.fx = fx
    end
    return fx
end

local function EnsureConfetti(card)
    local fx = Fx(card)
    if fx.pieces then return fx.pieces end
    local pieces = {}
    for i = 1, PIECES do
        local tex = card:CreateTexture(nil, "OVERLAY", nil, 7)
        tex:SetSize(6, 6)
        tex:SetColorTexture(1, 1, 1, 1)
        tex:Hide()
        local group = tex:CreateAnimationGroup()
        local rot = group:CreateAnimation("Rotation")
        rot:SetOrder(1)
        rot:SetDuration(0.45)
        local rise = group:CreateAnimation("Translation")
        rise:SetOrder(1)
        rise:SetDuration(0.45)
        rise:SetSmoothing("OUT")
        local fall = group:CreateAnimation("Translation")
        fall:SetOrder(2)
        fall:SetDuration(0.70)
        fall:SetSmoothing("IN")
        local fade = group:CreateAnimation("Alpha")
        fade:SetOrder(2)
        fade:SetDuration(0.70)
        fade:SetFromAlpha(1)
        fade:SetToAlpha(0)
        local piece = { tex = tex, group = group, rot = rot, rise = rise, fall = fall, busy = false }
        group:SetScript("OnFinished", function()
            piece.busy = false
            tex:Hide()
        end)
        pieces[i] = piece
    end
    fx.pieces = pieces
    return pieces
end

local function EnsureBeam(card)
    local fx = Fx(card)
    if fx.beam then return fx.beam end
    local tex = card:CreateTexture(nil, "OVERLAY", nil, 6)
    tex:SetTexture(SPARK)
    tex:SetBlendMode("ADD")
    tex:Hide()
    local group = tex:CreateAnimationGroup()
    local move = group:CreateAnimation("Translation")
    move:SetOrder(1)
    move:SetDuration(0.75)
    move:SetSmoothing("IN_OUT")
    local fadeIn = group:CreateAnimation("Alpha")
    fadeIn:SetOrder(1)
    fadeIn:SetDuration(0.25)
    fadeIn:SetFromAlpha(0)
    fadeIn:SetToAlpha(1)
    local fadeOut = group:CreateAnimation("Alpha")
    fadeOut:SetOrder(1)
    fadeOut:SetStartDelay(0.45)
    fadeOut:SetDuration(0.30)
    fadeOut:SetFromAlpha(1)
    fadeOut:SetToAlpha(0)
    group:SetScript("OnFinished", function() tex:Hide() end)
    local beam = { tex = tex, group = group, move = move }
    fx.beam = beam
    return beam
end

-- A short word on the card (the frame is made with the card, RollStageUI). Big moments pop further, stay longer and
-- have a light behind them. Words that come at once on several cards (a boss with four items) follow each other.
local STAGGER, MAX_DELAY, BURST_GAP = 0.12, 0.48, 0.6
local MAX_WIDTH, MIN_SIZE = 72, 10
local burst, lastCall = 0, -100

function WinFx:Callout(card, word, color, big)
    local c = card.callout
    if c.group:IsPlaying() then c.group:Stop() end
    Addon:ApplyFont(c.text) -- the font and size chosen for the cards
    c.text:SetText(word)
    c.text:SetTextColor(color[1], color[2], color[3], 1)
    -- over the die; a long word gets smaller (never wider than the free place next to the die: the title and the
    -- status line end 72 pixels from the card's edge)
    local width = c.text:GetStringWidth()
    if type(width) == "number" and width > MAX_WIDTH then
        local face, size, flags = c.text:GetFont()
        if face then c.text:SetFont(face, math.max(MIN_SIZE, math.floor(size * MAX_WIDTH / width)), flags) end
    end
    if big then
        c.glow:SetVertexColor(color[1], color[2], color[3], 0.85)
        c.glow:Show()
    else
        c.glow:Hide()
    end
    local peak = big and 1.5 or 1.3
    Addon.SetAnimScale(c.grow, 1.0, peak, peak)
    Addon.SetAnimScale(c.settle, peak, 1.0, 1 / peak)
    local hold = big and 0.7 or 0.45
    c.rise:SetStartDelay(hold)
    c.fadeOut:SetStartDelay(hold)
    local now = GetTime()
    if now - lastCall > BURST_GAP then burst = 0 end
    c.delay = math.min(burst * STAGGER, MAX_DELAY)
    burst, lastCall = burst + 1, now
    c.wait:SetDuration(c.delay + 0.01)
    c.frame:Show()
    c.group:Play()
end

-- everything of the card's win animation ends on the spot and is out of sight (a card that is released or reused,
-- reduced motion, a change of the option)
local function StopWin(card)
    local dice = card.dice
    if dice and dice.winPulse and dice.winPulse:IsPlaying() then dice.winPulse:Stop() end
    local fx = card.fx
    if not fx then return end
    if fx.pieces then
        for _, p in ipairs(fx.pieces) do
            if p.group:IsPlaying() then p.group:Stop() end
            p.busy = false
            p.tex:Hide()
        end
    end
    if fx.beam then
        if fx.beam.group:IsPlaying() then fx.beam.group:Stop() end
        fx.beam.tex:Hide()
    end
end

-- the win animation and the word on the card
function WinFx:Stop(card)
    StopWin(card)
    if card.callout then
        if card.callout.group:IsPlaying() then card.callout.group:Stop() end
        card.callout.frame:Hide()
    end
end

function WinFx:Confetti(card)
    local pieces = EnsureConfetti(card)
    local dice = card.dice
    for _, p in ipairs(pieces) do
        if not p.busy then
            p.busy = true
            local tex = p.tex
            local c = PALETTE[random(#PALETTE)]
            local size = random(5, 8)
            tex:ClearAllPoints()
            tex:SetPoint("CENTER", dice, "CENTER", 0, 0)
            tex:SetSize(size, size + random(0, 3))
            tex:SetColorTexture(c[1], c[2], c[3], 1)
            tex:SetAlpha(1)
            local dx = random(-150, 60)
            p.rot:SetDegrees(random(-360, 360))
            p.rise:SetOffset(dx * 0.6, random(35, 85))
            p.fall:SetOffset(dx * 0.4, -random(30, 80))
            tex:Show()
            p.group:Play()
        end
    end
end

function WinFx:Shimmer(card)
    local beam = EnsureBeam(card)
    local tex = beam.tex
    local theme = Addon:GetTheme()
    local c = theme.winBorder or theme.accent or { 1, 1, 1 }
    local w, h = card:GetWidth(), card:GetHeight()
    tex:ClearAllPoints()
    tex:SetPoint("LEFT", card, "LEFT", 0, 0)
    tex:SetSize(40, h)
    tex:SetVertexColor(c[1], c[2], c[3], 1)
    tex:SetAlpha(1)
    beam.move:SetOffset(w - 40, 0)
    tex:Show()
    beam.group:Play()
end

-- the win of a card: mode = the player's choice (glow, pulse, confetti, shimmer, off)
function WinFx:Play(card)
    StopWin(card) -- the word on the card belongs to the same moment and keeps running
    local cfg = Addon:GetConfig()
    if cfg.reducedMotion then return end
    local mode = Addon.Look:GetWinAnim()
    if mode == "OFF" then return end
    local dice = card.dice
    if mode == "PULSE" and dice.winPulse then
        dice.winPulse:Play()
    elseif mode == "CONFETTI" then
        self:Confetti(card)
    elseif mode == "SHIMMER" then
        self:Shimmer(card)
    end
    if cfg.showGlowEffects and dice.glowAnim then dice.glowAnim:Play() end -- as before: the die flares up
end
