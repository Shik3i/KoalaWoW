// ForeverRoll: the wish list of Forever Leveling BiS counts as well. A fake of its documented API (version 6 and up) stands
// in for the addon; the mock draws nothing, so how the card looks in the game is not checked here.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const PRE = `
  function Cfg() return ADDON:GetConfig() end
  -- the wish lists the fake addon reports: the open list, a pre-BiS list, an account list with an item of an alt
  function Fake(version)
    ForeverLevelingBiS_API = {
      version = version or 7,
      GetWishLists = function()
        return {
          { name = "Wish list", open = true, account = false, items = { { id = 555 } } },
          { name = "Pre-BiS", account = false, items = { { id = 556, itemString = "item:556::::::::::::1:1234" } } },
          { name = "Account", account = true, items = { { id = 557, by = "Twink" } } },
        }
      end,
    }
  end
  function Open(id) local r = StartRoll("Ding" .. id, { id = id, q = 3 }) return CardOf(r), Session(r) end
`;

matrix("wish source: the stars of Leveling BiS give the golden card, read live", (env) => {
  env.login();
  env.run(`${PRE}
    Cfg().maxVisibleCards = 12
    CK("default on", Cfg().wishFromLevelingBiS, true)
    local card, s = Open(555)
    CK("no addon: no hit", s.wish, nil)
    Fake()
    card, s = Open(555)
    CK("open list: wish", s.wish, true)
    CK("source", s.wishSource, "LEVELING_BIS")
    CK("golden glow", card.wishGlow:IsShown(), true)
    local deja = ADDON.RollStageUI:BuildCardModel(s).deja or ""
    CK("the line names the source", deja:find("Leveling BiS", 1, true) ~= nil, true)
    card, s = Open(556)
    CK("another list of the player", s.wishSource, "LEVELING_BIS")
    card, s = Open(557)
    CK("item an alt put on an account list: no hit", s.wish, nil)
    card, s = Open(999)
    CK("an item nobody wants", s.wish, nil)

    -- own list first
    ADDON.Wishlist:Toggle(Link(555, "Meins"))
    card, s = Open(555)
    CK("both lists: own", s.wishSource, "OWN")
    CK("own list keeps its plain line", (ADDON.RollStageUI:BuildCardModel(s).deja or ""):find("Leveling", 1, true), nil)
    CK("Has stays the own list", ADDON.Wishlist:Has(556), false)
    CK("nothing copied", ADDON.Wishlist:Count(), 1)

    Cfg().wishFromLevelingBiS = false
    card, s = Open(556)
    CK("option off", s.wish, nil)
    Cfg().wishFromLevelingBiS = true
    Cfg().wishlistEnabled = false
    card, s = Open(556)
    CK("wish list off altogether", s.wish, nil)
    Cfg().wishlistEnabled = true

    Fake(5)
    card, s = Open(556)
    CK("too old an API", s.wish, nil)
    ForeverLevelingBiS_API = { version = 7, GetWishLists = function() error("boom") end }
    card, s = Open(556)
    CK("an addon that throws", s.wish, nil)
    ForeverLevelingBiS_API = { version = 7, GetWishLists = function() return "nonsense" end }
    card, s = Open(556)
    CK("an answer of the wrong kind", s.wish, nil)
    ForeverLevelingBiS_API = { version = 7, GetWishLists = function() return { "x", { items = "y" }, { items = { "z", {} , { id = "no" } } } } end }
    card, s = Open(556)
    CK("rubbish inside the lists", s.wish, nil)
  `);
  assert.deepEqual(env.eval("FAILS"), []);
});

matrix("wish source: an install from before has both new options on", (env) => {
  env.login();
  env.run(`
    CK("callouts on", ADDON:GetConfig().rollCallouts, true)
    CK("leveling bis on", ADDON:GetConfig().wishFromLevelingBiS, true)
    CK("an old choice is kept", ADDON:GetConfig().theme, "ARCANE")
  `);
  assert.deepEqual(env.eval("FAILS"), []);
}, { savedVariables: `{ config = { theme = "ARCANE", wishlistEnabled = true }, runs = {}, customRolls = {} }` });
