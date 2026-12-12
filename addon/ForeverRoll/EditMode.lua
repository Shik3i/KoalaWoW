local _, Addon = ...

-- Is the game's Edit Mode open? ForeverRoll only watches, it registers nothing in Blizzard's system:
--   * hooksecurefunc on EditModeManagerFrame:EnterEditMode / ExitEditMode (the same two functions that fire the
--     EventRegistry events "EditMode.Enter" / "EditMode.Exit"; Blizzard_EditMode/Shared/EditModeManager.lua of
--     Forever 1.60 and Era 1.15), plus HookScript OnShow / OnHide of the manager frame as a safety net.
--   * The frame exists in both clients (Blizzard_EditMode is not load-on-demand), but it is looked up again at
--     ADDON_LOADED "Blizzard_EditMode" and at PLAYER_ENTERING_WORLD in case it was not there yet.
-- A hook runs after the original (secure) function, so it never taints Edit Mode; our listeners run under pcall.
local EditMode = { active = false, hooked = false, listeners = {} }
Addon.EditMode = EditMode

local ipairs, pcall, type = ipairs, pcall, type

local function Query()
    local f = _G.EditModeManagerFrame
    if type(f) ~= "table" or type(f.IsEditModeActive) ~= "function" then
        return false
    end
    local ok, v = pcall(f.IsEditModeActive, f)
    return ok and v == true
end

function EditMode:IsActive()
    return self.active
end

function EditMode:Set(on)
    on = on and true or false
    if on == self.active then return end
    self.active = on
    for _, fn in ipairs(self.listeners) do
        pcall(fn, on)
    end
end

-- fn(active) runs whenever Edit Mode opens or closes
function EditMode:OnChange(fn)
    self.listeners[#self.listeners + 1] = fn
end

local function OnEnter() EditMode:Set(true) end
local function OnExit() EditMode:Set(false) end
local function OnShow() EditMode:Set(Query()) end

-- hooks the manager frame once; returns true when it is hooked
function EditMode:Watch()
    if self.hooked then return true end
    local f = _G.EditModeManagerFrame
    if type(f) ~= "table" or not hooksecurefunc then return false end
    local okEnter = pcall(hooksecurefunc, f, "EnterEditMode", OnEnter)
    local okExit = pcall(hooksecurefunc, f, "ExitEditMode", OnExit)
    local okShow = type(f.HookScript) == "function" and pcall(f.HookScript, f, "OnShow", OnShow)
    local okHide = type(f.HookScript) == "function" and pcall(f.HookScript, f, "OnHide", OnExit)
    self.hooked = (okEnter or okExit or okShow or okHide) and true or false
    self:Set(Query())
    return self.hooked
end
