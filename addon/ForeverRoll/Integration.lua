local _, Addon = ...

-- FlareUI ships its own loot roll window (module "LootRolls", off by default in its settings). When that
-- module is running, two windows would offer the same roll. ForeverRoll asks once who is in charge and
-- remembers the answer in the options. With FlareUI in charge ForeverRoll shows no item cards and
-- leaves Blizzard's frames alone, but still writes history and party counters.
-- Detection reads one thing from outside: FlareUI creates the frame "FlareUI_LootRolls" only when that
-- module starts. The name is FlareUI's internal choice; if it changes the detection simply finds nothing
-- and the manual option (Settings) stays the way to hand rolls over.

local CreateFrame = CreateFrame

function Addon:IsFlareUILoaded()
    local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
    return isLoaded and isLoaded("FlareUI") and true or false
end

function Addon:IsFlareUILootRollsActive()
    return self:IsFlareUILoaded() and _G["FlareUI_LootRolls"] ~= nil
end

-- true while FlareUI owns the item roll windows
function Addon:ItemCardsSuppressed()
    return self:GetConfig().yieldRollsToFlareUI and true or false
end

local dialog

local function Answer(yield)
    local cfg = Addon:GetConfig()
    cfg.yieldRollsToFlareUI = yield
    cfg.flareUIAsked = true
    if dialog then dialog:Hide() end
    Addon:ApplyBlizzardRollFrameVisibility()
    if Addon.ConfigUI and Addon.ConfigUI.Refresh then Addon.ConfigUI:Refresh() end
    if Addon.RollStageUI and Addon.RollStageUI.RefreshCards then Addon.RollStageUI:RefreshCards() end
end

local function BuildDialog()
    local f = CreateFrame("Frame", "ForeverRollFlareUIDialog", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(380, 130)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 200)
    f:SetFrameStrata("DIALOG")
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 8, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        f:SetBackdropColor(0.06, 0.08, 0.12, 0.97)
    end
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOP", f, "TOP", 0, -16)
    f.text:SetWidth(348)
    f.text:SetJustifyH("CENTER")

    f.flareBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.flareBtn:SetSize(160, 24)
    f.flareBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 14)
    f.flareBtn:SetScript("OnClick", function() Answer(true) end)

    f.ownBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.ownBtn:SetSize(160, 24)
    f.ownBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -16, 14)
    f.ownBtn:SetScript("OnClick", function() Answer(false) end)
    return f
end

-- asks once, only while FlareUI's roll window is really running
function Addon:MaybeAskRollOwner()
    local cfg = self:GetConfig()
    if cfg.flareUIAsked or not self:IsFlareUILootRollsActive() then
        return false
    end
    dialog = dialog or BuildDialog()
    dialog.text:SetText(self:L("FLARE_ASK_TEXT"))
    dialog.flareBtn:SetText(self:L("FLARE_ASK_FLARE"))
    dialog.ownBtn:SetText(self:L("FLARE_ASK_OWN"))
    dialog:Show()
    return true
end

function Addon:GetRollOwnerName()
    return self:ItemCardsSuppressed() and "FlareUI" or "ForeverRoll"
end
