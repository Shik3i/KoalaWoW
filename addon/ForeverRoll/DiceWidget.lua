local _, Addon = ...

local random, max, min, floor = math.random, math.max, math.min, math.floor
local tostring = tostring

local DiceWidget = {}
Addon.DiceWidget = DiceWidget

local TEX_PATH = "Interface\\AddOns\\ForeverRoll\\Textures\\"

-- Cross-version Scale helper (11503 uses SetScale, 16001/Retail uses SetScaleFrom/SetScaleTo)
local function SetAnimScale(anim, fromScale, toScale, legacyFactor)
    if anim.SetScaleFrom and anim.SetScaleTo then
        anim:SetScaleFrom(fromScale, fromScale)
        anim:SetScaleTo(toScale, toScale)
    elseif anim.SetScale then
        local f = legacyFactor or toScale
        anim:SetScale(f, f)
    end
end

Addon.SetAnimScale = SetAnimScale

-- the same for a scale that differs in x and y (the flip turns the die over its vertical axis)
local function SetAnimScaleXY(anim, fromX, fromY, toX, toY, legacyX, legacyY)
    if anim.SetScaleFrom and anim.SetScaleTo then
        anim:SetScaleFrom(fromX, fromY)
        anim:SetScaleTo(toX, toY)
    elseif anim.SetScale then
        anim:SetScale(legacyX, legacyY)
    end
end

local TUMBLE_DEGREES = { 28, -52, 36, -12 } -- wobble: the sum is 0, the die ends where it began
local TUMBLE_HOPS = { 12, -12, 7, -7 }
local SPIN_BODY_TINT = { 0.45, 0.62, 0.86, 1.0 } -- neutral tint while a roll is running
local SPIN_RING_TINT = { 0.38, 0.78, 0.98 }
local INK_DARK = { 0.05, 0.06, 0.09 }

-- Module-level reusable OnUpdate handler (zero closure allocation per roll)
local function ScrambleOnUpdate(self, elapsed)
    if not self.scrambleActive then
        self:SetScript("OnUpdate", nil)
        return
    end
    self.scrambleElapsed = self.scrambleElapsed + elapsed
    local dur = max(0.15, self.scrambleDuration)
    local progress = min(1, self.scrambleElapsed / dur)

    if progress >= 1 then
        self.scrambleActive = false
        self:SetScript("OnUpdate", nil)
        self:FinishRoll(true)
        return
    end

    -- Ease-out tick interval: fast at start, slowing down near lock-in
    local interval = 0.03 + (progress * progress) * 0.10
    self.scrambleTick = self.scrambleTick + elapsed
    if self.scrambleTick >= interval then
        self.scrambleTick = 0
        local lo = self.minVal or 1
        local hi = self.maxVal or 100
        if hi < lo then hi = lo end
        -- the numbers close in on the result: the later, the narrower the range around it
        local final = tonumber(self.finalValue)
        if final and progress > 0.35 then
            local spread = floor((hi - lo) * (1 - progress) * 0.5)
            lo = max(lo, final - spread)
            hi = min(hi, final + spread)
            if hi < lo then lo, hi = final, final end
        end
        self.SetNumberDisplay(random(lo, hi))
    end
end

function DiceWidget:Create(parent, size)
    local box = CreateFrame("Frame", nil, parent)
    box:SetSize(size or 56, size or 56)

    -- Radial glow halo
    local glow = box:CreateTexture(nil, "BACKGROUND")
    glow:SetPoint("CENTER", box, "CENTER", 0, 0)
    glow:SetSize((size or 56) * 1.48, (size or 56) * 1.48)
    glow:SetTexture(TEX_PATH .. "d100_glow.tga")
    glow:SetBlendMode("ADD")
    glow:SetAlpha(0)
    box.glow = glow

    -- Counter-rotating arcane ring
    local ring = box:CreateTexture(nil, "BORDER")
    ring:SetPoint("CENTER", box, "CENTER", 0, 0)
    ring:SetSize((size or 56) * 1.12, (size or 56) * 1.12)
    ring:SetTexture(TEX_PATH .. "d100_ring.tga")
    ring:SetVertexColor(0.22, 0.74, 0.97, 0.85)
    box.ring = ring

    -- Faceted d100 body (or the player's own texture from LibSharedMedia)
    local body = box:CreateTexture(nil, "ARTWORK")
    body:SetPoint("CENTER", box, "CENTER", 0, 0)
    body:SetSize(size or 56, size or 56)
    body:SetTexture((Addon.ResolveDieTexture and Addon:ResolveDieTexture()) or (TEX_PATH .. "d100_body.tga"))
    body:SetVertexColor(0.28, 0.42, 0.62, 1.0)
    box.body = body

    -- Number readout
    local numText = box:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    numText:SetPoint("CENTER", box, "CENTER", 0, 0)
    numText:SetText("?")
    numText:SetTextColor(1, 1, 1, 1)
    box.numText = numText

    -- Pre-allocated AnimationGroup 1: Body spin + subtle pop
    local spinBody = body:CreateAnimationGroup()
    local rotBody = spinBody:CreateAnimation("Rotation")
    rotBody:SetDegrees(-540)
    rotBody:SetDuration(0.95)
    rotBody:SetSmoothing("OUT")
    rotBody:SetOrigin("CENTER", 0, 0)
    rotBody:SetOrder(1)

    local scaleUp = spinBody:CreateAnimation("Scale")
    SetAnimScale(scaleUp, 1.0, 1.16, 1.16)
    scaleUp:SetDuration(0.25)
    scaleUp:SetOrigin("CENTER", 0, 0)
    scaleUp:SetOrder(1)

    local scaleDown = spinBody:CreateAnimation("Scale")
    SetAnimScale(scaleDown, 1.16, 1.0, 0.862)
    scaleDown:SetDuration(0.35)
    scaleDown:SetOrigin("CENTER", 0, 0)
    scaleDown:SetOrder(2)

    box.spinBody = spinBody
    box.rotBody = rotBody

    -- Pre-allocated AnimationGroup 2: Ring counter-rotation
    local spinRing = ring:CreateAnimationGroup()
    local rotRing = spinRing:CreateAnimation("Rotation")
    rotRing:SetDegrees(360)
    rotRing:SetDuration(1.05)
    rotRing:SetSmoothing("OUT")
    rotRing:SetOrigin("CENTER", 0, 0)
    spinRing:SetLooping("NONE")
    box.spinRing = spinRing
    box.rotRing = rotRing

    -- Pre-allocated AnimationGroup 3: Settle bounce + glow flare
    local settleGroup = box:CreateAnimationGroup()
    local s1 = settleGroup:CreateAnimation("Scale")
    SetAnimScale(s1, 1.0, 1.22, 1.22)
    s1:SetDuration(0.14)
    s1:SetOrigin("CENTER", 0, 0)
    s1:SetOrder(1)
    local s2 = settleGroup:CreateAnimation("Scale")
    SetAnimScale(s2, 1.22, 1.0, 0.819)
    s2:SetDuration(0.20)
    s2:SetOrigin("CENTER", 0, 0)
    s2:SetOrder(2)
    box.settleGroup = settleGroup

    local glowAnim = glow:CreateAnimationGroup()
    local ga1 = glowAnim:CreateAnimation("Alpha")
    ga1:SetFromAlpha(0.15)
    ga1:SetToAlpha(0.95)
    ga1:SetDuration(0.22)
    ga1:SetOrder(1)
    local ga2 = glowAnim:CreateAnimation("Alpha")
    ga2:SetFromAlpha(0.95)
    ga2:SetToAlpha(0.45)
    ga2:SetDuration(0.55)
    ga2:SetOrder(2)
    glowAnim:SetScript("OnFinished", function()
        if box.targetGlowAlpha then
            glow:SetAlpha(box.targetGlowAlpha)
        end
    end)
    box.glowAnim = glowAnim

    -- Pre-allocated AnimationGroup 4 (roll "tumble"): the body wobbles and hops; 5 (roll "flip"): it turns over
    -- twice; 6 (win "pulse"): the whole die swells three times. Durations are set per roll, nothing is created then.
    local tumble = body:CreateAnimationGroup()
    box.tumbleAnims = {}
    for i = 1, 4 do
        local rot = tumble:CreateAnimation("Rotation")
        rot:SetDegrees(TUMBLE_DEGREES[i])
        rot:SetDuration(0.2)
        rot:SetSmoothing("IN_OUT")
        rot:SetOrigin("CENTER", 0, 0)
        rot:SetOrder(i)
        local hop = tumble:CreateAnimation("Translation")
        hop:SetOffset(0, TUMBLE_HOPS[i])
        hop:SetDuration(0.2)
        hop:SetSmoothing("IN_OUT")
        hop:SetOrder(i)
        box.tumbleAnims[#box.tumbleAnims + 1] = rot
        box.tumbleAnims[#box.tumbleAnims + 1] = hop
    end
    box.tumbleBody = tumble

    local flip = body:CreateAnimationGroup()
    box.flipAnims = {}
    for i = 1, 4 do
        local closing = (i % 2 == 1)
        local s = flip:CreateAnimation("Scale")
        if closing then
            SetAnimScaleXY(s, 1.0, 1.0, 0.08, 1.0, 0.08, 1.0)
        else
            SetAnimScaleXY(s, 0.08, 1.0, 1.0, 1.0, 12.5, 1.0)
        end
        s:SetDuration(0.2)
        s:SetSmoothing(closing and "IN" or "OUT")
        s:SetOrigin("CENTER", 0, 0)
        s:SetOrder(i)
        box.flipAnims[i] = s
    end
    box.flipBody = flip

    local winPulse = box:CreateAnimationGroup()
    for i = 1, 6 do
        local up = (i % 2 == 1)
        local s = winPulse:CreateAnimation("Scale")
        if up then SetAnimScale(s, 1.0, 1.30, 1.30) else SetAnimScale(s, 1.30, 1.0, 0.769) end
        s:SetDuration(0.16)
        s:SetSmoothing(up and "OUT" or "IN")
        s:SetOrigin("CENTER", 0, 0)
        s:SetOrder(i)
    end
    box.winPulse = winPulse

    -- State for number scramble
    box.scrambleActive = false
    box.scrambleElapsed = 0
    box.scrambleDuration = 1.0
    box.scrambleTick = 0
    box.finalValue = nil
    box.minVal = 1
    box.maxVal = 100
    box.targetGlowAlpha = 0

    function box:StopAll()
        self.scrambleActive = false
        self:SetScript("OnUpdate", nil)
        if self.spinBody and self.spinBody:IsPlaying() then self.spinBody:Stop() end
        if self.spinRing and self.spinRing:IsPlaying() then self.spinRing:Stop() end
        if self.settleGroup and self.settleGroup:IsPlaying() then self.settleGroup:Stop() end
        if self.glowAnim and self.glowAnim:IsPlaying() then self.glowAnim:Stop() end
        if self.tumbleBody and self.tumbleBody:IsPlaying() then self.tumbleBody:Stop() end
        if self.flipBody and self.flipBody:IsPlaying() then self.flipBody:Stop() end
        if self.winPulse and self.winPulse:IsPlaying() then self.winPulse:Stop() end
    end

    -- All three layers of the die go through here: the skin decides how the colour of the result is shown.
    -- CLASSIC (the default) is the old look: body, ring and glow in the colour of the result.
    function box:Tint(c, ringC, ringA, withGlow)
        self.tintC, self.tintRing, self.tintRA, self.tintGlow = c, ringC, ringA, withGlow
        local Look = Addon.Look
        local skin = Look and Look:GetDiceSkin()
        local r, g, b, a = c[1], c[2], c[3], c[4] or 1.0
        local rc = ringC or c
        if not skin or not skin.body then
            body:SetVertexColor(r, g, b, a)
            ring:SetVertexColor(rc[1], rc[2], rc[3], ringA)
            if withGlow then glow:SetVertexColor(r, g, b, 1.0) end
            if body.SetDesaturated then body:SetDesaturated(false) end
            ring:SetBlendMode("BLEND")
            numText:SetTextColor(1, 1, 1, 1)
            if self.ApplyInk then self:ApplyInk() end
            return
        end
        local m, sb, sr = skin.mix, skin.body, skin.ring
        local br, bg, bb = sb[1] * (1 - m) + r * m, sb[2] * (1 - m) + g * m, sb[3] * (1 - m) + b * m
        local rm = m * 0.6
        body:SetVertexColor(br, bg, bb, a)
        ring:SetVertexColor(sr[1] * (1 - rm) + rc[1] * rm, sr[2] * (1 - rm) + rc[2] * rm, sr[3] * (1 - rm) + rc[3] * rm, ringA)
        if withGlow then glow:SetVertexColor(r, g, b, 1.0) end
        if body.SetDesaturated then body:SetDesaturated(skin.desat and true or false) end
        ring:SetBlendMode(skin.ringAdd and "ADD" or "BLEND")
        -- the number: white or dark, whichever reads better on this body
        if Look.Contrast(1, 1, 1, br, bg, bb) >= Look.Contrast(INK_DARK[1], INK_DARK[2], INK_DARK[3], br, bg, bb) then
            numText:SetTextColor(1, 1, 1, 1)
        else
            numText:SetTextColor(INK_DARK[1], INK_DARK[2], INK_DARK[3], 1)
        end
        if self.ApplyInk then self:ApplyInk() end
    end

    -- the skin was changed: the die shows its last colours again, in the new skin
    function box:ReapplySkin()
        if box.ApplyFace then box:ApplyFace() end
        if self.tintC then self:Tint(self.tintC, self.tintRing, self.tintRA, self.tintGlow) end
        local cfg = Addon.GetConfig and Addon:GetConfig() or nil
        if cfg and tonumber(cfg.dieScale) then
            box:SetScale((tonumber(cfg.dieScale) or 100) / 100)
        end
        box:ApplyInk()
    end

    -- M9: the colour of the text on the die. An unknown or empty choice keeps what the skin picked (white or dark).
    local INKS = {
        WHITE = { 1.00, 1.00, 1.00 },
        DARK = INK_DARK,
        GOLD = { 1.00, 0.82, 0.25 },
        GREEN = { 0.24, 0.86, 0.48 },
        RED = { 1.00, 0.45, 0.45 },
        BLUE = { 0.55, 0.80, 1.00 },
    }
    function box:ApplyInk()
        local cfg = Addon.GetConfig and Addon:GetConfig() or nil
        local c = cfg and INKS[tostring(cfg.dieInk or "")] or nil
        self.ink = c -- nil: the skin's own choice stands
        if c then numText:SetTextColor(c[1], c[2], c[3], 1) end
    end

    -- M9: the face of the die: the player's LibSharedMedia texture, else the shipped one
    function box:ApplyFace()
        local path = Addon.ResolveDieTexture and Addon:ResolveDieTexture() or nil
        self.customFace = path or nil
        if body.SetTexture then body:SetTexture(path or (TEX_PATH .. "d100_body.tga")) end
    end

    local function SetNumberDisplay(textStr)
        local str = textStr ~= nil and tostring(textStr) or "?"
        local len = #str
        if len >= 6 and GameFontNormalSmall then
            numText:SetFontObject(GameFontNormalSmall)
        elseif len >= 4 and GameFontNormal then
            numText:SetFontObject(GameFontNormal)
        elseif GameFontNormalLarge then
            numText:SetFontObject(GameFontNormalLarge)
        end
        numText:SetText(str)
    end
    box.SetNumberDisplay = SetNumberDisplay
    -- what the die currently shows and which ink the player chose (nil = the skin's own choice)
    function box:GetNumber() return numText:GetText() end
    function box:GetInk() return self.ink end

    local function ApplyStatic(self, valueText, colorTbl, glowAlpha)
        local c = colorTbl or { 0.28, 0.42, 0.62, 1.0 }
        self:Tint(c, c, 0.85, true)
        self.targetGlowAlpha = glowAlpha or 0
        self.glow:SetAlpha(self.targetGlowAlpha)
        self.SetNumberDisplay(valueText)
    end

    -- A data update during a running roll animation must not cut it short: the state is kept and
    -- shown when the animation ends (PlayRoll starts a new roll and drops it)
    function box:SetStaticState(valueText, colorTbl, glowAlpha)
        if self.scrambleActive then
            self.pending = { valueText, colorTbl, glowAlpha }
            return
        end
        self.pending = nil
        -- the settle bounce and glow flare that follow a roll are part of it: leave them running
        if not ((self.settleGroup and self.settleGroup:IsPlaying()) or (self.glowAnim and self.glowAnim:IsPlaying())
            or (self.winPulse and self.winPulse:IsPlaying())) then
            self:StopAll()
        end
        ApplyStatic(self, valueText, colorTbl, glowAlpha)
    end

    -- The roll jumps to its end on the spot (reduced motion switched on): final state, no animation
    function box:Complete()
        local wasRolling = self.scrambleActive
        self:StopAll()
        if wasRolling then
            local pending = self.pending
            self.pending = nil
            local c = self.finalColor or Addon.ROLL_COLORS.WIN
            ApplyStatic(self, self.finalValue, c, self.targetGlowAlpha)
            if pending then
                ApplyStatic(self, pending[1], pending[2], pending[3])
            end
        end
    end

    function box:FinishRoll(fromScramble)
        local c = self.finalColor or Addon.ROLL_COLORS.WIN
        self:Tint(c, c, 0.95, true)
        self.SetNumberDisplay(self.finalValue)

        local cfg = Addon:GetConfig()
        -- roll animation "off": the number is there, nothing moves (reduced motion: the same, for every mode)
        local motion = not cfg.reducedMotion and self.rollMode ~= "OFF"
        if motion and cfg.showGlowEffects and (self.targetGlowAlpha or 0) > 0 then
            self.glow:SetAlpha(self.targetGlowAlpha)
            self.glowAnim:Play()
        elseif cfg.showGlowEffects and (self.targetGlowAlpha or 0) > 0 then
            self.glow:SetAlpha(self.targetGlowAlpha)
        else
            self.glow:SetAlpha(0)
        end
        if motion and cfg.showDieSpin then
            self.settleGroup:Play()
        end

        -- the latest data the card got while the die rolled; applied without cutting the bounce short
        local pending = self.pending
        if pending then
            self.pending = nil
            ApplyStatic(self, pending[1], pending[2], pending[3])
        end
        if fromScramble and self.onFinished then
            self.onFinished(self)
        end
    end

    function box:PlayRoll(finalValue, minVal, maxVal, colorTbl, glowAlpha)
        self.pending = nil
        self:StopAll()
        local cfg = Addon:GetConfig()
        local dur = max(0.15, cfg.animDuration or 1.15)

        self.finalValue = finalValue
        self.minVal = minVal or 1
        self.maxVal = maxVal or 100
        self.finalColor = colorTbl or Addon.ROLL_COLORS.CUSTOM
        self.targetGlowAlpha = glowAlpha or 0.45

        -- Neutral spin tint while rolling
        self:Tint(SPIN_BODY_TINT, SPIN_RING_TINT, 0.90, false)
        self.glow:SetAlpha(0)

        -- "short" is only the pop at the end, "off" not even that (a roll animation that is not known counts as spin)
        local mode = Addon.Look and Addon.Look:GetRollAnim() or "SPIN"
        self.rollMode = mode
        if dur <= 0.20 or not cfg.showDieSpin or cfg.reducedMotion or mode == "OFF" or mode == "SHORT" then
            self:FinishRoll()
            return
        end
        -- a 95+ takes a moment longer to settle
        if tonumber(finalValue) and (tonumber(maxVal) or 100) > (tonumber(minVal) or 1)
            and (tonumber(finalValue) - (minVal or 1)) / ((maxVal or 100) - (minVal or 1)) >= 0.95 then
            dur = dur + 0.3
        end

        local bodyDur = dur * 0.92
        if mode == "TUMBLE" then
            for _, a in ipairs(self.tumbleAnims) do a:SetDuration(bodyDur / 4) end
            self.tumbleBody:Play()
        elseif mode == "FLIP" then
            for _, a in ipairs(self.flipAnims) do a:SetDuration(bodyDur / 4) end
            self.flipBody:Play()
        else
            self.rotBody:SetDuration(bodyDur)
            self.spinBody:Play()
        end
        self.rotRing:SetDuration(dur)
        self.spinRing:Play()

        self.scrambleActive = true
        self.scrambleElapsed = 0
        self.scrambleDuration = dur
        self.scrambleTick = 0
        self:SetScript("OnUpdate", ScrambleOnUpdate)
    end

    return box
end
