-- TranslateChat Probe — answers the four questions that decide whether live chat
-- translation is possible at all. Nothing is written to disk, nothing is sent anywhere.
-- Every check is wrapped in pcall so an API that does not exist on this client reports
-- instead of erroring.

local function out(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff38bdf8[PROBE]|r " .. table.concat(parts, " "))
end

-- Adds a file and returns ok, value, error text without ever throwing.
local function try(fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return true, a, b end
  return false, nil, tostring(a)
end

-- ------------------------------------------------------------------ Q1: is chat readable
-- Secret values (if this client has them) refuse length, comparison and pattern matching.
local function isSecret(v)
  local check = rawget(_G, "issecretvalue")
  if not check then return false end
  local ok, secret = pcall(check, v)
  return ok and secret and true or false
end

local function readable(v)
  -- ask first: some string functions accept a secret and just return another secret
  if isSecret(v) then return "SECRET" end
  if v == nil then return "nil" end
  local ok, n = try(string.len, v)
  if not ok then return "SECRET/error (" .. tostring(n) .. ")" end
  local ok2, hit = try(string.find, v, "%%a")
  return "readable len=" .. tostring(n) .. " match=" .. tostring(ok2 and (hit ~= nil) or "err")
end

-- ------------------------------------------------------------------ Q5: filler flushes the log
-- The log is written in ~48 KiB blocks. Print that much filler and see whether the
-- block (with the chat line before it) reaches the disk.
local FILL_KB = 55
local hideFill, filterAdded = false, false

local function addFilter()
  if filterAdded then return true end
  local add = rawget(_G, "ChatFrame_AddMessageEventFilter")
  if not add and ChatFrameUtil then add = ChatFrameUtil.AddMessageEventFilter end
  if not add then return false end
  filterAdded = pcall(add, "CHAT_MSG_SYSTEM", function(_, _, text)
    if not hideFill or isSecret(text) or type(text) ~= "string" then return false end
    return text:find("^TCFILL ") ~= nil
  end)
  return filterAdded
end

local function fill(kb)
  if not SendSystemMessage then out("|cffff5555SendSystemMessage does not exist|r") return end
  kb = math.max(1, math.min(tonumber(kb) or FILL_KB, 200))
  local line = "TCFILL " .. string.rep("x", 200)
  local lines = math.ceil(kb * 1024 / (#line + 20)) -- 20: timestamp and line break
  local failed
  for _ = 1, lines do
    local ok, _, err = try(SendSystemMessage, line)
    if not ok then failed = err break end
  end
  if failed then
    out("|cffff5555SendSystemMessage failed: " .. failed .. "|r")
  else
    out("filler: " .. lines .. " lines (~" .. kb .. " KB) at " .. date("%H:%M:%S") ..
        " — did the log file grow now?")
  end
end

local armed = false
local auto, lastFill = false, 0
local last = nil
local watcher = CreateFrame("Frame")
watcher:SetScript("OnEvent", function(_, event, text, author, ...)
  -- auto fill needs only the event, never the content
  if auto and GetTime() - lastFill > 5 then
    lastFill = GetTime()
    C_Timer.After(0.5, function() fill() end)
  end
  if not armed then return end
  local chan = tostring(event):gsub("^CHAT_MSG_", "")
  local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if lock then
    local ok, v = try(lock)
    out(chan .. " chat lockdown: " .. (ok and tostring(v) or "error"))
  end
  out(chan .. " text: " .. readable(text))
  out(chan .. " author: " .. readable(author))
  local lenOk, len = false, nil
  if not isSecret(text) then lenOk, len = try(string.len, text) end
  if lenOk and (len or 0) > 0 then
    local ok, sub = try(string.sub, text, 1, 12)
    out(chan .. " first12: " .. (ok and ("|cffffffff" .. sub .. "|r") or "unreadable"))
  end
  last = chan .. " <- " .. ((not isSecret(author) and type(author) == "string") and author or "?")
end)
for _, e in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_INSTANCE_CHAT",
                     "CHAT_MSG_INSTANCE_CHAT_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_SAY",
                     "CHAT_MSG_YELL", "CHAT_MSG_GUILD", "CHAT_MSG_WHISPER" }) do
  pcall(watcher.RegisterEvent, watcher, e)
end

-- ------------------------------------------------------------------ Q2: sound as a signal
local SIG = "Interface\\AddOns\\TranslateChat\\sig\\"
local function sound()
  local emptyOk, emptyRet, emptyErr = try(PlaySoundFile, SIG .. "_empty.wav", "Master")
  local validOk, validRet, validErr = try(PlaySoundFile, SIG .. "_valid.wav", "Master")
  out("PlaySoundFile exists: " .. tostring(PlaySoundFile ~= nil))
  out("0-byte file : ok=" .. tostring(emptyOk) .. " returned=" .. tostring(emptyRet) ..
      (emptyErr and (" err=" .. emptyErr) or ""))
  out("valid file  : ok=" .. tostring(validOk) .. " returned=" .. tostring(validRet) ..
      (validErr and (" err=" .. validErr) or ""))
  if emptyRet == validRet then
    out("|cffff5555no difference — the sound is not a usable signal channel|r")
  else
    out("|cff55ff55different return values — usable as a one-bit signal|r")
  end
end

-- ------------------------------------------------------------------ Q3: does a slot re-read
local slotSeen = nil
TranslateChat_OnSlot = function(data)
  if type(data) ~= "table" then slotSeen = "not a table: " .. tostring(data); return end
  local n = type(data.entries) == "table" and #data.entries or 0
  local first = n > 0 and tostring(data.entries[1].text) or ""
  slotSeen = "seq=" .. tostring(data.seq) .. " left=" .. tostring(data.left) ..
             " entries=" .. tostring(n) .. " first=" .. first
end

local function loadAddOn(name)
  if C_AddOns and C_AddOns.LoadAddOn then
    local ok, a, b = try(C_AddOns.LoadAddOn, name)
    return ok, a, b, "C_AddOns.LoadAddOn"
  end
  if LoadAddOn then
    local ok, a, b = try(LoadAddOn, name)
    return ok, a, b, "global LoadAddOn"
  end
  return false, nil, "no LoadAddOn API", "none"
end

local function isLoaded(name)
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, v = try(C_AddOns.IsAddOnLoaded, name)
    return ok and v
  end
  local ok, v = try(IsAddOnLoaded, name)
  return ok and v
end

local function slots(name)
  name = name ~= "" and name or "TC_S001"
  slotSeen = nil
  local loadedBefore = isLoaded(name)
  local ok, a, b, api = loadAddOn(name)
  local loadedAfter = isLoaded(name)
  out("slot " .. name .. " via " .. api)
  out("loaded before=" .. tostring(loadedBefore) .. " call=" .. tostring(ok) ..
      " returned=" .. tostring(a) .. (b and (" err=" .. b) or ""))
  out("loaded after=" .. tostring(loadedAfter))
  out("hook saw: " .. tostring(slotSeen))
  if slotSeen == nil and loadedAfter then
    out("|cffffaa00addon loaded but the hook never ran — check the Inbox.lua shape|r")
  end
end

-- ------------------------------------------------------------------ Q4: chat log flush
local function logctl()
  if not LoggingChat then out("|cffff5555LoggingChat does not exist|r") return end
  local ok0, state = try(LoggingChat)
  out("LoggingChat() before: ok=" .. tostring(ok0) .. " state=" .. tostring(state))
  -- watch the file size externally: LoggingChat on/off/on is the cheapest flush test
  local ok1, a1 = try(LoggingChat, true)
  out("LoggingChat(true): ok=" .. tostring(ok1) .. " returned=" .. tostring(a1))
  local ok2, a2 = try(LoggingChat, false)
  out("LoggingChat(false): ok=" .. tostring(ok2) .. " returned=" .. tostring(a2))
  local ok3 = try(LoggingChat, true)
  out("LoggingChat(true) again: ok=" .. tostring(ok3) ..
      " — check the file size in the PowerShell loop now")
  if ChatFrame1 and ChatFrame1.AddMessage then
    ChatFrame1:AddMessage("PROBE padding line " ..
      (type(GetServerTime) == "function" and tostring(GetServerTime()) or "x") ..
      " — did this line reach the log file?")
  end
end

-- ------------------------------------------------------------------ api surface
local function api()
  local version, build, date, tocVersion = GetBuildInfo()
  out("client: version=" .. tostring(version) .. " build=" .. tostring(build) ..
      " date=" .. tostring(date) .. " toc=" .. tostring(tocVersion))
  out("C_AddOns=" .. tostring(C_AddOns ~= nil) ..
      " LoadAddOn=" .. tostring(LoadAddOn ~= nil) ..
      " C_AddOns.LoadAddOn=" .. tostring(C_AddOns and C_AddOns.LoadAddOn ~= nil))
  out("PlaySoundFile=" .. tostring(PlaySoundFile ~= nil) ..
      " PlaySound=" .. tostring(PlaySound ~= nil) ..
      " LoggingChat=" .. tostring(LoggingChat ~= nil))
  out("issecretvalue=" .. tostring(rawget(_G, "issecretvalue") ~= nil) ..
      " WOW_PROJECT_ID=" .. tostring(rawget(_G, "WOW_PROJECT_ID")))
end

-- ------------------------------------------------------------------ slash command
SLASH_TRANSLATECHPROBE1 = "/probe"
SlashCmdList["TRANSLATECHPROBE"] = function(msg)
  msg = tostring(msg or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "chat" then
    armed = not armed
    out("chat watcher " .. (armed and "|cff55ff55on|r — write something in party/say/guild"
                            or "off") .. (last and (" (last: " .. last .. ")") or ""))
  elseif cmd == "sound" then
    sound()
  elseif cmd == "slots" then
    slots(rest or "")
  elseif cmd == "log" then
    logctl()
  elseif cmd == "api" then
    api()
  elseif cmd == "fill" then
    fill(rest ~= "" and rest or nil)
  elseif cmd == "auto" then
    auto = not auto
    out("auto filler " .. (auto and "|cff55ff55on|r — every chat line (max. one per 5 s)" or "off"))
  elseif cmd == "hide" then
    hideFill = not hideFill
    if hideFill and not addFilter() then
      hideFill = false
      out("no chat filter API on this client")
    else
      out("hide filler lines: " .. tostring(hideFill))
    end
  else
    out("commands: |cffffffff/probe api|r, |cffffffff/probe chat|r (toggle), " ..
        "|cffffffff/probe sound|r, |cffffffff/probe slots TC_S001|r, |cffffffff/probe log|r")
    out("log flush: |cffffffff/probe fill [KB]|r, |cffffffff/probe auto|r, |cffffffff/probe hide|r")
    out("start with /probe api, then /probe chat on and type in party")
  end
end

out("loaded — type |cffffffff/probe api|r for the client surface, |cffffffff/probe|r for help")
