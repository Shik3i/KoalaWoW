-- Minimal WoW client mock for the ForeverRoll behavior tests (runs inside fengari, Lua 5.3).
-- wow-env.mjs injects before this file: FOREVER (bool), LOCALE, BLIZZ_LAST (bool) and the GlobalStrings.
-- The Blizzard roll frames follow LootFrame.lua (Era 1.15.9) and GroupLootFrame.lua (Forever 1.60.1).
local unpack = table.unpack or unpack
math.atan2 = math.atan2 or function(y, x) return math.atan(y, x) end

-- clock: time() is whole seconds, GetTime() fractional, both driven by CLOCK
CLOCK = 0
BASE_TIME = 1000000
time = function() return BASE_TIME + math.floor(CLOCK) end
GetTime = function() return 5000 + CLOCK end
date = os.date
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
TIMERS = {}
C_Timer = { After = function(d, f) TIMERS[#TIMERS + 1] = { due = CLOCK + d, f = f } end }
function Advance(s)
  local target = CLOCK + s
  while true do
    local bi, b
    for i, t in ipairs(TIMERS) do
      if t.due <= target and (not b or t.due < b.due) then bi, b = i, t end
    end
    if not b then break end
    table.remove(TIMERS, bi)
    CLOCK = math.max(CLOCK, b.due)
    b.f()
  end
  CLOCK = target
end

ALL = {}   -- every frame made through CreateFrame
EV = {}    -- event -> frames
HOVER = {} -- frame -> true while the "mouse" is over it

local M = {}
-- fonts: remembered per font string; a path containing "BAD" is refused like a missing file
function M:SetFont(p, s, f) self._font = { p, s, f } return not (type(p) == "string" and p:find("BAD")) end
function M:GetFont() local t = self._font or { "Fonts\\FRIZQT__.TTF", 12, "" } return t[1], t[2], t[3] end
-- text width: a generous guess (characters, UTF-8 aware, times font size times 0.6), colour escapes are not counted
function M:GetStringWidth()
  local t = tostring(self._t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  local n = 0
  for _ in t:gmatch("[%z\1-\127\194-\244][\128-\191]*") do n = n + 1 end
  local size = (self._font and self._font[2]) or 12
  return n * size * 0.6
end
function M:Show() if not self._shown then self._shown = true if self._s.OnShow then self._s.OnShow(self) end end end
function M:Hide() local w = self._shown self._shown = false if w and self._s.OnHide then self._s.OnHide(self) end end
function M:IsShown() return self._shown end
function M:IsVisible() local f = self while f do if not f._shown then return false end f = f._parent end return true end
function M:SetText(t) self._t = t end
function M:GetText() return self._t end
function M:SetScript(k, f) self._s[k] = f end
function M:GetScript(k) return self._s[k] end
function M:HookScript(k, f) local o = self._s[k] self._s[k] = function(...) if o then o(...) end f(...) end end
function M:RegisterEvent(e)
  -- the client rejects every event that is not in its own list (res_*/Resources/Events.lua)
  if not KNOWN_EVENTS[e] then error("Frame:RegisterEvent(): Attempt to register unknown event \"" .. e .. "\"") end
  EV[e] = EV[e] or {}
  for _, f in ipairs(EV[e]) do if f == self then return end end
  table.insert(EV[e], self)
end
function M:UnregisterEvent(e) for i, f in ipairs(EV[e] or {}) do if f == self then table.remove(EV[e], i) return end end end
function M:GetParent() return self._parent end
-- the last border colour (r, g, b, a) so that tests can read what a card or button was given
function M:SetBackdropBorderColor(r, g, b, a) self._bc = { r, g, b, a } end
-- what the addon gave to colours, textures and fonts (read by the look tests; no pixels are drawn)
function M:SetBackdropColor(r, g, b, a) self._bg = { r, g, b, a } end
function M:SetTextColor(r, g, b, a) self._tc = { r, g, b, a } end
function M:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a } end
function M:SetDesaturated(b) self._desat = b and true or false end
function M:SetBlendMode(m) self._blend = m end
function M:SetColorTexture(r, g, b, a) self._ct = { r, g, b, a } end
function M:SetTexture(p) self._tex = p end
function M:SetBackdrop(t) self._backdrop = t end
function M:SetEnabled(b) self._en = b end
function M:IsEnabled() return self._en ~= false end
function M:Enable() self._en = true end
function M:Disable() self._en = false end
function M:Click() if self._en ~= false and self._s.OnClick then self._s.OnClick(self) end end
function M:SetSize(w, h) self._w = w self._h = h end
function M:SetWidth(w) self._w = w end
function M:SetHeight(h) self._h = h end
function M:GetWidth() return self._w or 200 end
function M:GetHeight() return self._h or 20 end
function M:SetScale(v) self._scale = v end
function M:GetScale() return self._scale or 1 end
function M:GetEffectiveScale() local p = self._parent return (self._scale or 1) * (p and p:GetEffectiveScale() or 1) end
function M:GetStringHeight() return math.max(1, math.ceil(#(self._t or "") / 60)) * 12 end
function M:IsMouseOver() return HOVER[self] or false end
function M:SetPoint(p, rel, relPoint, x, y)
  if type(rel) == "number" then x, y, rel, relPoint = rel, relPoint, nil, nil end
  self._pts = self._pts or {}
  self._pts[#self._pts + 1] = { p, rel or self._parent, relPoint or p, x or 0, y or 0 }
end
function M:ClearAllPoints() self._pts = {} end
function M:GetPoint(i) local t = (self._pts or {})[i or 1] if not t then return "CENTER", nil, "CENTER", 0, 0 end return t[1], t[2], t[3], t[4], t[5] end
function M:SetMinMaxValues(a, b) self._min, self._max = a, b end
function M:SetValueStep(s) self._step = s end
function M:SetValue(v)
  if self._min then
    if self._step and self._step > 0 then v = self._min + math.floor((v - self._min) / self._step + 0.5) * self._step end
    v = math.max(self._min, math.min(self._max, v))
  end
  if self._v ~= v then
    self._v = v
    if self._s.OnValueChanged then self._s.OnValueChanged(self, v) end
  end
end
function M:GetValue() return self._v end
function M:GetFrameStrata() return "MEDIUM" end
function M:GetFrameLevel() return 1 end
function M:SetChecked(b) self._c = b end
function M:GetChecked() return self._c end
function M:Play() self._playing = true end
function M:Stop() self._playing = false end
function M:IsPlaying() return self._playing or false end
function M:SetAlpha(a) self._a = a end
function M:GetAlpha() return self._a or 1 end
function M:EnableMouse(b) self._m = b end
function M:IsMouseEnabled() return self._m or false end
function M:GetChildren() return unpack(self._children or self._kids or {}) end
function M:GetParent() return self._parent end

-- Keyboard focus, as the client hands it out: one widget at a time. A hidden text field that still holds it swallows every
-- key, so the addon has to give it back when its window goes away or a fight starts.
function M:SetFocus()
    if _G.__focused and _G.__focused ~= self and _G.__focused.ClearFocus then _G.__focused:ClearFocus() end
    self._focus = true
    _G.__focused = self
end
function M:HasFocus() return self._focus == true end
function M:ClearFocus()
    self._focus = false
    if _G.__focused == self then _G.__focused = nil end
end

-- AnimationGroups: only the timing is simulated (a group ends after its longest order, then OnFinished runs).
-- Nothing is interpolated, so what an animation looks like is not checked here.
local AG = {}
AG.__index = AG
function AG:CreateAnimation(kind)
  local a = { _kind = kind, _dur = 0, _order = 1 }
  function a:SetDuration(d) self._dur = d end
  function a:SetOrder(o) self._order = o end
  setmetatable(a, { __index = function(t, k) if type(k) == "string" and k:find("^Set") then return function() end end end })
  self._anims[#self._anims + 1] = a
  return a
end
function AG:SetScript(k, f) self._s[k] = f end
function AG:SetLooping() end
function AG:IsPlaying() return self._playing or false end
function AG:Play()
  local per = {}
  for _, a in ipairs(self._anims) do per[a._order] = math.max(per[a._order] or 0, a._dur) end
  local total = 0
  for _, d in pairs(per) do total = total + d end
  self._playing = true
  self._token = (self._token or 0) + 1
  local token = self._token
  PLAYED[#PLAYED + 1] = self
  C_Timer.After(total, function()
    if self._playing and self._token == token then
      self._playing = false
      -- an animation on a hidden frame is stopped and never reports its end
      if self._s.OnFinished and (not self._owner or self._owner:IsVisible()) then self._s.OnFinished(self) end
    end
  end)
end
function AG:Stop() self._playing = false end
PLAYED = {}
CREATED = { n = 0 } -- every frame, texture, font string and animation group that was made (the "no new objects" tests count them)
function M:CreateAnimationGroup()
  CREATED.n = CREATED.n + 1
  return setmetatable({ _anims = {}, _s = {}, _playing = false, _owner = self }, AG)
end

IS_SHIFT, IS_ALT, IS_CTRL = false, false, false
IsShiftKeyDown = function() return IS_SHIFT end
IsAltKeyDown = function() return IS_ALT end
IsControlKeyDown = function() return IS_CTRL end
FLASHES = 0
FlashClientIcon = function() FLASHES = FLASHES + 1 end
CHATBOX = nil   -- text the player's chat edit box would hold (never sent)
CHATBOX_OPEN = false
ChatFrameUtil = {
  InsertLink = function(t) if CHATBOX_OPEN then CHATBOX = (CHATBOX or "") .. t return true end return false end,
  OpenChat = function(t) CHATBOX_OPEN = true CHATBOX = t end,
}
COMPARED = 0
-- the color picker of both clients: SetupColorPickerAndShow(info) calls swatchFunc at once, GetColorRGB reads the pick
PICKER_OPEN = nil
ColorPickerFrame = {
  SetupColorPickerAndShow = function(self, info)
    PICKER_OPEN = info
    self.rgb = { info.r, info.g, info.b }
    if info.swatchFunc then info.swatchFunc() end
  end,
  GetColorRGB = function(self) return self.rgb[1], self.rgb[2], self.rgb[3] end,
}
-- what the player drags to in the picker / cancels
function PickColor(r, g, b) ColorPickerFrame.rgb = { r, g, b } PICKER_OPEN.swatchFunc() end
function CancelPicker() PICKER_OPEN.cancelFunc() end
-- the tooltip remembers what it was given (TIP_LINES) so that tests can read it
TIP_LINES, TIP_SHOWN = {}, false
-- the item a tooltip shows: TIP_LINK (from a link), TIP_ROLL (from a loot roll); TIP_LINK_EMPTY: a link gives no lines
GameTooltip = { SetOwner = function() TIP_LINES = {} TIP_SHOWN = false TIP_LINK = nil TIP_ROLL = nil end, SetText = function(_, t) TIP_LINES[#TIP_LINES + 1] = t end,
  AddLine = function(_, t) TIP_LINES[#TIP_LINES + 1] = t end, Show = function() TIP_SHOWN = true end, Hide = function() TIP_SHOWN = false end,
  SetLootRollItem = function(_, r) TIP_ROLL = r end, SetHyperlink = function(_, l) TIP_LINK = l end,
  NumLines = function() return #TIP_LINES + ((TIP_LINK and not TIP_LINK_EMPTY) and 1 or 0) + (TIP_ROLL and 1 or 0) end }
GameTooltip_ShowCompareItem = function() COMPARED = COMPARED + 1 end
CLICKED_LINKS = {}
HandleModifiedItemClick = function(l) CLICKED_LINKS[#CLICKED_LINKS + 1] = l return false end
CURSOR = { 0, 0 }
GetCursorPosition = function() return CURSOR[1], CURSOR[2] end

local function new(parent)
  local o = { _shown = true, _s = {}, _parent = parent }
  return setmetatable(o, { __index = function(_, k)
    if M[k] then return M[k] end
    if type(k) == "string" and k:find("^Create") then return function(self) CREATED.n = CREATED.n + 1 return new(self) end end
    if type(k) == "string" and k:find("^[A-Z]") and not k:find("^SetScale[FT]") then return function() end end
  end })
end
UIParent = new()
UIParent._w, UIParent._h = 1920, 1080
Minimap = new()
CreateFrame = function(_, name, parent)
  CREATED.n = CREATED.n + 1
  local f = new(parent or UIParent)
  if parent then
    parent._children = rawget(parent, "_children") or {}
    parent._children[#parent._children + 1] = f
  end
  if name then _G[name] = f end
  ALL[#ALL + 1] = f
  return f
end
function Fire(e, ...)
  if not KNOWN_EVENTS[e] then error("Fire(): '" .. tostring(e) .. "' is not an event of this client", 2) end
  local l = {}
  for i, f in ipairs(EV[e] or {}) do l[i] = f end
  for _, f in ipairs(l) do local h = f._s.OnEvent if h then h(f, e, ...) end end
end
-- run OnUpdate handlers of visible frames
function Tick(dt)
  local l = {}
  for i, f in ipairs(ALL) do l[i] = f end
  for _, f in ipairs(l) do local h = f._s.OnUpdate if h and f:IsVisible() then h(f, dt) end end
end
-- advance timers and OnUpdate together
function Pass(sec, step)
  step = step or 0.1
  for _ = 1, math.floor(sec / step + 0.5) do Advance(step) Tick(step) end
end
-- y of the top edge of a frame, resolved from its first anchor (y grows upwards, UIParent top = 0)
local function vcomp(pt) if pt:find("TOP") then return 1 elseif pt:find("BOTTOM") then return 0 end return 0.5 end
function AbsTop(f)
  local t = (f._pts or {})[1]
  if not t then return 0 end
  local rel = t[2]
  local relY = 0
  if rel and rel ~= UIParent then relY = AbsTop(rel) - (1 - vcomp(t[3])) * rel:GetHeight() end
  return relY + t[5] + (1 - vcomp(t[1])) * f:GetHeight()
end

-- screen rectangle in pixels (origin bottom-left) resolved from the first anchor
local function hfrac(pt) if pt:find("LEFT") then return 0 elseif pt:find("RIGHT") then return 1 end return 0.5 end
function ScreenRect(f)
  if f == UIParent then return 0, 0, UIParent._w, UIParent._h end
  local es = f:GetEffectiveScale()
  local w, h = f:GetWidth() * es, f:GetHeight() * es
  local t = (f._pts or {})[1]
  if not t then return 0, 0, w, h end
  local rl, rb, rw, rh = ScreenRect(t[2] or UIParent)
  local px = rl + hfrac(t[3]) * rw + t[4] * es
  local py = rb + vcomp(t[3]) * rh + t[5] * es
  return px - hfrac(t[1]) * w, py - vcomp(t[1]) * h, w, h
end
function M:GetLeft() local l, _, _, _ = ScreenRect(self) return l / self:GetEffectiveScale() end
function M:GetBottom() local _, b = ScreenRect(self) return b / self:GetEffectiveScale() end
function M:GetRight() local l, _, w = ScreenRect(self) return (l + w) / self:GetEffectiveScale() end
function M:GetTop() local _, b, _, h = ScreenRect(self) return (b + h) / self:GetEffectiveScale() end

UISpecialFrames = {}
-- the Settings API of both clients (Blizzard_Settings_Shared/Blizzard_Settings.lua): canvas category + add-on registration
SETTINGS = { canvas = {}, registered = {}, opened = {} }
Settings = {
  RegisterCanvasLayoutCategory = function(frame, name)
    local c = { frame = frame, name = name, id = #SETTINGS.canvas + 1 }
    function c:GetID() return self.id end
    function c:GetName() return self.name end
    SETTINGS.canvas[#SETTINGS.canvas + 1] = c
    return c
  end,
  RegisterAddOnCategory = function(c) SETTINGS.registered[#SETTINGS.registered + 1] = c end,
  OpenToCategory = function(id) SETTINGS.opened[#SETTINGS.opened + 1] = id end,
}
SettingsPanel = new()
SettingsPanel._shown = false
HIDDEN_PANELS = {}
HideUIPanel = function(f) HIDDEN_PANELS[#HIDDEN_PANELS + 1] = f f:Hide() end
SlashCmdList = {}
PRINTS = {}
DEFAULT_CHAT_FRAME = new()
DEFAULT_CHAT_FRAME.AddMessage = function(_, m) PRINTS[#PRINTS + 1] = m end
RAID_CLASS_COLORS = {
  DRUID = { r = 1, g = 0.49, b = 0.04 }, MAGE = { r = 0.25, g = 0.78, b = 0.92 }, WARRIOR = { r = 0.78, g = 0.61, b = 0.43 },
  PRIEST = { r = 1, g = 1, b = 1 }, SHAMAN = { r = 0, g = 0.44, b = 0.87 }, ROGUE = { r = 1, g = 0.96, b = 0.41 },
  PALADIN = { r = 0.96, g = 0.55, b = 0.73 }, WARLOCK = { r = 0.53, g = 0.53, b = 0.93 }, HUNTER = { r = 0.67, g = 0.83, b = 0.45 },
}

-- world state the tests change
PARTY = {}            -- party1 = "Mira Wald"
PARTYCLASS = {}       -- party1 = "MAGE"
RAID = false
GROUP = 0
INST = { false, "none", "World", 0 }
COMBAT = false
PNAME = "Koala Bär"
GetLocale = function() return LOCALE end
-- Forever: first name and surname are two return values; Era: name and realm (nil on the own realm)
Constants = FOREVER and { CharacterNameSeparatorConsts = { CHARACTERNAME_SURNAME_SEPARATOR = " ", CHARACTERNAME_REALMNAME_SEPARATOR = "-" } } or {}
UnitName = function(u)
  local full = u == "player" and PNAME or PARTY[u]
  if not full then return nil end
  if FOREVER then
    local sep = Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR
    local first, rest = full:match("^(.-)[ %-](.+)$")
    if first then return first, rest end
    return full, nil
  end
  return full, nil
end
UnitClass = function(u)
  local cf = u == "player" and "DRUID" or PARTYCLASS[u] or "WARRIOR"
  return cf:sub(1, 1) .. cf:sub(2):lower(), cf
end
UnitExists = function(u) return u == "player" or PARTY[u] ~= nil end
GetNumGroupMembers = function() return GROUP end
IsInGroup = function() return GROUP > 0 end
IsInRaid = function() return RAID end
IsInInstance = function() return INST[1], INST[2] end
GetInstanceInfo = function() return INST[3], INST[2], 1, "Normal", 5, 0, false, INST[4] end
InCombatLockdown = function() return COMBAT end
GetBuildInfo = function() return FOREVER and "1.60.1" or "1.15.9", "12345", "Dec 1 2026", FOREVER and 16001 or 11509 end
LOADED_ADDONS = {}
C_AddOns = { IsAddOnLoaded = function(n) return LOADED_ADDONS[n] or false end }

-- like the client: a secret value may be passed on, but comparing, calculating or concatenating it is an error
local function SecretError() error("attempt to use a secret value, while execution tainted by 'ForeverRoll'", 2) end
SECRET = setmetatable({}, {
  __tostring = function() return "<secret>" end,
  __lt = SecretError, __le = SecretError, __add = SecretError, __sub = SecretError, __mul = SecretError,
  __div = SecretError, __mod = SecretError, __pow = SecretError, __unm = SecretError, __idiv = SecretError,
  __concat = SecretError, __len = SecretError,
})
canaccessvalue = function(v) return v ~= SECRET end

SOUNDS = {}
SOUND_CH = {}
PlaySound = function(id, channel) SOUNDS[#SOUNDS + 1] = id SOUND_CH[#SOUNDS] = channel end
-- keys verified in Blizzard_SharedXML/{Vanilla,Mainline}/SoundKitConstants.lua of both clients
SOUNDKIT = {
  UI_EPICLOOT_TOAST = 31578, ACHIEVEMENT_MENU_OPEN = 13832, RAID_WARNING = 8959,
  IG_MAINMENU_OPTION_CHECKBOX_ON = 856, IG_QUEST_LOG_ABANDON_QUEST = 846,
  IG_QUEST_LIST_OPEN = 875, ALARM_CLOCK_WARNING_2 = 18871, UI_BNET_TOAST = 18019, READY_CHECK = 8960, IG_QUEST_LIST_COMPLETE = 878,
  LOOT_WINDOW_COIN_SOUND = 120, UI_RAID_BOSS_DEFEATED = 50111, UI_LEGENDARY_LOOT_TOAST = 63971,
}

-- items and item APIs. ITEMINFO[id] = { name, quality, texture } for "cached" items.
ITEMS = {}
ITEMINFO = {}
-- Forever colours item links by the name of the quality (|cnIQ3:), Era with the hex value
local QUALITY_OF_HEX = { ff9d9d9d = 0, ffffffff = 1, ff1eff00 = 2, ff0070dd = 3, ffa335ee = 4, ffff8000 = 5 }
function Link(id, n, color)
  color = color or "ff0070dd"
  local named = FOREVER and QUALITY_OF_HEX[color]
  return "|c" .. (named and ("nIQ" .. named .. ":") or color) .. "|Hitem:" .. id .. "::::::::60:::::::|h[" .. n .. "]|h|r"
end
local function itemInfo(l)
  local id = tonumber(tostring(l):match("item:(%d+)"))
  local i = id and ITEMINFO[id]
  if not i then return nil end
  -- asked by an ID or "item:ID" the client answers with the real link
  local link = tostring(l):find("|H", 1, true) and l or Link(id, i[1])
  return i[1], link, i[2], 60, 1, "Armor", "Cloth", 1, "INVTYPE_CHEST", i[3], 100, 4, 1, 1, 0
end
-- item data of the item APIs: ITEMDATA[id] = { loc = equipLoc, class = classID, sub = subClassID, ilvl = n, uncached = true }
-- (no ilvl = the client has not loaded the item: the item level is nil, the load is requested)
ITEMDATA, LOADREQ, EQUIPPED, PLEVEL, DEAD, CHAT_LOCKDOWN = {}, {}, {}, 60, false, false
local function instantInfo(l)
  local id = tonumber(tostring(l):match("item:(%d+)"))
  local d = ITEMDATA[id] or {}
  if d.unknown then return nil end -- an ID the client does not know
  return id, "Armor", "Cloth", d.loc or "INVTYPE_CHEST", 134400, d.class or 4, d.sub or 1
end
C_Item = {
  GetDetailedItemLevelInfo = function(l)
    local id = tonumber(tostring(l):match("item:(%d+)"))
    local d = id and ITEMDATA[id]
    if not d or d.uncached or not d.ilvl then return nil end
    return d.ilvl, false, d.ilvl
  end,
  RequestLoadItemDataByID = function(id) LOADREQ[#LOADREQ + 1] = id end,
  GetItemInfo = itemInfo,
  GetItemQualityColor = function(q) local c = ({ [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 } })[q] or { 1, 1, 1 } return c[1], c[2], c[3], "ffffffff" end,
  GetItemInfoInstant = instantInfo,
}
GetInventoryItemLink = function(u, slot) return EQUIPPED[slot] end
UnitLevel = function() return PLEVEL end
UnitIsDeadOrGhost = function() return DEAD end
if not FOREVER then GetItemInfo = C_Item.GetItemInfo GetItemQualityColor = C_Item.GetItemQualityColor end

GetLootRollItemInfo = function(r)
  local i = ITEMS[r]
  return 1, i.n, 1, i.q or 3, i.bop, not i.noNeed, true, i.de or false, 0, 0, 3
end
ACTIVE = {}
GetActiveLootRollIDs = function() local o = {} for i, r in ipairs(ACTIVE) do o[i] = r end return o end
-- addon compartment (Forever only): remembers what was registered
if FOREVER then
  COMPARTMENT_ENTRIES = {}
  AddonCompartmentFrame = { RegisterAddon = function(self, info) COMPARTMENT_ENTRIES[#COMPARTMENT_ENTRIES + 1] = info end }
end
if FOREVER then C_Loot = { GetLootRollDuration = function(r) return ITEMS[r] and ITEMS[r].dur or 60000 end } end
GetLootRollItemLink = function(r) return Link(ITEMS[r].id, ITEMS[r].n) end
GetLootRollTimeLeft = function(r) return math.max(0, 60000 - (CLOCK - (ITEMS[r].t0 or 0)) * 1000) end
ROLLED = nil
ROLLED_N = 0
RollOnLoot = function(r, c) ROLLED = { r, c } ROLLED_N = ROLLED_N + 1 end
-- /roll made by the addon (C5): every call is recorded, the answer comes from the test as a chat line
RANDOM_ROLLS = {}
RandomRoll = function(a, b) RANDOM_ROLLS[#RANDOM_ROLLS + 1] = { a, b } end
-- key bindings (F1): BOUND["FOREVERROLL_NEED"] = "N" pretends the player bound a key
BOUND = {}
GetBindingKey = function(name) return BOUND[name] end
-- nothing may be sent to a chat without a click
SENT_LINES = {}
SendChatMessage = function(...) SENT_LINES[#SENT_LINES + 1] = { ... } end
-- both clients: C_ChatInfo.SendChatMessage and the lockdown query (verified in ChatInfoDocumentation.lua)
C_ChatInfo = { SendChatMessage = function(...) SENT_LINES[#SENT_LINES + 1] = { ... } end, InChatMessagingLockdown = function() return CHAT_LOCKDOWN end }
CONFIRMED = {}
ConfirmLootRoll = function(r, t) CONFIRMED[#CONFIRMED + 1] = { r, t } end
POPUPHIDES = {}
StaticPopup_Hide = function(which, data) POPUPHIDES[#POPUPHIDES + 1] = { which, data } end

hooksecurefunc = function(t, n, f) local o = t[n] t[n] = function(...) local r = o(...) f(...) return r end end

-- Blizzard roll frames: Era LootFrame.lua / Forever GroupLootFrame.lua (waiting queue from the fifth roll on)
LAYOUTS = {}
GroupLootContainer = new(UIParent)
local C = GroupLootContainer
C._shown = false
C.rollFrames = {}
C.waitingRolls = {}
C.maxIndex = 0
local function Update()
  local n
  for i = 1, C.maxIndex do if C.rollFrames[i] then n = i end end
  if n then C:SetHeight(100 * n) C:Show() LAYOUTS[#LAYOUTS + 1] = C:GetHeight() else C:Hide() end
end
local function Calc() local m = 0 for k in pairs(C.rollFrames) do m = math.max(m, k) end C.maxIndex = m end
local AddRoll
local function Remove(f)
  local idx
  for k, v in pairs(C.rollFrames) do if v == f then idx = k end end
  f:Hide()
  if idx then
    C.rollFrames[idx] = nil
    Calc()
    if FOREVER and #C.waitingRolls > 0 then AddRoll(table.remove(C.waitingRolls, 1)) end
  end
  Update()
end
for i = 1, 4 do
  local f = new(UIParent)
  f._shown = false
  f._kids = {}
  _G["GroupLootFrame" .. i] = f
  for _, k in ipairs { "IconFrame", "NeedButton", "GreedButton", "PassButton" } do
    local b = new(f)
    b._m = true
    f[k] = b
    f._kids[#f._kids + 1] = b
  end
  f:RegisterEvent("CANCEL_LOOT_ROLL")
  f:SetScript("OnEvent", function(_, _, r) if r == f.rollID and f:IsShown() then Remove(f) end end)
end
local function open(r)
  for i = 1, 4 do
    local f = _G["GroupLootFrame" .. i]
    if not f:IsShown() then
      f.rollID = r
      local idx = C.maxIndex + 1
      for j = 1, C.maxIndex do if not C.rollFrames[j] then idx = j break end end
      C.rollFrames[idx] = f
      C.maxIndex = math.max(idx, C.maxIndex)
      Update()
      f:Show()
      return true
    end
  end
end
AddRoll = function(r) if not open(r) and FOREVER then C.waitingRolls[#C.waitingRolls + 1] = r end end
OpenBlizz = AddRoll -- what Blizzard does after /reload for a roll that is still running
function HookBlizzardEvents()
  if FOREVER then
    local ef = new()
    ef:RegisterEvent("START_LOOT_ROLL")
    ef:SetScript("OnEvent", function(_, _, r) AddRoll(r) end)
  else
    UIParent:RegisterEvent("START_LOOT_ROLL")
    UIParent:SetScript("OnEvent", function(_, e, r) if e == "START_LOOT_ROLL" then AddRoll(r) end end)
  end
end
if not BLIZZ_LAST then HookBlizzardEvents() end

function Usable(f) return f:IsVisible() and f:GetAlpha() > 0 and f.NeedButton:IsMouseEnabled() and f.PassButton:IsMouseEnabled() end
function BlizzFor(r) local n = 0 for i = 1, 4 do local f = _G["GroupLootFrame" .. i] if f.rollID == r and Usable(f) then n = n + 1 end end return n end
function BlizzVisible() local n = 0 for i = 1, 4 do local f = _G["GroupLootFrame" .. i] if f:IsVisible() and f:GetAlpha() > 0 then n = n + 1 end end return n end

-- GlobalString helper incl. positional %1$s / %2$d
function Fmt(gs, ...)
  local a = { ... }
  local i = 0
  local s = gs:gsub("%%(%d+)%$[sd]", function(p) return tostring(a[tonumber(p)]) end)
  return (s:gsub("%%[sd]", function() i = i + 1 return tostring(a[i]) end))
end

-- test helpers ------------------------------------------------------------------------------------
LOOTHISTORY_ID = 47332353
FAILS = {}
function CK(name, got, want) if got ~= want then FAILS[#FAILS + 1] = name .. ": got " .. tostring(got) .. ", want " .. tostring(want) end end
-- a roll that was already running before a /reload: known to the client, but no START_LOOT_ROLL comes again
function ReloadRoll(name, elapsed, o)
  o = o or {}
  RID = RID + 1
  ITEMS[RID] = { id = o.id or (1000 + RID), n = name, bop = o.bop, q = o.q, t0 = CLOCK - (elapsed or 0), dur = o.dur }
  ACTIVE[#ACTIVE + 1] = RID
  return RID
end
function Login()
  local function blizzReopens() for _, r in ipairs(ACTIVE) do OpenBlizz(r) end end
  Fire("ADDON_LOADED", "ForeverRoll")
  -- the older tests record in the open world: the option is off by default, so these runs switch it on
  if not KEEP_DEFAULTS then ADDON:GetConfig().logOpenWorld = true end
  -- they were written for the single stack: the split stage (on by default) has tests of its own
  if not KEEP_DEFAULTS and not SPLIT_STAGE then ADDON:GetConfig().splitStage = false end
  if not BLIZZ_LAST then blizzReopens() end
  Fire("PLAYER_ENTERING_WORLD")
  if BLIZZ_LAST then HookBlizzardEvents() blizzReopens() end
end
RID = 0
function StartRoll(name, o)
  o = o or {}
  RID = RID + 1
  ITEMS[RID] = { id = o.id or (1000 + RID), n = name or ("Item" .. RID), bop = o.bop, q = o.q, de = o.de, noNeed = o.noNeed, t0 = CLOCK }
  ACTIVE[#ACTIVE + 1] = RID
  Fire("START_LOOT_ROLL", RID, 60000)
  return RID
end
function Session(r) return ADDON.RollEngine.activeItemRolls[r] or ADDON.RollEngine:FindSessionByRollID(r) end
function ItemLink(r) return GetLootRollItemLink(r) end
-- exactly the cards that offer buttons for a roll
function CardsFor(r)
  local n = 0
  for _, c in ipairs(ADDON.RollStageUI.activeCards) do
    if c.session.rollID == r and c:IsVisible() and c.btnPass:IsShown() then n = n + 1 end
  end
  return n
end
function CardOf(r) for _, c in ipairs(ADDON.RollStageUI.activeCards) do if c.session.rollID == r then return c end end end
function CloseX(r) local c = CardOf(r) if c then c.closeBtn._s.OnClick(c.closeBtn) end end
function Chosen(r) Fire("CANCEL_LOOT_ROLL", r) end
function Party(n)
  PARTY = { party1 = "Mira Wald", party2 = "Torben Stein", party3 = "Lena Frost", party4 = "Joran Eich" }
  PARTYCLASS = { party1 = "MAGE", party2 = "WARRIOR", party3 = "PRIEST", party4 = "ROGUE" }
  for i = n + 1, 4 do PARTY["party" .. i] = nil end
  GROUP = n + 1
end

-- serialize a global table to Lua source (to carry SavedVariables over a simulated /reload)
function Dump(v, seen)
  local t = type(v)
  if t == "string" then return string.format("%q", v) end
  if t ~= "table" then return tostring(v) end
  local parts = {}
  for k, x in pairs(v) do parts[#parts + 1] = "[" .. Dump(k) .. "]=" .. Dump(x) end
  return "{" .. table.concat(parts, ",") .. "}"
end

-- compact view of a roll session for assertions
function Snap(r)
  local s = Session(r)
  local p = {}
  for _, x in ipairs(s.participants) do p[#p + 1] = { name = x.name, rollType = x.rollType, rollValue = x.rollValue, isWinner = x.isWinner and true or false } end
  return { settled = s.settled and true or false, outcome = s.outcome, winner = s.winner, winType = s.winType, winRoll = s.winRoll,
    localRolled = s.localRolled and true or false, inferred = s.inferred and true or false, parts = p }
end
function Roll(name, v, max, min) Fire('CHAT_MSG_SYSTEM', Fmt(RANDOM_ROLL_RESULT, name, v, min or 1, max or 100)) end

-- loot history API of both clients ------------------------------------------------------------------
-- LHDROPS[i] = { roll = rollID, enc = encounterID, key = lootListKey, players = { {name, class, t, roll, win, me} }, done }
-- t: "NEED" | "GREED" | "DE" | "PASS" | nil (nothing chosen yet)
LHDROPS = {}
LH_ENC = 5001
local ERA_TYPE = { PASS = 0, NEED = 1, GREED = 2, DE = 3 }
local FOREVER_STATE = { NEED = 0, GREED = 3, PASS = 5 }
Enum = Enum or {}
Enum.EncounterLootDropRollState = { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 }
function LH_Add(r, players, o)
  o = o or {}
  -- o.key / o.start: a repeated lootListKey / startTime of a second kill (start = false: field absent)
  local start = o.start; if start == nil then start = 0 end
  local d = { roll = r, enc = o.enc or LH_ENC, key = o.key or (#LHDROPS + 1), start = start, players = players, done = o.done or false }
  LHDROPS[#LHDROPS + 1] = d
  return d
end
local function winnerOf(d) for i, p in ipairs(d.players) do if p.win then return i, p end end end
if FOREVER then
  local function infoFor(d)
    local infos, win = {}, nil
    for _, p in ipairs(d.players) do
      local st = p.t and FOREVER_STATE[p.t] or 4
      if p.t == "NEED" and p.offspec then st = 1 end
      infos[#infos + 1] = { playerName = p.name, playerGUID = "Player-" .. p.name, playerClass = p.class or "MAGE", isSelf = p.me or false, state = st, isWinner = p.win or false, roll = p.roll }
      if p.win then win = infos[#infos] end
    end
    local allPassed = d.done and not win
    for _, p in ipairs(d.players) do if p.t ~= "PASS" then allPassed = false end end
    return { lootListKey = d.key, itemHyperlink = GetLootRollItemLink(d.roll), playerRollState = 4, winner = win, isTied = false, allPassed = allPassed, rollInfos = infos, startTime = d.start or nil, duration = 60 }
  end
  C_LootHistory = {
    GetSortedInfoForDrop = function(enc, key)
      for i = #LHDROPS, 1, -1 do local d = LHDROPS[i] if d.enc == enc and d.key == key then return infoFor(d) end end
    end,
    GetAllEncounterInfos = function()
      local out, seen = {}, {}
      for _, d in ipairs(LHDROPS) do if not seen[d.enc] then seen[d.enc] = true out[#out + 1] = { encounterID = d.enc, encounterName = "Boss", startTime = 0, duration = 60 } end end
      return out
    end,
    GetSortedDropsForEncounter = function(enc)
      local out = {}
      for _, d in ipairs(LHDROPS) do if d.enc == enc then out[#out + 1] = infoFor(d) end end
      return out
    end,
  }
else
  C_LootHistory = {
    GetNumItems = function() return #LHDROPS end,
    GetItem = function(i)
      local d = LHDROPS[i]
      if not d then return end
      return d.roll, GetLootRollItemLink(d.roll), #d.players, d.done, (winnerOf(d))
    end,
    GetPlayerInfo = function(i, j)
      local p = LHDROPS[i] and LHDROPS[i].players[j]
      if not p then return end
      return p.name, p.class or "MAGE", p.t and ERA_TYPE[p.t] or nil, p.roll, p.win or false, p.me or false
    end,
  }
end
-- announce a change of one drop the way the client does
function LH_Changed(d, playerIdx)
  if FOREVER then Fire("LOOT_HISTORY_UPDATE_DROP", d.enc, d.key)
  else Fire("LOOT_HISTORY_ROLL_CHANGED", d.key, playerIdx or 1) end
end
function LH_Complete(d)
  d.done = true
  if FOREVER then Fire("LOOT_HISTORY_UPDATE_DROP", d.enc, d.key) else Fire("LOOT_HISTORY_ROLL_COMPLETE") end
end

-- C11: the loot window and the master looter, installed on demand (MockMasterLoot): a client or a test that does not call it
-- has none of these functions, like a group that does not use master loot.
--   LootOpen(links, names)   the loot window with these items (a slot per link); names: the loot candidates (kept when nil)
--   LootShut()               the window closes; LootClear(slot) takes the item out of a slot (as the game does)
--   LOOT.mode                what GiveMasterLoot does: "ok" (slot cleared) | "error" (UI_ERROR_MESSAGE, item stays) | "silent"
--   LOOT.gives               every GiveMasterLoot call: { slot, index, name, link }
LOOT = { open = false, slots = {}, names = {}, mode = "ok", gives = {}, method = 2, master = true, error = "Player is too far away." }
function MockMasterLoot(o)
  o = o or {}
  Enum = Enum or {}
  Enum.LootMethod = { Freeforall = 0, Roundrobin = 1, Masterlooter = 2, Group = 3, Needbeforegreed = 4, Personal = 5 }
  C_PartyInfo = C_PartyInfo or {}
  C_PartyInfo.GetLootMethod = function() return LOOT.method, 0, nil end
  IsMasterLooter = function() return LOOT.master end
  if not UnitIsGroupLeader then UnitIsGroupLeader = function() return LOOT.leader or false end end
  GetNumLootItems = function() return #LOOT.slots end
  LootSlotHasItem = function(i) return LOOT.slots[i] ~= nil and LOOT.slots[i].link ~= nil end
  GetLootSlotLink = function(i) return LOOT.slots[i] and LOOT.slots[i].link or nil end
  GetLootSlotType = function(i) return (LOOT.slots[i] and LOOT.slots[i].link) and 1 or 0 end
  GetMasterLootCandidate = function(slot, i)
    local list = LOOT.slots[slot] and LOOT.slots[slot].names or LOOT.names
    local n = list[i]
    if n then return n, "Warrior", "WARRIOR" end
  end
  GiveMasterLoot = function(slot, index)
    local sl = LOOT.slots[slot]
    local list = sl and sl.names or LOOT.names
    LOOT.gives[#LOOT.gives + 1] = { slot = slot, index = index, name = list[index], link = sl and sl.link }
    if LOOT.mode == "ok" then
      if sl and sl.link and list[index] then LootClear(slot) end
    elseif LOOT.mode == "error" then
      Fire("UI_ERROR_MESSAGE", 50, LOOT.error)
    end
  end
end
function LootOpen(links, names)
  LOOT.slots, LOOT.open = {}, true
  if names then LOOT.names = names end
  for i, l in ipairs(links or {}) do LOOT.slots[i] = { link = l } end
  Fire("LOOT_OPENED", false, false)
end
function LootClear(slot)
  if LOOT.slots[slot] then LOOT.slots[slot].link = nil end
  Fire("LOOT_SLOT_CLEARED", slot)
end
function LootShut()
  LOOT.open, LOOT.slots = false, {}
  Fire("LOOT_CLOSED")
end

ADDON = {}
