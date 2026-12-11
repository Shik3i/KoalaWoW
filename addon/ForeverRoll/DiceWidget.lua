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

    -- Faceted d100 body
    local body = box:CreateTexture(nil, "ARTWORK")
    body:SetPoint("CENTER", box, "CENTER", 0, 0)
    body:SetSize(size or 56, size or 56)
    body:SetTexture(TEX_PATH .. "d100_body.tga")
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

    local function ApplyStatic(self, valueText, colorTbl, glowAlpha)
        local c = colorTbl or { 0.28, 0.42, 0.62, 1.0 }
        self.body:SetVertexColor(c[1], c[2], c[3], c[4] or 1.0)
        self.ring:SetVertexColor(c[1], c[2], c[3], 0.85)
        self.glow:SetVertexColor(c[1], c[2], c[3], 1.0)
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
        if not ((self.settleGroup and self.settleGroup:IsPlaying()) or (self.glowAnim and self.glowAnim:IsPlaying())) then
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
        self.body:SetVertexColor(c[1], c[2], c[3], c[4] or 1.0)
        self.ring:SetVertexColor(c[1], c[2], c[3], 0.95)
        self.glow:SetVertexColor(c[1], c[2], c[3], 1.0)
        self.SetNumberDisplay(self.finalValue)

        local cfg = Addon:GetConfig()
        local motion = not cfg.reducedMotion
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
        self.body:SetVertexColor(0.45, 0.62, 0.86, 1.0)
        self.ring:SetVertexColor(0.38, 0.78, 0.98, 0.90)
        self.glow:SetAlpha(0)

        if dur <= 0.20 or not cfg.showDieSpin or cfg.reducedMotion then
            self:FinishRoll()
            return
        end
        -- a 95+ takes a moment longer to settle
        if tonumber(finalValue) and (tonumber(maxVal) or 100) > (tonumber(minVal) or 1)
            and (tonumber(finalValue) - (minVal or 1)) / ((maxVal or 100) - (minVal or 1)) >= 0.95 then
            dur = dur + 0.3
        end

        self.rotBody:SetDuration(dur * 0.92)
        self.rotRing:SetDuration(dur)
        self.spinBody:Play()
        self.spinRing:Play()

        self.scrambleActive = true
        self.scrambleElapsed = 0
        self.scrambleDuration = dur
        self.scrambleTick = 0
        self:SetScript("OnUpdate", ScrambleOnUpdate)
    end

    return box
end
