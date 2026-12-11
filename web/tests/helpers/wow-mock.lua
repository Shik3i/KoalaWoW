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
  if not FOREVER and e == "CONFIRM_DISENCHANT_ROLL" then error("Frame:RegisterEvent(): Attempt to register unknown event \"" .. e .. "\"") end
  EV[e] = EV[e] or {}
  for _, f in ipairs(EV[e]) do if f == self then return end end
  table.insert(EV[e], self)
end
function M:UnregisterEvent(e) for i, f in ipairs(EV[e] or {}) do if f == self then table.remove(EV[e], i) return end end end
function M:GetParent() return self._parent end
function M:SetEnabled(b) self._en = b end
function M:IsEnabled() return self._en ~= false end
function M:SetSize(w, h) self._w = w self._h = h end
function M:SetWidth(w) self._w = w end
function M:SetHeight(h) self._h = h end
function M:GetWidth() return self._w or 200 end
function M:GetHeight() return self._h or 20 end
function M:GetStringWidth() return 50 end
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
function M:GetChildren() return unpack(self._kids or {}) end

local function new(parent)
  local o = { _shown = true, _s = {}, _parent = parent }
  return setmetatable(o, { __index = function(_, k)
    if M[k] then return M[k] end
    if type(k) == "string" and k:find("^Create") then return function(self) return new(self) end end
    if type(k) == "string" and k:find("^[A-Z]") and not k:find("^SetScale[FT]") then return function() end end
  end })
end
UIParent = new()
Minimap = new()
CreateFrame = function(_, name, parent)
  local f = new(parent or UIParent)
  if name then _G[name] = f end
  ALL[#ALL + 1] = f
  return f
end
function Fire(e, ...)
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

UISpecialFrames = {}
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
UnitName = function(u) if u == "player" then return PNAME end return PARTY[u] end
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

SECRET = setmetatable({}, { __tostring = function() return "<secret>" end })
canaccessvalue = function(v) return v ~= SECRET end

SOUNDS = {}
PlaySound = function(id) SOUNDS[#SOUNDS + 1] = id end
-- keys verified in Blizzard_SharedXML/{Vanilla,Mainline}/SoundKitConstants.lua of both clients
SOUNDKIT = {
  UI_EPICLOOT_TOAST = 31578, ACHIEVEMENT_MENU_OPEN = 13832, RAID_WARNING = 8959,
  IG_MAINMENU_OPTION_CHECKBOX_ON = 856, IG_QUEST_LOG_ABANDON_QUEST = 846,
}

-- items and item APIs. ITEMINFO[id] = { name, quality, texture } for "cached" items.
ITEMS = {}
ITEMINFO = {}
function Link(id, n, color) return "|c" .. (color or "ff0070dd") .. "|Hitem:" .. id .. "::::::::60:::::::|h[" .. n .. "]|h|r" end
local function itemInfo(l)
  local id = tonumber(tostring(l):match("item:(%d+)"))
  local i = id and ITEMINFO[id]
  if not i then return nil end
  return i[1], l, i[2], 60, 1, "Armor", "Cloth", 1, "INVTYPE_CHEST", i[3], 100, 4, 1, 1, 0
end
C_Item = {
  GetItemInfo = itemInfo,
  GetItemQualityColor = function(q) local c = ({ [3] = { 0, 0.44, 0.87 }, [4] = { 0.64, 0.21, 0.93 } })[q] or { 1, 1, 1 } return c[1], c[2], c[3], "ffffffff" end,
  GetItemInfoInstant = function(l) local id = tonumber(tostring(l):match("item:(%d+)")) return id, "Armor", "Cloth", "INVTYPE_CHEST", 134400, 4, 1 end,
}
if not FOREVER then GetItemInfo = C_Item.GetItemInfo GetItemQualityColor = C_Item.GetItemQualityColor end

GetLootRollItemInfo = function(r)
  local i = ITEMS[r]
  return 1, i.n, 1, i.q or 3, i.bop, true, true, i.de or false, 0, 0, 3
end
GetLootRollItemLink = function(r) return Link(ITEMS[r].id, ITEMS[r].n) end
GetLootRollTimeLeft = function(r) return math.max(0, 60000 - (CLOCK - (ITEMS[r].t0 or 0)) * 1000) end
ROLLED = nil
RollOnLoot = function(r, c) ROLLED = { r, c } end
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
function Login()
  Fire("ADDON_LOADED", "ForeverRoll")
  Fire("PLAYER_ENTERING_WORLD")
  if BLIZZ_LAST then HookBlizzardEvents() end
end
RID = 0
function StartRoll(name, o)
  o = o or {}
  RID = RID + 1
  ITEMS[RID] = { id = o.id or (1000 + RID), n = name or ("Item" .. RID), bop = o.bop, q = o.q, t0 = CLOCK }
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

ADDON = {}
