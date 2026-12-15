// Shut the Clam Up!: the engine opens on a click only, the automatic mode is an opt-in, and the statistics are
// booked where the effect is. Runs the real addon files on the mock client (both clients, both languages).
import assert from "node:assert/strict";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { CLIENTS, LOCALES, createWowEnv } from "./helpers/wow-env.mjs";
import { skip } from "./helpers/matrix.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const DIR = path.resolve(here, "../../addon/ShutTheClamUp");
const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

function make(client, locale) {
  return createWowEnv({ client, locale, savedVariables: null, addonDir: DIR, addonName: "ShutTheClamUp", savedVariablesName: "ShutTheClamUpDB" });
}

function smatrix(name, fn) {
  for (const client of CLIENTS) {
    for (const locale of LOCALES) {
      test(`${name} [${client}/${locale}]`, { skip }, () => {
        const env = make(client, locale);
        try {
          env.run(PRE);
          fn(env);
        } finally {
          env.close();
        }
      });
    }
  }
}

// bags: BAGS[bag][slot] = { itemID, count }; a clam is a container (class 1), a potion is not (class 0)
const PRE = `
  S = ADDON
  BAGS = { [0] = { [1] = { 5523, 3 } } }
  USED = {}
  C_Container = {
    GetContainerNumSlots = function(b) return BAGS[b] and 16 or 0 end,
    GetContainerItemInfo = function(b, s)
      local x = BAGS[b] and BAGS[b][s]
      if not x then return nil end
      return { itemID = x[1], stackCount = x[2], isLocked = false, hyperlink = "item:" .. x[1] }
    end,
    GetContainerNumFreeSlots = function() return 10, 0 end,
    UseContainerItem = function(b, s)
      USED[#USED + 1] = tostring(b) .. ":" .. tostring(s)
      local x = BAGS[b] and BAGS[b][s]
      if x then
        x[2] = x[2] - 1
        if x[2] <= 0 then BAGS[b][s] = nil end
      end
      Fire("BAG_UPDATE_DELAYED")
    end,
  }
  ITEMS = {
    [5523] = { "Small Barnacled Clam", 1 },   -- container
    [5524] = { "Thick-shelled Clam", 1 },     -- container
    [7973] = { "Big-mouth Clam", 1 },         -- container
    [1234] = { "Healing Potion", 0 },         -- consumable: must be refused
    [5498] = { "Small Lustrous Pearl", 3 },
  }
  C_Item.GetItemInfo = function(id)
    id = tonumber(id)
    local x = ITEMS[id]
    if not x then return nil end
    -- name, link, quality, iLvl, reqLevel, class, subclass, maxStack, equipLoc, icon, sellPrice, ...
    return x[1], "item:" .. id, 3, 10, 1, x[2], "Misc", 20, "", 0, 0
  end
  GetNumLootItems = function() return 0 end
  function Slash(m) SlashCmdList.SHUTTHECLAMUP(m) end
  function Clams() local x = BAGS[0][1] return x and x[2] or 0 end
  function Enter() Fire("ADDON_LOADED", "ShutTheClamUp") Fire("PLAYER_ENTERING_WORLD") end
`;

smatrix("ShutTheClamUp/1: nothing opens by itself, one click opens one clam, the open is counted", (env) => {
  env.run(`
    Enter()
    CK("engine on", ShutTheClamUpDB.config.enabled, true)
    CK("automatic mode off", ShutTheClamUpDB.config.autoOpen, false)
    -- a bag update must not use anything while the automatic mode is off
    Fire("BAG_UPDATE_DELAYED")
    Pass(2)
    CK("nothing used without a click", #USED, 0)
    CK("clams still there", Clams(), 3)
    -- one click: one clam
    Slash("shuck")
    CK("one used", #USED, 1)
    CK("one clam gone", Clams(), 2)
    CK("one open booked", ShutTheClamUpDB.stats.totalOpened, 1)
    -- and the statistics do not count the same open twice
    Fire("BAG_UPDATE_DELAYED")
    CK("still one", ShutTheClamUpDB.stats.totalOpened, 1)
  `);
  noFails(env);
});

smatrix("ShutTheClamUp/2: the automatic mode is an opt-in, opens only with the switch, and stops at its limit", (env) => {
  env.run(`
    Enter()
    ShutTheClamUpDB.config.autoOpenLimit = 2
    Slash("auto on")
    CK("switch on", ShutTheClamUpDB.config.autoOpen, true)
    -- the chain runs on its own: open, bag update, next timer, open — until the cap
    Advance(1)
    CK("two opened by itself", #USED, 2)
    CK("switch off at the cap", ShutTheClamUpDB.config.autoOpen, false)
    CK("one clam left", Clams(), 1)
    -- and nothing more without the switch
    Advance(3)
    CK("nothing after the cap", #USED, 2)
    Fire("BAG_UPDATE_DELAYED")
    Advance(3)
    CK("a bag update does not restart it", #USED, 2)
  `);
  noFails(env);
});

smatrix("ShutTheClamUp/3: only containers may be added, and pearls are counted from the bags", (env) => {
  env.run(`
    Enter()
    -- a potion is not a container: refused, the list stays untouched
    Slash("add 1234")
    CK("potion refused", ShutTheClamUpDB.config.clamWhitelist[1234], nil)
    -- an item the client does not know yet: nothing happens either
    Slash("add 9999")
    CK("unknown refused", ShutTheClamUpDB.config.clamWhitelist[9999], nil)
    -- a container is taken
    Slash("add 7973")
    CK("container taken", ShutTheClamUpDB.config.clamWhitelist[7973], true)
    -- pearls: a bag diff, not the loot window (auto-loot never shows one)
    CK("no pearls yet", ShutTheClamUpDB.stats.totalPearls, 0)
    BAGS[1] = { [1] = { 5498, 2 } }
    Fire("BAG_UPDATE_DELAYED")
    CK("two pearls counted", ShutTheClamUpDB.stats.totalPearls, 2)
    BAGS[1][1][2] = 1
    Fire("BAG_UPDATE_DELAYED")
    CK("a sold pearl does not count negative", ShutTheClamUpDB.stats.totalPearls, 2)
  `);
  noFails(env);
});

smatrix("ShutTheClamUp/4: a use that fails is given up instead of retried forever", (env) => {
  env.run(`
    Enter()
    -- an item that cannot be used: the client refuses it without an error
    local real = C_Container.UseContainerItem
    C_Container.UseContainerItem = function() USED[#USED + 1] = "refused" end
    Slash("shuck")
    CK("tried once", #USED, 1)
    Advance(3) -- the 2 s window of that attempt passes
    Slash("shuck")
    CK("tried twice", #USED, 2)
    Advance(3)
    Slash("shuck")
    CK("not tried a third time", #USED, 2)
    C_Container.UseContainerItem = real
    -- once the slot holds something else the slot is tried again
    BAGS[0][1] = { 5524, 1 }
    Slash("shuck")
    CK("a new item in the slot is tried", #USED, 3)
  `);
  noFails(env);
});
