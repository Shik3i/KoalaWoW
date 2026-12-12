// Lua helpers to drive the options window by option key instead of by tab number and screen position (6c).
// Ctl(key)        the control record of an option (key like "soundEnabled" or "contextModes.RAID")
// Btn(labelKey)   the record of an action button
// Click(widget)   a left click on a button, checkbox or cycle button
// Flip(key, on)   set a checkbox the way a click does
// OpenOption(key) open the window on the page of that option (the same way the search does)
export const OPTIONS_LUA = `
  function Cfg() return ADDON:GetConfig() end
  function Slash(m) SlashCmdList.FOREVERROLL(m) end
  function Printed(x) local all = table.concat(PRINTS, "\\n") return all:find(ADDON:L(x), 1, true) ~= nil or all:find(x, 1, true) ~= nil end
  function Ctl(key) for _, c in ipairs(ADDON.ConfigUI.controls) do if c.key == key then return c end end end
  function Btn(labelKey) for _, a in ipairs(ADDON.ConfigUI.actionButtons) do if a.labelKey == labelKey then return a end end end
  function Click(w) w._s.OnClick(w, "LeftButton") end
  function Flip(key, on) local w = Ctl(key).widget w:SetChecked(on) Click(w) end
  function OpenOption(key)
    local C = ADDON.ConfigUI
    C:Open()
    local c = Ctl(key)
    C:SelectCategory(c.cat)
    return c
  end
`;
