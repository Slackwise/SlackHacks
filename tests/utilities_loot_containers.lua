-- Run from the addon root with Lua 5.1: lua tests\utilities_loot_containers.lua
local addon = setmetatable({}, { __index = _G })
SlackHacks, addon.Self = addon, addon
local module = {}
local inventory, opened, messages, frames, timers = {}, {}, {}, {}, {}
local utilityEvents = {}
local now, combat, mounted, casting, cursor, loot, dead = 0, false, false, false, false, 0, false
local enabled, cooldown, refused = true, false, {}
local slotReads, bagReads = 0, {}

--- Supplies the Utilities module.
---@return table module
function addon:NewModule() return module end
--- Reports whether Utilities is enabled.
---@return boolean enabled
function module:IsEnabled() return enabled end
--- Records the Utilities module's AceEvent subscriptions.
---@param event string Event name.
---@param handler string Callback.
function module:RegisterEvent(event, handler) utilityEvents[event] = handler end
--- Removes one Utilities event subscription.
---@param event string Event name.
function module:UnregisterEvent(event) utilityEvents[event] = nil end
--- Supplies client availability for the allowlist.
---@return boolean retail
function addon.isRetail() return true end
--- Keeps unrelated node highlighting inactive.
---@return boolean forever
function addon.isForever() return false end
--- Supplies the current clock.
---@return number time
function GetTime() return now end
--- Reports combat lockdown.
---@return boolean combat
function InCombatLockdown() return combat end
--- Reports whether the player is dead.
---@return boolean dead
function UnitIsDeadOrGhost() return dead end
--- Reports whether the player is mounted.
---@return boolean mounted
function IsMounted() return mounted end
--- Reports an active cast.
---@return string|nil cast
function UnitCastingInfo() return casting and "cast" or nil end
--- Reports no active channel.
function UnitChannelInfo() end
--- Reports an occupied cursor.
---@return string|nil cursorType
function GetCursorInfo() return cursor and "item" or nil end
--- Reports open loot slots.
---@return number slots
function GetNumLootItems() return loot end
--- Captures user-facing failures.
---@param message string Notification.
function addon.prn(message) messages[#messages + 1] = message end

--- Creates a mock event frame.
---@return table frame
function CreateFrame()
  local frame = { events = {}, scripts = {} }
  --- Stores a frame script.
  ---@param script string Script name.
  ---@param callback function Callback.
  function frame:SetScript(script, callback) self.scripts[script] = callback end
  --- Subscribes to an event.
  ---@param event string Event name.
  function frame:RegisterEvent(event) self.events[event] = true end
  --- Clears all subscriptions.
  function frame:UnregisterAllEvents() self.events = {} end
  --- Hides the frame.
  function frame:Hide() self.shown = false end
  --- Shows the frame.
  function frame:Show() self.shown = true end
  --- Reports frame visibility.
  ---@return boolean shown
  function frame:IsShown() return self.shown end
  frames[#frames + 1] = frame
  return frame
end

C_Timer = {
  --- Schedules a cancellable timer.
  ---@param delay number Delay.
  ---@param callback function Callback.
  ---@return table timer
  NewTimer = function(delay, callback)
    local timer = { due = now + (delay == 0 and 0.001 or delay), callback = callback }
    --- Cancels this timer.
    function timer:Cancel() self.cancelled = true end
    timers[#timers + 1] = timer
    return timer
  end,
}

--- Delivers a native event to registered frames.
---@param event string Event name.
---@param ... any Event payload.
local function fire(event, ...)
  for _, frame in ipairs(frames) do
    if frame.events[event] then frame.scripts.OnEvent(frame, event, ...) end
  end
end

--- Runs due timers in chronological order.
---@param seconds number Elapsed time.
local function advance(seconds)
  local target, count = now + seconds, 0
  while true do
    local index, due
    for i, timer in ipairs(timers) do
      if not timer.cancelled and timer.due <= target and (not due or timer.due < due) then
        index, due = i, timer.due
      end
    end
    if not index then break end
    local timer = table.remove(timers, index)
    now = due
    timer.callback()
    count = count + 1
    assert(count < 30000, "Deferred work must not spin")
  end
  now = target
end

NUM_BAG_SLOTS, NUM_TOTAL_EQUIPPED_BAG_SLOTS = 4, 5
C_Container = {
  --- Returns the fixed test capacity and records scanned bags.
  ---@param bag number Bag ID.
  ---@return number slots
  GetContainerNumSlots = function(bag)
    bagReads[bag] = (bagReads[bag] or 0) + 1
    return 24
  end,
  --- Reads one test slot.
  ---@param bag number Bag ID.
  ---@param slot number Slot ID.
  ---@return table|nil info
  GetContainerItemInfo = function(bag, slot)
    slotReads = slotReads + 1
    return inventory[bag] and inventory[bag][slot]
  end,
  --- Returns an optional active cooldown.
  ---@return number start
  ---@return number duration
  GetContainerItemCooldown = function() return now, cooldown and 2 or 0 end,
  --- Records a use and simulates bag consumption unless the server refuses it.
  ---@param bag number Bag ID.
  ---@param slot number Slot ID.
  UseContainerItem = function(bag, slot)
    local info = assert(inventory[bag][slot])
    opened[#opened + 1] = info.itemID
    if refused[info.itemID] then return end
    info.stackCount = info.stackCount - 1
    if info.stackCount == 0 then inventory[bag][slot] = nil end
    fire("BAG_UPDATE", bag)
  end,
}

--- Writes or clears a test slot.
---@param bag number Bag ID.
---@param slot number Slot ID.
---@param itemID number|nil Item ID.
---@param count number|nil Stack size.
---@param locked boolean|nil Item lock state.
local function put(bag, slot, itemID, count, locked)
  inventory[bag] = inventory[bag] or {}
  inventory[bag][slot] = itemID and { itemID = itemID, stackCount = count or 1, isLocked = locked } or nil
end

addon.Enum = { SelfVendorMode = {
  CONSUMABLES = 1, OIL = 4, AUGMENT_RUNES = 5, VANTUS_RUNE = 6, AUGMENTS = 7,
  FLASK = 8, CRIT_FLASK = 9, MASTERY_FLASK = 10, HASTE_FLASK = 11, VERSATILITY_FLASK = 12,
} }
assert(loadfile("StaticData.lua"))()
assert(loadfile("Scheduler.lua"))()
assert(loadfile("Utilities.lua"))()
local settings = { clams = true, holidayRewards = true }
addon.db = { profile = { utilities = { autoOpenLootContainers = settings } } }
module:EnableLootContainerTracking()
local frame = module.lootContainerFrame

--- Starts an isolated empty inventory and drains its initial scan.
local function reset()
  inventory, opened, messages, refused, bagReads = {}, {}, {}, {}, {}
  combat, mounted, casting, cursor, loot, dead, cooldown, enabled = false, false, false, false, 0, false, false, true
  addon.db.profile.utilities.autoOpenLootContainers = settings
  settings.clams, settings.fishing, settings.holidayRewards = true, false, true
  module:ResetLootContainerTracking()
  advance(1)
  slotReads, bagReads = 0, {}
end

reset()
assert(frame.events.BAG_UPDATE and not frame.events.BAG_UPDATE_DELAYED)
assert(not module.lootContainerQueue.head)

-- Existing carried containers are opened on startup; disabled and unknown categories are ignored.
reset()
put(0, 1, 5523, 3)
put(1, 1, 54516)
put(1, 2, 6643)
put(1, 3, 999999)
module:ResetLootContainerTracking()
assert(#opened == 0 and slotReads == 0, "Startup must defer inventory access")
advance(4)
assert(#opened == 4 and inventory[0][1] == nil and inventory[1][1] == nil)
assert(inventory[1][2] and inventory[1][3] and not module.lootContainerQueue.head)

-- Every listed clam is supported, including when moved between bag slots.
for _, itemID in ipairs(module.LootContainers[1].ids) do
  reset()
  put(3, 8, itemID)
  fire("BAG_UPDATE", 3)
  advance(2)
  assert(#opened == 1 and opened[1] == itemID)
end

-- Bag event bursts coalesce and scan only changed carried bags, in bounded chunks.
reset()
put(3, 24, 5523)
fire("BAG_UPDATE", 3)
local scheduled = module.lootContainerQueue.head.timer
fire("BAG_UPDATE", 3)
fire("BAG_UPDATE", -1)
assert(module.lootContainerQueue.head.timer == scheduled and slotReads == 0)
advance(0.1)
assert(#opened == 0 and slotReads <= 12, "One callback must inspect at most twelve slots")
advance(3)
assert(#opened == 1 and not bagReads[0] and not bagReads[1] and not bagReads[2] and not bagReads[4])

-- An update during a scan must trigger a second pass instead of losing the change.
reset()
fire("BAG_UPDATE", 0)
advance(0.1)
put(0, 1, 5523)
fire("BAG_UPDATE", 0)
advance(3)
assert(#opened == 1, "Changes to an already-scanned slot must be revisited")

-- A transient API failure is reported and retried at the same slot.
reset()
put(0, 1, 5523)
local getInfo = C_Container.GetContainerItemInfo
local failed = false
function C_Container.GetContainerItemInfo(bag, slot)
  if not failed then failed = true; error("temporary scan failure") end
  return getInfo(bag, slot)
end
fire("BAG_UPDATE", 0)
advance(4)
C_Container.GetContainerItemInfo = getInfo
assert(#opened == 1 and #messages == 1 and messages[1]:find("temporary scan failure", 1, true))

-- A rejected API call is reported and retried without losing the item.
reset()
put(0, 1, 5523)
local useItem = C_Container.UseContainerItem
failed = false
function C_Container.UseContainerItem(bag, slot)
  if not failed then failed = true; error("temporary use failure") end
  return useItem(bag, slot)
end
fire("BAG_UPDATE", 0)
advance(20)
C_Container.UseContainerItem = useItem
assert(#opened == 1 and #messages == 1 and messages[1]:find("temporary use failure", 1, true))

-- Combat defers all bag reads and pauses the one-minute retry budget.
reset()
combat = true
fire("PLAYER_REGEN_DISABLED")
put(0, 1, 5523)
fire("BAG_UPDATE", 0)
advance(400)
assert(slotReads == 0 and #opened == 0 and module.lootContainerQueue.head.active)
combat = false
fire("PLAYER_REGEN_ENABLED")
advance(3)
assert(#opened == 1 and #messages == 0)

-- A bag update while blocked must not time out if the bag contains no enabled containers.
for _, blocked in ipairs({ "mounted", "casting", "cursor", "loot", "dead", "merchant" }) do
  reset()
  if blocked == "mounted" then mounted = true
  elseif blocked == "casting" then casting = true
  elseif blocked == "cursor" then cursor = true
  elseif blocked == "loot" then loot = 1
  elseif blocked == "dead" then dead = true
  else fire("MERCHANT_SHOW") end
  fire("BAG_UPDATE", 0)
  advance(61)
  assert(not module.lootContainerQueue.head and #messages == 0,
    blocked .. " must not cause a timeout without any containers")
  if blocked == "merchant" then fire("MERCHANT_CLOSED") end
end

-- A consumed container is confirmed even if its loot window remains open.
reset()
put(0, 1, 5523)
local previousUse = C_Container.UseContainerItem
function C_Container.UseContainerItem(bag, slot)
  previousUse(bag, slot)
  loot = 1
  fire("LOOT_OPENED")
end
fire("BAG_UPDATE", 0)
advance(61)
C_Container.UseContainerItem = previousUse
assert(#opened == 1 and #messages == 0 and not module.lootContainerQueue.head,
  "Open loot must not prevent confirming an already consumed container")
fire("LOOT_CLOSED")

-- Inventory interactions and temporary restrictions defer work and retry automatically.
for _, blocked in ipairs({ "mounted", "casting", "cursor", "loot", "dead", "merchant", "locked", "cooldown" }) do
  reset()
  if blocked == "mounted" then mounted = true
  elseif blocked == "casting" then casting = true
  elseif blocked == "cursor" then cursor = true
  elseif blocked == "loot" then loot = 1
  elseif blocked == "dead" then dead = true
  elseif blocked == "merchant" then fire("MERCHANT_SHOW")
  elseif blocked == "cooldown" then cooldown = true end
  put(0, 1, 5523, 1, blocked == "locked")
  fire("BAG_UPDATE", 0)
  advance(3)
  assert(#opened == 0, blocked)
  mounted, casting, cursor, loot, dead, cooldown = false, false, false, 0, false, false
  inventory[0][1].isLocked = false
  if blocked == "merchant" then fire("MERCHANT_CLOSED") end
  advance(10)
  assert(#opened == 1, blocked .. " must resume automatically")
end

-- A genuine blocker is identified if an eligible container cannot be opened within a minute.
reset()
mounted = true
put(0, 1, 5523)
fire("BAG_UPDATE", 0)
advance(60)
assert(#opened == 0 and not module.lootContainerQueue.head and #messages == 1
  and messages[1]:find("mounted", 1, true) and messages[1]:find("one minute", 1, true))

-- A refused item cannot starve later slots, and retries eventually stop with a warning.
reset()
refused[5523] = true
put(0, 1, 5523)
put(0, 2, 7973)
fire("BAG_UPDATE", 0)
advance(20)
local sawOther = false
for _, itemID in ipairs(opened) do if itemID == 7973 then sawOther = true end end
assert(sawOther and inventory[0][1], "A refused item must not block other containers")
advance(39.9)
assert(module.lootContainerQueue.head and #messages == 0, "Retries must continue until one minute")
advance(0.1)
assert(not module.lootContainerQueue.head and #messages == 1
  and messages[1]:find("one minute", 1, true) and messages[1]:find("5523", 1, true))
local attempts = #opened
advance(20)
assert(#opened == attempts, "Retries must stop after the deadline")
refused[5523] = nil
fire("BAG_UPDATE", 0)
advance(5)
assert(inventory[0][1] == nil, "A later bag update must start a fresh job")

-- Disabling, world transitions, and profile switches cancel stale callbacks.
reset()
put(0, 1, 5523)
fire("BAG_UPDATE", 0)
local stale = module.lootContainerQueue.head.timer.callback
enabled = false
module:ResetLootContainerTracking()
stale()
advance(5)
assert(#opened == 0 and not next(frame.events))
enabled = true
module:EnableLootContainerTracking()
advance(3)
assert(#opened == 1, "Re-enabling opens existing enabled containers")
reset()
put(0, 1, 5523)
fire("BAG_UPDATE", 0)
fire("PLAYER_LEAVING_WORLD")
advance(3)
assert(#opened == 0)
fire("PLAYER_ENTERING_WORLD")
advance(3)
assert(#opened == 1)
reset()
put(0, 1, 5523)
fire("BAG_UPDATE", 0)
addon.db.profile.utilities.autoOpenLootContainers = {}
module:ResetLootContainerTracking()
advance(3)
assert(#opened == 0 and not next(frame.events))

local options = module:GetLootContainerOptions()
assert(options.clams.type == "toggle" and options.fishing.type == "toggle" and options.holidayRewards.type == "toggle")
assert(options.description.name:find("all carried containers", 1, true))
assert(options.description.name:find("one minute", 1, true))

-- Real options and profile callbacks preserve unrelated Utilities preferences.
addon.Talents = { MAX_SPECS = 0 }
addon.MOUNT_ACTIONS = {}
addon.Enum = { SelfVendorMode = { FLASK = 1, OIL = 2, AUGMENT_RUNES = 3,
  VANTUS_RUNE = 4, CONSUMABLES = 5, AUGMENTS = 6 } }
addon.SELF_VENDOR_MODES = {}
for index = 1, 6 do
  addon.SELF_VENDOR_MODES[index] = { key = "mode" .. index, name = "Mode", description = "Mode" }
end
--- Supplies the options heading's version.
---@return string version
function addon.getAddonVersion() return "test" end
SlackHacks.RaidStatus = { categories = {} }
SlackHacks.Quests = { filters = {} }
assert(loadfile("Options.lua"))()
local nativeSearchApplications, appliedSearchPreference = 0, nil
--- Tracks native icon search applications.
function addon.ApplyNativeIconPickerSearch()
  nativeSearchApplications = nativeSearchApplications + 1
  appliedSearchPreference = addon.db.profile.utilities.addIconPickerSearch
end
local pickerSearch = addon.options.args.utilities.args.addIconPickerSearch
assert(addon.dbDefaults.profile.utilities.addIconPickerSearch == false)
assert(pickerSearch.order > addon.options.args.utilities.args.showInGameNavigation.order)
assert(pickerSearch.desc == "Adds a Search box to the Macro and Equipment Set icon pickers.")
pickerSearch.set(nil, true)
assert(pickerSearch.get() and nativeSearchApplications == 1 and utilityEvents.ADDON_LOADED)
pickerSearch.set(nil, false)
assert(not pickerSearch.get() and nativeSearchApplications == 2 and not utilityEvents.ADDON_LOADED)
local profileCallbacks = {}
--- Captures Utilities profile callbacks.
---@param target table Callback target.
---@param event string Profile event.
---@param method string Callback method.
function addon.db.RegisterCallback(target, event, method)
  profileCallbacks[event] = function() target[method](target) end
end
module:OnInitialize()
addon.db.profile.utilities.tomtomWayCommand = false
addon.db.profile.utilities.addIconPickerSearch = true
profileCallbacks.OnProfileChanged()
assert(nativeSearchApplications == 3 and appliedSearchPreference and utilityEvents.ADDON_LOADED)
addon.db.profile.utilities.addIconPickerSearch = false
profileCallbacks.OnProfileCopied()
profileCallbacks.OnProfileReset()
assert(nativeSearchApplications == 5 and not appliedSearchPreference and not utilityEvents.ADDON_LOADED)
addon.db.profile = { utilities = { autoOpenLootContainers = {} } }
profileCallbacks.OnProfileChanged()
assert(not next(frame.events))
addon.db.profile = { utilities = { autoOpenLootContainers = { clams = true } } }
profileCallbacks.OnProfileChanged()
assert(frame.events.BAG_UPDATE)
local group = addon.options.args.utilities.args.autoOpenLootContainers
local path = { "utilities", "autoOpenLootContainers", "clams" }
addon.db.profile.utilities.tomtomWayCommand = true
group.set(path, false)
assert(not group.get(path))
group.set(path, true)
advance(3)
assert(group.get(path) and addon.db.profile.utilities.tomtomWayCommand)
local toggleCount = 0
for _, option in pairs(options) do
  if option.type == "toggle" then
    toggleCount = toggleCount + 1
    assert(option.descStyle == "inline" and type(option.desc) == "string" and #option.desc > 0)
  end
end
assert(toggleCount == 3 and not options.professionKnowledge and not options.dailyQuestRewards
  and not options.otherRewards and not options.dungeonRewards and not options.helpfulGoods and not options.pumpkin)
print("Utilities loot-container tests passed")
