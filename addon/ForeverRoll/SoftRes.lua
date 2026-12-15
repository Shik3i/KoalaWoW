local _, Addon = ...

-- C12: the soft reserve list. A CSV export (softres.it and the usual variants) is read into "item -> players who reserved
-- it" and shown as a hint on the loot cards; in a raid roll (C10) it limits the round to the players who reserved the item.
--   * the list is the player's own data (ForeverRollDB.softres): not part of the history, not part of a profile; no limit,
--     prune or "clear history" touches it. A new import, a deletion and the removal of one item can be undone
--   * the names stay as they were imported. Who they are is worked out against the current group, again and again:
--     a name that fits two members is "ambiguous" and belongs to nobody. Nothing is ever guessed
--   * nothing here rolls, passes or writes into a chat. A card shows a hint; the buttons and the keys are not touched
-- Plain Lua 5.1: no bit operators, no integer division, no utf8 library.
local type, tostring, tonumber, pairs, ipairs, next = type, tostring, tonumber, pairs, ipairs, next
local find, sub, byte, char, gsub, lower, match = string.find, string.sub, string.byte, string.char, string.gsub, string.lower, string.match
local concat, sort = table.concat, table.sort
local floor, max = math.floor, math.max

local SoftRes = { version = 0 }
Addon.SoftRes = SoftRes

-- limits: what is bigger is refused with a message, never cut off silently
local MAX_BYTES = 262144 -- the whole text
local MAX_ROWS = 1500    -- data rows (a 40 player raid with ten reservations each is 400)
local MAX_QUOTED = 400   -- a quoted field is never longer: a lost closing quote must not swallow the rest of the text
local MAX_NAME = 48
local MAX_ITEM_NAME = 80
local MAX_ID_DIGITS = 7
local AGE_WARN = 86400   -- a list older than 24 hours gets a note
local CARD_NAME_BYTES = 44
SoftRes.MAX_BYTES, SoftRes.MAX_ROWS, SoftRes.AGE_WARN = MAX_BYTES, MAX_ROWS, AGE_WARN

-- ---------------------------------------------------------------------------------------------------
-- text: foreign text is cleaned before it is stored or shown (it ends up on cards and perhaps in the chat)
-- ---------------------------------------------------------------------------------------------------
local function Cont(s, i, n)
    for k = 1, n do
        local c = byte(s, i + k)
        if not c or c < 128 or c > 191 then return false end
    end
    return true
end

-- Never a pipe (it starts an escape sequence in the client), no control character, no invalid UTF-8, no zero-width or
-- direction-changing character; runs of blanks become one; at most maxBytes (cut at a character border).
-- Returns the text and whether it had to be shortened.
local function CleanText(s, maxBytes)
    if type(s) ~= "string" then return "", false end
    if find(s, "|", 1, true) then
        -- whole escape sequences go first (colours, links, textures), so that no half of one stays behind
        s = gsub(s, "|c%x%x%x%x%x%x%x%x", "")
        s = gsub(s, "|cn[%w_]+:", "")
        s = gsub(s, "|H[^|]*|h", "")
        s = gsub(s, "|[TAK][^|]*|[takK]", "")
        s = gsub(s, "|[hrn]", "")
    end
    if find(s, "[^ -{}-~]") then
        local out, n, i, len = {}, 0, 1, #s
        while i <= len do
            local b = byte(s, i)
            local piece, step = nil, 1
            if b < 128 then
                if b == 124 then piece = ""
                elseif b == 9 or b == 10 or b == 11 or b == 12 or b == 13 then piece = " "
                elseif b < 32 or b == 127 then piece = ""
                else piece = char(b) end
            elseif b >= 194 and b <= 223 then
                if Cont(s, i, 1) then
                    step = 2
                    if b == 194 and byte(s, i + 1) <= 160 then piece = " " else piece = sub(s, i, i + 1) end
                end
            elseif b >= 224 and b <= 239 then
                if Cont(s, i, 2) then
                    local b2, b3 = byte(s, i + 1), byte(s, i + 2)
                    if (b == 224 and b2 < 160) or (b == 237 and b2 > 159) then
                        piece = nil -- overlong form or surrogate
                    else
                        step, piece = 3, sub(s, i, i + 2)
                        if b == 226 and b2 == 128 and (b3 == 168 or b3 == 169) then
                            piece = " " -- line and paragraph separator
                        elseif (b == 226 and b2 == 128 and ((b3 >= 139 and b3 <= 143) or (b3 >= 170 and b3 <= 174)))
                            or (b == 226 and b2 == 129 and ((b3 >= 160 and b3 <= 164) or (b3 >= 166 and b3 <= 169)))
                            or (b == 239 and b2 == 187 and b3 == 191) then
                            piece = "" -- zero width, direction marks and overrides, the byte order mark
                        end
                    end
                end
            elseif b >= 240 and b <= 244 then
                if Cont(s, i, 3) then
                    local b2 = byte(s, i + 1)
                    if not ((b == 240 and b2 < 144) or (b == 244 and b2 > 143)) then
                        step, piece = 4, sub(s, i, i + 3)
                    end
                end
            end
            if piece then n = n + 1 out[n] = piece end
            i = i + step
        end
        s = concat(out)
    end
    s = gsub(gsub(gsub(s, "%s+", " "), "^ ", ""), " $", "")
    local cut = false
    if #s > maxBytes then
        cut = true
        s = sub(s, 1, maxBytes)
        local i, k = #s, 0
        while i > 0 and k < 3 and byte(s, i) >= 128 and byte(s, i) < 192 do i, k = i - 1, k + 1 end
        if i > 0 and byte(s, i) >= 192 then
            local b = byte(s, i)
            local need = (b >= 240 and 4) or (b >= 224 and 3) or 2
            if #s - i + 1 < need then s = sub(s, 1, i - 1) end
        end
        s = gsub(s, " $", "")
    end
    return s, cut
end
SoftRes.CleanText = CleanText

-- lower case that also knows the umlauts and the other letters of Latin-1 and Latin Extended-A (string.lower leaves
-- every byte above 127 alone): "ÄRGER" and "ärger" are one name
local function LowerCP(cp)
    if cp >= 0xC0 and cp <= 0xDE and cp ~= 0xD7 then return cp + 32 end
    if cp >= 0x100 and cp <= 0x137 and cp ~= 0x130 then return cp % 2 == 0 and cp + 1 or cp end
    if cp >= 0x139 and cp <= 0x148 then return cp % 2 == 1 and cp + 1 or cp end
    if cp >= 0x14A and cp <= 0x177 then return cp % 2 == 0 and cp + 1 or cp end
    if cp == 0x178 then return 0xFF end
    if cp >= 0x179 and cp <= 0x17E then return cp % 2 == 1 and cp + 1 or cp end
    return cp
end

local function FoldPair(a, b)
    local cp = (byte(a) - 192) * 64 + (byte(b) - 128)
    local lo = LowerCP(cp)
    if lo == cp then return nil end
    return char(192 + floor(lo / 64), 128 + lo % 64)
end

local function Fold(s)
    s = lower(s)
    if find(s, "[\194-\197]") then s = gsub(s, "([\194-\197])([\128-\191])", FoldPair) end
    return s
end
SoftRes.Fold = Fold

-- one spelling of a player name for comparing: folded, blanks collapsed; on Forever the surname separator is a blank
local function Canon(name)
    local c = Fold(name)
    if Addon.GetSurnameSeparator() then c = gsub(c, "%-", " ") end
    return (gsub(gsub(gsub(c, "%s+", " "), "^ ", ""), " $", ""))
end

-- ---------------------------------------------------------------------------------------------------
-- the parser: text in, report out (pure: no group, no saved data)
-- ---------------------------------------------------------------------------------------------------
local DELIMS = { { ",", 44 }, { ";", 59 }, { "\t", 9 } } -- the order is the preference on a tie

-- the order is the preference: a plain "ID" may be a running number, so it only counts when nothing says "item id"
local ID_COLS = { "itemid", "itemnr", "itemnumber", "itemno", "id" }
local ITEM_COLS = { item = true, itemname = true, itemtitle = true, gegenstand = true }
local PLAYER_COLS = { "player", "playername", "character", "charactername", "charname", "char", "attendee", "raider", "spieler", "spielername", "teilnehmer", "name" }

local function Fail(err, a, b)
    return { ok = false, err = err, errA = a, errB = b, records = 0, accepted = 0, dups = 0, rejected = 0, blanks = 0, cut = 0, notTaken = {}, items = {}, itemCount = 0, playerCount = 0 }
end

-- one record from `pos` on. Returns fields, next position | nil, next position, reason when the record is unusable (the
-- next position is then the start of the next physical line, so one damaged line never takes the rest with it)
local function ReadRecord(text, pos, len, delimByte, delimPat)
    local fields, n = {}, 0
    local i = pos
    while true do
        local k = i
        while byte(text, k) == 32 do k = k + 1 end
        if byte(text, k) == 34 then
            local j, parts, closed, np = k + 1, {}, false, 0
            while true do
                local q = find(text, '"', j, true)
                if not q then return nil, (find(text, "\n", pos, true) or len) + 1, "QUOTE" end
                if q - k > MAX_QUOTED then return nil, (find(text, "\n", pos, true) or len) + 1, "FIELD" end
                np = np + 1
                if byte(text, q + 1) == 34 then
                    parts[np] = sub(text, j, q)
                    j = q + 2
                else
                    parts[np] = sub(text, j, q - 1)
                    j = q + 1
                    closed = true
                    break
                end
            end
            local v = concat(parts)
            while byte(text, j) == 32 do j = j + 1 end
            local c = byte(text, j)
            n = n + 1 fields[n] = v
            if c == nil then return fields, len + 1 end
            if c == 10 then return fields, j + 1 end
            if c ~= delimByte then
                -- a field that ran over line ends and then did not end properly: the quotes do not match
                return nil, (find(text, "\n", pos, true) or len) + 1, find(v, "\n", 1, true) and "QUOTE" or "JUNK"
            end
            i = j + 1
        else
            local e = find(text, delimPat, i)
            if not e then
                n = n + 1 fields[n] = sub(text, i)
                return fields, len + 1
            end
            n = n + 1 fields[n] = sub(text, i, e - 1)
            if byte(text, e) == 10 then return fields, e + 1 end
            i = e + 1
        end
    end
end

local function ColKey(cell)
    local c = Fold((CleanText(cell, 40)))
    return (gsub(c, "[^%w]", ""))
end

-- which columns hold what; nil when the line is not a header at all
local function MapHeader(fields)
    local cols, players, ids = {}, {}, {}
    local any = false
    for idx, cell in ipairs(fields) do
        local k = ColKey(cell)
        if ITEM_COLS[k] then
            if not cols.item then cols.item = idx end
            any = true
        else
            for _, c in ipairs(ID_COLS) do
                if k == c then
                    if not ids[c] then ids[c] = idx end
                    any = true
                end
            end
            for _, p in ipairs(PLAYER_COLS) do
                if k == p then
                    if not players[p] then players[p] = idx end
                    any = true
                end
            end
        end
    end
    for _, c in ipairs(ID_COLS) do
        if ids[c] then cols.id = ids[c] break end
    end
    for _, p in ipairs(PLAYER_COLS) do
        if players[p] then cols.player = players[p] break end
    end
    return any and cols or nil
end

-- text: the pasted CSV. Result: ok, records (= accepted + dups + #rejected), blanks, notTaken = { {line, kind = "REJ" | "DUP",
-- key, a} }, items = { [itemID] = { name, res = { {name, n} } } }, itemCount, playerCount; or ok = false with err.
function SoftRes.Parse(text)
    if type(text) ~= "string" then text = "" end
    if #text > MAX_BYTES then return Fail("TOOBIG", #text, MAX_BYTES) end
    if sub(text, 1, 3) == "\239\187\191" then text = sub(text, 4) end
    text = gsub(gsub(text, "\r\n", "\n"), "\r", "\n")
    if not find(text, "%S") then return Fail("EMPTY") end
    local len = #text

    -- the delimiter: what the first line has most often outside of quotes; Excel's "sep=;" line says it outright
    local pos, line = 1, 1
    local delim
    while pos <= len do
        local eol = find(text, "\n", pos, true) or (len + 1)
        local l = sub(text, pos, eol - 1)
        if find(l, "%S") then
            local s = match(l, "^%s*[Ss][Ee][Pp]=(.)%s*$")
            if s then
                for _, d in ipairs(DELIMS) do if d[1] == s then delim = d end end
                pos, line = eol + 1, line + 1
            end
            break
        end
        pos, line = eol + 1, line + 1
    end
    if not delim then
        local eol = find(text, "\n", pos, true) or (len + 1)
        local l = sub(text, pos, math.min(eol - 1, pos + 4000))
        local counts = { 0, 0, 0 }
        local inQ = false
        for i = 1, #l do
            local b = byte(l, i)
            if b == 34 then inQ = not inQ
            elseif not inQ then
                for di, d in ipairs(DELIMS) do if b == d[2] then counts[di] = counts[di] + 1 end end
            end
        end
        local best = 0
        for di, d in ipairs(DELIMS) do
            if counts[di] > best then best, delim = counts[di], d end
        end
        if not delim then return Fail("FORMAT") end
    end
    local delimByte, delimPat = delim[2], "[" .. delim[1] .. "\n]"

    local r = { ok = true, records = 0, accepted = 0, dups = 0, blanks = 0, cut = 0, notTaken = {}, items = {}, delimiter = delim[1] }
    local cols
    local seen, players = {}, {}
    local playerCount, itemCount = 0, 0
    local function Reject(ln, key, a) r.notTaken[#r.notTaken + 1] = { line = ln, kind = "REJ", key = key, a = a } end

    while pos <= len do
        local fields, nextPos, bad = ReadRecord(text, pos, len, delimByte, delimPat)
        local ln = line
        local _, nl = gsub(sub(text, pos, nextPos - 1), "\n", "")
        line = line + max(1, nl)
        pos = nextPos
        local blank = false
        if fields then
            blank = true
            for _, f in ipairs(fields) do
                if find(f, "%S") then blank = false break end
            end
        end
        if blank then
            r.blanks = r.blanks + 1
        else
            local isHeader = false
            if not cols then
                -- the first record that is not blank is the header (or, without one, already the first data row)
                if not fields then return Fail("NOHEADER") end
                cols = MapHeader(fields)
                if cols then
                    isHeader = true
                    if not cols.id then return Fail("NOID") end
                    if not cols.player then return Fail("NOPLAYER") end
                else
                    local first = CleanText(fields[1] or "", 40)
                    if find(first, "^%d+$") and #fields >= 2 then
                        cols = { id = 1, player = 2, simple = true }
                        r.simple = true
                    else
                        return Fail("NOHEADER")
                    end
                end
            end
            if not isHeader then
                r.records = r.records + 1
                if r.records > MAX_ROWS then return Fail("TOOMANY", MAX_ROWS) end
                if not fields then
                    Reject(ln, bad == "QUOTE" and "QUOTE" or (bad == "FIELD" and "FIELD" or "JUNK"))
                elseif #fields < max(cols.id, cols.player) then
                    Reject(ln, "COLS")
                elseif max(#(fields[cols.id] or ""), #(fields[cols.player] or "")) > MAX_QUOTED then
                    Reject(ln, "FIELD")
                else
                    local idText = CleanText(fields[cols.id] or "", 40)
                    local idDigits = match(idText, "^%d+$") or match(idText, "^[Ii][Tt][Ee][Mm]:(%d+)$")
                    idDigits = idDigits and gsub(idDigits, "^0+", "")
                    local id = idDigits and idDigits ~= "" and #idDigits <= MAX_ID_DIGITS and tonumber(idDigits) or nil
                    local name = CleanText(fields[cols.player] or "", MAX_NAME + 1)
                    if idText == "" then
                        Reject(ln, "ID_MISSING")
                    elseif not id or id < 1 then
                        Reject(ln, "ID_BAD", (CleanText(idText, 16)))
                    elseif name == "" then
                        Reject(ln, "NAME_MISSING")
                    elseif #name > MAX_NAME then
                        Reject(ln, "NAME_LONG")
                    else
                        local item = r.items[id]
                        local canon = Canon(name)
                        if not item then
                            local itemName, cut = "", false
                            if cols.item and fields[cols.item] then
                                itemName, cut = CleanText(sub(fields[cols.item], 1, MAX_QUOTED), MAX_ITEM_NAME)
                            end
                            if cut then r.cut = r.cut + 1 end
                            item = { name = itemName, res = {} }
                            r.items[id] = item
                            seen[id] = {}
                            itemCount = itemCount + 1
                        end
                        local again = seen[id][canon]
                        if again then
                            -- the same player reserved the same item once more: the reservation counts once
                            again.n = again.n + 1
                            r.dups = r.dups + 1
                            r.notTaken[#r.notTaken + 1] = { line = ln, kind = "DUP", key = "DUP", a = name, b = item.name ~= "" and item.name or ("item:" .. id) }
                        else
                            local e = { name = name, n = 1 }
                            item.res[#item.res + 1] = e
                            seen[id][canon] = e
                            r.accepted = r.accepted + 1
                            if not players[canon] then players[canon] = true playerCount = playerCount + 1 end
                        end
                    end
                end
            end
        end
    end
    if not cols then return Fail("EMPTY") end
    r.itemCount, r.playerCount = itemCount, playerCount
    local rejected = 0
    for _, n in ipairs(r.notTaken) do
        if n.kind == "REJ" then rejected = rejected + 1 end
    end
    r.rejected = rejected
    if r.accepted == 0 then
        r.ok, r.err = false, "NOROWS"
    end
    return r
end

-- ---------------------------------------------------------------------------------------------------
-- the saved list
-- ---------------------------------------------------------------------------------------------------
-- ForeverRollDB.softres = { importedAt, stats = { records, accepted, dups, rejected },
--                           items = { [itemID] = { name, res = { { name, n } } } } }
-- Everything read from it is checked: a damaged field is skipped, never an error.
local function Data()
    local d = ForeverRollDB and ForeverRollDB.softres
    if type(d) ~= "table" or type(d.items) ~= "table" then return nil end
    return d
end

local function Entries(itemID)
    local out = {}
    local d = Data()
    local it = d and itemID and d.items[itemID]
    if type(it) ~= "table" or type(it.res) ~= "table" then return out end
    for _, e in ipairs(it.res) do
        if type(e) == "table" and type(e.name) == "string" and e.name ~= "" then out[#out + 1] = e end
    end
    return out
end

function SoftRes:Has() return Data() ~= nil and next(Data().items) ~= nil end

function SoftRes:ImportedAt()
    local d = Data()
    local at = d and d.importedAt
    -- a damaged value (text, NaN, a number no date can show) is no date
    if type(at) ~= "number" or at ~= at or at < 0 or at > 4102444800 then return nil end
    return floor(at)
end

-- seconds since the import, nil when it is not known
function SoftRes:Age()
    local at = self:ImportedAt()
    if not at or not time then return nil end
    return max(0, time() - at)
end

function SoftRes:IsOld()
    local age = self:Age()
    return age ~= nil and age >= AGE_WARN
end

-- once per list and session: the chat says that the list is old (called where a reservation is about to matter)
function SoftRes:WarnIfOld()
    if not self:IsOld() then return end
    local at = self:ImportedAt()
    if self.warnedAt == at then return end
    self.warnedAt = at
    Addon:Print(Addon:L("SR_WARN_OLD", Addon:FormatTimestamp(at)))
end

-- { items, reservations } of the saved list
function SoftRes:Counts()
    local d = Data()
    local items, res = 0, 0
    if d then
        for id in pairs(d.items) do
            if type(id) == "number" then
                local n = #Entries(id)
                if n > 0 then items, res = items + 1, res + n end
            end
        end
    end
    return items, res
end

-- ---------------------------------------------------------------------------------------------------
-- the group: who the imported names are right now
-- ---------------------------------------------------------------------------------------------------
local function NormRealm(realm)
    if type(realm) ~= "string" then return "" end
    realm = Fold((gsub(realm, "%s", "")))
    if realm == "" then return "" end
    local own = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
    own = Fold((gsub(tostring(own), "%s", "")))
    return realm == own and "" or realm
end

local function Push(t, k, v)
    local l = t[k]
    if not l then l = {} t[k] = l end
    l[#l + 1] = v
end

-- every member of the group once (the own character included, also alone), indexed for the lookups below.
-- The index is built once per roster change and reused: a raid round asks it for every roll of a player who did not
-- reserve the item, and building it walks the whole group (up to 40 units) every time.
local indexCache, indexMembers

local function BuildIndex()
    local idx = { list = {}, byCanon = {}, byFirst = {}, byName = {} }
    local forever = Addon.GetSurnameSeparator() ~= nil
    local seen = {}
    local R = Addon.RaidRoll
    local function add(unit)
        local key = R and R.UnitKey and R.UnitKey(unit)
        if not key or seen[key] then return end
        seen[key] = true
        local m = { unit = unit, key = key, own = unit == "player" }
        if forever then
            local full = Addon:GetUnitNameSafe(unit) or ""
            m.full = CleanText(full, 64)
            m.canon = Canon(full)
            m.first = match(m.canon, "^(%S+)") or m.canon
            Push(idx.byCanon, m.canon, m)
            Push(idx.byFirst, m.first, m)
        else
            local name, realm = UnitName(unit)
            name, realm = Addon.SafeRead(name), Addon.SafeRead(realm)
            if type(name) ~= "string" or name == "" then return end
            m.name = CleanText(name, 64)
            m.realm = NormRealm(realm)
            m.full = m.realm == "" and m.name or (m.name .. "-" .. CleanText((gsub(realm, "%s", "")), 32))
            Push(idx.byName, Fold(m.name), m)
        end
        idx.list[#idx.list + 1] = m
    end
    add("player")
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do add("raid" .. i) end
    else
        for i = 1, 4 do add("party" .. i) end
    end
    return idx
end

-- the index of this moment, for the hot path only (a round asks it per unreserved roll). A roster change throws it
-- away (OnGroupChanged), and so does a changed member count, in case an event was missed. The window and the cards keep
-- building their own: a name the client learns later must show up there without a roster event.
local function GroupIndex()
    local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
    if not indexCache or indexMembers ~= n then
        indexCache, indexMembers = BuildIndex(), n
    end
    return indexCache
end

-- "OK", member | "AMBIG" | "ABSENT" for one imported name
local function Match(idx, name)
    local cands
    if Addon.GetSurnameSeparator() then
        local c = Canon(name)
        if c == "" then return "ABSENT" end
        if find(c, " ", 1, true) then
            cands = idx.byCanon[c]
        else
            cands = idx.byFirst[c] -- a bare first name: only when exactly one member has it
        end
    else
        local base, realm = match(name, "^(.-)%-([^%-]+)$")
        if not base or base == "" then base, realm = name, nil end
        local list = idx.byName[Fold(base)]
        if list and realm then
            local want, found = NormRealm(realm), {}
            for _, m in ipairs(list) do
                if m.realm == want then found[#found + 1] = m end
            end
            list = found
        end
        cands = list
    end
    if not cands or #cands == 0 then return "ABSENT" end
    if #cands > 1 then return "AMBIG" end
    return "OK", cands[1]
end

-- entries -> { matched = { member }, ambiguous = { name }, absent = { name }, own = bool }. Two entries that are the same
-- member count once.
function SoftRes:Resolve(entries, idx)
    idx = idx or BuildIndex()
    local view = { matched = {}, ambiguous = {}, absent = {}, own = false }
    local seen, seenName = {}, {}
    for _, e in ipairs(entries) do
        local status, m = Match(idx, e.name)
        if status == "OK" then
            if not seen[m.key] then
                seen[m.key] = true
                view.matched[#view.matched + 1] = m
                if m.own then view.own = true end
            end
        else
            local shown = CleanText(e.name, MAX_NAME)
            local k = Canon(shown)
            if not seenName[k] then
                seenName[k] = true
                local into = status == "AMBIG" and view.ambiguous or view.absent
                into[#into + 1] = shown
            end
        end
    end
    return view
end

function SoftRes:ItemName(id)
    local d = Data()
    local it = d and d.items[id]
    local name = type(it) == "table" and type(it.name) == "string" and it.name or ""
    return name ~= "" and name or ("item:" .. tostring(id))
end

-- a short list of names that fits into `budget` bytes, then "+N" for the rest (always at least one name)
function SoftRes.NameList(names, budget)
    local shown, used = {}, 0
    for i, n in ipairs(names) do
        if i > 1 and used + #n + 2 > budget then break end
        shown[#shown + 1] = n
        used = used + #n + 2
    end
    local text = concat(shown, ", ")
    if #names > #shown then text = text .. " +" .. (#names - #shown) end
    return text
end

-- ---------------------------------------------------------------------------------------------------
-- what the cards say
-- ---------------------------------------------------------------------------------------------------
-- The hint on the card of a loot roll: { text, own } or nil (no list, no reservation, switched off, nobody known).
-- Computed from the group of this moment, so a change of the group changes it (see OnGroupChanged).
function SoftRes:CardInfo(itemID)
    if not itemID or not Addon:GetConfig().softResShow then return nil end
    local entries = Entries(itemID)
    if #entries == 0 then return nil end
    local view = self:Resolve(entries)
    if #view.matched == 0 and #view.ambiguous == 0 then return nil end
    local names = {}
    if view.own then names[1] = Addon:L("SR_YOU") end
    for _, m in ipairs(view.matched) do
        if not m.own then names[#names + 1] = m.full end
    end
    local text
    if #names > 0 then text = Addon:L("SR_CARD", SoftRes.NameList(names, CARD_NAME_BYTES)) end
    if #view.ambiguous > 0 then
        local amb = Addon:L("SR_CARD_AMBIG", SoftRes.NameList(view.ambiguous, 28))
        text = text and (text .. "  |  " .. amb) or amb
    end
    local color = view.own and "|cff34d399" or "|cffcbd5e1"
    return { text = color .. text .. "|r", own = view.own, matched = #view.matched, ambiguous = #view.ambiguous }
end

-- the state of the list for one raid round, taken once when the round starts (the round keeps it, whatever happens to the
-- list or the group meanwhile). nil: no list, or nobody reserved this item. Otherwise
--   state APPLIED: only the rolls of `keys` count; names says who
--   NOBODY: nobody who reserved it is in the group; AMBIG: a name fits two members; NOLINK: the item came as text
function SoftRes:Freeze(itemID)
    if not Data() or not self:Has() then return nil end
    if not itemID then return { state = "NOLINK" } end
    local entries = Entries(itemID)
    if #entries == 0 then return nil end
    local view = self:Resolve(entries)
    local frozen = {}
    for i, e in ipairs(entries) do frozen[i] = { name = e.name } end
    local sr = { itemID = itemID, entries = frozen, keys = {}, names = {}, ambiguous = view.ambiguous, total = #entries }
    if #view.ambiguous > 0 then
        sr.state = "AMBIG"
    elseif #view.matched == 0 then
        sr.state = "NOBODY"
    else
        sr.state = "APPLIED"
        for _, m in ipairs(view.matched) do
            sr.keys[m.key] = true
            sr.names[#sr.names + 1] = m.full
        end
    end
    return sr
end

-- somebody rolls who was not matched when the round started: perhaps a player of the frozen list who joined the group (or
-- whose name the client did not know yet). True when the player reserved the item; the list of the round does not change.
function SoftRes:LateMatch(sr, key)
    local idx = GroupIndex()
    for _, e in ipairs(sr.entries or {}) do
        local status, m = Match(idx, e.name)
        if status == "OK" and m.key == key then
            sr.keys[key] = true
            sr.names[#sr.names + 1] = m.full
            return true
        end
    end
    return false
end

-- the suffix of the announcement: " Reserved only: A, B +2", as much as fits into `room` bytes ("" when nothing does)
function SoftRes.ChatSuffix(names, room)
    local best = ""
    for k = 1, #names do
        local list = concat(names, ", ", 1, k) .. (k < #names and (" +" .. (#names - k)) or "")
        local cand = " " .. Addon:L("SR_RAID_CHAT", list)
        if #cand <= room then best = cand end
    end
    if best == "" then
        local short = " " .. Addon:L("SR_RAID_CHAT_SHORT")
        if #short <= room then best = short end
    end
    return best
end

-- ---------------------------------------------------------------------------------------------------
-- changing the list (every change can be undone with the history's undo)
-- ---------------------------------------------------------------------------------------------------
local function PushUndo(old)
    if Addon.History then Addon.History:PushOp({ kind = "SR", old = old }) end
end

-- the open loot cards say what the list says now; the window shows it, too
function SoftRes:RefreshCards()
    local engine = Addon.RollEngine
    if not engine or not Addon.RollStageUI then return end
    for _, session in pairs(engine.activeItemRolls or {}) do
        if session.itemID and not session.settled then Addon.RollStageUI:UpdateCard(session, nil) end
    end
end

function SoftRes:Changed()
    self.version = self.version + 1
    self:RefreshCards()
    if Addon.SoftResUI and Addon.SoftResUI.Refresh then Addon.SoftResUI:Refresh() end
end

-- the group changed: the names are matched again (nothing stored changes)
function SoftRes:OnGroupChanged()
    indexCache, indexMembers = nil, nil -- the cached index of the group is stale
    if not Data() then return end
    self:RefreshCards()
    if Addon.SoftResUI and Addon.SoftResUI.Refresh then Addon.SoftResUI:Refresh() end
end

-- parsed: the result of SoftRes.Parse (ok). The old list stays reachable through the undo.
function SoftRes:Apply(parsed)
    if type(parsed) ~= "table" or not parsed.ok or type(parsed.items) ~= "table" then return false end
    Addon:EnsureDB()
    local items = {}
    for id, it in pairs(parsed.items) do
        local res = {}
        for _, e in ipairs(it.res) do res[#res + 1] = { name = e.name, n = e.n } end
        if #res > 0 then items[id] = { name = it.name, res = res } end
    end
    if next(items) == nil then return false end
    PushUndo(ForeverRollDB.softres)
    ForeverRollDB.softres = {
        importedAt = time and time() or 0,
        stats = { records = parsed.records, accepted = parsed.accepted, dups = parsed.dups, rejected = parsed.rejected },
        items = items,
    }
    self.warnedAt = nil
    self:Changed()
    return true
end

-- the whole list goes (false: there was none)
function SoftRes:Clear()
    Addon:EnsureDB()
    local old = ForeverRollDB.softres
    if old == nil then return false end
    PushUndo(old)
    ForeverRollDB.softres = nil
    self:Changed()
    return true
end

-- the reservations of one item go; itemID is the stored key, never a displayed name
function SoftRes:RemoveItem(itemID)
    local d = Data()
    itemID = tonumber(itemID)
    if not d or not itemID or d.items[itemID] == nil then return false end
    local items = {}
    for k, v in pairs(d.items) do
        if k ~= itemID then items[k] = v end
    end
    local new = {}
    for k, v in pairs(d) do new[k] = v end
    new.items = items
    PushUndo(d)
    ForeverRollDB.softres = next(items) ~= nil and new or nil
    self:Changed()
    return true
end

-- undo of any change (called by History:Undo): `old` is the list as it was, nil for none
function SoftRes:Restore(old)
    Addon:EnsureDB()
    ForeverRollDB.softres = old
    self.warnedAt = nil
    self:Changed()
end

-- ---------------------------------------------------------------------------------------------------
-- the list as the window shows it
-- ---------------------------------------------------------------------------------------------------
-- sorted by item name; needle (optional) matches item name, item id and player names (case and umlauts do not matter).
-- Each row: { id, name, res = { { name, status = "OK" | "AMBIG" | "ABSENT", shown } } }
function SoftRes:BuildList(needle)
    local d = Data()
    local rows = {}
    if not d then return rows, 0 end
    needle = needle and Fold(CleanText(needle, 60)) or ""
    local idx = BuildIndex()
    for id in pairs(d.items) do
        if type(id) == "number" then
            local entries = Entries(id)
            if #entries > 0 then
                local name = self:ItemName(id)
                local hit = needle == "" or find(Fold(name), needle, 1, true) or tostring(id) == needle
                local res = {}
                for _, e in ipairs(entries) do
                    local status, m = Match(idx, e.name)
                    local shown = CleanText(e.name, MAX_NAME)
                    res[#res + 1] = { name = shown, status = status, member = m and m.full or nil }
                    if not hit and find(Fold(shown), needle, 1, true) then hit = true end
                end
                if hit then rows[#rows + 1] = { id = id, name = name, sort = Fold(name), res = res } end
            end
        end
    end
    sort(rows, function(a, b)
        if a.sort ~= b.sort then return a.sort < b.sort end
        return a.id < b.id
    end)
    return rows
end

-- how many of the given names are in the group / not / ambiguous (the names themselves for the ambiguous ones)
function SoftRes:MatchNames(names)
    local idx = BuildIndex()
    local inGroup, absent, ambiguous = 0, 0, {}
    for _, n in ipairs(names) do
        local status = Match(idx, n)
        if status == "OK" then inGroup = inGroup + 1
        elseif status == "AMBIG" then ambiguous[#ambiguous + 1] = n
        else absent = absent + 1 end
    end
    return inGroup, absent, ambiguous
end

-- all distinct player names of a parse result / of the saved list
function SoftRes.PlayerNames(items)
    local seen, out = {}, {}
    for _, it in pairs(items or {}) do
        for _, e in ipairs(type(it) == "table" and type(it.res) == "table" and it.res or {}) do
            if type(e) == "table" and type(e.name) == "string" then
                local k = Canon(e.name)
                if not seen[k] then seen[k] = true out[#out + 1] = e.name end
            end
        end
    end
    sort(out)
    return out
end

function SoftRes:Slash(arg)
    arg = Fold(strtrim(arg or ""))
    if arg == "clear" or arg == "delete" or arg == "löschen" then
        Addon:Print(Addon:L(self:Clear() and "SR_CLEARED_UNDO" or "SR_NONE"))
        return
    end
    if Addon.SoftResUI then Addon.SoftResUI:Show("IMPORT") end
end
