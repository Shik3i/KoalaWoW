local _, Addon = ...

-- The one place that writes into a group chat. The recap (C4) and the raid roll (C10) both end here, and only
-- after a click: ONE message per click, only while there is a group and the client allows chat messages.
local type = type

local GroupChat = {}
Addon.GroupChat = GroupChat

local MAX_BYTES = 255 -- the chat limit of one message
GroupChat.MAX_BYTES = MAX_BYTES

local function CharLen(b)
    if b >= 240 then return 4 elseif b >= 224 then return 3 elseif b >= 192 then return 2 end
    return 1
end

-- Never more than `limit` bytes, and the cut is always at a safe place: not inside a multi-byte character, not inside an
-- item link (|Hitem:...|h[Name]|h), not inside a colour code and never after a lone pipe. When the cut would fall into a
-- link or a colour, the text ends in front of it. What is returned never leaves a broken |-sequence behind.
function GroupChat.CutBytes(text, limit)
    if type(text) ~= "string" then return "" end
    if #text <= limit then return text end
    local n = #text
    local i, safe = 1, 0
    local color, link = false, false
    while i <= n do
        local b = text:byte(i)
        local nxt
        if b == 124 then -- the pipe starts an escape sequence
            local d = text:sub(i + 1, i + 1)
            if d == "|" then
                nxt = i + 1
            elseif d == "c" and text:find("^%x%x%x%x%x%x%x%x", i + 2) then
                nxt, color = i + 9, true
            elseif d == "c" and text:find("^n[%w_]+:", i + 2) then -- a named colour (|cnIQ4:), used by the Forever client
                local _, e = text:find("^n[%w_]+:", i + 2)
                nxt, color = e, true
            elseif d == "r" then
                nxt, color = i + 1, false
            elseif d == "H" then
                local e = text:find("|h", i + 2, true)
                if not e then break end
                nxt, link = e + 1, true
            elseif d == "h" then
                nxt, link = i + 1, false
            elseif d == "T" then
                local e = text:find("|t", i + 2, true)
                if not e then break end
                nxt = e + 1
            else
                break -- an unknown sequence or a lone pipe is never sent
            end
        else
            nxt = i + CharLen(b) - 1
            if nxt > n then nxt = n end
        end
        if nxt > limit then break end
        i = nxt + 1
        if not color and not link then safe = nxt end
    end
    return text:sub(1, safe)
end

-- NONE | LOCKED | OK | POSTED : what a send button can do right now (`posted`: this click was already used)
function GroupChat:State(posted)
    if posted then return "POSTED" end
    if not (IsInGroup and IsInGroup()) then return "NONE" end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return "LOCKED" end
    return "OK"
end

local function InstanceGroup()
    return LE_PARTY_CATEGORY_INSTANCE and IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and true or false
end

-- a raid warning needs a raid and the rights of the leader or an assistant
function GroupChat:CanWarn()
    if InstanceGroup() or not (IsInRaid and IsInRaid()) then return false end
    local lead = UnitIsGroupLeader and UnitIsGroupLeader("player")
    local assist = UnitIsGroupAssistant and UnitIsGroupAssistant("player")
    return (lead or assist) and true or false
end

function GroupChat:Channel(wantWarning)
    if wantWarning and self:CanWarn() then return "RAID_WARNING" end
    if InstanceGroup() then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    return "PARTY"
end

-- exactly one message; the caller is a button's OnClick (never a timer or an event). False when nothing was sent.
function GroupChat:Send(text, wantWarning)
    text = self.CutBytes(text, MAX_BYTES)
    if text == "" or self:State(false) ~= "OK" then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    return (pcall(send, text, self:Channel(wantWarning)))
end
