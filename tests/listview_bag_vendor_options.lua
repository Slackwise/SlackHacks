-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_vendor_options.lua

local profile = {
  enabled = true, showReagentBagContents = true, autoDepositBankItems = false,
  protectedItems = {}, trashItems = {}, trashItemsOnce = {},
  auctionItems = {}, auctionItemsOnce = {}, bankItems = {}, bankItemsOnce = {},
}
local retail, forever = false, true
SlackHacks = setmetatable({ db = { profile = { listviewBag = profile } } }, { __index = _G })
-- Keep the existing fixture's profile and character data aliased for workflow tests.
profile.mailByProfile = { Default = profile }
SlackHacks.db.char = { listviewBag = profile, quests = { hidden = {} } }
SlackHacks.db.sv = { char = { Test = SlackHacks.db.char } }
--- Return the fixture's active profile.
---@return string profileName Profile name.
function SlackHacks.db:GetCurrentProfile() return "Default" end
--- Ignore profile callback registration in this fixture.
function SlackHacks.db.RegisterCallback() end
SlackHacks.Self = SlackHacks
Enum = { ItemClass = {}, ItemQuality = { Common = 1 } }
UIParent = {}

--- Supply the bag module.
---@return table module
function SlackHacks:NewModule() return { IsEnabled = function() return true end } end
assert(loadfile("InventoryLog.lua"))()
--- Include the modern reagent bag.
---@return boolean modern
function SlackHacks.isRetailOrForever() return true end
--- Select the mocked Retail client.
---@return boolean retailClient
function SlackHacks.isRetail() return retail end
--- Select the mocked Forever client.
---@return boolean foreverClient
function SlackHacks.isForever() return forever end
--- Supply the hidden tooltip created at load time.
---@return table frame
function CreateFrame()
  return { SetOwner = function() end, SetAllPoints = function() end, Hide = function() end }
end
--- Clear a saved list in place.
---@param values table List to clear.
function wipe(values) for key in pairs(values) do values[key] = nil end end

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
local renderRows = upvalue(module.MERCHANT_SHOW, "renderRows")
local buildDisplayRows = upvalue(renderRows, "buildDisplayRows")
local collectGroups = upvalue(buildDisplayRows, "collectGroups")
local statusKey = upvalue(collectGroups, "itemStatusKey")
local junkVariantKey = upvalue(statusKey, "junk").variantKey
upvalue(collectGroups, "getUpgradeTrack", function() return nil end)
upvalue(collectGroups, "getBindInfo", function() return "", nil, false, false end)

local link = "|cff0070dd|Hitem:42:0:0:0|h[Marked Item]|h|r"
local baseLink = "|cff0070dd|Hitem:42|h[Marked Item]|h|r"
local slot = { itemID = 42, itemName = "Marked Item", hyperlink = link, iconFileID = 123, quality = 3, stackCount = 1 }
C_Container = {
  GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end,
  GetContainerItemInfo = function() return slot end,
}
C_Item = {
  GetItemInfo = function(item)
    if item == "Uncached" then return nil end
    local resultLink = item == "Marked Item" and baseLink or item
    return "Marked Item", resultLink, 3, 10, nil, nil, nil, nil, nil, 123
  end,
  GetDetailedItemLevelInfo = function() return 10 end,
}

local key = statusKey("Marked Item", 3, 10, nil)
local exactKey = junkVariantKey(link, 3, 10, nil)
local legacy = { name = "Marked Item", quality = 3, itemLevel = 10, link = link, icon = 123 }
profile.trashItems[exactKey] = legacy
local groups = collectGroups()
assert(groups[1].statusInfo.link == link and groups[1].statusInfo.icon == 123)
assert(profile.trashItems[exactKey] == legacy)

local refreshes = 0
--- Record a bag refresh after editing marked items.
function module:Refresh() refreshes = refreshes + 1 end
--- Supply the options heading version.
---@return string version
function SlackHacks.getAddonVersion() return "test" end
SlackHacks.Talents = { MAX_SPECS = 0 }
SlackHacks.db.char.mounts = { enabled = false, defaults = {}, situations = {} }
assert(loadfile("Mounts.lua"))()
SlackHacks.Enum = { SelfVendorMode = {
  FLASK = 1, OIL = 2, AUGMENT_RUNES = 3, VANTUS_RUNE = 4, CONSUMABLES = 5, AUGMENTS = 6,
} }
SlackHacks.SELF_VENDOR_MODES = {}
for index = 1, 6 do
  SlackHacks.SELF_VENDOR_MODES[index] = { key = "mode" .. index, name = "Mode", description = "Mode" }
end
SlackHacks.RaidStatus = { categories = {} }
SlackHacks.Quests = { filters = {} }
assert(loadfile("Options.lua"))()
local getOptions = upvalue(SlackHacks.registerOptions, "getOptions")
local bagOptions = getOptions().args.inventory.args.listviewBag.args
do
  local defaults = SlackHacks.dbDefaults.profile.listviewBag
  for _, group in ipairs({ "interactions", "clicks", "bagBindings" }) do
    profile[group] = {}
    for key, value in pairs(defaults[group]) do
      assert(value == true, group .. "." .. key .. " must default on")
      profile[group][key] = value
    end
  end
  assert(bagOptions.showListviewBag == nil, "The old master option must be removed")
  for _, group in ipairs({ "interactions", "clicks" }) do
    local options = bagOptions[group].args
    assert(options.all.get() and not options.all.disabled())
    for key, option in pairs(options) do
      if key ~= "all" then assert(option.disabled(), key .. " must be disabled while All is enabled") end
    end
    options.all.set(nil, false)
    for key, option in pairs(options) do
      if key ~= "all" then assert(not option.disabled() and option.get(), key .. " must retain its choice") end
    end
    options.all.set(nil, true)
  end
  local updates = 0
  local original = module.UpdateListViewBindings
  module.UpdateListViewBindings = function() updates = updates + 1 end
  bagOptions.bagBindings.args.backpack.set(nil, false)
  bagOptions.bagBindings.args.allBags.set(nil, false)
  assert(updates == 2 and not profile.bagBindings.backpack and not profile.bagBindings.allBags)
  module.UpdateListViewBindings = original
  assert(bagOptions.bagBindings.args.listviewKey1.type == "keybinding"
    and bagOptions.bagBindings.args.listviewKey2.type == "keybinding")
end
do
  local classify = upvalue(upvalue(module.OnMailSendSuccess, "collectRecipientMailItems"), "itemCategory")
  local saved = profile.essentialItems
  local savedRefreshes = refreshes
  profile.essentialItems = { [211527] = false, [20815] = false, arrows = true, soulShards = true }
  profile.customEssentialItems = { [280612] = { name = "Night Watchman's Torch" } }
  --- Rebuild the Essentials options for a selected client.
  ---@param isRetail boolean Whether to emulate Retail.
  ---@param isForever boolean Whether to emulate Forever.
  ---@return table options Essentials options.
  local function checkClient(isRetail, isForever)
    retail, forever = isRetail, isForever
    return getOptions().args.inventory.args.listviewBag.args.essentials.args
  end
  local options = checkClient(true, false)
  assert(options.totems.hidden() and not options.rods.hidden()
    and options["item:6256"].name() == "Fishing Poles (All)" and options.arrows.name == "Arrows (All)",
    "Grouped Essentials must have accurate labels and hide unavailable totems")
  for _, id in ipairs({ 5175, 5176, 5177, 5178 }) do
    assert(classify({ itemID = id, classID = 12, quality = 1 }, profile) == "quest",
      "Retail must not treat a removed elemental totem as Essential")
  end
  for _, id in ipairs({ 211527, 280612, 4471, 20824 }) do
    assert(options["item:" .. id].hidden(), "Retail must hide unavailable item " .. id)
    assert(classify({ itemID = id, classID = 15, quality = 1 }, profile) == "other",
      "Retail must not classify unavailable item " .. id .. " as Essential")
  end
  for _, id in ipairs({ 6948, 2901, 7005, 5956, 6219, 10498, 6256, 20815, 40892, 40893, 40772 }) do
    assert(not options["item:" .. id].hidden(), "Retail must show available item " .. id)
  end
  local pole = { itemID = 6365, classID = 2, subclassID = 20, equipLoc = "INVTYPE_2HWEAPON", quality = 1 }
  local retailPole = { itemID = 198225, classID = 19, subclassID = 9,
    equipLoc = "INVTYPE_PROFESSION_TOOL", quality = 1 }
  local fishingHat = { itemID = 100001, classID = 19, subclassID = 9,
    equipLoc = "INVTYPE_PROFESSION_GEAR", quality = 1 }
  local rod = { itemID = 201601, classID = 19, subclassID = 8,
    equipLoc = "INVTYPE_PROFESSION_TOOL", quality = 1 }
  assert(classify(pole, profile) == "special" and classify(retailPole, profile) == "special"
    and classify(fishingHat, profile) ~= "special" and classify(rod, profile) == "special",
    "Native item types must include poles and enchanting tools without including profession accessories")
  options["item:6256"].set(nil, false)
  assert(classify(pole, profile) ~= "special" and classify(retailPole, profile) ~= "special"
    and classify({ itemID = 6256, classID = 2, subclassID = 20, quality = 1 }, profile) ~= "special",
    "The existing fishing-pole opt-out must apply to the entire category")
  options["item:6256"].set(nil, true)
  options.rods.set(nil, false)
  assert(classify(rod, profile) ~= "special" and profile.essentialItems[6339] == nil,
    "Retail group changes must not overwrite options unavailable on this client")
  options.rods.set(nil, true)
  local itemInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function() return nil end
  assert(not options["item:6948"].hidden() and options["item:6948"].name() == "Hearthstone",
    "An uncached available item must remain visible with its fallback name.")
  C_Item.GetItemInfo = itemInfo
  assert(options.arrows.hidden() and options.soulShards.hidden()
    and not options.customItems.args["item:280612"] and not options.customItems.args.empty.hidden())
  assert(classify({ itemID = 6265, classID = 7, quality = 1 }, profile) == "professionGoods"
    and classify({ itemID = 2512, classID = 6, subclassID = 2, quality = 1 }, profile) == "other",
    "Retail must ignore saved arrow and Soul Shard preferences.")
  options = checkClient(false, true)
  assert(not options.totems.hidden() and options.totems.get() and options.rods.get())
  for _, id in ipairs({ 5175, 5176, 5177, 5178 }) do
    local item = { itemID = id, classID = 12, quality = 1 }
    assert(classify(item, profile) == "special", "Forever elemental totems must be Essentials by default")
  end
  profile.essentialItems[5175] = false
  assert(options.totems.get() == nil and classify({ itemID = 5175, classID = 12, quality = 1 }, profile) == "quest"
    and classify({ itemID = 5176, classID = 12, quality = 1 }, profile) == "special",
    "Mixed legacy choices must remain unchanged and show a mixed state")
  options.totems.set(nil, false)
  for _, id in ipairs({ 5175, 5176, 5177, 5178 }) do
    assert(classify({ itemID = id, classID = 12, quality = 1 }, profile) == "quest",
      "Disabling the totem group must disable all elemental totems")
  end
  options.totems.set(nil, true)
  profile.essentialItems[6339] = false
  assert(options.rods.get() == nil and classify({ itemID = 6339, classID = 15, quality = 1 }, profile) == "other",
    "Mixed rod preferences must be preserved")
  options.rods.set(nil, false)
  assert(classify({ itemID = 6218, classID = 15, quality = 1 }, profile) == "other"
    and classify({ itemID = 16207, classID = 15, quality = 1 }, profile) == "other")
  options.rods.set(nil, true)
  for _, id in ipairs({ 20815, 20824, 40892, 40893, 40772 }) do
    assert(options["item:" .. id].hidden(), "Forever must hide unavailable item " .. id)
    assert(classify({ itemID = id, classID = 15, quality = 1 }, profile) == "other",
      "Forever must not classify unavailable item " .. id .. " as Essential")
  end
  for _, id in ipairs({ 6948, 211527, 280612, 2901, 7005, 5956, 4471, 6219, 10498, 6256,
    }) do
    assert(not options["item:" .. id].hidden(), "Forever must show available item " .. id)
  end
  assert(not options.arrows.hidden() and not options.soulShards.hidden()
    and options.customItems.args["item:280612"] and options.customItems.args.empty.hidden()
    and not options["item:211527"].get() and profile.essentialItems[20815] == false,
    "Client filtering must preserve saved selections and custom items.")
  assert(classify({ itemID = 280612, classID = 15, quality = 1 }, profile) == "special"
    and classify({ itemID = 6265, classID = 7, quality = 1 }, profile) == "special"
    and classify({ itemID = 2512, classID = 6, subclassID = 2, quality = 1 }, profile) == "special")
  options = checkClient(false, false)
  assert(options["item:280612"].hidden(), "The Forever-only torch must not appear on other clients.")
  assert(classify({ itemID = 22461, classID = 15, quality = 1 }, profile) == "special"
    and classify({ itemID = 46978, classID = 4, quality = 1 }, profile) == "special",
    "Other Classic clients must include later enchanting rods and the combined Shaman totem")
  options.rods.set(nil, false)
  options.totems.set(nil, false)
  assert(classify({ itemID = 22461, classID = 15, quality = 1 }, profile) ~= "special"
    and classify({ itemID = 46978, classID = 4, quality = 1 }, profile) ~= "special",
    "Grouped choices must also control later Classic additions")
  retail, forever = false, true
  profile.essentialItems, profile.customEssentialItems = saved, {}
  refreshes = savedRefreshes
end
local tinderOption = bagOptions.essentials.args["item:4471"]
assert(tinderOption and tinderOption.get()
  and not SlackHacks.dbDefaults.profile.listviewBag.essentialItems.arrows
  and not SlackHacks.dbDefaults.profile.listviewBag.essentialItems.soulShards,
  "Built-in Essentials must include Flint and Tinder and keep consumed exceptions disabled by default")
SlackHacks.db.profile.listviewBag.essentialItems[4471] = false
assert(not tinderOption.get(), "The restored Essentials option must preserve an existing saved opt-out")
SlackHacks.db.profile.listviewBag.essentialItems[4471] = nil
assert(not bagOptions.autoAHMode and SlackHacks.dbDefaults.profile.listviewBag.autoAHMode == nil,
  "Selling View's Auction House behavior must not require a saved mode option")
local inventoryOptions = getOptions().args.inventory.args
assert(inventoryOptions.overview.order < inventoryOptions.hideBagsFrame.order
  and inventoryOptions.hideBagsFrame.order < inventoryOptions.autoSellGreyItems.order
  and inventoryOptions.hideBagsFrame.order < inventoryOptions.autoRepairGroup.order
  and inventoryOptions.hideBagsFrame.order < inventoryOptions.inventoryLog.order
  and inventoryOptions.hideBagsFrame.order < inventoryOptions.listviewBag.order,
  "Hide Bags Frame must be the first option beneath the Inventory overview.")
local logGroup = inventoryOptions.inventoryLog
local logOption = logGroup.args.enabled
SlackHacks.db.profile.inventory = { inventoryLogEnabled = false }
assert(logGroup.name == "Inventory Log" and logGroup.order < inventoryOptions.listviewBag.order
  and logOption.name == "Enable Inventory Log Module" and not logOption.get()
  and SlackHacks.dbDefaults.profile.inventoryLog.enabled == false)
assert(logGroup.args.entriesToKeep.get() == "3000" and logGroup.args.entriesToKeep.validate(nil, "12") == true
  and logGroup.args.entriesToKeep.validate(nil, "1.5") ~= true and logGroup.args.entriesToKeep.disabled())
local sourceOptions = logGroup.args.actionsToLog.args
local expectedSources = { "Loot", "Quest", "Gather", "Vendor", "Auction House", "Mail", "Bank", "Guild Bank",
  "Destroyed", "Trade" }
assert(#SlackHacks.InventoryLog.SOURCES == #expectedSources, "The recording controls must list exactly the requested sources")
for _, source in ipairs(expectedSources) do assert(sourceOptions[source], "Missing recording source: " .. source) end
for _, source in ipairs(SlackHacks.InventoryLog.SOURCES) do
  assert(sourceOptions[source.id].get() and sourceOptions[source.id].name == source.id)
end
assert(not sourceOptions.Created and not sourceOptions.Sold and not sourceOptions.Purchased
  and not sourceOptions.Unknown and not sourceOptions.Used,
  "Recording options must expose sources, not individual or retired actions")
sourceOptions.Vendor.set(nil, false)
assert(not sourceOptions.Vendor.get() and sourceOptions.Loot.get(),
  "Recording checkboxes must capture independent source keys")
local originalRequestClear, requestedClear = SlackHacks.InventoryLog.RequestClearLog, false
--- Capture the clear action without creating native frames.
function SlackHacks.InventoryLog:RequestClearLog() requestedClear = true end
logGroup.args.clearLog.func()
assert(requestedClear and not logGroup.args.clearLog.disabled, "Clear Log must remain available while disabled")
SlackHacks.InventoryLog.RequestClearLog = originalRequestClear
local originalSetLogging = SlackHacks.InventoryLog.SetLoggingEnabled
--- Record the Options toggle's delegation without initializing the inventory fixture.
---@param enabled boolean Logging preference.
function SlackHacks.InventoryLog:SetLoggingEnabled(enabled)
  SlackHacks.InventoryLog:GetSettings().enabled = enabled
end
logOption.set(nil, true)
assert(logOption.get(), "Options must delegate to the same logging preference used by bag menus")
SlackHacks.InventoryLog.SetLoggingEnabled = originalSetLogging
profile.trashItems.old = { name = "Marked Item", quality = 2, itemLevel = 1 }
profile.trashItems.uncached = { name = "Uncached" }
profile.trashItems.clear = true
local variantLink = "|cff0070dd|Hitem:42:123:0:0|h[Marked Item]|h|r"
local variant = junkVariantKey(variantLink, 3, 10, nil)
profile.trashItems[variant] = { name = "Marked Item", link = variantLink, icon = 123 }
profile.protectedItems.keep = true

local group = getOptions().args.inventory.args.listviewBag.args.autoVendorItems
local args = group.args
--- Encode a status key as an AceConfig-safe option key.
---@param value string Status key.
---@return string optionKey Encoded option key.
local function optionKey(value)
  return "item:" .. value:gsub(".", function(char) return ("%02x"):format(char:byte()) end)
end
assert(group.inline and args.clear.confirm and not args.clear.disabled())
local row = args[optionKey(exactKey)]
assert(row.type == "group" and row.inline and row.name == "")
assert(row.args.item.type == "description" and row.args.item.dialogControl == "InteractiveLabel"
  and row.args.item.name == "|T123:18:18|t " .. link and row.args.item.tooltipHyperlink == link)
assert(row.args.remove.type == "execute" and row.args.remove.name == "Remove"
  and row.args.item.order < row.args.remove.order
  and row.args.item.width == "relative" and type(row.args.remove.width) == "number"
  and row.args.remove.width * 170 >= 85
  and row.args.item.relWidth * 250 + row.args.remove.width * 170 <= 250,
  "Each item must have a sufficiently wide remove button to its right")
assert(args[optionKey("old")].args.item.name == "|T123:18:18|t " .. baseLink
  and args[optionKey("old")].args.item.tooltipHyperlink == baseLink and args.legacyInfo)
assert(args[optionKey("uncached")].args.item.name == "Uncached"
  and not args[optionKey("uncached")].args.item.tooltipHyperlink)
assert(args[optionKey("clear")].args.item.name == "clear", "Legacy keys must not collide with the clear button")
assert(args[optionKey(variant)].args.item.name == "|T123:18:18|t " .. variantLink
  and args[optionKey(variant)].args.item.tooltipHyperlink == variantLink,
  "Distinct item-link modifiers must have separate Junk entries.")
args[optionKey(variant)].args.remove.func()
assert(not profile.trashItems[variant] and profile.trashItems[exactKey],
  "Removing one copy's flag must not remove the other")
refreshes = 0
--- Invoke callbacks as Blizzard's securecallfunction does in the test environment.
---@param callback function Callback to invoke.
---@param ... any Callback arguments.
---@return any result Callback result.
function securecallfunction(callback, ...) return callback(...) end
assert(loadfile("Libs/Ace3/LibStub/LibStub.lua"))()
assert(loadfile("Libs/Ace3/CallbackHandler-1.0/CallbackHandler-1.0.lua"))()
assert(loadfile("Libs/Ace3/AceConfig-3.0/AceConfigRegistry-3.0/AceConfigRegistry-3.0.lua"))()
local registry = LibStub("AceConfigRegistry-3.0")
registry:RegisterOptionsTable("VendorItems", function()
  return getOptions().args.inventory.args.listviewBag.args.autoVendorItems
end)
registry:GetOptionsTable("VendorItems", "dialog", "Test-1.0")
local otherProfile = { trashItems = { other = { name = "Uncached" } } }
SlackHacks.db.profile.listviewBag = otherProfile
local otherArgs = registry:GetOptionsTable("VendorItems", "dialog", "Test-1.0").args
assert(not otherArgs[optionKey("other")] and otherArgs[optionKey(exactKey)],
  "Options must retain the current character's flags across profile changes")
SlackHacks.db.char.listviewBag = otherProfile
otherArgs = registry:GetOptionsTable("VendorItems", "dialog", "Test-1.0").args
assert(otherArgs[optionKey("other")] and not otherArgs[optionKey(exactKey)], "Options must follow character changes")
SlackHacks.db.char.listviewBag = profile
SlackHacks.db.profile.listviewBag = profile
args = registry:GetOptionsTable("VendorItems", "dialog", "Test-1.0").args
args[optionKey("old")].args.remove.func()
assert(not profile.trashItems.old and profile.trashItems[exactKey] == legacy and refreshes == 1)
assert(not getOptions().args.inventory.args.listviewBag.args.autoVendorItems.args[optionKey("old")],
  "Deleting an item must remove its row from the options")
args[optionKey(exactKey)].args.remove.func()
assert(not profile.trashItems[key] and profile.trashItems.uncached and profile.protectedItems.keep and refreshes == 2,
  "Deleting a linked item must leave other items and protection flags untouched")

local list = profile.trashItems
args.clear.func()
assert(next(list) == nil and profile.trashItems == list and profile.protectedItems.keep)
assert(refreshes == 3 and getOptions().args.inventory.args.listviewBag.args.autoVendorItems.args.clear.disabled())
assert(getOptions().args.inventory.args.listviewBag.args.autoVendorItemsOnce == nil,
  "One-time Junk marks must not have an options list.")

local auctionKey = "Auction Item\0313\03110\031"
local auctionLink = "|cff0070dd|Hitem:43:0:0:0|h[Auction Item]|h|r"
profile.auctionItems[auctionKey] = {
  name = "Auction Item", link = auctionLink, icon = 124,
}
local auctionGroup = getOptions().args.inventory.args.listviewBag.args.autoAuctionItems
local auctionArgs = auctionGroup.args
assert(auctionGroup.inline and auctionArgs.clear.confirm
  and auctionArgs[optionKey(auctionKey)].args.item.tooltipHyperlink == auctionLink,
  "Auction Always marks must appear in their own options group.")
auctionArgs[optionKey(auctionKey)].args.remove.func()
assert(not profile.auctionItems[auctionKey] and refreshes == 4,
  "Auction Always marks must be removable from Options.")

local bankKey = "Bank Item\0313\03110\031"
local bankLink = "|cff0070dd|Hitem:44:0:0:0|h[Bank Item]|h|r"
profile.bankItems[bankKey] = { name = "Bank Item", link = bankLink, icon = 125 }
local bankGroup = getOptions().args.inventory.args.listviewBag.args.autoBankItems
local bankArgs = bankGroup.args
assert(bankGroup.inline and bankArgs.clear.confirm
  and bankArgs[optionKey(bankKey)].args.item.tooltipHyperlink == bankLink,
  "Bank Always marks must appear in their own options group.")
bankArgs.clear.func()
assert(not next(profile.bankItems) and refreshes == 5,
  "The Bank Always list must support clearing from Options.")

-- Essentials settings preserve the existing defaults and allow inventory-backed custom items.
local bagOptions = getOptions().args.inventory.args.listviewBag.args
local autoDeposit = bagOptions.autoDepositBankItems
assert(autoDeposit.name == "Auto-Deposit Bank Flagged Items" and autoDeposit.get() == false
  and autoDeposit.order < bagOptions.autoSellMarkedItems.order)
autoDeposit.set(nil, true)
assert(profile.autoDepositBankItems)
autoDeposit.set(nil, false)
local essentials = bagOptions.essentials
assert(essentials.inline and essentials.name == '"Essentials" Filter Items'
  and essentials.order > bagOptions.autoBankItems.order)
assert(essentials.args.description.name == "These items are common to all players but you usually don't interact with them directly.")
for _, item in ipairs(module.ESSENTIAL_ITEMS) do
  local option = essentials.args[item.group or "item:" .. item.id]
  if not option.hidden() then assert(option.get(), item.name .. " must be checked by default") end
end
assert(not essentials.args.arrows.get() and not essentials.args.soulShards.get())
essentials.args["item:6948"].set(nil, false)
assert(not essentials.args["item:6948"].get())
essentials.args["item:6948"].set(nil, true)
essentials.args.arrows.set(nil, true)
assert(essentials.args.arrows.get())
essentials.args.arrows.set(nil, false)

local previousContainer, previousItem = C_Container, C_Item
local searchSlots = {
  [0] = {
    { itemID = 100, itemName = "Healing Herb", hyperlink = "healing-link", iconFileID = 1000, isFiltered = true },
    { itemID = 100, itemName = "Healing Herb", hyperlink = "healing-link", iconFileID = 1000 },
    { itemID = 101, itemName = "Silver Herb", hyperlink = "silver-link", iconFileID = 1001 },
    { itemID = 103 },
    { itemID = 104 },
  },
  [5] = { { itemID = 102, itemName = "Rare Herb", hyperlink = "rare-link", iconFileID = 1002 } },
}
local stalePresent = true
local globalSearchChanged = false
C_Container = {
  GetContainerNumSlots = function(bagID) return searchSlots[bagID] and #searchSlots[bagID] or 0 end,
  GetContainerItemInfo = function(bagID, slot)
    local item = searchSlots[bagID][slot]
    if item.itemID == 102 and not stalePresent then return nil end
    return item
  end,
  SetItemSearch = function() globalSearchChanged = true end,
}
C_Item = { GetItemInfo = function(id)
  if id == 104 then return "Hidden Herb", "hidden-link", 1, 1, nil, nil, nil, nil, nil, 1004 end
end }
local messages = {}
SlackHacks.prn = function(message) messages[#messages + 1] = message end
local custom = getOptions().args.inventory.args.listviewBag.args.essentials.args.customItems
assert(custom.inline and custom.name == "Custom Essential Items")
registry:RegisterOptionsTable("Essentials", function()
  return getOptions().args.inventory.args.listviewBag.args.essentials
end)
registry:GetOptionsTable("Essentials", "dialog", "Test-1.0")
local customArgs = custom.args
assert(not customArgs.empty.hidden() and customArgs.results.style == "radio" and customArgs.results.hidden(),
  "Custom Essentials must show an empty list and use a search-result list rather than a dropdown")
assert(customArgs.search.dialogControl == "SlackHacksEssentialSearch")

local registerSearchControl = upvalue(SlackHacks.registerOptions, "registerEssentialSearchControl")
local constructors = {}
local fakeGUI = {}
--- Check whether a test widget was registered.
---@param kind string Widget type.
---@return number|nil version Registered version.
function fakeGUI:GetWidgetVersion(kind) return constructors[kind] and 1 end
--- Capture a widget constructor.
---@param kind string Widget type.
---@param constructor function Widget constructor.
function fakeGUI:RegisterWidgetType(kind, constructor) constructors[kind] = constructor end
--- Create a mock AceGUI edit box.
---@return table widget Mock edit box.
function fakeGUI:Create()
  local editbox = { focused = false, cursor = 0 }
  --- Return whether the edit box has focus.
  ---@return boolean focused Focus state.
  function editbox:HasFocus() return self.focused end
  --- Return the cursor position.
  ---@return number position Cursor position.
  function editbox:GetCursorPosition() return self.cursor end
  --- Update the cursor position.
  ---@param value number Cursor position.
  function editbox:SetCursorPosition(value) self.cursor = value end
  local widget = { editbox = editbox, events = {}, userdata = {} }
  --- Reset the mock widget for use.
  function widget:OnAcquire() end
  --- Record whether the confirmation button is disabled.
  ---@param value boolean Disabled state.
  function widget:DisableButton(value) self.buttonDisabled = value end
  --- Register a widget event.
  ---@param event string Event name.
  ---@param callback function Event callback.
  function widget:SetCallback(event, callback) self.events[event] = callback end
  --- Read a widget userdata value.
  ---@param key string Userdata key.
  ---@return any value Stored value.
  function widget:GetUserData(key) return self.userdata[key] end
  --- Give the edit box focus.
  function widget:SetFocus() self.editbox.focused = true end
  --- Fire a registered widget event.
  ---@param event string Event name.
  ---@param ... any Event arguments.
  ---@return any result Callback result.
  function widget:Fire(event, ...) return self.events[event](self, event, ...) end
  return widget
end
SlackHacks.LibStub = function(name)
  assert(name == "AceGUI-3.0")
  return fakeGUI
end
registerSearchControl()
registerSearchControl()
SlackHacks.LibStub = nil
local root = {}
local replacement
local commit
commit = function(widget, _, value)
  customArgs.search.set(nil, value)
  widget.editbox.focused = false
  replacement = constructors.SlackHacksEssentialSearch()
  replacement:OnAcquire()
  replacement.userdata.rootframe = root
  replacement:SetCallback("OnEnterPressed", commit)
end
local live = constructors.SlackHacksEssentialSearch()
live:OnAcquire()
live.userdata.rootframe = root
live:SetCallback("OnEnterPressed", commit)
live.editbox.focused, live.editbox.cursor = true, 3
live:Fire("OnTextChanged", "her")
assert(customArgs.search.get() == "her" and not customArgs.results.hidden()
  and replacement.editbox.focused and replacement.editbox.cursor == 3 and replacement.buttonDisabled,
  "Typing must update results immediately and restore focus and cursor after the panel rebuilds")
replacement.editbox.cursor = 8
replacement:Fire("OnTextChanged", "healing ")
assert(customArgs.search.get() == "healing " and customArgs.results.get() == 100
  and replacement.editbox.focused and replacement.editbox.cursor == 8,
  "Typing must preserve spaces and continue working after a rebuild")
replacement.editbox.focused = false
replacement:Fire("OnTextChanged", "ignored")
assert(customArgs.search.get() == "healing ", "Programmatic text changes must not start a search")

customArgs.search.set(nil, "  HeRb  ")
local values = customArgs.results.values()
local sorting = customArgs.results.sorting()
assert(values[100] and values[101] and values[102] and values[104] and not values[103]
  and #sorting == 4 and sorting[1] == 100 and sorting[2] == 104 and sorting[3] == 102 and sorting[4] == 101)
assert(not customArgs.results.disabled() and not customArgs.results.hidden()
  and customArgs.add.disabled() and not globalSearchChanged,
  "Search must include filtered and reagent-bag items without changing Blizzard's bag search")
assert(customArgs.searchStatus.name():find("still loading", 1, true),
  "Uncached item names must be reported")
customArgs.results.set(nil, 102)
assert(not customArgs.add.disabled())
stalePresent = false
customArgs.add.func()
assert(not profile.customEssentialItems[102] and messages[#messages]:find("no longer in your bags", 1, true),
  "A stale result must not add an item that left the inventory")
stalePresent = true
customArgs.search.set(nil, "healing")
assert(customArgs.results.get() == 100, "A single distinct match must be selected automatically")
customArgs.add.func()
assert(profile.customEssentialItems[100].link == "healing-link" and profile.customEssentialItems[100].icon == 1000)
customArgs = getOptions().args.inventory.args.listviewBag.args.essentials.args.customItems.args
assert(customArgs["item:100"].args.item.name == "|T1000:18:18|t healing-link"
  and customArgs["item:100"].args.item.tooltipHyperlink == "healing-link"
  and customArgs["item:100"].order < customArgs.divider.order
  and customArgs.divider.type == "header" and customArgs.divider.order < customArgs.searchHint.order
  and customArgs["item:100"].args.remove.name == "Remove" and customArgs.empty.hidden(),
  "Saved custom items must appear as removable rows separated from the search controls")
customArgs.results.set(nil, 100)
assert(customArgs.add.disabled(), "Already-added items must not be added twice")
customArgs.search.set(nil, "herb")
customArgs.results.set(nil, 101)
customArgs.add.func()
customArgs = getOptions().args.inventory.args.listviewBag.args.essentials.args.customItems.args
assert(customArgs["item:100"] and customArgs["item:101"], "Each saved custom item must have its own row")
customArgs["item:100"].args.remove.func()
assert(not profile.customEssentialItems[100] and profile.customEssentialItems[101]
  and not getOptions().args.inventory.args.listviewBag.args.essentials.args.customItems.args["item:100"],
  "Removing a custom Essential must remove only its saved rule and options row")
customArgs["item:101"].args.remove.func()
assert(getOptions().args.inventory.args.listviewBag.args.essentials.args.customItems.args.empty.hidden() == false,
  "The empty-list message must return after removing the last item")
customArgs.search.set(nil, "absent")
assert(customArgs.results.disabled() and customArgs.add.disabled())

SlackHacks.db.profile.listviewBag = profile
SlackHacks.db.profile.listviewBag = otherProfile
assert(customArgs.search.get() == "", "Search state must not leak between profiles")
SlackHacks.db.profile.listviewBag = profile
C_Container, C_Item = previousContainer, previousItem

-- Both the portrait menu and Ace options use the same auto-sell confirmation.
SlackHacks.db.profile.inventory = { autoSellGreyItems = true }
profile.autoSellMarkedItems = true
profile.trackCrestCurrencies = true
--- Select the Retail client for the settings menu.
---@return boolean retailClient
function SlackHacks.isRetail() return true end
GameTooltip = { Hide = function() end }
StaticPopupDialogs = {}
local popup
--- Capture the confirmation and its profile.
---@param kind string Popup identifier.
---@param _ any Unused text argument.
---@param __ any Unused text argument.
---@param data table Profile captured by the popup.
---@return table dialog Mock dialog.
function StaticPopup_Show(kind, _, __, data) popup = { kind = kind, data = data }; return popup end
local menuEntries = {}
MenuUtil = {
  CreateContextMenu = function(anchor, build)
    menuEntries = {}
    local root = {
      CreateButton = function(_, text, select)
        local entry = { select = select }
        function entry:CreateRadio(label, checked, choose)
          menuEntries[label] = { checked = checked, select = choose }
        end
        menuEntries[text] = entry
        return entry
      end,
      CreateCheckbox = function(_, text, checked, select)
        local entry = { checked = checked, select = select }
        function entry:SetEnabled(value) self.enabled = value end
        menuEntries[text] = entry
        return entry
      end,
    }
    build(anchor, root)
  end,
}
local buildFrame = upvalue(module.OnEnable, "buildFrame")
local openBagSettings = upvalue(buildFrame, "openBagSettingsMenu")
local originalOpenOptions = SlackHacks.openOptions
local openedGroup
SlackHacks.openOptions = function(...) openedGroup = { ... } end
local switched
upvalue(openBagSettings, "setShowListviewBag", function(value) switched = value end)
openBagSettings({})
assert(menuEntries["Switch back to default bags"] and menuEntries["Auto-Sell Junk"].checked()
  and not menuEntries["Footer Display"] and not menuEntries.Crests and not menuEntries.Supplies)
local depositMenu = menuEntries["Auto-Deposit Bank Items"]
assert(depositMenu and not depositMenu.checked())
depositMenu.select()
assert(profile.autoDepositBankItems and autoDeposit.get(),
  "The menu must enable the existing auto-deposit option.")
local originalBankFrame, originalDeposit = BankFrame, module.DepositBankFlaggedItems
local deposits = 0
BankFrame = { IsShown = function() return true end }
module.DepositBankFlaggedItems = function() deposits = deposits + 1 end
depositMenu.select()
assert(not profile.autoDepositBankItems and deposits == 0)
autoDeposit.set(nil, true)
assert(depositMenu.checked() and deposits == 1,
  "Enabling auto-deposit through Options must update the menu and deposit at an open bank.")
depositMenu.select()
depositMenu.select()
assert(profile.autoDepositBankItems and deposits == 2,
  "Enabling auto-deposit through the menu must also deposit at an open bank.")
autoDeposit.set(nil, false)
BankFrame, module.DepositBankFlaggedItems = originalBankFrame, originalDeposit
menuEntries["Open Settings"].select()
assert(openedGroup[1] == "inventory" and openedGroup[2] == "listviewBag")
menuEntries["Switch back to default bags"].select()
assert(switched == false)
assert(not getOptions().args.inventory.args.listviewBag.args.footerDisplay,
  "Ace options must not expose the removed footer preference")
menuEntries["Auto-Sell Junk"].select()
assert(not profile.autoSellMarkedItems and SlackHacks.db.profile.inventory.autoSellGreyItems)
assert(popup.kind == "SLACKHACKS_DISABLE_AUTO_SELL_GREYS", "Disabling must ask about the separate grey option")
-- Dismissing the prompt leaves the independent grey option enabled.
profile.autoSellMarkedItems = true
local autoOption = getOptions().args.inventory.args.listviewBag.args.autoSellMarkedItems
autoOption.set(nil, false)
StaticPopupDialogs.SLACKHACKS_DISABLE_AUTO_SELL_GREYS.OnAccept(nil, popup.data)
assert(not profile.autoSellMarkedItems and not SlackHacks.db.profile.inventory.autoSellGreyItems)

profile.autoSellMarkedItems = true
SlackHacks.db.profile.inventory.autoSellGreyItems = true
autoOption.set(nil, false)
profile.autoSellMarkedItems = true
SlackHacks.prn = function() end
StaticPopupDialogs.SLACKHACKS_DISABLE_AUTO_SELL_GREYS.OnAccept(nil, popup.data)
assert(SlackHacks.db.profile.inventory.autoSellGreyItems, "A stale prompt must not change a re-enabled setting")

local legacy
MenuUtil = nil
--- Capture the legacy settings menu.
---@param entries table Menu entries.
function EasyMenu(entries) legacy = entries end
openBagSettings({})
assert(legacy[1].text == "Switch back to default bags"
  and legacy[2].text == "Auto-Deposit Bank Items"
  and legacy[3].text == "Auto-Sell Junk" and legacy[4].text == "Open Inventory Log"
  and legacy[5].text == "Open Settings" and not legacy[6])
assert(legacy[2].isNotRadio and legacy[2].keepShownOnClick and not legacy[2].checked())
legacy[2].func()
assert(profile.autoDepositBankItems and autoDeposit.get(),
  "The legacy menu must toggle the same auto-deposit setting.")
openedGroup = nil
legacy[5].func()
assert(openedGroup[1] == "inventory" and openedGroup[2] == "listviewBag")
profile.enabled = false
openedGroup = nil
legacy[5].func()
legacy[2].func()
assert(not openedGroup, "A disabled module must not open settings from a stale menu")
assert(profile.autoDepositBankItems, "A disabled module must not toggle auto-deposit from a stale menu")
profile.enabled = true
autoDeposit.set(nil, false)
SlackHacks.openOptions = originalOpenOptions
SlackHacks.isRetail = function() return false end
openBagSettings({})
assert(legacy[2].text == "Auto-Deposit Bank Items"
  and legacy[3].text == "Auto-Sell Junk" and legacy[4].text == "Open Inventory Log"
  and legacy[5].text == "Open Settings",
  "Other clients must not offer the removed footer choice")
assert(profile.trackCrestCurrencies, "Removing the footer choice must not alter saved preferences")

local nativeMenus = {}
Menu = { ModifyMenu = function(tag, builder) nativeMenus[tag] = builder end }
local installBagMenuOptions = upvalue(module.OnEnable, "installBagMenuOptions")
installBagMenuOptions()
YES, NO = "Yes", "No"
local originalEnabled, originalEnable, originalNotice = module.IsEnabled, module.Enable, SlackHacks.prn
local active, enableCalls, notices = true, 0, {}
--- Track actual module state independently of saved settings.
---@return boolean enabled Module state.
function module:IsEnabled() return active end
--- Capture confirmed module activation and its normal view-opening lifecycle.
function module:Enable() active = true; enableCalls = enableCalls + 1; switched = true end
--- Capture rejected confirmations and unavailable native popups.
---@param message string Failure message.
function SlackHacks.prn(message) notices[#notices + 1] = message end
for _, tag in ipairs({ "MENU_CONTAINER_FRAME", "MENU_CONTAINER_FRAME_COMBINED" }) do
  local label, actions = nil, {}
  local root = {
    CreateDivider = function() end,
    CreateTitle = function(_, text) assert(text == "|cffffd100SlackHacks|r") end,
    CreateCheckbox = function() error("The Inventory Log menu must not add a checkbox") end,
    --- Capture both bag and ledger entry points.
    ---@param text string Button label.
    ---@param select function Click callback.
    CreateButton = function(_, text, select)
      actions[text] = select
      if text ~= "Open Inventory Log" then label = text end
    end,
  }
  nativeMenus[tag](nil, root)
  assert(label == "Switch to Listview Bag")
  profile.enabled, active, switched, popup = true, true, false, nil
  actions[label]()
  assert(switched and not popup,
    "An enabled Listview Bag must switch views without an enable confirmation")
  profile.enabled = false
  active, switched, popup = false, false, nil
  label = nil
  nativeMenus[tag](nil, root)
  assert(label == "Switch to Listview Bag", "Blizzard's menu must remain available without replacement bags")
  actions[label]()
  assert(popup.kind == "SLACKHACKS_ENABLE_LISTVIEW_BAG"
    and StaticPopupDialogs[popup.kind].button2 == NO
    and not profile.enabled and not active and not switched,
    "Declining an enable offer must leave the module and Blizzard bag view unchanged")
  local callsBefore = enableCalls
  StaticPopupDialogs[popup.kind].OnAccept(nil, popup.data)
  assert(profile.enabled and active and switched and enableCalls == callsBefore + 1,
    "Accepting must enable Listview Bag and open its view")
  profile.enabled, switched, popup = false, false, nil
  actions[label]()
  assert(popup and not profile.enabled and not switched,
    "A disabled saved setting must require confirmation even if the module is still active")
  StaticPopupDialogs[popup.kind].OnAccept(nil, popup.data)
  assert(profile.enabled and switched and enableCalls == callsBefore + 1,
    "Confirming an already active module must show its view without restarting it")
  profile.enabled, active = false, false
  actions[label]()
  local offer, oldProfile, noticeCount = popup.data, SlackHacks.db.profile, #notices
  SlackHacks.db.profile = { listviewBag = { enabled = false } }
  StaticPopupDialogs[popup.kind].OnAccept(nil, offer)
  assert(not SlackHacks.db.profile.listviewBag.enabled and enableCalls == callsBefore + 1
    and #notices == noticeCount + 1, "A stale offer must not enable replacement bags in a new profile")
  SlackHacks.db.profile = oldProfile
  oldProfile.listviewBag = { enabled = false }
  noticeCount = #notices
  StaticPopupDialogs[popup.kind].OnAccept(nil, offer)
  assert(not oldProfile.listviewBag.enabled and enableCalls == callsBefore + 1
    and #notices == noticeCount + 1, "Replacing settings within the same profile must invalidate a prior enable offer")
  oldProfile.listviewBag = profile
  local showPopup = StaticPopup_Show
  --- Simulate failure to display the native enable confirmation.
  function StaticPopup_Show() return nil end
  noticeCount = #notices
  actions[label]()
  assert(not profile.enabled and enableCalls == callsBefore + 1
    and #notices == noticeCount + 1, "A missing confirmation must report failure without enabling or switching bags")
  StaticPopup_Show = showPopup
  profile.enabled, active = true, true
end
module.IsEnabled, module.Enable, SlackHacks.prn = originalEnabled, originalEnable, originalNotice

-- Group navigation must open rather than toggle closed on every settings backend.
local selected, openedCategory, hiddenPanel, openedDialog, closedDialog
local dialog = {
  OpenFrames = { SlackHacks = { IsShown = function() return true end } },
  SelectGroup = function(_, ...) selected = { ... } end,
  Open = function(_, name) openedDialog = name end,
  Close = function(_, name) closedDialog = name end,
}
SlackHacks.LibStub = function(name)
  assert(name == "AceConfigDialog-3.0")
  return dialog
end
local inCombat = false
--- Supply the combat state for settings-panel fallback.
---@return boolean locked Whether the player is in combat.
function InCombatLockdown() return inCombat end
SettingsPanel = { IsShown = function() return true end }
--- Record a request to hide the modern settings panel.
---@param panel table Panel to hide.
function HideUIPanel(panel) hiddenPanel = panel end
Settings = { OpenToCategory = function(category) openedCategory = category end }
SlackHacks.configCategoryID = 19
SlackHacks.openOptions("inventory", "listviewBag")
assert(selected[1] == "SlackHacks" and selected[2] == "inventory" and selected[3] == "listviewBag"
  and openedCategory == 19 and not hiddenPanel)
SlackHacks.openOptions()
assert(hiddenPanel == SettingsPanel, "The existing settings toggle must still close an open panel")

SettingsPanel, Settings = nil, nil
SlackHacks.configDialog = {}
InterfaceOptionsFrame = { IsShown = function() return true end, Hide = function() hiddenPanel = "legacy" end }
--- Record the legacy settings category opened.
---@param category table Category to open.
function InterfaceOptionsFrame_OpenToCategory(category) openedCategory = category end
openedCategory, hiddenPanel = nil, nil
SlackHacks.openOptions("inventory", "listviewBag")
assert(openedCategory == SlackHacks.configDialog and not hiddenPanel)
SlackHacks.openOptions()
assert(hiddenPanel == "legacy", "The legacy settings toggle must still close an open panel")

inCombat = true
SlackHacks.openOptions("inventory", "listviewBag")
assert(openedDialog == "SlackHacks", "Group navigation in combat must open the standalone dialog")
SlackHacks.openOptions()
assert(closedDialog == "SlackHacks", "The standalone settings toggle must still close an open dialog")

-- Exercise real AceDB defaults and logout/reload with a pre-existing profile.
UnitFactionGroup = function() return "Alliance" end
GetLocale = function() return "enUS" end
UnitClass = function() return "Mage", "MAGE" end
UnitRace = function() return "Human", "Human" end
GetRealmName = function() return "Realm" end
UnitNameUnmodified = function() return "Player" end
GetCurrentRegionName = function() return "US" end
GetCurrentRegion = function() return 1 end
strlenutf8 = string.len
local dbFrame = { scripts = {}, RegisterEvent = function() end }
--- Capture AceDB's logout handler.
---@param event string Script name.
---@param handler function Script callback.
function dbFrame:SetScript(event, handler) self.scripts[event] = handler end
CreateFrame = function() return dbFrame end
assert(loadfile("Libs/Ace3/AceDB-3.0/AceDB-3.0.lua"))()
local saved = { profiles = { Default = { inventoryLog = { actionsToLog = {
  Mailed = false, Sent = true, Sold = false, Purchased = false,
} }, listviewBag = {
  enabled = true, categoryFilters = { special = false }, trashItems = { retained = true },
} } } }
local aceDB = LibStub("AceDB-3.0")
local oldDB = SlackHacks.db
SlackHacks.db = aceDB:New(saved, SlackHacks.dbDefaults, true)
local mailSettings = SlackHacks.InventoryLog:GetSettings().actionsToLog
assert(mailSettings.Mail == false and mailSettings.Sent == true and rawget(mailSettings, "Mailed") == nil,
  "Real AceDB defaults must not override migrated mail opt-outs or an explicit Sent preference")
assert(SlackHacks.InventoryLog:GetSettings().sourcesToLog.Vendor == false
  and SlackHacks.InventoryLog:GetSettings().sourcesToLog.Mail ~= false,
  "Real AceDB must migrate disabled and mixed recording choices to their source groups")
SlackHacks.InventoryLog:GetSettings().sourcesToLog.Vendor = true
local savedBag = SlackHacks.db.profile.listviewBag
assert(not savedBag.categoryFilters.special and savedBag.trashItems.retained
  and not savedBag.essentialItems.arrows and not savedBag.essentialItems.soulShards
  and not savedBag.autoDepositBankItems,
  "Existing profiles must keep auto-deposit disabled by default")
local characterFlags = SlackHacks.db.char.listviewBag
characterFlags.protectedItems.characterOnly = { name = "Protected" }
characterFlags.mailByProfile.Default = { mailAssignments = { characterOnly = 3 }, mailQueues = {} }
SlackHacks.db:SetProfile("Another")
assert(SlackHacks.db.char.listviewBag.protectedItems.characterOnly
  and not SlackHacks.db.profile.listviewBag.protectedItems,
  "Real AceDB must retain character flags across profile switches without creating shared defaults")
SlackHacks.db:SetProfile("Default")
local persistedOptions = getOptions().args.inventory.args.listviewBag.args.essentials.args
assert(persistedOptions["item:6948"].get(), "Existing profiles must keep built-in Essentials enabled")
persistedOptions["item:6948"].set(nil, false)
persistedOptions.arrows.set(nil, true)
savedBag.customEssentialItems[100] = { name = "Healing Herb", link = "healing-link", icon = 1000 }
dbFrame.scripts.OnEvent(dbFrame, "PLAYER_LOGOUT")
SlackHacks.db = aceDB:New(saved, SlackHacks.dbDefaults, true)
savedBag = SlackHacks.db.profile.listviewBag
assert(savedBag.essentialItems[6948] == false and savedBag.essentialItems.arrows
  and savedBag.customEssentialItems[100].link == "healing-link"
  and not savedBag.categoryFilters.special and savedBag.trashItems.retained
  and SlackHacks.db.char.listviewBag.protectedItems.characterOnly
  and SlackHacks.db.char.listviewBag.mailByProfile.Default.mailAssignments.characterOnly == 3,
  "Custom settings must persist across logout without changing existing profile settings")
assert(SlackHacks.InventoryLog:GetSettings().sourcesToLog.Vendor ~= false,
  "Re-enabling a source must survive AceDB removing default-valued settings at logout")
SlackHacks.db.RegisterCallback(module, "OnProfileReset", "OnRecipientProfileReset")
SlackHacks.db.RegisterCallback(module, "OnProfileCopied", "OnRecipientProfileReset")
SlackHacks.db.RegisterCallback(module, "OnProfileDeleted", "OnRecipientProfileReset")
local savedFlags = SlackHacks.db.char.listviewBag
savedFlags.mailByProfile.Another = { mailAssignments = { characterOnly = 4 }, mailQueues = {} }
saved.char["Other - Realm"] = { listviewBag = { mailByProfile = {
  Default = { mailAssignments = { other = 3 } }, Another = { mailAssignments = { other = 4 } },
} } }
SlackHacks.db:ResetProfile()
assert(not savedFlags.mailByProfile.Default and not saved.char["Other - Realm"].listviewBag.mailByProfile.Default
  and savedFlags.mailByProfile.Another and savedFlags.protectedItems.characterOnly,
  "Resetting a profile must clear only its mail associations for all characters")
savedFlags.mailByProfile.Default = { mailAssignments = { characterOnly = 3 } }
SlackHacks.db:CopyProfile("Another")
assert(not savedFlags.mailByProfile.Default and savedFlags.mailByProfile.Another,
  "Copying a profile must invalidate the destination's mail associations")
SlackHacks.db:DeleteProfile("Another")
assert(not savedFlags.mailByProfile.Another and not saved.char["Other - Realm"].listviewBag.mailByProfile.Another,
  "Deleting a profile must clear its associations for every character")
SlackHacks.db = oldDB

-- Exercise the production startup block before AceDB fills defaults, including already-current v18 saves.
SlackHacks.LibStub = nil
local startupFile = assert(io.open("Init.lua"))
local startupSource = startupFile:read("*a")
startupFile:close()
local startupStart = assert(startupSource:find("function Self:OnInitialize()", 1, true))
local startupEnd = assert(startupSource:find("  -- One-time nudge", startupStart, true))
local migrationStart = assert(startupSource:find("local function migrateListviewBagOpeningProfile(profile)", 1, true))
local migrationEnd = assert(startupSource:find("--- Preserve each existing profile", migrationStart, true))
local initializeSavedSettings = assert(loadstring(startupSource:sub(migrationStart, migrationEnd - 1)
  .. startupSource:sub(startupStart, startupEnd - 1) .. "\nend"))
setfenv(initializeSavedSettings, SlackHacks)
initializeSavedSettings()
local oldSaved = _G.SlackHacksDB
_G.SlackHacksDB = {
  global = { configVersion = 18 },
  profiles = {
    Default = { inventory = { inventoryLogEnabled = true, autoRepair = true }, listviewBag = { enabled = true } },
    Explicit = { inventory = { inventoryLogEnabled = true },
      inventoryLog = { enabled = false, entriesToKeep = 17, actionsToLog = { Sold = false } },
      listviewBag = { enabled = true, showListviewBag = true } },
    Other = { inventory = { inventoryLogEnabled = true } },
  },
}
SlackHacks:OnInitialize()
assert(SlackHacks.InventoryLog:IsLoggingEnabled() and SlackHacks.db.profile.inventory.autoRepair
  and SlackHacks.db.profile.inventory.inventoryLogEnabled == nil,
  "Materialized AceDB defaults must not erase a saved v18 opt-in")
local migratedBag = SlackHacks.db.profile.listviewBag
assert(not migratedBag.interactions.all and not migratedBag.interactions.vendor and not migratedBag.clicks.all
  and not migratedBag.clicks.backpack and not migratedBag.bagBindings.backpack,
  "An implicit legacy false must survive real AceDB default materialization")
SlackHacks.db:SetProfile("Explicit")
assert(not SlackHacks.db.profile.listviewBag.interactions.all and SlackHacks.db.profile.listviewBag.interactions.vendor
  and SlackHacks.db.profile.listviewBag.interactions.bank and SlackHacks.db.profile.listviewBag.clicks.all
  and SlackHacks.db.profile.listviewBag.bagBindings.backpack
  and SlackHacks.db.profile.listviewBag.showListviewBag == nil,
  "An enabled legacy replacement must retain its opening behavior")
assert(not SlackHacks.InventoryLog:IsLoggingEnabled() and SlackHacks.InventoryLog:GetSettings().entriesToKeep == 17
  and SlackHacks.InventoryLog:GetSettings().actionsToLog.Sold == false
  and SlackHacks.InventoryLog:GetSettings().actionsToLog.Looted == true
  and SlackHacks.InventoryLog:GetSettings().actionsToLog.Purchased == true,
  "Explicit new settings and wildcard action defaults must survive startup")
SlackHacks.db:SetProfile("Other")
assert(SlackHacks.InventoryLog:IsLoggingEnabled(), "Inactive profiles must also preserve legacy opt-in")
dbFrame.scripts.OnEvent(dbFrame, "PLAYER_LOGOUT")
SlackHacks:OnInitialize()
assert(SlackHacks.InventoryLog:IsLoggingEnabled(), "Migrated opt-in must persist across logout/reload")
_G.SlackHacksDB.global.listviewBagOpeningVersion = 19
_G.SlackHacksDB.global.configVersion = nil
_G.SlackHacksDB.profiles.Default.listviewBag = { enabled = true }
SlackHacks:OnInitialize()
SlackHacks.db:SetProfile("Default")
assert(SlackHacks.db.profile.listviewBag.interactions.all and SlackHacks.db.profile.listviewBag.clicks.all
  and SlackHacks.db.profile.listviewBag.bagBindings.backpack,
  "A stripped default config version must not rerun an already-completed migration")
SlackHacks.db, _G.SlackHacksDB = oldDB, oldSaved
print("Listview bag vendor options tests passed")
