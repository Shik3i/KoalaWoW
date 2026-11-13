/**
 * Reproducible generator for the WoW: Forever EN/DE NPC Vendor Database.
 * Outputs:
 *   1. web/js/vendorDatabase.js (ESModule + EN/DE search helpers)
 *   2. addon/ForeverAHProfit/VendorData.lua (Pre-built StaticVendorDB + Live Delta MERCHANT_SHOW learner)
 *
 * Usage: node scripts/build-vendor-db.mjs
 */

import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT_DIR = path.resolve(__dirname, '..');

// Tuple helper:
// [itemID, nameEN, nameDE, baseCost, vendorSell, maxStackSize, depositUnitCost, isLimited, category, vendors]
const RAW_VENDOR_ITEMS = [
  // ======================== REAGENTS (30) ========================
  [17031, 'Rune of Teleportation', 'Rune der Teleportation / Teleportationsrune', 100, 25, 10, 50, false, 'Reagent', 'Reagent Vendors (All Major Cities — Horde & Alliance)'],
  [17032, 'Rune of Portals', 'Rune der Portale / Portalrune', 2000, 500, 10, 100, false, 'Reagent', 'Reagent Vendors (All Major Cities — Horde & Alliance)'],
  [17020, 'Arcane Powder', 'Arkanes Pulver', 1000, 250, 20, 50, false, 'Reagent', 'Reagent Vendors (All Major Cities — Horde & Alliance)'],
  [17030, 'Ankh', 'Ankh', 2000, 500, 5, 100, false, 'Reagent', 'Reagent Vendors (Orgrimmar, Thunder Bluff, Undercity)'],
  [17029, 'Sacred Candle', 'Heilige Kerze', 1000, 250, 20, 50, false, 'Reagent', 'Reagent Vendors (All Major Cities — Horde & Alliance)'],
  [17028, 'Holy Candle', 'Hochheilige Kerze', 350, 87, 20, 25, false, 'Reagent', 'Reagent Vendors (All Major Cities — Horde & Alliance)'],
  [17021, 'Wild Berries', 'Wilde Beeren', 700, 175, 20, 40, false, 'Reagent', 'Reagent Vendors (Darnassus, Stormwind, Thunder Bluff)'],
  [17026, 'Wild Thornroot', 'Wilddornwurz', 1000, 250, 20, 50, false, 'Reagent', 'Reagent Vendors (Darnassus, Moonglade, Thunder Bluff)'],
  [22148, 'Wild Spineleaf', 'Wilder Stachelblatt', 1200, 300, 20, 60, false, 'Reagent', 'Reagent Vendors (Darnassus, Moonglade, Thunder Bluff)'],
  [21177, 'Symbol of Kings', 'Symbol der Könige', 1500, 375, 20, 75, false, 'Reagent', 'Reagent Vendors (Stormwind, Ironforge, Darnassus)'],
  [17033, 'Symbol of Divinity', 'Symbol der Offenbarung', 2000, 500, 5, 100, false, 'Reagent', 'Reagent Vendors (Stormwind, Ironforge, Darnassus)'],
  [17034, 'Maple Seed', 'Ahornsamenkorn', 200, 50, 20, 20, false, 'Reagent', 'Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)'],
  [17035, 'Stranglethorn Seed', 'Schlingendornsamenkorn', 400, 100, 20, 30, false, 'Reagent', 'Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)'],
  [17036, 'Ashwood Seed', 'Eschenholzsamenkorn', 800, 200, 20, 45, false, 'Reagent', 'Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)'],
  [17037, 'Hornbeam Seed', 'Hainbuchensamenkorn', 1400, 350, 20, 60, false, 'Reagent', 'Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)'],
  [17038, 'Ironwood Seed', 'Eisenholzsamenkorn', 2000, 500, 20, 80, false, 'Reagent', 'Reagent Vendors (Darnassus, Thunder Bluff, Moonglade)'],
  [22147, 'Flintweed Seed', 'Feuerkrautsamenkorn', 2500, 625, 20, 90, false, 'Reagent', 'Reagent Vendors (Darnassus, Moonglade, Thunder Bluff)'],
  [5565, 'Infernal Stone', 'Höllenstein', 5000, 1250, 5, 150, false, 'Reagent', 'Reagent & Demonology Vendors (All Major Cities)'],
  [16583, 'Demonic Figurine', 'Dämonenstatuette', 5000, 1250, 5, 150, false, 'Reagent', 'Reagent & Demonology Vendors (All Major Cities)'],
  [5140, 'Flash Powder', 'Blitzstrahlpulver', 200, 50, 20, 20, false, 'Reagent', 'Rogue & Poison Vendors (All Major Cities)'],
  [5530, 'Blinding Powder', 'Blendungspulver', 400, 100, 20, 30, false, 'Reagent', 'Rogue & Poison Vendors (All Major Cities)'],
  [2928, 'Dust of Decay', 'Staub des Verfalls', 150, 37, 20, 15, false, 'Reagent', 'Poison Supplies Vendors (All Major Cities)'],
  [8924, 'Dust of Deterioration', 'Staub der Verschlechterung', 500, 125, 20, 30, false, 'Reagent', 'Poison Supplies Vendors (All Major Cities)'],
  [5173, 'Deathweed', 'Todeswurz', 100, 25, 20, 15, false, 'Reagent', 'Poison Supplies Vendors (All Major Cities)'],
  [8923, 'Essence of Pain', 'Essenz des Schmerzes', 400, 100, 20, 25, false, 'Reagent', 'Poison Supplies Vendors (All Major Cities)'],
  [8925, 'Crystal Vial', 'Kristallphiole', 500, 125, 20, 50, false, 'Crafting Supply', 'Alchemy & Trade Supply Vendors (All Major Cities)'],
  [2930, 'Essence of Agony', 'Essenz der Pein', 1000, 250, 20, 50, false, 'Reagent', 'Poison Supplies Vendors (All Major Cities)'],
  [5141, 'Lethargy Root', 'Lethargiewurz', 250, 62, 20, 20, false, 'Reagent', 'Poison Supplies Vendors (All Major Cities)'],
  [17056, 'Light Feather', 'Leichte Feder', 50, 12, 20, 15, true, 'Limited Material', 'Outfitter & Reagent Vendors (Limited Respawn)'],
  [17057, 'Shiny Fish Scales', 'Glänzende Fischschuppen', 120, 30, 20, 20, false, 'Reagent', 'Fishing & Reagent Vendors (Booty Bay, Menethil, Ratchet)'],
  [17058, 'Fish Oil', 'Fischöl', 120, 30, 20, 20, false, 'Reagent', 'Fishing & Reagent Vendors (Booty Bay, Menethil, Ratchet)'],

  // ======================== CRAFTING SUPPLIES (36) ========================
  [3371, 'Empty Vial', 'Leere Phiole', 5, 1, 20, 5, false, 'Crafting Supply', 'Alchemy & Trade Supply Vendors (All Major Cities)'],
  [3372, 'Leaded Vial', 'Verbleite Phiole', 40, 10, 20, 15, false, 'Crafting Supply', 'Alchemy & Trade Supply Vendors (All Major Cities)'],
  [18256, 'Imbued Vial', 'Verzauberte Phiole', 2000, 500, 20, 80, false, 'Crafting Supply', 'Alchemy Vendors (Major Cities, Gadgetzan, Winterspring)'],
  [2320, 'Coarse Thread', 'Grober Faden', 10, 2, 20, 5, false, 'Crafting Supply', 'Tailoring & Leatherworking Vendors (All Cities)'],
  [2321, 'Fine Thread', 'Feiner Faden', 100, 25, 20, 15, false, 'Crafting Supply', 'Tailoring & Leatherworking Vendors (All Cities)'],
  [4291, 'Silken Thread', 'Seidenfaden', 500, 125, 20, 30, false, 'Crafting Supply', 'Tailoring & Leatherworking Vendors (All Cities)'],
  [8343, 'Heavy Silken Thread', 'Schwerer Seidenfaden', 2000, 500, 20, 75, false, 'Crafting Supply', 'Tailoring & Leatherworking Vendors (All Cities)'],
  [14341, 'Rune Thread', 'Runenfaden', 5000, 1250, 20, 150, false, 'Crafting Supply', 'Tailoring Vendors (Major Cities, Winterspring, Silithus)'],
  [2324, 'Bleach', 'Bleiche', 25, 6, 20, 10, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [2604, 'Red Dye', 'Roter Farbstoff', 50, 12, 20, 10, false, 'Crafting Supply', 'Tailoring & Trade Supply Vendors (All Cities)'],
  [6260, 'Blue Dye', 'Blauer Farbstoff', 50, 12, 20, 10, false, 'Crafting Supply', 'Tailoring & Trade Supply Vendors (All Cities)'],
  [4340, 'Gray Dye', 'Grauer Farbstoff', 350, 87, 20, 20, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [2605, 'Green Dye', 'Grüner Farbstoff', 100, 25, 20, 15, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [4342, 'Purple Dye', 'Purpurfarbstoff', 2500, 625, 20, 80, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [6261, 'Orange Dye', 'Oranger Farbstoff', 1000, 250, 20, 40, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [4341, 'Yellow Dye', 'Gelber Farbstoff', 500, 125, 20, 25, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [10290, 'Pink Dye', 'Rosa Farbstoff', 2500, 625, 20, 80, false, 'Crafting Supply', 'Tailoring Vendors (Darnassus, Ironforge, Undercity)'],
  [2325, 'Black Dye', 'Schwarzer Farbstoff', 1000, 250, 20, 40, false, 'Crafting Supply', 'Tailoring Vendors (All Major Cities)'],
  [2880, 'Weak Flux', 'Schwacher Flux', 100, 25, 20, 15, false, 'Crafting Supply', 'Blacksmithing Vendors (All Major Cities & Towns)'],
  [3466, 'Strong Flux', 'Starker Flux', 2000, 500, 20, 75, false, 'Crafting Supply', 'Blacksmithing Vendors (All Major Cities)'],
  [18567, 'Elemental Flux', 'Elementarflux', 15000, 3750, 20, 300, false, 'Crafting Supply', 'Master Blacksmithing & Thorium Brotherhood Vendors'],
  [2678, 'Mild Spices', 'Milde Gewürze', 10, 2, 20, 5, false, 'Crafting Supply', 'Cooking & Trade Supply Vendors (All Cities)'],
  [2692, 'Hot Spices', 'Scharfe Gewürze', 40, 10, 20, 10, false, 'Crafting Supply', 'Cooking & Trade Supply Vendors (All Cities)'],
  [3713, 'Soothing Spices', 'Lindernde Gewürze', 160, 40, 20, 20, false, 'Crafting Supply', 'Cooking Vendors (Stormwind, Orgrimmar, Booty Bay)'],
  [4289, 'Salt', 'Salz', 50, 12, 20, 10, false, 'Crafting Supply', 'Leatherworking & Trade Supply Vendors (All Cities)'],
  [3857, 'Coal', 'Kohle', 500, 125, 20, 25, false, 'Crafting Supply', 'Blacksmithing & Mining Vendors (All Cities)'],
  [4470, 'Simple Wood', 'Einfaches Holz', 38, 9, 20, 10, false, 'Crafting Supply', 'Trade Supply Vendors (All Major Cities)'],
  [11291, 'Star Wood', 'Sternenholz', 4500, 1125, 20, 125, false, 'Crafting Supply', 'Enchanting Vendors (Major Cities, Moonglade)'],
  [4400, 'Heavy Stock', 'Schwerer Kolben', 2000, 500, 20, 75, false, 'Crafting Supply', 'Engineering Vendors (Ironforge, Orgrimmar, Gadgetzan)'],
  [4399, 'Wooden Stock', 'Holzkolben', 200, 50, 20, 20, false, 'Crafting Supply', 'Engineering Vendors (All Major Cities)'],
  [10648, 'Blank Parchment', 'Leeres Pergament', 125, 31, 20, 15, false, 'Crafting Supply', 'Engineering & Trade Supply Vendors (All Cities)'],
  [10647, "Engineer's Ink", 'Ingenieurstinte', 2000, 500, 20, 75, false, 'Crafting Supply', 'Engineering Vendors (Ironforge, Orgrimmar, Booty Bay)'],
  [6217, 'Copper Rod', 'Kupferrute', 124, 31, 1, 100, false, 'Crafting Supply', 'Enchanting Vendors (All Major Cities)'],
  [4371, 'Bronze Tube', 'Bronzeröhre', 800, 200, 10, 50, true, 'Limited Material', 'Engineering Vendors (Limited Respawn — Ironforge / Orgrimmar)'],
  [4361, 'Copper Tube', 'Kupferröhre', 150, 37, 10, 25, true, 'Limited Material', 'Engineering Vendors (Limited Respawn — Ironforge / Orgrimmar)'],
  [4382, 'Bronze Framework', 'Bronzegerüst', 2400, 600, 10, 80, true, 'Limited Material', 'Engineering Vendors (Limited Respawn — Gadgetzan / Booty Bay)'],

  // ======================== LIMITED RECIPES (54) ========================
  [5637, 'Recipe: Free Action Potion', 'Rezept: Trank der freien Aktion', 1800, 450, 1, 100, true, 'Limited Recipe', 'Hula (Wetlands) / Khorgan (Durotar) / Limited Vendor'],
  [5642, 'Recipe: Free Action Potion (Vendor)', 'Rezept: Trank der freien Aktion (Händler)', 1800, 450, 1, 100, true, 'Limited Recipe', 'Soolie Berryfizz (Ironforge) / Algernon (Undercity) — Limited'],
  [14634, 'Recipe: Frost Oil', 'Rezept: Frostöl', 2500, 625, 1, 100, true, 'Limited Recipe', 'Brokin (Alterac Mountains) — Limited Respawn'],
  [6056, 'Recipe: Shadow Oil', 'Rezept: Schattenöl', 2500, 625, 1, 100, true, 'Limited Recipe', 'Montarr (Thousand Needles) / Bliztik (Duskwood) — Limited'],
  [6053, 'Recipe: Holy Protection Potion', 'Rezept: Heiligschutztrank', 1000, 250, 1, 100, true, 'Limited Recipe', 'Dalria (Ashenvale) / Hula (Wetlands) — Limited'],
  [6054, 'Recipe: Shadow Protection Potion', 'Rezept: Schattenschutztrank', 1300, 325, 1, 100, true, 'Limited Recipe', 'Chrislon (Hillsbrad) / Christoph Jeffcoat (Hillsbrad) — Limited'],
  [6055, 'Recipe: Fire Protection Potion', 'Rezept: Feuerschutztrank', 1500, 375, 1, 100, true, 'Limited Recipe', 'Nandar Branson (Hillsbrad) / Jeeda (Stonetalon) — Limited'],
  [6057, 'Recipe: Nature Protection Potion', 'Rezept: Naturschutztrank', 2000, 500, 1, 100, true, 'Limited Recipe', 'Bronk (Feralas) / Logannas (Feralas) — Limited'],
  [13480, 'Recipe: Major Healing Potion', 'Rezept: Erheblicher Heiltrank', 15000, 3750, 1, 150, true, 'Limited Recipe', 'Evie Whirlbrew (Winterspring — Everlook) — Limited'],
  [13478, 'Recipe: Elixir of Superior Defense', 'Rezept: Elixier der überlegenen Verteidigung', 13000, 3250, 1, 150, true, 'Limited Recipe', 'Kor\'geld (Orgrimmar) / Ulthir (Darnassus) — Limited'],
  [13479, 'Recipe: Gift of Arthas', 'Rezept: Arthas\' Gabe', 10000, 2500, 1, 150, true, 'Limited Recipe', 'Algernon (Undercity) / Maria Lumere (Stormwind) — Limited'],
  [13482, 'Recipe: Transmute Air to Fire', 'Rezept: Transmutieren: Luft zu Feuer', 15000, 3750, 1, 150, true, 'Limited Recipe', 'Thorium Brotherhood / Argent Dawn Quartermasters'],
  [13483, 'Recipe: Transmute Fire to Earth', 'Rezept: Transmutieren: Feuer zu Erde', 15000, 3750, 1, 150, true, 'Limited Recipe', 'Plugger Spazzring (Blackrock Depths)'],
  [13484, 'Recipe: Transmute Earth to Water', 'Rezept: Transmutieren: Erde zu Wasser', 15000, 3750, 1, 150, true, 'Limited Recipe', 'Timbermaw Hold (Meilosh — Felwood)'],
  [13485, 'Recipe: Transmute Water to Air', 'Rezept: Transmutieren: Wasser zu Luft', 15000, 3750, 1, 150, true, 'Limited Recipe', 'Magnus Frostwake (Western Plaguelands — Caer Darrow)'],
  [12958, 'Recipe: Transmute Arcanite', 'Rezept: Arkanit transmutieren', 50000, 12500, 1, 300, true, 'Limited Recipe', 'Alchemist Pestlezugg (Gadgetzan — Tanaris)'],
  [9301, 'Recipe: Elixir of Shadow Power', 'Rezept: Elixier der Schattenmacht', 10000, 2500, 1, 150, true, 'Limited Recipe', 'Maria Lumere (Stormwind) / Algernon (Undercity) — Limited'],
  [9300, 'Recipe: Elixir of Demonslaying', 'Rezept: Elixier des Dämonentötens', 10000, 2500, 1, 150, true, 'Limited Recipe', 'Rartar (Swamp of Sorrows) / Nina Lightbrew (Blasted Lands) — Limited'],
  [9302, 'Recipe: Ghost Dye', 'Rezept: Geisterfarbstoff', 9000, 2250, 1, 150, true, 'Limited Recipe', 'Bronk (Feralas) / Logannas (Feralas) — Limited'],
  [9303, "Recipe: Philosopher's Stone", 'Rezept: Stein der Weisen', 8000, 2000, 1, 150, true, 'Limited Recipe', 'Alchemist Pestlezugg (Gadgetzan — Tanaris)'],
  [5640, 'Recipe: Rage Potion', 'Rezept: Wuttrank', 100, 25, 1, 100, true, 'Limited Recipe', 'Xandar Goodbeard (Loch Modan) / Hagrus (Orgrimmar) — Limited'],
  [5643, 'Recipe: Great Rage Potion', 'Rezept: Großer Wuttrank', 2000, 500, 1, 100, true, 'Limited Recipe', 'Hagrus (Orgrimmar) / Defias Profiteer (Westfall) — Limited'],
  [6375, 'Formula: Enchant Bracer - Lesser Spirit', 'Formel: Armschiene - Geringe Willenskraft', 1000, 250, 1, 100, true, 'Limited Recipe', 'Kulwia (Stonetalon) / Dalria (Ashenvale) — Limited'],
  [6349, 'Formula: Enchant 2H Weapon - Lesser Intellect', 'Formel: Zweihandwaffe - Geringe Intelligenz', 500, 125, 1, 100, true, 'Limited Recipe', 'Leo Sarn (Silverpine) / Jessara Cordell (Stormwind) — Limited'],
  [11101, 'Formula: Enchant Bracer - Lesser Strength', 'Formel: Armschiene - Geringe Stärke', 2500, 625, 1, 100, true, 'Limited Recipe', 'Lilly (Silverpine) / Dalria (Ashenvale) — Limited'],
  [11207, 'Formula: Enchant Weapon - Fiery Weapon', 'Formel: Waffe - Feurige Waffe', 12000, 3000, 1, 150, true, 'Limited Recipe', 'Blackrock Depths (Pyromancer Loregrain — Drop/Vendor Alt)'],
  [16217, 'Formula: Enchant Shield - Greater Stamina', 'Formel: Schild - Große Ausdauer', 12000, 3000, 1, 150, true, 'Limited Recipe', 'Mythrin\'dir (Darnassus) / Daniel Bartlett (Undercity) — Limited'],
  [16221, 'Formula: Enchant Chest - Major Health', 'Formel: Brust - Erhebliche Gesundheit', 16000, 4000, 1, 150, true, 'Limited Recipe', 'Qia (Winterspring — Everlook) — Limited Respawn'],
  [16224, 'Formula: Enchant Cloak - Superior Defense', 'Formel: Umhang - Überragende Verteidigung', 20000, 5000, 1, 150, true, 'Limited Recipe', 'Lorelae Wintersong (Moonglade) — Limited Respawn'],
  [16243, 'Formula: Runed Arcanite Rod', 'Formel: Runenverzierte Arkanitrute', 22000, 5500, 1, 200, true, 'Limited Recipe', 'Lorelae Wintersong (Moonglade) — Limited Respawn'],
  [16072, 'Expert Cookbook', 'Expertenkochbuch', 10000, 2500, 1, 250, false, 'Limited Recipe', 'Shandrina (Ashenvale) / Wulan (Desolace)'],
  [16084, 'Expert First Aid - Under Wraps', 'Erste Hilfe für Experten - Der richtige Verband', 10000, 2500, 1, 250, false, 'Limited Recipe', 'Deneb Walker (Arathi Highlands) / Balai Lok\'Wein (Dustwallow)'],
  [16083, 'Expert Fishing - The Bass and You', 'Expertenangeln - Der Barsch und du', 10000, 2500, 1, 250, false, 'Limited Recipe', 'Old Man Heming (Booty Bay — Stranglethorn Vale)'],
  [16112, 'Manual: Heavy Silk Bandage', 'Handbuch: Schwerer Seidenverband', 2200, 550, 1, 100, false, 'Limited Recipe', 'Deneb Walker (Arathi Highlands) / Balai Lok\'Wein (Dustwallow)'],
  [16113, 'Manual: Mageweave Bandage', 'Handbuch: Magiestoffverband', 5000, 1250, 1, 150, false, 'Limited Recipe', 'Deneb Walker (Arathi Highlands) / Balai Lok\'Wein (Dustwallow)'],
  [14468, 'Pattern: Runecloth Bag', 'Muster: Runenstofftasche', 12000, 3000, 1, 150, true, 'Limited Recipe', 'Qia (Winterspring — Everlook) — Limited Respawn'],
  [14481, 'Pattern: Runecloth Gloves', 'Muster: Runenstoffhandschuhe', 12000, 3000, 1, 150, true, 'Limited Recipe', 'Qia (Winterspring — Everlook) — Limited Respawn'],
  [14469, 'Pattern: Runecloth Robe', 'Muster: Runenstoffrobe', 10000, 2500, 1, 150, false, 'Limited Recipe', 'Malygen (Felwood) / Borya (Orgrimmar)'],
  [14526, 'Pattern: Mooncloth', 'Muster: Mondstoff', 20000, 5000, 1, 200, false, 'Limited Recipe', 'Qia (Winterspring — Everlook)'],
  [14483, 'Pattern: Felcloth Pants', 'Muster: Teufelsstoffhose', 16000, 4000, 1, 150, true, 'Limited Recipe', 'Borya (Orgrimmar) / Alexandra Bolero (Stormwind) — Limited'],
  [15740, 'Pattern: Frostsaber Boots', 'Muster: Frostsäblerstiefel', 16000, 4000, 1, 150, true, 'Limited Recipe', 'Qia (Winterspring — Everlook) — Limited Respawn'],
  [15734, 'Pattern: Living Shoulders', 'Muster: Lebendige Schultern', 16000, 4000, 1, 150, true, 'Limited Recipe', 'Jannos Lighthammer (Feralas) — Limited'],
  [15756, 'Pattern: Runic Leather Headband', 'Muster: Runenverziertes Lederstirnband', 18000, 4500, 1, 150, true, 'Limited Recipe', 'Leonard Porter (Western Plaguelands — Chillwind)'],
  [10858, 'Plans: Solid Iron Maul', 'Pläne: Massiver Eisenschlägel', 3000, 750, 1, 120, true, 'Limited Recipe', 'Muuran (Desolace) / Hahrana Ironhide (Feralas) — Limited'],
  [12162, 'Plans: Hardened Iron Shortsword', 'Pläne: Gehärtetes Eisenkurzschwert', 3000, 750, 1, 120, true, 'Limited Recipe', 'Jutak (Booty Bay) — Limited Respawn'],
  [12163, 'Plans: Moonsteel Broadsword', 'Pläne: Mondstahlbreitschwert', 4400, 1100, 1, 150, true, 'Limited Recipe', 'Zarena Cromwind (Booty Bay) — Limited Respawn'],
  [12164, 'Plans: Massive Iron Axe', 'Pläne: Massive Eisenaxt', 4400, 1100, 1, 150, true, 'Limited Recipe', 'Jaquilina Dramet (Stranglethorn) — Limited Respawn'],
  [16041, 'Schematic: Thorium Grenade', 'Bauplan: Thoriumgranate', 12000, 3000, 1, 150, true, 'Limited Recipe', 'Xizzer Fizzbolt (Winterspring — Everlook) — Limited'],
  [16042, 'Schematic: Thorium Widget', 'Bauplan: Thoriumapparat', 12000, 3000, 1, 150, true, 'Limited Recipe', 'Xizzer Fizzbolt (Winterspring — Everlook) — Limited'],
  [16046, 'Schematic: Masterwork Target Dummy', 'Bauplan: Meisterliche Zielattrappe', 16000, 4000, 1, 150, true, 'Limited Recipe', 'Xizzer Fizzbolt (Winterspring — Everlook) — Limited'],
  [16047, 'Schematic: Thorium Tube', 'Bauplan: Thoriumröhre', 16000, 4000, 1, 150, true, 'Limited Recipe', 'Xizzer Fizzbolt (Winterspring — Everlook) — Limited'],
  [18649, 'Schematic: Blue Firework', 'Bauplan: Blaues Feuerwerk', 10000, 2500, 1, 150, true, 'Limited Recipe', 'Daggle Churnspinner (Ratchet) / Gearcutter Cogspinner (IF) — Limited'],
  [16767, 'Recipe: Undermine Clam Chowder', 'Rezept: Muschelsuppe à la Undermine', 3000, 750, 1, 100, false, 'Limited Recipe', 'Jabbey (Tanaris — Steamwheedle Port)'],
  [13940, 'Recipe: Cooked Glossy Mightfish', 'Rezept: Gekochter glänzender Machtfisch', 16000, 4000, 1, 150, false, 'Limited Recipe', 'Gikkix (Tanaris — Steamwheedle Port)'],
  [13941, 'Recipe: Filet of Redgill', 'Rezept: Rotkiemenfilet', 16000, 4000, 1, 150, false, 'Limited Recipe', 'Kelsey Yance (Booty Bay)'],
  [13942, 'Recipe: Grilled Squid', 'Rezept: Gegrillter Kalmar', 16000, 4000, 1, 150, false, 'Limited Recipe', 'Kelsey Yance (Booty Bay)'],
  [13943, 'Recipe: Hot Smoked Bass', 'Rezept: Scharfgeräucherter Barsch', 16000, 4000, 1, 150, false, 'Limited Recipe', 'Kelsey Yance (Booty Bay)'],
  [13945, 'Recipe: Nightfin Soup', 'Rezept: Nachtflossensuppe', 20000, 5000, 1, 200, false, 'Limited Recipe', 'Gikkix (Tanaris — Steamwheedle Port)'],
  [13946, 'Recipe: Poached Sunscale Salmon', 'Rezept: Gedünsteter Sonnenschuppenlachs', 20000, 5000, 1, 200, false, 'Limited Recipe', 'Gikkix (Tanaris — Steamwheedle Port)'],
  [12229, 'Recipe: Hot Wolf Ribs', 'Rezept: Scharfe Wolfrippchen', 2200, 550, 1, 100, false, 'Limited Recipe', 'Drakk Stonehand (The Hinterlands) / Ogg\'marr (Dustwallow)'],
  [12233, 'Recipe: Mystery Stew', 'Rezept: Eigenartiger Eintopf', 3000, 750, 1, 100, false, 'Limited Recipe', 'Super-Seller 680 (Desolace) / Keena (Arathi)'],
  [12240, 'Recipe: Heavy Kodo Stew', 'Rezept: Schwerer Kodoeintopf', 7000, 1750, 1, 150, false, 'Limited Recipe', 'Sheendra Tallgrass (Feralas) / Nerrist (Stranglethorn)'],
  [7678, 'Recipe: Thistle Tea', 'Rezept: Disteltee', 200, 50, 1, 100, true, 'Limited Recipe', 'Smudge Thunderwood (Alterac — Ravenholdt) — Limited'],

  // ======================== LIMITED MATERIALS (22) ========================
  [2447, 'Peacebloom', 'Friedensblume', 25, 6, 20, 15, true, 'Limited Material', 'Herbalism & Alchemy Vendors (Starting Zones — Limited)'],
  [765, 'Silverleaf', 'Silberblatt', 25, 6, 20, 15, true, 'Limited Material', 'Herbalism & Alchemy Vendors (Starting Zones — Limited)'],
  [2449, 'Earthroot', 'Erdwurzel', 50, 12, 20, 20, true, 'Limited Material', 'Algernon (Undercity) / Soolie Berryfizz (IF) — Limited'],
  [785, 'Mageroyal', 'Maguskönigskraut', 80, 20, 20, 20, true, 'Limited Material', 'Dalria (Ashenvale) / Hula (Wetlands) — Limited'],
  [2450, 'Briarthorn', 'Wilddornrose', 100, 25, 20, 25, true, 'Limited Material', 'Alchemy Vendors (Duskwood, Barrens, Hillsbrad — Limited)'],
  [3820, 'Stranglekelp', 'Würgetang', 400, 100, 20, 40, true, 'Limited Material', 'Booty Bay / Ratchet / Menethil Alchemy Vendors — Limited'],
  [2453, 'Bruiseweed', 'Beulengras', 120, 30, 20, 25, true, 'Limited Material', 'Hillsbrad / Stonetalon Alchemy Vendors — Limited'],
  [3355, 'Wild Steelbloom', 'Wildstahlblume', 300, 75, 20, 35, true, 'Limited Material', 'Stranglethorn / Arathi Alchemy Vendors — Limited'],
  [3356, 'Kingsblood', 'Königsblut', 400, 100, 20, 40, true, 'Limited Material', 'Desolace / Swamp of Sorrows Vendors — Limited'],
  [3357, 'Liferoot', 'Lebenswurz', 450, 112, 20, 45, true, 'Limited Material', 'Dustwallow / Feralas Vendors — Limited'],
  [3818, 'Fadeleaf', 'Blassblatt', 700, 175, 20, 60, true, 'Limited Material', 'Blasted Lands / Tanaris Vendors — Limited'],
  [3821, 'Goldthorn', 'Golddorn', 700, 175, 20, 60, true, 'Limited Material', 'Hinterlands / Badlands Vendors — Limited'],
  [3358, "Khadgar's Whisker", 'Khadgars Schnurrbart', 800, 200, 20, 65, true, 'Limited Material', 'Feralas / Azshara Vendors — Limited'],
  [8831, 'Purple Lotus', 'Lila Lotus', 1200, 300, 20, 80, true, 'Limited Material', 'Evie Whirlbrew (Everlook) / Azshara Vendors — Limited'],
  [8836, "Arthas' Tears", 'Arthas\' Tränen', 1400, 350, 20, 85, true, 'Limited Material', 'Western Plaguelands / Felwood Vendors — Limited'],
  [8838, 'Sungrass', 'Sonnengras', 1500, 375, 20, 85, true, 'Limited Material', 'Un\'Goro / Felwood / Azshara Vendors — Limited'],
  [8839, 'Blindweed', 'Blindkraut', 1600, 400, 20, 90, true, 'Limited Material', 'Swamp of Sorrows / Un\'Goro Vendors — Limited'],
  [8845, 'Ghost Mushroom', 'Geisterpilz', 2000, 500, 20, 100, true, 'Limited Material', 'Hinterlands / Felwood Vendors — Limited'],
  [8846, 'Gromsblood', 'Gromsblut', 2400, 600, 20, 110, true, 'Limited Material', 'Blasted Lands / Felwood Vendors — Limited'],
  [4389, 'Gyrochronatom', 'Gyrochronatom', 300, 75, 20, 40, true, 'Limited Material', 'Engineering Vendors (Ironforge, Orgrimmar, Booty Bay) — Limited'],
  [4404, 'Silver Contact', 'Silberkontakt', 100, 25, 20, 20, true, 'Limited Material', 'Engineering Vendors (All Major Cities — Limited)'],
  [4375, 'Whirring Bronze Gizmo', 'Surrendes bronzenes Dingsda', 400, 100, 20, 40, true, 'Limited Material', 'Engineering Vendors (Gadgetzan, Booty Bay — Limited)'],

  // ======================== CONSUMABLES (23) ========================
  [159, 'Refreshing Spring Water', 'Erfrischendes Quellwasser', 5, 1, 20, 5, false, 'Consumable', 'Innkeepers & Drink Vendors (All Zones)'],
  [1179, 'Ice Cold Milk', 'Eiskalte Milch', 125, 31, 20, 15, false, 'Consumable', 'Innkeepers & Drink Vendors (All Major Cities)'],
  [1205, 'Melon Juice', 'Melonensaft', 500, 125, 20, 25, false, 'Consumable', 'Innkeepers & Drink Vendors (Lv 25+ Zones)'],
  [1708, 'Sweet Nectar', 'Süßer Nektar', 1000, 250, 20, 40, false, 'Consumable', 'Innkeepers & Drink Vendors (Lv 35+ Zones)'],
  [1645, 'Moonberry Juice', 'Mondbeerensaft', 2000, 500, 20, 60, false, 'Consumable', 'Innkeepers & Drink Vendors (Lv 45+ Zones)'],
  [8766, 'Morning Glory Dew', 'Morgentau', 2400, 600, 20, 75, false, 'Consumable', 'Innkeepers & Drink Vendors (Everlook, Gadgetzan, Silithus)'],
  [4536, 'Shiny Red Apple', 'Glänzender roter Apfel', 5, 1, 20, 5, false, 'Consumable', 'Food Vendors (All Starting Zones)'],
  [4544, 'Mulgore Spice Bread', 'Gewürzbrot aus Mulgore', 500, 125, 20, 25, false, 'Consumable', 'Thunder Bluff / Horde Innkeepers'],
  [3927, 'Fine Aged Cheddar', 'Feiner alter Cheddar', 500, 125, 20, 25, false, 'Consumable', 'Cheese & Innkeeper Vendors (Stormwind, Booty Bay)'],
  [8932, 'Alterac Swiss', 'Alterac-Schweizer', 2000, 500, 20, 60, false, 'Consumable', 'Cheese & Innkeeper Vendors (Southshore, Stormwind, Gadgetzan)'],
  [4601, 'Soft Banana Bread', 'Weiches Bananenbrot', 500, 125, 20, 25, false, 'Consumable', 'Booty Bay / Ratchet Food Vendors'],
  [8950, 'Homemade Cherry Pie', 'Hausgemachter Kirschkuchen', 2000, 500, 20, 60, false, 'Consumable', 'Innkeepers & Bakers (Lv 45+ Towns)'],
  [8952, 'Roasted Quail', 'Gebratene Wachtel', 2000, 500, 20, 60, false, 'Consumable', 'Innkeepers & Meat Vendors (Lv 45+ Towns)'],
  [4599, 'Cured Ham Steak', 'Gepökeltes Schinkensteak', 1000, 250, 20, 40, false, 'Consumable', 'Innkeepers & Meat Vendors (Lv 35+ Towns)'],
  [2723, 'Bottle of Pinot Noir', 'Flasche Pinot Noir', 500, 125, 20, 25, false, 'Consumable', 'Wine & Tavern Vendors (Stormwind, Goldshire)'],
  [2596, 'Skin of Dwarven Stout', 'Schlauch Zwergenstarkbier', 20, 5, 20, 10, false, 'Consumable', 'Tavern Vendors (Kharanos, Ironforge)'],
  [2894, 'Rhapsody Malt', 'Rhapsodiemalz', 20, 5, 20, 10, false, 'Consumable', 'Tavern Vendors (Dun Morogh, Loch Modan)'],
  [2686, 'Thunder Ale', 'Donnerbräu', 40, 10, 20, 15, false, 'Consumable', 'Tavern Vendors (Kharanos, Ironforge)'],
  [1942, 'Jungle Remedy', 'Dschungelarznei', 500, 125, 20, 30, false, 'Consumable', 'Trade Vendors (Stranglethorn Vale)'],
  [11362, 'Medium Quiver', 'Mittlerer Köcher', 1000, 250, 1, 100, false, 'Crafting Supply', 'Bowyer & Gunsmith Vendors (All Major Cities)'],
  [11363, 'Small Shot Pouch', 'Kleiner Schrotbeutel', 1000, 250, 1, 100, false, 'Crafting Supply', 'Gunsmith & Bowyer Vendors (All Major Cities)'],
  [4498, 'Brown Leather Satchel', 'Braune Ledertasche', 2500, 625, 1, 100, false, 'Crafting Supply', 'Bag & Trade Supply Vendors (All Major Cities)'],
  [4497, 'Heavy Brown Bag', 'Schwere braune Tasche', 20000, 5000, 1, 200, false, 'Crafting Supply', 'Bag & Trade Supply Vendors (All Major Cities)'],
];

// Items sold in standard 5-unit NPC batches where GetMerchantItemInfo returns total price for 5 units.
const VENDOR_BATCH_5_IDS = new Set([
  159, 1179, 1205, 1708, 1645, 8766,
  3371, 3372, 8925, 18256,
  2678, 2692, 3713,
  4536, 4544, 4601, 4599, 8952, 8950, 3927, 8932,
]);

function assertVendorInvariants(item) {
  if (!Number.isInteger(item.itemID) || item.itemID <= 0) {
    throw new Error(`Invalid itemID: ${item.itemID}`);
  }
  if (!item.name || !item.nameDE || !item.category || !item.vendors) {
    throw new Error(`Missing metadata on item #${item.itemID}`);
  }
  if (!Number.isInteger(item.baseCost) || item.baseCost <= 0) {
    throw new Error(`Invalid baseCost on #${item.itemID}: ${item.baseCost}`);
  }
  if (!Number.isInteger(item.vendorSell) || item.vendorSell < 0 || item.vendorSell >= item.baseCost) {
    throw new Error(
      `Vendor invariant violation on #${item.itemID} (${item.name}): vendorSell (${item.vendorSell}) must satisfy 0 <= vendorSell < baseCost (${item.baseCost})`,
    );
  }
  if (!Number.isInteger(item.maxStackSize) || item.maxStackSize < 1) {
    throw new Error(`Invalid maxStackSize on #${item.itemID}: ${item.maxStackSize}`);
  }
  if (!Number.isInteger(item.vendorBatchSize) || item.vendorBatchSize < 1) {
    throw new Error(`Invalid vendorBatchSize on #${item.itemID}: ${item.vendorBatchSize}`);
  }
}

// Deduplicate by itemID cleanly while validating schema & financial invariants
const itemsById = new Map();
for (const tuple of RAW_VENDOR_ITEMS) {
  const [
    itemID,
    name,
    nameDE,
    baseCost,
    vendorSell,
    maxStackSize,
    depositUnitCost,
    isLimited,
    category,
    vendors,
  ] = tuple;

  if (itemsById.has(itemID)) {
    throw new Error(`Duplicate itemID in RAW_VENDOR_ITEMS: ${itemID}`);
  }

  const vendorBatchSize = VENDOR_BATCH_5_IDS.has(itemID) ? 5 : 1;
  const entry = {
    itemID,
    name,
    nameDE,
    baseCost,
    vendorSell,
    maxStackSize,
    depositUnitCost,
    vendorBatchSize,
    vendorBatchCost: baseCost * vendorBatchSize,
    isLimited,
    category,
    vendors,
    verifiedLive: false,
    trustTier: 'STATIC_DB',
  };

  assertVendorInvariants(entry);
  itemsById.set(itemID, entry);
}

const items = [...itemsById.values()].sort((a, b) => a.itemID - b.itemID);

function escapeLuaString(str) {
  return String(str)
    .replace(/\\/g, '\\\\')
    .replace(/"/g, '\\"');
}

function generateWebModule(vendorItems) {
  return `/**
 * AUTO-GENERATED by scripts/build-vendor-db.mjs — DO NOT EDIT MANUALLY.
 * Comprehensive WoW: Forever / Classic EN+DE NPC Vendor Database (${vendorItems.length} items).
 */

export const VENDOR_DATABASE = ${JSON.stringify(vendorItems, null, 2)};

/** @type {Record<number, typeof VENDOR_DATABASE[number]>} */
export const VENDOR_BY_ID = Object.create(null);
for (let i = 0; i < VENDOR_DATABASE.length; i += 1) {
  const entry = VENDOR_DATABASE[i];
  VENDOR_BY_ID[entry.itemID] = entry;
}

/**
 * Looks up a pre-built NPC vendor item by itemID.
 * @param {number} itemID
 */
export function getVendorItemById(itemID) {
  return VENDOR_BY_ID[Number(itemID)] || null;
}

/**
 * Normalizes a merchant batch price (e.g., 25c for a 5-stack of Refreshing Spring Water)
 * into strictly per-1-unit integer copper and neutral base cost before rep discount.
 * Matches VendorData:OnMerchantShow() in Lua.
 * @param {number} listedPriceCopper
 * @param {number} quantity
 * @param {number} [observedDiscountPct=0]
 */
export function normalizeMerchantItemPrice(listedPriceCopper, quantity = 1, observedDiscountPct = 0) {
  const price = Math.max(0, Math.trunc(Number(listedPriceCopper) || 0));
  const batchQty = Math.max(1, Math.trunc(Number(quantity) || 1));
  const rep = Math.max(0, Math.min(20, Math.trunc(Number(observedDiscountPct) || 0)));

  const unitObservedPrice = price > 0 ? Math.max(1, Math.floor(price / batchQty + 0.5)) : 0;
  const factor = 100 - rep;
  const normalizedBaseCost =
    unitObservedPrice > 0 && factor > 0
      ? Math.floor((unitObservedPrice * 100 + Math.floor(factor / 2)) / factor)
      : unitObservedPrice;

  return {
    batchQty,
    unitObservedPrice,
    normalizedBaseCost,
  };
}

/**
 * Searches the NPC vendor database by English name, German name/alias, itemID, or vendor location.
 * @param {string} query
 * @param {{ category?: string, limitedOnly?: boolean, limit?: number }} [options]
 */
export function searchVendorDatabase(query, options = {}) {
  const q = String(query || '').trim().toLowerCase();
  const category = options.category && options.category !== 'ALL' ? options.category : null;
  const limitedOnly = Boolean(options.limitedOnly);
  const limit = Math.max(1, Number(options.limit) || 50);

  const matches = [];
  for (let i = 0; i < VENDOR_DATABASE.length; i += 1) {
    const item = VENDOR_DATABASE[i];
    if (category && item.category !== category) continue;
    if (limitedOnly && !item.isLimited) continue;

    if (q) {
      const hit =
        item.name.toLowerCase().includes(q) ||
        item.nameDE.toLowerCase().includes(q) ||
        item.vendors.toLowerCase().includes(q) ||
        String(item.itemID).includes(q);
      if (!hit) continue;
    }

    matches.push(item);
    if (matches.length >= limit) break;
  }

  return matches;
}
`;
}

function generateLuaModule(vendorItems) {
  const luaLines = vendorItems.map((item) => {
    return (
      `    [${item.itemID}] = { ` +
      `name = "${escapeLuaString(item.name)}", ` +
      `nameDE = "${escapeLuaString(item.nameDE)}", ` +
      `baseCost = ${item.baseCost}, ` +
      `vendorSell = ${item.vendorSell}, ` +
      `maxStackSize = ${item.maxStackSize}, ` +
      `depositUnit = ${item.depositUnitCost}, ` +
      `vendorBatchSize = ${item.vendorBatchSize}, ` +
      `isLimited = ${item.isLimited ? 'true' : 'false'}, ` +
      `verifiedLive = false, ` +
      `category = "${escapeLuaString(item.category)}", ` +
      `vendors = "${escapeLuaString(item.vendors)}" ` +
      `},`
    );
  });

  return `-- AUTO-GENERATED StaticVendorDB by scripts/build-vendor-db.mjs (${vendorItems.length} items).
local _, Addon = ...

local floor, max, pairs, format, tonumber = math.floor, math.max, pairs, string.format, tonumber
local time = time

local VendorData = {}
Addon.VendorData = VendorData

-- Comprehensive WoW Classic / Forever vendor database (EN + DE, per-1-unit base copper before rep discount).
Addon.StaticVendorDB = {
${luaLines.join('\n')}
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
            if GetItemInfo then
                local _, _, _, _, _, _, _, stackMax, _, _, itemSell = GetItemInfo(link or itemID)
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
`;
}

const webOutPath = path.join(ROOT_DIR, 'web', 'js', 'vendorDatabase.js');
const luaOutPath = path.join(ROOT_DIR, 'addon', 'ForeverAHProfit', 'VendorData.lua');

fs.writeFileSync(webOutPath, generateWebModule(items), 'utf8');
fs.writeFileSync(luaOutPath, generateLuaModule(items), 'utf8');

console.log(`Generated ${items.length} vendor items -> ${path.relative(ROOT_DIR, webOutPath)} & ${path.relative(ROOT_DIR, luaOutPath)}`);
