local _, Addon = ...

-- C4: the run recap. After the player has left an instance for good a card sums up the run: items, highest roll,
-- luck, value. It is shown exactly once per run and never by itself written into a chat: the button "post to group
-- chat" sends ONE message per click, and only while there is a group and the client allows chat messages.
--   * not on a ghost run (dead or ghost while leaving: the run is still on), not after /reload (nothing "left"),
--     not after a short leave (back in the same run within LEAVE_DELAY), not for a run without any entry
--   * rolls that are still open when the player leaves finish first (up to MAX_WAIT) and belong to the recap
--   * the card never takes the place of an open roll (see RollStageUI:ShowCard)
local pairs, ipairs, type, tostring, tonumber = pairs, ipairs, type, tostring, tonumber
local max = math.max

local Recap = { token = 0 }
Addon.Recap = Recap

local LEAVE_DELAY = 30  -- seconds outside before the recap is considered
local RECHECK = 5       -- seconds between two looks at rolls that are still open
local MAX_WAIT = 100    -- longest wait for open rolls (a roll lasts 60 s at most, the engine settles it after 80 s)
local MAX_BYTES = 255   -- the chat limit of one message

local function Now() return (GetTime and GetTime()) or 0 end

-- ---------------------------------------------------------------------------------------------------
-- trigger
-- ---------------------------------------------------------------------------------------------------
-- History:OnZoneOrInstanceChanged hands over the run the player is in (nil outside / in the unlogged open world)
function Recap:OnZone(run)
    local inInstance = false
    if IsInInstance then inInstance = IsInInstance() and true or false end
    if inInstance and run and (run.instanceID or 0) ~= 0 then
        local before = self.insideRun
        self.insideRun = run
        if before and before.id ~= run.id then
            self:Schedule(before) -- straight from one run into the next one
            return
        end
        if self.pendingRun and self.pendingRun.id == run.id then
            self.token = self.token + 1 -- back in the same run: a short leave, nothing to show
            self.pendingRun = nil
        end
        return
    end
    local left = self.insideRun
    if not left then return end -- nothing was left (after /reload the first look is already outside)
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
        return -- ghost run: the run is still on, the player walks back
    end
    self.insideRun = nil
    self:Schedule(left)
end

function Recap:Schedule(run)
    if not run then return end
    self.token = self.token + 1
    local token = self.token
    self.pendingRun = run
    self.leftAt = Now()
    if C_Timer and C_Timer.After then
        C_Timer.After(LEAVE_DELAY, function() Recap:Check(run, token) end)
    end
end

-- rolls of this run that nobody has decided yet
function Recap:OpenRolls(run)
    local n = 0
    local engine = Addon.RollEngine
    if not engine then return 0 end
    for _, s in pairs(engine.activeItemRolls or {}) do
        if s.run == run and not s.settled and not s.isSimulated then n = n + 1 end
    end
    return n
end

function Recap:Check(run, token)
    if token ~= self.token or self.pendingRun ~= run then return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
        self.insideRun, self.pendingRun = run, nil -- died on the way out: the run is still on
        return
    end
    if self:OpenRolls(run) > 0 and Now() - (self.leftAt or 0) < MAX_WAIT then
        if C_Timer and C_Timer.After then
            C_Timer.After(RECHECK, function() Recap:Check(run, token) end)
        end
        return
    end
    self.pendingRun = nil
    self:Show(run)
end

-- ---------------------------------------------------------------------------------------------------
-- content
-- ---------------------------------------------------------------------------------------------------
local ROLLED = { NEED = true, GREED = true, DE = true }

function Recap:Build(run)
    local items, best = 0, nil
    local rolls, wins, names = {}, {}, {}
    for _, item in ipairs(run.items or {}) do
        if not item.deleted then
            items = items + 1
            for _, p in ipairs(item.participants or {}) do
                if ROLLED[p.rollType] and p.name then
                    local k = Addon:NormalizePlayerKey(p.name)
                    names[k] = names[k] or Addon:StripRealm(p.name)
                    rolls[k] = (rolls[k] or 0) + 1
                    if p.isWinner then wins[k] = (wins[k] or 0) + 1 end
                    if type(p.rollValue) == "number" and (not best or p.rollValue > best.value) then
                        best = { value = p.rollValue, name = names[k], item = item.itemName }
                    end
                end
            end
        end
    end
    local lucky, unlucky
    for k, w in pairs(wins) do
        if w >= 2 and (not lucky or w > lucky.wins or (w == lucky.wins and names[k] < lucky.name)) then
            lucky = { name = names[k], wins = w }
        end
    end
    for k, r in pairs(rolls) do
        if not wins[k] and r >= 3 and (not unlucky or r > unlucky.rolls or (r == unlucky.rolls and names[k] < unlucky.name)) then
            unlucky = { name = names[k], rolls = r }
        end
    end
    local value, priced = 0, 0
    if Addon.PriceSource and Addon.PriceSource.RunValue then value, priced = Addon.PriceSource:RunValue(run) end
    return { items = items, best = best, lucky = lucky, unlucky = unlucky, value = priced > 0 and value or nil }
end

-- the lines of the card (and the pieces of the chat text), in the language of the addon
function Recap:Lines(data)
    local lines = {}
    lines[#lines + 1] = Addon:L("RECAP_ITEMS", data.items)
    if data.best then lines[#lines + 1] = Addon:L("RECAP_BEST", data.best.value, data.best.name) end
    if data.lucky then lines[#lines + 1] = Addon:L("RECAP_LUCKY", data.lucky.name, data.lucky.wins) end
    if data.unlucky then lines[#lines + 1] = Addon:L("RECAP_UNLUCKY", data.unlucky.name, data.unlucky.rolls) end
    if data.value then lines[#lines + 1] = Addon:L("RECAP_VALUE", Addon:FormatMoney(data.value)) end
    return lines
end

-- never more than `limit` bytes and never half of a multi-byte character
function Recap.CutBytes(text, limit)
    if #text <= limit then return text end
    return (text:sub(1, limit):gsub("[\194-\244][\128-\191]*$", ""))
end

function Recap:ChatText(session)
    local text = Addon:L("RECAP_CHAT_HEAD", session.instanceName or "?") .. " " .. table.concat(self:Lines(session.recapData or { items = 0 }), "; ")
    return self.CutBytes(text, MAX_BYTES)
end

function Recap:Show(run)
    local cfg = Addon:GetConfig()
    if not cfg.showRecap or not run or run.recapShown then return nil end
    -- the place the player is in now (open world, often "off") does not matter: the recap belongs to the run
    if not cfg.enabled or Addon:ItemCardsSuppressed() or not Addon.RollStageUI then return nil end
    local data = self:Build(run)
    if data.items == 0 then return nil end
    run.recapShown = true -- exactly once per run, also over /reload (the flag is saved with the run)
    local session = {
        id = "recap_" .. tostring(run.id),
        kind = "RECAP",
        instanceName = run.instanceName,
        recapData = data,
        startedAt = (time and time()) or 0,
    }
    Addon.RollStageUI:ShowCard(session)
    Addon.RollStageUI:ScheduleAutoHide(session.id)
    return session
end

-- ---------------------------------------------------------------------------------------------------
-- the button
-- ---------------------------------------------------------------------------------------------------
-- NONE | LOCKED | OK | POSTED : what the button can do right now
function Recap:PostState(session)
    if session.posted then return "POSTED" end
    if not (IsInGroup and IsInGroup()) then return "NONE" end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return "LOCKED" end
    return "OK"
end

local function Channel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    return "PARTY"
end

-- exactly one message per click; called from the button's OnClick and nowhere else
function Recap:Post(session)
    if not session or session.kind ~= "RECAP" or self:PostState(session) ~= "OK" then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    session.posted = true -- before sending: a second click can never produce a second message
    local ok = pcall(send, self:ChatText(session), Channel())
    if not ok then session.posted = nil return false end
    return true
end
