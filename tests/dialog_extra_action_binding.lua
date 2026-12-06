-- Run with Lua 5.1 from the addon root: lua tests/dialog_extra_action_binding.lua

local module = {}
SlackHacks = setmetatable({ Self = {} }, { __index = _G })
SlackHacks.Self.Dialog = module

--- Return the mocked addon module when Dialog.lua loads.
---@return table
function SlackHacks.Self:NewModule() return module end

local actions, keys, messages, saves = {}, {}, {}, {}
local combat, failedKey, bindingSet = false, nil, 1
local rootEnabled = true
local registeredEvents = {}
--- Report whether the parent addon is enabled.
---@return boolean enabled Addon state.
function SlackHacks.Self:IsEnabled() return rootEnabled end
--- Track addon event subscriptions.
---@param event string Event name.
function SlackHacks.Self:RegisterEvent(event) registeredEvents[event] = true end
--- Remove an addon event subscription.
---@param event string Event name.
function SlackHacks.Self:UnregisterEvent(event) registeredEvents[event] = nil end

--- Return the keys in their current game binding order.
---@param action string
---@return string... keys
function GetBindingKey(action)
  local result = {}
  for _, key in ipairs(keys) do
    if actions[key] == action then result[#result + 1] = key end
  end
  return unpack(result)
end

--- Return a key's saved action, ignoring temporary override bindings.
---@param key string
---@return string action
function GetBindingAction(key) return actions[key] or "" end

--- Change a saved binding unless the test simulates a failure.
---@param key string
---@param action string|nil
---@return boolean|nil success
function SetBinding(key, action)
  if key == failedKey then return nil end
  if not actions[key] and action then keys[#keys + 1] = key end
  actions[key] = action
  return true
end

--- Report whether changes are currently restricted.
---@return boolean
function InCombatLockdown() return combat end

--- Return the active account or character binding set.
---@return number
function GetCurrentBindingSet() return bindingSet end

--- Record which binding set was saved.
---@param set number
function SaveBindings(set) saves[#saves + 1] = set end

--- Capture addon error notifications.
---@param message string
function SlackHacks.prn(message) messages[#messages + 1] = message end

assert(loadfile("Bindings.lua"))()
assert(loadfile("Dialog.lua"))

local EXTRA = "EXTRAACTIONBUTTON1"
--- Read an Extra Action key through the shared binding helper.
---@param slot number
---@return string|nil
local function extraKey(slot) return SlackHacks.getConfiguredBindingKey(EXTRA, slot) end
--- Validate an Extra Action key through the shared binding helper.
---@param slot number
---@param key string|nil
---@param canConfirm boolean
---@return boolean|string
local function validateExtra(slot, key, canConfirm)
  return SlackHacks.validateConfiguredBindingKey(EXTRA, slot, key, canConfirm)
end
--- Set an Extra Action key through the shared binding helper.
---@param slot number
---@param key string|nil
local function setExtra(slot, key) SlackHacks.setConfiguredBindingKey(EXTRA, slot, key) end

assert(extraKey(1) == nil and extraKey(2) == nil)
assert(validateExtra(1, "ALT-E", true) == true)
setExtra(1, "ALT-E")
assert(extraKey(1) == "ALT-E" and saves[#saves] == 1)

bindingSet = 2
setExtra(2, "CTRL-E")
assert(extraKey(2) == "CTRL-E" and saves[#saves] == 2)
assert(type(validateExtra(1, "CTRL-E", true)) == "string")
assert(validateExtra(1, "ALT-E", true) == true)

-- Replacing one key preserves all the other saved bindings, even beyond Blizzard's two displayed slots.
SetBinding("SHIFT-E", EXTRA)
setExtra(1, "F8")
assert(GetBindingAction("ALT-E") == "" and GetBindingAction("F8") == EXTRA)
assert(GetBindingAction("CTRL-E") == EXTRA and GetBindingAction("SHIFT-E") == EXTRA)

-- Existing action conflicts require a dialog; command-line configuration must not overwrite them.
SetBinding("F9", "JUMP")
BINDING_NAME_JUMP = "Jump"
assert(SlackHacks.confirmConfiguredBindingKey(EXTRA, "F9"):find("Jump", 1, true))
assert(type(validateExtra(1, "F9", false)) == "string")
assert(validateExtra(1, "F9", true) == true)
assert(SlackHacks.confirmConfiguredBindingKey(EXTRA, "F8") == nil)
setExtra(1, "F9")
assert(GetBindingAction("F9") == EXTRA and GetBindingAction("CTRL-E") == "")

-- Escape/empty clears only the selected binding; remaining slots may shift up.
local cleared = extraKey(1)
setExtra(1, "")
assert(GetBindingAction(cleared) == "" and extraKey(1) ~= nil)

local savedCount = #saves
combat = true
assert(type(validateExtra(1, "F10", true)) == "string")
setExtra(1, "F10")
assert(GetBindingAction("F10") == "" and #saves == savedCount and #messages == 1)
combat = false

-- Failed assignments and failed removal leave the old and conflicting bindings intact and unsaved.
local old = extraKey(1)
failedKey = "F10"
setExtra(1, "F10")
assert(GetBindingAction(old) == EXTRA and GetBindingAction("F10") == "" and #saves == savedCount)
failedKey = old
SetBinding("F11", "JUMP")
setExtra(1, "F11")
assert(GetBindingAction(old) == EXTRA and GetBindingAction("F11") == "JUMP" and #saves == savedCount)
assert(#messages == 3)

-- Load the real options table and exercise the two controls in their Dialog group.
failedKey = nil
--- Return a version string for the options title.
---@return string
function SlackHacks.getAddonVersion() return "test" end
SlackHacks.Enum = { SelfVendorMode = {
  FLASK = 1, OIL = 2, AUGMENT_RUNES = 3, VANTUS_RUNE = 4, CONSUMABLES = 5, AUGMENTS = 6,
} }
SlackHacks.SELF_VENDOR_MODES = {}
for index = 1, 6 do
  SlackHacks.SELF_VENDOR_MODES[index] = { key = "mode" .. index, name = "Mode", description = "Mode" }
end
SlackHacks.Self.Talents = { MAX_SPECS = 0 }
SlackHacks.MOUNT_ACTIONS = {
  { binding = "SLACKHACKS_GENERAL_MOUNT", name = "General Mount", static = true },
  { binding = "SLACKHACKS_OVERRIDE_FLYING_MOUNT", name = "Override Flyable Mount" },
  { binding = "SLACKHACKS_REPAIR_MOUNT", name = "Repair Mount", static = true },
}
SlackHacks.db = { char = { mounts = { enabled = false } }, profile = { dialog = { enabled = true, questItemButton = false } } }
local retail, forever = false, true
local isOwner = false
--- Report whether the mocked user is Slackwise.
---@return boolean
function SlackHacks.isSlackwise() return isOwner end
--- Reports the mocked Retail client.
---@return boolean
function SlackHacks.isRetail() return retail end
--- Reports the mocked Forever client.
---@return boolean
function SlackHacks.isForever() return forever end
local supported = true
--- Report whether the mocked client supports the quest item button.
---@return boolean
function module:IsQuestItemButtonSupported() return supported end
SlackHacks.Self.RaidStatus = { categories = {} }
SlackHacks.Self.Quests = { filters = {} }
assert(loadfile("Options.lua"))()
local args = SlackHacks.options.args.dialog.args
assert(SlackHacks.options.args.dialog.name == "Dialog" and SlackHacks.options.args.quest == nil)
local quests = SlackHacks.options.args.quests
assert(quests and quests.name == "Quests" and args.quests == nil)
local nextGroup
for _, group in pairs(SlackHacks.options.args) do
  if group.type == "group" and group.order > SlackHacks.options.args.dialog.order
    and (not nextGroup or group.order < nextGroup.order) then
    nextGroup = group
  end
end
assert(nextGroup == quests, "Quests must appear immediately below Dialog in the sidebar")
assert(not quests.hidden())
local mythic = args.autoClickGroup.args.autoClickFirstOptionMythicOnly
local services = args.autoClickGroup.args.autoClickFirstOptionServicesOnly
assert(services.name == "Only when interacting with Service NPC")
assert(services.desc == "Automatically accept-open vendors, the bank, flight paths, and other pointless dialogs automatically.")
assert(services.order > mythic.order and mythic.hidden() and services.hidden == nil)
retail, forever = true, false
assert(quests.hidden())
assert(not mythic.hidden() and services.hidden == nil)
assert(services.disabled())
SlackHacks.db.profile.dialog.autoClickFirstOption = true
assert(not services.disabled())
--- Applies options without invoking unrelated secure UI lifecycle work.
---@param key string Setting name.
---@param value boolean Setting value.
function module:SetOption(key, value) SlackHacks.db.profile.dialog[key] = value end
services.set({}, true)
assert(services.get())
assert(SlackHacks.dbDefaults.profile.dialog.autoClickFirstOptionServicesOnly == false)
assert(SlackHacks.dbDefaults.profile.quest == nil)
local keybindings = SlackHacks.options.args.controls.args.keybindings
local bindingArgs = keybindings.args
assert(not bindingArgs.mountsBinding1Key1.disabled())
assert(bindingArgs.mountsBinding2Key1.disabled())
assert(not bindingArgs.mountsBinding3Key1.disabled())
SlackHacks.db.char.mounts.enabled = true
assert(not bindingArgs.mountsBinding2Key1.disabled())
SlackHacks.db.char.mounts.enabled = false
local extraAction = args.extraActionGroup
local autoAccept = args.autoAcceptGroup
local autoComplete = args.autoCompleteGroup
assert(extraAction.type == "group" and extraAction.inline and extraAction.order > args.dialogKeybindingsGroup.order)
assert(autoAccept.type == "group" and autoAccept.inline and autoAccept.order > extraAction.order)
assert(autoComplete.type == "group" and autoComplete.inline and autoComplete.order > autoAccept.order)
for key, option in pairs(args) do
  if key ~= "autoAcceptGroup" and key ~= "autoCompleteGroup" then
    assert(option.order < autoAccept.order)
  end
end
assert(extraAction.args.questItemButton.type == "toggle")
assert(extraAction.args.extraActionKey1.type == "keybinding" and extraAction.args.extraActionKey2.type == "keybinding")
assert(autoAccept.args.autoAccept.type == "toggle")
assert(autoAccept.args.autoAcceptKey1.type == "keybinding" and autoAccept.args.autoAcceptKey2.type == "keybinding")
assert(autoComplete.args.autoComplete.type == "toggle")
assert(autoComplete.args.autoCompleteKey1.type == "keybinding" and autoComplete.args.autoCompleteKey2.type == "keybinding")
local questExtraAction = extraAction.args.extraActionKey1
local questAutoAccept = autoAccept.args.autoAcceptKey1
local staticBindings = bindingArgs.convenienceBinding3Key1
assert(staticBindings.hidden == nil)
local first, second = bindingArgs.dialogBinding5Key1, bindingArgs.dialogBinding5Key2
assert(questExtraAction.type == "keybinding" and questAutoAccept.type == "keybinding")
assert(first.type == "keybinding" and second.type == "keybinding")
assert(first.hidden == nil and second.hidden == nil)
assert(not first.disabled() and first.get() == extraKey(1))
SlackHacks.db.profile.dialog.questItemButton = true
assert(first.hidden == nil and second.hidden == nil and not first.disabled())
supported = false
assert(first.hidden == nil and second.hidden == nil)
assert(extraAction.args.questItemButton.hidden() and not questExtraAction.disabled())
supported = true
assert(not extraAction.args.questItemButton.hidden())
SlackHacks.db.profile.dialog.enabled = false
assert(first.disabled())
assert(extraAction.args.questItemButton.disabled() and autoAccept.args.autoAccept.disabled() and autoComplete.args.autoComplete.disabled())
assert(not questAutoAccept.disabled())
SlackHacks.db.profile.dialog.enabled = true
autoAccept.args.autoAccept.set({}, true)
autoComplete.args.autoComplete.set({}, true)
extraAction.args.questItemButton.set({}, false)
assert(autoAccept.args.autoAccept.get() and autoComplete.args.autoComplete.get() and not extraAction.args.questItemButton.get())
combat = true
assert(second.disabled())
combat = false
assert(first.get() == extraKey(1) and second.get() == extraKey(2))
SetBinding("F12", "JUMP")
assert(type(first.validate({ uiType = "cmd" }, "F12")) == "string")
assert(first.validate({ uiType = "dialog" }, "F12") == true)
assert(first.confirm({}, "F12"):find("Jump", 1, true))
second.set({}, "F12")
assert(GetBindingAction("F12") == EXTRA)
questExtraAction.set({}, "CTRL-F12")
assert(GetBindingAction("CTRL-F12") == EXTRA)

local toggle = bindingArgs.dialogBinding2Key1
local toggleAction = "SLACKHACKS_TOGGLE_QUEST_AUTO_ACCEPT"
SlackHacks.db.profile.dialog.enabled = false
assert(not toggle.disabled())
toggle.set({}, "CTRL-Q")
assert(GetBindingAction("CTRL-Q") == toggleAction and toggle.get() == "CTRL-Q")
questAutoAccept.set({}, "CTRL-W")
assert(GetBindingAction("CTRL-W") == toggleAction and questAutoAccept.get() == "CTRL-W")
assert(keybindings.name == "Keybindings")
assert(keybindings.inline ~= true)
assert(args.toggleAllKey1.type == "keybinding" and args.toggleAllKey2.type == "keybinding")
assert(args.autoClickGroup.args.autoClickKey1.type == "keybinding" and args.autoClickGroup.args.autoClickKey2.type == "keybinding")
assert(args.dialogKeybindingsGroup.args.numberKeys.type == "toggle")
assert(bindingArgs.convenienceHeader.type == "header")
assert(bindingArgs.specializationHeader.type == "header")
assert(bindingArgs.bestUseItemsHeader.type == "header")
assert(bindingArgs.dialogHeader.type == "header")
assert(bindingArgs.dialogKeybindingsHeader.type == "header")
assert(bindingArgs.numberKeys.type == "toggle" and bindingArgs.spacebar.type == "toggle")

assert(bindingArgs.convenienceBinding1Key1.type == "keybinding" and bindingArgs.convenienceBinding7Key2.type == "keybinding")
assert(bindingArgs.specializationBinding1Key1.type == "keybinding" and bindingArgs.specializationBinding4Key2.type == "keybinding")
assert(bindingArgs.bestUseItemsBinding1Key1.type == "keybinding" and bindingArgs.bestUseItemsBinding3Key2.type == "keybinding")
assert(bindingArgs.dialogBinding1Key1.type == "keybinding" and bindingArgs.dialogBinding4Key2.type == "keybinding")
assert(SlackHacks.options.args.utilities.args.bestUseItemBindings == nil)
local convenienceActions = {
  "SLACKHACKS_RELOADUI", "SLACKHACKS_RESTART_SOUND", "SLACKHACKS_SETBINDINGS",
  "SLACKHACKS_OPTIONS", "SLACKHACKS_LISTVIEW_BAG", "SLACKHACKS_RAID_STATUS_REPORT", "SLACKHACKS_RAID_STATUS_WINDOW",
  "SLACKHACKS_QUICK_KEYBIND_MODE", "SLACKHACKS_CLICK_CASTING"
}
local specializationActions = {
  "SLACKHACKS_SWITCH_SPEC_1", "SLACKHACKS_SWITCH_SPEC_2", "SLACKHACKS_SWITCH_SPEC_3", "SLACKHACKS_SWITCH_SPEC_4",
}
local bestActions = { "SLACKHACKS_BEST_HEALING_POTION", "SLACKHACKS_BEST_MANA_POTION", "SLACKHACKS_BEST_BANDAGE" }
local questActions = {
  "SLACKHACKS_TOGGLE_QUEST_ALL_AUTOMATION", "SLACKHACKS_TOGGLE_QUEST_AUTO_ACCEPT",
  "SLACKHACKS_TOGGLE_QUEST_AUTO_COMPLETE", "SLACKHACKS_TOGGLE_QUEST_AUTO_CLICK_FIRST_OPTION",
}
for _, group in ipairs({
  { "convenienceBinding", convenienceActions },
  { "specializationBinding", specializationActions },
  { "bestUseItemsBinding", bestActions },
  { "combatBinding", { "SLACKHACKS_ASSIST_TANK" } },
  { "dialogBinding", questActions }
}) do
  for index, action in ipairs(group[2]) do
    for slot = 1, 2 do
      local key = "TEST-" .. action .. "-" .. slot
      local control = bindingArgs[group[1] .. index .. "Key" .. slot]
      control.set({}, key)
      assert(GetBindingAction(key) == action)
      SetBinding(key)
    end
  end
end
bindingArgs.convenienceBinding1Key1.set({}, "F5")
assert(GetBindingAction("F5") == "SLACKHACKS_RELOADUI")
bindingArgs.bestUseItemsBinding1Key1.set({}, "F6")
assert(GetBindingAction("F6") == "SLACKHACKS_BEST_HEALING_POTION")
assert(bindingArgs.bestUseItemsBinding1Key1.get() == "F6")
assert(type(bindingArgs.bestUseItemsBinding2Key1.validate({ uiType = "cmd" }, "F6")) == "string")
assert(bindingArgs.bestUseItemsBinding2Key1.confirm({}, "F6"):find("Use Best Healing Potion", 1, true))

-- Override refreshes react to external binding changes but not their own UPDATE_BINDINGS events.
SlackHacks.BEST_ITEMS = {
  healing = { BINDING_NAME = "SLACKHACKS_BEST_HEALING_POTION", [100] = 100 },
  mana = { BINDING_NAME = "SLACKHACKS_BEST_MANA_POTION", [200] = 200 },
}
local refreshes, overrides, itemScans, excludedItem = 0, {}, 0, nil
SlackHacks.Self.itemBindingFrame = {}
--- Count resets and simulate the update event triggered by changing overrides.
function ClearOverrideBindings()
  refreshes = refreshes + 1
  assert(refreshes < 15, "Override binding refresh loop")
  overrides = {}
  SlackHacks.refreshBestItemBindingsOnChange()
end
--- Capture the override binding that would use the best available item.
---@param _ table
---@param priority boolean
---@param key string
---@param item string
function SetOverrideBindingItem(_, priority, key, item)
  assert(priority)
  overrides[key] = item
  SlackHacks.refreshBestItemBindingsOnChange()
end
--- Return the mock item map's keys.
---@param map table
---@return table
function SlackHacks.keys(map)
  local result = {}
  for key in pairs(map) do result[#result + 1] = key end
  return result
end
--- Find the mocked available item associated with an item map.
---@param ids table
---@return table
function SlackHacks.findItemsByItemIDs(ids)
  itemScans = itemScans + 1
  local result = {}
  for _, id in ipairs(ids) do
    if type(id) == "number" and id ~= excludedItem then
      result[#result + 1] = { itemID = id, stackCount = 1 }
    end
  end
  return result
end
--- Group mocked items by the strength selected by the real binding logic.
---@param items table
---@param selector function
---@return table
function SlackHacks.groupBy(items, selector)
  local result = {}
  for _, item in ipairs(items) do
    local strength, value = selector(item)
    result[strength] = result[strength] or {}
    table.insert(result[strength], value)
  end
  return result
end
--- Find the highest mocked item strength.
---@param items table
---@return number|nil
function SlackHacks.findLargestIndex(items)
  local largest
  for value in pairs(items) do if not largest or value > largest then largest = value end end
  return largest
end
--- Disable debug-only item logging in this test.
---@return boolean
function SlackHacks.isDebugging() return false end
--- Accept normal diagnostic messages.
function SlackHacks.log() end
--- Return a dummy item name for binding diagnostics.
---@param id number
---@return string
C_Item = { GetItemNameByID = function(id) return tostring(id) end }
SlackHacks.bindBestUseItems()
assert(refreshes == 1 and overrides.F6 == "item:100" and itemScans == 1,
  "Unbound best-item actions must not scan bags")
assert(registeredEvents.BAG_UPDATE_DELAYED, "Bound best-item actions must listen for inventory updates")
local beforeUnchanged = itemScans
SlackHacks.bindBestUseItems()
assert(refreshes == 1 and itemScans == beforeUnchanged + 1 and overrides.F6 == "item:100",
  "An unrelated bag update must not clear and rebuild unchanged overrides")
SlackHacks.refreshBestItemBindingsOnChange()
assert(refreshes == 1)
SetBinding("F7", "SLACKHACKS_BEST_MANA_POTION")
local beforeTwoKeys = itemScans
SlackHacks.refreshBestItemBindingsOnChange()
assert(refreshes == 2 and overrides.F6 == "item:100" and overrides.F7 == "item:200"
  and itemScans == beforeTwoKeys + 1, "Multiple bound categories must share a single bag scan")
SetBinding("F7")
SlackHacks.refreshBestItemBindingsOnChange()
assert(refreshes == 3 and overrides.F6 == "item:100" and overrides.F7 == nil)

local pending = {}
--- Capture work deferred until combat ends.
---@param callback function
function SlackHacks.runAfterCombat(callback) pending[#pending + 1] = callback end
combat = true
SetBinding("F7", "SLACKHACKS_BEST_MANA_POTION")
SlackHacks.refreshBestItemBindingsOnChange()
SlackHacks.refreshBestItemBindingsOnChange()
SlackHacks.bindBestUseItems()
assert(#pending == 1 and refreshes == 3)
combat = false
pending[1]()
assert(refreshes == 4 and overrides.F7 == "item:200")
combat = true
SlackHacks.bindBestUseItems()
assert(#pending == 2)
local scansBeforeDisable = itemScans
rootEnabled, combat = false, false
pending[2]()
assert(itemScans == scansBeforeDisable, "Deferred binding updates must not scan after the addon is disabled")
rootEnabled = true
SetBinding("F6")
SetBinding("F7")
local scansBeforeUnbound = itemScans
SlackHacks.bindBestUseItems()
assert(itemScans == scansBeforeUnbound and not next(overrides),
  "Removing all best-item keys must clear old overrides without scanning bags")
assert(not registeredEvents.BAG_UPDATE_DELAYED, "Unbound best-item actions must not listen for bag updates")
local clearsBeforeUnbound = refreshes
SlackHacks.bindBestUseItems()
assert(refreshes == clearsBeforeUnbound and itemScans == scansBeforeUnbound,
  "Unbound inventory updates must not repeatedly clear override bindings")
SetBinding("F6", "SLACKHACKS_BEST_HEALING_POTION")
SetBinding("F7", "SLACKHACKS_BEST_MANA_POTION")
SlackHacks.bindBestUseItems()

--- Supply the atlas markup needed when Core.lua loads.
---@return string
function CreateAtlasMarkup() return "" end
local mockFindItems = SlackHacks.findItemsByItemIDs
assert(loadfile("Core.lua"))()
do
  local oldContainer, oldSlots, oldGetInfo = C_Container, NUM_BAG_SLOTS, C_Item.GetItemInfo
  local lookups = 0
  NUM_BAG_SLOTS = 0
  C_Container = {
    GetContainerNumSlots = function() return 3 end,
    GetContainerItemInfo = function(_, slot)
      if slot == 1 then return { itemID = 100, hyperlink = "cached" } end
      if slot == 2 then return { itemID = 200, hyperlink = "other" } end
      if slot == 3 then return { itemID = 101, hyperlink = "uncached" } end
    end,
  }
  --- Count item metadata requests for matching items only.
  ---@param itemLink string Item hyperlink.
  ---@return string|nil name Available item name.
  function C_Item.GetItemInfo(itemLink)
    lookups = lookups + 1
    if itemLink == "cached" then return "Available" end
  end
  local found = SlackHacks.findItemsByItemIDs({ 100, 101 })
  assert(#found == 1 and found[1].itemID == 100 and lookups == 2,
    "Item searches must skip unrelated metadata while retaining the existing cache-availability check")
  C_Container, NUM_BAG_SLOTS, C_Item.GetItemInfo = oldContainer, oldSlots, oldGetInfo
end
SlackHacks.findItemsByItemIDs = mockFindItems
SlackHacks.stopBestItemBagUpdates()
--- Avoid unrelated bag UI initialization in this test.
function SlackHacks.initBagsFrameHiding() end
SlackHacks.Self:OnEnable()
assert(registeredEvents.UPDATE_BINDINGS and overrides.F6 == "item:100" and overrides.F7 == "item:200",
  "Re-enabling must refresh best-item bindings")
SetBinding("F8", "SLACKHACKS_BEST_MANA_POTION")
SlackHacks.Self:UPDATE_BINDINGS()
assert(refreshes == 7 and overrides.F8 == "item:200")
combat = true
SetBinding("F6")
SetBinding("F7")
SetBinding("F8")
SlackHacks.Self:UPDATE_BINDINGS()
assert(not registeredEvents.BAG_UPDATE_DELAYED, "Removing all keys in combat must immediately stop bag listeners")
combat = false
SlackHacks.runAfterCombatActions()
assert(not next(overrides), "Protected override cleanup must still run after combat")
combat = true
SetBinding("F6", "SLACKHACKS_BEST_HEALING_POTION")
SlackHacks.Self:UPDATE_BINDINGS()
assert(registeredEvents.BAG_UPDATE_DELAYED, "Adding a key in combat must restore bag listeners")
combat = false
SlackHacks.runAfterCombatActions()
assert(overrides.F6 == "item:100", "Bound items must refresh after combat")
local beforeItemChange = refreshes
excludedItem = 100
SlackHacks.bindBestUseItems()
assert(refreshes == beforeItemChange + 1 and not overrides.F6,
  "Losing the selected item must clear its override")
excludedItem = nil
SlackHacks.bindBestUseItems()
assert(refreshes == beforeItemChange + 2 and overrides.F6 == "item:100",
  "Regaining the selected item must restore its override")

print("Embedded binding option tests passed")
