// ForeverRoll: the keyboard. A text field that keeps focus after its window is gone swallows every key — in combat that
// means no abilities and no movement at all.
import assert from "node:assert/strict";
import { matrix } from "./helpers/matrix.mjs";

const noFails = (env) => assert.deepEqual(env.eval("FAILS"), []);

matrix("X1: a hidden text field never keeps the keyboard", (env) => {
  env.login();
  env.run(`
    local C = ADDON.ConfigUI
    C:Toggle()
    local box
    for _, c in ipairs(C.controls) do if c.kind == "INPUT" then box = c.widget break end end
    CK("the options window has a text field", box ~= nil, true)
    box:SetFocus()
    CK("the field has the keyboard", box:HasFocus(), true)

    -- a page switch hides the old page: its field must not keep the keyboard
    C:SelectCategory(2)
    CK("changing the page gives it back", box:HasFocus(), false)

    -- closing the window
    C:SelectCategory(1)
    box:SetFocus()
    CK("focused again", box:HasFocus(), true)
    C.frame:Hide()
    CK("closing the window gives it back", box:HasFocus(), false)

    -- a fight starts while a field is focused
    C:Toggle()
    box:SetFocus()
    CK("focused before the pull", box:HasFocus(), true)
    Fire("PLAYER_REGEN_DISABLED")
    CK("the pull gives it back", box:HasFocus(), false)
    Fire("PLAYER_REGEN_ENABLED")

    -- the window is known to the net, and the net reaches a field nested in a page
    CK("the window is on the list", #ADDON.focusWindows >= 1, true)
    local frames = true
    for _, win in ipairs(ADDON.focusWindows) do if type(win) ~= "table" then frames = false end end
    CK("and they are frames", frames, true)
    box:SetFocus()
    ADDON:DropFocusAll()
    CK("DropFocusAll reaches a nested field", box:HasFocus(), false)
    ADDON:DropFocusAll()
    CK("nothing to drop is harmless", box:HasFocus(), false)
  `);
  noFails(env);
});

matrix("X2: the other windows with text fields join the net when they are built", (env) => {
  env.login();
  env.run(`
    CK("the list starts empty in a fresh session", #ADDON.focusWindows, 0)
    local H = ADDON.HistoryUI
    CK("the history browser exists", type(H), "table")
    if type(H.Toggle) == "function" then H:Toggle() end
    CK("its window is registered", #ADDON.focusWindows > 0, true)

    -- a search box inside it loses the keyboard on the pull as well
    local box
    for _, win in ipairs(ADDON.focusWindows) do
      local function walk(f)
        if box then return end
        if type(f.HasFocus) == "function" and type(f.SetFocus) == "function" then box = f return end
        for _, child in ipairs({ f:GetChildren() }) do walk(child) end
      end
      walk(win)
    end
    CK("a text field is reachable through the window", box ~= nil, true)
    if box then
      box:SetFocus()
      CK("it has the keyboard", box:HasFocus(), true)
      Fire("PLAYER_REGEN_DISABLED")
      CK("the pull gives it back", box:HasFocus(), false)
    end
  `);
  noFails(env);
});
