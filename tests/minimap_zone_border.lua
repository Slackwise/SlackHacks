-- Run with Lua 5.1 from the addon root: lua tests/minimap_zone_border.lua

local module = {}
local combat = false
SlackHacks = setmetatable({
  Self = {},
  --- Report a non-Forever client.
  ---@return boolean
  isForever = function() return false end,
  --- Report a non-Retail client.
  ---@return boolean
  isRetail = function() return false end,
}, { __index = _G })

--- Return the mocked minimap module.
---@return table
function SlackHacks.Self:NewModule() return module end
--- Report whether protected layout is blocked.
---@return boolean
function InCombatLockdown() return combat end

assert(loadfile("Minimap.lua"))()

--- Find a closure's named upvalue.
---@param fn function
---@param name string
---@return any
local function upvalue(fn, name)
  for index = 1, math.huge do
    local key, value = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then return value end
  end
  error("Missing upvalue: " .. name)
end

--- Replace a closure's named upvalue.
---@param fn function
---@param name string
---@param value any
local function replaceUpvalue(fn, name, value)
  for index = 1, math.huge do
    local key = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then debug.setupvalue(fn, index, value); return end
  end
  error("Missing upvalue: " .. name)
end

local applyBorder = upvalue(module.ApplyAll, "applyBorder")
local applySquare = upvalue(applyBorder, "applySquareMinimapCluster")
local restoreRound = upvalue(applyBorder, "restoreRoundMinimapCluster")
assert(restoreRound == upvalue(module.OnDisable, "restoreRoundMinimapCluster"))
--- Avoid creating unrelated square border frames.
replaceUpvalue(applySquare, "createSquareBorder", function() end)
--- Avoid restoring unrelated minimap buttons.
replaceUpvalue(restoreRound, "disableAllStacking", function() end)

Minimap = {
  --- Return a native minimap width.
  ---@return number
  GetWidth = function() return 200 end,
  --- Return a native minimap height.
  ---@return number
  GetHeight = function() return 200 end,
}
MinimapCluster = {
  ZoneTextButton = {},
  --- Accept the cluster size.
  SetSize = function() end,
}

--- Create a mock Blizzard background with additive OnShow hooks.
---@param shown boolean
---@return table
local function background(shown)
  local frame = { shown = shown, hooks = {} }
  --- Return local visibility.
  ---@return boolean
  function frame:IsShown() return self.shown end
  --- Hide the background.
  function frame:Hide() self.shown = false end
  --- Change visibility and run OnShow hooks on a transition.
  ---@param value boolean
  function frame:SetShown(value)
    local wasShown = self.shown
    self.shown = value
    if value and not wasShown then
      for _, hook in ipairs(self.hooks) do hook(self) end
    end
  end
  --- Register an additive OnShow hook.
  ---@param script string
  ---@param hook function
  function frame:HookScript(script, hook)
    assert(script == "OnShow")
    table.insert(self.hooks, hook)
  end
  return frame
end

for _, initiallyShown in ipairs({ true, false }) do
  local border = background(initiallyShown)
  MinimapCluster.ZoneTextButton.BorderTop = border
  applySquare()
  assert(not border:IsShown(), "Square mode must hide the zone background")
  applySquare()
  assert(#border.hooks == 1, "Repeated layout must not add hooks")
  border:SetShown(true)
  assert(not border:IsShown(), "A native show must not cover the square title bar")
  restoreRound()
  assert(border:IsShown() == initiallyShown, "Round mode must restore the original visibility")
  border:SetShown(false)
  border:SetShown(true)
  assert(border:IsShown(), "The hook must be inactive outside square mode")
  restoreRound()
end

MinimapCluster.ZoneTextButton.BorderTop = nil
applySquare()
restoreRound()

local border = background(true)
MinimapCluster.ZoneTextButton.BorderTop = border
combat = true
applySquare()
assert(border:IsShown(), "Protected layout must wait until combat ends")
combat = false
applySquare()
assert(not border:IsShown())
combat = true
restoreRound()
assert(border:IsShown(), "Disabling must restore the background even in combat")
combat = false
restoreRound()

print("Minimap zone border tests passed")
