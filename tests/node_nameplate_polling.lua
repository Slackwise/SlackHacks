-- Run with Lua 5.1 from the addon root: lua tests/node_nameplate_polling.lua

local frames = {}
local forever, resting, combat, enabled = true, false, false, true
local cvars = {
  SoftTargetInteract = "1", SoftTargetNameplateInteract = "0", SoftTargetInteractRange = "10",
  SoftTargetInteractArc = "1", SoftTargetInteractOnlyInRange = "1", SoftTargetIconGameObject = "0",
}
C_CVar = {
  --- Read a managed node CVar.
  ---@param name string CVar name.
  ---@return string|nil value Original or modified value.
  GetCVar = function(name) return cvars[name] end,
  --- Write a managed node CVar.
  ---@param name string CVar name.
  ---@param value string New value.
  SetCVar = function(name, value) cvars[name] = value end,
}
local addon = setmetatable({}, { __index = _G })
SlackHacks = addon
addon.Self = addon

--- Supplies the Utilities module.
---@return table module
function addon:NewModule()
  return {
    --- Reports the Utilities lifecycle state.
    ---@return boolean active Whether the module is enabled.
    IsEnabled = function() return enabled end,
  }
end

--- Reports the mocked client type.
---@return boolean isForeverClient
function addon.isForever() return forever end

--- Reports the mocked rested state.
---@return boolean isRested
function IsResting() return resting end

--- Reports the mocked combat state.
---@return boolean inCombat
function InCombatLockdown() return combat end

--- Creates a frame that records its visibility, events, and scripts.
---@return table frame
function CreateFrame()
  local frame = { shown = true, events = {}, scripts = {} }
  --- Stores a frame script.
  ---@param script string Script name.
  ---@param handler function Handler.
  function frame:SetScript(script, handler) self.scripts[script] = handler end
  --- Records an event registration.
  ---@param event string Event name.
  function frame:RegisterEvent(event) self.events[event] = true end
  --- Removes all event registrations.
  function frame:UnregisterAllEvents() self.events = {} end
  --- Sets whether the frame receives updates.
  ---@param shown boolean Visibility.
  function frame:SetShown(shown) self.shown = shown end
  --- Hides the frame.
  function frame:Hide() self.shown = false end
  frames[#frames + 1] = frame
  return frame
end

UIParent = {}
--- Creates the unused cursor probe texture.
---@return table texture
function UIParent:CreateTexture()
  return {
    --- Hides the cursor probe.
    Hide = function() end,
  }
end

assert(loadfile("Utilities.lua"))()
local module = addon.Utilities
local events, poller = frames[1], module.nodeNameplatePoller
assert(not next(events.events), "Node events must not be registered before the feature is enabled")
local settings = { enabled = true, ore = true, herbs = false, quest = false }
local storage = {}
module:InitializeNodeNameplates(settings, storage)

local evaluations = 0
--- Counts evaluations without invoking client APIs.
function module:EvaluateNodeNameplate() evaluations = evaluations + 1 end

--- Dispatches an event that the addon registered.
---@param event string Event name.
local function fire(event)
  assert(events.events[event], "Event not registered: " .. event)
  events.scripts.OnEvent(events, event)
end

--- Advances the poller as WoW does only while the frame is shown.
---@param elapsed number Seconds elapsed.
local function tick(elapsed)
  if poller.shown then poller.scripts.OnUpdate(poller, elapsed) end
end

module:UpdateNodeNameplatePoller()
assert(poller.shown)
assert(evaluations == 1, "Enabling tracking must immediately evaluate the current target")
tick(0.49)
assert(evaluations == 1)
tick(0.02)
assert(evaluations == 2, "The active poller must evaluate after 0.5 seconds")

resting = true
fire("PLAYER_UPDATE_RESTING")
assert(not poller.shown, "Resting must pause polling")
fire("PLAYER_ENTERING_WORLD")
assert(not poller.shown, "Entering the world while resting must not resume polling")
local whileResting = evaluations
tick(1)
assert(evaluations == whileResting)
fire("PLAYER_SOFT_INTERACT_CHANGED")
assert(evaluations == whileResting + 1, "Event-driven updates must remain active while resting")

combat = true
fire("PLAYER_REGEN_DISABLED")
resting = false
fire("PLAYER_UPDATE_RESTING")
assert(not poller.shown, "Leaving a rested area in combat must not resume polling")
combat = false
fire("PLAYER_REGEN_ENABLED")
assert(poller.shown, "Leaving combat outside a rested area must resume polling")
local afterCombat = evaluations
tick(0.5)
assert(evaluations == afterCombat + 1)

resting = true
fire("PLAYER_UPDATE_RESTING")
combat = true
fire("PLAYER_REGEN_DISABLED")
combat = false
fire("PLAYER_REGEN_ENABLED")
assert(not poller.shown, "Leaving combat while resting must not resume polling")
resting = false
fire("PLAYER_UPDATE_RESTING")
assert(poller.shown, "Leaving a rested area outside combat must resume polling")

module:SetNodeNameplateOption("ore", false)
assert(not poller.shown and not next(events.events), "Disabled categories must not poll or listen")
module:SetNodeNameplateOption("ore", true)
assert(poller.shown and events.events.QUEST_LOG_UPDATE, "Enabling a category must resume polling and events")
module:SetNodeNameplateOption("enabled", false)
assert(not poller.shown and not next(events.events), "The disabled master option must remove listeners")
module:SetNodeNameplateOption("enabled", true)
assert(poller.shown, "Enabling the master option must resume polling")
assert(cvars.SoftTargetInteractRange == "60" and storage.nodesSavedCVars,
  "Enabled node nameplates must save and apply native CVar settings")
combat = true
module:SetNodeNameplateOption("enabled", false)
assert(events.events.PLAYER_REGEN_ENABLED and not events.events.QUEST_LOG_UPDATE,
  "Only the deferred CVar restore should listen while disabled in combat")
combat = false
fire("PLAYER_REGEN_ENABLED")
assert(not next(events.events) and cvars.SoftTargetInteractRange == "10" and not storage.nodesSavedCVars,
  "Completing the deferred restore must restore CVars and remove its listener")
module:SetNodeNameplateOption("enabled", true)
enabled, combat = false, true
module:DisableInteractableNodeHighlights()
assert(not poller.shown and events.events.PLAYER_REGEN_ENABLED and not events.events.QUEST_LOG_UPDATE)
combat = false
fire("PLAYER_REGEN_ENABLED")
assert(not next(events.events) and cvars.SoftTargetInteractRange == "10" and not storage.nodesSavedCVars,
  "A disabled module must restore native settings and stop listening after combat")
enabled = true
module:SetNodeNameplateOption("enabled", true)
forever = false
module:UpdateNodeNameplatePoller()
assert(not poller.shown and not next(events.events), "Node tracking is exclusive to Forever")

print("Node nameplate polling tests passed")
