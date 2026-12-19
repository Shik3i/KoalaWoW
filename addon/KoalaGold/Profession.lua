local _, GC = ...

-- Gold per hour of a recipe. A small panel under the profession window: the selected recipe with its profit per craft,
-- the time one craft takes (the cast time of the recipe) and the profit per hour, plus the best learned recipes by
-- profit per hour. Prices are the auction prices GoldClock already reads (TSM, Auctioneer, Auctionator); without one
-- of them nothing is shown, as a profit worked out from vendor prices alone says nothing.
-- Both profession windows are served: the Retail-style one (C_TradeSkillUI) and the Classic one (GetTradeSkill*).
-- The panel reads: it never crafts, buys or posts anything, and it does not touch the windows or the price addons' lines.
-- The one thing it starts is a search of the auction house with Auctionator, on a click of the player (a button or the
-- slash command): it asks for prices, as the shopping lists of Auctionator itself do, and decides nothing for the player.

local type, tonumber, pairs, ipairs, pcall, floor, format = type, tonumber, pairs, ipairs, pcall, math.floor, string.format
local tsort, tinsert = table.sort, table.insert

local Safe = GC.Safe
local DEFAULT_CAST = 2        -- seconds assumed when the client reports no cast time
local DEFAULT_CUT = 5         -- percent of the sale the auction house keeps
local DEFAULT_RATE = 0.25     -- TSM: recipes selling slower than this (sale rate 0 to 1) are not shown
local SCAN_MAX = 150          -- items of one search at the auction house
local SCAN_WINDOW = 600       -- seconds after a search in which the best list refreshes faster
local PRICE_SECONDS = 30      -- how long prices asked of the price addons are kept
local BOOK_DELAYS = { 4, 12, 30, 90 } -- seconds after a search at which the book reads Auctionator again
local QTYS = { 1, 5, 10, 20, 50, 100 } -- the amounts the button cycles through
local CRAFT_MAX_QTY = 9999   -- the most crafts MAX sets: the panel plans, it does not order
local STALE_DAYS = 3        -- prices older than this make the update button amber and the auction house tell
local LADDER_UNITS = 600     -- how many pieces of a listing are kept as the ladder of offers (cheapest first)
local LADDER_ROWS = 120      -- and how many rows of it are read
local BEST_MAX = 1000        -- the most crafts the "worth it up to" search goes through
local DEPTH_UNITS = 10       -- a buying price counts the cheapest this many pieces, not just the cheapest one
local DEPTH_DAYS = 7         -- a depth reading older than this is not trusted any more
local BOOK_ITEMS = 600       -- the most items the price book keeps per realm and faction (oldest seen goes first)
local GUARD_FRACTION = 0.6   -- the safe column: an Auctionator price below this share of TSM's market value is not believed
local SCAN_WAIT = 0.5         -- seconds between two looks whether the item names have arrived
local SCAN_WAIT_TRIES = 10    -- and how often it looks
local COOLDOWN_MS = 30000     -- a recipe with a longer base cooldown (a transmute, Mooncloth) has no hourly rate
local TOP_N = 5              -- rows drawn in the list
local TOP_KEEP = 200         -- entries the list keeps: sorting by a column has to choose from more than the rows on screen
local MAX_RECIPES = 1200
local POLL = 0.5
local RENDER_SECONDS = 5
local TOP_SECONDS = 30
local LINE = 13
local GREEN, RED, GREY, ACCENT = "|cff4ade80", "|cfff87171", "|cff94a3b8", "|cffffd24d"
local ORANGE = "|cfffbbf24"

local function Num(v)
    v = tonumber(Safe(v))
    if not v or v ~= v or v <= 0 then return nil end
    return v
end

local function ItemIdOf(link)
    return Num(type(link) == "string" and link:match("item:(%d+)") or nil)
end

local function Now()
    return GetTime and GetTime() or 0
end

-- ---------------------------------------------------------------------------------------------------------------------
-- prices and times
-- ---------------------------------------------------------------------------------------------------------------------
-- vendor sell price, whether the item binds when picked up (an auction price means nothing then) and its icon
local function ItemMeta(id)
    id = Num(id) -- 0 and a missing id are not items: no lookup and no load request for them
    if not id then return nil end
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name, _, _, _, _, _, _, _, _, icon, sell, _, _, bind = pcall(get, id)
    if not ok or Safe(name) == nil then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil
    end
    return Num(sell), Safe(bind) == 1, Safe(icon)
end

local function CastSeconds(spellID)
    local ms
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and type(info) == "table" then ms = Num(info.castTime) end
    end
    if not ms and GetSpellInfo then
        local ok, _, _, _, cast = pcall(GetSpellInfo, spellID) -- name, rank, icon, castTime
        if ok then ms = Num(cast) end
    end
    return ms and ms / 1000 or nil
end

local function HasCooldown(spellID)
    if GetSpellBaseCooldown then
        local ok, cd = pcall(GetSpellBaseCooldown, spellID)
        cd = ok and Num(cd) or nil
        if cd and cd > COOLDOWN_MS then return true end
    end
    local T = _G.C_TradeSkillUI
    if type(T) == "table" and type(T.GetRecipeCooldown) == "function" then
        local ok, cd = pcall(T.GetRecipeCooldown, spellID)
        if ok and Num(cd) then return true end
    end
    return false
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the two professions APIs, each giving the same plain recipe:
-- { id, name, learned, outId, outMin, outMax, reagents = { { id, n } }, castSec, cooldown, broken }
-- ---------------------------------------------------------------------------------------------------------------------
local Retail = {}

function Retail.Available()
    local T = _G.C_TradeSkillUI
    return type(T) == "table" and type(T.GetRecipeSchematic) == "function" and type(T.GetRecipeInfo) == "function"
end

function Retail.Recipe(id)
    local T = _G.C_TradeSkillUI
    local ok, info = pcall(T.GetRecipeInfo, id)
    if not ok or type(info) ~= "table" then return nil end
    local ok2, sch = pcall(T.GetRecipeSchematic, id, false)
    if not ok2 or type(sch) ~= "table" then return nil end
    local lo = Num(sch.quantityMin) or 1
    local r = { id = id, name = Safe(info.name) or "?", learned = info.learned ~= false, outId = Num(sch.outputItemID),
        outMin = lo, outMax = Num(sch.quantityMax) or lo, reagents = {} }
    local E = _G.Enum
    local basic = type(E) == "table" and type(E.CraftingReagentType) == "table" and E.CraftingReagentType.Basic or 1
    for _, slot in ipairs(type(sch.reagentSlotSchematics) == "table" and sch.reagentSlotSchematics or {}) do
        if slot.reagentType == nil or slot.reagentType == basic then
            local first = type(slot.reagents) == "table" and slot.reagents[1]
            local n, rid = Num(slot.quantityRequired), type(first) == "table" and Num(first.itemID) or nil
            if n and rid then tinsert(r.reagents, { id = rid, n = n }) else r.broken = true end
        end
    end
    -- the recipe id and the spell id are the same number on the current clients, but that is no guarantee for
    -- every one: try the recipe id first, then a spell id the record carries, then the default cast time
    local spell = Num(info.spellID) or Num(sch.spellID)
    r.castSec = CastSeconds(id) or (spell and spell ~= id and CastSeconds(spell)) or nil
    r.cooldown = HasCooldown(id) or (spell and spell ~= id and HasCooldown(spell)) or false
    -- the client can star a recipe in its own window; only the modern one knows that, and nil means "this client
    -- cannot tell" so the filter stays off instead of hiding everything
    if type(T.IsRecipeFavorite) == "function" then
        local okFav, val = pcall(T.IsRecipeFavorite, id)
        r.fav = okFav and val and true or false
    end
    return r
end

function Retail.All()
    local T = _G.C_TradeSkillUI
    local ok, ids = pcall(T.GetAllRecipeIDs)
    return ok and type(ids) == "table" and ids or {}
end

function Retail.Selected()
    local pf = _G.ProfessionsFrame
    local page = type(pf) == "table" and pf.CraftingPage
    local form = type(page) == "table" and page.SchematicForm
    if type(form) == "table" and type(form.GetRecipeInfo) == "function" then
        local ok, info = pcall(form.GetRecipeInfo, form)
        if ok and type(info) == "table" and Num(info.recipeID) then return Num(info.recipeID) end
    end
    return nil
end

-- open a recipe in the window (for a click in the best list). Returns true only when the window really shows it: the
-- client's own call is tried first, then a click on the recipe's button in the list — that is what a player does, and it
-- also works when the open call does nothing because the window is on another page.
function Retail.Select(id, name)
    local T = _G.C_TradeSkillUI
    if type(id) ~= "number" then return false end
    if type(T) == "table" and type(T.OpenRecipe) == "function" then
        pcall(T.OpenRecipe, id)
        if Retail.Selected() == id then return true end
    end
    local pf = _G.ProfessionsFrame
    local page = type(pf) == "table" and pf.CraftingPage
    local list = type(page) == "table" and page.RecipeList
    if type(list) == "table" then
        -- the buttons carry the recipe they stand for; the client pools them and rebinds them on every scroll
        for _, b in pairs(type(list.buttons) == "table" and list.buttons or {}) do
            local rid = type(b) == "table" and (tonumber(b.recipeID) or (type(b.GetRecipeID) == "function" and tonumber(b:GetRecipeID())))
            if rid == id and type(b.Click) == "function" then
                pcall(b.Click, b)
                if Retail.Selected() == id then return true end
            end
        end
    end
    return Retail.Selected() == id
end

local Classic = {}

function Classic.Available()
    return type(_G.GetTradeSkillInfo) == "function" and type(_G.GetNumTradeSkills) == "function"
end

function Classic.Recipe(i)
    local ok, name, kind = pcall(_G.GetTradeSkillInfo, i)
    if not ok or Safe(kind) == "header" or Safe(kind) == "subheader" then return nil end
    local link = _G.GetTradeSkillItemLink and Safe(_G.GetTradeSkillItemLink(i))
    local lo, hi = 1, 1
    if _G.GetTradeSkillNumMade then lo, hi = _G.GetTradeSkillNumMade(i) end
    lo = Num(lo) or 1
    local spell = _G.GetTradeSkillRecipeLink and Safe(_G.GetTradeSkillRecipeLink(i))
    spell = Num(type(spell) == "string" and spell:match("enchant:(%d+)") or nil)
    local r = { id = i, name = Safe(name) or "?", learned = true, outId = ItemIdOf(link), outMin = lo, outMax = Num(hi) or lo,
        reagents = {} }
    local n = _G.GetTradeSkillNumReagents and Num(_G.GetTradeSkillNumReagents(i)) or 0
    for j = 1, n do
        local _, _, count = _G.GetTradeSkillReagentInfo(i, j)
        local rid = ItemIdOf(_G.GetTradeSkillReagentItemLink and Safe(_G.GetTradeSkillReagentItemLink(i, j)))
        count = Num(count)
        if count and rid then tinsert(r.reagents, { id = rid, n = count }) else r.broken = true end
    end
    if spell then
        r.castSec = CastSeconds(spell)
        r.cooldown = HasCooldown(spell)
    end
    return r
end

function Classic.All()
    local list = {}
    local n = Num(_G.GetNumTradeSkills()) or 0
    for i = 1, n do list[#list + 1] = i end
    return list
end

function Classic.Select(i, name)
    if type(_G.SelectTradeSkill) ~= "function" then return false end
    -- the id is a position in the filtered list: typing in the skill window's search renumbers it, so the index a
    -- row was built with can point at another recipe by the time it is clicked. Check the name and re-resolve.
    if name and type(_G.GetTradeSkillInfo) == "function" then
        local ok, current = pcall(_G.GetTradeSkillInfo, i)
        if ok and type(current) == "string" and current ~= name then
            local n = Num(_G.GetNumTradeSkills and _G.GetNumTradeSkills()) or 0
            for idx = 1, n do
                local ok2, other = pcall(_G.GetTradeSkillInfo, idx)
                if ok2 and other == name then
                    i = idx
                    break
                end
            end
        end
    end
    local ok = pcall(_G.SelectTradeSkill, i)
    -- a recipe further down the list only gets selected once the list is scrolled to it: the window draws one page and
    -- ignores a selection it cannot show
    if ok and type(_G.GetTradeSkillSelectionIndex) == "function" then
        local selected = Num(_G.GetTradeSkillSelectionIndex())
        if selected ~= i then
            local scroll = _G.TradeSkillListScrollFrame
            if type(scroll) == "table" and type(_G.FauxScrollFrame_SetOffset) == "function" then
                local perPage = Num(_G.TRADE_SKILLS_DISPLAYED) or 8
                local offset = floor((i - 1) / perPage) * perPage
                pcall(_G.FauxScrollFrame_SetOffset, scroll, offset)
                scroll.offset = offset
                if type(_G.TradeSkillList_Update) == "function" then
                    pcall(_G.TradeSkillList_Update)
                end
                pcall(_G.SelectTradeSkill, i)
                selected = Num(_G.GetTradeSkillSelectionIndex())
            end
        end
        return selected == i
    end
    return ok
end

function Classic.Selected()
    local i = _G.GetTradeSkillSelectionIndex and Num(_G.GetTradeSkillSelectionIndex())
    return i or nil
end

-- a window of another player's linked recipes, of a guild, or an NPC crafting: not yours, nothing to rate
local function Foreign()
    local T = _G.C_TradeSkillUI
    if type(T) == "table" then
        for _, m in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
            if type(T[m]) == "function" then
                local ok, v = pcall(T[m])
                if ok and v == true then return true end
            end
        end
    end
    for _, g in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild" }) do
        if type(_G[g]) == "function" then
            local ok, v = pcall(_G[g])
            if ok and v then return true end
        end
    end
    return false
end

local function API()
    if Retail.Available() then return Retail end
    if Classic.Available() then return Classic end
    return nil
end

function GC:CraftAPI()
    return API()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- price sources: one column each. TSM, Auctionator and Auctioneer, as far as they are installed.
-- ---------------------------------------------------------------------------------------------------------------------
local SOURCES = {
    { key = "TSM", label = "TSM", hex = "7dd3fc", rgb = { 0.49, 0.83, 0.99 } },
    { key = "AUCTIONATOR", label = "Auctionator", hex = "fb923c", rgb = { 0.98, 0.57, 0.24 } },
    { key = "AUCTIONEER", label = "Auctioneer", hex = "a78bfa", rgb = { 0.65, 0.55, 0.98 } },
    -- both together: reagents at today's price of Auctionator, the result at the average sale price of TSM. Not an addon
    -- of its own: it exists when both are there.
    { key = "SAFE", labelKey = "CRAFT_SAFE", hex = "2dd4bf", rgb = { 0.18, 0.83, 0.75 }, buy = "AUCTIONATOR", sell = "TSMAVG",
        virtual = true },
}
local BY_KEY = {}
for _, s in ipairs(SOURCES) do BY_KEY[s.key] = s end
BY_KEY.TSM.rateCheck = true
BY_KEY.SAFE.rateCheck = true
BY_KEY.SAFE.guard = true

local function Label(s)
    return s.labelKey and GC:L(s.labelKey) or s.label
end
local CALLER = "KoalaGold"

local Present
function Present(key)
    if key == "TSM" then
        local api = _G.TSM_API
        return type(api) == "table" and type(api.GetCustomPriceValue) == "function"
    elseif key == "AUCTIONATOR" then
        local api = _G.Auctionator
        local v1 = type(api) == "table" and type(api.API) == "table" and api.API.v1
        return type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function"
    elseif key == "AUCTIONEER" then
        local auc = _G.AucAdvanced
        return type(auc) == "table" and type(auc.API) == "table" and type(auc.API.GetMarketValue) == "function"
    elseif key == "SAFE" then
        return Present("TSM") and Present("AUCTIONATOR")
    end
    return false
end

function GC:CraftSources()
    local list = {}
    for _, s in ipairs(SOURCES) do
        if Present(s.key) then list[#list + 1] = s end
    end
    return list
end

function GC:HasAuctionSource()
    local names = {}
    for _, s in ipairs(self:CraftSources()) do
        if not s.virtual then names[#names + 1] = s.label end
    end
    return #names > 0 and table.concat(names, " + ") or nil
end

local TSM_PRICES = { "DBMarket", "DBRegionSaleAvg" } -- today's market value of the realm, else the region's sale average
local TSM_AVERAGE = { "DBRegionSaleAvg", "DBHistorical" } -- what it sold for on average, else the realm's long-run value

local function TsmValue(source, id)
    local api = _G.TSM_API
    -- indexing a missing TSM_API throws before pcall could catch it: ask only when it is there
    if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then return nil end
    local ok, p = pcall(api.GetCustomPriceValue, source, "i:" .. id)
    return ok and Num(p) or nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the price book: what Auctionator showed for an item, kept for good with the time it was seen. Auctionator forgets a
-- price after three weeks and counts its age in whole days; the book keeps it and tells the age to the hour. Per realm
-- and faction (the auction houses differ), account-wide, only {copper, seen} per item.
-- ---------------------------------------------------------------------------------------------------------------------
local function Epoch()
    return time and time() or 0
end

local function RealmKey()
    local realm = GetRealmName and Safe(GetRealmName())
    local faction = UnitFactionGroup and Safe((UnitFactionGroup("player")))
    return tostring(realm or "?") .. "-" .. tostring(faction or "")
end

-- the table of this realm; created only when asked to
local function Book(create)
    local db = GC.db
    if type(db) ~= "table" then return nil end
    if type(db.prices) ~= "table" then
        if not create then return nil end
        db.prices = {}
    end
    local key = RealmKey()
    local book = db.prices[key]
    if type(book) ~= "table" then
        if not create then return nil end
        book = {}
        db.prices[key] = book
    end
    return book
end

local function Entry(id)
    local book = Book(false)
    local e = book and book[id]
    if type(e) == "table" and type(e[1]) == "number" and type(e[2]) == "number" and e[1] > 0 then return e end
    return nil
end

local function LiveAuctionator(id)
    local v1 = _G.Auctionator.API.v1
    local ok, p = pcall(v1.GetAuctionPriceByItemID, CALLER, id)
    p = ok and Num(p) and floor(Num(p) + 0.5) or nil
    local age
    if p and type(v1.GetAuctionAgeByItemID) == "function" then
        local okA, a = pcall(v1.GetAuctionAgeByItemID, CALLER, id)
        age = okA and tonumber(Safe(a)) or nil
        if age and (age ~= age or age < 0) then age = nil end
    end
    return p, age
end

-- the price of an item at Auctionator and when it was seen (seconds since 1970; nil when unknown). What Auctionator
-- knows now is written into the book when it is newer than what the book has; when it knows nothing (too old, a
-- cleared database) the book answers. `fresh`: the item has just been searched, so a price of today was seen now.
local watch = {} -- the items the panel has priced: only their listings are written into the book

local function AuctionatorPrice(id, fresh)
    watch[id] = true
    local p, age = LiveAuctionator(id)
    local now = Epoch()
    local e = Entry(id)
    if p and age then
        local seen = age > 0 and now - age * 86400 or now
        local book = Book(true)
        if not e then
            if book then book[id] = { p, seen } end
        elseif p ~= e[1] then
            if seen >= e[2] then e[1], e[2] = p, seen end
        elseif (fresh and age == 0) or seen - e[2] > 86400 then
            e[2] = math.max(e[2], seen)
        end
        e = Entry(id)
    end
    if e then return e[1], e[2] end
    return p, nil
end

-- is the listing the book holds still a picture of the offers out there? Only while the market has not moved away
-- from it: a listing seen at or after the price the book holds, or one whose cheapest piece is still the price
-- Auctionator reports. A listing from before a price move is history — its average of the ten cheapest would keep a
-- dead price alive for up to DEPTH_DAYS and the panel would show a loss while the house sells for a profit.
local function ListingFits(e, p)
    if not (e and e[3] and e[5]) then return false end
    if Epoch() - e[5] > DEPTH_DAYS * 86400 then return false end
    if not p or not e[2] or e[5] >= e[2] then return true end
    local ladder = e[6]
    return type(ladder) == "table" and ladder[1] == p
end

-- what it costs to buy an item at the auction house: the average of the cheapest DEPTH_UNITS pieces when a listing of
-- it was looked at lately and still fits today's price (the game gives an addon no other way to see how deep the cheap
-- offers go), else the lowest price Auctionator reports. Returns price, units behind it (nil: not checked), the price
-- was lifted by the guard. `guard`: without a listing, a price far below TSM's market value is taken to be one cheap
-- outlier and TSM's value is used instead.
local function AuctionBuy(id, guard, p)
    p = p or AuctionatorPrice(id)
    local e = Entry(id)
    if e and ListingFits(e, p) then return e[3], e[4] or 0, false end
    if not p then return nil end
    if guard and _G.TSM_API then
        local m = TsmValue("DBMarket", id)
        if m and p < m * GUARD_FRACTION then return floor(m + 0.5), nil, true end
    end
    return p, nil, false
end

-- the cheapest DEPTH_UNITS pieces out of a list of { unit price, quantity } sorted by price: average and pieces
local function DepthOf(rows)
    local need, sum, got = DEPTH_UNITS, 0, 0
    for _, row in ipairs(rows) do
        if need <= 0 then break end
        local take = math.min(row[2], need)
        sum, got, need = sum + row[1] * take, got + take, need - take
    end
    if got == 0 then return nil end
    return floor(sum / got + 0.5), got
end
GC.CraftDepthOf = DepthOf

-- the unit prices of a recent listing, the cheapest piece first (one entry per piece, at most maxUnits); nil without
-- one, and nil when the market has moved away from the listing (a later price shows another lowest offer: the ladder
-- of the old offers is no guide to what buying costs now)
local function Ladder(id, maxUnits, price)
    local e = Entry(id)
    if not (e and type(e[6]) == "table") then return nil end
    if not ListingFits(e, price or AuctionatorPrice(id)) then return nil end
    local out, l = {}, e[6]
    for i = 1, #l - 1, 2 do
        local p, q = l[i], l[i + 1]
        if type(p) ~= "number" or type(q) ~= "number" then break end
        for _ = 1, q do
            if #out >= maxUnits then return out end
            out[#out + 1] = p
        end
    end
    return #out > 0 and out or nil
end

-- a listing of a commodity the player looked at (COMMODITY_SEARCH_RESULTS_*): its cheapest pieces go into the book. Only
-- reads what the game already shows; asks the auction house for nothing.
function GC:CraftNoteListing(itemID)
    itemID = Num(itemID)
    local AH = _G.C_AuctionHouse
    if not itemID or not watch[itemID] or type(AH) ~= "table" or not AH.GetNumCommoditySearchResults
        or not AH.GetCommoditySearchResultInfo then return false end
    local okN, n = pcall(AH.GetNumCommoditySearchResults, itemID)
    n = okN and tonumber(Safe(n)) or 0
    local rows, units = {}, 0
    for i = 1, math.min(n, LADDER_ROWS) do
        if units >= LADDER_UNITS then break end
        local ok, info = pcall(AH.GetCommoditySearchResultInfo, itemID, i)
        local q, u = nil, nil
        if ok and type(info) == "table" then q, u = Num(info.quantity), Num(info.unitPrice) end
        if q and u then
            rows[#rows + 1] = { floor(u + 0.5), q }
            units = units + q
        end
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    local d, got = DepthOf(rows)
    if not d then return false end
    local book = Book(true)
    if not book then return false end
    local now = Epoch()
    local e = Entry(itemID)
    if not e then
        e = { rows[1][1], now }
        book[itemID] = e
        -- the book is kept for good, so it needs a bound: beyond BOOK_ITEMS the item that was seen longest ago goes
        local count, oldestId, oldestAt = 0, nil, math.huge
        for id, x in pairs(book) do
            count = count + 1
            local at = type(x) == "table" and tonumber(x[2]) or nil
            if x ~= e and at and at < oldestAt then oldestId, oldestAt = id, at end
        end
        if count > BOOK_ITEMS and oldestId then book[oldestId] = nil end
    end
    e[1], e[2], e[3], e[4], e[5] = rows[1][1], now, d, got, now
    -- the ladder: price, pieces, price, pieces ... cheapest first, merged where the price is the same
    local ladder, last = {}, nil
    local kept = 0
    for _, row in ipairs(rows) do
        if kept >= LADDER_UNITS then break end
        if last and ladder[last] == row[1] then
            ladder[last + 1] = ladder[last + 1] + row[2]
        else
            ladder[#ladder + 1], ladder[#ladder + 2] = row[1], row[2]
            last = #ladder - 1
        end
        kept = kept + row[2]
    end
    e[6] = ladder
    local P = self.CraftPanel
    if P then P.dirty, P.memo = true, nil end
    return true
end

-- days since the price was seen (fractions allowed); nil when unknown
local function PriceDays(id)
    local _, seen = AuctionatorPrice(id)
    if not seen then return nil end
    return math.max(0, Epoch() - seen) / 86400
end

-- read what Auctionator knows of these items into the book (after a search its database fills a moment later)
function GC:CraftRemember(ids, fresh)
    if not Present("AUCTIONATOR") then return 0 end
    local n = 0
    for _, id in ipairs(ids or {}) do
        if select(2, AuctionatorPrice(id, fresh)) then n = n + 1 end
    end
    local P = self.CraftPanel
    if P then P.dirty, P.memo = true, nil end
    return n
end

-- how many prices the book holds for this realm and how old the newest and the oldest are (days)
function GC:CraftBookInfo()
    local book = Book(false)
    local n, newest, oldest = 0, nil, nil
    if book then
        local now = Epoch()
        for id in pairs(book) do
            local e = Entry(id)
            if e then
                n = n + 1
                local d = math.max(0, now - e[2]) / 86400
                newest = newest and math.min(newest, d) or d
                oldest = oldest and math.max(oldest, d) or d
            end
        end
    end
    return n, newest, oldest
end

function GC:CraftBookClear()
    local book = Book(false)
    if book then for id in pairs(book) do book[id] = nil end end
    local P = self.CraftPanel
    if P then P.dirty, P.memo = true, nil end
end

-- "3 d old", "5 h old", "just now"; colored by how stale it is
local function AgeText(days)
    local text
    if days < 1 / 24 then text = GC:L("CRAFT_AGE_NOW")
    elseif days < 1 then text = GC:L("CRAFT_AGE_H", floor(days * 24))
    else text = GC:L("CRAFT_AGE", floor(days)) end
    local color = days >= 7 and RED or days >= 3 and ORANGE or GREY
    return color .. text .. "|r"
end

-- copper per piece at an auction price source; nil when it has none. A price of zero is NO price: TSM answers 0 for an
-- item it has never seen, and a zero taken as a real price turns a reagent into "free" and a product into "worthless
-- except for its vendor price" — which is exactly how a loss of 71,000 gold per hour appears out of nothing.
local function Positive(p)
    p = tonumber(p)
    if p and p > 0 then return floor(p + 0.5) end
    return nil
end

local function SourcePrice(key, id)
    if key == "TSM" or key == "TSMAVG" then
        for _, source in ipairs(key == "TSM" and TSM_PRICES or TSM_AVERAGE) do
            local p = Positive(TsmValue(source, id))
            if p then return p end
        end
    elseif key == "AUCTIONATOR" then
        return Positive(AuctionatorPrice(id))
    elseif key == "AUCTIONEER" then
        local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
        local okI, _, link = pcall(get, id)
        local ok, p = pcall(_G.AucAdvanced.API.GetMarketValue, okI and link or ("item:" .. id))
        return ok and Positive(p) or nil
    end
    return nil
end

-- what a vendor sells it for (Auctionator remembers the vendors you visited): a reagent from a vendor costs that
local vendorCache, vendorCacheAt = {}, nil
-- the price of one item from one source, for the parts of the addon outside this file (the merchant tooltip)
function GC:MarketPrice(key, id)
    return SourcePrice(key, id)
end

-- the best sale price of an item: TSM's average sale price first (that is what it really sells for), then its market
-- value, then Auctionator, then Auctioneer. The key comes back so the caller can say whose number it is. Only a price
-- addon that is actually loaded is asked: TsmValue and the Auctioneer call index their own globals.
function GC:MarketValue(id)
    if Present("TSM") then
        local p = SourcePrice("TSMAVG", id) or SourcePrice("TSM", id)
        if p and p > 0 then return p, "TSM" end
    end
    if Present("AUCTIONATOR") then
        local p = SourcePrice("AUCTIONATOR", id)
        if p and p > 0 then return p, "AUCTIONATOR" end
    end
    if Present("AUCTIONEER") then
        local p = SourcePrice("AUCTIONEER", id)
        if p and p > 0 then return p, "AUCTIONEER" end
    end
    return nil
end

local function VendorBuy(id)
    -- asked twice per reagent per render (age line and stale line): one answer per half minute is enough
    local now = Now()
    if not vendorCacheAt or now - vendorCacheAt > 30 then
        vendorCache, vendorCacheAt = {}, now
    end
    local hit = vendorCache[id]
    if hit ~= nil then return hit or nil end
    local v1 = type(_G.Auctionator) == "table" and type(_G.Auctionator.API) == "table" and _G.Auctionator.API.v1
    if type(v1) ~= "table" or type(v1.GetVendorPriceByItemID) ~= "function" then return nil end
    local ok, p = pcall(v1.GetVendorPriceByItemID, CALLER, id)
    local value = ok and Num(p) or nil
    vendorCache[id] = value or false
    return value
end

-- days since Auctionator saw the item at the auction house (the book keeps what it forgot); nil when never seen
function GC:CraftAge(key, id)
    if key ~= "AUCTIONATOR" or not Present(key) then return nil end
    return PriceDays(id)
end

-- TSM's sale rate (0 to 1: how much of what is posted sells); nil when it has none
local function SaleRate(id)
    if not Present("TSM") then return nil end
    local ok, p = pcall(_G.TSM_API.GetCustomPriceValue, "DBRegionSaleRate", "i:" .. id)
    p = ok and tonumber(Safe(p)) or nil
    if p and p == p and p >= 0 then return p end
    return nil
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the estimate of one recipe at one price source
-- ---------------------------------------------------------------------------------------------------------------------
function GC:CraftCut()
    local cut = self.db and tonumber(self.db.craftCut)
    if not cut or cut < 0 or cut > 50 then cut = DEFAULT_CUT end
    return cut
end

-- TSM: recipes whose result sells slower than this are not shown (0 shows all)
function GC:CraftMinRate()
    local v = self.db and tonumber(self.db.craftRate)
    if not v or v < 0 or v > 1 then v = DEFAULT_RATE end
    return v
end

-- how many crafts the panel multiplies by: the button cycles through QTYS, MAX and /goldclock craft qty set any number
function GC:CraftQty()
    local q = self.db and tonumber(self.db.craftQty)
    if q and q >= 1 then
        q = floor(q)
        if q > CRAFT_MAX_QTY then return CRAFT_MAX_QTY end
        return q
    end
    return 1
end

-- sets the amount (MAX, /goldclock craft qty N); the list's budget plan is rebuilt at the next render
function GC:CraftQtySet(n)
    n = floor(tonumber(n) or 0)
    if n < 1 then n = 1 end
    if n > CRAFT_MAX_QTY then n = CRAFT_MAX_QTY end
    if self.db then self.db.craftQty = n end
    local P = self.CraftPanel
    if P then P.topAt, P.topBudget, P.dirty = nil, nil, true end
    return n
end

function GC:CraftQtyNext()
    local q = self:CraftQty()
    -- the next rung above the current amount: a number MAX set (173) goes to the next preset (50 is below it)
    local nxt = QTYS[1]
    for _, v in ipairs(QTYS) do
        if v > q then nxt = v break end
    end
    self.db.craftQty = nxt
    local P = self.CraftPanel
    if P then P.dirty = true end
    return nxt
end

-- ---------------------------------------------------------------------------------------------------------------------
-- sorting the best list by a click on a column heading
-- ---------------------------------------------------------------------------------------------------------------------
local SORT_NAME = "name"
local BUDGET_KEYS = { "profit", "n", "roi", "sec", "cost" }

-- ---------------------------------------------------------------------------------------------------------------------
-- only the recipes the player starred in the client's own window
-- ---------------------------------------------------------------------------------------------------------------------
-- can this client tell at all? (the modern one can, the classic one has no stars)
function GC:CraftFavs()
    local T = _G.C_TradeSkillUI
    return type(T) == "table" and type(T.IsRecipeFavorite) == "function"
end

function GC:CraftFavOnly()
    return (self.db and self.db.craftFavOnly == true and self:CraftFavs()) and true or false
end

-- the filter is a wish, not a rule: without a client that knows stars it stays off, and the list then shows what it
-- always showed instead of nothing
function GC:CraftFavToggle()
    if not self:CraftFavs() then
        self:Print(self:L("CRAFT_FAV_NOCLIENT"))
        return false
    end
    local on = not self:CraftFavOnly()
    self.db.craftFavOnly = on
    local P = self.CraftPanel
    if P then P.topAt, P.topBudget, P.memo, P.dirty = nil, nil, nil, true end
    self:Print(self:L(on and "CRAFT_FAV_ON" or "CRAFT_FAV_OFF"))
    return on
end

function GC:CraftSortKey()
    local k = self.db and self.db.craftSortKey
    if type(k) ~= "string" or k == "" then return "default" end
    return k
end

function GC:CraftSortDir()
    local d = tonumber(self.db and self.db.craftSortDir)
    return d == 1 and 1 or -1
end

-- clicking the heading of the active column flips the direction, a new column starts in its natural one (names up,
-- numbers down: the biggest number first is what a "best" list is for)
function GC:CraftSortSet(key)
    if type(key) ~= "string" or key == "" then key = "default" end
    local same = self:CraftSortKey() == key
    local dir = same and -self:CraftSortDir() or (key == SORT_NAME and 1 or -1)
    self.db.craftSortKey, self.db.craftSortDir = key, dir
    local P = self.CraftPanel
    if P then P.dirty = true end
    return key, dir
end

-- the label of a sort key, for the chat line and the tooltip
function GC:CraftSortLabel(key)
    if key == SORT_NAME then return self:L("CRAFT_SORT_NAME") end
    if key == "n" then return self:L("CRAFT_SORT_N") end
    if key == "profit" then return self:L("CRAFT_SORT_PROFIT") end
    if key == "roi" then return self:L("CRAFT_SORT_ROI") end
    if key == "sec" then return self:L("CRAFT_SORT_SEC") end
    if key == "cost" then return self:L("CRAFT_SORT_COST") end
    local def = BY_KEY[key]
    if def then return Label(def) end
    return self:L("CRAFT_SORT_DEFAULT")
end

-- a sorted COPY of the list: the job's own tables are re-used from render to render
local function SortView(list, key, dir, budget)
    local view = {}
    for i = 1, #list do view[i] = list[i] end
    if key == "default" or not key then return view end
    local value
    if key == SORT_NAME then
        value = function(e) return e.name end
    elseif budget then
        value = function(e) return e[key] end
    else
        value = function(e) return e.rates and e.rates[key] end
    end
    tsort(view, function(a, b)
        local na, nb = a.name or "", b.name or ""
        if key == SORT_NAME then
            if na == nb then return false end
            if dir == 1 then return na < nb end
            return na > nb
        end
        local av, bv = tonumber(value(a)), tonumber(value(b))
        if not av and not bv then return na < nb end
        if not av then return false end
        if not bv then return true end
        if av == bv then return na < nb end
        -- "dir == 1 and av < bv or av > bv" is true for every unequal pair: an inconsistent comparator leaves the
        -- list in whatever order it came in
        if dir == 1 then return av < bv end
        return av > bv
    end)
    return view
end

-- a price asked once per pass: the list of the best recipes meets the same items again and again, and the price
-- addons are slow
local function Memo(memo, key, id, fn)
    if not memo then return fn(key, id) end
    local m = memo[key]
    if not m then m = {} memo[key] = m end
    local hit = m[id]
    if hit == nil then
        hit = fn(key, id) or false
        m[id] = hit
    end
    return hit or nil
end

-- cost of the reagents, value of what is made, profit per craft and per hour; fields stay nil where unknown
function GC:CraftEstimate(r, memo, key)
    if not key then
        local first = self:CraftSources()[1]
        key = first and first.key
    end
    local def = BY_KEY[key]
    local buyKey, sellKey = def and def.buy or key, def and def.sell or key
    local est = { name = r.name, id = r.id, key = key, cooldown = r.cooldown and true or false }
    if not r.outId then est.noOutput = true return est end
    local made = ((r.outMin or 1) + (r.outMax or r.outMin or 1)) / 2
    local vendor, bound, icon = ItemMeta(r.outId)
    est.icon = icon
    local auction = (not bound and sellKey) and Memo(memo, sellKey, r.outId, SourcePrice) or nil
    local net = auction and floor(auction * (100 - self:CraftCut()) / 100) or nil
    local unit, source
    if net and (not vendor or net > vendor) then unit, source = net, "AUCTION"
    elseif vendor then unit, source = vendor, "VENDOR" end
    if not unit then est.noValue = true return est end
    -- the vendor price is only a stand-in when no auction price is known at all: a rate built on it says nothing
    -- (a bound result has no auction price by design, so it is not marked)
    est.noAuction = (source == "VENDOR" and not auction and not bound)
    est.value, est.source, est.made = floor(unit * made + 0.5), source, made
    local cost = 0
    est.unit = {}
    for _, rg in ipairs(r.reagents) do
        -- a vendor price is only one of two ways to get a reagent: the auction house may sell it cheaper (and on a
        -- server that sells herbs at a vendor for 20g while the house has them for 11s it usually is). The cheaper of
        -- the two is what a crafter pays; the vendor price alone only stands in when there is no auction price.
        local vendorPrice = Memo(memo, "VBUY", rg.id, function(_, id) return VendorBuy(id) end)
        local auctionPrice
        if buyKey == "AUCTIONATOR" then
            local guard = def and def.guard
            local buy = Memo(memo, guard and "ABUYG" or "ABUY", rg.id, function(_, id)
                local base = Memo(memo, "AUCTIONATOR", id, SourcePrice)
                if not base then return nil end
                local price, units, lifted = AuctionBuy(id, guard, base)
                return price and { price, units, lifted } or nil
            end)
            if buy then
                auctionPrice = buy[1]
                if buy[3] then est.guarded = true
                elseif not buy[2] then est.unchecked = true
                elseif buy[2] < DEPTH_UNITS then est.thin = true end
            end
        elseif buyKey then
            auctionPrice = Memo(memo, buyKey, rg.id, SourcePrice)
        end
        local p = auctionPrice
        if vendorPrice and (not auctionPrice or vendorPrice < auctionPrice) then
            p = vendorPrice
            if auctionPrice then est.vendorBuy = true end -- cheaper at a vendor than at the house
        end
        if not p then
            p = ItemMeta(rg.id)
            if p then est.approxCost = true end -- a vendor sells dearer than it buys
        end
        if p then cost = cost + p * rg.n est.unit[rg.id] = p else est.missing = true end
    end
    if r.broken then est.missing = true end
    est.cost = cost
    est.profit = est.value - cost
    est.sec = r.castSec
    if not est.sec then est.sec, est.approxTime = DEFAULT_CAST, true end
    if def and def.rateCheck and not bound then
        local rate = Memo(memo, "RATE", r.outId, function(_, id) return SaleRate(id) end)
        local min = self:CraftMinRate()
        if rate and min > 0 and rate < min then est.slow = rate end
    end
    if not est.missing and not est.cooldown and not est.slow then
        est.perHour = floor(est.profit * 3600 / est.sec)
    end
    return est
end

-- craft after craft through the offers: the k-th craft costs the next n pieces of every reagent (the ladder of its last
-- listing, else its single price). Stops where one more craft would lose money ("price"), where the offers seen end
-- ("stock"), where the money would not reach ("budget", only with a budget) or at BEST_MAX ("cap").
-- Returns crafts, their profit, their cost, why it stopped.
local function Walk(r, est, lists, budget)
    local k, total, spent, why = 0, 0, 0, "cap"
    while k < BEST_MAX do
        local nextCost, outOfStock = 0, false
        for i, rg in ipairs(r.reagents) do
            local ladder = lists[i]
            for j = k * rg.n + 1, (k + 1) * rg.n do
                local p
                if ladder then
                    p = ladder[j]
                    if not p then outOfStock = true end
                else
                    p = est.unit[rg.id] or 0
                end
                nextCost = nextCost + (p or 0)
            end
        end
        if outOfStock then why = "stock" break end
        local gain = est.value - nextCost
        if gain <= 0 then why = "price" break end
        if budget and spent + nextCost > budget then why = "budget" break end
        total, spent, k = total + gain, spent + nextCost, k + 1
    end
    return k, total, spent, why
end

-- the ladders of the reagents of a recipe at a price source (nil where there is none: vendor reagents, no listing seen)
local function Lists(r, memo, key)
    local def = BY_KEY[key]
    local buyKey = def and def.buy or key
    local lists, any = {}, false
    for i, rg in ipairs(r.reagents) do
        if buyKey == "AUCTIONATOR" and not Memo(memo, "VBUY", rg.id, function(_, id) return VendorBuy(id) end) then
            local price = Memo(memo, "AUCTIONATOR", rg.id, SourcePrice)
            lists[i] = Memo(memo, "LADDER", rg.id, function(_, id) return Ladder(id, BEST_MAX * rg.n, price) end)
        end
        if lists[i] then any = true end
    end
    return lists, any
end

-- what to make with `budget` copper: how many crafts of the recipe it buys, their cost, profit and time; nil when the
-- recipe is not rated (cooldown, unknown price, slow seller) or loses money at the first craft
function GC:CraftBudgetPlan(r, memo, key, budget)
    local est = self:CraftEstimate(r, memo, key)
    -- a value that rests on the vendor price alone is no value to plan with (same rule as the per-hour list)
    if not est.perHour or not est.value or est.noAuction then return nil end
    local lists = Lists(r, memo, key)
    local k, profit, cost, why = Walk(r, est, lists, budget)
    if k < 1 or profit <= 0 then return nil end
    return { id = r.id, name = r.name, n = k, profit = profit, cost = cost, sec = est.sec * k, why = why,
        roi = cost > 0 and floor(profit * 100 / cost + 0.5) or 0 }
end

-- the money the player may spend: what they carry less a buffer (percent)
function GC:CraftBuffer()
    local v = self.db and tonumber(self.db.craftBuffer)
    if not v or v < 0 or v > 90 then v = 10 end
    return v
end

function GC:CraftBudget()
    local money = GetMoney and Num(Safe(GetMoney())) or 0
    return floor(money * (100 - self:CraftBuffer()) / 100)
end

function GC:CraftMode()
    return self.db and self.db.craftMode == "BUDGET" and "BUDGET" or "RATE"
end

-- the same recipe made `qty` times, buying through the offers that were seen: the cheapest pieces first, the dearer ones
-- after (the ladder of the last listing that was looked at). Without a listing every piece costs the single price and
-- the figure is marked as not exact. Fills est.bCost, est.bProfit, est.bExact, est.bShort and, where the offers show a
-- price jump, est.bestN / est.bestProfit / est.bestWhy ("price": the next craft would lose money; "stock": the offers that
-- were seen end there). The result is sold at the same value each time: a lower price from selling many is not modelled.
function GC:CraftBatch(r, memo, key, qty, est)
    est = est or self:CraftEstimate(r, memo, key)
    if est.noValue or est.missing or not est.value then return est end
    local def = BY_KEY[key]
    local buyKey = def and def.buy or key
    local lists, anyLadder = {}, false
    for i, rg in ipairs(r.reagents) do
        local ladder = nil
        if buyKey == "AUCTIONATOR" then
            local vendorPrice = Memo(memo, "VBUY", rg.id, function(_, id) return VendorBuy(id) end)
            local base = Memo(memo, "AUCTIONATOR", rg.id, SourcePrice)
            -- the ladder is the cheap way only where the house beats the vendor (or there is no vendor price at all);
            -- the same rule the single craft uses
            if base and (not vendorPrice or base < vendorPrice) then
                ladder = Memo(memo, "LADDER", rg.id, function(_, id) return Ladder(id, math.max(qty, BEST_MAX) * rg.n, base) end)
            end
        end
        lists[i] = ladder
        if ladder then anyLadder = true end
    end
    local cost, exact, short = 0, true, false
    for i, rg in ipairs(r.reagents) do
        local need = rg.n * qty
        local ladder = lists[i]
        if ladder then
            for k = 1, need do
                local p = ladder[k]
                if not p then short = true p = ladder[#ladder] end
                cost = cost + p
            end
        else
            cost = cost + (est.unit[rg.id] or 0) * need
            -- the house is the cheaper way but no listing was seen: the single price stands in, marked as inexact
            if buyKey == "AUCTIONATOR" then
                local vendorPrice = Memo(memo, "VBUY", rg.id, function(_, id) return VendorBuy(id) end)
                local base = Memo(memo, "AUCTIONATOR", rg.id, SourcePrice)
                if base and (not vendorPrice or base < vendorPrice) then exact = false end
            end
        end
    end
    est.bCost, est.bProfit, est.bExact, est.bShort = cost, est.value * qty - cost, exact, short
    -- how far it pays: the k-th craft costs the next n pieces of every reagent; stop when that is more than it brings
    if anyLadder then
        local k, total, _, why = Walk(r, est, lists)
        est.bestN, est.bestProfit, est.bestWhy = k, total, why
    end
    return est
end

-- the best learned recipes of the open profession by profit per hour; the rate of each source on its own, ranked by
-- the mean of the rates there are. A pass over the recipes is a job that works a few recipes at a time: all of them at
-- once (some hundred recipes, each with its prices) would stall the frame.
function GC:CraftBestJob(api, sources, memo, budget)
    sources = sources or self:CraftSources()
    local job = { ids = api.All(), i = 0, rated = 0, seen = 0, list = {}, memo = memo or {}, budget = budget, budgetList = {},
        favOnly = self:CraftFavOnly() }
    -- the budget plan is made at one source: Safe where it exists, else Auctionator, else the first
    local bkey = sources[1] and sources[1].key
    for _, s in ipairs(sources) do if s.key == "SAFE" then bkey = "SAFE" end end
    if bkey ~= "SAFE" then for _, s in ipairs(sources) do if s.key == "AUCTIONATOR" then bkey = "AUCTIONATOR" end end end
    job.budgetKey = bkey
    function job.Step(j, count)
        for _ = 1, count do
            j.i = j.i + 1
            local id = j.ids[j.i]
            if not id then return true end
            -- the work is bounded per recipe looked at; the rating limit bounds what is *listed*, so the favourite filter
            -- cannot use up the whole budget on recipes it hides
            if j.seen >= MAX_RECIPES * 4 then j.truncated = true return true end
            j.seen = j.seen + 1
            local r = api.Recipe(id)
            -- "only favourites": a starred recipe only, and a recipe whose star the client cannot tell (nil) is not
            -- shown while the filter is on
            if r and r.learned and (not j.favOnly or r.fav) then
                if j.rated >= MAX_RECIPES then j.truncated = true return true end
                j.rated = j.rated + 1
                local entry, sum, n = { id = r.id, name = r.name, outId = r.outId, rates = {}, approx = {} }, 0, 0
                for _, s in ipairs(sources) do
                    local est = GC:CraftEstimate(r, j.memo, s.key)
                    -- a rate that rests on the vendor price alone is no rate: it does not enter the list
                    if est.perHour and est.perHour > 0 and not est.noAuction then
                        entry.rates[s.key] = est.perHour
                        entry.approx[s.key] = (est.approxCost or est.approxTime or est.thin or est.guarded) and true or false
                        sum, n = sum + est.perHour, n + 1
                    end
                end
                if n > 0 then
                    entry.score = sum / n
                    j.list[#j.list + 1] = entry
                end
                if j.budget and j.budgetKey and j.budget > 0 then
                    local plan = GC:CraftBudgetPlan(r, j.memo, j.budgetKey, j.budget)
                    if plan then j.budgetList[#j.budgetList + 1] = plan end
                end
            end
        end
        return false
    end
    function job.Result(j)
        tsort(j.list, function(a, b)
            if a.score ~= b.score then return a.score > b.score end
            return (a.name or "") < (b.name or "")
        end)
        while #j.list > TOP_KEEP do j.list[#j.list] = nil end
        tsort(j.budgetList, function(a, b)
            if a.profit ~= b.profit then return a.profit > b.profit end
            return (a.name or "") < (b.name or "")
        end)
        while #j.budgetList > TOP_KEEP do j.budgetList[#j.budgetList] = nil end
        return j.list
    end
    return job
end

function GC:CraftBest(api, sources)
    local job = self:CraftBestJob(api, sources)
    while not job:Step(50) do end
    return job:Result()
end

-- ---------------------------------------------------------------------------------------------------------------------
-- an active search at the auction house with Auctionator: every item of the recipes once, so that the prices are fresh
-- ---------------------------------------------------------------------------------------------------------------------
local function AuctionHouseOpen()
    local a, b = _G.AuctionHouseFrame, _G.AuctionFrame
    return (type(a) == "table" and a.IsShown and a:IsShown()) or (type(b) == "table" and b.IsShown and b:IsShown()) or false
end

function GC:CanScan()
    local v1 = type(_G.Auctionator) == "table" and type(_G.Auctionator.API) == "table" and _G.Auctionator.API.v1
    if type(v1) ~= "table" or type(v1.MultiSearchAdvanced) ~= "function" then return false, "CRAFT_TT_SCAN_NOADDON" end
    if not AuctionHouseOpen() then return false, "CRAFT_TT_SCAN_NOAH" end
    if not API() then return false, "CRAFT_TT_SCAN_NOADDON" end
    return true
end

local function ItemName(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name = pcall(get, id)
    name = ok and Safe(name) or nil
    return type(name) == "string" and name ~= "" and name or nil
end

-- the items the recipes make and use, the selected recipe first, at most SCAN_MAX. What is made counts unless it is
-- soulbound; the reagents always do: the prices of the reagents are what the cost is made of.
function GC:CraftScanIds(selectedOnly)
    local api = API()
    local ids, seen, kinds = {}, {}, {}
    local function add(id, bound, kind)
        if not id or seen[id] or bound or #ids >= SCAN_MAX then return end
        seen[id] = true
        kinds[id] = kind
        ids[#ids + 1] = id
    end
    local function recipe(r)
        if not r then return end
        local _, bound = ItemMeta(r.outId or 0)
        add(r.outId, bound, "product")
        for _, rg in ipairs(r.reagents) do add(rg.id, nil, "reagent") end
    end
    local sel = api.Selected()
    if sel then recipe(api.Recipe(sel)) end
    if not selectedOnly then
        for _, id in ipairs(api.All()) do
            if #ids >= SCAN_MAX then break end
            local r = api.Recipe(id)
            if r and r.learned then recipe(r) end
        end
    end
    return ids, kinds
end

-- the client knows the name of an item only once it has seen it: of the reagents of the recipes most are unknown
-- until asked for. Asks, and the search follows when the names have come (or after a few seconds with those that did).
function GC:CraftScan(selectedOnly, tries, qty)
    tries = tries or 0
    if tries == 0 and self.scanPending then return nil end
    local ok, why = self:CanScan()
    if not ok then
        self.scanPending = nil
        self:Print(self:L(why))
        return nil
    end
    local ids, kinds, need
    if qty then
        -- the reagents of the selected recipe for `qty` crafts, with the amounts to buy
        ids, kinds, need = {}, {}, {}
        local api = API()
        local sel = api and api.Selected()
        local r = sel and api.Recipe(sel)
        for _, rg in ipairs(r and r.reagents or {}) do
            if not need[rg.id] then ids[#ids + 1] = rg.id end
            need[rg.id] = (need[rg.id] or 0) + rg.n * qty
            kinds[rg.id] = "reagent"
        end
    else
        ids, kinds = self:CraftScanIds(selectedOnly)
    end
    local terms, missing, searched = {}, {}, {}
    local products, reagents = 0, 0
    for _, id in ipairs(ids) do
        local name = ItemName(id)
        if name then
            searched[#searched + 1] = id
            terms[#terms + 1] = { searchString = name, isExact = true, quantity = need and need[id] or nil }
            if kinds[id] == "product" then products = products + 1 else reagents = reagents + 1 end
        else
            missing[#missing + 1] = id
        end
    end
    if #missing > 0 and tries < SCAN_WAIT_TRIES and C_Timer and C_Timer.After then
        if C_Item and C_Item.RequestLoadItemDataByID then
            for _, id in ipairs(missing) do pcall(C_Item.RequestLoadItemDataByID, id) end
        end
        if tries == 0 then self:Print(self:L("CRAFT_SCAN_LOADING", #missing)) end
        self.scanPending = true
        C_Timer.After(SCAN_WAIT, function() self:CraftScan(selectedOnly, tries + 1, qty) end)
        return nil
    end
    self.scanPending = nil
    if #terms == 0 then
        self:Print(self:L("CRAFT_SCAN_NONE"))
        return nil
    end
    local okCall, res = pcall(_G.Auctionator.API.v1.MultiSearchAdvanced, CALLER, terms)
    -- a decline of Auctionator itself (false) is a failure too: the window is not open for it, the list is empty
    if not okCall or res == false then
        self:Print(self:L("CRAFT_SCAN_FAIL", tostring(okCall and "declined" or res)))
        return nil
    end
    self.CraftPanel.scanAt = Now()
    self.CraftPanel.topAt, self.CraftPanel.dirty, self.CraftPanel.memo = nil, true, nil
    -- the new prices change what the items picked up so far are worth
    self:InvalidatePrices()
    -- the results come in over a while: write what Auctionator knows into the book as they arrive
    if C_Timer and C_Timer.After then
        for _, delay in ipairs(BOOK_DELAYS) do
            C_Timer.After(delay, function() self:CraftRemember(searched, true) end)
        end
    end
    if qty then
        -- how deep the cheap offers of the reagents go: Auctionator's search hands over one price per item, the house's
        -- own rows say how many pieces carry it (that is what the cost of a batch is built on)
        self:CraftDepthCheck(ids)
        self:Print(self:L("CRAFT_BUY_STARTED", #terms, qty))
    else
        self:Print(self:L("CRAFT_SCAN_STARTED", #terms, products, reagents, #missing))
    end
    return #terms
end

-- ---------------------------------------------------------------------------------------------------------------------
-- a plain search at the auction house for one item, on a click: it asks the house for its offers and says what the
-- pieces of the chosen amount cost there. It buys nothing, and it writes nothing into Blizzard's window.
-- ---------------------------------------------------------------------------------------------------------------------
-- Which tab the auction house is on decides whether a query is *seen*: a search that runs while the Sell tab is up fills
-- the result list behind a tab nobody is looking at. Both clients have a way to bring the browse tab forward; a failure
-- only means the player has to click it, nothing else breaks.
local function OpenHouseBrowse()
    local modern = _G.AuctionHouseFrame
    -- a client can carry both houses; the one on screen is the one that matters
    if type(modern) == "table" and (not modern.IsShown or modern:IsShown()) then
        local tab = _G.AuctionHouseFrameTab1
        if type(tab) == "table" and type(tab.Click) == "function" then
            local ok = pcall(tab.Click, tab)
            if ok then return true end
        end
        if type(modern.SelectTab) == "function" then
            local ok = pcall(modern.SelectTab, modern, 1)
            if ok then return true end
        end
        return false
    end
    -- the classic house numbers its tabs: 0 is browse
    if type(_G.SetAuctionsTabShowing) == "function" then
        local ok = pcall(_G.SetAuctionsTabShowing, 0)
        if ok then return true end
    end
    return false
end

-- The classic house reads its own search box; leaving it alone means the browse list keeps whatever the player typed
-- last, and the query runs for a filter the results are then shown against.
local function FillClassicSearch(name)
    local box = _G.BrowseName
    if type(box) == "table" and type(box.SetText) == "function" then
        pcall(box.SetText, box, name)
        return true
    end
    return false
end

function GC:CraftSearchAH(itemID, qty)
    itemID = tonumber(itemID)
    if not itemID or itemID <= 0 then return false end
    local name = ItemName(itemID)
    if not name then
        self:Print(self:L("CRAFT_AH_UNKNOWN"))
        return false
    end
    if not AuctionHouseOpen() then
        self:Print(self:L("CRAFT_TT_SCAN_NOAH"))
        return false
    end
    -- the results have to be where the player is looking
    OpenHouseBrowse()
    local sent, why
    -- which house is open decides which search to send: a client can carry both APIs, and a query sent to the one whose
    -- frame is not open goes nowhere — that is precisely the "it only writes to chat" symptom
    local classicHouse = type(_G.AuctionFrameBrowse_Update) == "function" or type(_G.AuctionFrameBrowse_Search) == "function"
    -- the modern house takes a search query for an item key
    if not classicHouse and C_AuctionHouse and type(C_AuctionHouse.SendSearchQuery) == "function"
        and type(C_AuctionHouse.MakeItemKey) == "function" then
        local okKey, key = pcall(C_AuctionHouse.MakeItemKey, itemID)
        if okKey and key then
            local ok, err = pcall(C_AuctionHouse.SendSearchQuery, key, {}, false)
            sent = ok and true or nil
            why = ok and nil or err
        else
            why = key
        end
    end
    -- the classic house takes the item name, and its browse box has to carry it
    if not sent and CanSendAuctionQuery and QueryAuctionItems then
        local canQuery = CanSendAuctionQuery()
        if not canQuery then
            self:Print(self:L("CRAFT_AH_BUSY"))
            return false
        end
        FillClassicSearch(name)
        local done, err
        -- Blizzard's own search, if this client has it: it sets the box, the page offset and the filters together
        if type(_G.AuctionFrameBrowse_Update) == "function" then
            done, err = pcall(_G.AuctionFrameBrowse_Update)
        elseif type(_G.AuctionFrameBrowse_Search) == "function" then
            done, err = pcall(_G.AuctionFrameBrowse_Search)
        end
        if not done then
            done, err = pcall(QueryAuctionItems, name, nil, nil, 0, false, 0, false, false, nil)
        end
        sent = done and true or nil
        why = done and nil or err
    end
    if not sent then
        self:Print(self:L("CRAFT_SCAN_FAIL", tostring(why or "no auction house API")))
        return false
    end
    local n = floor(tonumber(qty) or 1)
    if n < 1 then n = 1 end
    self:Print(self:L("CRAFT_AH_SENT", name, n))
    -- what that amount costs, from the offers GoldClock saw the last time the listing was opened (the ladder is the
    -- cheapest pieces, one entry per piece)
    local ladder = Ladder(itemID, n)
    if ladder and #ladder > 0 then
        local sum = 0
        for i = 1, #ladder do sum = sum + ladder[i] end
        local avg = floor(sum / #ladder + 0.5)
        self:Print(self:L("CRAFT_AH_QTY", #ladder, self:Money(avg), self:Money(sum)))
    else
        self:Print(self:L("CRAFT_AH_QTY_NONE", n))
    end
    return true
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the depth of the offers, asked for at the house itself: one item after the other, on a click. Auctionator's database
-- holds one price per item and a shopping-list search hands over one price and one total quantity, so how many pieces
-- the cheap offers of a reagent carry is read from the house's own result rows (that is what the book keeps as the
-- ladder). Plain searches, one per item, each only when the house says it may be asked again; it buys nothing and
-- writes nothing into Blizzard's frames.
-- ---------------------------------------------------------------------------------------------------------------------
local DEPTH_CHECK_MAX = 8    -- the most items one click asks about
local DEPTH_CHECK_GAP = 1    -- seconds between two queries
local DEPTH_CHECK_WAIT = 5   -- seconds to wait for the rows of one item
local DEPTH_CHECK_BUSY = 12  -- how often a busy house is asked again before the check gives up

local Depth = { queue = nil, waiting = nil, tries = 0 }

local function DepthReadable()
    local AH = _G.C_AuctionHouse
    return type(AH) == "table" and type(AH.SendSearchQuery) == "function"
        and type(AH.MakeItemKey) == "function" and type(AH.GetNumCommoditySearchResults) == "function"
end

local function DepthCanAsk()
    if type(_G.CanSendAuctionQuery) ~= "function" then return true end
    local ok, v = pcall(_G.CanSendAuctionQuery)
    return ok and v and true or false
end

-- what the book holds for one item now: the cheapest piece, the pieces at that price, the average of the ten cheapest
function GC:CraftDepthReport(itemID)
    local name = ItemName(itemID) or tostring(itemID)
    local e = Entry(itemID)
    if e and e[3] and e[5] and Epoch() - e[5] <= DEPTH_DAYS * 86400 then
        local pieces = type(e[6]) == "table" and tonumber(e[6][2]) or 0
        local text = pieces >= LADDER_UNITS and (pieces .. "+") or tostring(pieces)
        self:Print(self:L("CRAFT_DEPTH_ONE", name, self:Money(e[1]), text, e[4] or 0, self:Money(e[3])))
    else
        self:Print(self:L("CRAFT_DEPTH_NONE", name))
    end
    local P = self.CraftPanel
    if P then P.dirty, P.memo = true, nil end
end

function GC:CraftDepthBusy()
    return Depth.queue ~= nil or Depth.waiting ~= nil
end

-- the rows of the item that was asked for have arrived
function GC:CraftDepthSeen(itemID)
    local id = Depth.waiting
    if not id or not itemID or tonumber(itemID) ~= id then return false end
    Depth.waiting = nil
    self:CraftDepthReport(id)
    C_Timer.After(DEPTH_CHECK_GAP, function() self:CraftDepthStep() end)
    return true
end

function GC:CraftDepthStep()
    local q = Depth.queue
    if not q or Depth.waiting then return false end
    local id = q[1]
    if not id then
        Depth.queue = nil
        return false
    end
    if not DepthCanAsk() then
        Depth.tries = Depth.tries + 1
        if Depth.tries > DEPTH_CHECK_BUSY then
            Depth.queue, Depth.tries = nil, 0
            self:Print(self:L("CRAFT_DEPTH_BUSY"))
            return false
        end
        C_Timer.After(DEPTH_CHECK_GAP, function() self:CraftDepthStep() end)
        return false
    end
    table.remove(q, 1)
    Depth.tries = 0
    watch[id] = true -- only the items the panel prices are written into the book
    local okKey, key = pcall(_G.C_AuctionHouse.MakeItemKey, id)
    local sent = okKey and key and pcall(_G.C_AuctionHouse.SendSearchQuery, key, {}, false)
    if not sent then
        C_Timer.After(DEPTH_CHECK_GAP, function() self:CraftDepthStep() end)
        return false
    end
    Depth.waiting = id
    -- rows that never come (an item the house does not carry at all): say so and go on
    C_Timer.After(DEPTH_CHECK_WAIT, function()
        if Depth.waiting == id then
            Depth.waiting = nil
            self:CraftDepthReport(id)
            self:CraftDepthStep()
        end
    end)
    return true
end

-- ask the house for the offers of these items, one after the other. Returns how many are queued, or nil.
function GC:CraftDepthCheck(ids)
    if Depth.queue or Depth.waiting then return nil end
    local list, seen = {}, {}
    for _, raw in ipairs(ids or {}) do
        local id = tonumber(raw)
        if id and id > 0 and not seen[id] and #list < DEPTH_CHECK_MAX then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    if #list == 0 then return nil end
    if not AuctionHouseOpen() then
        self:Print(self:L("CRAFT_TT_SCAN_NOAH"))
        return nil
    end
    if not DepthReadable() then
        self:Print(self:L("CRAFT_DEPTH_NOAPI"))
        return nil
    end
    OpenHouseBrowse()
    local total = #list -- the queue is worked off, so its length says nothing afterwards
    Depth.queue, Depth.tries = list, 0
    self:Print(self:L("CRAFT_DEPTH_START", total))
    self:CraftDepthStep()
    return total
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the panel: a flat card under the profession window. The selected recipe in a table with one column per price source,
-- below it the best recipes, each rate with a bar to see how far apart they are.
-- ---------------------------------------------------------------------------------------------------------------------
local Panel = {}
GC.CraftPanel = Panel

local WHITE = "Interface\\Buttons\\WHITE8x8"
local PAD, LABEL_W, COL_W = 10, 170, 190
local MAX_COLS = #SOURCES
local ROW = 14

local function Signed(money)
    if money < 0 then return RED .. "-|r" .. GC:Money(-money) end
    return GREEN .. "+|r" .. GC:Money(money)
end

local function Rate(v)
    return Signed(v) .. GREY .. " /h|r"
end

local function Seconds(s)
    return format("%.1f s", s)
end

local function Duration(sec)
    sec = floor(sec + 0.5)
    if sec >= 3600 then return format("%d h %d min", floor(sec / 3600), floor(sec % 3600 / 60)) end
    if sec >= 60 then return format("%d min %d s", floor(sec / 60), sec % 60) end
    return format("%d s", sec)
end

local function Hex(s)
    return "|cff" .. s.hex
end

local function Text(parent, font, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Solid(parent, layer, r, g, b, a)
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetColorTexture(r, g, b, a or 1)
    return t
end

-- a small flat button: faint fill, gold on hover
local function Button(parent, label, width, onClick, tooltip)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width, 20) -- 18 was below a comfortable click target
    b.bg = Solid(b, "BACKGROUND", 1, 1, 1, 0.07)
    b.bg:SetAllPoints(b)
    b.text = Text(b, "GameFontHighlightSmall", "CENTER")
    b.text:SetAllPoints(b)
    b.text:SetText(label)
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(1, 0.82, 0.30, 0.22)
        if tooltip and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            local first = true
            for _, line in ipairs({ tooltip(self) }) do
                if first then GameTooltip:SetText(line, 1, 0.82, 0.30) first = false else GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true) end
            end
            GameTooltip:Show()
        end
    end)
    b:SetScript("OnLeave", function(self)
        if self.on then self.bg:SetColorTexture(1, 0.82, 0.30, 0.28) -- a switch that is on stays lit
        else self.bg:SetColorTexture(1, 1, 1, 0.07) end
        if GameTooltip then GameTooltip:Hide() end
    end)
    -- a switch: "on" keeps its light after the mouse leaves (MAX, the wish-list filter)
    function b:SetOn(v)
        self.on = v and true or false
        if self.on then self.bg:SetColorTexture(1, 0.82, 0.30, 0.28)
        else self.bg:SetColorTexture(1, 1, 1, 0.07) end
    end
    return b
end

local function Cell(f, font, justify)
    local c = Text(f, font, justify or "RIGHT")
    return c
end

function Panel:Build(parent)
    local f = CreateFrame("Frame", "GoldClockCraftPanel", parent)
    f.parentFrame = parent
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, 2)
    f.bg = Solid(f, "BACKGROUND", 0.05, 0.06, 0.09, 0.94)
    f.bg:SetAllPoints(f)
    f.accent = Solid(f, "BORDER", 1, 0.82, 0.30, 0.9)
    f.accent:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    f.accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    f.accent:SetHeight(2)
    -- head: the product, its name, the buttons
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(22, 22)
    f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -8)
    f.name = Text(f, "GameFontNormal")
    f.name:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 28, -9)
    f.sub = Text(f, "GameFontDisableSmall")
    f.sub:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 28, -24)
    f.fold = Button(f, "", 20, function()
        GC.db.craftFold = not GC.db.craftFold
        Panel.dirty = true
        Panel:Render()
    end, function() return GC:L("CRAFT_FOLD_TT") end)
    f.scan = Button(f, GC:L("CRAFT_BTN_SCAN"), 150, function()
        GC:CraftScan(IsShiftKeyDown and IsShiftKeyDown() or false)
    end, function()
        local ok, why = GC:CanScan()
        if not ok then return GC:L("CRAFT_BTN_SCAN"), GC:L(why) end
        local line2 = GC:L("CRAFT_TT_SCAN")
        local st = Panel.stale
        if st and st >= STALE_DAYS then
            line2 = (st == math.huge and GC:L("CRAFT_STALE_NONE") or GC:L("CRAFT_STALE_TT", floor(st))) .. "\n" .. line2
        end
        return GC:L("CRAFT_BTN_SCAN"), line2
    end)
    f.qty = Button(f, "x1", 36, function()
        GC:CraftQtyNext()
        Panel:Render()
    end, function() return GC:L("CRAFT_QTY_TITLE"), GC:L("CRAFT_QTY_TT") end)
    -- what the gold in the bags buys, and a plain search at the house for the product of the selected recipe.
    -- MAX is a mode: switched on, every recipe the player opens gets the amount his gold buys (and a click on it
    -- switches it off again).
    f.max = Button(f, GC:L("CRAFT_BTN_MAX"), 38, function()
        local on = not GC:CraftMaxMode()
        GC:CraftMaxModeSet(on)
        if on then
            Panel.maxFor = nil -- the selected recipe gets its amount right now
            Panel:ApplyMax()
            GC:Print(GC:L("CRAFT_MAXMODE_ON"))
        else
            GC:Print(GC:L("CRAFT_MAXMODE_OFF"))
        end
        Panel.dirty = true
        Panel:Render()
    end, function()
        local state = GC:CraftMaxMode() and GC:L("CRAFT_MAXMODE_STATE_ON") or GC:L("CRAFT_MAXMODE_STATE_OFF")
        return GC:L("CRAFT_BTN_MAX"), GC:L("CRAFT_TT_MAX"), state
    end)
    f.ah = Button(f, GC:L("CRAFT_BTN_AH"), 30, function() Panel:SearchAH() end, function()
        return GC:L("CRAFT_BTN_AH"), GC:L("CRAFT_TT_AH")
    end)
    -- only the recipes starred in the client's own window (the classic client has no stars: the button stays hidden)
    f.fav = Button(f, "", 22, function()
        GC:CraftFavToggle()
        Panel.dirty = true
        Panel:Render()
    end, function()
        return GC:L("CRAFT_TT_FAV"), GC:L(GC:CraftFavOnly() and "CRAFT_TT_FAV_ON" or "CRAFT_TT_FAV_OFF")
    end)
    f.buy = Button(f, GC:L("CRAFT_BTN_BUY"), LABEL_W - 6, function()
        GC:CraftScan(true, 0, GC:CraftQty())
    end, function()
        local ok, why = GC:CanScan()
        if not ok then return GC:L("CRAFT_BTN_BUY"), GC:L(why) end
        return GC:L("CRAFT_BTN_BUY"), GC:L("CRAFT_TT_BUY")
    end)
    -- the table
    f.head = {}
    f.hit = {}
    f.rows = {}
    for c = 1, MAX_COLS do
        f.head[c] = Cell(f, "GameFontNormalSmall")
        -- the heading explains itself when pointed at
        local hit = CreateFrame("Button", nil, f)
        hit:SetScript("OnEnter", function(self)
            if not GameTooltip then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(self.title or "", 1, 0.82, 0.30)
            GameTooltip:AddLine(GC:L(self.tip or "CRAFT_PICK"), 0.9, 0.9, 0.9, true)
            -- what the numbers of this column are made of
            for _, line in ipairs(self.detail or {}) do
                GameTooltip:AddLine(line, 0.7, 0.75, 0.8, true)
            end
            GameTooltip:Show()
        end)
        hit:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        f.hit[c] = hit
    end
    local fonts = { "GameFontNormalLarge", "GameFontHighlightSmall", "GameFontHighlightSmall", "GameFontHighlightSmall",
        "GameFontHighlightSmall", "GameFontHighlightSmall", "GameFontHighlightSmall" }
    for r = 1, 7 do
        local row = { label = Text(f, r == 1 and "GameFontNormal" or "GameFontDisableSmall"), cells = {} }
        for c = 1, MAX_COLS do row.cells[c] = Cell(f, fonts[r]) end
        f.rows[r] = row
    end
    f.status = Text(f, "GameFontHighlightSmall")
    -- the best recipes
    f.sep = Solid(f, "BORDER", 1, 1, 1, 0.10)
    f.sep:SetHeight(1)
    f.bestTitle = Text(f, "GameFontNormalSmall")
    f.mode = Button(f, "", 120, function()
        GC.db.craftMode = GC:CraftMode() == "BUDGET" and "RATE" or "BUDGET"
        Panel.topAt, Panel.topBudget, Panel.dirty = nil, nil, true
        Panel:Render()
    end, function() return GC:L("CRAFT_MODE_TITLE"), GC:L("CRAFT_MODE_TT", GC:CraftBuffer()) end)
    f.best = {}
    for i = 1, TOP_N do
        local row = { name = Text(f, "GameFontHighlightSmall"), cells = {}, bars = {} }
        -- a click opens the recipe in the window
        row.hit = CreateFrame("Button", nil, f)
        row.hit.bg = Solid(row.hit, "BACKGROUND", 1, 0.82, 0.30, 0)
        row.hit.bg:SetAllPoints(row.hit)
        row.hit:SetScript("OnClick", function(self) Panel:OpenRecipe(self.recipe, self.recipeName) end)
        row.hit:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(1, 0.82, 0.30, 0.12)
            if GameTooltip then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(GC:L("CRAFT_BEST_TT"), 0.9, 0.9, 0.9)
                GameTooltip:Show()
            end
        end)
        row.hit:SetScript("OnLeave", function(self)
            self.bg:SetColorTexture(1, 0.82, 0.30, 0)
            if GameTooltip then GameTooltip:Hide() end
        end)
        -- two buttons at the right of the row: a plain search at the house for what this recipe makes, and "what my
        -- gold buys" for this recipe
        row.ah = Button(f, GC:L("CRAFT_BTN_AH"), 26, function(self)
            Panel:SearchAH(self.product)
        end, function() return GC:L("CRAFT_BTN_AH"), GC:L("CRAFT_TT_AH") end)
        row.max = Button(f, GC:L("CRAFT_BTN_MAX"), 34, function(self)
            Panel:ApplyMax(self.preset, self.key, self.recipe)
        end, function() return GC:L("CRAFT_BTN_MAX"), GC:L("CRAFT_TT_MAX") end)
        for c = 1, MAX_COLS do
            row.cells[c] = Cell(f, "GameFontHighlightSmall")
            row.bars[c] = Solid(f, "OVERLAY", 1, 1, 1, 0.55)
            row.bars[c]:SetHeight(2)
        end
        f.best[i] = row
    end
    -- the headings of the best list: a click sorts the list by that column, the heading of the active one carries an arrow
    f.sortHdr = {}
    for c = 1, MAX_COLS do
        local b = Button(f, "", COL_W - 6, function(self) Panel:SortClick(self) end, function(self)
            return self.title or "", GC:L("CRAFT_SORT_TT")
        end)
        b.text:SetJustifyH("LEFT")
        f.sortHdr[c] = b
    end
    -- the updates run on a frame of the window, not on the panel: a hidden frame gets no OnUpdate, and the panel must be
    -- able to come back (a price addon loaded late, the switch turned on, a linked window closed)
    f.driver = CreateFrame("Frame", nil, parent)
    f.driver:SetScript("OnUpdate", function(_, dt) Panel:OnUpdate(dt) end)
    self.frame = f
    return f
end

local function Place(fs, f, x, y, w, justify)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    fs:SetWidth(w)
    if justify then fs:SetJustifyH(justify) end
end

local function PlaceBar(bar, f, x, y, w, share, s)
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    bar:SetWidth(math.max(1, floor(w * math.min(1, math.max(0, share)) + 0.5)))
    bar:SetColorTexture(s.rgb[1], s.rgb[2], s.rgb[3], 0.7)
    bar:Show()
end

-- what the cell of a source says for the selected recipe
local function CellText(est, row, qty)
    if not est then return GREY .. "-|r" end
    if row >= 5 then
        if est.noValue then return GREY .. "-|r" end
        if est.missing or not est.bCost then return GREY .. "?|r" end
        local marks = (est.bExact == false and ORANGE .. "?|r" or "") .. (est.bShort and RED .. "!|r" or "")
        if row == 5 then return Signed(est.bProfit) .. marks end
        if row == 6 then return GC:Money(est.bCost) .. marks end
        if not est.bestN then return GREY .. "-|r" end
        if est.bestN == 0 then return RED .. "0|r" end
        return format("%d  %s%s", est.bestN, Signed(est.bestProfit), est.bestWhy == "stock" and (ORANGE .. "!|r") or "")
    end
    if row == 1 then
        if est.slow then return GREY .. GC:L("CRAFT_SLOW", est.slow) .. "|r" end
        if est.noValue then return GREY .. GC:L("CRAFT_NO_PRICE") .. "|r" end
        if est.missing then return GREY .. GC:L("CRAFT_NO_COST") .. "|r" end
        if est.perHour then return (est.noAuction and ORANGE .. "~" or "") .. Rate(est.perHour) end
        return GREY .. "-|r"
    end
    if est.noValue then return GREY .. "-|r" end
    if row == 2 then return est.missing and (GREY .. "?|r") or Signed(est.profit) end
    if row == 3 then
        local marks = (est.unchecked and ORANGE .. "?|r" or "") .. (est.thin and RED .. "!|r" or "") .. (est.guarded and ORANGE .. "^|r" or "")
        return (est.approxCost and "~" or "") .. GC:Money(est.cost) .. marks
    end
    -- a value that rests on the vendor price because no auction price is known carries a tilde, like an
    -- approximate cost
    return (est.noAuction and ORANGE .. "~" or "") .. GC:Money(est.value)
end

-- Where the figures of one column come from: the heading's tooltip lists them, so "where do these numbers come from"
-- can be answered inside the addon instead of by guessing.
local function SourceNote(est, s)
    local out = {}
    if not est or not s then return out end
    local label = Label(s)
    if est.value then
        local src = est.source == "VENDOR" and GC:L("CRAFT_SRC_VENDOR") or label
        out[#out + 1] = GC:L("CRAFT_TT_NUMBERS", GC:Money(est.value), src)
    end
    if est.cost then
        local bits = { label }
        if est.approxCost then bits[#bits + 1] = GC:L("CRAFT_SRC_APPROX") end
        if est.guarded then bits[#bits + 1] = GC:L("CRAFT_SRC_LIFTED") end
        if est.thin then bits[#bits + 1] = GC:L("CRAFT_SRC_THIN") end
        out[#out + 1] = GC:L("CRAFT_TT_REAGENTS", GC:Money(est.cost), table.concat(bits, ", "))
    end
    if est.vendorBuy then out[#out + 1] = GC:L("CRAFT_SRC_VENDORBUY") end
    if est.noAuction then out[#out + 1] = "|cfff87171" .. GC:L("CRAFT_SRC_NOAUCTION") .. "|r" end
    return out
end

function Panel:Render()
    local api, f = API(), self.frame
    if not api or not f then return end
    -- M10: with MAX switched on, the recipe that is selected now gets the amount the gold buys — silently, once per
    -- selection, so the number is right when the player clicks a recipe instead of after clicking MAX on its row
    local chosen = api.Selected()
    if GC:CraftMaxMode() then
        if chosen and chosen ~= self.maxFor then
            -- only a recipe that really got a number counts as done: a recipe whose price is still missing must be retried
            -- once the scan has filled the price book. Only the *failures* are throttled (per recipe), so clicking through
            -- recipes stays instant while an unpriced recipe cannot cost an estimate on every redraw.
            local failed = self.maxFailed == chosen and (Now() - (self.maxFailedAt or 0) < 3)
            if not failed then
                if self:ApplyMax(nil, nil, chosen, true) then
                    self.maxFor, self.maxFailed = chosen, nil
                else
                    self.maxFailed, self.maxFailedAt = chosen, Now()
                end
            end
        end
    else
        self.maxFor, self.maxFailed = nil, nil
    end
    local now = Now()
    local sources = GC:CraftSources()
    local n = #sources
    if n == 0 then f:Hide() return end
    local fold = GC.db.craftFold and true or false
    local pw = f.parentFrame and f.parentFrame:GetWidth() or 0
    if type(pw) ~= "number" or pw <= 0 then pw = 9999 end
    local width = math.min(pw, PAD * 2 + LABEL_W + COL_W * n)
    -- below one full column the numbers would be drawn outside the panel, over whatever is behind the window:
    -- keep the card at its minimum width instead (and clip what is longer than the frame)
    local minWidth = PAD * 2 + LABEL_W + COL_W
    if width < minWidth then width = minWidth end
    f:SetWidth(width)
    if f.SetClipsChildren then f:SetClipsChildren(true) end
    local colW = math.max(60, floor((width - PAD * 2 - LABEL_W) / n))
    -- the name and its line keep room left of the buttons even in a narrow window
    local headW = math.max(120, width - 2 * PAD - 28 - 190 - 40)
    local colX = function(c) return PAD + LABEL_W + (c - 1) * colW end

    -- the selected recipe at every source
    local sel = api.Selected()
    local r = sel and api.Recipe(sel) or nil
    local qty = GC:CraftQty()
    local ests, base = {}, nil
    if r then
        local memo = self:Memo()
        for c, s in ipairs(sources) do
            ests[c] = GC:CraftEstimate(r, memo, s.key)
            if qty > 1 then GC:CraftBatch(r, memo, s.key, qty, ests[c]) end
        end
        base = ests[1]
    end
    local model = { sources = sources, ests = ests, selected = r and r.name or nil, qty = qty }
    self.model = model

    -- head
    f.icon:SetTexture(base and base.icon or nil)
    f.icon:SetShown(base and base.icon and true or false)
    f.name:SetText(r and (r.name or "?") or (ACCENT .. GC:L("CRAFT_TITLE") .. "|r"))
    Place(f.name, f, PAD + 28, 9, headW)
    local sub
    if not r then sub = GC:L("CRAFT_PICK")
    elseif base and base.sec then
        sub = GC:L("CRAFT_SUB", (base.approxTime and "~" or "") .. Seconds(base.sec), GC:CraftCut())
    end
    f.sub:SetText(sub or "")
    Place(f.sub, f, PAD + 28, 24, headW)
    f.fold:ClearAllPoints()
    f.fold:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -9)
    f.fold.text:SetText(fold and "+" or "-")
    f.scan:ClearAllPoints()
    f.scan:SetPoint("RIGHT", f.fold, "LEFT", -4, 0)
    f.qty:ClearAllPoints()
    f.qty:SetPoint("RIGHT", f.scan, "LEFT", -4, 0)
    f.qty.text:SetText("x" .. qty)
    -- to the left of the amount: "what my gold buys", and a plain search at the house for what this recipe makes
    f.ah:ClearAllPoints()
    f.ah:SetPoint("RIGHT", f.qty, "LEFT", -4, 0)
    f.max:ClearAllPoints()
    f.max:SetPoint("RIGHT", f.ah, "LEFT", -4, 0)
    local ahOpen = AuctionHouseOpen()
    f.ah:SetAlpha(ahOpen and 1 or 0.4)
    f.max:SetAlpha((GC:CraftBudget() > 0) and 1 or 0.4)
    -- the star: only where the client knows stars, and it shows whether it is on
    local haveFav = GC:CraftFavs()
    f.fav:ClearAllPoints()
    f.fav:SetPoint("RIGHT", f.max, "LEFT", -4, 0)
    local favOn = GC:CraftFavOnly()
    f.fav.text:SetText(haveFav and (favOn and "|cffffd24d★|r" or "☆") or "")
    f.fav:SetAlpha(favOn and 1 or 0.55)
    if r and haveFav then f.fav:Show() else f.fav:Hide() end
    -- MAX is a switch, so it is reachable with and without a selection; the qty and AH buttons belong to a recipe
    f.max:SetOn(GC:CraftMaxMode())
    f.max:Show()
    if r then
        f.qty:Show()
        f.ah:Show()
    else
        f.qty:Hide()
        f.ah:Hide()
    end
    local canScan = GC:CanScan()
    f.scan:SetAlpha(canScan and 1 or 0.4)
    -- amber when the prices of this recipe are old (or there are none)
    local stale = r and Present("AUCTIONATOR") and self:StaleDays(r, self:Memo()) or nil
    self.stale = stale
    f.scan.text:SetText((stale and stale >= STALE_DAYS and ORANGE or "") .. GC:L("CRAFT_BTN_SCAN"))

    local y = 42
    for c = 1, MAX_COLS do f.head[c]:Hide() f.hit[c]:Hide() end
    for _, row in ipairs(f.rows) do
        row.label:Hide()
        for c = 1, MAX_COLS do row.cells[c]:Hide() end
    end
    f.status:Hide()
    f.buy:Hide()

    local state = base and (base.noOutput and "CRAFT_NO_ITEM" or base.cooldown and "CRAFT_COOLDOWN") or nil
    if not r then
        state = nil
    elseif state then
        f.status:SetText(GREY .. GC:L(state) .. "|r")
        Place(f.status, f, PAD, y, math.max(40, width - 2 * PAD), "LEFT")
        f.status:Show()
        y = y + ROW + 4
    else
        -- source tags
        local memo = self:Memo()
        local function ageOf(id)
            return Memo(memo, "AGE", id, function(_, i) return PriceDays(i) end)
        end
        for c, s in ipairs(sources) do
            local tag = Hex(s) .. Label(s) .. "|r"
            if s.key == "AUCTIONATOR" and r.outId then
                local age = ageOf(r.outId)
                tag = tag .. "  " .. (age and AgeText(age) or GREY .. GC:L("CRAFT_AGE_NONE") .. "|r")
            elseif s.key == "SAFE" then
                -- how old the prices of the reagents are that it buys at (the vendor ones do not age)
                local oldest, unknown = nil, false
                for _, rg in ipairs(r.reagents) do
                    if not VendorBuy(rg.id) then
                        local age = ageOf(rg.id)
                        if age then oldest = math.max(oldest or 0, age) else unknown = true end
                    end
                end
                local text = unknown and GREY .. GC:L("CRAFT_AGE_NONE") .. "|r" or oldest and AgeText(oldest) or nil
                if text then tag = tag .. GREY .. "  " .. GC:L("CRAFT_SAFE_BUY", "|r" .. text) .. "|r" end
            end
            f.head[c]:SetText(tag)
            Place(f.head[c], f, colX(c), y, colW - 6, "RIGHT")
            f.head[c]:Show()
            local hit = f.hit[c]
            hit.tip = "CRAFT_TT_" .. s.key
            hit.title = Label(s)
            hit.detail = SourceNote(ests[c], s)
            hit:ClearAllPoints()
            hit:SetPoint("TOPLEFT", f, "TOPLEFT", colX(c), -y)
            hit:SetSize(colW - 6, ROW)
            hit:Show()
        end
        y = y + ROW + 2
        local labels = { "CRAFT_ROW_RATE", "CRAFT_ROW_PROFIT", "CRAFT_ROW_COST", "CRAFT_ROW_VALUE", "CRAFT_ROW_QTY_PROFIT", "CRAFT_ROW_QTY_COST", "CRAFT_ROW_QTY_BEST" }
        for i, row in ipairs(f.rows) do
            if i <= 4 or qty > 1 then
                local h = i == 1 and 20 or ROW
                if i == 5 then
                    row.label:SetText(GC:L(labels[i], qty, base and base.sec and Duration(base.sec * qty) or "?"))
                elseif i == 6 then
                    row.label:SetText("")
                    f.buy:ClearAllPoints()
                    f.buy:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
                    f.buy:SetSize(LABEL_W - 6, ROW + 2)
                    f.buy:SetAlpha(canScan and 1 or 0.4)
                    f.buy:Show()
                else
                    row.label:SetText(GC:L(labels[i]))
                end
                Place(row.label, f, PAD, y + (i == 1 and 3 or 0), LABEL_W - 6, "LEFT")
                row.label:Show()
                for c = 1, n do
                    row.cells[c]:SetText(CellText(ests[c], i, qty))
                    Place(row.cells[c], f, colX(c), y, colW - 6, "RIGHT")
                    row.cells[c]:Show()
                end
                y = y + h
            end
        end
    end
    if not r then
        f.status:SetText(GREY .. GC:L("CRAFT_PICK") .. "|r")
        Place(f.status, f, PAD, y, width - 2 * PAD, "LEFT")
        f.status:Show()
        y = y + ROW + 4
    end

    -- the best recipes: per hour, or what the gold in the bags buys (the mode button)
    local top = self.top or {}
    if not fold and not self.job and (not self.top or not self.topAt or now - self.topAt >= self:TopSeconds()) then
        self.job = GC:CraftBestJob(api, sources, self:Memo(), GC:CraftMode() == "BUDGET" and GC:CraftBudget() or nil)
    end
    model.top = top
    local budgetMode = GC:CraftMode() == "BUDGET"
    local list = budgetMode and (self.topBudget or {}) or top
    model.budget = budgetMode and list or nil
    -- the player's own order: SortView works on a copy, the job's tables stay as they are
    local sortKey, sortDir = GC:CraftSortKey(), GC:CraftSortDir()
    -- a key that belongs to the other mode says nothing here: a price column is no number in the "my gold" list and a
    -- "crafts" column is no price source. Such a key falls back to the list's own order instead of sorting everything
    -- to nothing.
    local known = sortKey == "default" or sortKey == SORT_NAME
    if not known and budgetMode then
        for _, k in ipairs(BUDGET_KEYS) do if k == sortKey then known = true end end
    elseif not known then
        for _, s in ipairs(sources) do if s.key == sortKey then known = true end end
    end
    if not known then sortKey = "default" end
    local view = SortView(list, sortKey, sortDir, budgetMode)
    model.view, model.sortKey, model.sortDir = view, sortKey, sortDir
    f.sep:Hide() f.bestTitle:Hide() f.mode:Hide()
    for _, row in ipairs(f.best) do
        row.hit:Hide()
        row.name:Hide()
        row.ah:Hide()
        row.max:Hide()
        for c = 1, MAX_COLS do row.cells[c]:Hide() row.bars[c]:Hide() end
    end
    for c = 1, MAX_COLS do f.sortHdr[c]:Hide() end
    -- the two row buttons hold their width out of the columns, so the numbers keep their room
    local actW = 64
    local listW = math.max(LABEL_W + 60, width - 2 * PAD - actW)
    local lcolW = math.max(60, floor((listW - LABEL_W) / n))
    local lcolX = function(c) return PAD + LABEL_W + (c - 1) * lcolW end
    model.listW, model.lcolW = listW, lcolW
    -- the list head and its mode button stay even when the list is empty: otherwise the mode could not be switched
    -- from the panel at all when nothing is rated
    if not fold then
        y = y + 4
        f.sep:ClearAllPoints()
        f.sep:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
        f.sep:SetWidth(width - 2 * PAD)
        f.sep:Show()
        y = y + 5
        if budgetMode then
            local srcLabel = ""
            for _, s in ipairs(sources) do if s.key == self.budgetKey then srcLabel = Label(s) end end
            f.bestTitle:SetText(GC:L("CRAFT_BUDGET_TITLE", GC:Money(self.budgetGold or GC:CraftBudget()), GC:CraftBuffer(), srcLabel))
        else
            f.bestTitle:SetText(GC:L("CRAFT_BEST"))
        end
        Place(f.bestTitle, f, PAD, y, math.max(40, width - 2 * PAD - 124), "LEFT")
        f.bestTitle:Show()
        f.mode.text:SetText(GC:L(budgetMode and "CRAFT_MODE_BUDGET" or "CRAFT_MODE_RATE"))
        f.mode:ClearAllPoints()
        f.mode:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(y - 3))
        f.mode:Show()
        y = y + ROW + 4
        -- the sortable headings, on the columns of the rows below; the "my gold" list has one that walks through its
        -- numbers instead of five columns, because its rows are a single line
        local active = sortKey
        if budgetMode and active == "default" then active = "profit" end
        local caret = sortDir == 1 and " ▲" or " ▼"
        local function sortHead(idx, text, key, cycle, x, w, justify)
            local b = f.sortHdr[idx]
            b.key, b.cycle, b.title = key, cycle, text
            local on = (key and sortKey == key) or (cycle and sortKey ~= SORT_NAME)
            if cycle then b.key = active end
            b.text:SetText((on and ORANGE or GREY) .. text .. (on and caret or "") .. "|r")
            b.text:SetJustifyH(justify)
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
            b:SetSize(w, ROW + 2)
            b:Show()
        end
        sortHead(1, GC:L("CRAFT_SORT_NAME"), SORT_NAME, nil, PAD, LABEL_W - 6, "LEFT")
        if budgetMode then
            sortHead(2, GC:L("CRAFT_SORT_HEAD") .. " " .. GC:CraftSortLabel(active), active, true,
                PAD + LABEL_W, math.max(80, listW - LABEL_W), "LEFT")
        else
            for c, s in ipairs(sources) do
                sortHead(c + 1, Label(s), s.key, nil, lcolX(c), lcolW - 6, "RIGHT")
            end
        end
        y = y + ROW + 3
        if #view == 0 and not self.job then
            local key = budgetMode and "CRAFT_BUDGET_NONE" or "CRAFT_BEST_NONE"
            if GC:CraftFavOnly() then key = "CRAFT_FAV_NONE" end
            f.status:SetText(GREY .. GC:L(key) .. "|r")
            Place(f.status, f, PAD, y, width - 2 * PAD, "LEFT")
            f.status:Show()
            y = y + ROW + 4
        end
        local best = {}
        if not budgetMode then
            for _, e in ipairs(view) do
                for key, v in pairs(e.rates) do if v > (best[key] or 0) then best[key] = v end end
            end
        end
        for i, e in ipairs(view) do
            local row = f.best[i]
            if not row then break end -- the list keeps more than it draws: the rows are the screen
            row.hit.recipe = e.id
            row.hit.recipeName = e.name
            row.hit:ClearAllPoints()
            row.hit:SetPoint("TOPLEFT", f, "TOPLEFT", PAD - 4, -(y - 1))
            row.hit:SetSize(listW + 8, ROW + 3)
            if e.id ~= nil and api.Select ~= nil then row.hit:Show() else row.hit:Hide() end
            row.name:SetText(format("%d. %s", i, e.name or "?"))
            Place(row.name, f, PAD, y, LABEL_W - 6, "LEFT")
            row.name:Show()
            -- this row's product at the house, and what the gold buys for this row
            local bx = PAD + listW + 2
            local prodId = e.outId
            if not prodId and api.Recipe then
                local rr = api.Recipe(e.id)
                prodId = rr and rr.outId
            end
            row.ah.product = prodId
            row.ah:ClearAllPoints()
            row.ah:SetPoint("TOPLEFT", f, "TOPLEFT", bx, -(y - 1))
            row.ah:SetSize(26, ROW + 1)
            row.ah:SetAlpha(ahOpen and 1 or 0.4)
            if e.id then row.ah:Show() else row.ah:Hide() end
            row.max.recipe = e.id
            row.max.preset = budgetMode and e.n or nil
            row.max.key = budgetMode and self.budgetKey or nil
            row.max:ClearAllPoints()
            row.max:SetPoint("TOPLEFT", f, "TOPLEFT", bx + 28, -(y - 1))
            row.max:SetSize(34, ROW + 1)
            if e.id then row.max:Show() else row.max:Hide() end
            if budgetMode then
                local why = e.why and GREY .. " " .. GC:L("CRAFT_WHY_" .. string.upper(e.why)) .. "|r" or ""
                -- the row's own rate: the same arithmetic the column above uses (profit per hour of crafting), so a
                -- row can be compared with the per-hour columns instead of being read as a contradiction
                local perHour = (e.sec and e.sec > 0) and floor(e.profit * 3600 / e.sec) or 0
                row.cells[1]:SetText(GC:L("CRAFT_BUDGET_ROW", e.n, GC:Money(e.cost), Signed(e.profit), e.roi,
                    GC:Money(perHour), Duration(e.sec)) .. why)
                Place(row.cells[1], f, PAD + LABEL_W, y, math.max(60, listW - LABEL_W), "LEFT")
                row.cells[1]:Show()
            else
                for c, s in ipairs(sources) do
                    local v = e.rates[s.key]
                    row.cells[c]:SetText(v and ((e.approx[s.key] and "~" or "") .. Rate(v)) or (GREY .. "-|r"))
                    Place(row.cells[c], f, lcolX(c), y, lcolW - 6, "RIGHT")
                    row.cells[c]:Show()
                    if v then PlaceBar(row.bars[c], f, lcolX(c) + 6, y + ROW, lcolW - 12, v / (best[s.key] or v), s) end
                end
            end
            y = y + ROW + 4
        end
    end
    f:SetHeight(y + 8)
    self.sel, self.at, self.dirty = sel, now, false
end

-- days since the oldest auction price among the product and the reagents (that no vendor sells) of a recipe; math.huge when
-- one has never been seen
function Panel:StaleDays(r, memo)
    local oldest = 0
    local function look(id)
        if not id then return end
        local age = Memo(memo, "AGE", id, function(_, i) return PriceDays(i) end)
        if not age then oldest = math.huge elseif age > oldest then oldest = age end
    end
    look(r.outId)
    for _, rg in ipairs(r.reagents) do
        if not VendorBuy(rg.id) then look(rg.id) end
    end
    return oldest
end

function Panel:OpenRecipe(id, name)
    local api = API()
    if not id or not api or not api.Select then return false end
    local ok = api.Select(id, name)
    self.dirty = true
    -- a click that cannot open the recipe says why instead of doing nothing at all
    if not ok then
        GC:Print(GC:L("CRAFT_SEL_FAIL", tostring(name or id)))
    end
    return ok and true or false
end

-- a click on a column heading: the same column flips the direction, a new one starts in its natural direction. The
-- "my gold" list has one heading that walks through its numbers (crafts, cost, profit, return, time) instead of five
-- columns, because its rows are one line
function Panel:SortClick(b)
    local key = b.key
    if b.cycle then
        local shift = IsShiftKeyDown and IsShiftKeyDown()
        if shift then
            GC:CraftSortSet(key)
        else
            local cur, nextKey = GC:CraftSortKey(), nil
            local at = 0
            for i, k in ipairs(BUDGET_KEYS) do
                if k == cur then at = i end
            end
            nextKey = BUDGET_KEYS[(at % #BUDGET_KEYS) + 1]
            GC.db.craftSortKey, GC.db.craftSortDir = nextKey, (nextKey == SORT_NAME) and 1 or -1
        end
    elseif key then
        GC:CraftSortSet(key)
    else
        return false
    end
    self.dirty = true
    self:Render()
    return true
end

-- a plain search at the house for one item (the selected recipe's product, or the product of a list row) and what the
-- current amount costs there; the amount is a plan, not an order
function Panel:SearchAH(itemID, qty)
    local api = API()
    if not api then return false end
    if not itemID then
        local sel = api.Selected()
        local r = sel and api.Recipe(sel) or nil
        itemID = r and r.outId or nil
    end
    if not itemID then
        GC:Print(GC:L("CRAFT_NO_ITEM"))
        return false
    end
    return GC:CraftSearchAH(itemID, qty or GC:CraftQty())
end

-- the largest number of crafts the gold in the bags buys at one source, found by the same batch cost the table shows:
-- a binary search over the offers, so the number it sets is the number the table would price
function Panel:MaxQty(r, key)
    local budget = GC:CraftBudget()
    if not r or not key or not budget or budget <= 0 then return nil end
    local memo = self:Memo()
    local base = GC:CraftEstimate(r, memo, key)
    if not base or base.noOutput or base.missing or not base.cost or base.cost <= 0 then return nil end
    local function costAt(n)
        if n <= 1 then return base.cost end
        local est = {}
        for k, v in pairs(base) do est[k] = v end
        GC:CraftBatch(r, memo, key, n, est)
        return est.bCost or base.cost * n
    end
    local one = costAt(1)
    if not one then return nil end
    if one > budget then return 0, one end
    local lo, hi = 1, CRAFT_MAX_QTY
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        local c = costAt(mid)
        if c and c <= budget then lo = mid else hi = mid - 1 end
    end
    return lo, costAt(lo)
end

-- sets the amount to what the gold buys and says what it costs; nothing is bought. preset = the crafts of a "my gold"
-- row, key = the source to price at, id = the recipe of the clicked row (else the selected one)
-- M10: MAX as a mode. Switched on, every recipe that becomes the selected one gets the amount the gold buys — the player
-- clicks a recipe and the number is right, instead of clicking MAX on every row.
function GC:CraftMaxMode()
    return (self.db and self.db.craftMaxMode) and true or false
end

function GC:CraftMaxModeSet(on)
    if not self.db then return false end
    self.db.craftMaxMode = on and true or false
    Panel.dirty = true
    return self.db.craftMaxMode
end

function Panel:ApplyMax(preset, key, id, silent)
    local api = API()
    if not api then return nil end
    if preset and preset >= 1 then
        local n = GC:CraftQtySet(preset)
        GC:Print(GC:L("CRAFT_MAX_SET_N", n, GC:Money(GC:CraftBudget())))
        self.dirty = true
        self:Render()
        return n
    end
    local r = id and api.Recipe(id) or nil
    if not r then
        local sel = api.Selected()
        r = sel and api.Recipe(sel) or nil
    end
    if not r then
        if not silent then GC:Print(GC:L("CRAFT_PICK")) end
        return nil
    end
    if not key then
        local sources = GC:CraftSources()
        key = sources[1] and sources[1].key
        for _, s in ipairs(sources) do if s.key == "SAFE" then key = "SAFE" end end
    end
    local n, cost = self:MaxQty(r, key)
    if not n or n <= 0 then
        if not silent then GC:Print(GC:L("CRAFT_MAX_NONE")) end
        return nil
    end
    GC:CraftQtySet(n)
    local left = GC:CraftBudget() - (cost or 0)
    if not silent then
        GC:Print(GC:L("CRAFT_MAX_SET", n, GC:Money(cost or 0), GC:Money(left > 0 and left or 0)))
    end
    self.dirty = true
    if not silent then self:Render() end
    return n
end

-- while a search of the auction house is running the best recipes follow the new prices faster
function Panel:TopSeconds()
    if self.scanAt and Now() - self.scanAt < SCAN_WINDOW then return 8 end
    return TOP_SECONDS
end

-- the prices asked once and kept for a while: the recipes share reagents, and the selected recipe and the best list share
-- the prices of all of them. A new one after a search at the auction house, when the prices are coming in.
function Panel:Memo()
    local now = Now()
    local ttl = (self.scanAt and now - self.scanAt < SCAN_WINDOW) and 8 or PRICE_SECONDS
    if not self.memo or not self.memoAt or now - self.memoAt >= ttl then
        self.memo, self.memoAt = {}, now
    end
    return self.memo
end

-- a few recipes of the running pass per frame, at most about 4 ms; the list shows when the pass is done
local STEP_MS = 4
function Panel:StepJob()
    local job = self.job
    local t0 = debugprofilestop and debugprofilestop()
    -- the budget is checked before a recipe starts: one recipe costs a recipe lookup plus a price for every reagent,
    -- so testing it afterwards always overran it by one recipe
    for _ = 1, t0 and 400 or 1 do
        if t0 and debugprofilestop() - t0 >= STEP_MS then return end
        if job:Step(t0 and 1 or 15) then
            self.job = nil
            self.top, self.topAt = job:Result(), Now()
            self.topBudget, self.budgetKey, self.budgetGold = job.budget and job.budgetList or nil, job.budgetKey, job.budget
            if (GC:CraftMode() == "BUDGET") ~= (job.budget ~= nil) then self.topAt = nil end -- the mode changed meanwhile
            self:Render()
            return
        end
    end
end

-- under the window; above it where the bottom of the screen would cut the panel
function Panel:Reposition()
    local f, parent = self.frame, self.frame and self.frame.parentFrame
    if not f or not parent then return end
    local bottom, pbottom, h = f:GetBottom(), parent:GetBottom(), f:GetHeight()
    if not self.above and type(bottom) == "number" and bottom < 0 then
        self.above = true
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT", parent, "TOPLEFT", 0, -2)
    elseif self.above and type(pbottom) == "number" and type(h) == "number" and pbottom - h + 2 >= 0 then
        self.above = false
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, 2)
    end
end

function Panel:OnUpdate(dt)
    -- a running pass stands still while the panel is hidden (another player's window, the switch off, closed):
    -- it burns its budget for nothing otherwise
    if self.job and self.frame and self.frame:IsShown() then self:StepJob() end
    self.acc = (self.acc or 0) + (dt or 0)
    if self.acc < POLL then return end
    self.acc = 0
    local api = API()
    if not api or not GC.db or GC.db.craft == false or #GC:CraftSources() == 0 or Foreign() then
        if self.frame then self.frame:Hide() end
        return
    end
    self.frame:Show()
    self:Reposition()
    if self.dirty or api.Selected() ~= self.sel or not self.at or Now() - self.at >= RENDER_SECONDS then
        self:Render()
    end
end

-- the window the panel hangs under: the Retail profession window or the Classic one
local function ParentFrame()
    local pf = _G.ProfessionsFrame
    if type(pf) == "table" and pf.CreateFontString then return pf end
    local tf = _G.TradeSkillFrame
    if type(tf) == "table" and tf.CreateFontString then return tf end
    return nil
end

function Panel:Open(tries)
    if not GC.db or GC.db.craft == false or not API() then return end
    self.top, self.topAt, self.dirty = nil, nil, true
    local parent = ParentFrame()
    if not parent then
        -- the window loads on demand: it may not exist yet when the event comes
        if (tries or 0) < 5 and C_Timer and C_Timer.After then
            C_Timer.After(0.3, function() self:Open((tries or 0) + 1) end)
        end
        return
    end
    if not self.frame then self:Build(parent) end
    if #GC:CraftSources() == 0 or Foreign() then self.frame:Hide() return end
    self.frame:Show()
    self:Render()
end

-- M10: "/koalagold craft prices" — every price that goes into the open recipe, per source, so the figures on the panel
-- can be checked instead of guessed. Read only, nothing is bought.
function GC:CraftPriceDump()
    local api = API()
    if not api then self:Print(self:L("CRAFT_PRICES_NONE")) return end
    local sel = api.Selected()
    local r = sel and api.Recipe(sel) or nil
    if not r then self:Print(self:L("CRAFT_PICK")) return end
    self:Print(self:L("CRAFT_PRICES_HEAD"))
    local function line(id)
        if not id then return end
        local name = ItemName(id) or self:L("CRAFT_PRICES_NONE")
        local function money(v) return v and self:Money(v) or "-" end
        self:Print(self:L("CRAFT_PRICES_ITEM", name, id,
            money(Positive(TsmValue("DBMarket", id))),
            money(Positive(TsmValue("DBRegionSaleAvg", id))),
            money(Positive(AuctionatorPrice(id))),
            money(Positive(VendorBuy(id)))))
    end
    line(r.outId)
    for _, rg in ipairs(r.reagents or {}) do line(rg.id) end
    self:Print(self:L("CRAFT_PRICES_NOTE"))
end

-- /goldclock craft [on | off | cut 5 | rate 0.25 | scan]: what the panel does and why it may be silent
function GC:CraftCommand(arg)
    local low = string.lower(tostring(arg or ""))
    local cut = low:match("^cut%s+(%d+)")
    if cut then
        self.db.craftCut = math.min(50, tonumber(cut))
        Panel.dirty, Panel.topAt, Panel.memo = true, nil, nil
        self:Print(self:L("CRAFT_CUT_SET", self:CraftCut()))
        return
    end
    local rate = low:match("^rate%s+([%d%.,]+)")
    if rate then
        self.db.craftRate = math.min(1, tonumber((rate:gsub(",", "."))) or DEFAULT_RATE)
        Panel.dirty, Panel.topAt, Panel.memo = true, nil, nil
        self:Print(self:L("CRAFT_RATE_SET", self:CraftMinRate()))
        return
    end
    local qty = low:match("^qty%s+(%d+)")
    if qty then
        local n = self:CraftQtySet(tonumber(qty))
        Panel.dirty = true
        self:Print(self:L("CRAFT_QTY_SET", n))
        return
    end
    if low == "fav" or low == "favorites" or low == "favourites" then
        self:CraftFavToggle()
        Panel.dirty = true
        return
    end
    -- M10: MAX as a mode (on/off/toggle)
    if low == "max" or low == "max on" or low == "max off" then
        local want = low == "max" and not self:CraftMaxMode() or (low == "max on")
        self:CraftMaxModeSet(want)
        Panel.maxFor = nil
        Panel.dirty = true
        self:Print(self:L(want and "CRAFT_MAXMODE_ON" or "CRAFT_MAXMODE_OFF"))
        if want then Panel:ApplyMax() end
        return
    end
    -- where the numbers come from: every source asked for every item of the open recipe
    if low == "prices" or low == "preise" or low == "why" then
        self:CraftPriceDump()
        return
    end
    if low == "scan" then
        self:CraftScan(false)
        return
    end
    local buffer = low:match("^buffer%s+(%d+)") or low:match("^puffer%s+(%d+)")
    if buffer then
        self.db.craftBuffer = math.min(90, tonumber(buffer))
        Panel.dirty, Panel.topAt, Panel.topBudget = true, nil, nil
        self:Print(self:L("CRAFT_BUFFER_SET", self:CraftBuffer()))
        return
    end
    if low == "budget" or low == "mode budget" then
        self.db.craftMode = "BUDGET"
        Panel.dirty, Panel.topAt, Panel.topBudget = true, nil, nil
        self:Print(self:L("CRAFT_MODE_SET", self:L("CRAFT_MODE_BUDGET")))
        return
    end
    if low == "mode rate" then
        self.db.craftMode = "RATE"
        Panel.dirty, Panel.topAt = true, nil
        self:Print(self:L("CRAFT_MODE_SET", self:L("CRAFT_MODE_RATE")))
        return
    end
    if low == "prices clear" or low == "preise leeren" then
        self:CraftBookClear()
        self:Print(self:L("CRAFT_BOOK_CLEARED"))
        return
    end
    if low == "prices" or low == "preise" then
        local n, newest, oldest = self:CraftBookInfo()
        if n == 0 then
            self:Print(self:L("CRAFT_BOOK_EMPTY"))
        else
            self:Print(self:L("CRAFT_BOOK_INFO", n, AgeText(newest), AgeText(oldest)))
        end
        return
    end
    if low == "on" or low == "an" then self.db.craft = true
    elseif low == "off" or low == "aus" then self.db.craft = false
        if Panel.frame then Panel.frame:Hide() end
    end
    local api = API()
    local parent = ParentFrame()
    self:Print(self:L("CRAFT_STATUS", self:L(self.db.craft == false and "SET_OFF" or "SET_ON"), self:CraftCut(),
        self:HasAuctionSource() or self:L("STATUS_NONE"), api == Retail and "Retail" or api == Classic and "Classic" or self:L("STATUS_NONE"),
        parent and parent:GetName() or self:L("STATUS_NONE"), self:CraftMinRate(), self:CraftQty(), self:CraftSortLabel(self:CraftSortKey())))
    -- does TSM have a sale rate for what is selected? (without data nothing is hidden by the limit)
    if Present("TSM") and api then
        local sel = api.Selected()
        local r = sel and api.Recipe(sel)
        local rate = r and r.outId and SaleRate(r.outId)
        self:Print(self:L("CRAFT_RATE_INFO", r and (r.name or "?") or "-", rate and format("%.2f", rate) or self:L("CRAFT_RATE_NODATA")))
    end
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "TRADE_SKILL_UPDATE", "GET_ITEM_INFO_RECEIVED", "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_RECEIVED", "AUCTION_HOUSE_SHOW" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
        GC:CraftNoteListing(arg1)
        -- a running offer check waits for exactly this item's rows
        GC:CraftDepthSeen(arg1)
    elseif event == "AUCTION_HOUSE_SHOW" then
        -- once per visit: say so when the saved prices are old
        if GC.db and GC.db.craft ~= false and Present("AUCTIONATOR") then
            local n, newest = GC:CraftBookInfo()
            if n > 0 and newest and newest >= STALE_DAYS then GC:Print(GC:L("CRAFT_STALE_HINT", n, floor(newest))) end
        end
    elseif event == "TRADE_SKILL_SHOW" then
        Panel:Open()
    elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" or event == "TRADE_SKILL_UPDATE" then
        Panel.dirty = true
    elseif Panel.frame and Panel.frame:IsShown() then
        Panel.dirty = true -- an item name or price arrived
    end
end)

-- ---------------------------------------------------------------------------------------------------------------------
-- the recipe tooltip: what one craft of the hovered recipe costs and what it brings, per price source, after the
-- house's cut. It also works for a recipe that is not learned yet — the reagent list is in the tooltip anyway, and a
-- price addon says nothing of its own there.
-- ---------------------------------------------------------------------------------------------------------------------
-- which recipe is under the mouse. Two sources, no guessing from a frame id:
--   * the classic house builds the tooltip through GameTooltip:SetTradeSkillItem(index); the hook passes that index in
--   * the modern list button carries the recipe id itself (recipeID / recipeInfo.recipeID / recipeSchematic.recipeID)
-- A frame's GetID() is deliberately NOT used: MerchantItem1 has one too, and hovering a merchant item would then be
-- rated as if it were a recipe.
local function HoveredRecipe(tip, index)
    local api = API()
    if not api then return nil end
    if index and index > 0 then
        local r = api.Recipe(index)
        if r then return r end
    end
    local owner = tip and tip.GetOwner and tip.GetOwner(tip)
    if type(owner) ~= "table" then return nil end
    local id = tonumber(owner.recipeID)
    if not id and type(owner.recipeInfo) == "table" then id = tonumber(owner.recipeInfo.recipeID) end
    if not id and type(owner.recipeSchematic) == "table" then id = tonumber(owner.recipeSchematic.recipeID) end
    if not id then return nil end
    return api.Recipe(id)
end

local RECIPE_TTL = 20 -- seconds a rated recipe stays rated: hovering down the list must not ask the addons per row
local recipeCache, recipeCacheCount = {}, 0
local RECIPE_CACHE_MAX = 400

-- one row per price source for a recipe: { key, label, hex, est }. A recipe that makes no item has nothing to sell
-- and gets no rows at all.
function GC:RecipeProfit(r)
    if not r or r.noOutput or not r.outId then return {} end
    local id = tonumber(r.id)
    local sources = self:CraftSources()
    local now = Now()
    -- the rate of the cut and the set of price addons belong to the answer: a new cut or a newly loaded addon must not
    -- be served from the old cache
    local key = id and (id .. "|" .. self:CraftCut() .. "|" .. #sources)
    local hit = key and recipeCache[key]
    if hit and now - hit.at < RECIPE_TTL then return hit.rows end
    local memo, out = {}, {}
    for _, s in ipairs(sources) do
        local est = self:CraftEstimate(r, memo, s.key)
        if est and not est.noOutput then out[#out + 1] = { key = s.key, label = Label(s), hex = Hex(s), est = est } end
    end
    if key then
        if recipeCacheCount >= RECIPE_CACHE_MAX then
            recipeCache, recipeCacheCount = {}, 0
        end
        recipeCacheCount = recipeCacheCount + 1
        recipeCache[key] = { at = now, rows = out }
    end
    return out
end

-- the lines for one recipe; returns true when something was written
function GC:RecipeTooltip(tip, index)
    if not tip or type(tip.AddLine) ~= "function" or tip.koalaGoldRecipe then return false end
    local r = HoveredRecipe(tip, index)
    if not r or r.noOutput then return false end
    local rows = self:RecipeProfit(r)
    if #rows == 0 then return false end
    tip:AddLine(" ")
    tip:AddLine(ACCENT .. self:L("RECIPE_TITLE") .. "|r", 1, 1, 1, false)
    for _, row in ipairs(rows) do
        local est = row.est
        local colour, text
        if est.missing then
            colour, text = GREY, self:L("RECIPE_NO_COST")
        elseif est.noValue then
            colour, text = GREY, self:L("RECIPE_NO_PRICE")
        elseif not est.profit then
            -- priced reagents but no margin to compute: say so instead of showing a fake zero
            colour, text = GREY, "?"
        else
            local pct = (est.cost and est.cost > 0) and floor(est.profit / est.cost * 100 + 0.5) or nil
            local marks = (est.thin and RED .. "!" or "") .. (est.approxCost and ORANGE .. "~" or "")
            colour = est.profit >= 0 and GREEN or RED
            text = Signed(est.profit) .. (pct and format("  (%+d %%)", pct) or "") .. marks
        end
        tip:AddLine(row.hex .. row.label .. "|r  " .. colour .. text .. "|r", 1, 1, 1, true)
    end
    tip.koalaGoldRecipe = r.id
    return true
end

local recipeHooked = false
function GC:HookRecipeTooltip()
    if recipeHooked or type(GameTooltip) ~= "table" then return false end
    recipeHooked = true
    -- the classic house builds its recipe tooltip through this call, which also carries the row index
    if type(GameTooltip.SetTradeSkillItem) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc(GameTooltip, "SetTradeSkillItem", function(self, index) GC:RecipeTooltip(self, index) end)
    end
    -- the modern window builds the lines itself: the owner of the tooltip is the recipe button
    if type(GameTooltip.HookScript) == "function" then
        GameTooltip:HookScript("OnShow", function(self) GC:RecipeTooltip(self) end)
        GameTooltip:HookScript("OnHide", function(self) self.koalaGoldRecipe = nil end)
    end
    return true
end

GC:HookRecipeTooltip()
