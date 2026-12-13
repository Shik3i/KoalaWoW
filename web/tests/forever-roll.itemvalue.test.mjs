// ForeverRoll: the value of the item on a roll card (vendor price, then the average sale price of TSM, otherwise
// Auctioneer, otherwise Auctionator) and the normal item tooltip over the icon. Both clients, both languages.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

matrix("item value: vendor price always, the auction value from TSM's sale average before Auctioneer and Auctionator", (env) => {
  env.login();
  env.run(`
    local P = ADDON.PriceSource
    ITEMINFO[1234] = { "Wert-Item", 3, 134400 } -- the client knows it: vendor price 100 copper
    P:Invalidate()
    CK("vendor price", P:VendorPrice(1234), 100)
    CK("only the vendor price", P:CardText(1234, 1, false):find(ADDON:L("PRICE_VENDOR", "1s"), 1, true) ~= nil, true)
    CK("times the count", P:CardText(1234, 3, false):find(ADDON:L("PRICE_VENDOR", "3s"), 1, true) ~= nil, true)
    -- all three price addons: TSM's average sale price wins
    local asked
    TSM_API = { GetCustomPriceValue = function(src, item) asked = src if item == "i:1234" then return 50000 end end }
    AucAdvanced = { API = { GetMarketValue = function() return 990000 end } }
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return 10 end } } }
    P:Invalidate()
    local price, _, src = P:GetPrice(1234)
    CK("TSM first", src, "TSM")
    CK("the sale average", asked, "DBRegionSaleAvg")
    CK("its price", price, 50000)
    local text = P:CardText(1234, 1, false)
    CK("vendor in the text", text:find(ADDON:L("PRICE_VENDOR", "1s"), 1, true) ~= nil, true)
    CK("auction in the text", text:find(ADDON:L("PRICE_APPROX", "5g"), 1, true) ~= nil, true)
    CK("vendor before auction", text:find(ADDON:L("PRICE_VENDOR", "1s"), 1, true) < text:find(ADDON:L("PRICE_APPROX", "5g"), 1, true), true)
    -- no sale average: Auctioneer
    TSM_API = { GetCustomPriceValue = function() return nil end }
    P:Invalidate()
    price, _, src = P:GetPrice(1234)
    CK("then Auctioneer", src .. " " .. price, "Auctioneer 990000")
    -- no Auctioneer either: Auctionator
    AucAdvanced = nil
    P:Invalidate()
    price, _, src = P:GetPrice(1234)
    CK("then Auctionator", src .. " " .. price, "Auctionator 10")
    -- soulbound: the vendor price, no auction value
    text = P:CardText(1234, 1, true)
    CK("bound: vendor", text:find(ADDON:L("PRICE_VENDOR", "1s"), 1, true) ~= nil, true)
    CK("bound: no auction", text:find("≈", 1, true), nil)
    -- switched off: nothing
    ADDON:GetConfig().showItemPrice = false P:Invalidate()
    CK("off", P:CardText(1234, 1, false), nil)
    ADDON:GetConfig().showItemPrice = true
    TSM_API, Auctionator = nil, nil
  `);
  noFails(env);
});

matrix("item value on the card; the icon shows the normal item tooltip while rolling and afterwards", (env) => {
  env.login();
  env.run(`
    TSM_API = { GetCustomPriceValue = function() return 250000 end }
    ADDON.PriceSource:Invalidate()
    local r = StartRoll("Ring der Probe")
    local s = Session(r)
    ITEMINFO[s.itemID] = { "Ring der Probe", 3, 134400 }
    ADDON.PriceSource:Invalidate()
    ADDON.RollStageUI:RefreshCards()
    ADDON.RollStageUI:UpdateCard(s)
    local card = CardOf(r)
    CK("value on the card", card.subText:GetText():find(ADDON:L("PRICE_APPROX", "25g"), 1, true) ~= nil, true)
    CK("vendor on the card", card.subText:GetText():find(ADDON:L("PRICE_VENDOR", "1s"), 1, true) ~= nil, true)
    -- hovering the icon: the item's own link
    card.iconBtn._s.OnEnter(card.iconBtn)
    CK("tooltip shown", TIP_SHOWN, true)
    CK("the item link", TIP_LINK, s.itemLink)
    -- a link without lines: the roll item of the client
    TIP_LINK_EMPTY = true
    card.iconBtn._s.OnEnter(card.iconBtn)
    CK("falls back to the roll", TIP_ROLL, r)
    TIP_LINK_EMPTY = nil
    -- the roll is over: still the item
    Fire("CHAT_MSG_LOOT", Fmt(LOOT_ROLL_PASSED_SELF, LOOTHISTORY_ID, ItemLink(r)))
    card.iconBtn._s.OnLeave(card.iconBtn)
    card.iconBtn._s.OnEnter(card.iconBtn)
    CK("after the choice", TIP_LINK, s.itemLink)
    TSM_API = nil
  `);
  noFails(env);
});
