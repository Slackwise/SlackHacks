-- Run with Lua 5.1 from the addon root: lua tests/combat_assist_tank.lua

local addon, module = {}, {}
--- Supply the addon without initializing the game UI.
---@return table addon
function addon:NewAddon() return addon end
--- Supply libraries for loading Init.lua.
---@param name string Library name.
---@return table library
function LibStub(name) return addon end
--- Supply unused initialization frames.
---@return table frame
function CreateFrame() return {} end
Enum, StaticPopupDialogs = {}, {}
assert(loadfile("Init.lua"))()

local foreverClient = false
--- Report whether the test is simulating WoW Forever.
---@return boolean forever
function addon.isForever() return foreverClient end
--- Supply unused group-icon markup when Core.lua loads.
---@return string markup
function CreateAtlasMarkup() return "" end
assert(loadfile("Core.lua"))()

--- Copy a plain saved configuration for independent test cases.
---@param value any Original value.
---@return any copy
local function copy(value)
  if type(value) ~= "table" then return value end
  local result = {}
  for key, child in pairs(value) do result[key] = copy(child) end
  return result
end
--- Mimic WoW's table-clear helper.
---@param values table Table to clear.
function wipe(values) for key in pairs(values) do values[key] = nil end end
--- Reject unexpected config resets.
---@param reason string Reset reason.
function addon.resetConfig(reason) error(reason) end
addon.InventoryLog = {}
--- Stub unrelated inventory-log migrations.
function addon.InventoryLog:MigrateProfileSettings() end
--- Stub unrelated inventory-log migrations.
function addon.InventoryLog:MigrateCharacterSettings() end
--- Stub unrelated inventory-log migrations.
function addon.InventoryLog:MigrateRecordingSources() end

for version = 0, 13 do
  local active = { combat = { raiseCastingNameplates = true,
    paladin = { trackHolyShockCharges = true, onlyInCombat = true, x = 42 } },
    nameplates = { raiseCastingNameplates = false } }
  local other = { combat = { raiseCastingNameplates = false,
    assistTankMacro = { enabled = true, macroName = "KEEP" } } }
  local enabledDefault = { combat = { assistTankMacro = { enabled = true } } }
  local disabledDefault = { combat = { assistTankMacro = { enabled = false } } }
  local detached = { combat = { raiseCastingNameplates = true } }
  addon.db = { global = { configVersion = version },
    profiles = { Default = active, Other = other, EnabledDefault = enabledDefault, DisabledDefault = disabledDefault },
    profile = detached }
  addon.migrateConfig()
  -- Enabled profiles keep the macro on their bars; others adopt the new @TANK default.
  assert(enabledDefault.combat.assistTankMacro.macroName == "ASSIST_TANK")
  assert(disabledDefault.combat.assistTankMacro.macroName == nil)
  assert(addon.db.global.configVersion == 21 and addon.CONFIG_VERSION_RELEASES[14] == 28
    and addon.CONFIG_VERSION_RELEASES[17] == 35 and addon.CONFIG_VERSION_RELEASES[21] == 56)
  assert(active.nameplates.raiseCastingNameplates and detached.nameplates.raiseCastingNameplates)
  assert(active.nameplates.enabled and detached.nameplates.enabled)
  assert(other.nameplates.raiseCastingNameplates == false)
  assert(active.combat.raiseCastingNameplates == nil)
  assert(active.combat.paladin.trackHolyShockCharges and active.combat.paladin.x == 42)
  assert(other.combat.assistTankMacro.macroName == "KEEP" and other.combat.assistTankMacro.enabled)
  addon.CONFIG_MIGRATIONS[14]()
  assert(active.nameplates.raiseCastingNameplates and other.nameplates.raiseCastingNameplates == false)
end

local preserved = { nameplates = { enabled = true, raiseCastingNameplates = true, highlightEnemies = true } }
local previouslyInactive = { nameplates = { enabled = false, raiseCastingNameplates = true, highlightEnemies = true } }
local castOff = { nameplates = { enabled = false, raiseCastingNameplates = false, highlightEnemies = true } }
local noSettings = {}
local detached = { nameplates = { raiseCastingNameplates = true } }
addon.db = { global = { configVersion = 20 }, profiles = {
  Preserved = preserved, Inactive = previouslyInactive, CastOff = castOff, New = noSettings,
}, profile = detached }
addon.migrateConfig()
assert(addon.db.global.configVersion == 21 and preserved.nameplates.highlightEnemies)
assert(previouslyInactive.nameplates.enabled and not previouslyInactive.nameplates.highlightEnemies)
assert(not castOff.nameplates.enabled and castOff.nameplates.highlightEnemies and not noSettings.nameplates)
assert(detached.nameplates.enabled and detached.nameplates.raiseCastingNameplates)
addon.CONFIG_MIGRATIONS[21]()
assert(previouslyInactive.nameplates.enabled and not previouslyInactive.nameplates.highlightEnemies)

local DEFAULT = "#showtooltip\n/assist [group] TANK\n/startattack"
local FOCUS = "#showtooltip\n/assist [@focus,help,nodead] focus; [group] TANK\n/startattack"
local playerClass = "WARRIOR"
--- Report the class used to select the generated tooltip.
---@return string class
function addon.getClassName() return playerClass end
--- Resolve expected bare tooltip directives for the current class.
---@param commands string Template.
---@return string commands
local function render(commands)
  local name
  if playerClass == "MAGE" then
    name = "Shoot"
  elseif playerClass == "HUNTER" then
    name = "Auto Shot"
  else
    name = "Attack"
  end
  local tooltip = name and (" " .. name) or ""
  return (commands:gsub("#showtooltip\n", "#showtooltip" .. tooltip .. "\n"))
end
--- Substitute a tank's name into a standard template.
---@param commands string Macro template.
---@param name string Tank name.
---@return string body Expanded macro.
local function renderTank(commands, name)
  return (render(commands):gsub("TANK", function() return name end))
end
local p = { enabled = false, macroName = "ASSIST_TANK", macroCommands = DEFAULT,
  useCustomMacro = false, addFocusAssist = false }
local callbacks, events, messages = {}, {}, {}
addon.db = { profile = { combat = { assistTankMacro = p } } }
--- Capture profile callbacks.
---@param event string Callback event.
---@param handler function Handler.
---@param owner table Handler owner.
function addon.db:RegisterCallback(event, handler, owner)
  callbacks[event] = function() handler(owner) end
end
--- Supply the new Combat module.
---@param name string Module name.
---@return table module
function addon:NewModule(name) assert(name == "Combat"); return module end
local moduleEnabled, combat = true, false
--- Report the addon's lifecycle state.
---@return boolean enabled
function module:IsEnabled() return moduleEnabled end
--- Capture registered event handlers.
---@param event string Event name.
---@param handler string|nil Handler method.
function module:RegisterEvent(event, handler) events[event] = handler or event end
--- Remove all event subscriptions.
function module:UnregisterAllEvents() events = {} end
--- Report combat lockdown.
---@return boolean inCombat
function InCombatLockdown() return combat end
--- Capture user-visible notifications.
---@param message string Notification.
function addon.prn(message) messages[#messages + 1] = message end

local grouped, raid, units = false, false, {}
local boundKeys, overrides, clears, afterCombat = {}, {}, 0, {}
--- Return the saved keys for a binding action.
---@param action string Binding action.
---@return string ... keys
function GetBindingKey(action) assert(action == "SLACKHACKS_ASSIST_TANK"); return unpack(boundKeys) end
--- Remove all overrides owned by the Combat module.
function ClearOverrideBindings()
  assert(not combat)
  clears = clears + 1
  overrides = {}
end
--- Record a key redirected to a macro.
---@param _ table Owner frame.
---@param priority boolean Override priority.
---@param key string Bound key.
---@param macro string Macro name.
function SetOverrideBindingMacro(_, priority, key, macro)
  assert(not combat and priority == false)
  overrides[key] = macro
end
--- Queue work until combat ends.
---@param callback function Deferred work.
function addon.runAfterCombat(callback) afterCombat[#afterCombat + 1] = callback end
--- Report group membership.
---@return boolean grouped
function IsInGroup() return grouped end
--- Report raid membership.
---@return boolean raid
function IsInRaid() return raid end
--- Count raid members.
---@return number count
function GetNumGroupMembers() return #units end
--- Count party members other than the player.
---@return number count
function GetNumSubgroupMembers() return #units end
--- Resolve a test unit token.
---@param token string Unit token.
---@return table|nil unit
local function unit(token) return units[tonumber(token:match("%d+$"))] end
local playerRole = "NONE"
--- Report a member's assigned role.
---@param token string Unit token.
---@return string role
function UnitGroupRolesAssigned(token)
  if token == "player" then return playerRole end
  return unit(token).role
end
--- Identify the player in a raid roster.
---@param token string Unit token.
---@param other string Comparison token.
---@return boolean same
function UnitIsUnit(token, other) return unit(token).player or false end
--- Reject connection checks; group membership alone determines tank eligibility.
---@param token string Unit token.
function UnitIsConnected(token) error("Tank selection must not check connection status") end
--- Return a tank's name and realm.
---@param token string Unit token.
---@return string|nil name
---@return string|nil realm
function UnitFullName(token) return unit(token).name, unit(token).realm end

MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS = 120, 3
local accountCapacity, characterCapacity = 120, 3
local account = { { name = "ASSIST_TANK", body = "/say account untouched", icon = 1 } }
local macros, creates, edits, fail, truncate = {}, 0, 0, false, false
local resolvedIcon
--- Report account and character macro counts.
---@return number accountCount
---@return number characterCount
function GetNumMacros() return #account, #macros end
--- Read a macro by its account/character slot.
---@param index number Macro index.
---@return string|nil name
---@return number|nil icon
---@return string|nil body
function GetMacroInfo(index)
  local macro = index > accountCapacity and macros[index - accountCapacity] or account[index]
  if macro then return macro.name, resolvedIcon or macro.icon, macro.body end
end
--- Create a character macro, simulating API errors and truncation.
---@param name string Macro name.
---@param icon number|string Icon ID or texture name.
---@param body string Macro body.
---@param perCharacter boolean Character-only flag.
---@return number index
function CreateMacro(name, icon, body, perCharacter)
  assert(not combat and perCharacter and #macros < characterCapacity)
  if fail then error("simulated macro error") end
  creates = creates + 1
  macros[#macros + 1] = { name = name, icon = icon, body = truncate and body:sub(1, 10) or body }
  return accountCapacity + #macros
end
--- Edit only a character macro, simulating API errors.
---@param index number Character macro index.
---@param name string Macro name.
---@param icon number|string Icon ID or texture name.
---@param body string Macro body.
---@return number index
function EditMacro(index, name, icon, body)
  assert(not combat and index > accountCapacity)
  if fail then error("simulated macro error") end
  edits = edits + 1
  macros[index - accountCapacity] = { name = name, icon = icon, body = body }
  return index
end

assert(loadfile("Combat.lua"))()
module:OnInitialize()
module:OnEnable()
assert(next(events) == nil)
assert(creates == 0 and module:GetCommands() == DEFAULT)
boundKeys = { "CTRL-E" }
module:UpdateBinding()
assert(next(overrides) == nil) -- The binding does nothing until the feature is enabled.
module:SetOption("enabled", true)
for _, event in ipairs({ "GROUP_JOINED", "GROUP_LEFT", "GROUP_ROSTER_UPDATE", "PLAYER_ROLES_ASSIGNED",
  "ROLE_CHANGED_INFORM", "UNIT_NAME_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do assert(events[event]) end
assert(not events.UNIT_CONNECTION)
assert(events.UPDATE_BINDINGS == "UpdateBinding")
assert(overrides["CTRL-E"] == "ASSIST_TANK")
local clearCount = clears
module:UpdateBinding()
assert(clears == clearCount) -- Unchanged keys must not rebuild overrides (UPDATE_BINDINGS loop).
boundKeys = { "CTRL-E", "F5" }
module:UpdateBinding()
assert(overrides["CTRL-E"] == "ASSIST_TANK" and overrides.F5 == "ASSIST_TANK")
combat = true
boundKeys = { "F6" }
module:UpdateBinding()
module:UpdateBinding()
assert(#afterCombat == 1 and overrides.F5) -- Overrides are protected during combat.
combat = false
table.remove(afterCombat)()
assert(overrides.F6 == "ASSIST_TANK" and overrides["CTRL-E"] == nil)
p.macroName = "RENAMED"
module:UpdateBinding()
assert(overrides.F6 == "RENAMED") -- Renaming the macro retargets the binding.
p.macroName = "ASSIST_TANK"
combat = true
module:SetOption("enabled", false)
assert(next(events) == nil and overrides.F6 == "RENAMED" and #afterCombat == 1)
combat = false
table.remove(afterCombat)()
assert(next(overrides) == nil and next(events) == nil)
boundKeys = {}
module:UpdateBinding()
module:SetOption("enabled", true)
assert(creates == 1 and macros[1].body == "#showtooltip Attack\n/startattack")
assert(macros[1].icon == "inv_misc_questionmark")
assert(messages[#messages] == "Assist Tank Macro recreated targeting: (no tank/pet)")
-- Event subscriptions follow the setting even when binding and macro changes must wait for combat.
combat = true
module:SetOption("enabled", false)
assert(next(events) == nil)
module:SetOption("enabled", true)
assert(events.GROUP_ROSTER_UPDATE and events.PLAYER_REGEN_ENABLED and #afterCombat == 1)
combat = false
module[events.PLAYER_REGEN_ENABLED](module, "PLAYER_REGEN_ENABLED")
table.remove(afterCombat)()
assert(macros[1].body == "#showtooltip Attack\n/startattack")
for _, class in ipairs({ "MAGE", "PRIEST", "WARLOCK" }) do
  playerClass = class
  module:Refresh()
  local assist = class == "WARLOCK" and "/assist [@pet,exists,nodead] pet\n" or ""
  assert(macros[1].body == "#showtooltip Shoot\n" .. assist .. "/cast !Shoot")
end
playerClass = "HUNTER"
module:Refresh()
assert(macros[1].body == "#showtooltip Auto Shot\n/assist [@pet,exists,nodead] pet\n/startattack")
assert(messages[#messages] == "Assist Tank Macro recreated targeting: Pet")
playerClass = "WARRIOR"
--- Simulate a wand equipped by a character outside the usual wand classes.
---@return number itemID
function GetInventoryItemID() return 123 end
--- Report the equipped item's weapon class and wand subclass.
---@return nil, nil, nil, nil, nil, number, number
function GetItemInfoInstant() return nil, nil, nil, nil, nil, 2, 19 end
module:Refresh()
assert(macros[1].body == "#showtooltip Shoot\n/cast !Shoot")
C_Spell = {
  --- Supply a localized Shoot name.
  ---@param spellID number Spell identifier.
  ---@return string name
  GetSpellName = function(spellID) assert(spellID == 5019); return "Localized Shoot" end,
}
module:Refresh()
assert(macros[1].body == "#showtooltip Localized Shoot\n/cast !Localized Shoot")
C_Spell, GetInventoryItemID, GetItemInfoInstant = nil, nil, nil
macros[1].icon = 1
module:SaveMacro()
assert(macros[1].body == "#showtooltip Attack\n/startattack" and macros[1].icon == "inv_misc_questionmark")
assert(macros[1].name == "ASSIST_TANK" and account[1].body == "/say account untouched")
grouped, playerRole = true, "TANK"
module:SetOption("tankMarkSkull", true)
assert(macros[1].body == "#showtooltip Attack\n/tm 8\n/startattack")
assert(messages[#messages] == "Assist Tank Macro recreated targeting: Skull")
module:SetOption("tankMarkSkull", false)
assert(macros[1].body == "#showtooltip Attack\n/startattack")
module:SetOption("tankMarkSkull", true)
playerRole = "DAMAGER"
module:Refresh()
assert(macros[1].body == "#showtooltip Attack\n/startattack") -- Only tanks mark targets.
playerRole = "TANK"
units = { { name = "OffTank", role = "TANK" } }
module:Refresh()
assert(macros[1].body == renderTank(DEFAULT, "OffTank")) -- Another tank is still assisted.
grouped, playerRole, units = false, "NONE", {}
module:SetOption("tankMarkSkull", nil)
grouped = true
units = { { name = "Tank", role = "TANK" } }
module:SetOption("enabled", true)
assert(creates == 1 and macros[1].name == "ASSIST_TANK")
assert(macros[1].body == renderTank(DEFAULT, "Tank"))

-- A friendly current target has priority over the tank, focus, and pet fallback.
module:SetOption("assistCurrentTarget", true)
assert(module:GetDraft("macroCommands") == "#showtooltip\n/assist [@target,help] target; [group] TANK\n/startattack")
assert(macros[1].body == "#showtooltip Attack\n/assist [@target,help] target; [group] Tank\n/startattack")
module:SetOption("addFocusAssist", true)
assert(macros[1].body == "#showtooltip Attack\n/assist [@target,help] target; [@focus,help,nodead] focus; [group] Tank\n/startattack")
module:SetOption("useCustomMacro", true)
assert(macros[1].body == renderTank(DEFAULT, "Tank")) -- Custom commands are never rewritten.
module:SetOption("useCustomMacro", false)
units = {}
playerClass = "HUNTER"
module:Refresh()
assert(macros[1].body == "#showtooltip Auto Shot\n/assist [@target,help] target; [@pet,exists,nodead] pet\n/startattack")
playerClass = "WARRIOR"
module:Refresh()
assert(macros[1].body == "#showtooltip Attack\n/assist [@target,help] target\n/startattack")
playerRole = "TANK"
module:SetOption("tankMarkSkull", true)
assert(macros[1].body == "#showtooltip Attack\n/assist [@target,help] target\n/tm 8\n/startattack")
combat = true
module:SetOption("assistCurrentTarget", false)
assert(macros[1].body:find("[@target,help]", 1, true))
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == "#showtooltip Attack\n/tm 8\n/startattack")
playerRole, units = "NONE", { { name = "Tank", role = "TANK" } }
module:SetOption("tankMarkSkull", nil)
module:SetOption("addFocusAssist", false)
assert(macros[1].body == renderTank(DEFAULT, "Tank"))

for _, class in ipairs({ "HUNTER", "WARLOCK" }) do
  playerClass = class
  module:Refresh()
  assert(macros[1].body:find("/assist [group] Tank", 1, true))
  assert(not macros[1].body:find("[group,exists,nodead]", 1, true))
  assert(not macros[1].body:find("@pet", 1, true))
end
playerClass = "WARRIOR"
module:Refresh()
macros[1].icon = 999
local iconEdits = edits
module:SaveMacro()
assert(edits == iconEdits + 1 and macros[1].icon == "inv_misc_questionmark")
resolvedIcon = 132220
local previousMessages = #messages
assert(module:SaveMacro())
assert(messages[#messages] == "Assist Tank Macro recreated targeting: Tank")
assert(#messages == previousMessages + 1)
local resolvedEdits = edits
module:Refresh()
assert(edits == resolvedEdits and #messages == previousMessages + 1)
resolvedIcon = nil
assert(account[1].body == "/say account untouched")
module:Refresh()
local unchangedEdits = edits
module:Refresh()
assert(creates == 1 and edits == unchangedEdits)
units[1] = { name = "Other", realm = "Other Realm", role = "TANK" }
module[events.ROLE_CHANGED_INFORM](module)
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm") and edits == unchangedEdits + 1)

-- Role assignment events refresh the macro using the current roster.
units[1].role = "DAMAGER"
module[events.ROLE_CHANGED_INFORM](module, "ROLE_CHANGED_INFORM")
assert(macros[1].body == "#showtooltip Attack\n/startattack")
units[1].role = "TANK"
module[events.PLAYER_ROLES_ASSIGNED](module, "PLAYER_ROLES_ASSIGNED")
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm"))

-- A role event in combat queues a protected macro update.
units[1].role = "DAMAGER"
module[events.PLAYER_ROLES_ASSIGNED](module, "PLAYER_ROLES_ASSIGNED")
assert(macros[1].body == "#showtooltip Attack\n/startattack")
units[1].role = "TANK"
combat = true
module[events.PLAYER_ROLES_ASSIGNED](module, "PLAYER_ROLES_ASSIGNED")
assert(macros[1].body == "#showtooltip Attack\n/startattack")
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm"))

-- A late name update triggers the same refresh; unrelated unit names do not.
units[1].name = nil
module[events.GROUP_ROSTER_UPDATE](module, "GROUP_ROSTER_UPDATE")
assert(macros[1].body == "#showtooltip Attack\n/startattack")
units[1].name = "Other"
module:UNIT_NAME_UPDATE("UNIT_NAME_UPDATE", "target")
assert(macros[1].body == "#showtooltip Attack\n/startattack")
module:UNIT_NAME_UPDATE("UNIT_NAME_UPDATE", "party1")
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm"))

-- A disconnected tank remains selected while in the group, even when another tank is available.
units[1].connected = false
units[2] = { name = "Backup", role = "TANK" }
local previousEdits = edits
module[events.GROUP_ROSTER_UPDATE](module, "GROUP_ROSTER_UPDATE")
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm") and edits == previousEdits)
combat = true
module[events.GROUP_ROSTER_UPDATE](module, "GROUP_ROSTER_UPDATE")
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm") and edits == previousEdits)
units = { units[2] }
module[events.GROUP_ROSTER_UPDATE](module, "GROUP_ROSTER_UPDATE")
assert(macros[1].body == renderTank(DEFAULT, "Backup"))
units = { { name = "Other", realm = "Other Realm", role = "TANK" } }
module[events.GROUP_ROSTER_UPDATE](module, "GROUP_ROSTER_UPDATE")

-- Events in combat defer the write and resolve the current roster after combat.
combat = true
units[1].role = "DAMAGER"
module[events.ROLE_CHANGED_INFORM](module, "ROLE_CHANGED_INFORM")
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm"))
units[1] = { name = "NewTank", role = "TANK" }
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm"))
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == renderTank(DEFAULT, "NewTank"))
units[1] = { name = "Other", realm = "Other Realm", role = "TANK" }
module:Refresh()

-- Role and roster events must not reactivate the feature after it is disabled.
module[events.GROUP_ROSTER_UPDATE](module, "GROUP_ROSTER_UPDATE")
module:SetOption("enabled", false)
local disabledBody = macros[1].body
units[1].name = "Ignored"
assert(not events.GROUP_ROSTER_UPDATE)
assert(macros[1].body == disabledBody)
units[1].name = "Other"
module:SetOption("enabled", true)
foreverClient = true
module:Refresh()
assert(macros[1].body == renderTank(DEFAULT, "Other Other Realm"))
assert(messages[#messages] == "Assist Tank Macro recreated targeting: Other Other Realm")
foreverClient = false
module:Refresh()
assert(macros[1].body == renderTank(DEFAULT, "Other-OtherRealm"))
module:SetOption("addFocusAssist", true)
assert(module:GetCommands() == FOCUS and macros[1].body == renderTank(FOCUS, "Other-OtherRealm"))
assert(messages[#messages] == "Assist Tank Macro recreated targeting: Other-OtherRealm")
module:SetOption("useCustomMacro", true)
module:SetDraft("macroCommands", "/assist TANK\n/target TANK")
local before = macros[1].body
module:Refresh()
assert(macros[1].body == "/assist Other-OtherRealm\n/target Other-OtherRealm")
assert(module:SaveMacro())
assert(macros[1].body == "/assist Other-OtherRealm\n/target Other-OtherRealm")
assert(p.macroCommands == "/assist TANK\n/target TANK")
module:SetDraft("macroCommands", "#showtooltip Custom Spell\n/assist TANK\n/startattack")
assert(macros[1].body == "#showtooltip Custom Spell\n/assist Other-OtherRealm\n/startattack")
module:SetDraft("macroCommands", "/assist TANK\n/target TANK")

-- Validate exact boundaries before and after name substitution, without saving rejected drafts.
assert(module:ValidateMacro("OK", "TANK" .. string.rep("x", 251), "Tank") == true)
assert(type(module:ValidateMacro("OK", "TANK" .. string.rep("x", 252))) == "string")
assert(type(module:ValidateMacro("OK", "TANK" .. string.rep("x", 251), "Longer")) == "string")
assert(type(module:ValidateMacro("OK", "TANK TANK" .. string.rep("x", 244), "Longer")) == "string")
assert(module:ValidateMacro("OK", "TANK" .. string.rep("\195\169", 125) .. "x", "Tank") == true)
assert(type(module:ValidateMacro("OK", "TANK" .. string.rep("\195\169", 126))) == "string")
assert(type(module:ValidateMacro("", DEFAULT)) == "string")
assert(type(module:ValidateMacro(string.rep("x", 17), DEFAULT)) == "string")
assert(type(module:ValidateMacro("line\nbreak", DEFAULT)) == "string")
module:SetDraft("macroCommands", "/assist focus")
before = macros[1].body
assert(not module:SaveMacro() and macros[1].body == before and p.macroCommands:find("TANK"))
module:SetDraft("macroCommands", "TANK" .. string.rep("x", 251))
assert(not module:SaveMacro() and macros[1].body == before)
module:ResetCommands()
assert(module:GetDraft("macroCommands") == FOCUS and macros[1].body == renderTank(FOCUS, "Other-OtherRealm"))
assert(module:SaveMacro() and macros[1].body == renderTank(FOCUS, "Other-OtherRealm"))
module:SetOption("useCustomMacro", false)

-- Combat changes coalesce and resolve the latest tank, not a stale event's name.
combat = true
units[1].name = "CombatTank"
before = macros[1].body
module:Refresh()
module:SaveMacro()
module:SetOption("useCustomMacro", true)
module:SetDraft("macroCommands", "/assist TANK\n/startattack")
assert(p.macroCommands == "/assist TANK\n/startattack")
assert(macros[1].body == before)
units[1].name = "Latest"
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == "/assist Latest-OtherRealm\n/startattack")
module:SetOption("useCustomMacro", false)
assert(macros[1].body == renderTank(FOCUS, "Latest-OtherRealm"))
combat = true
units[1].name = "Disabled"
module:Refresh()
module:SetOption("enabled", false)
before = macros[1].body
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == before)
module:SetOption("enabled", true)

-- No group/tank uses current-target attack; raid selection skips the player and picks the first other tank.
before = macros[1].body
grouped = false
module:Refresh()
assert(macros[1].body == "#showtooltip Attack\n/startattack")
module:SetOption("useCustomMacro", true)
assert(macros[1].body == "#showtooltip Attack\n/startattack")
module:SetOption("useCustomMacro", false)
grouped, raid = true, true
units = { { player = true, name = "Self", role = "TANK" },
  { name = "Dps", role = "DAMAGER" }, { name = "RaidTank", role = "TANK" } }
module:Refresh()
assert(macros[1].body == renderTank(FOCUS, "RaidTank"))
combat, grouped = true, false
module[events.GROUP_LEFT](module, "GROUP_LEFT")
assert(macros[1].body == renderTank(FOCUS, "RaidTank"))
combat = false
module:PLAYER_REGEN_ENABLED()
assert(macros[1].body == "#showtooltip Attack\n/startattack")
grouped = true
module:Refresh()
assert(macros[1].body == renderTank(FOCUS, "RaidTank"))
units[3].role = "HEALER"
before = macros[1].body
assert(module:SaveMacro() and macros[1].body == "#showtooltip Attack\n/startattack")
units[3].role = "TANK"

-- Renaming creates another character macro; full slots do not prevent editing an existing one.
module:SetDraft("macroName", "SECOND")
assert(#macros == 2 and macros[2].name == "SECOND")
assert(module:SaveMacro() and #macros == 2 and macros[1].name == "ASSIST_TANK")
macros[3] = { name = "FULL", icon = 1, body = "/say full" }
module:SetDraft("macroName", "NO_SLOT")
module:SaveMacro()
assert(#macros == 3 and messages[#messages]:find("No free", 1, true))
module:SetDraft("macroName", "SECOND")
units[3].name = "NewTank"
assert(module:SaveMacro() and macros[2].body == renderTank(FOCUS, "NewTank"))

-- Modern clients expose 30 slots in MacroConsts rather than the legacy globals.
local originalMacros, originalAccount = macros, account
local originalName = p.macroName
MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS = nil, nil
Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = 30 } }
characterCapacity = 30
macros, account = {}, { { name = "@TANK", icon = 1, body = "/say account untouched" } }
for index = 1, 18 do macros[index] = { name = "M" .. index, icon = 1, body = "/say keep" } end
p.macroName = "@TANK"
assert(module:UpdateMacro() and #macros == 19 and macros[19].name == "@TANK")
assert(account[1].body == "/say account untouched")
for index = 20, 30 do macros[index] = { name = "M" .. index, icon = 1, body = "/say keep" } end
macros[19], macros[30] = macros[30], macros[19]
units[3].name = "NewerTank"
module[events.ROLE_CHANGED_INFORM](module, "ROLE_CHANGED_INFORM")
assert(macros[30].body == renderTank(FOCUS, "NewerTank"))
p.macroName = "NO_SLOT"
assert(not module:UpdateMacro() and messages[#messages]:find("No free", 1, true))
assert(account[1].body == "/say account untouched" and #macros == 30)
Constants = nil
assert(not module:UpdateMacro() and messages[#messages]:find("slot limits are unavailable", 1, true))
MAX_ACCOUNT_MACROS, MAX_CHARACTER_MACROS = 120, 3
characterCapacity, macros, account, p.macroName = 3, originalMacros, originalAccount, originalName

fail = true
units[3].name = "ErrorTank"
module:Refresh()
assert(messages[#messages]:find("simulated macro error", 1, true))
local messageCount = #messages
module:Refresh()
assert(#messages == messageCount)
fail = false
macros[3] = nil
truncate = true
module:SetDraft("macroName", "TRUNCATED")
assert(messages[#messages]:find("did not save the complete", 1, true))
macros[3] = nil
module:SaveMacro()
assert(messages[#messages]:find("did not save the complete", 1, true))
truncate = false

-- Profile callbacks reload editor values and cancel updates when the new profile is disabled.
module:SetDraft("macroName", "UNSAVED")
p = copy(p)
p.enabled, p.macroName = false, "PROFILE_TWO"
addon.db.profile = { combat = { assistTankMacro = p } }
callbacks.OnProfileChanged()
assert(module:GetDraft("macroName") == "PROFILE_TWO")
assert(next(events) == nil)
p.enabled = true
callbacks.OnProfileCopied()
assert(events.GROUP_ROSTER_UPDATE and not events.UNIT_CONNECTION)
p.enabled = false
callbacks.OnDatabaseReset()
assert(next(events) == nil)
module:SetDraft("macroName", "DISCARD")
p.macroName = "PROFILE_TWO" -- Simulate the persisted name restored by a profile reset.
callbacks.OnProfileReset()
assert(module:GetDraft("macroName") == "PROFILE_TWO")
module:OnDisable()
assert(next(events) == nil)

-- Load the actual options and decorators, verifying Paladin's nested WIP and tester-only gates.
addon.Talents = { MAX_SPECS = 0 }
addon.Enum.SelfVendorMode = {
  FLASK = 1, OIL = 2, AUGMENT_RUNES = 3, VANTUS_RUNE = 4, CONSUMABLES = 5, AUGMENTS = 6,
}
addon.SELF_VENDOR_MODES = {}
for index = 1, 6 do
  addon.SELF_VENDOR_MODES[index] = { key = "mode" .. index, name = "Mode", description = "Mode" }
end
local retail, tester = true, true
--- Report the test client.
---@return boolean retail
function addon.isRetail() return retail end
--- Report the current tester gate.
---@return boolean tester
function addon.isSlackwise() return tester end
--- Supply a version for the options heading.
---@return string version
function addon.getAddonVersion() return "28" end
SlackHacks.RaidStatus = { categories = {} }
SlackHacks.Quests = { filters = {} }
SlackHacks.MOUNT_ACTIONS = {}
assert(loadfile("Options.lua"))()
assert(addon.dbDefaults.profile.combat.raiseCastingNameplates == nil)
assert(addon.dbDefaults.profile.nameplates.raiseCastingNameplates == false)
assert(addon.dbDefaults.profile.combat.assistTankMacro.enabled == false)
assert(addon.dbDefaults.profile.combat.assistTankMacro.assistCurrentTarget == false)
assert(addon.dbDefaults.profile.combat.assistTankMacro.macroCommands == DEFAULT)
assert(addon.dbDefaults.profile.combat.assistTankMacro.macroName == "@TANK")
assert(addon.options.args.nameplates.args.paladin == nil)
local group = addon.options.args.combat.args.assistTankMacro
assert(group.args.enabled.order < group.args.addFocusAssist.order
  and group.args.addFocusAssist.order < group.args.macroName.order)
local customGroup = group.args.customMacro
local custom = customGroup.args
assert(customGroup.name == "Custom Macro" and customGroup.type == "group" and customGroup.inline)
assert(group.args.useCustomMacro == nil and group.args.macroCommands == nil)
assert(group.get({ "macroName" }) == "PROFILE_TWO")
assert(custom.macroCommands.multiline == 5 and custom.macroCommands.disabled())
assert(custom.resetCommands.disabled() and custom.saveMacro.disabled())
assert(not group.args.addFocusAssist.disabled())
assert(group.args.assistCurrentTarget.name == "Assist Current Target Over Tank")
assert(group.args.assistCurrentTarget.desc == "If you have a current friendly target, assist them instead of the tank.")
assert(not group.args.assistCurrentTarget.disabled())
assert(addon.dbDefaults.profile.combat.assistTankMacro.tankMarkSkull == true)
assert(group.args.addFocusAssist.order < group.args.tankMarkSkull.order
  and group.args.tankMarkSkull.order < group.args.macroName.order)
assert(group.args.tankMarkSkull.name:find("UI-RaidTargetingIcon_8", 1, true))
assert(group.args.assistTankKey1.type == "keybinding" and group.args.assistTankKey2.type == "keybinding")
assert(group.args.enabled.order < group.args.assistTankKey1.order
  and group.args.assistTankKey2.order < group.args.addFocusAssist.order)
group.set({ "customMacro", "useCustomMacro" }, true)
assert(not custom.macroCommands.disabled() and group.args.addFocusAssist.disabled())
assert(group.args.assistCurrentTarget.disabled())
assert(not custom.resetCommands.disabled() and not custom.saveMacro.disabled())
group.set({ "customMacro", "macroCommands" }, "/assist TANK")
assert(group.get({ "customMacro", "macroCommands" }) == "/assist TANK")
custom.resetCommands.func()
assert(group.get({ "customMacro", "macroCommands" }) == FOCUS)
custom.saveMacro.func()
assert(p.macroCommands == FOCUS)
group.set({ "customMacro", "useCustomMacro" }, false)
assert(custom.macroCommands.disabled() and custom.resetCommands.disabled() and custom.saveMacro.disabled())
local recreate = group.args.recreateMacroNow
assert(recreate.name == "Recreate Macro Now" and recreate.type == "execute")
assert(group.args.macroName.order < recreate.order and recreate.order < customGroup.order)
assert(recreate.disabled())
p.enabled, grouped = true, false
macros = {}
assert(not recreate.disabled() and not p.useCustomMacro)
recreate.func()
assert(#macros == 1 and macros[1].name == "PROFILE_TWO")
assert(macros[1].body == "#showtooltip Attack\n/startattack" and macros[1].icon == "inv_misc_questionmark")
macros[1].body = "/say outdated"
recreate.func()
assert(macros[1].body == "#showtooltip Attack\n/startattack")

--- Supply the profile options expected during registration.
---@return table options
function addon:GetOptionsTable() return { args = {} } end
--- Report the unrelated custom AceGUI control as already registered.
---@return number version
function addon:GetWidgetVersion() return 1 end
--- Suppress unrelated library/UI registration.
function addon:RegisterOptionsTable() end
--- Supply a mock Settings category.
---@return table category
function addon:AddToBlizOptions() return {} end
--- Suppress unrelated minimap UI work.
function addon.updateMinimapIcon() end
--- Supply an anonymous test lookup key.
---@return string key
function addon.getBattletag() return "test" end
addon.Utilities = {}
--- Supply the unrelated Utilities options generated during registration.
---@return table options
function addon.Utilities:GetLootContainerOptions() return {} end
addon.Mounts = {}
--- Stub unrelated mount search control registration.
function addon.Mounts:RegisterSearchControl() end
--- Stub unrelated mount situation control registration.
function addon.Mounts:RegisterSituationControls() end
--- Supply unrelated mount options.
---@return table options
function addon.Mounts:GetOptions() return { type = "group", args = {} } end
addon.db.global = { configVersion = 14, addonVersion = "28" }
addon.registerOptions()
local paladin = addon.options.args.combat.args.paladin
assert(paladin.name == "(WIP) Paladin" and paladin.args.wipWarning)
assert(type(paladin.args.trackHolyShockCharges.confirm({}, true)) == "string")
assert(paladin.args.trackHolyShockCharges.confirm({}, false) == nil)
assert(not paladin.hidden())
tester = false
assert(paladin.hidden())
tester, retail = true, false
assert(paladin.hidden())
assert(addon.options.args.combat.name == "Combat" and not group.args.enabled.confirm)
assert(addon.options.args.nameplates.name == "(WIP) Nameplates")

local settings = addon.options.args.nameplates.args
local defaults = addon.dbDefaults.profile.nameplates
assert(not defaults.enabled and not defaults.raiseCastingNameplates and not defaults.highlightEnemies)
addon.db.profile.nameplates = { enabled = false, raiseCastingNameplates = true, highlightEnemies = true,
  colors = { caster = { r = 0.2, g = 0.3, b = 0.4 }, miniboss = { r = 0.4, g = 0.5, b = 0.6 } } }
assert(settings.raiseCastingNameplates.disabled() and settings.resetColors.disabled())
addon.db.profile.nameplates.enabled = true
addon.db.profile.nameplates.highlightEnemies = false
assert(settings.resetColors.disabled())
addon.db.profile.nameplates.highlightEnemies = true
local refreshes = 0
addon.Nameplates = {
  --- Report that the nameplate module is enabled.
  ---@return boolean enabled
  IsEnabled = function() return true end,
  --- Count settings refreshes.
  Refresh = function() refreshes = refreshes + 1 end,
}
assert(not settings.raiseCastingNameplates.disabled() and not settings.resetColors.disabled())
settings.resetColors.func()
local colors = addon.db.profile.nameplates.colors
assert(colors.caster.r == defaults.colors.caster.r and colors.caster.g == defaults.colors.caster.g
  and colors.caster.b == defaults.colors.caster.b and colors.miniboss.r == defaults.colors.miniboss.r
  and colors.miniboss.g == defaults.colors.miniboss.g and colors.miniboss.b == defaults.colors.miniboss.b
  and refreshes == 1)
colors.caster.r = 0.7
assert(defaults.colors.caster.r ~= 0.7)

print("Combat assist macro, migration, and options tests passed")
