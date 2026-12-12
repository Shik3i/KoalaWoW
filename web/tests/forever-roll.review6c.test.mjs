// Review of package 6c (options window): a page reset must never share tables with the defaults, must only touch
// the active profile, and /fr config must find pages typed with umlauts or in upper case.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";
import { OPTIONS_LUA } from "./helpers/options.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

matrix("review6c/1: a page reset copies the defaults; later changes never write into DEFAULT_CONFIG", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Open()
    local D = ADDON.DEFAULT_CONFIG
    local raid, win = D.contextModes.RAID, D.soundChoices.WIN
    for i = 1, #C.cats do C:ResetCategory(i) end
    Cfg().contextModes.RAID = "OFF"
    Cfg().soundChoices.WIN = "__changed__"
    CK("defaults: context untouched", D.contextModes.RAID, raid)
    CK("defaults: sound untouched", D.soundChoices.WIN, win)
    CK("config table is its own", Cfg().contextModes ~= D.contextModes, true)
    CK("sound table is its own", Cfg().soundChoices ~= D.soundChoices, true)
  `);
  noFails(env);
});

matrix("review6c/2: a page reset only changes the active profile", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI C:Open()
    Cfg().soundEnabled = false
    local before = ADDON:GetProfileName()
    CK("new profile", (ADDON:SetProfile("Zweit", true)), true)
    CK("copied", Cfg().soundEnabled, false)
    local idx = C:FindCategory("sounds")
    C:ResetCategory(idx)
    CK("active profile reset", Cfg().soundEnabled, ADDON.DEFAULT_CONFIG.soundEnabled)
    ADDON:SetProfile(before)
    CK("other profile kept", Cfg().soundEnabled, false)
  `);
  noFails(env);
});

matrix("review6c/3: /fr config finds pages with umlauts, upper case and the German names", (env) => {
  env.login();
  env.run(OPTIONS_LUA);
  env.run(`
    local C = ADDON.ConfigUI
    Slash("config T\\195\\182ne")
    CK("slash before the window exists opens it", C.frame and C.frame:IsShown(), true)
    CK("toene umlaut", C.cats[C:FindCategory("T\\195\\182ne")].id, "sounds")
    CK("TOENE upper", C.cats[C:FindCategory("TOENE")].id, "sounds")
    CK("wuerfe", C.cats[C:FindCategory("W\\195\\188rfe")].id, "cards")
    CK("buehne", C.cats[C:FindCategory("B\\195\\188hne")].id, "position")
    Slash("config Aussehen")
    CK("slash opens window", C.frame:IsShown(), true)
  `);
  noFails(env);
});
