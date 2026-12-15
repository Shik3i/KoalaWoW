-- AUTO-GENERATED StaticVendorDB by scripts/build-vendor-db.mjs (175 items).
local _, Addon = ...

local floor, max, pairs, format, tonumber = math.floor, math.max, pairs, string.format, tonumber
local time = time

local VendorData = {}
Addon.VendorData = VendorData

-- Comprehensive WoW Classic / Forever vendor database (EN + DE, per-1-unit base copper before rep discount).
Addon.StaticVendorDB = {
    [159] = { name = "Refreshing Spring Water", nameDE = "Erfrischendes Quellwasser", baseCost = 5, vendorSell = 1, maxStackSize = 20, depositUnit = 5, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Drink Vendors (All Zones)" },
    [765] = { name = "Silverleaf", nameDE = "Silberblatt", baseCost = 25, vendorSell = 6, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Herbalism & Alchemy Vendors (Starting Zones — Limited)" },
    [785] = { name = "Mageroyal", nameDE = "Maguskönigskraut", baseCost = 80, vendorSell = 20, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Dalria (Ashenvale) / Hula (Wetlands) — Limited" },
    [1179] = { name = "Ice Cold Milk", nameDE = "Eiskalte Milch", baseCost = 125, vendorSell = 31, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Drink Vendors (All Major Cities)" },
    [1205] = { name = "Melon Juice", nameDE = "Melonensaft", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Drink Vendors (Lv 25+ Zones)" },
    [1645] = { name = "Moonberry Juice", nameDE = "Mondbeerensaft", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Drink Vendors (Lv 45+ Zones)" },
    [1708] = { name = "Sweet Nectar", nameDE = "Süßer Nektar", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Drink Vendors (Lv 35+ Zones)" },
    [1942] = { name = "Jungle Remedy", nameDE = "Dschungelarznei", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 30, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Trade Vendors (Stranglethorn Vale)" },
    [2320] = { name = "Coarse Thread", nameDE = "Grober Faden", baseCost = 10, vendorSell = 2, maxStackSize = 20, depositUnit = 5, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring & Leatherworking Vendors (All Cities)" },
    [2321] = { name = "Fine Thread", nameDE = "Feiner Faden", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring & Leatherworking Vendors (All Cities)" },
    [2324] = { name = "Bleach", nameDE = "Bleiche", baseCost = 25, vendorSell = 6, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [2325] = { name = "Black Dye", nameDE = "Schwarzer Farbstoff", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [2447] = { name = "Peacebloom", nameDE = "Friedensblume", baseCost = 25, vendorSell = 6, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Herbalism & Alchemy Vendors (Starting Zones — Limited)" },
    [2449] = { name = "Earthroot", nameDE = "Erdwurzel", baseCost = 50, vendorSell = 12, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Algernon (Undercity) / Soolie Berryfizz (IF) — Limited" },
    [2450] = { name = "Briarthorn", nameDE = "Wilddornrose", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Alchemy Vendors (Duskwood, Barrens, Hillsbrad — Limited)" },
    [2453] = { name = "Bruiseweed", nameDE = "Beulengras", baseCost = 120, vendorSell = 30, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Hillsbrad / Stonetalon Alchemy Vendors — Limited" },
    [2596] = { name = "Skin of Dwarven Stout", nameDE = "Schlauch Zwergenstarkbier", baseCost = 20, vendorSell = 5, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Tavern Vendors (Kharanos, Ironforge)" },
    [2604] = { name = "Red Dye", nameDE = "Roter Farbstoff", baseCost = 50, vendorSell = 12, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring & Trade Supply Vendors (All Cities)" },
    [2605] = { name = "Green Dye", nameDE = "Grüner Farbstoff", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [2678] = { name = "Mild Spices", nameDE = "Milde Gewürze", baseCost = 10, vendorSell = 2, maxStackSize = 20, depositUnit = 5, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Cooking & Trade Supply Vendors (All Cities)" },
    [2686] = { name = "Thunder Ale", nameDE = "Donnerbräu", baseCost = 40, vendorSell = 10, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Tavern Vendors (Kharanos, Ironforge)" },
    [2692] = { name = "Hot Spices", nameDE = "Scharfe Gewürze", baseCost = 40, vendorSell = 10, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Cooking & Trade Supply Vendors (All Cities)" },
    [2723] = { name = "Bottle of Pinot Noir", nameDE = "Flasche Pinot Noir", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Wine & Tavern Vendors (Stormwind, Goldshire)" },
    [2880] = { name = "Weak Flux", nameDE = "Schwacher Flux", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Blacksmithing Vendors (All Major Cities & Towns)" },
    [2894] = { name = "Rhapsody Malt", nameDE = "Rhapsodiemalz", baseCost = 20, vendorSell = 5, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Tavern Vendors (Dun Morogh, Loch Modan)" },
    [2928] = { name = "Dust of Decay", nameDE = "Staub des Verfalls", baseCost = 150, vendorSell = 37, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Poison Supplies Vendors (All Major Cities)" },
    [2930] = { name = "Essence of Agony", nameDE = "Essenz der Pein", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 50, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Poison Supplies Vendors (All Major Cities)" },
    [3355] = { name = "Wild Steelbloom", nameDE = "Wildstahlblume", baseCost = 300, vendorSell = 75, maxStackSize = 20, depositUnit = 35, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Stranglethorn / Arathi Alchemy Vendors — Limited" },
    [3356] = { name = "Kingsblood", nameDE = "Königsblut", baseCost = 400, vendorSell = 100, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Desolace / Swamp of Sorrows Vendors — Limited" },
    [3357] = { name = "Liferoot", nameDE = "Lebenswurz", baseCost = 450, vendorSell = 112, maxStackSize = 20, depositUnit = 45, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Dustwallow / Feralas Vendors — Limited" },
    [3358] = { name = "Khadgar's Whisker", nameDE = "Khadgars Schnurrbart", baseCost = 800, vendorSell = 200, maxStackSize = 20, depositUnit = 65, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Feralas / Azshara Vendors — Limited" },
    [3371] = { name = "Empty Vial", nameDE = "Leere Phiole", baseCost = 5, vendorSell = 1, maxStackSize = 20, depositUnit = 5, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Alchemy & Trade Supply Vendors (All Major Cities)" },
    [3372] = { name = "Leaded Vial", nameDE = "Verbleite Phiole", baseCost = 40, vendorSell = 10, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Alchemy & Trade Supply Vendors (All Major Cities)" },
    [3466] = { name = "Strong Flux", nameDE = "Starker Flux", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 75, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Blacksmithing Vendors (All Major Cities)" },
    [3713] = { name = "Soothing Spices", nameDE = "Lindernde Gewürze", baseCost = 160, vendorSell = 40, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Cooking Vendors (Stormwind, Orgrimmar, Booty Bay)" },
    [3818] = { name = "Fadeleaf", nameDE = "Blassblatt", baseCost = 700, vendorSell = 175, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Blasted Lands / Tanaris Vendors — Limited" },
    [3820] = { name = "Stranglekelp", nameDE = "Würgetang", baseCost = 400, vendorSell = 100, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Booty Bay / Ratchet / Menethil Alchemy Vendors — Limited" },
    [3821] = { name = "Goldthorn", nameDE = "Golddorn", baseCost = 700, vendorSell = 175, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Hinterlands / Badlands Vendors — Limited" },
    [3857] = { name = "Coal", nameDE = "Kohle", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Blacksmithing & Mining Vendors (All Cities)" },
    [3927] = { name = "Fine Aged Cheddar", nameDE = "Feiner alter Cheddar", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Cheese & Innkeeper Vendors (Stormwind, Booty Bay)" },
    [4289] = { name = "Salt", nameDE = "Salz", baseCost = 50, vendorSell = 12, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Leatherworking & Trade Supply Vendors (All Cities)" },
    [4291] = { name = "Silken Thread", nameDE = "Seidenfaden", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 30, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring & Leatherworking Vendors (All Cities)" },
    [4340] = { name = "Gray Dye", nameDE = "Grauer Farbstoff", baseCost = 350, vendorSell = 87, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [4341] = { name = "Yellow Dye", nameDE = "Gelber Farbstoff", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [4342] = { name = "Purple Dye", nameDE = "Purpurfarbstoff", baseCost = 2500, vendorSell = 625, maxStackSize = 20, depositUnit = 80, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [4361] = { name = "Copper Tube", nameDE = "Kupferröhre", baseCost = 150, vendorSell = 37, maxStackSize = 10, depositUnit = 25, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Engineering Vendors (Limited Respawn — Ironforge / Orgrimmar)" },
    [4371] = { name = "Bronze Tube", nameDE = "Bronzeröhre", baseCost = 800, vendorSell = 200, maxStackSize = 10, depositUnit = 50, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Engineering Vendors (Limited Respawn — Ironforge / Orgrimmar)" },
    [4375] = { name = "Whirring Bronze Gizmo", nameDE = "Surrendes bronzenes Dingsda", baseCost = 400, vendorSell = 100, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Engineering Vendors (Gadgetzan, Booty Bay — Limited)" },
    [4382] = { name = "Bronze Framework", nameDE = "Bronzegerüst", baseCost = 2400, vendorSell = 600, maxStackSize = 10, depositUnit = 80, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Engineering Vendors (Limited Respawn — Gadgetzan / Booty Bay)" },
    [4389] = { name = "Gyrochronatom", nameDE = "Gyrochronatom", baseCost = 300, vendorSell = 75, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Engineering Vendors (Ironforge, Orgrimmar, Booty Bay) — Limited" },
    [4399] = { name = "Wooden Stock", nameDE = "Holzkolben", baseCost = 200, vendorSell = 50, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Engineering Vendors (All Major Cities)" },
    [4400] = { name = "Heavy Stock", nameDE = "Schwerer Kolben", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 75, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Engineering Vendors (Ironforge, Orgrimmar, Gadgetzan)" },
    [4404] = { name = "Silver Contact", nameDE = "Silberkontakt", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Engineering Vendors (All Major Cities — Limited)" },
    [4470] = { name = "Simple Wood", nameDE = "Einfaches Holz", baseCost = 38, vendorSell = 9, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Trade Supply Vendors (All Major Cities)" },
    [4497] = { name = "Heavy Brown Bag", nameDE = "Schwere braune Tasche", baseCost = 20000, vendorSell = 5000, maxStackSize = 1, depositUnit = 200, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Bag & Trade Supply Vendors (All Major Cities)" },
    [4498] = { name = "Brown Leather Satchel", nameDE = "Braune Ledertasche", baseCost = 2500, vendorSell = 625, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Bag & Trade Supply Vendors (All Major Cities)" },
    [4536] = { name = "Shiny Red Apple", nameDE = "Glänzender roter Apfel", baseCost = 5, vendorSell = 1, maxStackSize = 20, depositUnit = 5, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Food Vendors (All Starting Zones)" },
    [4544] = { name = "Mulgore Spice Bread", nameDE = "Gewürzbrot aus Mulgore", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Thunder Bluff / Horde Innkeepers" },
    [4599] = { name = "Cured Ham Steak", nameDE = "Gepökeltes Schinkensteak", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Meat Vendors (Lv 35+ Towns)" },
    [4601] = { name = "Soft Banana Bread", nameDE = "Weiches Bananenbrot", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Booty Bay / Ratchet Food Vendors" },
    [5140] = { name = "Flash Powder", nameDE = "Blitzstrahlpulver", baseCost = 200, vendorSell = 50, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Rogue & Poison Vendors (All Major Cities)" },
    [5141] = { name = "Lethargy Root", nameDE = "Lethargiewurz", baseCost = 250, vendorSell = 62, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Poison Supplies Vendors (All Major Cities)" },
    [5173] = { name = "Deathweed", nameDE = "Todeswurz", baseCost = 100, vendorSell = 25, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Poison Supplies Vendors (All Major Cities)" },
    [5530] = { name = "Blinding Powder", nameDE = "Blendungspulver", baseCost = 400, vendorSell = 100, maxStackSize = 20, depositUnit = 30, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Rogue & Poison Vendors (All Major Cities)" },
    [5565] = { name = "Infernal Stone", nameDE = "Höllenstein", baseCost = 5000, vendorSell = 1250, maxStackSize = 5, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent & Demonology Vendors (All Major Cities)" },
    [5637] = { name = "Recipe: Free Action Potion", nameDE = "Rezept: Trank der freien Aktion", baseCost = 1800, vendorSell = 450, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Hula (Wetlands) / Khorgan (Durotar) / Limited Vendor" },
    [5640] = { name = "Recipe: Rage Potion", nameDE = "Rezept: Wuttrank", baseCost = 100, vendorSell = 25, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Xandar Goodbeard (Loch Modan) / Hagrus (Orgrimmar) — Limited" },
    [5642] = { name = "Recipe: Free Action Potion (Vendor)", nameDE = "Rezept: Trank der freien Aktion (Händler)", baseCost = 1800, vendorSell = 450, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Soolie Berryfizz (Ironforge) / Algernon (Undercity) — Limited" },
    [5643] = { name = "Recipe: Great Rage Potion", nameDE = "Rezept: Großer Wuttrank", baseCost = 2000, vendorSell = 500, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Hagrus (Orgrimmar) / Defias Profiteer (Westfall) — Limited" },
    [6053] = { name = "Recipe: Holy Protection Potion", nameDE = "Rezept: Heiligschutztrank", baseCost = 1000, vendorSell = 250, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Dalria (Ashenvale) / Hula (Wetlands) — Limited" },
    [6054] = { name = "Recipe: Shadow Protection Potion", nameDE = "Rezept: Schattenschutztrank", baseCost = 1300, vendorSell = 325, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Chrislon (Hillsbrad) / Christoph Jeffcoat (Hillsbrad) — Limited" },
    [6055] = { name = "Recipe: Fire Protection Potion", nameDE = "Rezept: Feuerschutztrank", baseCost = 1500, vendorSell = 375, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Nandar Branson (Hillsbrad) / Jeeda (Stonetalon) — Limited" },
    [6056] = { name = "Recipe: Shadow Oil", nameDE = "Rezept: Schattenöl", baseCost = 2500, vendorSell = 625, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Montarr (Thousand Needles) / Bliztik (Duskwood) — Limited" },
    [6057] = { name = "Recipe: Nature Protection Potion", nameDE = "Rezept: Naturschutztrank", baseCost = 2000, vendorSell = 500, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Bronk (Feralas) / Logannas (Feralas) — Limited" },
    [6217] = { name = "Copper Rod", nameDE = "Kupferrute", baseCost = 124, vendorSell = 31, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Enchanting Vendors (All Major Cities)" },
    [6260] = { name = "Blue Dye", nameDE = "Blauer Farbstoff", baseCost = 50, vendorSell = 12, maxStackSize = 20, depositUnit = 10, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring & Trade Supply Vendors (All Cities)" },
    [6261] = { name = "Orange Dye", nameDE = "Oranger Farbstoff", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (All Major Cities)" },
    [6349] = { name = "Formula: Enchant 2H Weapon - Lesser Intellect", nameDE = "Formel: Zweihandwaffe - Geringe Intelligenz", baseCost = 500, vendorSell = 125, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Leo Sarn (Silverpine) / Jessara Cordell (Stormwind) — Limited" },
    [6375] = { name = "Formula: Enchant Bracer - Lesser Spirit", nameDE = "Formel: Armschiene - Geringe Willenskraft", baseCost = 1000, vendorSell = 250, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Kulwia (Stonetalon) / Dalria (Ashenvale) — Limited" },
    [7678] = { name = "Recipe: Thistle Tea", nameDE = "Rezept: Disteltee", baseCost = 200, vendorSell = 50, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Smudge Thunderwood (Alterac — Ravenholdt) — Limited" },
    [8343] = { name = "Heavy Silken Thread", nameDE = "Schwerer Seidenfaden", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 75, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring & Leatherworking Vendors (All Cities)" },
    [8766] = { name = "Morning Glory Dew", nameDE = "Morgentau", baseCost = 2400, vendorSell = 600, maxStackSize = 20, depositUnit = 75, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Drink Vendors (Everlook, Gadgetzan, Silithus)" },
    [8831] = { name = "Purple Lotus", nameDE = "Lila Lotus", baseCost = 1200, vendorSell = 300, maxStackSize = 20, depositUnit = 80, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Evie Whirlbrew (Everlook) / Azshara Vendors — Limited" },
    [8836] = { name = "Arthas' Tears", nameDE = "Arthas' Tränen", baseCost = 1400, vendorSell = 350, maxStackSize = 20, depositUnit = 85, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Western Plaguelands / Felwood Vendors — Limited" },
    [8838] = { name = "Sungrass", nameDE = "Sonnengras", baseCost = 1500, vendorSell = 375, maxStackSize = 20, depositUnit = 85, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Un'Goro / Felwood / Azshara Vendors — Limited" },
    [8839] = { name = "Blindweed", nameDE = "Blindkraut", baseCost = 1600, vendorSell = 400, maxStackSize = 20, depositUnit = 90, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Swamp of Sorrows / Un'Goro Vendors — Limited" },
    [8845] = { name = "Ghost Mushroom", nameDE = "Geisterpilz", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Hinterlands / Felwood Vendors — Limited" },
    [8846] = { name = "Gromsblood", nameDE = "Gromsblut", baseCost = 2400, vendorSell = 600, maxStackSize = 20, depositUnit = 110, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Blasted Lands / Felwood Vendors — Limited" },
    [8923] = { name = "Essence of Pain", nameDE = "Essenz des Schmerzes", baseCost = 400, vendorSell = 100, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Poison Supplies Vendors (All Major Cities)" },
    [8924] = { name = "Dust of Deterioration", nameDE = "Staub der Verschlechterung", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 30, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Poison Supplies Vendors (All Major Cities)" },
    [8925] = { name = "Crystal Vial", nameDE = "Kristallphiole", baseCost = 500, vendorSell = 125, maxStackSize = 20, depositUnit = 50, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Alchemy & Trade Supply Vendors (All Major Cities)" },
    [8932] = { name = "Alterac Swiss", nameDE = "Alterac-Schweizer", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Cheese & Innkeeper Vendors (Southshore, Stormwind, Gadgetzan)" },
    [8950] = { name = "Homemade Cherry Pie", nameDE = "Hausgemachter Kirschkuchen", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Bakers (Lv 45+ Towns)" },
    [8952] = { name = "Roasted Quail", nameDE = "Gebratene Wachtel", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Consumable", vendors = "Innkeepers & Meat Vendors (Lv 45+ Towns)" },
    [9300] = { name = "Recipe: Elixir of Demonslaying", nameDE = "Rezept: Elixier des Dämonentötens", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Rartar (Swamp of Sorrows) / Nina Lightbrew (Blasted Lands) — Limited" },
    [9301] = { name = "Recipe: Elixir of Shadow Power", nameDE = "Rezept: Elixier der Schattenmacht", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Maria Lumere (Stormwind) / Algernon (Undercity) — Limited" },
    [9302] = { name = "Recipe: Ghost Dye", nameDE = "Rezept: Geisterfarbstoff", baseCost = 9000, vendorSell = 2250, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Bronk (Feralas) / Logannas (Feralas) — Limited" },
    [9303] = { name = "Recipe: Philosopher's Stone", nameDE = "Rezept: Stein der Weisen", baseCost = 8000, vendorSell = 2000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Alchemist Pestlezugg (Gadgetzan — Tanaris)" },
    [10290] = { name = "Pink Dye", nameDE = "Rosa Farbstoff", baseCost = 2500, vendorSell = 625, maxStackSize = 20, depositUnit = 80, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (Darnassus, Ironforge, Undercity)" },
    [10647] = { name = "Engineer's Ink", nameDE = "Ingenieurstinte", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 75, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Engineering Vendors (Ironforge, Orgrimmar, Booty Bay)" },
    [10648] = { name = "Blank Parchment", nameDE = "Leeres Pergament", baseCost = 125, vendorSell = 31, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Engineering & Trade Supply Vendors (All Cities)" },
    [10858] = { name = "Plans: Solid Iron Maul", nameDE = "Pläne: Massiver Eisenschlägel", baseCost = 3000, vendorSell = 750, maxStackSize = 1, depositUnit = 120, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Muuran (Desolace) / Hahrana Ironhide (Feralas) — Limited" },
    [11101] = { name = "Formula: Enchant Bracer - Lesser Strength", nameDE = "Formel: Armschiene - Geringe Stärke", baseCost = 2500, vendorSell = 625, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Lilly (Silverpine) / Dalria (Ashenvale) — Limited" },
    [11207] = { name = "Formula: Enchant Weapon - Fiery Weapon", nameDE = "Formel: Waffe - Feurige Waffe", baseCost = 12000, vendorSell = 3000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Blackrock Depths (Pyromancer Loregrain — Drop/Vendor Alt)" },
    [11291] = { name = "Star Wood", nameDE = "Sternenholz", baseCost = 4500, vendorSell = 1125, maxStackSize = 20, depositUnit = 125, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Enchanting Vendors (Major Cities, Moonglade)" },
    [11362] = { name = "Medium Quiver", nameDE = "Mittlerer Köcher", baseCost = 1000, vendorSell = 250, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Bowyer & Gunsmith Vendors (All Major Cities)" },
    [11363] = { name = "Small Shot Pouch", nameDE = "Kleiner Schrotbeutel", baseCost = 1000, vendorSell = 250, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Gunsmith & Bowyer Vendors (All Major Cities)" },
    [12162] = { name = "Plans: Hardened Iron Shortsword", nameDE = "Pläne: Gehärtetes Eisenkurzschwert", baseCost = 3000, vendorSell = 750, maxStackSize = 1, depositUnit = 120, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Jutak (Booty Bay) — Limited Respawn" },
    [12163] = { name = "Plans: Moonsteel Broadsword", nameDE = "Pläne: Mondstahlbreitschwert", baseCost = 4400, vendorSell = 1100, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Zarena Cromwind (Booty Bay) — Limited Respawn" },
    [12164] = { name = "Plans: Massive Iron Axe", nameDE = "Pläne: Massive Eisenaxt", baseCost = 4400, vendorSell = 1100, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Jaquilina Dramet (Stranglethorn) — Limited Respawn" },
    [12229] = { name = "Recipe: Hot Wolf Ribs", nameDE = "Rezept: Scharfe Wolfrippchen", baseCost = 2200, vendorSell = 550, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Drakk Stonehand (The Hinterlands) / Ogg'marr (Dustwallow)" },
    [12233] = { name = "Recipe: Mystery Stew", nameDE = "Rezept: Eigenartiger Eintopf", baseCost = 3000, vendorSell = 750, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Super-Seller 680 (Desolace) / Keena (Arathi)" },
    [12240] = { name = "Recipe: Heavy Kodo Stew", nameDE = "Rezept: Schwerer Kodoeintopf", baseCost = 7000, vendorSell = 1750, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Sheendra Tallgrass (Feralas) / Nerrist (Stranglethorn)" },
    [12958] = { name = "Recipe: Transmute Arcanite", nameDE = "Rezept: Arkanit transmutieren", baseCost = 50000, vendorSell = 12500, maxStackSize = 1, depositUnit = 300, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Alchemist Pestlezugg (Gadgetzan — Tanaris)" },
    [13478] = { name = "Recipe: Elixir of Superior Defense", nameDE = "Rezept: Elixier der überlegenen Verteidigung", baseCost = 13000, vendorSell = 3250, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Kor'geld (Orgrimmar) / Ulthir (Darnassus) — Limited" },
    [13479] = { name = "Recipe: Gift of Arthas", nameDE = "Rezept: Arthas' Gabe", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Algernon (Undercity) / Maria Lumere (Stormwind) — Limited" },
    [13480] = { name = "Recipe: Major Healing Potion", nameDE = "Rezept: Erheblicher Heiltrank", baseCost = 15000, vendorSell = 3750, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Evie Whirlbrew (Winterspring — Everlook) — Limited" },
    [13482] = { name = "Recipe: Transmute Air to Fire", nameDE = "Rezept: Transmutieren: Luft zu Feuer", baseCost = 15000, vendorSell = 3750, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Thorium Brotherhood / Argent Dawn Quartermasters" },
    [13483] = { name = "Recipe: Transmute Fire to Earth", nameDE = "Rezept: Transmutieren: Feuer zu Erde", baseCost = 15000, vendorSell = 3750, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Plugger Spazzring (Blackrock Depths)" },
    [13484] = { name = "Recipe: Transmute Earth to Water", nameDE = "Rezept: Transmutieren: Erde zu Wasser", baseCost = 15000, vendorSell = 3750, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Timbermaw Hold (Meilosh — Felwood)" },
    [13485] = { name = "Recipe: Transmute Water to Air", nameDE = "Rezept: Transmutieren: Wasser zu Luft", baseCost = 15000, vendorSell = 3750, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Magnus Frostwake (Western Plaguelands — Caer Darrow)" },
    [13940] = { name = "Recipe: Cooked Glossy Mightfish", nameDE = "Rezept: Gekochter glänzender Machtfisch", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Gikkix (Tanaris — Steamwheedle Port)" },
    [13941] = { name = "Recipe: Filet of Redgill", nameDE = "Rezept: Rotkiemenfilet", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Kelsey Yance (Booty Bay)" },
    [13942] = { name = "Recipe: Grilled Squid", nameDE = "Rezept: Gegrillter Kalmar", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Kelsey Yance (Booty Bay)" },
    [13943] = { name = "Recipe: Hot Smoked Bass", nameDE = "Rezept: Scharfgeräucherter Barsch", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Kelsey Yance (Booty Bay)" },
    [13945] = { name = "Recipe: Nightfin Soup", nameDE = "Rezept: Nachtflossensuppe", baseCost = 20000, vendorSell = 5000, maxStackSize = 1, depositUnit = 200, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Gikkix (Tanaris — Steamwheedle Port)" },
    [13946] = { name = "Recipe: Poached Sunscale Salmon", nameDE = "Rezept: Gedünsteter Sonnenschuppenlachs", baseCost = 20000, vendorSell = 5000, maxStackSize = 1, depositUnit = 200, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Gikkix (Tanaris — Steamwheedle Port)" },
    [14341] = { name = "Rune Thread", nameDE = "Runenfaden", baseCost = 5000, vendorSell = 1250, maxStackSize = 20, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Tailoring Vendors (Major Cities, Winterspring, Silithus)" },
    [14468] = { name = "Pattern: Runecloth Bag", nameDE = "Muster: Runenstofftasche", baseCost = 12000, vendorSell = 3000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Qia (Winterspring — Everlook) — Limited Respawn" },
    [14469] = { name = "Pattern: Runecloth Robe", nameDE = "Muster: Runenstoffrobe", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Malygen (Felwood) / Borya (Orgrimmar)" },
    [14481] = { name = "Pattern: Runecloth Gloves", nameDE = "Muster: Runenstoffhandschuhe", baseCost = 12000, vendorSell = 3000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Qia (Winterspring — Everlook) — Limited Respawn" },
    [14483] = { name = "Pattern: Felcloth Pants", nameDE = "Muster: Teufelsstoffhose", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Borya (Orgrimmar) / Alexandra Bolero (Stormwind) — Limited" },
    [14526] = { name = "Pattern: Mooncloth", nameDE = "Muster: Mondstoff", baseCost = 20000, vendorSell = 5000, maxStackSize = 1, depositUnit = 200, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Qia (Winterspring — Everlook)" },
    [14634] = { name = "Recipe: Frost Oil", nameDE = "Rezept: Frostöl", baseCost = 2500, vendorSell = 625, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Brokin (Alterac Mountains) — Limited Respawn" },
    [15734] = { name = "Pattern: Living Shoulders", nameDE = "Muster: Lebendige Schultern", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Jannos Lighthammer (Feralas) — Limited" },
    [15740] = { name = "Pattern: Frostsaber Boots", nameDE = "Muster: Frostsäblerstiefel", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Qia (Winterspring — Everlook) — Limited Respawn" },
    [15756] = { name = "Pattern: Runic Leather Headband", nameDE = "Muster: Runenverziertes Lederstirnband", baseCost = 18000, vendorSell = 4500, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Leonard Porter (Western Plaguelands — Chillwind)" },
    [16041] = { name = "Schematic: Thorium Grenade", nameDE = "Bauplan: Thoriumgranate", baseCost = 12000, vendorSell = 3000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Xizzer Fizzbolt (Winterspring — Everlook) — Limited" },
    [16042] = { name = "Schematic: Thorium Widget", nameDE = "Bauplan: Thoriumapparat", baseCost = 12000, vendorSell = 3000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Xizzer Fizzbolt (Winterspring — Everlook) — Limited" },
    [16046] = { name = "Schematic: Masterwork Target Dummy", nameDE = "Bauplan: Meisterliche Zielattrappe", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Xizzer Fizzbolt (Winterspring — Everlook) — Limited" },
    [16047] = { name = "Schematic: Thorium Tube", nameDE = "Bauplan: Thoriumröhre", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Xizzer Fizzbolt (Winterspring — Everlook) — Limited" },
    [16072] = { name = "Expert Cookbook", nameDE = "Expertenkochbuch", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 250, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Shandrina (Ashenvale) / Wulan (Desolace)" },
    [16083] = { name = "Expert Fishing - The Bass and You", nameDE = "Expertenangeln - Der Barsch und du", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 250, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Old Man Heming (Booty Bay — Stranglethorn Vale)" },
    [16084] = { name = "Expert First Aid - Under Wraps", nameDE = "Erste Hilfe für Experten - Der richtige Verband", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 250, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Deneb Walker (Arathi Highlands) / Balai Lok'Wein (Dustwallow)" },
    [16112] = { name = "Manual: Heavy Silk Bandage", nameDE = "Handbuch: Schwerer Seidenverband", baseCost = 2200, vendorSell = 550, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Deneb Walker (Arathi Highlands) / Balai Lok'Wein (Dustwallow)" },
    [16113] = { name = "Manual: Mageweave Bandage", nameDE = "Handbuch: Magiestoffverband", baseCost = 5000, vendorSell = 1250, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Deneb Walker (Arathi Highlands) / Balai Lok'Wein (Dustwallow)" },
    [16217] = { name = "Formula: Enchant Shield - Greater Stamina", nameDE = "Formel: Schild - Große Ausdauer", baseCost = 12000, vendorSell = 3000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Mythrin'dir (Darnassus) / Daniel Bartlett (Undercity) — Limited" },
    [16221] = { name = "Formula: Enchant Chest - Major Health", nameDE = "Formel: Brust - Erhebliche Gesundheit", baseCost = 16000, vendorSell = 4000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Qia (Winterspring — Everlook) — Limited Respawn" },
    [16224] = { name = "Formula: Enchant Cloak - Superior Defense", nameDE = "Formel: Umhang - Überragende Verteidigung", baseCost = 20000, vendorSell = 5000, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Lorelae Wintersong (Moonglade) — Limited Respawn" },
    [16243] = { name = "Formula: Runed Arcanite Rod", nameDE = "Formel: Runenverzierte Arkanitrute", baseCost = 22000, vendorSell = 5500, maxStackSize = 1, depositUnit = 200, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Lorelae Wintersong (Moonglade) — Limited Respawn" },
    [16583] = { name = "Demonic Figurine", nameDE = "Dämonenstatuette", baseCost = 5000, vendorSell = 1250, maxStackSize = 5, depositUnit = 150, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent & Demonology Vendors (All Major Cities)" },
    [16767] = { name = "Recipe: Undermine Clam Chowder", nameDE = "Rezept: Muschelsuppe à la Undermine", baseCost = 3000, vendorSell = 750, maxStackSize = 1, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Limited Recipe", vendors = "Jabbey (Tanaris — Steamwheedle Port)" },
    [17020] = { name = "Arcane Powder", nameDE = "Arkanes Pulver", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 50, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (All Major Cities — Horde & Alliance)" },
    [17021] = { name = "Wild Berries", nameDE = "Wilde Beeren", baseCost = 700, vendorSell = 175, maxStackSize = 20, depositUnit = 40, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Stormwind, Thunder Bluff)" },
    [17026] = { name = "Wild Thornroot", nameDE = "Wilddornwurz", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 50, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Moonglade, Thunder Bluff)" },
    [17028] = { name = "Holy Candle", nameDE = "Hochheilige Kerze", baseCost = 350, vendorSell = 87, maxStackSize = 20, depositUnit = 25, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (All Major Cities — Horde & Alliance)" },
    [17029] = { name = "Sacred Candle", nameDE = "Heilige Kerze", baseCost = 1000, vendorSell = 250, maxStackSize = 20, depositUnit = 50, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (All Major Cities — Horde & Alliance)" },
    [17030] = { name = "Ankh", nameDE = "Ankh", baseCost = 2000, vendorSell = 500, maxStackSize = 5, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Orgrimmar, Thunder Bluff, Undercity)" },
    [17031] = { name = "Rune of Teleportation", nameDE = "Rune der Teleportation / Teleportationsrune", baseCost = 100, vendorSell = 25, maxStackSize = 10, depositUnit = 50, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (All Major Cities — Horde & Alliance)" },
    [17032] = { name = "Rune of Portals", nameDE = "Rune der Portale / Portalrune", baseCost = 2000, vendorSell = 500, maxStackSize = 10, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (All Major Cities — Horde & Alliance)" },
    [17033] = { name = "Symbol of Divinity", nameDE = "Symbol der Offenbarung", baseCost = 2000, vendorSell = 500, maxStackSize = 5, depositUnit = 100, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Stormwind, Ironforge, Darnassus)" },
    [17034] = { name = "Maple Seed", nameDE = "Ahornsamenkorn", baseCost = 200, vendorSell = 50, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)" },
    [17035] = { name = "Stranglethorn Seed", nameDE = "Schlingendornsamenkorn", baseCost = 400, vendorSell = 100, maxStackSize = 20, depositUnit = 30, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)" },
    [17036] = { name = "Ashwood Seed", nameDE = "Eschenholzsamenkorn", baseCost = 800, vendorSell = 200, maxStackSize = 20, depositUnit = 45, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)" },
    [17037] = { name = "Hornbeam Seed", nameDE = "Hainbuchensamenkorn", baseCost = 1400, vendorSell = 350, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)" },
    [17038] = { name = "Ironwood Seed", nameDE = "Eisenholzsamenkorn", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 80, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)" },
    [17056] = { name = "Light Feather", nameDE = "Leichte Feder", baseCost = 50, vendorSell = 12, maxStackSize = 20, depositUnit = 15, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Material", vendors = "Outfitter & Reagent Vendors (Limited Respawn)" },
    [17057] = { name = "Shiny Fish Scales", nameDE = "Glänzende Fischschuppen", baseCost = 120, vendorSell = 30, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Fishing & Reagent Vendors (Booty Bay, Menethil, Ratchet)" },
    [17058] = { name = "Fish Oil", nameDE = "Fischöl", baseCost = 120, vendorSell = 30, maxStackSize = 20, depositUnit = 20, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Fishing & Reagent Vendors (Booty Bay, Menethil, Ratchet)" },
    [18256] = { name = "Imbued Vial", nameDE = "Verzauberte Phiole", baseCost = 2000, vendorSell = 500, maxStackSize = 20, depositUnit = 80, vendorBatchSize = 5, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Alchemy Vendors (Major Cities, Gadgetzan, Winterspring)" },
    [18567] = { name = "Elemental Flux", nameDE = "Elementarflux", baseCost = 15000, vendorSell = 3750, maxStackSize = 20, depositUnit = 300, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Crafting Supply", vendors = "Master Blacksmithing & Thorium Brotherhood Vendors" },
    [18649] = { name = "Schematic: Blue Firework", nameDE = "Bauplan: Blaues Feuerwerk", baseCost = 10000, vendorSell = 2500, maxStackSize = 1, depositUnit = 150, vendorBatchSize = 1, isLimited = true, verifiedLive = false, category = "Limited Recipe", vendors = "Daggle Churnspinner (Ratchet) / Gearcutter Cogspinner (IF) — Limited" },
    [21177] = { name = "Symbol of Kings", nameDE = "Symbol der Könige", baseCost = 1500, vendorSell = 375, maxStackSize = 20, depositUnit = 75, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Stormwind, Ironforge, Darnassus)" },
    [22147] = { name = "Flintweed Seed", nameDE = "Feuerkrautsamenkorn", baseCost = 2500, vendorSell = 625, maxStackSize = 20, depositUnit = 90, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Moonglade, Thunder Bluff)" },
    [22148] = { name = "Wild Spineleaf", nameDE = "Wilder Stachelblatt", baseCost = 1200, vendorSell = 300, maxStackSize = 20, depositUnit = 60, vendorBatchSize = 1, isLimited = false, verifiedLive = false, category = "Reagent", vendors = "Reagent Vendors (Darnassus, Moonglade, Thunder Bluff)" },
}

local REACTION_DISCOUNT_PCT = {
    [6] = 10, -- Honored
    [7] = 15, -- Revered
    [8] = 20, -- Exalted
}

function VendorData:SeedDefaults()
    -- StaticVendorDB stays in memory; ForeverAHProfitDB.vendorBuy stores live MERCHANT_SHOW deltas/overrides.
    if not ForeverAHProfitDB.vendorBuy then
        ForeverAHProfitDB.vendorBuy = {}
    end
end

function VendorData:GetMerchantDiscountPct()
    if not UnitReaction then
        return 0
    end
    local reaction = UnitReaction("npc", "player")
    return REACTION_DISCOUNT_PCT[reaction] or 0
end

function VendorData:GetVendorInfo(itemID)
    local live = ForeverAHProfitDB and ForeverAHProfitDB.vendorBuy and ForeverAHProfitDB.vendorBuy[itemID]
    local static = Addon.StaticVendorDB[itemID]
    if live then
        if static and not live.vendors then
            live.vendors = static.vendors
            live.category = live.category or static.category
            live.nameDE = live.nameDE or static.nameDE
            live.vendorBatchSize = live.vendorBatchSize or static.vendorBatchSize
        end
        return live
    end
    return static
end

-- Live Delta Learner: divides NPC batch prices by quantity & records live-verified timestamps
function VendorData:OnMerchantShow()
    if not GetMerchantNumItems or not GetMerchantItemInfo then
        return
    end

    local numItems = GetMerchantNumItems()
    if not numItems or numItems <= 0 then
        return
    end

    local observedDiscountPct = self:GetMerchantDiscountPct()
    local dbVendor = ForeverAHProfitDB.vendorBuy
    local dbItems = ForeverAHProfitDB.items
    local ahCutPct = ForeverAHProfitDB.config.ahCutPct or 5
    local learnedCount = 0
    local nowTs = time()

    for i = 1, numItems do
        local name, _, price, quantity, numAvailable, _, _, extendedCost = GetMerchantItemInfo(i)
        local link = GetMerchantItemLink and GetMerchantItemLink(i) or nil
        local itemID = Addon:GetItemIDFromLink(link)

        -- Guard against alternate currencies (honor, tokens, or item trade-ins via extendedCost)
        local altCostCount = 0
        if GetMerchantItemCostInfo then
            altCostCount = GetMerchantItemCostInfo(i) or 0
        end

        if itemID and price and price > 0 and not extendedCost and altCostCount == 0 then
            local batchQty = max(1, tonumber(quantity) or 1)
            local unitObservedPrice = max(1, floor((price / batchQty) + 0.5))
            local factor = 100 - observedDiscountPct
            local normalizedBase = (factor > 0)
                and floor((unitObservedPrice * 100 + floor(factor / 2)) / factor)
                or unitObservedPrice

            local itemStackCount, sellPrice
            local get = Addon.GetItemInfo
            if get then
                local _, _, _, _, _, _, _, stackMax, _, _, itemSell = get(link or itemID)
                itemStackCount = stackMax
                sellPrice = itemSell
            end
            if not itemStackCount then
                Addon.pendingItemInfo[itemID] = true
            end

            local static = Addon.StaticVendorDB[itemID]
            local existing = dbVendor[itemID]
            local isLimited = (numAvailable and numAvailable > 0) and true or (static and static.isLimited or false)
            local npcName = UnitName and UnitName("npc") or nil

            if not existing then
                dbVendor[itemID] = {
                    name = name or (static and static.name) or ("Item #" .. itemID),
                    nameDE = static and static.nameDE or nil,
                    baseCost = normalizedBase,
                    vendorSell = sellPrice or (static and static.vendorSell) or 0,
                    maxStackSize = itemStackCount or (static and static.maxStackSize) or 1,
                    depositUnit = (static and static.depositUnit) or max(15, floor((sellPrice or 0) * 0.15)),
                    vendorBatchSize = batchQty,
                    isLimited = isLimited,
                    category = (static and static.category) or "Merchant",
                    vendors = (static and static.vendors) or (npcName and (npcName .. " (Live Observed)") or "Live Merchant"),
                    verifiedLive = true,
                    lastVerifiedTimestamp = nowTs,
                }
                learnedCount = learnedCount + 1
            else
                existing.baseCost = normalizedBase
                existing.vendorBatchSize = batchQty
                existing.isLimited = existing.isLimited or isLimited
                existing.verifiedLive = true
                existing.lastVerifiedTimestamp = nowTs
                if sellPrice and sellPrice > 0 then
                    existing.vendorSell = sellPrice
                end
                if itemStackCount and itemStackCount > 0 then
                    existing.maxStackSize = itemStackCount
                end
            end

            -- Alert on profitable limited-supply or high-ROI vendor items
            local ahData = dbItems[itemID]
            local chatAlerts = (ForeverAHProfitDB.config and ForeverAHProfitDB.config.chatAlertsArbitrage ~= false)
            if chatAlerts and ahData and ahData.minBuyout and ahData.minBuyout > 0 then
                local cut = Addon.Calculator
                    and Addon.Calculator:RoundPctCopper(ahData.minBuyout, ahCutPct)
                    or floor((ahData.minBuyout * ahCutPct + 50) / 100)
                local netAfterCut = ahData.minBuyout - cut
                local spread = netAfterCut - unitObservedPrice
                if spread > 0 and (isLimited or spread >= floor(unitObservedPrice * 0.25)) then
                    local roi = unitObservedPrice > 0 and (spread / unitObservedPrice) * 100 or 0
                    local localizedName = (Addon.IsGerman and Addon:IsGerman() and static and static.nameDE) or name or ("Item #" .. itemID)
                    local tag = isLimited and Addon:L("ARB_TAG_LIMITED") or Addon:L("ARB_TAG_NPC")
                    Addon:Print(Addon:L(
                        "MSG_VENDOR_ARBITRAGE",
                        tag,
                        localizedName,
                        Addon:FormatCopper(unitObservedPrice),
                        Addon:FormatCopper(ahData.minBuyout),
                        Addon:FormatCopper(spread),
                        roi
                    ))
                end
            end
        end
    end

    if learnedCount > 0 and Addon.TooltipAndUI and Addon.TooltipAndUI.InvalidateCache then
        Addon.TooltipAndUI:InvalidateCache()
    end
end
