-- TranslateChat — shows translations that the companion bridge delivers through
-- LoadOnDemand slot addons. Addon side only; no network, no file access.
local ADDON, ns = ...

ns.SLOTS    = _G.TranslateChatSlotCount or 200   -- written by make-slots.py
ns.SIG_DIR  = "Interface\\AddOns\\TranslateChat\\sig\\"
ns.SLOT_FMT = "TC_S%03d"

local DEFAULTS = {
  enabled  = true,
  echo     = false,
  showOrig = true,
  scale    = 1.0,
  width    = 460,
  height   = 190,
  pos      = { "TOPLEFT", "UIParent", "TOPLEFT", 30, -260 },
}

ns.CHAN_COLOR = {
  PARTY = "ff58d0ff", INSTANCE_CHAT = "ff58d0ff", RAID = "ffff9a2e",
  RAID_LEADER = "ffff9a2e", GUILD = "ff4fff4f", OFFICER = "ff4fff4f",
  SAY = "fffff0a0", YELL = "ffff5050", WHISPER = "ffff81ff",
  CHANNEL = "ffaaaaaa",
}

local function InitDB()
  TranslateChatDB = TranslateChatDB or {}
  for k, v in pairs(DEFAULTS) do
    if TranslateChatDB[k] == nil then
      if type(v) == "table" then
        local t = {}
        for i, x in ipairs(v) do t[i] = x end
        TranslateChatDB[k] = t
      else
        TranslateChatDB[k] = v
      end
    end
  end
end

local function LoadAddOnSafe(name)
  if C_AddOns and C_AddOns.LoadAddOn then return C_AddOns.LoadAddOn(name) end
  if _G.LoadAddOn then return _G.LoadAddOn(name) end
end

local function IsAddOnLoadedSafe(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then return C_AddOns.IsAddOnLoaded(name) end
  if _G.IsAddOnLoaded then return _G.IsAddOnLoaded(name) end
end

local function clean(s)
  s = tostring(s or "")
  s = s:gsub("|", "\194\166")          -- never let remote text become a link/escape
  s = s:gsub("%c", " ")
  return s
end

function ns.Print(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff38bdf8TranslateChat|r " .. tostring(msg))
end

-- ------------------------------------------------------------------ display
local display, scroll

local function BuildDisplay()
  if display then return end
  display = CreateFrame("Frame", "TranslateChatFrame", UIParent)
  display:SetSize(TranslateChatDB.width, TranslateChatDB.height)
  display:SetPoint(unpack(TranslateChatDB.pos))
  display:SetScale(TranslateChatDB.scale)
  display:SetMovable(true)
  display:EnableMouse(true)
  display:RegisterForDrag("LeftButton")
  display:SetScript("OnDragStart", display.StartMoving)
  display:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    TranslateChatDB.pos = { p, "UIParent", rp, math.floor(x + 0.5), math.floor(y + 0.5) }
  end)

  local bg = display:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(display)
  bg:SetColorTexture(0.02, 0.03, 0.05, 0.72)

  local edge = display:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPLEFT"); edge:SetPoint("BOTTOMRIGHT")
  edge:SetColorTexture(0.22, 0.75, 0.97, 0.25)
  edge:SetAlpha(0.5)

  local title = display:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("TOPLEFT", display, "TOPLEFT", 8, -6)
  title:SetText("|cff38bdf8TranslateChat|r  " .. "|cff666666(bridge)")

  scroll = CreateFrame("ScrollingMessageFrame", "TranslateChatScroll", display)
  scroll:SetPoint("TOPLEFT", display, "TOPLEFT", 8, -24)
  scroll:SetPoint("BOTTOMRIGHT", display, "BOTTOMRIGHT", -8, 8)
  scroll:SetFading(false)
  scroll:SetMaxLines(400)
  scroll:SetFontObject(ChatFontNormal)
  scroll:SetJustifyH("LEFT")
  scroll:SetTimeVisible(0)
  scroll:SetInsertMode("BOTTOM")
  display:Hide()
end

-- ------------------------------------------------------------------ slot data
function ns.Add(e)
  BuildDisplay()
  local col = ns.CHAN_COLOR[e.chan] or "ffcccccc"
  local line = "|c" .. col .. "[" .. clean(e.chan) .. "]|r |cffffd200" .. clean(e.name) .. "|r: "
  line = line .. "|cffffffff" .. clean(e.text) .. "|r"
  scroll:AddMessage(line)
  if TranslateChatDB.echo then
    DEFAULT_CHAT_FRAME:AddMessage("|cff38bdf8tc|r " .. line)
  end
  if TranslateChatDB.showOrig and e.orig and e.orig ~= "" then
    scroll:AddMessage("|cff606060   " .. clean(e.orig) .. "|r")
  end
  if not display:IsShown() then display:Show() end
end

function ns.OnSlot(data)
  if type(data) ~= "table" or type(data.entries) ~= "table" then return end
  if type(data.left) == "number" then
    ns.left = data.left
    if data.left <= 25 and not ns.warnedLow then
      ns.warnedLow = true
      ns.Print("Budget fast aufgebraucht (" .. data.left .. " Slots) — |cffffffff/tc reload|r setzt es zurueck.")
    elseif data.left > 25 then
      ns.warnedLow = false
    end
  end
  -- dedupe by content, not by seq: a restarted bridge starts at 1 again and every slot it
  -- re-raises would otherwise be dropped as stale
  local parts = {}
  for i, e in ipairs(data.entries) do
    parts[i] = tostring(e.name) .. "\30" .. tostring(e.text)
  end
  local sig = table.concat(parts, "\31")
  if sig == "" or sig == translateChatLastSig then return end
  translateChatLastSig = sig
  for _, e in ipairs(data.entries) do ns.Add(e) end
end

function TranslateChat_OnSlot(data) ns.OnSlot(data) end

-- ------------------------------------------------------------------ polling
ns.next      = 1
ns.used      = 0
ns.left      = nil
ns.soundMode = true

local function SignalRaised(idx)
  local path = ns.SIG_DIR .. string.format("%03d.wav", idx)
  local ok, ret = pcall(PlaySoundFile, path, "Master")
  return ok and ret and true or false
end

function ns.Poll()
  if not TranslateChatDB.enabled then return end
  if ns.next > ns.SLOTS then return end

  local budget = 5
  while budget > 0 and ns.next <= ns.SLOTS do
    if not SignalRaised(ns.next) then return end
    local name = string.format(ns.SLOT_FMT, ns.next)
    ns.next = ns.next + 1
    ns.used = ns.used + 1
    budget = budget - 1
    if not IsAddOnLoadedSafe(name) then LoadAddOnSafe(name) end
  end
  if ns.next > ns.SLOTS then
    ns.Print("Slot-Budget fuer diese Sitzung aufgebraucht (200) — /reload setzt es zurueck.")
  end
end

local function SelfTest()
  local ok1, ret1 = pcall(PlaySoundFile, ns.SIG_DIR .. "_empty.wav", "Master")
  local ok2, ret2 = pcall(PlaySoundFile, ns.SIG_DIR .. "_valid.wav", "Master")
  if ok1 and ok2 and (not ret1) and ret2 then
    ns.soundMode = true
  else
    ns.soundMode = false
    ns.Print("Signal-Kanal nicht nutzbar (empty=" .. tostring(ret1) .. ", valid=" .. tostring(ret2) .. ") — Notbetrieb.")
  end
end

-- ------------------------------------------------------------------ slash
local function toggle(key)
  TranslateChatDB[key] = not TranslateChatDB[key]
  ns.Print(key .. " = " .. tostring(TranslateChatDB[key]))
end

SLASH_TRANSLATECHAT1 = "/tc"
SLASH_TRANSLATECHAT2 = "/translatechat"
SlashCmdList["TRANSLATECHAT"] = function(msg)
  msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if msg == "" or msg == "help" then
    ns.Print("|cffaaaaaa/tc on|off|echo|orig|clear|status|reload|resetpos|lock|cols  — Kanäle wählt die Bridge (config.json).|r")
  elseif msg == "on" or msg == "off" then
    toggle("enabled")
  elseif msg == "echo" then
    toggle("echo")
  elseif msg == "orig" then
    toggle("showOrig")
  elseif msg == "clear" then
    BuildDisplay(); scroll:Clear()
  elseif msg == "lock" then
    BuildDisplay()
    if display:IsMovable() then display:EnableMouse(false); display:SetMovable(false); ns.Print("fixiert")
    else display:EnableMouse(true); display:SetMovable(true); ns.Print("beweglich") end
  elseif msg == "resetpos" then
    TranslateChatDB.pos = { "TOPLEFT", "UIParent", "TOPLEFT", 30, -260 }
    if display then display:ClearAllPoints(); display:SetPoint(unpack(TranslateChatDB.pos)) end
  elseif msg == "status" then
    ns.Print("enabled=" .. tostring(TranslateChatDB.enabled) ..
      " echo=" .. tostring(TranslateChatDB.echo) ..
      " sound=" .. tostring(ns.soundMode) ..
      " geladen " .. tostring(ns.used) .. "/" .. tostring(ns.SLOTS) ..
      " laut Bridge noch " .. tostring(ns.left or "?"))
  elseif msg == "reload" then
    ns.Print("UI-Reload — Slot-Budget wird aufgefuellt.")
    ReloadUI()
  elseif msg == "cols" then
    ns.Print("cols ist in dieser Version config.json der Bridge.")
  else
    ns.Print("unbekannt: " .. msg)
  end
end

-- ------------------------------------------------------------------ init
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(_, _, name)
  if name ~= ADDON then return end
  InitDB()
  BuildDisplay()
  SelfTest()
  local ticker = ns.soundMode and 0.4 or 20
  C_Timer.NewTicker(ticker, ns.Poll)
  ns.Print("geladen — " .. tostring(ns.used) .. "/" .. tostring(ns.SLOTS) .. " Slots, /tc help")
end)
