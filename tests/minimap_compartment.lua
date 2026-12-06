-- Run with Lua 5.1 from the addon root: lua tests/minimap_compartment.lua

local module = {}
local combat = false
SlackHacks = setmetatable({
  Self = {},
  db = { profile = { minimap = { enabled = true, shape = "circle", addonsInCompartment = true } } },
  --- Report a non-Forever client.
  ---@return boolean
  isForever = function() return false end,
  --- Report a non-Retail client.
  ---@return boolean
  isRetail = function() return false end,
}, { __index = _G })

--- Return the mocked module.
---@return table
function SlackHacks.Self:NewModule() return module end
--- Report whether the module is active.
---@return boolean
function module:IsEnabled() return true end
--- Report mocked combat lockdown.
---@return boolean
function InCombatLockdown() return combat end
--- Clear a table like the client helper.
---@param value table
function wipe(value) for key in pairs(value) do value[key] = nil end end

assert(loadfile("Minimap.lua"))()

--- Retrieve a named closure upvalue.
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

local layout = upvalue(module.ApplyAll, "applyTitleBarLayout")
local apply = upvalue(layout, "applyAddonCompartment")
local discover = upvalue(layout, "discoverAddonButtons")
local buttons = upvalue(apply, "addonButtons")
local hidden = upvalue(apply, "compartmentHiddenButtons")
local options = SlackHacks.db.profile.minimap

--- Create a minimal addon button.
---@param name string
---@param label string
---@return table
local function button(name, label)
  local result = { name = name, dataObject = { label = label, icon = 123 }, shown = true }
  --- Return the frame name.
  ---@return string
  function result:GetName() return self.name end
  --- Return the local visibility.
  ---@return boolean
  function result:IsShown() return self.shown end
  --- Hide the button.
  function result:Hide() self.shown = false end
  --- Show the button.
  function result:Show() self.shown = true end
  --- Return the button's click handler.
  ---@param script string
  ---@return function|nil
  function result:GetScript(script)
    if script == "OnClick" then return function(_, mouseButton) self.clicked = mouseButton end end
  end
  --- Accept lifecycle hooks.
  function result:HookScript() end
  return result
end

local existing = button("LibDBIcon10_Example", "Example v35")
local mirrored = button("LegacyButton", "Other")
local hiddenByAddon = button("LibDBIcon10_Hidden", "Hidden")
hiddenByAddon.shown = false
hiddenByAddon.db = { hide = true }
local lib = { objects = { Example = existing, Hidden = hiddenByAddon } }
C_AddOns = {
  --- Resolve the library name to its differently formatted addon title.
  ---@param name string
  ---@return string|nil, string|nil
  GetAddOnInfo = function(name)
    if name == "Example" then return name, "Example Addon" end
  end,
}
--- Return the mocked icon library.
---@return table
function LibStub() return lib end
Minimap = {
  --- Return legacy minimap children.
  ---@return table
  GetChildren = function() return mirrored end,
}
--- Describe the legacy child.
---@return string
function mirrored:GetObjectType() return "Button" end
--- Return the legacy child's width.
---@return number
function mirrored:GetWidth() return 32 end
--- Return the legacy child's height.
---@return number
function mirrored:GetHeight() return 32 end

AddonCompartmentFrame = { registeredAddons = { { text = "|cffffffffEXAMPLE ADDON|r" } } }
--- Register a compartment entry.
---@param entry table
function AddonCompartmentFrame:RegisterAddon(entry) table.insert(self.registeredAddons, entry) end
--- Accept a display refresh.
function AddonCompartmentFrame:UpdateDisplay() end

for _, shape in ipairs({ "circle", "square" }) do
  options.shape = shape
  options.addonsInCompartment = true
  discover()
  apply()
  assert(not existing.shown and not mirrored.shown and not hiddenByAddon.shown)
  assert(#AddonCompartmentFrame.registeredAddons == 2)
  assert(AddonCompartmentFrame.registeredAddons[2].sourceButton == mirrored)
  AddonCompartmentFrame.registeredAddons[2].func(nil, { buttonName = "RightButton" })
  assert(mirrored.clicked == "RightButton")

  discover()
  assert(#buttons == 2 and hidden[existing] and hidden[mirrored])
  apply()
  assert(#AddonCompartmentFrame.registeredAddons == 2)

  table.insert(AddonCompartmentFrame.registeredAddons, { text = "Other" })
  apply()
  assert(#AddonCompartmentFrame.registeredAddons == 2)
  assert(not AddonCompartmentFrame.registeredAddons[2].isSlackHacks)
  table.remove(AddonCompartmentFrame.registeredAddons, 2)

  options.addonsInCompartment = false
  apply()
  assert(existing.shown and mirrored.shown and not hiddenByAddon.shown)
  assert(#AddonCompartmentFrame.registeredAddons == 1)
end

local sync = upvalue(apply, "syncAddonCompartmentEntries")
existing.name = "LibDBIcon10_Unrelated"
options.addonsInCompartment = true
existing.dataObject.label = "Example Addon v35"
sync()
assert(#AddonCompartmentFrame.registeredAddons == 2)

-- A suffix that is not solely a version must not merge distinct addon names.
existing.dataObject.label = "Example Addon v35 Helper"
sync()
assert(#AddonCompartmentFrame.registeredAddons == 3)
existing.dataObject.label = "Example v35"
existing.name = "LibDBIcon10_Example"

options.addonsInCompartment = true
discover()
apply()
existing.db = { hide = true }
options.addonsInCompartment = false
combat = true
apply()
assert(not existing.shown and not mirrored.shown and hidden[existing] and hidden[mirrored])
combat = false
apply()
assert(not existing.shown and mirrored.shown and not hidden[existing] and not hidden[mirrored])

existing.db.hide = false
existing:Show()
options.addonsInCompartment = true
discover()
apply()
options.enabled = false
local restoreAfterCombat = upvalue(module.OnDisable, "onCompartmentRestoreAfterCombat")
local eventFrame = {}
--- Record one-shot event unregistration.
---@param event string
function eventFrame:UnregisterEvent(event) self.unregistered = event end
restoreAfterCombat(eventFrame)
assert(eventFrame.unregistered == "PLAYER_REGEN_ENABLED" and existing.shown and mirrored.shown)

options.enabled = true
local queued = 0
C_Timer = {
  --- Count scheduled refreshes without running the full layout.
  ---@param delay number
  ---@param callback function
  After = function(delay, callback) queued = queued + 1 end,
}
local onRegistered = upvalue(module.OnEnable, "onCompartmentAddonRegistered")
onRegistered(AddonCompartmentFrame, { isSlackHacks = true })
assert(queued == 0)
onRegistered(AddonCompartmentFrame, { text = "Late addon" })
assert(queued == 1)

SlackHacks.Self = SlackHacks
SlackHacks.MOUNT_ACTIONS = {}
SlackHacks.Talents = { MAX_SPECS = 0 }
SlackHacks.Enum = { SelfVendorMode = {
  FLASK = 1, OIL = 2, AUGMENT_RUNES = 3, VANTUS_RUNE = 4, CONSUMABLES = 5, AUGMENTS = 6,
} }
SlackHacks.SELF_VENDOR_MODES = {}
for index = 1, 6 do
  SlackHacks.SELF_VENDOR_MODES[index] = { key = "mode" .. index, name = "Mode", description = "Mode" }
end
--- Supply the addon version for options and tooltips.
---@return string
function SlackHacks.getAddonVersion() return "35" end
SlackHacks.RaidStatus = { categories = {} }
SlackHacks.Quests = { filters = {} }
assert(loadfile("Options.lua"))()

local callbacks = {}
for line in io.lines("SlackHacks.toc") do
  local key, name = line:match("^## (AddonCompartment%w*):%s*(%S+)")
  if key then
    callbacks[key] = assert(_G[name], "Missing global callback: " .. name)
  end
end
local openedOptions, openedErrors = 0, 0
--- Record the normal left-click action.
function SlackHacks.openOptions() openedOptions = openedOptions + 1 end
local errors = {}
SlackHacks.Debug = {
  --- Return the current error log.
  ---@return table
  GetErrorLog = function() return errors end,
  --- Record the error-report action.
  ShowWindow = function() openedErrors = openedErrors + 1 end,
}
callbacks.AddonCompartmentFunc("SlackHacks", "LeftButton")
assert(openedOptions == 1 and openedErrors == 0)
errors = { "error" }
callbacks.AddonCompartmentFunc("SlackHacks", "LeftButton")
assert(openedOptions == 1 and openedErrors == 1)

local menuAnchor, menuGenerator
MenuUtil = {
  --- Record the anchor of the quick-toggle menu.
  ---@param anchor table
  ---@param generator function
  CreateContextMenu = function(anchor, generator) menuAnchor, menuGenerator = anchor, generator end,
}
GameTooltip = { lines = {} }
--- Record the tooltip owner.
---@param owner table
---@param anchor string
function GameTooltip:SetOwner(owner, anchor) self.owner = owner end
--- Record tooltip content.
---@param text string
function GameTooltip:AddLine(text) table.insert(self.lines, text) end
--- Record tooltip visibility.
function GameTooltip:Show() self.shown = true end
--- Clear tooltip visibility.
function GameTooltip:Hide() self.shown = false end
callbacks.AddonCompartmentFunc("SlackHacks", "RightButton")
assert(menuAnchor == AddonCompartmentFrame and openedOptions == 1 and openedErrors == 1)
assert(SlackHacks.dbDefaults.profile.infoDisplay.raidStatus.reportDestination == "group",
  "Existing profiles should inherit the previous group-report behavior")
assert(SlackHacks.dbDefaults.profile.infoDisplay.raidStatus.fitToContent,
  "Raid Status should fit to content by default")
local infoOptions = SlackHacks.options.args.infoDisplay.args
assert(infoOptions.charSheet.order < infoOptions.raidStatus.order
  and infoOptions.raidStatus.order < infoOptions.weeklies.order,
  "Raid Status must appear immediately after Char Sheet")
SlackHacks.db.profile.infoDisplay = { enabled = true, raidStatus = { enabled = true, reportDestination = "group" } }
local destination = infoOptions.raidStatus.args.reportDestination
destination.set(nil, "local")
assert(destination.get() == "local" and not destination.disabled(), "Report destination must be configurable")
SlackHacks.db.profile.infoDisplay.enabled = false
assert(destination.disabled(), "Report destination must follow the Info Display master switch")
SlackHacks.db.profile.infoDisplay.enabled = true
local reportCalls = 0
local windowCalls = 0
local raidModuleEnabled = true
--- Report whether the Raid Status module is active.
---@return boolean enabled Module state.
function SlackHacks.RaidStatus:IsEnabled() return raidModuleEnabled end
--- Supplies eligibility for the minimap action tests.
---@return boolean available Whether restrictions allow the module.
function SlackHacks.RaidStatus:IsAvailable() return true end
--- Count immediate minimap report requests.
function SlackHacks.RaidStatus:RequestReport() reportCalls = reportCalls + 1 end
--- Count requests to open the status window.
function SlackHacks.RaidStatus:RequestWindow() windowCalls = windowCalls + 1 end
--- Apply the sizing preference in this fixture.
---@param value boolean Whether automatic sizing is enabled.
function SlackHacks.RaidStatus:SetFitToContent(value)
  SlackHacks.db.profile.infoDisplay.raidStatus.fitToContent = value
end
local fit = infoOptions.raidStatus.args.fitToContent
fit.set(nil, true)
assert(fit.get(), "The Raid Status fit option must be configurable")
SlackHacks.isRetail = function() return true end
SlackHacks.isRetailOrForever = function() return true end
local keyOptions = SlackHacks.options.args.controls.args.keybindings.args
local reportKey = keyOptions.convenienceBinding6Key1
local windowKey = keyOptions.convenienceBinding7Key1
assert(reportKey and reportKey.name == "Report Raid Status - Key 1" and not reportKey.hidden(),
  "Retail options must expose the saved report keybinding")
assert(windowKey and windowKey.name == "Toggle Raid Status Window - Key 1" and not windowKey.hidden(),
  "Retail options must expose the window toggle binding")
local inlineKeys = infoOptions.raidStatus.args.keybindings
assert(inlineKeys.inline and inlineKeys.order > infoOptions.raidStatus.args.checks.order
  and inlineKeys.args.reportKey1.name == "Report Raid Status - Key 1"
  and inlineKeys.args.windowKey2.name == "Toggle Raid Status Window - Key 2",
  "Raid Status options must end with its inline keybindings")
SlackHacks.db.profile.infoDisplay.raidStatus.enabled = false
assert(inlineKeys.args.reportKey1.disabled(), "Inline bindings must be disabled with the module")
SlackHacks.db.profile.infoDisplay.raidStatus.enabled = true
local menu = { buttons = {}, order = {} }
--- Ignore the minimap menu title.
function menu:CreateTitle() end
--- Record a minimap action.
---@param label string Action label.
---@param action function Callback.
function menu:CreateButton(label, action)
  self.buttons[label] = action
  self.order[#self.order + 1] = label
end
--- Ignore minimap checkboxes.
function menu:CreateCheckbox(label) self.order[#self.order + 1] = label end
menuGenerator(AddonCompartmentFrame, menu)
assert(menu.buttons["Report Raid Status"], "Retail minimap menu must offer an immediate report")
assert(menu.order[2] == "Report Bugs" and menu.order[3] == "Report Raid Status",
  "The Raid Status report must appear directly below Report Bugs")
assert(menu.order[4] == "Open Raid Status Window", "The window action must follow the report action")
menu.buttons["Report Raid Status"]()
menu.buttons["Open Raid Status Window"]()
assert(reportCalls == 1, "The minimap action must request a report immediately")
assert(windowCalls == 1, "The minimap action must open the window without reporting")
--- Builds a fresh minimap menu for visibility checks.
---@return table result Captured menu.
local function captureMenu()
  local result = { buttons = {}, order = {}, CreateTitle = menu.CreateTitle, CreateButton = menu.CreateButton,
    CreateCheckbox = menu.CreateCheckbox }
  menuGenerator(AddonCompartmentFrame, result)
  return result
end
raidModuleEnabled = false
assert(not captureMenu().buttons["Report Raid Status"], "A disabled module must hide its report")
assert(not captureMenu().buttons["Open Raid Status Window"], "A disabled module must hide its window action")
raidModuleEnabled = true
SlackHacks.db.profile.infoDisplay.raidStatus.enabled = false
assert(not captureMenu().buttons["Report Raid Status"], "A disabled Raid Status preference must hide its report")
assert(not captureMenu().buttons["Open Raid Status Window"], "A disabled preference must hide the window action")
SlackHacks.db.profile.infoDisplay.raidStatus.enabled = true
SlackHacks.db.profile.infoDisplay.enabled = false
assert(not captureMenu().buttons["Report Raid Status"], "A disabled Info Display must hide the report")
assert(not captureMenu().buttons["Open Raid Status Window"], "A disabled Info Display must hide the window action")
SlackHacks.db.profile.infoDisplay.enabled = true
SlackHacks.isRetail = function() return false end
local unsupportedMenu = captureMenu()
assert(not unsupportedMenu.buttons["Report Raid Status"], "The report must be hidden on unsupported clients")
assert(not unsupportedMenu.buttons["Open Raid Status Window"], "The window action must be hidden on unsupported clients")
assert(reportKey.hidden() and windowKey.hidden(), "Retail-only keys must be hidden on unsupported clients")
local oldMenuUtil, oldCreateFrame, oldEasyMenu = MenuUtil, CreateFrame, EasyMenu
local legacyItems
SlackHacks.isRetail = function() return true end
MenuUtil = nil
--- Supplies the legacy dropdown frame.
---@return table frame Dropdown stub.
function CreateFrame() return {} end
--- Captures legacy dropdown items.
---@param items table Menu entries.
function EasyMenu(items) legacyItems = items end
callbacks.AddonCompartmentFunc("SlackHacks", "RightButton")
assert(legacyItems[3].text == "Report Bugs" and legacyItems[4].text == "Report Raid Status",
  "The legacy menu must place the report directly below Report Bugs")
assert(legacyItems[5].text == "Open Raid Status Window", "The legacy window action must follow the report")
for _, item in ipairs(legacyItems) do
  if item.text == "Report Raid Status" then item.func() end
  if item.text == "Open Raid Status Window" then item.func() end
end
assert(reportCalls == 2, "The legacy minimap menu must expose the same immediate report")
assert(windowCalls == 2, "The legacy minimap menu must expose the window action")
raidModuleEnabled = false
callbacks.AddonCompartmentFunc("SlackHacks", "RightButton")
for _, item in ipairs(legacyItems) do
  assert(item.text ~= "Report Raid Status" and item.text ~= "Open Raid Status Window",
    "The legacy menu must hide both actions when disabled")
end
raidModuleEnabled = true
MenuUtil, CreateFrame, EasyMenu = oldMenuUtil, oldCreateFrame, oldEasyMenu
SlackHacks.isRetail = function() return false end
local menuButton = {}
callbacks.AddonCompartmentFuncOnEnter("SlackHacks", menuButton)
assert(GameTooltip.owner == menuButton and GameTooltip.shown)
assert(GameTooltip.lines[1] == "SlackHacks v35")
assert(GameTooltip.lines[3] == "You have 1 un-reported error in SlackHacks.")
callbacks.AddonCompartmentFuncOnLeave("SlackHacks", menuButton)
assert(not GameTooltip.shown)

local broker
local ldb = {}
--- Capture the broker handlers for regression checks.
---@param name string
---@param object table
---@return table
function ldb:NewDataObject(name, object) broker = object; return object end
local ldbi = {}
--- Report that registration is unnecessary for this handler test.
---@return boolean
function ldbi:IsRegistered() return true end
--- Return the appropriate mock broker library.
---@param name string
---@return table
function LibStub(name) return name == "LibDataBroker-1.1" and ldb or ldbi end
upvalue(SlackHacks.updateMinimapIcon, "initMinimapIcon")()
errors = {}
broker.OnClick(existing, "LeftButton")
assert(openedOptions == 2 and openedErrors == 1)
broker.OnClick(existing, "RightButton")
assert(menuAnchor == existing)
GameTooltip.lines = {}
broker.OnEnter(existing)
assert(GameTooltip.owner == existing and GameTooltip.shown)
assert(GameTooltip.lines[2] == "Left-click: Open options")
broker.OnLeave(existing)
assert(not GameTooltip.shown)
print("Minimap compartment tests passed")
