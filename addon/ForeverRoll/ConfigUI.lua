local _, Addon = ...

local tinsert, ipairs, pairs, tostring, type, tonumber, pcall = table.insert, ipairs, pairs, tostring, type, tonumber, pcall
local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local format = string.format

-- 6c: the options window. Categories on the left (what the player is looking for, not how the code is built), one
-- scrolling page on the right, a search box on top. Nothing in a page has a hand-written pixel position: every page
-- is a flow (Layout below) whose spacing comes from the font size, so a later option can never lie on top of another.
local ConfigUI = {
    frame = nil,
    titleText = nil,
    activeCat = 1,
    scrollY = 0,
    cats = {},          -- runtime record per category: { id, nameKey, aliases, extraKeys, nav, page, layout }
    nav = {},           -- the category buttons (left list)
    panels = {},        -- one page frame per category (children of the scroll child)
    headers = {},
    controls = {},
    actionButtons = {},
    notes = {},
    layouts = {},
    clearConfirmArmed = false,
    resetConfirmArmed = false,
    deleteConfirmArmed = false,
    catResetArmed = false,
}
Addon.ConfigUI = ConfigUI

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

local WINDOW_W, WINDOW_H = 800, 580
local NAV_W = 168
local CONTENT_X, CONTENT_Y = 200, -80
local CONTENT_W = 548
local VIEW_H = WINDOW_H - 80 - 18
local MAX_RESULTS = 14
ConfigUI.WINDOW_W, ConfigUI.WINDOW_H, ConfigUI.CONTENT_W, ConfigUI.VIEW_H = WINDOW_W, WINDOW_H, CONTENT_W, VIEW_H

local function HasText(key) return key ~= nil and Addon:L(key) ~= key end

local function AttachTooltip(widget, labelKey, tooltipKey)
    if not tooltipKey then return end
    widget:SetScript("OnEnter", function(self)
        if not HasText(tooltipKey) then return end
        if GameTooltip and GameTooltip.SetOwner then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(Addon:L(labelKey), 0.20, 0.84, 0.56)
            GameTooltip:AddLine(Addon:L(tooltipKey), 0.9, 0.92, 0.96, true)
            GameTooltip:Show()
        end
    end)
    widget:SetScript("OnLeave", function()
        if GameTooltip and GameTooltip.Hide then GameTooltip:Hide() end
    end)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- text helpers
-- ---------------------------------------------------------------------------------------------------------------------
local function CountChars(s)
    s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local n = 0
    for _ in s:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
    return n
end

local function FontSize()
    local fs = ConfigUI.measureFS
    local size
    if fs and fs.GetFont then
        local _, s = fs:GetFont()
        size = tonumber(s)
    end
    return size or 12
end

-- width of a font string; without a real measurement (no client text engine) a generous guess from the font size
local function TextWidth(fs, text)
    if fs and fs.GetStringWidth then
        local w = fs:GetStringWidth()
        if type(w) == "number" and w > 0 then return w end
    end
    return CountChars(text) * FontSize() * 0.6
end

local function Metrics()
    local size = FontSize()
    return {
        size = size,
        line = ceil(size * 1.25),
        row = max(24, ceil(size * 2)),
        gap = max(4, ceil(size * 0.4)),
        secTop = ceil(size * 1.4),
        colGap = max(8, ceil(size)),
    }
end

-- search: lower case, umlauts and ss/ae/oe/ue folded away, colour codes removed
local UPPER = { ["\195\132"] = "\195\164", ["\195\150"] = "\195\182", ["\195\156"] = "\195\188" }
local function Fold(s)
    s = tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    s = s:gsub("\195[\132\150\156]", function(c) return UPPER[c] end)
    s = s:lower()
    s = s:gsub("\195\164", "a"):gsub("\195\182", "o"):gsub("\195\188", "u"):gsub("\195\159", "ss")
    s = s:gsub("ae", "a"):gsub("oe", "o"):gsub("ue", "u")
    return s
end
ConfigUI.Fold = Fold

-- ---------------------------------------------------------------------------------------------------------------------
-- config paths, dependencies
-- ---------------------------------------------------------------------------------------------------------------------
-- "contextModes.RAID" -> the table holding the value and the field name (a plain key resolves to the config itself)
function ConfigUI.ResolvePath(cfg, key)
    local a, b = key:match("^(.-)%.(.+)$")
    if a then
        if type(cfg[a]) ~= "table" then cfg[a] = {} end
        return cfg[a], b
    end
    return cfg, key
end

-- an option that only matters while another one is on is greyed out (a leading "!" means: while it is off;
-- a function gets the config and answers whether the option matters)
local function DepOn(cfg, dep)
    if not dep then return true end
    if type(dep) == "function" then return dep(cfg) and true or false end
    local inverse = dep:sub(1, 1) == "!"
    local v = cfg[inverse and dep:sub(2) or dep] and true or false
    if inverse then return not v end
    return v
end

function ConfigUI.SetEnabled(widget, on)
    if not widget then return end
    widget.frDisabled = not on
    if on then
        if widget.Enable then widget:Enable() end
    else
        if widget.Disable then widget:Disable() end
    end
    if widget.SetAlpha then widget:SetAlpha(on and 1 or 0.45) end
end

local function DeepCopy(v)
    if type(v) ~= "table" then return v end
    local c = {}
    for k, x in pairs(v) do c[k] = DeepCopy(x) end
    return c
end

-- ---------------------------------------------------------------------------------------------------------------------
-- layout helper: a page is a list of items; Reflow() puts them in rows (two cells per row where they fit, one full
-- row otherwise) and measures the page. Widths and heights come from the font and the text, never from a constant.
-- ---------------------------------------------------------------------------------------------------------------------
local Layout = {}
Layout.__index = Layout

local function NewLayout(catIdx, page, width)
    local l = setmetatable({ cat = catIdx, page = page, width = width, items = {}, height = 0 }, Layout)
    tinsert(ConfigUI.layouts, l)
    return l
end

function Layout:Add(item)
    item.layout = self
    item.cat = self.cat
    tinsert(self.items, item)
    return item
end

function Layout:Reflow()
    local m = Metrics()
    local W = self.width
    local half = floor((W - m.colGap) / 2)
    local y, col, rowH, first = 0, 0, 0, true
    local function flush()
        if col > 0 then
            y = y + rowH + m.gap
            col, rowH = 0, 0
        end
    end
    for _, it in ipairs(self.items) do
        if it.kind == "BREAK" then
            flush()
        else
            local span, h = it.measure(m, half, W)
            if it.kind == "HEADER" then
                flush()
                if not first then y = y + m.secTop end
            elseif span == "full" then
                flush()
            end
            local x, w = 0, W
            if span == "half" then x, w = col * (half + m.colGap), half end
            it.x, it.y, it.w, it.h = x, y, w, h
            it.place(m, x, y, w, h)
            first = false
            if span == "half" then
                rowH = max(rowH, h)
                if col == 0 then
                    col = 1
                else
                    y = y + rowH + m.gap
                    col, rowH = 0, 0
                end
            else
                y = y + h + m.gap
            end
        end
    end
    flush()
    self.height = y + 8
    self.page:SetSize(W, max(1, self.height))
end

function Layout:Break() self:Add({ kind = "BREAK" }) end

function Layout:Header(key)
    local fs = self.page:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetJustifyH("LEFT")
    fs:SetText("|cff34d399" .. Addon:L(key) .. "|r")
    tinsert(ConfigUI.headers, { fs = fs, key = key, cat = self.cat })
    local page = self.page
    return self:Add({
        kind = "HEADER", fs = fs,
        measure = function(m) return "full", m.line + 4 end,
        place = function(m, x, y)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
        end,
    })
end

-- a short explanation inside a page (wraps, grey)
function Layout:Note(key, textFn)
    local fs = self.page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    fs:SetJustifyV("TOP")
    fs:SetTextColor(0.66, 0.72, 0.80, 1)
    fs:SetText(textFn and textFn() or Addon:L(key))
    local rec = { fs = fs, key = key, cat = self.cat, textFn = textFn }
    tinsert(ConfigUI.notes, rec)
    local page = self.page
    return self:Add({
        kind = "NOTE", fs = fs, noteKey = key,
        measure = function(m, half, W)
            fs:SetWidth(W)
            if fs.SetWordWrap then fs:SetWordWrap(true) end
            local h = fs.GetStringHeight and fs:GetStringHeight() or m.line
            if type(h) ~= "number" or h < m.line then h = m.line end
            return "full", ceil(h) + 2
        end,
        place = function(m, x, y, w)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
            fs:SetWidth(w)
        end,
    })
end

function Layout:Check(configKey, labelKey, o)
    o = o or {}
    local page = self.page
    local cb = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local lbl = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lbl:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    lbl:SetJustifyH("LEFT")
    lbl:SetText(Addon:L(labelKey))
    cb:SetScript("OnClick", function(btn)
        local cfg = Addon:GetConfig()
        if btn.frDisabled then btn:SetChecked(cfg[configKey] and true or false) return end
        cfg[configKey] = btn:GetChecked() and true or false
        ConfigUI:ApplyDependencies(cfg)
        if o.onChanged then o.onChanged(cfg[configKey]) end
    end)
    local ttKey = o.tt or (labelKey .. "_TT")
    AttachTooltip(cb, labelKey, ttKey)
    local ctrl = { kind = "CHECK", key = configKey, labelKey = labelKey, ttKey = ttKey, label = lbl, widget = cb, dep = o.dep, onChanged = o.onChanged, cat = self.cat }
    tinsert(ConfigUI.controls, ctrl)
    ctrl.item = self:Add({
        kind = "CHECK", ctrl = ctrl,
        measure = function(m, half, W)
            lbl:SetWidth(0) -- the natural width, not the one of a previous wrapped layout
            if lbl.SetWordWrap then lbl:SetWordWrap(false) end
            local need = 22 + 4 + TextWidth(lbl, lbl:GetText()) + 8
            if need <= half then
                lbl:SetWidth(0)
                if lbl.SetWordWrap then lbl:SetWordWrap(false) end
                ctrl.hitW = need - 8
                return "half", m.row
            elseif need <= W then
                lbl:SetWidth(0)
                if lbl.SetWordWrap then lbl:SetWordWrap(false) end
                ctrl.hitW = need - 8
                return "full", m.row
            end
            lbl:SetWidth(W - 30)
            if lbl.SetWordWrap then lbl:SetWordWrap(true) end
            ctrl.hitW = W - 4 -- the whole row: box and both lines of the text
            local h = lbl.GetStringHeight and lbl:GetStringHeight() or m.line
            return "full", max(m.row, ceil(tonumber(h) or m.line) + 8)
        end,
        place = function(m, x, y, w, h)
            cb:ClearAllPoints()
            cb:SetPoint("TOPLEFT", page, "TOPLEFT", x, -(y + floor((h - 22) / 2)))
            -- the button covers the box and its text: a click on the label used to do nothing at all
            cb:SetSize(ctrl.hitW or 22, 22)
        end,
    })
    return cb, ctrl
end

-- Cross-version custom Slider (works identically on 11503 and 16001)
function Layout:Slider(configKey, labelKey, minVal, maxVal, step, formatter, o)
    o = o or {}
    local page = self.page
    local title = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetJustifyH("LEFT")
    title:SetText(Addon:L(labelKey))
    local valTxt = page:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    valTxt:SetWidth(52)
    valTxt:SetJustifyH("RIGHT")

    local sl = CreateFrame("Slider", nil, page, BACKDROP_TPL)
    sl:SetSize(CONTENT_W, 14)
    sl:SetOrientation("HORIZONTAL")
    sl:SetMinMaxValues(minVal, maxVal)
    sl:SetValueStep(step)
    if sl.SetObeyStepOnDrag then sl:SetObeyStepOnDrag(true) end
    if sl.SetBackdrop then
        sl:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
        sl:SetBackdropColor(0.08, 0.11, 0.17, 0.95)
        sl:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.85)
    end
    local thumb = sl:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(12, 18)
    thumb:SetColorTexture(0.20, 0.84, 0.56, 0.95)
    sl:SetThumbTexture(thumb)
    sl:SetScript("OnValueChanged", function(_, value)
        -- SetValue fires this while the window refreshes: the step-snapped value must not be written back
        if ConfigUI.refreshing then return end
        local rounded = floor((value / step) + 0.5) * step
        local cfg = Addon:GetConfig()
        cfg[configKey] = rounded
        valTxt:SetText(formatter and formatter(rounded) or tostring(rounded))
        -- a slider can gate other options (retainDays -> keepEpicWins): without this they stay greyed out until the
        -- window is opened again
        ConfigUI:ApplyDependencies(cfg)
        if o.onChanged then o.onChanged(rounded) end
    end)
    local ttKey = o.tt or (labelKey .. "_TT")
    AttachTooltip(sl, labelKey, ttKey)
    local ctrl = { kind = "SLIDER", key = configKey, labelKey = labelKey, ttKey = ttKey, title = title, minVal = minVal, maxVal = maxVal, step = step, formatter = formatter, widget = sl, valueText = valTxt, dep = o.dep, onChanged = o.onChanged, cat = self.cat }
    tinsert(ConfigUI.controls, ctrl)
    ctrl.item = self:Add({
        kind = "SLIDER", ctrl = ctrl,
        measure = function(m, half, W)
            title:SetWidth(0)
            local need = TextWidth(title, title:GetText()) + 56
            local span = need <= half and "half" or "full"
            return span, m.line + 4 + 18
        end,
        place = function(m, x, y, w)
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
            title:SetWidth(w - 56)
            if title.SetWordWrap then title:SetWordWrap(false) end
            valTxt:ClearAllPoints()
            valTxt:SetPoint("TOPLEFT", page, "TOPLEFT", x + w - 52, -y)
            sl:SetWidth(w)
            sl:ClearAllPoints()
            sl:SetPoint("TOPLEFT", page, "TOPLEFT", x, -(y + m.line + 4))
        end,
    })
    return sl, ctrl
end

-- a button that steps through choices (two choices switch, three or more open a menu: D7); optional small button at its side
local CYCLE_W = 340
-- M9: a text field for the player's own words (the card texts and the die face). Committed on Enter or when the field
-- loses focus; an empty field means "use the shipped text", which the label shows in grey so the reset is obvious.
function Layout:Input(configKey, labelKey, o)
    o = o or {}
    local page = self.page
    local title = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetJustifyH("LEFT")
    local box = CreateFrame("EditBox", nil, page, "InputBoxTemplate")
    box:SetSize(CONTENT_W - 200, 20)
    box:SetAutoFocus(false)
    box:SetMaxLetters(o.maxLetters or 48)
    box:SetHeight(20)
    if box.SetFontObject then box:SetFontObject("ChatFontNormal") end

    local function Default()
        return o.defaultText and o.defaultText() or ""
    end
    local function PaintLabel()
        local def = Default()
        local hint = (def ~= "" and ("  |cff94a3b8(" .. def .. ")|r")) or ""
        title:SetText(Addon:L(labelKey) .. hint)
    end
    local function Commit()
        local cfg = Addon:GetConfig()
        local text = box:GetText() or ""
        if strtrim then text = strtrim(text) end
        cfg[configKey] = text
        if o.onChanged then o.onChanged(text) end
    end
    box:SetScript("OnEnterPressed", function(self)
        Commit()
        self:ClearFocus()
    end)
    box:SetScript("OnEditFocusLost", function(self)
        Commit()
    end)
    box:SetScript("OnEscapePressed", function(self)
        local cfg = Addon:GetConfig()
        self:SetText(cfg[configKey] or "")
        self:ClearFocus()
    end)
    PaintLabel()
    local ttKey = o.tt or (labelKey .. "_TT")
    AttachTooltip(box, labelKey, ttKey)
    AttachTooltip(title, labelKey, ttKey)
    local ctrl = { kind = "INPUT", key = configKey, labelKey = labelKey, ttKey = ttKey, title = title, widget = box,
        dep = o.dep, onChanged = o.onChanged, paintLabel = PaintLabel, cat = self.cat }
    tinsert(ConfigUI.controls, ctrl)
    ctrl.item = self:Add({
        kind = "INPUT", ctrl = ctrl,
        -- o.half: two fields per row (the pop-up words): the label sits above its own field, nothing overlaps
        measure = function(m, half, W)
            PaintLabel()
            if o.half and half >= 140 then
                box:SetHeight(18)
                return "half", m.line + 2 + 18 + 6
            end
            box:SetHeight(20)
            return "full", m.line + 4 + 20 + 4
        end,
        place = function(m, x, y, w, h)
            title:ClearAllPoints()
            title:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
            title:SetWidth(w)
            if title.SetWordWrap then title:SetWordWrap(false) end
            box:ClearAllPoints()
            box:SetPoint("TOPLEFT", page, "TOPLEFT", x, -(y + m.line + 2))
            box:SetWidth(w)
        end,
    })
    return box, ctrl
end

function Layout:Cycle(configKey, prefixKey, options, formatter, o)
    o = o or {}
    local page = self.page
    local btn = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    btn:SetSize(CYCLE_W, 24)
    local function Apply(value)
        local holder, field = ConfigUI.ResolvePath(Addon:GetConfig(), configKey)
        holder[field] = value
        ConfigUI:ApplyDependencies(Addon:GetConfig()) -- a choice can gate other options (as a slider can)
        ConfigUI:Refresh()
        if o.onChanged then o.onChanged(value) end
    end
    btn:SetScript("OnClick", function()
        if btn.frDisabled then return end
        local holder, field = ConfigUI.ResolvePath(Addon:GetConfig(), configKey)
        local cur = holder[field]
        local list = type(options) == "function" and options() or options
        if #list >= 3 and Addon.ChoiceMenu then
            local items = {}
            for _, v in ipairs(list) do
                items[#items + 1] = { label = formatter and formatter(v) or tostring(v), value = v, current = (v == cur) }
            end
            Addon.ChoiceMenu:Show(btn, items, function(item) Apply(item.value) end)
            return
        end
        local nextIdx = 1
        for i, v in ipairs(list) do
            if v == cur then
                nextIdx = (i % #list) + 1
                break
            end
        end
        Apply(list[nextIdx])
    end)
    local ttKey = o.tt or (prefixKey .. "_TT")
    AttachTooltip(btn, prefixKey, ttKey)
    local ctrl = { kind = "CYCLE", key = configKey, labelKey = prefixKey, prefixKey = prefixKey, ttKey = ttKey, formatter = formatter, options = options, widget = btn, dep = o.dep, onChanged = o.onChanged, noReset = o.noReset, cat = self.cat }
    tinsert(ConfigUI.controls, ctrl)
    local side
    if o.inline then
        side = self:MakeButton(o.inline)
        side.ctrl = ctrl
    end
    ctrl.item = self:Add({
        kind = "CYCLE", ctrl = ctrl,
        measure = function(m, half, W)
            if side then side.minW = side.minW or 72 end
            -- wide enough for the longest text the button can show (every choice, in the current language)
            local list = type(options) == "function" and options() or options
            local widest = 0
            for i, v in ipairs(list) do
                if i > 40 then break end
                local text = Addon:L(prefixKey) .. ": " .. (formatter and formatter(v) or tostring(v))
                widest = max(widest, TextWidth(nil, text) + 24)
            end
            ctrl.btnWidth = min(max(CYCLE_W, floor(widest)), W - (side and 84 or 0))
            return "full", m.row
        end,
        place = function(m, x, y, w, h)
            local cw = min(ctrl.btnWidth or CYCLE_W, w)
            btn:SetSize(cw, 24)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
            if side then
                local sw = max(side.minW, floor(TextWidth(nil, Addon:L(side.labelKey)) + 28))
                side.btn:SetSize(sw, 24)
                side.btn:ClearAllPoints()
                side.btn:SetPoint("TOPLEFT", page, "TOPLEFT", x + cw + 8, -y)
            end
        end,
    })
    if side then side.item = ctrl.item end
    return btn, ctrl
end

-- the plain action button (no layout item of its own): used by Buttons() and by Cycle's side button
function Layout:MakeButton(s)
    local btn = CreateFrame("Button", nil, self.page, "UIPanelButtonTemplate")
    btn:SetHeight(24)
    btn:SetText(Addon:L(s.labelKey))
    btn:SetScript("OnClick", function(b)
        if b.frDisabled then return end
        s.onClick(b)
    end)
    local ttKey = s.tt or (s.labelKey .. "_TT")
    AttachTooltip(btn, s.labelKey, ttKey)
    local ab = { btn = btn, labelKey = s.labelKey, ttKey = ttKey, dep = s.dep, cat = self.cat, confirmKey = s.confirmKey, minW = s.w or 90, armKey = s.armKey }
    tinsert(ConfigUI.actionButtons, ab)
    return ab
end

-- a row of buttons (wraps into more lines when they do not fit)
function Layout:Buttons(specs)
    local page = self.page
    local recs = {}
    for i, s in ipairs(specs) do recs[i] = self:MakeButton(s) end
    local item = self:Add({
        kind = "BUTTONS", recs = recs,
        measure = function(m, half, W)
            local x, line = 0, 1
            for _, ab in ipairs(recs) do
                local w = max(ab.minW, floor(TextWidth(nil, Addon:L(ab.labelKey)) + 28))
                if ab.confirmKey then w = max(w, floor(TextWidth(nil, Addon:L(ab.confirmKey)) + 28)) end
                w = min(w, W)
                if x > 0 and x + w > W then x, line = 0, line + 1 end
                ab.pw, ab.px, ab.line = w, x, line
                x = x + w + 6
            end
            return "full", line * m.row + (line - 1) * 4 - (m.row - 24)
        end,
        place = function(m, x, y)
            for _, ab in ipairs(recs) do
                ab.btn:SetSize(ab.pw, 24)
                ab.btn:ClearAllPoints()
                ab.btn:SetPoint("TOPLEFT", page, "TOPLEFT", x + ab.px, -(y + (ab.line - 1) * (m.row + 4)))
            end
        end,
    })
    for _, ab in ipairs(recs) do ab.item = item end
    return recs
end

-- E1/D7: profiles. The button opens a menu of all profiles; "New" copies the current settings under a free name,
-- "Delete" removes the current profile (two clicks) and sends the characters that used it back to Default.
local function FreeProfileName()
    local taken = {}
    for _, n in ipairs(Addon:ListProfiles()) do taken[n] = true end
    local i = 1
    while taken[Addon:L("PROFILE_NEW_NAME", i)] do i = i + 1 end
    return Addon:L("PROFILE_NEW_NAME", i)
end

function Layout:Profile()
    local page = self.page
    local btn = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    btn:SetSize(CYCLE_W, 24)
    btn:SetScript("OnClick", function()
        local cur, items = Addon:GetProfileName(), {}
        for _, n in ipairs(Addon:ListProfiles()) do
            items[#items + 1] = { label = n, value = n, current = (n == cur) }
        end
        Addon.ChoiceMenu:Show(btn, items, function(item) Addon:SetProfile(item.value) end)
    end)
    AttachTooltip(btn, "CFG_PROFILE", "CFG_PROFILE_TT")
    local ctrl = { kind = "PROFILE", labelKey = "CFG_PROFILE", ttKey = "CFG_PROFILE_TT", widget = btn, cat = self.cat }
    tinsert(ConfigUI.controls, ctrl)
    ctrl.item = self:Add({
        kind = "PROFILE", ctrl = ctrl,
        measure = function(m) return "full", m.row end,
        place = function(m, x, y, w)
            btn:SetSize(min(CYCLE_W, w), 24)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
        end,
    })
    local recs = self:Buttons({
        { labelKey = "BTN_PROFILE_NEW", w = 130, onClick = function()
            local name = FreeProfileName()
            if Addon:SetProfile(name, true) then Addon:Print(Addon:L("MSG_PROFILE_CREATED", name)) end
        end },
        { labelKey = "BTN_PROFILE_DELETE", w = 130, armKey = "deleteConfirmArmed", confirmKey = "BTN_PROFILE_DELETE_CONFIRM", onClick = function(b)
            if Addon:GetProfileName() == Addon.DEFAULT_PROFILE then return end
            if not ConfigUI.deleteConfirmArmed then
                ConfigUI.deleteConfirmArmed = true
                b:SetText("|cfff87171" .. Addon:L("BTN_PROFILE_DELETE_CONFIRM") .. "|r")
                ConfigUI:DisarmLater("deleteConfirmArmed", b, "BTN_PROFILE_DELETE")
                return
            end
            ConfigUI.deleteConfirmArmed = false
            b:SetText(Addon:L("BTN_PROFILE_DELETE"))
            local name = Addon:GetProfileName()
            if Addon:DeleteProfile(name) then Addon:Print(Addon:L("MSG_PROFILE_DELETED", name)) end
        end },
    })
    ctrl.newBtn, ctrl.deleteBtn = recs[1].btn, recs[2].btn
end

-- D7: a preview of the card in the current look. Plain frames inside the options panel: no roll, no history entry,
-- no counter, nothing on the roll stage, and it can never lie over a real roll.
function Layout:Preview()
    local page = self.page
    local pv = CreateFrame("Frame", nil, page, BACKDROP_TPL)
    pv:SetSize(240, 58)
    if pv.SetBackdrop then
        pv:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
    end
    pv.icon = pv:CreateTexture(nil, "ARTWORK")
    pv.icon:SetSize(32, 32)
    pv.icon:SetPoint("LEFT", 8, 0)
    pv.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
    pv.title = pv:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    pv.title:SetPoint("TOPLEFT", pv.icon, "TOPRIGHT", 8, 2)
    pv.title:SetPoint("RIGHT", -8, 0)
    pv.title:SetJustifyH("LEFT")
    pv.title:SetWordWrap(false)
    pv.line = pv:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pv.line:SetPoint("TOPLEFT", pv.title, "BOTTOMLEFT", 0, -4)
    pv.line:SetPoint("RIGHT", -8, 0)
    pv.line:SetJustifyH("LEFT")
    pv.line:SetWordWrap(false)
    ConfigUI.preview = pv
    self:Add({
        kind = "PREVIEW", frame = pv,
        measure = function() return "full", 58 end,
        place = function(m, x, y)
            pv:ClearAllPoints()
            pv:SetPoint("TOPLEFT", page, "TOPLEFT", x, -y)
        end,
    })
end

function ConfigUI:RefreshPreview()
    local pv = self.preview
    if not pv then return end
    local cfg = Addon:GetConfig()
    local theme = Addon:GetTheme()
    if pv.SetBackdropColor then
        pv:SetBackdropColor(theme.winBg[1], theme.winBg[2], theme.winBg[3], cfg.alpha or 0.95)
        pv:SetBackdropBorderColor(theme.winBorder[1], theme.winBorder[2], theme.winBorder[3], 0.95)
    end
    pv.title:SetText(Addon:L("CFG_PREVIEW_ITEM"))
    pv.title:SetTextColor(0.64, 0.21, 0.93, 1)
    pv.line:SetText("|cff" .. (theme.inkHex or theme.accentHex) .. Addon:L("CFG_PREVIEW_WIN", 87) .. "|r")
    if Addon.ApplyFont then
        Addon:ApplyFont(pv.title)
        Addon:ApplyFont(pv.line)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- state: refresh, dependencies, locale
-- ---------------------------------------------------------------------------------------------------------------------
function ConfigUI:Refresh()
    if not self.frame then return end
    local cfg = Addon:GetConfig()
    self.refreshing = true
    for _, ctrl in ipairs(self.controls) do
        if ctrl.kind == "CHECK" then
            ctrl.widget:SetChecked(cfg[ctrl.key] and true or false)
        elseif ctrl.kind == "CYCLE" then
            local holder, field = ConfigUI.ResolvePath(cfg, ctrl.key)
            local val = holder[field]
            local label = ctrl.formatter and ctrl.formatter(val) or tostring(val)
            ctrl.widget:SetText(Addon:L(ctrl.prefixKey) .. ": " .. label)
        elseif ctrl.kind == "PROFILE" then
            ctrl.widget:SetText(Addon:L("CFG_PROFILE") .. ": " .. Addon:GetProfileName())
            if ctrl.deleteBtn then
                ctrl.deleteDisabled = Addon:GetProfileName() == Addon.DEFAULT_PROFILE
                ConfigUI.SetEnabled(ctrl.deleteBtn, not ctrl.deleteDisabled)
            end
        elseif ctrl.kind == "SLIDER" then
            local val = cfg[ctrl.key] or ctrl.minVal
            ctrl.widget:SetValue(val)
            ctrl.valueText:SetText(ctrl.formatter and ctrl.formatter(val) or tostring(val))
        elseif ctrl.kind == "INPUT" then
            -- a field the player is typing in keeps its text: Refresh runs on every toggle of the window
            if not (ctrl.widget.HasFocus and ctrl.widget:HasFocus()) then
                ctrl.widget:SetText(tostring(cfg[ctrl.key] or ""))
            end
            if ctrl.paintLabel then ctrl.paintLabel() end
        end
    end
    self.refreshing = false
    for _, n in ipairs(self.notes) do
        if n.textFn then n.fs:SetText(n.textFn()) end -- Q1: the state of other loot addons can change any time
    end
    self:ApplyDependencies(cfg)
    self:RefreshPreview()
end

function ConfigUI:ApplyDependencies(cfg)
    for _, ctrl in ipairs(self.controls) do
        if ctrl.dep then
            local on = DepOn(cfg, ctrl.dep)
            ctrl.disabled = not on
            ConfigUI.SetEnabled(ctrl.widget, on)
            if ctrl.label and ctrl.label.SetAlpha then ctrl.label:SetAlpha(on and 1 or 0.45) end
            if ctrl.title and ctrl.title.SetAlpha then ctrl.title:SetAlpha(on and 1 or 0.45) end
            if ctrl.valueText and ctrl.valueText.SetAlpha then ctrl.valueText:SetAlpha(on and 1 or 0.45) end
        end
    end
    for _, ab in ipairs(self.actionButtons) do
        if ab.dep then
            ab.disabled = not DepOn(cfg, ab.dep)
            ConfigUI.SetEnabled(ab.btn, not ab.disabled)
        end
    end
end

function ConfigUI:ReflowAll()
    for _, l in ipairs(self.layouts) do l:Reflow() end
    self:FitContent()
end

function ConfigUI:RefreshLocale()
    if not self.frame then return end
    self.titleText:SetText("|cff34d399" .. Addon:L("ADDON_TITLE") .. "|r - " .. Addon:L("ADDON_SUBTITLE"))
    for _, h in ipairs(self.headers) do
        h.fs:SetText("|cff34d399" .. Addon:L(h.key) .. "|r")
    end
    for _, n in ipairs(self.notes) do n.fs:SetText(n.textFn and n.textFn() or Addon:L(n.key)) end
    for _, ctrl in ipairs(self.controls) do
        if ctrl.kind == "CHECK" and ctrl.label then
            ctrl.label:SetText(Addon:L(ctrl.labelKey))
        elseif ctrl.kind == "SLIDER" and ctrl.title then
            ctrl.title:SetText(Addon:L(ctrl.labelKey))
        elseif ctrl.kind == "INPUT" and ctrl.paintLabel then
            ctrl.paintLabel() -- the label carries the shipped text in grey
        end
    end
    for _, ab in ipairs(self.actionButtons) do
        ab.btn:SetText(Addon:L(ab.labelKey))
    end
    self.catResetArmed = false
    self.searchHint:SetText(Addon:L("CFG_SEARCH_HINT"))
    self.navHint:SetText(Addon:L("CFG_NAV_HINT"))
    self:Refresh()
    self:ReflowAll()
    self:UpdateNav()
    if self.showingResults then self:ShowResults(self.lastHits or {}) end
    self:UpdatePageHeader()
    self:RefreshBlizzardPanel()
end

-- two-click buttons fall back when the page changes, the window closes or a few seconds pass
function ConfigUI:DisarmAll()
    self.clearConfirmArmed, self.resetConfirmArmed, self.deleteConfirmArmed, self.catResetArmed = false, false, false, false
    for _, ab in ipairs(self.actionButtons) do
        if ab.armKey then ab.btn:SetText(Addon:L(ab.labelKey)) end
    end
    if self.catResetBtn then self.catResetBtn:SetText(Addon:L("BTN_CAT_RESET")) end
end

local armTokens = {} -- one per button, so arming a second one does not keep the first one armed
function ConfigUI:DisarmLater(flag, btn, labelKey)
    armTokens[flag] = (armTokens[flag] or 0) + 1
    local token = armTokens[flag]
    if C_Timer and C_Timer.After then
        C_Timer.After(5.0, function()
            if token == armTokens[flag] and ConfigUI[flag] then
                ConfigUI[flag] = false
                btn:SetText(Addon:L(labelKey))
            end
        end)
    end
end

-- ---------------------------------------------------------------------------------------------------------------------
-- categories, scrolling, navigation
-- ---------------------------------------------------------------------------------------------------------------------
function ConfigUI:CategoryName(idx)
    local c = self.cats[idx]
    return c and Addon:L(c.nameKey) or ""
end

function ConfigUI:UpdateNav()
    for i, c in ipairs(self.cats) do
        local btn = self.nav[i]
        if btn then
            local active = (i == self.activeCat) and not self.showingResults
            if active and btn.LockHighlight then btn:LockHighlight() elseif btn.UnlockHighlight then btn:UnlockHighlight() end
            btn.active = active
            local label = Addon:L(c.nameKey)
            btn:SetText(active and ("|cff34d399" .. label .. "|r") or label)
        end
    end
end

function ConfigUI:UpdatePageHeader()
    if not self.pageTitle then return end
    if self.showingResults then
        self.pageTitle:SetText(Addon:L("CFG_SEARCH_RESULTS", #(self.lastHits or {})))
        self.catResetBtn:Hide()
    else
        self.pageTitle:SetText(self:CategoryName(self.activeCat))
        self.catResetBtn:SetText(self.catResetArmed and ("|cfff87171" .. Addon:L("BTN_CAT_RESET_CONFIRM") .. "|r") or Addon:L("BTN_CAT_RESET"))
        local w = max(floor(TextWidth(nil, Addon:L("BTN_CAT_RESET")) + 28), floor(TextWidth(nil, Addon:L("BTN_CAT_RESET_CONFIRM")) + 28))
        self.catResetBtn:SetSize(min(w, 340), 24)
        self.catResetBtn:Show()
    end
end

function ConfigUI:ScrollRange()
    local h = self.content and self.content:GetHeight() or 0
    return max(0, h - VIEW_H)
end

function ConfigUI:SetScroll(y)
    y = max(0, min(tonumber(y) or 0, self:ScrollRange()))
    self.scrollY = y
    if self.scroll then self.scroll:SetVerticalScroll(y) end
end

-- the scroll child is as high as the page that is shown
function ConfigUI:FitContent()
    if not self.content then return end
    local h
    if self.showingResults then
        h = self.resultsHeight or VIEW_H
    else
        local l = self.cats[self.activeCat] and self.cats[self.activeCat].layout
        h = l and l.height or VIEW_H
    end
    self.content:SetSize(CONTENT_W, max(h, 1))
    self:SetScroll(self.scrollY)
end

function ConfigUI:SelectCategory(idx)
    if not self.frame then self:Initialize() end
    idx = tonumber(idx) or 1
    if idx < 1 then idx = 1 elseif idx > #self.cats then idx = #self.cats end
    self.activeCat = idx
    self.showingResults = false
    self:DisarmAll()
    Addon:DropFocus(self.frame) -- switching pages hides the old one: its text field must not keep the keyboard
    for i, panel in ipairs(self.panels) do
        if i == idx then panel:Show() else panel:Hide() end
    end
    self.resultsPage:Hide()
    self:UpdateNav()
    self:UpdatePageHeader()
    self.scrollY = 0
    self:FitContent()
    self:Refresh()
end

-- /fr config <name>: id, alias or the name in either language (case, umlauts and "ae/oe/ue" do not matter)
function ConfigUI:FindCategory(name)
    local q = Fold(name)
    if q == "" then return nil end
    for i, c in ipairs(self.cats) do
        local names = { c.id, Addon:LIn("enUS", c.nameKey), Addon:LIn("deDE", c.nameKey) }
        for _, a in ipairs(c.aliases or {}) do names[#names + 1] = a end
        for _, n in ipairs(names) do
            if Fold(n) == q then return i end
        end
    end
    if #q >= 3 then
        for i, c in ipairs(self.cats) do
            local names = { c.id, Addon:LIn("enUS", c.nameKey), Addon:LIn("deDE", c.nameKey) }
            for _, a in ipairs(c.aliases or {}) do names[#names + 1] = a end
            for _, n in ipairs(names) do
                if Fold(n):sub(1, #q) == q then return i end
            end
        end
    end
    return nil
end

function ConfigUI:CategoryIds()
    local ids = {}
    for _, c in ipairs(self.cats) do ids[#ids + 1] = c.id end
    return table.concat(ids, ", ")
end

function ConfigUI:Toggle()
    if not self.frame then self:Initialize() end
    if self.frame:IsShown() then
        self.frame:Hide()
    else
        self:Refresh()
        self.frame:Show()
    end
end

-- shows the window (never hides it); with a category name it opens that page
function ConfigUI:Open(name)
    if not self.frame then self:Initialize() end
    local found = true
    if name and name ~= "" then
        local idx = self:FindCategory(name)
        if idx then
            self:SelectCategory(idx)
        else
            found = false
            Addon:Print(Addon:L("CFG_CAT_UNKNOWN", name, self:CategoryIds()))
        end
    end
    self:Refresh()
    self.frame:Show()
    return found
end

-- ---------------------------------------------------------------------------------------------------------------------
-- category reset: only the fields of that page, two clicks
-- ---------------------------------------------------------------------------------------------------------------------
function ConfigUI:CategoryKeys(idx)
    local keys, seen = {}, {}
    for _, c in ipairs(self.controls) do
        if c.cat == idx and c.key and not seen[c.key] then
            seen[c.key] = true
            keys[#keys + 1] = c.key
        end
    end
    for _, k in ipairs(self.cats[idx] and self.cats[idx].extraKeys or {}) do
        if not seen[k] then seen[k] = true keys[#keys + 1] = k end
    end
    return keys
end

function ConfigUI:ResetCategory(idx)
    local cfg = Addon:GetConfig()
    local defaults = Addon.DEFAULT_CONFIG
    if type(defaults) ~= "table" then return false end
    local changed = {}
    for _, key in ipairs(self:CategoryKeys(idx)) do
        local holder, field = ConfigUI.ResolvePath(cfg, key)
        local dh, df = ConfigUI.ResolvePath(defaults, key)
        local new = DeepCopy(dh[df])
        if type(new) == "table" or holder[field] ~= new then changed[key] = true end
        holder[field] = new
    end
    Addon:ApplyConfigEverywhere()
    for _, c in ipairs(self.controls) do
        if c.cat == idx and c.key and changed[c.key] and c.onChanged and not c.noReset then
            local holder, field = ConfigUI.ResolvePath(cfg, c.key)
            c.onChanged(holder[field])
        end
    end
    self:Refresh()
    Addon:Print(Addon:L("MSG_CAT_RESET", self:CategoryName(idx)))
    return true
end

-- ---------------------------------------------------------------------------------------------------------------------
-- search
-- ---------------------------------------------------------------------------------------------------------------------
local function EntryText(labelKey, ttKey)
    local parts = {}
    for _, loc in ipairs({ "enUS", "deDE" }) do
        parts[#parts + 1] = Addon:LIn(loc, labelKey)
        if ttKey and Addon:LIn(loc, ttKey) ~= ttKey then parts[#parts + 1] = Addon:LIn(loc, ttKey) end
    end
    return Fold(table.concat(parts, " "))
end

-- every word of the query must occur in the label or the tooltip text (either language)
function ConfigUI:FindHits(query)
    local words = {}
    for w in Fold(query):gmatch("%S+") do words[#words + 1] = w end
    local hits = {}
    if #words == 0 then return hits end
    local function matches(hay)
        for _, w in ipairs(words) do
            if not hay:find(w, 1, true) then return false end
        end
        return true
    end
    for idx, c in ipairs(self.cats) do
        if matches(EntryText(c.nameKey)) then
            hits[#hits + 1] = { cat = idx, labelKey = c.nameKey, isCategory = true }
        end
        for _, ctrl in ipairs(self.controls) do
            if ctrl.cat == idx and ctrl.labelKey and matches(EntryText(ctrl.labelKey, ctrl.ttKey)) then
                hits[#hits + 1] = { cat = idx, labelKey = ctrl.labelKey, item = ctrl.item, ctrl = ctrl }
            end
        end
        for _, ab in ipairs(self.actionButtons) do
            if ab.cat == idx and not ab.hidden and matches(EntryText(ab.labelKey, ab.ttKey)) then
                hits[#hits + 1] = { cat = idx, labelKey = ab.labelKey, item = ab.item, button = ab }
            end
        end
    end
    return hits
end

function ConfigUI:Highlight(item)
    if not item or not item.layout then return end
    local page = item.layout.page
    local hl = self.hl
    if not hl then
        hl = CreateFrame("Frame", nil, self.content, BACKDROP_TPL)
        if hl.SetBackdrop then
            hl:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", tile = false, edgeSize = 1 })
            hl:SetBackdropColor(0.20, 0.84, 0.56, 0.16)
            hl:SetBackdropBorderColor(0.20, 0.84, 0.56, 0.9)
        end
        if hl.EnableMouse then hl:EnableMouse(false) end
        self.hl = hl
    end
    hl:SetParent(page)
    hl:ClearAllPoints()
    hl:SetPoint("TOPLEFT", page, "TOPLEFT", item.x - 4, -(item.y - 3))
    hl:SetSize(item.w + 8, item.h + 6)
    if hl.SetFrameLevel and page.GetFrameLevel then hl:SetFrameLevel((page:GetFrameLevel() or 1) + 8) end
    hl:Show()
    self.hlItem = item
    self.hlToken = (self.hlToken or 0) + 1
    local token = self.hlToken
    if C_Timer and C_Timer.After then
        C_Timer.After(2.5, function()
            if token == self.hlToken and self.hl then
                self.hl:Hide()
                self.hlItem = nil
            end
        end)
    end
end

function ConfigUI:GoToEntry(e)
    if not e then return end
    self:SelectCategory(e.cat)
    if e.item and e.item.y then
        self:SetScroll(e.item.y - 12)
        self:Highlight(e.item)
    end
end

function ConfigUI:ShowResults(hits)
    self.lastHits = hits
    self.showingResults = true
    for _, p in ipairs(self.panels) do p:Hide() end
    local page = self.resultsPage
    page:Show()
    local m = Metrics()
    local rowH = m.row + 4
    local shown = min(#hits, MAX_RESULTS)
    self.resultButtons = self.resultButtons or {}
    for i = 1, shown do
        local e = hits[i]
        local btn = self.resultButtons[i]
        if not btn then
            btn = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
            btn:SetScript("OnClick", function(b) ConfigUI:GoToEntry(b.entry) end)
            self.resultButtons[i] = btn
        end
        btn.entry = e
        btn:SetSize(CONTENT_W, 24)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -((i - 1) * rowH))
        local label = Addon:L(e.labelKey)
        if e.isCategory then
            btn:SetText(label)
        else
            btn:SetText(label .. "  |cff8a94a6(" .. self:CategoryName(e.cat) .. ")|r")
        end
        btn:Show()
    end
    for i = shown + 1, #(self.resultButtons or {}) do self.resultButtons[i]:Hide() end
    local y = shown * rowH
    if #hits == 0 then
        self.resultsNote:SetText(Addon:L("CFG_SEARCH_NONE"))
    elseif #hits > shown then
        self.resultsNote:SetText(Addon:L("CFG_SEARCH_MORE", #hits - shown))
    else
        self.resultsNote:SetText("")
    end
    self.resultsNote:ClearAllPoints()
    self.resultsNote:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -y)
    self.resultsNote:SetWidth(CONTENT_W)
    if self.resultsNote:GetText() ~= "" then y = y + m.line * 2 end
    self.resultsHeight = max(y, m.line * 2)
    page:SetSize(CONTENT_W, self.resultsHeight)
    self.scrollY = 0
    self:UpdateNav()
    self:UpdatePageHeader()
    self:FitContent()
end

-- called for every change of the search box (text) and by tests
function ConfigUI:Search(text)
    if not self.frame then self:Initialize() end
    text = tostring(text or "")
    self.searchText = text
    if Fold(text):gsub("%s", "") == "" then
        self.lastHits = {}
        self:SelectCategory(self.activeCat)
        return {}
    end
    local hits = self:FindHits(text)
    self.lastHits = hits
    if #hits == 1 then
        self:GoToEntry(hits[1])
    else
        self:ShowResults(hits)
    end
    return hits
end

function ConfigUI:SetSearchText(text)
    if not self.frame then self:Initialize() end
    self.settingSearch = true
    self.searchBox:SetText(text or "")
    self.settingSearch = false
    self.searchHint:SetShown(not text or text == "")
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the window
-- ---------------------------------------------------------------------------------------------------------------------
local POINTS = { CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, TOPLEFT = true, TOPRIGHT = true, BOTTOMLEFT = true, BOTTOMRIGHT = true }

function ConfigUI:SavePosition()
    local f = self.frame
    if not f or type(ForeverRollDB) ~= "table" then return end
    local point, _, relPoint, x, y = f:GetPoint(1)
    if POINTS[point] and tonumber(x) and tonumber(y) then
        ForeverRollDB.configWindow = { point = point, relPoint = POINTS[relPoint] and relPoint or point, x = floor(x * 10 + 0.5) / 10, y = floor(y * 10 + 0.5) / 10 }
    end
end

function ConfigUI:RestorePosition()
    local f = self.frame
    local p = type(ForeverRollDB) == "table" and ForeverRollDB.configWindow
    if f and type(p) == "table" and POINTS[p.point] and tonumber(p.x) and tonumber(p.y) then
        f:ClearAllPoints()
        f:SetPoint(p.point, UIParent, POINTS[p.relPoint] and p.relPoint or p.point, p.x, p.y)
    end
end

-- categories: what the player looks for. Every option of the old window lives in exactly one page.
local CATEGORY_DEFS = {
    { id = "general", nameKey = "CAT_GENERAL", aliases = { "allgemein", "start" } },
    { id = "cards", nameKey = "CAT_CARDS", aliases = { "karten", "wuerfe", "rolls", "wurfe" } },
    { id = "look", nameKey = "CAT_LOOK", aliases = { "aussehen", "appearance", "theme" } },
    { id = "custom", nameKey = "CAT_CUSTOM", aliases = { "texte", "texts", "wuerfel", "die", "einblendungen", "callouts" } },
    { id = "position", nameKey = "CAT_POSITION", aliases = { "pos", "stage", "buehne" } },
    { id = "group", nameKey = "CAT_GROUP", aliases = { "gruppe", "party" } },
    { id = "raid", nameKey = "CAT_RAID", aliases = { "deathroll", "raids", "tournament", "turnier" } },
    { id = "sounds", nameKey = "CAT_SOUNDS", aliases = { "toene", "ton", "sound", "audio" } },
    { id = "history", nameKey = "CAT_HISTORY", aliases = { "historie", "daten", "data", "profile", "profil" } },
    { id = "advanced", nameKey = "CAT_ADVANCED", aliases = { "erweitert" }, },
}

local function BuildPages(X)
    local P = {}

    P.general = function(L)
        L:Header("CS_OWNER")
        L:Check("yieldRollsToFlareUI", "CFG_YIELD_FLAREUI", { onChanged = function()
            Addon:GetConfig().flareUIAsked = true
            Addon:ApplyBlizzardRollFrameVisibility()
            -- handing the rolls over hides the cards that are on screen (giving them back shows them again)
            if Addon.RollStageUI and Addon.RollStageUI.RefreshCards then Addon.RollStageUI:RefreshCards() end
            -- whoever hands the rolls to FlareUI here must find the way back as well
            if Addon:GetConfig().yieldRollsToFlareUI then Addon:Print(Addon:L("FLARE_BACK_HINT")) end
        end })
        L:Check("replaceBlizzardRollFrames", "CFG_REPLACE_BLIZZ", { dep = "!yieldRollsToFlareUI", onChanged = function()
            Addon:ApplyBlizzardRollFrameVisibility()
            X.applyStage()
        end })
        L:Note("CFG_NOTE_OWNER")
        L:Note("CFG_LOOT_ADDONS", function() return Addon.LootAddons and Addon.LootAddons:Text() or "" end) -- Q1
        L:Header("CS_ADDON")
        L:Check("enabled", "CFG_ENABLED", { onChanged = function() Addon:ApplyBlizzardRollFrameVisibility() end })
        L:Check("minimapButtonEnabled", "CFG_MINIMAP_BTN", { onChanged = function()
            if Addon.RollStageUI then Addon.RollStageUI:UpdateMinimapButton() end
        end })
        L:Check("streamerMode", "CFG_STREAMER", { onChanged = function() -- Q6
            Addon.streamerNames = nil
            X.redrawCards()
            if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
        end })
        L:Header("CS_WHERE")
        for _, ctx in ipairs({ "WORLD", "DUNGEON", "RAID" }) do
            L:Cycle("contextModes." .. ctx, "CTX_" .. ctx, { "FULL", "COMPACT", "BLIZZARD", "OFF" }, function(v)
                return Addon:L("CTX_MODE_" .. tostring(v))
            end, { tt = "CFG_CONTEXT_TT", onChanged = function() Addon:ApplyBlizzardRollFrameVisibility() end })
        end
        L:Header("CS_LANG")
        L:Cycle("locale", "CFG_LOCALE", { "AUTO", "deDE", "enUS" }, function(v)
            if v == "deDE" then return Addon:L("LOCALE_DE")
            elseif v == "enUS" then return Addon:L("LOCALE_EN")
            end
            return Addon:L("LOCALE_AUTO")
        end, { onChanged = X.onLocale })
        L:Header("CS_QUICK")
        L:Buttons({
            { labelKey = "BTN_OPEN_HISTORY", w = 170, onClick = function() if Addon.HistoryUI then Addon.HistoryUI:Toggle() end end },
            { labelKey = "BTN_OPEN_ACH", w = 170, onClick = function() if Addon.AchievementsUI then Addon.AchievementsUI:Toggle() end end },
            { labelKey = "BTN_TOUR", w = 170, onClick = function() if Addon.Tour then Addon.Tour:Start() end end }, -- Q2
        })
    end

    P.cards = function(L)
        L:Header("CS_SHOW")
        L:Check("showItemRolls", "CFG_SHOW_ITEM_ROLLS", { onChanged = function() Addon:ApplyBlizzardRollFrameVisibility() end })
        L:Check("showCustomRolls", "CFG_SHOW_CUSTOM_ROLLS")
        L:Check("showDeathrolls", "CFG_SHOW_DEATHROLLS")
        L:Header("CS_BEHAVIOR")
        L:Check("hideInCombat", "CFG_HIDE_COMBAT", { onChanged = function()
            if Addon.RollStageUI then Addon.RollStageUI:UpdateCombatVisibility() end
        end })
        L:Cycle("minCardQuality", "CFG_CARD_QUALITY", { 0, 1, 2, 3, 4 }, function(v)
            return Addon:L("QUALITY_" .. tostring(v))
        end)
        L:Header("CS_BUTTONS")
        L:Cycle("showDisenchantButton", "CFG_DE_BUTTON", { "AUTO", "ALWAYS", "NEVER" }, function(v)
            return Addon:L("DEBTN_" .. tostring(v))
        end, { onChanged = X.applyStage })
        L:Check("showPassAllButton", "CFG_SHOW_PASS_ALL", { onChanged = function()
            if Addon.RollStageUI then Addon.RollStageUI:UpdatePassAllButton() end
        end })
        L:Header("CS_HINTS")
        L:Check("wishlistEnabled", "CFG_WISHLIST")
        L:Check("wishFromLevelingBiS", "CFG_WISH_FLB", { dep = "wishlistEnabled" })
        L:Check("showUpgradeHint", "CFG_UPGRADE_HINT")
        L:Check("passHints", "CFG_PASS_HINTS")
        L:Check("classHints", "CFG_CLASS_HINTS", { onChanged = X.redrawCards })
        L:Check("showItemPrice", "CFG_SHOW_PRICE", { onChanged = function()
            if Addon.PriceSource then Addon.PriceSource:Invalidate() end
            if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
        end })
        L:Header("CS_TIMES")
        local secs = function(v) return v == 0 and Addon:L("CFG_VALUE_OFF") or (tostring(v) .. "s") end
        L:Slider("autoHideSeconds", "CFG_AUTOHIDE_SEC", 0, 60, 2, secs)
        L:Slider("autoHideLost", "CFG_AUTOHIDE_LOST", 0, 60, 1, secs)
        L:Slider("autoHideAllPassed", "CFG_AUTOHIDE_PASSED", 0, 60, 1, secs)
        L:Slider("customRollWindow", "CFG_CUSTOM_WINDOW", 5, 60, 5, function(v) return tostring(v) .. "s" end, { dep = "showCustomRolls" })
        L:Header("CS_KEYS")
        L:Note("CFG_NOTE_KEYS")
    end

    P.look = function(L)
        L:Header("CS_PRESETS") -- M6
        local presets = {}
        for _, id in ipairs(Addon.LOOK_PRESET_ORDER) do
            presets[#presets + 1] = { labelKey = "PRESET_" .. id, tt = "PRESET_" .. id .. "_TT", w = 120, onClick = function()
                Addon:ApplyLookPreset(id)
            end }
        end
        L:Buttons(presets)
        L:Header("CS_THEME")
        L:Cycle("theme", "CFG_THEME", { "MIDNIGHT", "CLASSIC_GOLD", "ARCANE", "EMERALD", "LIGHT", "MINIMAL", "CLASS", "CUSTOM" }, function(v)
            return Addon:L("THEME_" .. tostring(v))
        end, { onChanged = X.applyStage })
        L:Buttons({
            { labelKey = "BTN_PICK_ACCENT", w = 220, onClick = function()
                if not Addon:PickAccent() then Addon:Print(Addon:L("MSG_NO_PICKER")) end
            end },
        })
        L:Check("showClassColors", "CFG_CLASS_COLORS", { onChanged = X.applyStage })
        L:Check("colorblind", "CFG_COLORBLIND", { onChanged = function() Addon:ApplyColorMode() end })
        L:Header("CS_DICE")
        L:Cycle("diceSkin", "CFG_DICE_SKIN", Addon.Look.DICE_SKINS, function(v)
            return Addon:L("DICESKIN_" .. Addon.Look.Norm(Addon.Look.DICE_SKINS, v, "CLASSIC"))
        end, { onChanged = X.applyLook })
        L:Cycle("rollAnimation", "CFG_ROLL_ANIM", Addon.Look.ROLL_ANIMS, function(v)
            return Addon:L("ROLLANIM_" .. Addon.Look.Norm(Addon.Look.ROLL_ANIMS, v, "SPIN"))
        end, { dep = "!reducedMotion", onChanged = X.applyLook })
        L:Cycle("winAnimation", "CFG_WIN_ANIM", Addon.Look.WIN_ANIMS, function(v)
            return Addon:L("WINANIM_" .. Addon.Look.Norm(Addon.Look.WIN_ANIMS, v, "GLOW"))
        end, { dep = "!reducedMotion", onChanged = X.applyLook })
        L:Check("winEffectOthers", "CFG_WIN_OTHERS")
        L:Check("showDieSpin", "CFG_DIE_SPIN", { dep = "!reducedMotion" })
        L:Check("showGlowEffects", "CFG_GLOW")
        L:Check("rollCallouts", "CFG_CALLOUTS", { dep = "!reducedMotion" })
        L:Slider("animDuration", "CFG_ANIM_DUR", 0.20, 2.50, 0.05, function(v) return format("%.2fs", v) end, { dep = "!reducedMotion" })

        L:Check("reducedMotion", "CFG_REDUCED_MOTION", { onChanged = function()
            if Addon.RollStageUI then Addon.RollStageUI:ApplyMotionSetting() end
        end })
        L:Header("SEC_FONT")
        L:Slider("fontScale", "CFG_FONT_SCALE", 80, 140, 10, function(v) return tostring(v) .. "%" end, { onChanged = function()
            if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
        end })
        L:Cycle("fontFace", "CFG_FONT_FACE", function() return Addon:ListFontFaces() end, function(v)
            return v == "DEFAULT" and Addon:L("FONT_DEFAULT") or tostring(v)
        end, { onChanged = function()
            if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end
        end })
        L:Header("CS_CARDLOOK")
        L:Cycle("cardBorder", "CFG_BORDER", Addon.Look.BORDERS, function(v)
            return Addon:L("BORDER_" .. Addon.Look.Norm(Addon.Look.BORDERS, v, "TOOLTIP"))
        end, { onChanged = X.applyLook })
        L:Cycle("cardTexture", "CFG_CARD_TEXTURE", function() return Addon:ListCardTextures() end, function(v)
            return (v == nil or v == "DEFAULT") and Addon:L("TEXTURE_DEFAULT") or tostring(v)
        end, { onChanged = X.applyStage }) -- M6
        L:Slider("scale", "CFG_SCALE", 0.70, 1.50, 0.05, function(v) return format("%.2fx", v) end, { onChanged = X.applyStage })
        L:Slider("alpha", "CFG_ALPHA", 0.40, 1.00, 0.05, function(v) return format("%d%%", floor(v * 100 + 0.5)) end, { onChanged = X.applyStage })
        L:Slider("cardWidth", "CFG_CARD_WIDTH", 280, 480, 10, function(v) return tostring(v) .. "px" end, { onChanged = X.applyStage })
        L:Slider("maxVisibleCards", "CFG_MAX_CARDS", 1, 8, 1, function(v) return tostring(v) end, { onChanged = X.applyStage })
        L:Check("compactMode", "CFG_COMPACT", { onChanged = X.applyStage })
        L:Check("showParticipantList", "CFG_PARTICIPANTS", { onChanged = X.applyStage })
        L:Header("CS_PREVIEW")
        L:Preview()
        L:Buttons({
            { labelKey = "BTN_LOOK_PREVIEW", w = 220, onClick = function()
                if Addon.RollStageUI then Addon.RollStageUI:ShowLookPreview() end
            end },
        })
    end

    -- M9: everything the player types or picks for the card and the die, on its own page so "Look" stays short
    P.custom = function(L)
        local function applyTexts()
            if Addon.RollStageUI and Addon.RollStageUI.RefreshTexts then Addon.RollStageUI:RefreshTexts() end
        end
        L:Note("CFG_NOTE_OWN_TEXTS")

        L:Header("SEC_DIE")
        L:Input("dieIdleText", "CFG_DIE_IDLE", { defaultText = function() return "d100" end, maxLetters = 12,
            onChanged = X.applyLook })
        L:Cycle("dieTexture", "CFG_DIE_TEXTURE", function() return Addon:ListCardTextures() end, function(v)
            return v == "DEFAULT" and Addon:L("CFG_DIE_TEXTURE_DEFAULT") or tostring(v)
        end, { onChanged = X.applyLook })
        L:Cycle("dieInk", "CFG_DIE_INK", function() return { "SKIN", "WHITE", "DARK", "GOLD", "GREEN", "RED", "BLUE" } end, function(v)
            return Addon:L("DIEINK_" .. tostring(v))
        end, { onChanged = X.applyLook })
        L:Slider("dieScale", "CFG_DIE_SCALE", 80, 130, 5, function(v) return tostring(v) .. "%" end, { onChanged = X.applyLook })

        L:Header("SEC_STATUS")
        L:Input("cardTextPending", "CFG_TEXT_PENDING", { defaultText = function() return Addon:L("ROLL_PENDING") end,
            onChanged = applyTexts })
        L:Input("cardTextWon", "CFG_TEXT_WON", { defaultText = function() return Addon:L("ROLL_WON_BY", "%s", "%s") end,
            onChanged = applyTexts })
        L:Input("cardTextAllPassed", "CFG_TEXT_ALLPASSED", { defaultText = function() return Addon:L("ROLL_ALL_PASSED") end,
            onChanged = applyTexts })
        L:Input("cardTextTimer", "CFG_TEXT_TIMER", { defaultText = function() return Addon:L("ROLL_SECONDS_LEFT", 12) end,
            maxLetters = 16, onChanged = applyTexts })

        -- the pop-up words: two per row, so nine fields do not make a column as long as the page
        L:Header("SEC_CALLOUTS")
        L:Note("CFG_NOTE_CALLOUTS")
        local function Callout(key, labelKey, defaultLocKey)
            L:Input(key, labelKey, { half = true, maxLetters = 14, defaultText = function() return Addon:L(defaultLocKey) end,
                onChanged = applyTexts })
        end
        Callout("calloutRare", "CFG_CALLOUT_RARE", "CALLOUT_RARE")
        Callout("calloutEpic", "CFG_CALLOUT_EPIC", "CALLOUT_EPIC")
        Callout("calloutLegendary", "CFG_CALLOUT_LEGENDARY", "CALLOUT_LEGENDARY")
        Callout("calloutHundred", "CFG_CALLOUT_HUNDRED", "CALLOUT_100")
        Callout("calloutClose", "CFG_CALLOUT_CLOSE", "CALLOUT_CLOSE")
        Callout("calloutTie", "CFG_CALLOUT_TIE", "CALLOUT_TIE")
        Callout("calloutOuch", "CFG_CALLOUT_OUCH", "CALLOUT_OUCH")
        Callout("calloutBoom", "CFG_CALLOUT_BOOM", "CALLOUT_BOOM")
        Callout("calloutWish", "CFG_CALLOUT_WISH", "CALLOUT_WISH")
    end

    P.position = function(L)
        L:Header("CS_STAGEPOS")
        L:Check("stageLocked", "CFG_STAGE_LOCKED", { onChanged = X.applyStage })
        L:Check("splitStage", "CFG_SPLIT_STAGE", { onChanged = X.applyStage })
        L:Cycle("queueStyle", "CFG_QUEUE_STYLE", { "BADGE", "MINI" }, function(v)
            return Addon:L("QUEUE_" .. tostring(v))
        end, { onChanged = X.applyStage })
        L:Cycle("growDirection", "CFG_GROW_DIR", { "DOWN", "UP" }, function(v)
            return Addon:L("GROW_" .. tostring(v))
        end, { onChanged = X.applyStage })
        L:Buttons({
            { labelKey = "BTN_MOVE_STAGE", w = 220, onClick = function() if Addon.RollStageUI then Addon.RollStageUI:SetMoveMode(true) end end },
            { labelKey = "BTN_RESET_POS", w = 220, onClick = function()
                Addon:GetConfig().stagePoint = nil
                Addon:GetConfig().feedPoint = nil
                Addon:GetConfig().actionPoint = nil
                X.applyStage()
                Addon:Print(Addon:L("STAGE_POS_RESET"))
            end },
        })
        L:Buttons({
            { labelKey = "BTN_NUDGE_LEFT", w = 90, onClick = function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(-10, 0) end end },
            { labelKey = "BTN_NUDGE_RIGHT", w = 90, onClick = function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(10, 0) end end },
            { labelKey = "BTN_NUDGE_UP", w = 90, onClick = function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(0, 10) end end },
            { labelKey = "BTN_NUDGE_DOWN", w = 90, onClick = function() if Addon.RollStageUI then Addon.RollStageUI:NudgePosition(0, -10) end end },
        })
        L:Header("SEC_TESTS")
        L:Buttons({
            { labelKey = "BTN_TEST_ITEM", w = 165, onClick = function() if Addon.RollEngine then Addon.RollEngine:SimulateItemRoll() end end },
            { labelKey = "BTN_TEST_CUSTOM", w = 165, onClick = function() if Addon.RollEngine then Addon.RollEngine:SimulateCustomRoll() end end },
            { labelKey = "BTN_TEST_DEATHROLL", w = 165, onClick = function() if Addon.RollEngine then Addon.RollEngine:SimulateDeathroll() end end },
        })
    end

    P.group = function(L)
        L:Header("SEC_PARTY_COUNTERS")
        L:Check("showPartyCounters", "CFG_SHOW_PARTY_COUNTERS", { onChanged = X.refreshParty })
        L:Check("showOwnBalance", "CFG_SHOW_OWN_BALANCE", { onChanged = X.refreshParty })
        L:Cycle("badgeStyle", "CFG_BADGE_STYLE", { "WINS_ROLLS_SHORT", "WINS_ROLLS", "WINS", "PERCENT" }, function(v)
            return Addon:L("BADGE_" .. tostring(v))
        end, { onChanged = X.refreshParty })
        L:Cycle("partyCounterSide", "CFG_PARTY_SIDE", { "RIGHT", "LEFT" }, function(v)
            return Addon:L("SIDE_" .. tostring(v))
        end, { dep = "showPartyCounters", onChanged = X.refreshParty })
        L:Slider("partyCounterOffsetX", "CFG_PARTY_OFFSET_X", -120, 120, 2, function(v) return tostring(v) .. "px" end, { dep = "showPartyCounters", onChanged = X.refreshParty })
        L:Slider("partyCounterOffsetY", "CFG_PARTY_OFFSET_Y", -60, 60, 2, function(v) return tostring(v) .. "px" end, { dep = "showPartyCounters", onChanged = X.refreshParty })
        L:Buttons({
            { labelKey = "BTN_RESET_PARTY", w = 230, onClick = function()
                if Addon.PartyTracker then Addon.PartyTracker:ResetSession(true) end
            end },
        })
        L:Header("CS_TOOLTIPS")
        L:Check("raidTooltip", "CFG_RAID_TOOLTIP")
        L:Check("partyTooltip", "CFG_PARTY_TOOLTIP")
        L:Check("playerTooltips", "CFG_PLAYER_TOOLTIPS", { dep = "showParticipantList", onChanged = X.redrawCards })
        L:Header("CS_GROUPINFO")
        L:Check("showRivalLine", "CFG_SHOW_RIVAL_LINE")
        L:Check("groupJoinHint", "CFG_JOIN_HINT")
    end

    P.raid = function(L)
        L:Header("CS_DEATHROLL")
        L:Slider("deathrollTimeoutSec", "CFG_DEATHROLL_TIMEOUT", 30, 300, 15, function(v) return tostring(v) .. "s" end, { dep = "showDeathrolls" })
        L:Slider("deathrollMinMax", "CFG_DEATHROLL_MIN", 20, 1000, 10, function(v) return tostring(v) end, { dep = "showDeathrolls" })
        L:Buttons({
            { labelKey = "BTN_OPEN_TOURNAMENT", w = 220, onClick = function() if Addon.Tournament then Addon.Tournament:Slash("") end end },
        })
        L:Header("CS_RAID")
        L:Note("CFG_NOTE_RAID")
        L:Check("masterLootHelp", "CFG_MASTERLOOT")
        L:Header("CS_SR")
        L:Check("softResShow", "CFG_SR_SHOW", { onChanged = X.redrawCards })
        L:Buttons({
            { labelKey = "BTN_SR_OPEN", w = 220, onClick = function() if Addon.SoftResUI then Addon.SoftResUI:Show("IMPORT") end end },
        })
        L:Header("CS_ACH")
        L:Check("showAchievements", "CFG_SHOW_ACH", { onChanged = function()
            if Addon.Achievements then Addon.Achievements:OnOptionChanged() end
        end })
    end

    P.sounds = function(L)
        L:Header("SEC_SOUNDS")
        L:Check("soundEnabled", "CFG_SOUND_ENABLED")
        L:Check("soundOnWin", "CFG_SOUND_WIN", { dep = "soundEnabled" })
        L:Check("soundOnCrit100", "CFG_SOUND_CRIT100", { dep = "soundEnabled" })
        L:Check("soundOnFail1", "CFG_SOUND_FAIL1", { dep = "soundEnabled" })
        L:Check("soundOwnOnly", "CFG_SOUND_OWN_ONLY", { dep = "soundEnabled" })
        L:Check("soundNewRoll", "CFG_SOUND_NEWROLL", { dep = "soundEnabled" })
        L:Check("soundWarn", "CFG_SOUND_WARN", { dep = "soundEnabled" })
        L:Cycle("soundChannel", "CFG_SOUND_CHANNEL", { "SFX", "Master" }, function(v)
            return Addon:L("CHANNEL_" .. tostring(v))
        end, { dep = "soundEnabled" })
        L:Header("SEC_SOUND_CHOICE")
        for _, kind in ipairs({ "NEWROLL", "EPICDROP", "WARN", "ROLL", "WIN", "CRIT100", "FAIL1", "WISH" }) do
            L:Cycle("soundChoices." .. kind, "SND_" .. kind, function() return Addon:ListSoundChoices() end, function(v)
                if type(v) == "string" and v:sub(1, 4) == "LSM:" then return v:sub(5) end -- M6: LibSharedMedia
                return Addon:L("SNDCHOICE_" .. tostring(v))
            end, { tt = "CFG_SOUND_CHOICE_TT", dep = "soundEnabled", noReset = true, onChanged = function() Addon:TestSound(kind) end,
                inline = { labelKey = "BTN_TEST_SOUND", w = 72, dep = "soundEnabled", onClick = function() Addon:TestSound(kind) end } })
        end
        L:Header("CS_ATTENTION")
        L:Check("flashTaskbar", "CFG_FLASH_TASKBAR")
        L:Check("speakWins", "CFG_SPEAK_WINS") -- Q9
    end

    P.history = function(L)
        L:Header("CS_KEEP")
        L:Slider("maxRuns", "CFG_MAX_RUNS", 25, 500, 25, function(v) return tostring(v) end)
        L:Slider("maxCustomRolls", "CFG_MAX_CUSTOM", 50, 1000, 50, function(v) return tostring(v) end)
        L:Slider("retainDays", "CFG_RETAIN_DAYS", 0, 365, 15, function(v)
            return v == 0 and Addon:L("CFG_VALUE_OFF") or Addon:L("CFG_DAYS", v)
        end)
        L:Check("keepEpicWins", "CFG_KEEP_EPIC", { dep = function(cfg) return (tonumber(cfg.retainDays) or 0) > 0 end })
        L:Check("showRecap", "CFG_SHOW_RECAP")
        local recs = L:Buttons({
            { labelKey = "BTN_PRUNE_NOW", w = 195, onClick = function()
                if Addon.History then Addon.History:PruneHistory() end
                Addon:Print(Addon:L("MSG_HISTORY_PRUNED"))
            end },
            { labelKey = "BTN_CLEAR_HISTORY", w = 195, armKey = "clearConfirmArmed", confirmKey = "BTN_CLEAR_CONFIRM", onClick = function(btn)
                if not ConfigUI.clearConfirmArmed then
                    ConfigUI.clearConfirmArmed = true
                    btn:SetText("|cfff87171" .. Addon:L("BTN_CLEAR_CONFIRM") .. "|r")
                    ConfigUI:DisarmLater("clearConfirmArmed", btn, "BTN_CLEAR_HISTORY")
                    return
                end
                ConfigUI.clearConfirmArmed = false
                btn:SetText(Addon:L("BTN_CLEAR_HISTORY"))
                if Addon.History then Addon.History:ClearHistory() end
                Addon:Print(Addon:L("MSG_HISTORY_CLEARED"))
            end },
        })
        ConfigUI.clearBtn = recs[2].btn
        L:Header("CS_EXPORT")
        L:Buttons({
            { labelKey = "BTN_EXPORT", w = 220, onClick = function() if Addon.Export then Addon.Export:Show() end end },
            { labelKey = "BTN_SHARE", w = 220, onClick = function() if Addon.Share then Addon.Share:Show() end end }, -- Q8
        })
        L:Header("SEC_PROFILE")
        L:Profile()
        L:Header("CS_RESET")
        -- D7: resetting all settings takes two clicks, like clearing the history
        local r = L:Buttons({
            { labelKey = "BTN_RESET_DEFAULTS", w = 220, armKey = "resetConfirmArmed", confirmKey = "BTN_RESET_CONFIRM", onClick = function(btn)
                if not ConfigUI.resetConfirmArmed then
                    ConfigUI.resetConfirmArmed = true
                    btn:SetText("|cfff87171" .. Addon:L("BTN_RESET_CONFIRM") .. "|r")
                    ConfigUI:DisarmLater("resetConfirmArmed", btn, "BTN_RESET_DEFAULTS")
                    return
                end
                ConfigUI.resetConfirmArmed = false
                btn:SetText(Addon:L("BTN_RESET_DEFAULTS"))
                Addon:ResetConfigToDefaults()
            end },
        })
        ConfigUI.resetBtn = r[1].btn
    end

    P.advanced = function(L)
        L:Note("CFG_NOTE_ADVANCED")
        L:Header("CS_CAPTURE")
        L:Check("trackDirectLoot", "CFG_TRACK_DIRECT_LOOT")
        L:Cycle("minDirectLootQuality", "CFG_MIN_QUALITY", { 0, 1, 2, 3, 4 }, function(v)
            return Addon:L("QUALITY_" .. tostring(v))
        end, { dep = "trackDirectLoot" })
        L:Check("logOpenWorld", "CFG_LOG_OPEN_WORLD")
        L:Header("CS_CONFIRM")
        L:Check("autoConfirmBoP", "CFG_AUTOCONFIRM_BOP")
    end

    return P
end

function ConfigUI:Initialize()
    if self.frame then return end

    local f = CreateFrame("Frame", "ForeverRollConfigFrame", UIParent, BACKDROP_TPL)
    f:SetSize(WINDOW_W, WINDOW_H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetMovable(true)
    f:EnableMouse(true)
    if f.SetClampedToScreen then f:SetClampedToScreen(true) end
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(frame)
        frame:StopMovingOrSizing()
        ConfigUI:SavePosition()
    end)
    f:SetScript("OnHide", function()
        Addon:DropFocus(f) -- a text field that keeps the keyboard would swallow every key after the window is gone
        ConfigUI:DisarmAll()
        if ConfigUI.hl then ConfigUI.hl:Hide() end
        if Addon.ChoiceMenu then Addon.ChoiceMenu.Close() end
    end)
    Addon:RegisterFocusWindow(f)
    f:Hide()

    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0.05, 0.07, 0.11, 0.96)
        f:SetBackdropBorderColor(0.24, 0.34, 0.48, 0.95)
    end
    if UISpecialFrames then tinsert(UISpecialFrames, "ForeverRollConfigFrame") end
    self.frame = f
    self:RestorePosition()

    -- hidden font string: its font size gives every spacing of the pages
    self.measureFS = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.measureFS:Hide()

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -14)
    title:SetText("|cff34d399" .. Addon:L("ADDON_TITLE") .. "|r - " .. Addon:L("ADDON_SUBTITLE"))
    self.titleText = title

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -6, -6)

    -- search box (left, above the categories)
    local sb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    sb:SetSize(NAV_W - 14, 22)
    sb:SetPoint("TOPLEFT", 22, -44)
    sb:SetAutoFocus(false)
    if sb.SetMaxLetters then sb:SetMaxLetters(40) end
    sb:SetScript("OnTextChanged", function(box)
        if ConfigUI.settingSearch then return end
        local text = box:GetText() or ""
        ConfigUI.searchHint:SetShown(text == "")
        ConfigUI:Search(text)
    end)
    sb:SetScript("OnEnterPressed", function(box)
        local hits = ConfigUI.lastHits
        if hits and #hits > 1 then ConfigUI:GoToEntry(hits[1]) end
        box:ClearFocus()
    end)
    sb:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
    self.searchBox = sb
    self.searchHint = sb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    self.searchHint:SetPoint("LEFT", sb, "LEFT", 6, 0)
    self.searchHint:SetText(Addon:L("CFG_SEARCH_HINT"))

    self.navHint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    self.navHint:SetPoint("BOTTOMLEFT", 20, 18)
    self.navHint:SetWidth(NAV_W - 8)
    self.navHint:SetJustifyH("LEFT")
    self.navHint:SetText(Addon:L("CFG_NAV_HINT"))

    -- page header: category name and "restore defaults" of that page
    self.pageTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    self.pageTitle:SetPoint("TOPLEFT", CONTENT_X, -46)
    local rb = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    rb:SetSize(220, 24)
    rb:SetPoint("TOPRIGHT", -44, -44)
    rb:SetText(Addon:L("BTN_CAT_RESET"))
    rb:SetScript("OnClick", function(b)
        if ConfigUI.showingResults then return end
        if not ConfigUI.catResetArmed then
            ConfigUI.catResetArmed = true
            b:SetText("|cfff87171" .. Addon:L("BTN_CAT_RESET_CONFIRM") .. "|r")
            ConfigUI:DisarmLater("catResetArmed", b, "BTN_CAT_RESET")
            return
        end
        ConfigUI.catResetArmed = false
        b:SetText(Addon:L("BTN_CAT_RESET"))
        ConfigUI:ResetCategory(ConfigUI.activeCat)
    end)
    AttachTooltip(rb, "BTN_CAT_RESET", "BTN_CAT_RESET_TT")
    self.catResetBtn = rb

    -- the scrolling area: one scroll frame, one scroll child, one page frame per category
    local sf = CreateFrame("ScrollFrame", "ForeverRollConfigScroll", f, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", CONTENT_X, CONTENT_Y)
    sf:SetSize(CONTENT_W, VIEW_H)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(CONTENT_W, VIEW_H)
    sf:SetScrollChild(content)
    sf:EnableMouseWheel(true)
    sf:SetScript("OnMouseWheel", function(_, delta)
        ConfigUI:SetScroll((ConfigUI.scrollY or 0) - delta * 48)
    end)
    sf:HookScript("OnVerticalScroll", function(_, offset)
        if tonumber(offset) then ConfigUI.scrollY = offset end
    end)
    self.scroll, self.content = sf, content

    local results = CreateFrame("Frame", nil, content)
    results:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
    results:SetSize(CONTENT_W, VIEW_H)
    results:Hide()
    self.resultsPage = results
    self.resultsNote = results:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    self.resultsNote:SetJustifyH("LEFT")

    local X = {
        applyStage = function() if Addon.RollStageUI then Addon.RollStageUI:ApplyLayout() end end,
        -- 6b: skin, animations and border: what is running ends, the dice and cards take the new look at once
        applyLook = function() if Addon.RollStageUI then Addon.RollStageUI:ApplyLook() end end,
        refreshParty = function() if Addon.PartyTracker then Addon.PartyTracker:RefreshAll() end end,
        redrawCards = function() if Addon.RollStageUI then Addon.RollStageUI:RefreshLocale() end end,
        onLocale = function()
            ConfigUI:RefreshLocale()
            if Addon.HistoryUI and Addon.HistoryUI.RefreshLocale then Addon.HistoryUI:RefreshLocale() end
            if Addon.RollStageUI and Addon.RollStageUI.RefreshLocale then Addon.RollStageUI:RefreshLocale() end
            if Addon.PartyTracker and Addon.PartyTracker.RefreshLocale then Addon.PartyTracker:RefreshLocale() end
            if Addon.SoftResUI and Addon.SoftResUI.RefreshLocale then Addon.SoftResUI:RefreshLocale() end
            if Addon.TournamentUI and Addon.TournamentUI.RefreshLocale then Addon.TournamentUI:RefreshLocale() end
            if Addon.AchievementsUI and Addon.AchievementsUI.RefreshLocale then Addon.AchievementsUI:RefreshLocale() end
        end,
    }
    self.onLocaleChanged = X.onLocale
    local builders = BuildPages(X)
    for i, def in ipairs(CATEGORY_DEFS) do
        local cat = { id = def.id, nameKey = def.nameKey, aliases = def.aliases, extraKeys = def.extraKeys }
        if def.id == "look" then cat.extraKeys = { "customAccent" } end -- the accent colour belongs to the "Pick colour" button
        self.cats[i] = cat

        local btn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        btn:SetSize(NAV_W, 26)
        btn:SetPoint("TOPLEFT", 16, -76 - (i - 1) * 28)
        btn:SetText(Addon:L(def.nameKey))
        btn:SetScript("OnClick", function()
            if ConfigUI.searchBox and (ConfigUI.searchBox:GetText() or "") ~= "" then ConfigUI:SetSearchText("") end
            ConfigUI:SelectCategory(i)
        end)
        self.nav[i] = btn
        cat.nav = btn

        local page = CreateFrame("Frame", nil, content)
        page:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
        page:SetSize(CONTENT_W, VIEW_H)
        page:Hide()
        self.panels[i] = page
        cat.page = page
        cat.layout = NewLayout(i, page, CONTENT_W)
        builders[def.id](cat.layout)
    end
    -- the clear/reset buttons were created inside the pages: they carry an armKey, the first click only arms them
    self:ReflowAll()
    self:SelectCategory(1)
end

-- ---------------------------------------------------------------------------------------------------------------------
-- Blizzard settings: an entry "ForeverRoll" with one button that opens this window (no second copy of the options)
-- ---------------------------------------------------------------------------------------------------------------------
function ConfigUI:RefreshBlizzardPanel()
    local p = self.blizzPanel
    if not p then return end
    p.title:SetText("|cff34d399" .. Addon:L("ADDON_TITLE") .. "|r")
    p.desc:SetText(Addon:L("BLIZZ_DESC"))
    p.button:SetText(Addon:L("BLIZZ_OPEN"))
    p.button:SetSize(max(180, floor(TextWidth(nil, Addon:L("BLIZZ_OPEN")) + 40)), 26)
end

function ConfigUI:OpenFromBlizzard()
    -- the settings window is Blizzard's: never touched while in combat (it could be protected then); ours is plain
    if not (InCombatLockdown and InCombatLockdown()) and SettingsPanel and SettingsPanel.IsShown and SettingsPanel:IsShown() and HideUIPanel then
        pcall(HideUIPanel, SettingsPanel)
    end
    self:Open()
end

function ConfigUI:RegisterBlizzardCategory()
    if self.blizzCategory then return true end
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return false end
    if InCombatLockdown and InCombatLockdown() then
        self.blizzPending = true -- registered after the fight
        return false
    end
    local p = self.blizzPanel
    if not p then
        p = CreateFrame("Frame", nil, UIParent)
        p.name = "ForeverRoll"
        p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        p.title:SetPoint("TOPLEFT", 16, -16)
        p.desc = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        p.desc:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -12)
        p.desc:SetWidth(520)
        p.desc:SetJustifyH("LEFT")
        p.button = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
        p.button:SetPoint("TOPLEFT", p.desc, "BOTTOMLEFT", 0, -16)
        p.button:SetScript("OnClick", function() ConfigUI:OpenFromBlizzard() end)
        p:SetScript("OnShow", function() ConfigUI:RefreshBlizzardPanel() end)
        self.blizzPanel = p
    end
    self:RefreshBlizzardPanel()
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, p, "ForeverRoll")
    if not ok or not category then return false end
    pcall(Settings.RegisterAddOnCategory, category)
    self.blizzCategory = category
    self.blizzPending = false
    return true
end

do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_LOADED")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:RegisterEvent("PLAYER_REGEN_ENABLED")
    ev:SetScript("OnEvent", function(_, event, name)
        if event == "ADDON_LOADED" then
            if name == (Addon.name or "ForeverRoll") then ConfigUI:RegisterBlizzardCategory() end
        elseif event == "PLAYER_LOGIN" or (event == "PLAYER_REGEN_ENABLED" and ConfigUI.blizzPending) then
            ConfigUI:RegisterBlizzardCategory()
        end
    end)
end
