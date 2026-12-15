local _, GC = ...

-- Gold per hour of a recipe. A small panel under the profession window: the selected recipe with its profit per craft,
-- the time one craft takes (the cast time of the recipe) and the profit per hour, plus the best learned recipes by
-- profit per hour. Prices are the auction prices GoldClock already reads (TSM, Auctioneer, Auctionator); without one
-- of them nothing is shown, as a profit worked out from vendor prices alone says nothing.
-- Both profession windows are served: the Retail-style one (C_TradeSkillUI) and the Classic one (GetTradeSkill*).
-- The panel reads, it never clicks or crafts anything, and it does not touch the windows or the price addons' lines.

local type, tonumber, pairs, ipairs, pcall, floor, format = type, tonumber, pairs, ipairs, pcall, math.floor, string.format
local tsort, tinsert = table.sort, table.insert

local Safe = GC.Safe
local DEFAULT_CAST = 2        -- seconds assumed when the client reports no cast time
local DEFAULT_CUT = 5         -- percent of the sale the auction house keeps
local COOLDOWN_MS = 30000     -- a recipe with a longer base cooldown (a transmute, Mooncloth) has no hourly rate
local TOP_N = 5
local MAX_RECIPES = 400
local POLL = 0.5
local RENDER_SECONDS = 5
local TOP_SECONDS = 30
local LINE = 13
local GREEN, RED, GREY, ACCENT = "|cff4ade80", "|cfff87171", "|cff94a3b8", "|cffffd24d"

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
-- vendor sell price and whether the item binds when picked up (an auction price means nothing then)
local function ItemMeta(id)
    local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if not get then return nil end
    local ok, name, _, _, _, _, _, _, _, _, _, sell, _, _, bind = pcall(get, id)
    if not ok or Safe(name) == nil then
        if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
        return nil
    end
    return Num(sell), Safe(bind) == 1
end

function GC:HasAuctionSource()
    local tsm = _G.TSM_API
    if type(tsm) == "table" and type(tsm.GetCustomPriceValue) == "function" then return "TSM" end
    local auc = _G.AucAdvanced
    if type(auc) == "table" and type(auc.API) == "table" and type(auc.API.GetMarketValue) == "function" then return "Auctioneer" end
    local api = _G.Auctionator
    if type(api) == "table" and type(api.API) == "table" and type(api.API.v1) == "table" then return "Auctionator" end
    return nil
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
    r.castSec = CastSeconds(id)
    r.cooldown = HasCooldown(id)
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
    return GC.craftSelected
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

function Classic.Selected()
    local i = _G.GetTradeSkillSelectionIndex and Num(_G.GetTradeSkillSelectionIndex())
    return i or nil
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
-- the estimate of one recipe
-- ---------------------------------------------------------------------------------------------------------------------
function GC:CraftCut()
    local cut = self.db and tonumber(self.db.craftCut)
    if not cut or cut < 0 or cut > 50 then cut = DEFAULT_CUT end
    return cut
end

-- a price asked once per pass: the list of the best recipes meets the same reagents again and again, and the price
-- addons are slow
local function Priced(self, id, memo)
    if not memo then return self:AuctionPrice(id) end
    local hit = memo[id]
    if hit == nil then
        hit = self:AuctionPrice(id) or false
        memo[id] = hit
    end
    return hit or nil
end

-- cost of the reagents, value of what is made, profit per craft and per hour; fields stay nil where unknown
function GC:CraftEstimate(r, memo)
    local est = { name = r.name, id = r.id, cooldown = r.cooldown and true or false }
    if not r.outId then est.noOutput = true return est end
    local made = ((r.outMin or 1) + (r.outMax or r.outMin or 1)) / 2
    local vendor, bound = ItemMeta(r.outId)
    local auction = (not bound) and Priced(self, r.outId, memo) or nil
    local net = auction and floor(auction * (100 - self:CraftCut()) / 100) or nil
    local unit, source
    if net and (not vendor or net > vendor) then unit, source = net, "AUCTION"
    elseif vendor then unit, source = vendor, "VENDOR" end
    if not unit then est.noValue = true return est end
    est.value, est.source, est.made = floor(unit * made + 0.5), source, made
    local cost = 0
    for _, rg in ipairs(r.reagents) do
        local p = Priced(self, rg.id, memo)
        if not p then
            p = ItemMeta(rg.id)
            if p then est.approxCost = true end -- the vendor sells to you dearer than it buys from you
        end
        if p then cost = cost + p * rg.n else est.missing = true end
    end
    if r.broken then est.missing = true end
    est.cost = cost
    est.profit = est.value - cost
    est.sec = r.castSec
    if not est.sec then est.sec, est.approxTime = DEFAULT_CAST, true end
    if not est.missing and not est.cooldown then
        est.perHour = floor(est.profit * 3600 / est.sec)
    end
    return est
end

-- the best learned recipes of the open profession by profit per hour
function GC:CraftBest(api)
    local list, memo = {}, {}
    local seen = 0
    for _, id in ipairs(api.All()) do
        seen = seen + 1
        if seen > MAX_RECIPES then break end
        local r = api.Recipe(id)
        if r and r.learned then
            local est = self:CraftEstimate(r, memo)
            if est.perHour and est.perHour > 0 then list[#list + 1] = est end
        end
    end
    tsort(list, function(a, b)
        if a.perHour ~= b.perHour then return a.perHour > b.perHour end
        return (a.name or "") < (b.name or "")
    end)
    while #list > TOP_N do list[#list] = nil end
    return list
end

-- ---------------------------------------------------------------------------------------------------------------------
-- the panel
-- ---------------------------------------------------------------------------------------------------------------------
local Panel = {}
GC.CraftPanel = Panel

-- a sign in colour in front of the money: the money's own colours would end a colour around the whole text
local function Signed(money)
    if money < 0 then return RED .. "-|r" .. GC:Money(-money) end
    return GREEN .. "+|r" .. GC:Money(money)
end

local function Seconds(s)
    return format("%.1f s", s)
end

function Panel:Build(parent)
    local f = CreateFrame("Frame", "GoldClockCraftPanel", parent)
    f:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", 0, 2)
    f:SetPoint("TOPRIGHT", parent, "BOTTOMRIGHT", 0, 2)
    f:SetHeight(60)
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints(f)
    f.bg:SetColorTexture(0.05, 0.06, 0.09, 0.92)
    f.lines = {}
    for i = 1, 3 + TOP_N + 1 do
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        fs:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -(5 + (i - 1) * LINE))
        fs:SetPoint("RIGHT", f, "RIGHT", -8, 0)
        f.lines[i] = fs
    end
    f:SetScript("OnUpdate", function(_, dt) Panel:OnUpdate(dt) end)
    self.frame = f
    return f
end

function Panel:Set(texts)
    local f = self.frame
    for i, fs in ipairs(f.lines) do
        local t = texts[i]
        fs:SetText(t or "")
        if t then fs:Show() else fs:Hide() end
    end
    f:SetHeight(10 + #texts * LINE)
    self.texts = texts
end

-- the title names the price source: its numbers can differ from the line another addon draws in the same window
local function Title()
    local src = GC:HasAuctionSource()
    return ACCENT .. GC:L("CRAFT_TITLE") .. "|r" .. (src and (GREY .. "  (" .. src .. ")|r") or "")
end

-- the lines of the selected recipe
function Panel:Head(est)
    local out = { Title() }
    local name = est.name or "?"
    if est.noOutput then
        out[2] = format("%s: %s", name, GREY .. GC:L("CRAFT_NO_ITEM") .. "|r")
    elseif est.noValue then
        out[2] = format("%s: %s", name, GREY .. GC:L("CRAFT_NO_VALUE") .. "|r")
    elseif est.cooldown then
        out[2] = format("%s: %s", name, GREY .. GC:L("CRAFT_COOLDOWN") .. "|r")
    elseif est.missing then
        out[2] = format("%s: %s", name, GREY .. GC:L("CRAFT_NO_COST") .. "|r")
    else
        local rate = (est.approxCost or est.approxTime) and "~" or ""
        out[2] = format("%s: %s%s", name, rate, GC:L("PER_HOUR", Signed(est.perHour)))
    end
    if est.value and not est.noValue then
        local tilde = est.approxCost and "~" or ""
        local cost = est.missing and "?" or (tilde .. GC:Money(est.cost))
        local sec = (est.approxTime and "~" or "") .. Seconds(est.sec)
        out[3] = GC:L("CRAFT_DETAIL", est.missing and "?" or Signed(est.profit), cost, GC:Money(est.value), sec)
    end
    return out
end

function Panel:Render()
    local api, f = API(), self.frame
    if not api or not f then return end
    local now = Now()
    local texts
    local sel = api.Selected()
    if sel then
        local r = api.Recipe(sel)
        if r then texts = self:Head(GC:CraftEstimate(r)) end
    end
    texts = texts or { Title(), GREY .. GC:L("CRAFT_PICK") .. "|r" }
    if not self.top or not self.topAt or now - self.topAt >= TOP_SECONDS then
        self.top, self.topAt = GC:CraftBest(api), now
    end
    if #self.top > 0 then
        texts[#texts + 1] = GREY .. GC:L("CRAFT_BEST") .. "|r"
        for i, e in ipairs(self.top) do
            local tilde = (e.approxCost or e.approxTime) and "~" or ""
            texts[#texts + 1] = format("%d. %s  %s%s", i, e.name or "?", tilde, GC:L("PER_HOUR", Signed(e.perHour)))
        end
    end
    self.sel, self.at, self.dirty = sel, now, false
    self:Set(texts)
end

function Panel:OnUpdate(dt)
    self.acc = (self.acc or 0) + (dt or 0)
    if self.acc < POLL then return end
    self.acc = 0
    local api = API()
    if not api or not GC.db or GC.db.craft == false or not GC:HasAuctionSource() then
        if self.frame then self.frame:Hide() end
        return
    end
    self.frame:Show()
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
    if not GC:HasAuctionSource() then self.frame:Hide() return end
    self.frame:Show()
    self:Render()
end

-- /goldclock craft [on | off | cut N]: what the panel does and why it may be silent
function GC:CraftCommand(arg)
    local low = string.lower(tostring(arg or ""))
    local cut = low:match("^cut%s+(%d+)")
    if cut then
        self.db.craftCut = math.min(50, tonumber(cut))
        Panel.dirty, Panel.top = true, nil
        self:Print(self:L("CRAFT_CUT_SET", self:CraftCut()))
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
        parent and parent:GetName() or self:L("STATUS_NONE")))
end

local ev = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "TRADE_SKILL_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
    if event == "TRADE_SKILL_SHOW" then
        GC.craftSelected = nil
        Panel:Open()
    elseif event == "TRADE_SKILL_CLOSE" then
        GC.craftSelected = nil
    elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" or event == "TRADE_SKILL_UPDATE" then
        Panel.dirty = true
    elseif Panel.frame and Panel.frame:IsShown() then
        Panel.dirty = true -- an item name or price arrived
    end
end)

-- the Retail recipe list tells which recipe was picked
if type(_G.EventRegistry) == "table" and type(_G.EventRegistry.RegisterCallback) == "function" then
    pcall(_G.EventRegistry.RegisterCallback, _G.EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected",
        function(_, info)
            if type(info) == "table" then GC.craftSelected = Num(info.recipeID) end
            Panel.dirty = true
        end, Panel)
end
