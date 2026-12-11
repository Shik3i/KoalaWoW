local _, Addon = ...

-- C6: the debt book. A note between players: who owes whom how much. Nothing here trades, fills a gold field or
-- writes into a chat; amounts are whole copper; the player types every entry (slash command) or clicks "note the
-- debt" on a finished duel card. Open debts are never removed automatically: not by the history limits, not by
-- "clear history". Settle, delete and undo work like in the history.
local tinsert, tremove, ipairs = table.insert, table.remove, ipairs

local Ledger = {}
Addon.Ledger = Ledger

local MAX_COPPER = 1000000000000

local function Clean(text, maxLen)
    text = tostring(text or ""):gsub("[%c|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if #text <= maxLen then return text end
    return (text:sub(1, maxLen):gsub("[\194-\244][\128-\191]*$", "")) -- never half of an umlaut
end

function Ledger:All()
    Addon:EnsureDB()
    return ForeverRollDB.ledger
end

-- dir: "OWED_TO_ME" (they owe me) | "I_OWE"
function Ledger:Add(who, copper, dir, note)
    Addon:EnsureDB()
    who = Clean(who, 40)
    copper = tonumber(copper)
    if who == "" or not copper or copper < 1 or copper > MAX_COPPER or copper ~= math.floor(copper) then
        return nil
    end
    if dir ~= "OWED_TO_ME" and dir ~= "I_OWE" then return nil end
    local entry = {
        id = Addon:NextId("debt"),
        who = Addon:StripRealm(who),
        amount = copper,
        dir = dir,
        note = Clean(note, 60),
        char = Addon:GetPlayerName(),
        createdAt = (time and time()) or 0,
    }
    tinsert(ForeverRollDB.ledger, 1, entry)
    self:Refresh()
    return entry
end

-- from a finished duel: the loser owes the stake to the winner (you click, nothing happens by itself)
function Ledger:NoteFromDuel(dr)
    if not dr or not dr.duel or not dr.finished or dr.aborted or not dr.loser or (dr.bet or 0) < 1 or dr.debtNoted then return nil end
    local iLost = dr.loser and Addon:IsLocalPlayer(dr.loser)
    local entry = self:Add(dr.opponent, dr.bet, iLost and "I_OWE" or "OWED_TO_ME", Addon:L("DEBT_NOTE_DUEL", dr.maxVal))
    if entry then dr.debtNoted = true end
    return entry
end

function Ledger:Settle(entry, settled)
    if not entry then return false end
    local before = entry.settledAt
    if settled then
        if before then return false end
        entry.settledAt = (time and time()) or 1
    else
        if not before then return false end
        entry.settledAt = nil
    end
    if Addon.History then Addon.History:PushOp({ kind = "DEBT_STATE", entry = entry, before = before }) end
    self:Refresh()
    return true
end

function Ledger:Delete(entry)
    for i, e in ipairs(self:All()) do
        if e == entry then
            tremove(ForeverRollDB.ledger, i)
            if Addon.History then Addon.History:PushOp({ kind = "DEBT", entry = entry, index = i }) end
            self:Refresh()
            return true
        end
    end
    return false
end

function Ledger:OpenList()
    local out = {}
    for _, e in ipairs(self:All()) do
        if not e.settledAt then out[#out + 1] = e end
    end
    return out
end

function Ledger:Describe(e)
    local key = e.dir == "I_OWE" and "DEBT_LINE_OUT" or "DEBT_LINE_IN"
    local text = Addon:L(key, e.who, Addon:FormatMoney(e.amount))
    if e.note and e.note ~= "" then text = text .. " - " .. e.note end
    return text
end

function Ledger:Refresh()
    if Addon.HistoryUI and Addon.HistoryUI.Refresh then Addon.HistoryUI:Refresh() end
end
