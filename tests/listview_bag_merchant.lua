-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_merchant.lua

local profile = { enabled = true, protectedItems = {}, trashItems = {},
  interactions = { all = false, vendor = false } }
SlackHacks = setmetatable({ db = { profile = { listviewBag = profile } } }, { __index = _G })
-- Keep the existing fixture's profile and character data aliased for workflow tests.
profile.mailByProfile = { Default = profile }
SlackHacks.db.char = { listviewBag = profile }
SlackHacks.db.sv = { char = { Test = SlackHacks.db.char } }
--- Return the fixture's active profile.
---@return string profileName Profile name.
function SlackHacks.db:GetCurrentProfile() return "Default" end
SlackHacks.Self = SlackHacks
Enum = { ItemClass = {}, ItemQuality = { Common = 1 } }
UIParent = {}
--- Run ordinary fixture timers immediately; deferred behavior is tested with a controlled queue below.
C_Timer = { After = function(_, callback) callback() end }
MerchantFrame = { IsShown = function() return true end }
--- Supply the parent addon's enabled state for deferred merchant actions.
---@return boolean enabled Whether the parent addon is enabled.
function SlackHacks:IsEnabled() return true end

--- Supply the module used by the bag implementation.
---@return table module
function SlackHacks:NewModule() return { IsEnabled = function() return true end } end

--- Include the reagent bag in bag actions.
---@return boolean modern
function SlackHacks.isRetailOrForever() return true end

--- Supply hidden frames created while loading the module.
---@return table frame
function CreateFrame()
  return { SetOwner = function() end, SetAllPoints = function() end, Hide = function() end }
end

assert(loadfile("InventoryLog.lua"))()
assert(loadfile("ListviewBag.lua"))()

--- Read or replace a named closure upvalue.
---@param fn function Closure to inspect.
---@param name string Upvalue name.
---@param replacement any|nil Replacement value.
---@return any value Original value.
local function upvalue(fn, name, replacement)
  for index = 1, math.huge do
    local key, value = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then
      if replacement ~= nil then debug.setupvalue(fn, index, replacement) end
      return value
    end
  end
  error("Missing upvalue: " .. name)
end

local module = SlackHacks.ListviewBag
local hookMerchant = upvalue(module.MERCHANT_SHOW, "hookMerchantJunkButton")
local updateButton = upvalue(module.MERCHANT_SHOW, "updateMerchantJunkButton")
local sellMarked = upvalue(module.MERCHANT_SHOW, "sellMarkedTrashItems")
local visitSlots = upvalue(sellMarked, "forEachSellableTrashSlot")
local statusKey = upvalue(visitSlots, "itemStatusKey")
upvalue(visitSlots, "getUpgradeTrack", function() return nil end)
upvalue(module.MERCHANT_SHOW, "renderRows", function() end)
hookMerchant()

local slots = {
  { itemID = 1, itemName = "Marked", hyperlink = "Marked", quality = 1 },
  { itemID = 2, itemName = "Protected", hyperlink = "Protected", quality = 1 },
  { itemID = 3, itemName = "Worthless", hyperlink = "Worthless", quality = 1, hasNoValue = true },
  { itemID = 4, itemName = "Locked", hyperlink = "Locked", quality = 1, isLocked = true },
  { itemID = 5, itemName = "Banked", hyperlink = "Banked", quality = 1 },
  { itemID = 6, itemName = "Auction", hyperlink = "Auction", quality = 1 },
  { itemID = 7, itemName = "Mail", hyperlink = "Mail", quality = 1 },
  { itemID = 8, itemName = "Grey", hyperlink = "Grey", quality = 0 },
  { itemID = 9, itemName = "Protected Grey", hyperlink = "Protected Grey", quality = 0 },
  { itemID = 10, itemName = "Uncached Grey", hyperlink = "Uncached Grey", quality = 0 },
}
for _, item in ipairs(slots) do
  profile.trashItems[statusKey(item.itemName, item.quality, 10, nil, item.hyperlink)] = true
end
profile.protectedItems[statusKey("Protected", 1, 10, nil, "Protected")] = true
profile.protectedItems[statusKey("Protected Grey", 0, 10, nil, "Protected Grey")] = true
profile.bankItems = { [statusKey("Banked", 1, 10, nil, "Banked")] = true }
profile.auctionItems = { [statusKey("Auction", 1, 10, nil, "Auction")] = true }
profile.mailItems = { [statusKey("Mail", 1, 10, nil, "Mail")] = true }
slots[#slots + 1] = { itemID = 11, quality = 0 }
local actions = {}
local warnings = {}
--- Record messages about unavailable item information.
---@param message string Message shown to the player.
function prn(message) warnings[#warnings + 1] = message end
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and #slots or 0 end,
  GetContainerItemInfo = function(_, slot) return slots[slot] end,
  UseContainerItem = function(_, slot)
    actions[#actions + 1] = slots[slot].itemName
    slots[slot].isLocked = true
  end,
}
C_Item = {
  GetItemInfo = function(link)
    assert(link, "Item lookup must not receive an unavailable link")
    if link == "Uncached Grey" then return nil end
    return link, link, 1, 10
  end,
  GetDetailedItemLevelInfo = function(link)
    assert(link, "Item-level lookup must not receive an unavailable link")
    return link ~= "Uncached Grey" and 10 or nil
  end,
}
local nativeJunk = 0
C_MerchantFrame = {
  GetNumJunkItems = function() return nativeJunk end,
  SellAllJunkItems = function()
    actions[#actions + 1] = "native"
    nativeJunk = 0
  end,
}
MerchantSellAllJunkButton = {
  Icon = { SetDesaturated = function(self, value) self.desaturated = value end },
  SetEnabled = function(self, value) self.enabled = value end,
}
--- Simulate Blizzard resetting button state on every merchant update.
function MerchantFrame_Update()
  MerchantSellAllJunkButton:SetEnabled(nativeJunk > 0)
  MerchantSellAllJunkButton.Icon:SetDesaturated(nativeJunk == 0)
end
--- Simulate secure post-hooks on a global or table method.
---@param target string|table Global function name or table.
---@param name string|function Method name or callback.
---@param callback function|nil Table method callback.
function hooksecurefunc(target, name, callback)
  local owner, key, hook = _G, target, name
  if type(target) == "table" then owner, key, hook = target, name, callback end
  local original = owner[key]
  owner[key] = function(...)
    original(...)
    hook(...)
  end
end

-- Blizzard stores this callback before the hooks are installed.
local confirmation = function() C_MerchantFrame.SellAllJunkItems() end
module:MERCHANT_SHOW()
hookMerchant()
assert(MerchantSellAllJunkButton.enabled and not MerchantSellAllJunkButton.Icon.desaturated,
  "Marked items must enable the button without native junk")
do
  local trash, once, readSlots, scans = profile.trashItems, profile.trashItemsOnce, C_Container.GetContainerNumSlots, 0
  profile.trashItems, profile.trashItemsOnce = {}, {}
  --- Count inventory scans when the merchant button has no marked items to find.
  ---@param bag number Bag identifier.
  ---@return number slots Bag capacity.
  function C_Container.GetContainerNumSlots(bag)
    scans = scans + 1
    return readSlots(bag)
  end
  updateButton()
  assert(scans == 0 and not MerchantSellAllJunkButton.enabled,
    "With no junk flags, updating the button must not scan bags")
  nativeJunk = 1
  updateButton()
  assert(scans == 0 and MerchantSellAllJunkButton.enabled, "Native junk must still enable the button")
  nativeJunk = 0
  local junk = upvalue(upvalue(visitSlots, "isTrashItem"), "junk")
  profile.trashItemsOnce[junk.variantKey("Marked", 1, 10, nil)] = { link = "Marked" }
  updateButton()
  assert(scans > 0 and MerchantSellAllJunkButton.enabled, "One-time junk marks must still enable the button")
  profile.trashItems, profile.trashItemsOnce, C_Container.GetContainerNumSlots = trash, once, readSlots
  updateButton()
end
MerchantFrame_Update()
assert(MerchantSellAllJunkButton.enabled, "Blizzard's updates must retain marked-item availability")
assert(#actions == 0, "Opening or cancelling confirmation must not sell anything")
confirmation()
assert(table.concat(actions, ",") == "native,Marked", "Confirmation must sell native junk first, then eligible marked items")
assert(not MerchantSellAllJunkButton.enabled and MerchantSellAllJunkButton.Icon.desaturated,
  "Locked, protected, bank-marked, and worthless items must not keep the button enabled")

slots[1].isLocked = false
profile.autoSellMarkedItems = true
confirmation()
assert(table.concat(actions, ",") == "native,Marked,native,Marked",
  "Manual confirmation must still sell newly marked items when auto-sell is enabled")
nativeJunk = 1
MerchantFrame_Update()
assert(MerchantSellAllJunkButton.enabled, "Native junk must still enable the button")
profile.enabled = false
nativeJunk = 0
MerchantFrame_Update()
assert(not MerchantSellAllJunkButton.enabled, "Disabling the module must restore Blizzard's state")
slots[1].isLocked = false
confirmation()
assert(#actions == 5 and actions[5] == "native", "Disabled module must not sell marked items")
profile.enabled = true
module:MERCHANT_CLOSED()
updateButton()
confirmation()
assert(#actions == 6 and actions[6] == "native", "A closed merchant must not sell marked items")
module:MERCHANT_SHOW()
assert(#actions == 8 and actions[7] == "Marked" and actions[8] == "Grey",
  "Auto-sell must sell marked and unprotected grey items only")
assert(#warnings > 0 and warnings[#warnings]:find("could not be checked for sale", 1, true),
  "Skipping uncached items must be reported to the player")
slots[1].isLocked = false
module:SellBlizzardGreyItems()
assert(#actions == 9 and actions[9] == "native", "Grey-only native sales must not sell marked items")
module.IsEnabled = function() return false end
module:MERCHANT_SHOW()
confirmation()
assert(#actions == 10 and actions[10] == "native", "A disabled Ace module must not sell or extend native sales")

-- Exercise both merchant event handlers: the two settings must never trigger competing sales.
--- Supply the atlas markup initialized by Core.
---@return string markup Placeholder markup.
function CreateAtlasMarkup() return "" end
assert(loadfile("Core.lua"))()
SlackHacks.db.profile.inventory = { autoSellGreyItems = true, autoRepair = false }
local vendorContext, loggingActive = false, true
local originalUseItem, originalSellJunk = C_Container.UseContainerItem, C_MerchantFrame.SellAllJunkItems
local inventoryLog = SlackHacks.InventoryLog
SlackHacks.InventoryLog = setmetatable({}, { __index = inventoryLog })
--- Model an active logger for the merchant event-ordering checks.
---@return boolean active Whether vendor context should be forwarded.
function SlackHacks.InventoryLog:IsObserving() return loggingActive end
--- Capture vendor context before either automatic seller invokes a protected sale.
---@param event string Merchant-open event.
function SlackHacks.InventoryLog:OnInteraction(event)
  assert(loggingActive, "Merchant handlers must not forward events to a disabled logger")
  assert(event == "MERCHANT_SHOW")
  vendorContext = true
end
--- Require the Listview Bag seller to announce merchant context before selling a slot.
---@param bagID number Container identifier.
---@param slot number Container slot.
function C_Container.UseContainerItem(bagID, slot)
  assert(vendorContext, "Automatic marked sales must establish Inventory Log merchant context first")
  originalUseItem(bagID, slot)
end
--- Require the independent grey seller to announce merchant context before the native sale.
function C_MerchantFrame.SellAllJunkItems()
  assert(vendorContext, "Automatic native grey sales must establish Inventory Log merchant context first")
  originalSellJunk()
end
module.IsEnabled = function() return true end
slots[1].isLocked, slots[8].isLocked = false, false
actions = {}
profile.autoSellMarkedItems = true
module:MERCHANT_SHOW()
SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
assert(table.concat(actions, ",") == "Marked,Grey", "Auto-Sell Junk must override Blizzard's grey sale")
slots[1].isLocked, slots[8].isLocked = false, false
actions = {}
vendorContext = false
profile.autoSellMarkedItems = false
SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
module:MERCHANT_SHOW()
assert(table.concat(actions, ",") == "native", "Auto-Sell ALL Grey Items alone must use only Blizzard's sale")
actions = {}
vendorContext = false
SlackHacks.db.profile.inventory.autoSellGreyItems = false
SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
module:MERCHANT_SHOW()
assert(#actions == 0, "Neither option enabled must not sell automatically")
actions = {}
vendorContext = false
SlackHacks.db.profile.inventory.autoSellGreyItems = true
profile.autoSellMarkedItems = true
module.IsEnabled = function() return false end
SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
module:MERCHANT_SHOW()
assert(table.concat(actions, ",") == "native", "The independent grey option must work when the bag module is disabled")
C_Container.UseContainerItem, C_MerchantFrame.SellAllJunkItems = originalUseItem, originalSellJunk
loggingActive, vendorContext = false, false
module.IsEnabled = function() return true end
actions = {}
slots[1].isLocked, slots[8].isLocked = false, false
SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
module:MERCHANT_SHOW()
assert(not vendorContext and table.concat(actions, ",") == "Marked,Grey",
  "Both merchant handlers must leave a disabled logger untouched without stopping automatic sales")
SlackHacks.InventoryLog = inventoryLog

-- Interaction work is delayed, coalesced, and invalidated when its merchant visit ends.
do
  local timers, scans = {}, 0
  local previousAfter, previousNumSlots = C_Timer.After, C_Container.GetContainerNumSlots
  --- Capture deferred work without running it during the native open event.
  ---@param delay number Timer delay.
  ---@param callback function Deferred work.
  C_Timer.After = function(delay, callback) timers[#timers + 1] = { delay = delay, callback = callback } end
  --- Count merchant inventory scans.
  ---@param bag number Bag identifier.
  ---@return number count Bag slots.
  C_Container.GetContainerNumSlots = function(bag)
    scans = scans + 1
    return previousNumSlots(bag)
  end
  local opening = upvalue(module.OnInitialize, "bagOpening")
  local junk = upvalue(opening.deferRendering, "junk")
  local previousRender, redraws = upvalue(opening.deferRendering, "renderRows"), 0
  --- Count actual bag redraws while honoring the real renderer's deferral guard.
  upvalue(opening.deferRendering, "renderRows", function()
    if not junk.deferInteractionWork then redraws = redraws + 1 end
  end)
  slots[1].isLocked, slots[8].isLocked = false, false
  actions = {}
  module:MERCHANT_SHOW()
  module:OnBagInteractionOpen("GUILDBANKFRAME_OPENED")
  assert(scans == 0 and redraws == 0 and #actions == 0 and #timers == 2
    and timers[1].delay == 0.1 and timers[2].delay == 0.2,
    ("Opening interactions must coalesce redraws and defer automatic sales: scans=%d redraws=%d actions=%d timers=%d")
      :format(scans, redraws, #actions, #timers))
  timers[1].callback()
  assert(redraws == 1, "Several interaction opens must produce one deferred redraw")
  timers[2].callback()
  assert(table.concat(actions, ",") == "Marked,Grey", "Deferred sales must run for the same open merchant")
  timers, actions = {}, {}
  slots[1].isLocked, slots[8].isLocked = false, false
  module:MERCHANT_SHOW()
  module:MERCHANT_CLOSED()
  for _, timer in ipairs(timers) do timer.callback() end
  assert(#actions == 0, "Closing a merchant before the deferred callback must cancel its sale")
  timers, actions = {}, {}
  module:MERCHANT_SHOW()
  local originalProfile = SlackHacks.db.char.listviewBag
  SlackHacks.db.char.listviewBag = { enabled = true }
  for _, timer in ipairs(timers) do
    if timer == timers[2] then timer.callback() end
  end
  SlackHacks.db.char.listviewBag = originalProfile
  assert(#actions == 0, "Switching character settings must invalidate the pending automatic sale")
  timers[1].callback()
  module:MERCHANT_CLOSED()
  module:OnBagInteractionClosed("GUILDBANKFRAME_CLOSED")
  timers, scans = {}, 0
  module:OnLootWindowOpen()
  module:OnLootWindowOpen()
  module:OnBagUpdateDelayed()
  module:OnBagUpdateDelayed()
  module:Refresh()
  assert(#timers == 1 and timers[1].delay == 0.1 and scans == 0 and opening.reconcilePending
    and opening.refreshPending,
    "Loot and bag notifications must defer and coalesce expensive inventory work")
  local originalUpdate, updates = module.OnBagUpdateDelayed, 0
  --- Count the single replay of coalesced bag notifications.
  function module:OnBagUpdateDelayed() updates = updates + 1 end
  timers[1].callback()
  module.OnBagUpdateDelayed = originalUpdate
  assert(updates == 1 and not opening.reconcilePending and not opening.refreshPending,
    "Loot-window deferral must replay pending bag changes exactly once")
  C_Timer.After, C_Container.GetContainerNumSlots = previousAfter, previousNumSlots
  upvalue(opening.deferRendering, "renderRows", previousRender)
end

do
  local timers, previousAfter = {}, C_Timer.After
  --- Capture the parent addon's automatic grey-sale callback.
  ---@param delay number Timer delay.
  ---@param callback function Deferred merchant action.
  C_Timer.After = function(delay, callback) timers[#timers + 1] = callback end
  profile.autoSellMarkedItems = false
  SlackHacks.db.profile.inventory.autoSellGreyItems = true
  actions = {}
  SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
  assert(#actions == 0 and #timers == 1, "The native grey sale must wait until after the merchant opens")
  SlackHacks:MERCHANT_CLOSED("MERCHANT_CLOSED")
  timers[1]()
  assert(#actions == 0, "A closed merchant must cancel the parent addon's deferred sale")
  timers = {}
  SlackHacks:MERCHANT_SHOW("MERCHANT_SHOW")
  timers[1]()
  assert(table.concat(actions, ",") == "native", "The current merchant visit must still sell grey items")
  C_Timer.After = previousAfter
end

-- A separately protected soulbound copy must not be sold with an identical marked copy.
do
  local key = statusKey("Marked", 1, 10, nil, "Marked")
  local variant = key .. "\031auction-ineligible\031soulbound"
  slots = {
    { itemID = 1, itemName = "Marked", hyperlink = "Marked", quality = 1 },
    { itemID = 1, itemName = "Marked", hyperlink = "Marked", quality = 1, isBound = true },
  }
  profile.trashItems = { [key] = true }
  profile.protectedItems = { [variant] = true }
  profile.auctionItems, profile.bankItems, profile.mailItems = {}, {}, {}
  profile.auctionIneligibleOverrides = { [variant] = true }
  C_AuctionHouse = { IsSellItemValid = function() return true end }
  ItemLocation = { CreateFromBagAndSlot = function()
    return { IsValid = function() return true end }
  end }
  local visited = {}
  visitSlots(function(_, slot) visited[#visited + 1] = slot end)
  assert(#visited == 1 and visited[1] == 1,
    "Merchant scanning must respect a separately protected soulbound copy")
  profile.auctionIneligibleOverrides = {}
  profile.protectedItems = { [key] = true }
  profile.auctionItems = { [key] = true }
  assert(visitSlots() == 0 and profile.protectedItems[variant],
    "Legacy overlapping Auction and Protect flags must retain protection for soulbound copies")
  slots[2] = nil
  profile.protectedItems = { [key .. "\031auction-ineligible"] = true }
  profile.auctionItems = {}
  profile.auctionIneligibleOverrides = { [key .. "\031auction-ineligible"] = true }
  C_AuctionHouse = nil
  local count, unavailable = visitSlots()
  assert(count == 0 and unavailable == 1,
    "An unvalidated copy must not be sold when its separate flag might protect it")
end

-- One-time Junk is scoped to the complete hyperlink variant and cleared only after bag verification.
do
  local junk = upvalue(upvalue(visitSlots, "isTrashItem"), "junk")
  local firstLink = "|cff0070dd|Hitem:100:111:0:0:0:0:0:0|h[Same Item]|h|r"
  local secondLink = "|cff0070dd|Hitem:100:222:0:0:0:0:0:0|h[Same Item]|h|r"
  local firstKey = junk.variantKey(firstLink, 1, 10, nil)
  local secondKey = junk.variantKey(secondLink, 1, 10, nil)
  profile.trashItems, profile.trashItemsOnce = {}, { [firstKey] = { link = firstLink } }
  profile.protectedItems, profile.bankItems, profile.auctionItems, profile.mailItems = {}, {}, {}, {}
  profile.auctionIneligibleOverrides = {}
  slots = {
    { itemID = 100, itemName = "Same Item", hyperlink = firstLink, quality = 1, stackCount = 1 },
    { itemID = 100, itemName = "Same Item", hyperlink = secondLink, quality = 1, stackCount = 1 },
  }
  local visited = {}
  visitSlots(function(_, slot, key, once)
    visited[#visited + 1] = { slot = slot, key = key, once = once }
  end)
  assert(#visited == 1 and visited[1].slot == 1 and visited[1].key == firstKey and visited[1].once,
    "A one-time Junk mark must not match another enchant or link variation.")
  assert(firstKey ~= secondKey)

  local timers = {}
  C_Timer = { After = function(delay, callback) timers[#timers + 1] = { delay = delay, callback = callback } end }
  slots = { { itemID = 100, itemName = "Same Item", hyperlink = firstLink, quality = 1, stackCount = 1 } }
  C_Container.UseContainerItem = function(_, slot) slots[slot] = nil end
  module.IsEnabled = function() return true end
  profile.enabled = true
  sellMarked()
  assert(profile.trashItemsOnce[firstKey] and timers[1].delay == 0.1,
    "A one-time mark must remain until delayed inventory verification.")
  timers[1].callback()
  assert(not profile.trashItemsOnce[firstKey],
    "A one-time mark must be removed after the item is confirmed sold.")

  local failedKey = junk.variantKey(firstLink, 1, 10, nil)
  profile.trashItemsOnce[failedKey] = { link = firstLink }
  slots = { { itemID = 100, itemName = "Same Item", hyperlink = firstLink, quality = 1, stackCount = 1 } }
  C_Container.UseContainerItem = function() end
  timers = {}
  sellMarked()
  local index = 1
  while timers[index] do
    timers[index].callback()
    index = index + 1
  end
  assert(profile.trashItemsOnce[failedKey] and #timers == 5
    and timers[1].delay < timers[2].delay and timers[2].delay < timers[3].delay
    and timers[3].delay < timers[4].delay and timers[4].delay < timers[5].delay,
    "Unconfirmed sales must keep their one-time mark after progressively delayed checks.")
end

-- A Junk flag and a Protect flag on different crafting variants must not cross over.
do
  local junk = upvalue(upvalue(visitSlots, "isTrashItem"), "junk")
  local a = "|Hitem:100:0:0:0:0:0:0:0:70:64:0:1:101|h[Ore]|h"
  local b = "|Hitem:100:0:0:0:0:0:0:0:70:64:0:1:102|h[Ore]|h"
  slots = {
    { itemID = 100, itemName = "Ore", hyperlink = a, quality = 1 },
    { itemID = 100, itemName = "Ore", hyperlink = b, quality = 1 },
  }
  C_Item.GetItemInfo = function(link) return "Ore", link, 1, 10 end
  C_Item.GetDetailedItemLevelInfo = function() return 10 end
  profile.trashItems, profile.trashItemsOnce = { [junk.variantKey(a, 1, 10)] = true }, {}
  profile.protectedItems = { [statusKey("Ore", 1, 10, nil, b)] = true }
  profile.auctionItems, profile.auctionItemsOnce, profile.bankItems, profile.bankItemsOnce, profile.mailItems =
    {}, {}, {}, {}, {}
  profile.auctionIneligibleOverrides = {}
  local visited = {}
  visitSlots(function(_, slot) visited[#visited + 1] = slot end)
  assert(#visited == 1 and visited[1] == 1, "Only the explicitly marked variant may be sold.")
  profile.trashItems[junk.variantKey(b, 1, 10)] = true
  visited = {}
  visitSlots(function(_, slot) visited[#visited + 1] = slot end)
  assert(#visited == 1 and visited[1] == 1, "Protection must prevent selling its exact variant.")
end
print("Listview bag merchant tests passed")
