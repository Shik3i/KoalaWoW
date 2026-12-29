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
local MIN_CRAFT_SEC = 1.5     -- GCD / server floor for hourly rate realism
local DEFAULT_CUT = 5         -- percent of the sale the auction house keeps
local DEFAULT_RATE = 0.25     -- TSM: recipes selling slower than this (sale rate 0 to 1) are not shown
local SCAN_MAX = 150          -- items of one search at the auction house
local SCAN_WINDOW = 600       -- seconds after a search in which the best list refreshes faster
local PRICE_SECONDS = 30      -- how long prices asked of the price addons are kept
local BOOK_DELAYS = { 4, 12, 30, 90 } -- seconds after a search at which the book reads Auctionator again
local QTYS = { 1, 5, 10, 20, 50, 100 } -- the amounts the button cycles through
local CRAFT_MAX_QTY = 9999   -- the most crafts MAX sets: the panel plans, it does not order
local STALE_DAYS = 3        -- prices older than this make the update button amber and the auction house tell
local LADDER_UNITS = 1000    -- how many pieces of a listing are kept as the ladder of offers (cheapest first)
local LADDER_ROWS = 200      -- and how many rows of it are read
local BEST_MAX = 1000        -- the most crafts the "worth it up to" search goes through
local DEPTH_UNITS = 10       -- used by the depth report summary (average of cheapest N pieces)
local DEPTH_DAYS = 7         -- a depth reading older than this is not trusted any more
local BOOK_ITEMS = 1500      -- the most items the price book keeps per realm and faction (oldest seen goes first)
local GUARD_FRACTION = 0.6   -- the safe column: an Auctionator price below this share of TSM's market value is not believed
local BAIT_MAX_UNITS = 2     -- product sale bait protection: ignore 1..2 cheap outlier pieces
local BAIT_WALL_UNITS = 5    -- ...when a real wall of at least 5 pieces sits above it
local BAIT_FRACTION = 0.70   -- ...and the outlier is below 70% of that wall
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

-- Common unlimited NPC vendor crafting supplies (base copper per 1 unit before faction discount).
-- Combined with Auctionator.API.v1.GetVendorPriceByItemID so vendor items work even without visiting a vendor.
local VENDOR_SUPPLIES = {
    [159] = 5,     -- Refreshing Spring Water
    [1179] = 125,  -- Ice Cold Milk
    [1205] = 500,  -- Melon Juice
    [1645] = 2000, -- Moonberry Juice
    [1708] = 1000, -- Sweet Nectar
    [2320] = 10,   -- Coarse Thread
    [2321] = 100,  -- Fine Thread
    [2324] = 25,   -- Bleach
    [2325] = 1000, -- Black Dye
    [2604] = 50,   -- Red Dye
    [2605] = 100,  -- Green Dye
    [2678] = 10,   -- Mild Spices
    [2692] = 40,   -- Hot Spices
    [2880] = 100,  -- Weak Flux
    [2928] = 150,  -- Dust of Decay
    [2930] = 1000, -- Essence of Agony
    [3371] = 5,    -- Empty Vial
    [3372] = 40,   -- Leaded Vial
    [3466] = 2000, -- Strong Flux
    [3713] = 160,  -- Soothing Spices
    [3857] = 500,  -- Coal
    [4289] = 50,   -- Salt
    [4291] = 500,  -- Silken Thread
    [4340] = 350,  -- Gray Dye
    [4341] = 500,  -- Yellow Dye
    [4342] = 2500, -- Purple Dye
    [4399] = 200,  -- Wooden Stock
    [4400] = 2000, -- Heavy Stock
    [4470] = 38,   -- Simple Wood
    [5140] = 200,  -- Flash Powder
    [5141] = 250,  -- Lethargy Root
    [5173] = 100,  -- Deathweed
    [5530] = 400,  -- Blinding Powder
    [6217] = 124,  -- Copper Rod
    [6260] = 50,   -- Blue Dye
    [6261] = 1000, -- Orange Dye
    [8343] = 2000, -- Heavy Silken Thread
    [8766] = 2400, -- Morning Glory Dew
    [8923] = 400,  -- Essence of Pain
    [8924] = 500,  -- Dust of Deterioration
    [8925] = 500,  -- Crystal Vial
    [10290] = 2500,-- Pink Dye
    [10647] = 2000,-- Engineer's Ink
    [10648] = 125, -- Blank Parchment
    [11291] = 4500,-- Star Wood
    [14341] = 5000,-- Rune Thread
}

local function NetPrice(gross, cut)
    gross = floor(gross + 0.5)
    return gross - floor(gross * cut / 100)
end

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
-- vendor sell price, whether the item binds when picked up (an auction price means nothing then), its icon and maxStack
local function ItemMeta(id)
    id = Num(id) -- 0 and a missing id are not items: no lookup and no load request for them
    if not id then return nil end
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name, _, _, _, _, _, _, maxStack, _, icon, sell, _, _, bind = pcall(get, id)
    if not ok or Safe(name) == nil then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil
    end
    return Num(sell), Safe(bind) == 1, Safe(icon), Num(maxStack)
end

local function ItemMaxStack(id)
    id = Num(id)
    if not id then return 1 end
    if C_Item and type(C_Item.GetItemMaxStackSizeByID) == "function" then
        local ok, ms = pcall(C_Item.GetItemMaxStackSizeByID, id)
        ms = ok and Num(ms) or nil
        if ms then return floor(ms) end
    end
    local _, _, _, ms = ItemMeta(id)
    return ms and floor(ms) or 1
end

local function ItemFamily(id)
    id = Num(id)
    if not id then return 0 end
    if C_Item and type(C_Item.GetItemFamily) == "function" then
        local ok, fam = pcall(C_Item.GetItemFamily, id)
        fam = ok and tonumber(Safe(fam)) or nil
        if fam and fam >= 0 then return fam end
    end
    return 0
end

local function CastSeconds(spellID)
    local ms
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and type(info) == "table" then ms = tonumber(Safe(info.castTime)) end
    end
    if ms == nil and GetSpellInfo then
        local ok, _, _, _, cast = pcall(GetSpellInfo, spellID) -- name, rank, icon, castTime
        if ok then ms = tonumber(Safe(cast)) end
    end
    if ms and ms == ms and ms >= 0 then return ms / 1000 end
    return nil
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

function GC:TsmInstalled()
    local api = _G.TSM_API
    return type(api) == "table" and type(api.GetCustomPriceValue) == "function"
end

function GC:AuctionatorInstalled()
    local api = _G.Auctionator
    local v1 = type(api) == "table" and type(api.API) == "table" and api.API.v1
    return type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function"
end

local Present
function Present(key)
    if key == "TSM" then
        return GC:TsmEnabled() and GC:TsmInstalled()
    elseif key == "AUCTIONATOR" then
        return GC:AuctionatorEnabled() and GC:AuctionatorInstalled()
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
            -- Auctionator's age has 1-day resolution: an age=0 reading from an earlier scan today must not clobber
            -- a live AH orderbook listing captured within the last 24h unless the player just ran an explicit scan.
            local liveToday = (not fresh) and age == 0 and e[5] and e[5] <= now and (now - e[5]) < 86400
            if not liveToday and seen >= e[2] then e[1], e[2] = p, seen end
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

-- raw compressed ladder { p1, q1, p2, q2, ... } and totalVolume when fresh & matching current price
local function RawLadder(id, price)
    local e = Entry(id)
    if not (e and type(e[6]) == "table" and #e[6] >= 2) then return nil, nil end
    if not ListingFits(e, price or AuctionatorPrice(id)) then return nil, nil end
    local vol = tonumber(e[7])
    if not vol then
        vol = 0
        local l = e[6]
        for i = 2, #l, 2 do vol = vol + (tonumber(l[i]) or 0) end
    end
    return e[6], vol
end

-- write sorted { { unitPrice, qty }, ... } rows into the realm orderbook (no watch gate: always capture AH listings)
local function WriteLadderEntry(itemID, rows, now, totalVol)
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    local d, got = DepthOf(rows)
    if not d then return false end
    local book = Book(true)
    if not book then return false end
    now = now or Epoch()
    local e = Entry(itemID)
    if not e then
        e = { rows[1][1], now }
        book[itemID] = e
        local count, oldestId, oldestAt = 0, nil, math.huge
        for id, x in pairs(book) do
            count = count + 1
            local at = type(x) == "table" and math.max(tonumber(x[2]) or 0, tonumber(x[5]) or 0) or nil
            if x ~= e and at and at > 0 and at < oldestAt then oldestId, oldestAt = id, at end
        end
        if count > BOOK_ITEMS and oldestId then book[oldestId] = nil end
    end
    local ladder, last, kept, sumVol = {}, nil, 0, 0
    for _, row in ipairs(rows) do
        sumVol = sumVol + row[2]
        if kept < LADDER_UNITS then
            if last and ladder[last] == row[1] then
                ladder[last + 1] = ladder[last + 1] + row[2]
            else
                ladder[#ladder + 1], ladder[#ladder + 2] = row[1], row[2]
                last = #ladder - 1
            end
            kept = kept + row[2]
        end
    end
    e[1], e[2], e[3], e[4], e[5], e[6], e[7] = rows[1][1], now, d, got, now, ladder, totalVol or sumVol
    return true
end

-- a listing of a commodity the player looked at (COMMODITY_SEARCH_RESULTS_*): its cheapest pieces go into the book.
-- Always captures (even before the profession window is opened); asks the auction house for nothing.
function GC:CraftNoteListing(itemID)
    itemID = Num(itemID)
    local AH = _G.C_AuctionHouse
    if not itemID or type(AH) ~= "table" or not AH.GetNumCommoditySearchResults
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
    local totalVol = units
    if type(AH.GetCommoditySearchResultsQuantity) == "function" then
        local okQ, qAll = pcall(AH.GetCommoditySearchResultsQuantity, itemID)
        qAll = okQ and Num(qAll) or nil
        if qAll and qAll > totalVol then totalVol = qAll end
    end
    if not WriteLadderEntry(itemID, rows, Epoch(), totalVol) then return false end
    local P = self.CraftPanel
    if P then P.dirty, P.memo = true, nil end
    return true
end

-- non-commodity item listings (bags, weapons, armor, rods, recipes) from ITEM_SEARCH_RESULTS_UPDATED
function GC:CraftNoteItemListing(itemID)
    if type(itemID) == "table" then itemID = itemID.itemID end
    itemID = Num(itemID)
    local AH = _G.C_AuctionHouse
    if not itemID or type(AH) ~= "table" or not AH.GetNumItemSearchResults
        or not AH.GetItemSearchResultInfo then return false end
    local okN, n = pcall(AH.GetNumItemSearchResults, itemID)
    n = okN and tonumber(Safe(n)) or 0
    local rows, units = {}, 0
    for i = 1, math.min(n, LADDER_ROWS) do
        if units >= LADDER_UNITS then break end
        local ok, info = pcall(AH.GetItemSearchResultInfo, itemID, i)
        local q, u = nil, nil
        if ok and type(info) == "table" then
            q = Num(info.quantity) or 1
            u = Num(info.buyoutAmount)
            if u and q > 1 then u = floor(u / q + 0.5) end
        end
        if q and u then
            rows[#rows + 1] = { floor(u + 0.5), q }
            units = units + q
        end
    end
    if not WriteLadderEntry(itemID, rows, Epoch(), units) then return false end
    local P = self.CraftPanel
    if P then P.dirty, P.memo = true, nil end
    return true
end

-- passive, frame-budgeted capture of a full AH scan (REPLICATE_ITEM_LIST_UPDATE on Forever, AUCTION_ITEM_LIST_UPDATE on Era)
local scanCapture = nil
function GC:CraftNoteFullScan(mode)
    if scanCapture then return false end
    local AH = _G.C_AuctionHouse
    local total = 0
    if mode == "replicate" and type(AH) == "table" and AH.GetNumReplicateItems and AH.GetReplicateItemInfo then
        local ok, n = pcall(AH.GetNumReplicateItems)
        total = ok and tonumber(Safe(n)) or 0
    elseif mode == "classic" and GetNumAuctionItems and GetAuctionItemInfo then
        local ok, n = pcall(GetNumAuctionItems, "list")
        total = ok and tonumber(Safe(n)) or 0
        if total < 50 then return false end -- ignore tiny single-page browse queries here
    else
        return false
    end
    if total <= 0 then return false end
    local buckets = {}
    local idx = 0
    local function finish()
        local now = Epoch()
        local written = 0
        for itemID, rows in pairs(buckets) do
            if WriteLadderEntry(itemID, rows, now) then written = written + 1 end
        end
        scanCapture = nil
        if written > 0 then
            local P = self.CraftPanel
            if P then P.dirty, P.memo, P.topAt = true, nil, nil end
            self:Print(self:L("CRAFT_SCAN_REPLICATE", written))
        end
    end
    local function step()
        local t0 = debugprofilestop and debugprofilestop()
        local limit = t0 and 500 or 250
        for _ = 1, limit do
            if t0 and debugprofilestop() - t0 >= 3 then break end
            idx = idx + 1
            if idx > total then
                finish()
                return
            end
            local itemID, q, u
            if mode == "replicate" then
                local ok, info = pcall(AH.GetReplicateItemInfo, idx)
                if ok and type(info) == "table" then
                    itemID = Num(info.itemID)
                    q = Num(info.quantity) or 1
                    local unit = Num(info.unitPrice)
                    local tot = Num(info.totalPrice)
                    u = unit or (tot and q and floor(tot / q + 0.5)) or nil
                end
            else
                local ok, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = pcall(GetAuctionItemInfo, "list", idx)
                if ok then
                    itemID = Num(id)
                    q = Num(count) or 1
                    local bo = Num(buyout)
                    u = bo and floor(bo / q + 0.5) or nil
                end
            end
            if itemID and u and u > 0 and q and q > 0 then
                local b = buckets[itemID]
                if not b then b = {} buckets[itemID] = b end
                b[#b + 1] = { floor(u + 0.5), q }
            end
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.01, step)
        else
            while idx < total do
                step()
            end
        end
    end
    scanCapture = true
    step()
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
    local value
    local v1 = type(_G.Auctionator) == "table" and type(_G.Auctionator.API) == "table" and _G.Auctionator.API.v1
    if type(v1) == "table" and type(v1.GetVendorPriceByItemID) == "function" then
        local ok, p = pcall(v1.GetVendorPriceByItemID, CALLER, id)
        value = ok and Num(p) or nil
    end
    if not value then value = VENDOR_SUPPLIES[id] end
    vendorCache[id] = value or false
    return value
end

-- product sale price with bait protection when an orderbook ladder exists:
-- skips 1..BAIT_MAX_UNITS cheap outlier pieces that sit below BAIT_FRACTION of a real wall (>= BAIT_WALL_UNITS)
-- (counts consecutive tiers above the bait threshold so split walls like 3x @ 600 + 5x @ 605 are recognized)
local function ProductPrice(id, key, basePrice)
    if key ~= "AUCTIONATOR" then return basePrice, nil, nil end
    local ladder, vol = RawLadder(id, basePrice)
    if not ladder then return basePrice, nil, nil end
    local lowPrice = ladder[1]
    local cheapUnits = 0
    for i = 1, #ladder - 1, 2 do
        local p, q = ladder[i], ladder[i + 1]
        if cheapUnits > 0 and cheapUnits <= BAIT_MAX_UNITS and lowPrice < p * BAIT_FRACTION then
            local wall = q
            for j = i + 2, #ladder - 1, 2 do
                if wall >= BAIT_WALL_UNITS then break end
                wall = wall + (tonumber(ladder[j + 1]) or 0)
            end
            if wall >= BAIT_WALL_UNITS then
                return p, vol, { threshold = p, units = cheapUnits }
            end
        end
        cheapUnits = cheapUnits + q
        if cheapUnits > BAIT_MAX_UNITS then break end
    end
    return lowPrice or basePrice, vol, nil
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

-- primary source key used by MAX, limits line and My Gold mode: SAFE > AUCTIONATOR > first installed
local function PrimarySourceKey(sources)
    local key = sources and sources[1] and sources[1].key
    for _, s in ipairs(sources or {}) do if s.key == "SAFE" then return "SAFE" end end
    for _, s in ipairs(sources or {}) do if s.key == "AUCTIONATOR" then return "AUCTIONATOR" end end
    return key
end

-- combine duplicate reagent IDs inside a single recipe so ladders are never double-bought
local function MergeReagents(r)
    local src = r and r.reagents
    if not src or #src == 0 then return {} end
    if #src == 1 then return src end
    local byId, dup = {}, false
    for i = 1, #src do
        local id = src[i].id
        if byId[id] then dup = true break end
        byId[id] = true
    end
    if not dup then return src end
    local out, idx = {}, {}
    for i = 1, #src do
        local rg = src[i]
        local pos = idx[rg.id]
        if pos then
            out[pos].n = out[pos].n + rg.n
        else
            out[#out + 1] = { id = rg.id, n = rg.n }
            idx[rg.id] = #out
        end
    end
    return out
end

-- total seen units in a compressed ladder { p1, q1, p2, q2, ... }
local function LadderStock(raw)
    if type(raw) ~= "table" then return 0 end
    local sum = 0
    for i = 2, #raw, 2 do
        local q = raw[i]
        if type(q) ~= "number" or q <= 0 then break end
        sum = sum + q
    end
    return sum
end

-- detect a significant price jump right behind the first tier (e.g. 10 @ 9s -> 99s)
local function LadderJump(raw, vendorPrice)
    if type(raw) ~= "table" or #raw < 4 then return nil end
    local p1, q1 = raw[1], raw[2]
    local p2 = raw[3]
    if type(p1) ~= "number" or type(q1) ~= "number" or type(p2) ~= "number" or q1 <= 0 then return nil end
    local eff1 = (vendorPrice and vendorPrice < p1) and vendorPrice or p1
    local eff2 = (vendorPrice and vendorPrice < p2) and vendorPrice or p2
    if eff2 > eff1 * 1.25 then
        return { after = q1, firstPrice = eff1, nextPrice = eff2 }
    end
    return nil
end

-- cost of the reagents, value of what is made, profit per craft and per hour; fields stay nil where unknown.
-- Uses unified orderbook math: for x1 it sums the exact first rg.n pieces from the ladder (capped by unlimited vendor),
-- with NO vendorSell fallback when a reagent has no AH or NPC buy price.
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
    est.deposit = vendor and floor(vendor * 15 / 100) or 0
    local rawAuction = (not bound and sellKey) and Memo(memo, sellKey, r.outId, SourcePrice) or nil
    local auction, outVol, outBait = rawAuction, nil, nil
    if rawAuction and sellKey == "AUCTIONATOR" then
        auction, outVol, outBait = ProductPrice(r.outId, sellKey, rawAuction)
    end
    est.outVolume, est.outBait, est.grossAuction = outVol, outBait, auction
    local cut = self:CraftCut()
    local net = auction and NetPrice(auction, cut) or nil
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
    est.reagInfo = {}
    local reagents = MergeReagents(r)
    for _, rg in ipairs(reagents) do
        local vendorPrice = Memo(memo, "VBUY", rg.id, function(_, id) return VendorBuy(id) end)
        local auctionPrice, baseAuction, ladder, vol, wasGuarded
        if buyKey == "AUCTIONATOR" then
            baseAuction = Memo(memo, "AUCTIONATOR", rg.id, SourcePrice)
            if baseAuction then
                ladder, vol = RawLadder(rg.id, baseAuction)
                if ladder then
                    -- unified exact x1 cost: sum the first rg.n pieces from the ladder, capping each at vendorPrice
                    local need, sum, got, lastP = rg.n, 0, 0, ladder[1]
                    for i = 1, #ladder - 1, 2 do
                        local lp, lq = ladder[i], ladder[i + 1]
                        if type(lp) ~= "number" or type(lq) ~= "number" then break end
                        lastP = lp
                        local eff = (vendorPrice and vendorPrice < lp) and vendorPrice or lp
                        local take = math.min(lq, need)
                        sum, got, need = sum + eff * take, got + take, need - take
                        if vendorPrice and vendorPrice < lp then est.vendorBuy = true end
                        if need <= 0 then break end
                    end
                    if need > 0 then
                        if vendorPrice then
                            sum = sum + vendorPrice * need
                            est.vendorBuy = true
                        else
                            sum = sum + lastP * need
                            est.thin = true
                        end
                    elseif vol and vol < DEPTH_UNITS and not vendorPrice then
                        est.thin = true
                    end
                    local jump = LadderJump(ladder, vendorPrice)
                    if jump then
                        local craftJump = floor(jump.after / rg.n)
                        if not est.priceJump or craftJump < est.priceJump.after then
                            est.priceJump = { after = craftJump, id = rg.id, firstPrice = jump.firstPrice, nextPrice = jump.nextPrice }
                        end
                    end
                    auctionPrice = floor(sum / rg.n + 0.5)
                    est.reagInfo[rg.id] = { vol = vol, vendor = vendorPrice, hasLadder = true, x1Cost = sum, jump = jump }
                else
                    -- no valid ladder: single Auctionator price (or TSM guard in Safe column)
                    if def and def.guard and _G.TSM_API and Present("TSM") then
                        local m = TsmValue("DBMarket", rg.id)
                        if m and baseAuction < m * GUARD_FRACTION then
                            auctionPrice = floor(m + 0.5)
                            wasGuarded = true
                        else
                            auctionPrice = baseAuction
                            if not vendorPrice or baseAuction < vendorPrice then est.unchecked = true end
                        end
                    else
                        auctionPrice = baseAuction
                        if not vendorPrice or baseAuction < vendorPrice then est.unchecked = true end
                    end
                    est.reagInfo[rg.id] = { vol = nil, vendor = vendorPrice, hasLadder = false }
                end
            end
        elseif buyKey then
            auctionPrice = Memo(memo, buyKey, rg.id, SourcePrice)
            est.reagInfo[rg.id] = { vendor = vendorPrice, hasLadder = false }
        end
        local p = auctionPrice
        if vendorPrice and (not auctionPrice or vendorPrice < auctionPrice) then
            p = vendorPrice
            wasGuarded = false
            if auctionPrice then est.vendorBuy = true end
            if not est.reagInfo[rg.id] then est.reagInfo[rg.id] = { vendor = vendorPrice } end
            est.reagInfo[rg.id].usedVendor = true
        end
        if wasGuarded then est.guarded = true end
        if p then
            local lineCost = (est.reagInfo[rg.id] and est.reagInfo[rg.id].x1Cost and not est.reagInfo[rg.id].usedVendor)
                and est.reagInfo[rg.id].x1Cost or (p * rg.n)
            cost = cost + lineCost
            est.unit[rg.id] = p
        else
            -- NO vendorSell fallback: missing AH & NPC buy price means this recipe cannot be rated honestly
            est.missing = true
        end
    end
    if r.broken then est.missing = true end
    est.cost = cost
    est.profit = est.value - cost
    if r.castSec ~= nil then
        est.sec = math.max(r.castSec, MIN_CRAFT_SEC)
    else
        est.sec, est.approxTime = DEFAULT_CAST, true
    end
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

-- scan the player's bags once so CraftBestJob can evaluate every recipe without repeating hundreds of API calls
function GC:BagSnapshot()
    local snap = { generalFree = 0, specFree = {}, counts = {}, stacks = {} }
    local C = _G.C_Container
    local numSlotsFn = (C and C.GetContainerNumSlots) or _G.GetContainerNumSlots
    local freeSlotsFn = C and C.GetContainerNumFreeSlots
    local itemInfoFn = C and C.GetContainerItemInfo
    local legacyInfoFn = _G.GetContainerItemInfo
    local last = (tonumber(_G.NUM_BAG_SLOTS) or 4) + (tonumber(_G.NUM_REAGENTBAG_SLOTS) or 0)
    if not numSlotsFn then return snap end
    for bag = 0, last do
        local okN, nSlots = pcall(numSlotsFn, bag)
        nSlots = okN and tonumber(Safe(nSlots)) or 0
        if nSlots and nSlots > 0 then
            local countedFree = false
            if freeSlotsFn then
                local okF, free, fam = pcall(freeSlotsFn, bag)
                free = okF and tonumber(Safe(free)) or nil
                fam = okF and tonumber(Safe(fam)) or 0
                if free and free >= 0 then
                    countedFree = true
                    fam = fam or 0
                    if fam == 0 then
                        snap.generalFree = snap.generalFree + free
                    elseif fam > 0 then
                        snap.specFree[fam] = (snap.specFree[fam] or 0) + free
                    end
                end
            end
            for slot = 1, nSlots do
                local id, count
                if itemInfoFn then
                    local okI, info = pcall(itemInfoFn, bag, slot)
                    if okI and type(Safe(info)) == "table" then
                        id = tonumber(Safe(info.itemID))
                        count = tonumber(Safe(info.stackCount))
                    end
                elseif legacyInfoFn then
                    local okI, _, c, _, _, _, _, _, _, _, i = pcall(legacyInfoFn, bag, slot)
                    if okI then id, count = tonumber(Safe(i)), tonumber(Safe(c)) end
                end
                if id and count and count > 0 then
                    snap.counts[id] = (snap.counts[id] or 0) + count
                    local st = snap.stacks[id]
                    if not st then st = {} snap.stacks[id] = st end
                    st[#st + 1] = count
                elseif not countedFree then
                    snap.generalFree = snap.generalFree + 1
                end
            end
        end
    end
    return snap
end

-- inventory capacity and stack-size analysis for a recipe:
-- reads free slots (excluding soul/quiver/ammo specialty bags; profession/reagent bags match via ItemFamily),
-- maxStackSize of every reagent and the output, existing reagent counts, and spare space in partial stacks.
function GC:BagCapacity(r, snap)
    snap = snap or self:BagSnapshot()
    local cap = {
        generalFree = snap.generalFree,
        specFree = snap.specFree,
        have = {},
        spare = {},
        maxStack = {},
        outMaxStack = 1,
        spareOut = 0,
    }
    if not r then return cap end
    local reagents = MergeReagents(r)
    for _, rg in ipairs(reagents) do
        local ms = ItemMaxStack(rg.id)
        cap.maxStack[rg.id] = ms
        local have = snap.counts[rg.id] or 0
        if have > 0 then
            cap.have[rg.id] = have
            local sp = 0
            for _, cnt in ipairs(snap.stacks[rg.id] or {}) do
                if ms > cnt then sp = sp + (ms - cnt) end
            end
            if sp > 0 then cap.spare[rg.id] = sp end
        end
    end
    local outId = r.outId
    if outId then
        local outMS = ItemMaxStack(outId)
        cap.outMaxStack = outMS
        local sp = 0
        for _, cnt in ipairs(snap.stacks[outId] or {}) do
            if outMS > cnt then sp = sp + (outMS - cnt) end
        end
        cap.spareOut = sp
        if cap.have[outId] then
            -- output and reagent share the same partial stacks: do not double-count the same spare space
            cap.spare[outId] = 0
        end
    end
    return cap
end

-- checks whether n crafts can be bought (for missing reagents) AND crafted sequentially without running out of bag space.
-- Strict rule: requires at least 1 free general bag slot reserved for the crafted output.
-- Mathematical property: reagSlots(k) is non-increasing and outSlots(k) is non-decreasing, so their sum can only peak
-- at k = 0, k = n - 1, or the first k of each outSlots(k) plateau (exact, zero missed peaks).
function GC:FitsInBags(r, n, cap)
    if not r or n <= 0 then return true end
    cap = cap or self:BagCapacity(r)
    if (cap.generalFree or 0) < 1 then return false end
    local outMax = math.max(1, r.outMax or r.outMin or 1)
    local outMS = math.max(1, cap.outMaxStack or 1)
    local spareOut = cap.spareOut or 0
    local bitBand = bit and bit.band
    local reagents = MergeReagents(r)
    local function outSlotsAt(k)
        local outNew = math.max(0, (k + 1) * outMax - spareOut)
        return math.max(1, math.ceil(outNew / outMS))
    end
    local function okAt(k)
        local rem = n - k
        local specLeft
        if next(cap.specFree) then
            specLeft = {}
            for fam, cnt in pairs(cap.specFree) do specLeft[fam] = cnt end
        end
        local reagSlots = 0
        for _, rg in ipairs(reagents) do
            local buyNeed = math.max(0, rem * rg.n - (cap.have[rg.id] or 0))
            local needNew = math.max(0, buyNeed - (cap.spare[rg.id] or 0))
            if needNew > 0 then
                local ms = math.max(1, cap.maxStack[rg.id] or 1)
                local sl = math.ceil(needNew / ms)
                if specLeft then
                    local fam = ItemFamily(rg.id)
                    if fam > 0 then
                        for bf, cnt in pairs(specLeft) do
                            if cnt > 0 and ((bitBand and bitBand(fam, bf) > 0) or fam == bf) then
                                local use = math.min(cnt, sl)
                                specLeft[bf] = cnt - use
                                sl = sl - use
                                if sl <= 0 then break end
                            end
                        end
                    end
                end
                reagSlots = reagSlots + sl
            end
        end
        return (reagSlots + outSlotsAt(k)) <= cap.generalFree
    end
    if not okAt(0) or not okAt(n - 1) then return false end
    local maxOutSlots = outSlotsAt(n - 1)
    if maxOutSlots <= outSlotsAt(0) then return true end
    -- step directly to the first k of each new outSlots plateau (start at k=0 so k=1 is never skipped when outMS=1)
    local curOut = outSlotsAt(0)
    local k = 0
    while k < n - 1 do
        local neededUnits = spareOut + curOut * outMS + 1
        local nextK = math.ceil(neededUnits / outMax) - 1
        if nextK <= k then nextK = k + 1 end
        if nextK >= n - 1 then break end
        if not okAt(nextK) then return false end
        curOut = outSlotsAt(nextK)
        k = nextK
    end
    return true
end

function GC:MaxBagCrafts(r, cap)
    if not r then return 0, nil end
    cap = cap or self:BagCapacity(r)
    if (cap.generalFree or 0) < 1 then return 0, cap end
    local lo, hi = 0, CRAFT_MAX_QTY
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        if self:FitsInBags(r, mid, cap) then lo = mid else hi = mid - 1 end
    end
    return lo, cap
end

-- the compressed raw ladders (and optional vendor caps / flat fallback unit prices) of a recipe's merged reagents.
-- Zero table expansion and no memo key collision across different craft counts.
local function RawLists(reagents, est, memo, key)
    local def = BY_KEY[key]
    local buyKey = def and def.buy or key
    local raws, vendors, units, any = {}, {}, {}, false
    for i, rg in ipairs(reagents) do
        local vprice = Memo(memo, "VBUY", rg.id, function(_, id) return VendorBuy(id) end)
        vendors[i] = vprice
        units[i] = est and est.unit and est.unit[rg.id] or vprice or 0
        if buyKey == "AUCTIONATOR" then
            local price = Memo(memo, "AUCTIONATOR", rg.id, SourcePrice)
            if price and (not vprice or price < vprice) then
                local raw = RawLadder(rg.id, price)
                if raw then
                    raws[i] = raw
                    any = true
                end
            end
        end
    end
    return raws, any, vendors, units
end

-- craft after craft through the compressed orderbook ladders:
-- the k-th craft costs the next n pieces of every reagent (capped at vendorPrice, else flat unit price).
-- Uses segment-jumping over constant-price tiers so 1..CRAFT_MAX_QTY runs in O(tiers) with exact integer copper math.
-- Stops where one more craft would lose money ("price"), where seen offers end ("stock"),
-- where gold runs out ("budget"), where bags fill ("bags") or at hardCap ("cap").
local function Walk(reagents, value, raws, vendors, units, budget, maxK, bagCap, r)
    local hardCap = maxK or BEST_MAX
    local bagLimited = false
    if bagCap then
        local bm = GC:MaxBagCrafts(r, bagCap)
        if bm < hardCap then
            hardCap = bm
            bagLimited = true
        end
        if hardCap < 1 then return 0, 0, 0, "bags" end
    end
    local nReag = #reagents
    local curs = {}
    for i = 1, nReag do
        local raw = raws[i]
        if raw then
            curs[i] = { raw = raw, idx = 1, rem = raw[2] or 0, p = raw[1] }
        end
    end
    local function advance(c)
        local raw = c.raw
        while c.rem <= 0 do
            c.idx = c.idx + 2
            local p, q = raw[c.idx], raw[c.idx + 1]
            if type(p) ~= "number" or type(q) ~= "number" or q <= 0 then
                c.p, c.rem = nil, 0
                return false
            end
            c.p, c.rem = p, q
        end
        return true
    end
    local function takePieces(i, count)
        local c = curs[i]
        local v = vendors[i]
        if not c then
            return (units[i] or v or 0) * count, false
        end
        local need, sum = count, 0
        while need > 0 do
            if not advance(c) then
                if v then
                    sum = sum + v * need
                    return sum, false
                end
                return sum, true
            end
            if v and v <= c.p then
                sum = sum + v * need
                return sum, false
            end
            local take = math.min(c.rem, need)
            sum = sum + c.p * take
            c.rem = c.rem - take
            need = need - take
        end
        return sum, false
    end
    local k, total, spent, why = 0, 0, 0, "cap"
    while k < hardCap do
        local cost1, minFull, straddle, outOfStock = 0, hardCap - k, false, false
        for i = 1, nReag do
            local n = reagents[i].n
            local c = curs[i]
            local v = vendors[i]
            if not c then
                cost1 = cost1 + (units[i] or v or 0) * n
            elseif not advance(c) then
                if v then
                    cost1 = cost1 + v * n
                else
                    outOfStock = true
                    break
                end
            elseif v and v <= c.p then
                cost1 = cost1 + v * n
            else
                local full = floor(c.rem / n)
                if full == 0 then
                    straddle = true
                    break
                end
                cost1 = cost1 + c.p * n
                if full < minFull then minFull = full end
            end
        end
        if outOfStock then why = "stock" break end
        if not straddle then
            local gain1 = value - cost1
            if gain1 <= 0 then why = "price" break end
            local take = minFull
            if budget and cost1 > 0 then
                local afford = floor((budget - spent) / cost1)
                if afford < 1 then why = "budget" break end
                if afford < take then take = afford end
            end
            for i = 1, nReag do
                local c = curs[i]
                local v = vendors[i]
                if c and c.p and not (v and v <= c.p) then
                    c.rem = c.rem - take * reagents[i].n
                end
            end
            k = k + take
            total = total + gain1 * take
            spent = spent + cost1 * take
            if budget and take < minFull then why = "budget" break end
        else
            local nextCost = 0
            for i = 1, nReag do
                local part, short = takePieces(i, reagents[i].n)
                if short then outOfStock = true break end
                nextCost = nextCost + part
            end
            if outOfStock then why = "stock" break end
            local gain = value - nextCost
            if gain <= 0 then why = "price" break end
            if budget and spent + nextCost > budget then why = "budget" break end
            k = k + 1
            total = total + gain
            spent = spent + nextCost
        end
    end
    if why == "cap" and bagLimited and k == hardCap then why = "bags" end
    return k, total, spent, why
end

-- what to make with `budget` copper: how many crafts of the recipe it buys (respecting AH stock, price jumps,
-- gold budget AND bag space + 1 output slot); nil when unrated or unprofitable on the first craft.
function GC:CraftBudgetPlan(r, memo, key, budget, bagCap)
    local est = self:CraftEstimate(r, memo, key)
    -- a value that rests on the vendor price alone is no value to plan with (same rule as the per-hour list)
    if not est.perHour or not est.value or est.noAuction then return nil end
    local reagents = MergeReagents(r)
    local raws, _, vendors, units = RawLists(reagents, est, memo, key)
    local k, profit, cost, why = Walk(reagents, est.value, raws, vendors, units, budget, BEST_MAX, bagCap, r)
    if k < 1 or profit <= 0 then return nil end
    return { id = r.id, name = r.name, n = k, profit = profit, cost = cost, sec = est.sec * k, why = why,
        unchecked = est.unchecked and true or false,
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

-- the same recipe made `qty` times, buying through the offers that were seen: the cheapest pieces first, capped by
-- any unlimited NPC vendor price. Fills est.bCost, est.bProfit, est.bExact, est.bShort, est.bStockMax, est.bTiers
-- and est.bestN / est.bestProfit / est.bestWhy.
function GC:CraftBatch(r, memo, key, qty, est)
    est = est or self:CraftEstimate(r, memo, key)
    if est.noValue or est.missing or not est.value then return est end
    local def = BY_KEY[key]
    local buyKey = def and def.buy or key
    local reagents = MergeReagents(r)
    local raws, anyLadder, vendors, units = RawLists(reagents, est, memo, key)
    local stockMax = math.huge
    for i, rg in ipairs(reagents) do
        local raw = raws[i]
        if raw and not vendors[i] then
            stockMax = math.min(stockMax, floor(LadderStock(raw) / rg.n))
        end
    end
    local cost, exact, short = 0, true, false
    local tiers = {}
    for i, rg in ipairs(reagents) do
        local need = rg.n * qty
        local raw = raws[i]
        local vprice = vendors[i]
        local rSum, rTiers, lastP, lastQ, seenUnits, missingUnits, lastSeenP = 0, {}, nil, 0, 0, 0, nil
        local function addTier(p, q)
            if lastP == p then lastQ = lastQ + q
            else
                if lastP ~= nil then rTiers[#rTiers + 1] = { lastP, lastQ } end
                lastP, lastQ = p, q
            end
        end
        if raw then
            local remNeed, prevP = need, raw[1]
            for j = 1, #raw - 1, 2 do
                if remNeed <= 0 then break end
                local lp, lq = raw[j], raw[j + 1]
                if type(lp) ~= "number" or type(lq) ~= "number" or lq <= 0 then break end
                prevP = lp
                local take = math.min(lq, remNeed)
                if vprice and vprice <= lp then
                    rSum = rSum + vprice * remNeed
                    addTier(vprice, remNeed)
                    seenUnits = seenUnits + remNeed
                    remNeed = 0
                    break
                end
                rSum = rSum + lp * take
                addTier(lp, take)
                seenUnits = seenUnits + take
                remNeed = remNeed - take
            end
            if remNeed > 0 then
                if vprice then
                    rSum = rSum + vprice * remNeed
                    addTier(vprice, remNeed)
                    seenUnits = seenUnits + remNeed
                else
                    short = true
                    missingUnits = remNeed
                    lastSeenP = prevP
                    rSum = rSum + prevP * remNeed
                end
            end
            if lastP ~= nil then rTiers[#rTiers + 1] = { lastP, lastQ } end
        else
            local unitP = units[i] or vprice or 0
            rSum = unitP * need
            rTiers[1] = { unitP, need }
            seenUnits = need
            if buyKey == "AUCTIONATOR" then
                local base = Memo(memo, "AUCTIONATOR", rg.id, SourcePrice)
                if base and (not vprice or base < vprice) then exact = false end
            end
        end
        cost = cost + rSum
        tiers[rg.id] = {
            sum = rSum,
            tiers = rTiers,
            vendor = vprice,
            seenUnits = seenUnits,
            missingUnits = missingUnits,
            estPrice = lastSeenP,
            jump = raw and LadderJump(raw, vprice) or nil,
            usedVendor = (vprice and not raw and (not est.unit[rg.id] or est.unit[rg.id] == vprice)) or false,
        }
    end
    est.bCost, est.bProfit, est.bExact, est.bShort = cost, est.value * qty - cost, exact, short
    est.bTiers = tiers
    if stockMax < math.huge then est.bStockMax = stockMax end
    if anyLadder then
        local k, total, _, why = Walk(reagents, est.value, raws, vendors, units, nil, BEST_MAX)
        est.bestN, est.bestProfit, est.bestWhy = k, total, why
    end
    return est
end

-- the best learned recipes of the open profession by profit per hour; the rate of each source on its own, ranked by
-- the mean of the rates there are. A pass over the recipes is a job that works a few recipes at a time.
function GC:CraftBestJob(api, sources, memo, budget)
    sources = sources or self:CraftSources()
    local job = { ids = api.All(), i = 0, rated = 0, seen = 0, list = {}, memo = memo or {}, budget = budget, budgetList = {},
        favOnly = self:CraftFavOnly(), bagSnap = (budget and budget > 0) and self:BagSnapshot() or nil }
    -- the budget plan prefers SAFE when both are enabled, else Auctionator, else first source
    job.budgetKey = PrimarySourceKey(sources)
    function job.Step(j, count)
        for _ = 1, count do
            j.i = j.i + 1
            local id = j.ids[j.i]
            if not id then return true end
            if j.seen >= MAX_RECIPES * 4 then j.truncated = true return true end
            j.seen = j.seen + 1
            local r = api.Recipe(id)
            if r and r.learned and (not j.favOnly or r.fav) then
                if j.rated >= MAX_RECIPES then j.truncated = true return true end
                j.rated = j.rated + 1
                local entry, sum, n = { id = r.id, name = r.name, outId = r.outId, rates = {}, approx = {}, stockMax = nil }, 0, 0
                local reagents = MergeReagents(r)
                for _, s in ipairs(sources) do
                    local est = GC:CraftEstimate(r, j.memo, s.key)
                    if est.perHour and est.perHour > 0 and not est.noAuction then
                        entry.rates[s.key] = est.perHour
                        entry.approx[s.key] = (est.approxCost or est.approxTime or est.thin or est.guarded or est.unchecked) and true or false
                        if s.key == "AUCTIONATOR" or s.key == "SAFE" then
                            local raws, _, vendors = RawLists(reagents, est, j.memo, s.key)
                            local sm = math.huge
                            for idx, rg in ipairs(reagents) do
                                if raws[idx] and not vendors[idx] then
                                    sm = math.min(sm, floor(LadderStock(raws[idx]) / rg.n))
                                end
                            end
                            if sm < math.huge then entry.stockMax = sm end
                        end
                        sum, n = sum + est.perHour, n + 1
                    end
                end
                if n > 0 then
                    entry.score = sum / n
                    j.list[#j.list + 1] = entry
                end
                if j.budget and j.budgetKey and j.budget > 0 then
                    local bagCap = GC:BagCapacity(r, j.bagSnap)
                    local plan = GC:CraftBudgetPlan(r, j.memo, j.budgetKey, j.budget, bagCap)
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
    local AH = _G.C_AuctionHouse
    if type(AH) == "table" and type(AH.IsThrottledMessageSystemReady) == "function" then
        local ok, ready = pcall(AH.IsThrottledMessageSystemReady)
        return ok and ready == true
    end
    if type(_G.CanSendAuctionQuery) == "function" then
        local ok, v = pcall(_G.CanSendAuctionQuery)
        return ok and v and true or false
    end
    return true
end

-- called on AUCTION_HOUSE_THROTTLED_SYSTEM_READY so Forever resumes immediately when the AH throttle clears
function GC:CraftDepthOnThrottleReady()
    if Depth.queue and not Depth.waiting then
        self:CraftDepthStep()
    end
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
function GC:CraftDepthSeen(itemID, gotListing)
    local id = Depth.waiting
    if not id or not itemID or tonumber(itemID) ~= id then return false end
    Depth.waiting = nil
    if gotListing == false then
        self:Print(self:L("CRAFT_DEPTH_NONE", ItemName(id) or tostring(id)))
        local P = self.CraftPanel
        if P then P.dirty, P.memo = true, nil end
    else
        self:CraftDepthReport(id)
    end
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

-- ask the house for the offers of a recipe (its product + all non-vendor reagents)
function GC:CraftDepthCheckRecipe(r)
    if not r then return nil end
    local ids = {}
    if r.outId then
        local _, bound = ItemMeta(r.outId)
        if not bound then ids[#ids + 1] = r.outId end
    end
    for _, rg in ipairs(r.reagents or {}) do
        if not VendorBuy(rg.id) then
            ids[#ids + 1] = rg.id
        end
    end
    if #ids == 0 then return nil end
    return self:CraftDepthCheck(ids)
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
    if sec >= 3600 then return format("%dh %dm", floor(sec / 3600), floor(sec % 3600 / 60)) end
    if sec >= 60 then return format("%dm %ds", floor(sec / 60), sec % 60) end
    return format("%ds", sec)
end

local function ShortMoney(copper)
    copper = floor(tonumber(copper) or 0)
    local neg = copper < 0
    if neg then copper = -copper end
    local g = floor(copper / 10000)
    local s = floor((copper % 10000) / 100)
    local c = copper % 100
    local txt
    if g >= 10 then
        txt = format("%dg %02ds", g, s)
    elseif g > 0 then
        txt = format("%dg %02ds %02dc", g, s, c)
    elseif s > 0 then
        txt = format("%ds %02dc", s, c)
    else
        txt = format("%dc", c)
    end
    return neg and ("-" .. txt) or txt
end

local function ShortSigned(money)
    if money < 0 then return RED .. "-" .. ShortMoney(-money) .. "|r" end
    return GREEN .. "+" .. ShortMoney(money) .. "|r"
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
    f.scan = Button(f, GC:L("CRAFT_BTN_SCAN_SHORT"), 64, function()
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
    f.qty = Button(f, "x1", 44, function(_, button)
        if button == "RightButton" then
            GC:CraftQtySet(1)
        else
            GC:CraftQtyNext()
        end
        Panel:Render()
    end, function() return GC:L("CRAFT_QTY_TITLE"), GC:L("CRAFT_QTY_TT"), GC:L("CRAFT_QTY_RESET_HINT") end)
    if f.qty.RegisterForClicks then f.qty:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    -- one-click source toggle chips in header row 1 (visible whenever the addon is installed)
    f.tsm = Button(f, GC:L("CRAFT_BTN_TSM"), 38, function()
        local on = not GC:TsmEnabled()
        GC:SetTsmEnabled(on)
        GC:Print(GC:L(on and "CRAFT_TSM_ON" or "CRAFT_TSM_OFF"))
        Panel:Render()
    end, function() return GC:L("CRAFT_BTN_TSM"), GC:L("CRAFT_TT_TSM_SWITCH") end)
    f.ator = Button(f, GC:L("CRAFT_BTN_ATOR"), 44, function()
        local on = not GC:AuctionatorEnabled()
        GC:SetAuctionatorEnabled(on)
        GC:Print(GC:L(on and "CRAFT_ATOR_ON" or "CRAFT_ATOR_OFF"))
        Panel:Render()
    end, function() return GC:L("CRAFT_BTN_ATOR"), GC:L("CRAFT_TT_ATOR_SWITCH") end)
    -- one-click live offer check for the selected recipe (product + all non-vendor reagents), visible even at x1
    f.depth = Button(f, GC:L("CRAFT_BTN_DEPTH"), 68, function()
        local api = API()
        local sel = api and api.Selected()
        local r = sel and api.Recipe(sel)
        if r then GC:CraftDepthCheckRecipe(r) end
    end, function()
        if not AuctionHouseOpen() then return GC:L("CRAFT_BTN_DEPTH"), GC:L("CRAFT_TT_SCAN_NOAH") end
        return GC:L("CRAFT_BTN_DEPTH"), GC:L("CRAFT_TT_DEPTH")
    end)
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
    f.limits = Text(f, "GameFontDisableSmall")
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
        row.ah = Button(f, GC:L("CRAFT_BTN_AH"), 28, function(self)
            Panel:SearchAH(self.product)
        end, function() return GC:L("CRAFT_BTN_AH"), GC:L("CRAFT_TT_AH") end)
        row.max = Button(f, GC:L("CRAFT_BTN_MAX"), 38, function(self)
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

-- Where the figures of one column come from: the heading's tooltip lists them, including exact price tiers per reagent,
-- AH competition count, bait outlier protection and 12h AH deposit.
local function SourceNote(est, s, r, qty)
    local out = {}
    if not est or not s then return out end
    local label = Label(s)
    if est.value then
        local src = est.source == "VENDOR" and GC:L("CRAFT_SRC_VENDOR") or label
        out[#out + 1] = GC:L("CRAFT_TT_NUMBERS", GC:Money(est.value), src)
    end
    if est.outVolume and est.outVolume > 0 then
        out[#out + 1] = GC:L("CRAFT_TT_OUT_DEPTH", est.outVolume)
    end
    if est.outBait then
        out[#out + 1] = ORANGE .. GC:L("CRAFT_TT_OUT_BAIT", GC:Money(est.outBait.threshold), est.outBait.units) .. "|r"
    end
    if est.deposit and est.deposit > 0 then
        out[#out + 1] = GREY .. GC:L("CRAFT_TT_DEPOSIT", GC:Money(est.deposit)) .. "|r"
    end
    if est.cost then
        local bits = { label }
        if est.approxCost then bits[#bits + 1] = GC:L("CRAFT_SRC_APPROX") end
        if est.guarded then bits[#bits + 1] = GC:L("CRAFT_SRC_LIFTED") end
        if est.thin then bits[#bits + 1] = GC:L("CRAFT_SRC_THIN") end
        out[#out + 1] = GC:L("CRAFT_TT_REAGENTS", GC:Money(est.cost), table.concat(bits, ", "))
    end
    if r and est.bTiers and qty and qty >= 1 then
        for _, rg in ipairs(r.reagents or {}) do
            local t = est.bTiers[rg.id]
            if t and t.sum then
                local need = rg.n * qty
                local avg = need > 0 and floor(t.sum / need + 0.5) or 0
                local rName = ItemName(rg.id) or ("#" .. rg.id)
                local srcNote
                if t.usedVendor then
                    srcNote = GC:L("CRAFT_TT_VENDOR_UNLIM")
                elseif est.reagInfo and est.reagInfo[rg.id] and est.reagInfo[rg.id].vol then
                    srcNote = format("%d AH", est.reagInfo[rg.id].vol)
                else
                    srcNote = label
                end
                out[#out + 1] = GC:L("CRAFT_TT_REAG_TOTAL", rName, need, GC:Money(t.sum), GC:Money(avg), srcNote)
                if t.tiers and #t.tiers > 1 then
                    for _, pair in ipairs(t.tiers) do
                        out[#out + 1] = GREY .. GC:L("CRAFT_TT_REAG_TIER", pair[2], GC:Money(pair[1])) .. "|r"
                    end
                end
                if t.missingUnits and t.missingUnits > 0 and t.estPrice then
                    out[#out + 1] = RED .. GC:L("CRAFT_TT_REAG_MISSING", t.missingUnits, GC:Money(t.estPrice)) .. "|r"
                end
                if t.jump then
                    out[#out + 1] = ORANGE .. GC:L("CRAFT_TT_REAG_JUMP", t.jump.after, GC:Money(t.jump.firstPrice), GC:Money(t.jump.nextPrice)) .. "|r"
                end
            end
        end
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
    -- comfortable minimum width so compact budget rows (xN, K, G, %, /h, time, AH, MAX) never clip
    local minWidth = 680
    local wantWidth = PAD * 2 + LABEL_W + COL_W * n
    local width = math.max(minWidth, math.min(pw, wantWidth))
    f:SetWidth(width)
    if f.SetClipsChildren then f:SetClipsChildren(true) end
    local colW = math.max(80, floor((width - PAD * 2 - LABEL_W) / n))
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
            if qty >= 1 then GC:CraftBatch(r, memo, s.key, qty, ests[c]) end
        end
        base = ests[1]
    end
    local model = { sources = sources, ests = ests, selected = r and r.name or nil, qty = qty }
    self.model = model

    -- two-row header: NEVER overlaps regardless of recipe name length or window width
    -- Row 1: [Icon] Recipe Name   ...   [★] [A'tor] [TSM] [-/+]
    -- Row 2: 3.0 s · 5% cut       ...   [Angebote] [MAX] [AH] [xN] [Preise]
    local tsmInstalled = GC:TsmInstalled()
    local atorInstalled = GC:AuctionatorInstalled()
    local haveFav = GC:CraftFavs()
    local chipsW = 30 + (tsmInstalled and 42 or 0) + (atorInstalled and 48 or 0) + ((r and haveFav) and 26 or 0)
    local headW = math.max(140, width - 2 * PAD - 28 - chipsW - 12)
    f.icon:SetTexture(base and base.icon or nil)
    f.icon:SetShown(base and base.icon and true or false)
    f.name:SetText(r and (r.name or "?") or (ACCENT .. GC:L("CRAFT_TITLE") .. "|r"))
    Place(f.name, f, PAD + 28, 10, headW)
    f.fold:ClearAllPoints()
    f.fold:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -8)
    f.fold.text:SetText(fold and "+" or "-")
    local chipAnchor = f.fold
    f.tsm:ClearAllPoints()
    f.tsm:SetPoint("RIGHT", chipAnchor, "LEFT", -4, 0)
    if tsmInstalled then
        local tsmOn = GC:TsmEnabled()
        f.tsm:SetOn(tsmOn)
        f.tsm:SetAlpha(tsmOn and 1 or 0.55)
        f.tsm:Show()
        chipAnchor = f.tsm
    else
        f.tsm:Hide()
    end
    f.ator:ClearAllPoints()
    f.ator:SetPoint("RIGHT", chipAnchor, "LEFT", -4, 0)
    if atorInstalled then
        local atorOn = GC:AuctionatorEnabled()
        f.ator:SetOn(atorOn)
        f.ator:SetAlpha(atorOn and 1 or 0.55)
        f.ator:Show()
        chipAnchor = f.ator
    else
        f.ator:Hide()
    end
    f.fav:ClearAllPoints()
    f.fav:SetPoint("RIGHT", chipAnchor, "LEFT", -4, 0)
    local favOn = GC:CraftFavOnly()
    f.fav.text:SetText(haveFav and (favOn and "|cffffd24d*|r" or "o") or "")
    f.fav:SetAlpha(favOn and 1 or 0.55)
    if r and haveFav then f.fav:Show() else f.fav:Hide() end

    -- Row 2: subtitle left, action buttons right
    local sub
    if not r then sub = GC:L("CRAFT_PICK")
    elseif base and base.sec then
        sub = GC:L("CRAFT_SUB", (base.approxTime and "~" or "") .. Seconds(base.sec), GC:CraftCut())
    end
    local actionsW = 68 + (r and (48 + 34 + 72) or 0) + 42
    local subW = math.max(120, width - 2 * PAD - 28 - actionsW - 8)
    f.sub:SetText(sub or "")
    Place(f.sub, f, PAD + 28, 34, subW)

    f.scan:ClearAllPoints()
    f.scan:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -30)
    local actAnchor = f.scan
    f.qty:ClearAllPoints()
    f.qty:SetPoint("RIGHT", actAnchor, "LEFT", -4, 0)
    f.qty.text:SetText("x" .. qty)
    local ahOpen = AuctionHouseOpen()
    if r then
        f.qty:Show()
        f.ah:ClearAllPoints()
        f.ah:SetPoint("RIGHT", f.qty, "LEFT", -4, 0)
        f.ah:SetAlpha(ahOpen and 1 or 0.4)
        f.ah:Show()
        f.max:ClearAllPoints()
        f.max:SetPoint("RIGHT", f.ah, "LEFT", -4, 0)
        f.depth:ClearAllPoints()
        f.depth:SetPoint("RIGHT", f.max, "LEFT", -4, 0)
        f.depth:SetAlpha(ahOpen and 1 or 0.4)
        f.depth:Show()
    else
        f.qty:Hide()
        f.ah:Hide()
        f.depth:Hide()
        f.max:ClearAllPoints()
        f.max:SetPoint("RIGHT", actAnchor, "LEFT", -4, 0)
    end
    f.max:SetAlpha((GC:CraftBudget() > 0) and 1 or 0.4)
    f.max:SetOn(GC:CraftMaxMode())
    f.max:Show()
    local canScan = GC:CanScan()
    f.scan:SetAlpha(canScan and 1 or 0.4)
    -- amber when the prices of this recipe are old (or there are none)
    local stale = r and Present("AUCTIONATOR") and self:StaleDays(r, self:Memo()) or nil
    self.stale = stale
    f.scan.text:SetText((stale and stale >= STALE_DAYS and ORANGE or "") .. GC:L("CRAFT_BTN_SCAN_SHORT"))

    local y = 56
    for c = 1, MAX_COLS do f.head[c]:Hide() f.hit[c]:Hide() end
    for _, row in ipairs(f.rows) do
        row.label:Hide()
        for c = 1, MAX_COLS do row.cells[c]:Hide() end
    end
    f.status:Hide()
    f.limits:Hide()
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
            hit.detail = SourceNote(ests[c], s, r, qty)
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
        -- compact Smart Limits & Bag Space line right under the table
        local primaryKey = PrimarySourceKey(sources)
        local bagMax, bagCap = GC:MaxBagCrafts(r)
        local freeSlots = bagCap and bagCap.generalFree or 0
        local primaryEst
        for c, s in ipairs(sources) do if s.key == primaryKey then primaryEst = ests[c] end end
        local parts = {}
        if freeSlots < 1 then
            parts[#parts + 1] = RED .. GC:L("CRAFT_BAGS_FULL") .. "|r"
        else
            parts[#parts + 1] = GC:L("CRAFT_LIMITS_BAGS", freeSlots, bagMax)
        end
        if primaryEst and primaryEst.bStockMax then
            parts[#parts + 1] = GC:L("CRAFT_LIMITS_AH", primaryEst.bStockMax)
        end
        if primaryEst and primaryEst.bestN then
            local capKey = primaryEst.bestWhy == "stock" and "CRAFT_CAP_STOCK"
                or primaryEst.bestWhy == "price" and "CRAFT_CAP_PRICE"
                or primaryEst.bestWhy == "cap" and "CRAFT_CAP_LIMIT"
                or "CRAFT_CAP_BUDGET"
            parts[#parts + 1] = GC:L("CRAFT_LIMITS_WORTH", primaryEst.bestN, GC:L(capKey))
        end
        if primaryEst and primaryEst.priceJump and primaryEst.priceJump.after > 0 then
            parts[#parts + 1] = ORANGE .. GC:L("CRAFT_LIMITS_JUMP", primaryEst.priceJump.after) .. "|r"
        end
        if primaryEst and primaryEst.unchecked then
            parts[#parts + 1] = ORANGE .. GC:L("CRAFT_CAP_UNKNOWN") .. "|r"
        end
        if #parts > 0 then
            f.limits:SetText(GREY .. table.concat(parts, "  ·  ") .. "|r")
            Place(f.limits, f, PAD, y + 2, math.max(80, width - 2 * PAD), "LEFT")
            f.limits:Show()
            y = y + ROW + 2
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
    local actW = 70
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
            f.bestTitle:SetText(GC:L("CRAFT_BUDGET_TITLE", ShortMoney(self.budgetGold or GC:CraftBudget()), GC:CraftBuffer(), srcLabel))
        else
            f.bestTitle:SetText(GC:L("CRAFT_BEST"))
        end
        Place(f.bestTitle, f, PAD, y, math.max(80, width - 2 * PAD - 92), "LEFT")
        f.bestTitle:Show()
        f.mode:SetWidth(84)
        f.mode.text:SetText(GC:L(budgetMode and "CRAFT_MODE_BUDGET" or "CRAFT_MODE_RATE"))
        f.mode:ClearAllPoints()
        f.mode:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(y - 3))
        f.mode:Show()
        y = y + ROW + 4
        -- the sortable headings, on the columns of the rows below; ASCII-safe ^ / v so no WoW font shows missing glyph boxes
        local active = sortKey
        if budgetMode and active == "default" then active = "profit" end
        local caret = sortDir == 1 and " ^" or " v"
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
            row.ah:SetSize(28, ROW + 1)
            row.ah:SetAlpha(ahOpen and 1 or 0.4)
            if e.id then row.ah:Show() else row.ah:Hide() end
            row.max.recipe = e.id
            row.max.preset = budgetMode and e.n or nil
            row.max.key = budgetMode and self.budgetKey or nil
            row.max:ClearAllPoints()
            row.max:SetPoint("TOPLEFT", f, "TOPLEFT", bx + 30, -(y - 1))
            row.max:SetSize(38, ROW + 1)
            if e.id then row.max:Show() else row.max:Hide() end
            if budgetMode then
                local why = e.why and GREY .. " " .. GC:L("CRAFT_WHY_" .. string.upper(e.why)) .. "|r" or ""
                local unchk = e.unchecked and (ORANGE .. " ?|r") or ""
                local perHour = (e.sec and e.sec > 0) and floor(e.profit * 3600 / e.sec) or 0
                row.cells[1]:SetText(GC:L("CRAFT_BUDGET_ROW", e.n, ShortMoney(e.cost), ShortSigned(e.profit), e.roi,
                    ShortMoney(perHour), Duration(e.sec)) .. unchk .. why)
                Place(row.cells[1], f, PAD + LABEL_W, y, math.max(120, listW - LABEL_W), "LEFT")
                row.cells[1]:Show()
            else
                for c, s in ipairs(sources) do
                    local v = e.rates[s.key]
                    local stockTag = ""
                    if v and (s.key == "AUCTIONATOR" or s.key == "SAFE") and e.stockMax and e.stockMax < BEST_MAX then
                        stockTag = GREY .. " (" .. GC:L("CRAFT_STOCK_TAG", e.stockMax) .. ")|r"
                    end
                    row.cells[c]:SetText(v and ((e.approx[s.key] and "~" or "") .. Rate(v) .. stockTag) or (GREY .. "-|r"))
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

-- the largest number of crafts allowed by ALL four limits:
-- 1) gold budget (less buffer)
-- 2) free bag space + stack sizes + partial stacks (+ strict min 1 free output slot)
-- 3) actual AH stock in the orderbook (no phantom crafts beyond seen listings)
-- 4) profitability (stops before a price jump makes the next craft lose money)
-- Returns qty, totalCost, limitReason, unchecked.
function Panel:MaxQty(r, key)
    local budget = GC:CraftBudget()
    if not r or not key or not budget or budget <= 0 then return nil, nil, "budget", false end
    local memo = self:Memo()
    local base = GC:CraftEstimate(r, memo, key)
    if not base or base.noOutput or base.missing or not base.cost or base.cost <= 0 then return nil, nil, nil, false end
    local unchecked = base.unchecked and true or false
    local bagMax = GC:MaxBagCrafts(r)
    if bagMax <= 0 then return 0, 0, "bags", unchecked end
    local function costAt(n)
        if n <= 1 then return base.cost end
        local est = {}
        for k, v in pairs(base) do est[k] = v end
        GC:CraftBatch(r, memo, key, n, est)
        return est.bCost or base.cost * n
    end
    local one = costAt(1)
    if not one then return nil, nil, nil, unchecked end
    if one > budget then return 0, one, "budget", unchecked end
    local reagents = MergeReagents(r)
    local raws, anyLadder, vendors, units = RawLists(reagents, base, memo, key)
    local hardCap = math.min(CRAFT_MAX_QTY, bagMax)
    if anyLadder then
        -- Single source of truth: compressed segment-jumping Walk handles stock, price jumps, vendor caps, budget & bags
        local k, _, spent, why = Walk(reagents, base.value, raws, vendors, units, budget, hardCap)
        if k <= 0 then return 0, 0, why, unchecked end
        if why == "cap" then
            if bagMax < CRAFT_MAX_QTY then why = "bags"
            elseif k >= CRAFT_MAX_QTY then why = "cap" end
        end
        return k, spent, why, unchecked
    end
    local lo, hi = 1, hardCap
    while lo < hi do
        local mid = floor((lo + hi + 1) / 2)
        local c = costAt(mid)
        if c and c <= budget then lo = mid else hi = mid - 1 end
    end
    local limitReason
    if lo < hardCap then
        limitReason = "budget"
    elseif bagMax < CRAFT_MAX_QTY and costAt(bagMax + 1) <= budget then
        limitReason = "bags"
    elseif lo >= CRAFT_MAX_QTY then
        limitReason = "cap"
    else
        limitReason = "budget"
    end
    return lo, costAt(lo), limitReason, unchecked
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
        key = PrimarySourceKey(GC:CraftSources())
    end
    local n, cost, capReason, unchecked = self:MaxQty(r, key)
    if not n or n <= 0 then
        if not silent then
            if capReason == "bags" then
                GC:Print(GC:L("CRAFT_MAX_BAGS_FULL"))
            elseif capReason == "price" then
                GC:Print(GC:L("CRAFT_MAX_PRICE"))
            elseif capReason == "stock" then
                GC:Print(GC:L("CRAFT_MAX_STOCK"))
            else
                GC:Print(GC:L("CRAFT_MAX_NONE"))
            end
        end
        return nil
    end
    GC:CraftQtySet(n)
    local left = GC:CraftBudget() - (cost or 0)
    if not silent then
        local capKey = capReason == "bags" and "CRAFT_CAP_BAGS"
            or capReason == "stock" and "CRAFT_CAP_STOCK"
            or capReason == "price" and "CRAFT_CAP_PRICE"
            or capReason == "cap" and "CRAFT_CAP_LIMIT"
            or "CRAFT_CAP_BUDGET"
        local msg = GC:L("CRAFT_MAX_SET_CAP", n, GC:L(capKey), GC:Money(cost or 0), GC:Money(left > 0 and left or 0))
        if unchecked then
            msg = msg .. " (" .. GC:L("CRAFT_CAP_UNCHECKED_HINT") .. ")"
        end
        GC:Print(msg)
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
        local e = Entry(id)
        local vol = e and tonumber(e[7]) or nil
        local ahNote = vol and (vol .. " AH") or "-"
        local aucP = Present("AUCTIONEER") and Positive(SourcePrice("AUCTIONEER", id)) or nil
        self:Print(self:L("CRAFT_PRICES_ITEM_FULL", name, id,
            money(GC:TsmEnabled() and Positive(TsmValue("DBMarket", id)) or nil),
            money(GC:TsmEnabled() and Positive(TsmValue("DBRegionSaleAvg", id)) or nil),
            money(Positive(AuctionatorPrice(id))),
            money(aucP),
            money(Positive(VendorBuy(id))),
            ahNote))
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
    if low == "tsm" or low == "tsm on" or low == "tsm off" then
        local want = low == "tsm" and not self:TsmEnabled() or (low == "tsm on")
        self:SetTsmEnabled(want)
        self:Print(self:L(want and "CRAFT_TSM_ON" or "CRAFT_TSM_OFF"))
        return
    end
    if low == "ator" or low == "ator on" or low == "ator off" or low == "auctionator" or low == "auctionator on" or low == "auctionator off" then
        local isToggle = (low == "ator" or low == "auctionator")
        local want = isToggle and not self:AuctionatorEnabled() or (low:find(" on$") ~= nil)
        self:SetAuctionatorEnabled(want)
        self:Print(self:L(want and "CRAFT_ATOR_ON" or "CRAFT_ATOR_OFF"))
        return
    end
    if low == "depth" or low == "offers" or low == "angebote" then
        local api = API()
        local sel = api and api.Selected()
        local r = sel and api.Recipe(sel)
        if r then self:CraftDepthCheckRecipe(r) else self:Print(self:L("CRAFT_PICK")) end
        return
    end
    -- where the numbers come from: every source asked for every item of the open recipe
    if low == "prices" or low == "preise" or low == "why" then
        self:CraftPriceDump()
        local n, newest, oldest = self:CraftBookInfo()
        if n > 0 then
            self:Print(self:L("CRAFT_BOOK_INFO_LIVE", n, AgeText(newest), AgeText(oldest)))
        end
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
    if low == "book" or low == "buch" then
        local n, newest, oldest = self:CraftBookInfo()
        if n == 0 then
            self:Print(self:L("CRAFT_BOOK_EMPTY"))
        else
            self:Print(self:L("CRAFT_BOOK_INFO_LIVE", n, AgeText(newest), AgeText(oldest)))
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
    "TRADE_SKILL_UPDATE", "GET_ITEM_INFO_RECEIVED", "COMMODITY_SEARCH_RESULTS_UPDATED", "COMMODITY_SEARCH_RESULTS_RECEIVED",
    "ITEM_SEARCH_RESULTS_UPDATED", "REPLICATE_ITEM_LIST_UPDATE", "AUCTION_ITEM_LIST_UPDATE",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY", "AUCTION_HOUSE_SHOW" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if event == "COMMODITY_SEARCH_RESULTS_UPDATED" or event == "COMMODITY_SEARCH_RESULTS_RECEIVED" then
        local ok = GC:CraftNoteListing(arg1)
        GC:CraftDepthSeen(arg1, ok)
    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        local ok = GC:CraftNoteItemListing(arg1)
        GC:CraftDepthSeen(type(arg1) == "table" and arg1.itemID or arg1, ok)
    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        GC:CraftNoteFullScan("replicate")
    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        GC:CraftNoteFullScan("classic")
    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        GC:CraftDepthOnThrottleReady()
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
