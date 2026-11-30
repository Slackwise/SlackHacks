-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_bank_deposit.lua

local profile = {
  enabled = true, bankItems = {}, bankItemsOnce = {}, protectedItems = {}, trashItems = {},
}
SlackHacks = setmetatable({ db = { profile = { listviewBag = profile } } }, { __index = _G })
-- Keep the existing fixture's profile and character data aliased for workflow tests.
profile.mailByProfile = { Default = profile }
SlackHacks.db.char = { listviewBag = profile }
SlackHacks.db.sv = { char = { Test = SlackHacks.db.char } }
--- Return the fixture's active profile.
---@return string profileName Profile name.
function SlackHacks.db:GetCurrentProfile() return "Default" end
SlackHacks.Self = SlackHacks
Enum = { ItemClass = {}, ItemQuality = { Common = 1 }, BankType = { Character = 1, Account = 2 } }
UIParent = {}
C_AuctionHouse = {}
C_Bank = {
  CanUseBank = function() return true end,
  IsItemAllowedInBankType = function() return true end,
}
ItemLocation = {}
--- Supply valid locations for bag items in the deposit tests.
---@return table location Mock item location.
function ItemLocation:CreateFromBagAndSlot()
  return { IsValid = function() return true end }
end
--- Supply the Listview Bag module.
---@return table module
function SlackHacks:NewModule() return { IsEnabled = function() return true end } end
--- Include the reagent bag in inventory scans.
---@return boolean modern
function SlackHacks.isRetailOrForever() return true end
--- Use the Retail-style client behavior for item metadata.
---@return boolean retail
function SlackHacks.isRetail() return true end
--- Disable Forever-only behavior in this test.
---@return boolean forever
function SlackHacks.isForever() return false end
--- Return a lightweight frame for module-load-time UI objects.
---@return table frame Mock frame.
function CreateFrame()
  local function noop() end
  local frame = setmetatable({}, { __index = function() return noop end })
  frame.SetOwner = noop
  frame.SetAllPoints = noop
  frame.RegisterEvent = noop
  frame.SetScript = noop
  return frame
end
--- Make the optional AceConfig registry unavailable.
---@return nil registry
function LibStub() return nil end

assert(loadfile("InventoryLog.lua"))()
assert(loadfile("ListviewBag.lua"))()

local module = SlackHacks.ListviewBag
local messages = {}
--- Record user-facing messages raised by deposit edge cases.
---@param message string Message to capture.
function SlackHacks.prn(message) messages[#messages + 1] = message end
--- Read or replace a named closure upvalue.
---@param fn function Closure to inspect.
---@param name string Upvalue name.
---@param replacement function|nil Optional replacement value.
---@return any value Original upvalue.
local function upvalue(fn, name, replacement)
  for index = 1, math.huge do
    local key, value = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then
      if replacement then debug.setupvalue(fn, index, replacement) end
      return value
    end
  end
  error("Missing upvalue: " .. name)
end

local collectGroups = upvalue(module.DepositBankFlaggedItems, "collectGroups")
local statusKey = upvalue(collectGroups, "itemStatusKey")
upvalue(collectGroups, "getUpgradeTrack", function() return nil end)
upvalue(collectGroups, "getBindInfo", function() return "", nil, false, false end)

local bankLink = "|cff0070dd|Hitem:105|h[Bank Item]|h|r"
local slots = {
  [1] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050, quality = 3 },
  [2] = { itemID = 106, itemName = "Keep Item", hyperlink = "keep-link", iconFileID = 1060, quality = 3 },
}
local deposits = {}
C_Container = {
  GetContainerNumSlots = function(bagID) return bagID == 0 and 2 or 0 end,
  GetContainerItemInfo = function(bagID, slot) return bagID == 0 and slots[slot] end,
  UseContainerItem = function(bagID, slot, _, bankType)
    deposits[#deposits + 1] = { bagID = bagID, slot = slot, bankType = bankType }
    slots[slot] = nil
  end,
}
C_Item = {
  GetItemInfo = function(link)
    if link == bankLink then return "Bank Item", bankLink, 3, 10 end
    if link == "keep-link" then return "Keep Item", "keep-link", 3, 10 end
  end,
  GetDetailedItemLevelInfo = function() return 10 end,
}
BankFrame = {
  IsShown = function() return true end,
  GetActiveBankType = function() return Enum.BankType.Character end,
}
local now = 0
GetTime = function() return now end
C_Timer = { After = function(delay, callback) now = now + delay; callback() end }

local key = statusKey("Bank Item", 3, 10, nil, bankLink)
local groups = collectGroups(true)
assert(#groups == 2 and groups[1].statusKey == key,
  "Banked item metadata must resolve to the saved flag key")
profile.bankItems[key] = { name = "Bank Item" }
module:DepositBankFlaggedItems()
assert(#deposits == 1 and deposits[1].bagID == 0 and deposits[1].slot == 1
  and deposits[1].bankType == Enum.BankType.Character and slots[2] ~= nil
  and profile.bankItems[key] == nil,
  "Only flagged items should deposit, and the flag clears after the item leaves the bags")

do
  local a = "|Hitem:105:0:0:0:0:0:0:0:70:64:0:1:101|h[Bank Item]|h"
  local b = "|Hitem:105:0:0:0:0:0:0:0:70:64:0:1:102|h[Bank Item]|h"
  local variantKey = statusKey("Bank Item", 3, 10, nil, a)
  local getInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(link)
    if link == a or link == b then
      return "Bank Item", link, 3, 10, nil, nil, nil, 20, "", nil, 1, 7
    end
    return getInfo(link)
  end
  slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = a, quality = 3 }
  slots[2] = { itemID = 105, itemName = "Bank Item", hyperlink = b, quality = 3 }
  local collectMail = upvalue(module.OnMailSendSuccess, "collectRecipientMailItems")
  profile.mailRecipients = { [1] = { character = "Alt-Realm" } }
  profile.mailItems[variantKey], profile.mailAssignments[variantKey] = { link = a }, 1
  local mail = collectMail(profile)[1]
  assert(#mail == 1 and mail[1].link == a, "Mail must not collect another crafting variant.")
  profile.mailItems[variantKey], profile.mailAssignments[variantKey] = nil, nil
  profile.bankItemsOnce[variantKey] = { name = "Bank Item", link = a, quality = 3, itemLevel = 10 }
  local before = #deposits
  module:DepositBankFlaggedItems()
  assert(#deposits == before + 1 and not slots[1] and slots[2] and slots[2].hyperlink == b,
    "Bank Once must not deposit a different quality or bonus variant.")
  C_Item.GetItemInfo = getInfo
  slots[2] = { itemID = 106, itemName = "Keep Item", hyperlink = "keep-link", iconFileID = 1060, quality = 3 }
  deposits[#deposits] = nil
end

slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050, quality = 3 }
profile.bankItemsOnce[key] = { name = "Bank Item", link = bankLink, quality = 3, itemLevel = 10 }
module:DepositBankFlaggedItems()
assert(#deposits == 2 and profile.bankItemsOnce[key] == nil,
  "A one-time Bank mark must deposit its item and clear after it leaves the bags.")

slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050, quality = 3 }
profile.bankItems[key] = { name = "Bank Item" }
C_Bank.IsItemAllowedInBankType = function() return false end
module:DepositBankFlaggedItems()
assert(#deposits == 2 and profile.bankItems[key],
  "Items disallowed by the selected bank must remain flagged")

C_Bank.IsItemAllowedInBankType = function() return true end
C_Item.CanBeRefunded = function() return true end
module:DepositBankFlaggedItems(Enum.BankType.Account)
assert(#deposits == 2 and profile.bankItems[key],
  "Refundable items must remain flagged rather than bypass Blizzard's account-bank confirmation")

C_Item.CanBeRefunded = nil
C_Container.UseContainerItem = function(bagID, slot, _, bankType)
  deposits[#deposits + 1] = { bagID = bagID, slot = slot, bankType = bankType }
end
module:DepositBankFlaggedItems()
assert(#deposits == 3 and profile.bankItems[key],
  "A Bank flag must remain when the attempted deposit is not reflected in inventory")

profile.bankItems[key] = nil
local cursor
GetCursorInfo = function() if cursor then return "item", 105, bankLink end end
C_Container.GetContainerNumSlots = function(bagID) return bagID == 0 and 3 or 0 end
C_Container.GetContainerNumFreeSlots = function() return 0, 0 end
C_Container.SplitContainerItem = function(_, slot, amount)
  slots[slot].stackCount = slots[slot].stackCount - amount
  cursor = amount
end
C_Container.PickupContainerItem = function(_, slot)
  slots[slot] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink,
    iconFileID = 1050, quality = 3, stackCount = cursor }
  cursor = nil
end
C_Container.UseContainerItem = function(bagID, slot, _, bankType)
  deposits[#deposits + 1] = { bagID = bagID, slot = slot, bankType = bankType, count = slots[slot].stackCount }
  slots[slot] = nil
end
slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050,
  quality = 3, stackCount = 10 }
profile.bankItemsOnce[key] = { name = "Bank Item", link = bankLink, quality = 3, itemLevel = 10, remaining = 3 }
module:DepositBankFlaggedItems()
assert(slots[1].stackCount == 7 and not slots[3] and deposits[#deposits].count == 3
  and not profile.bankItemsOnce[key], "A partial Bank Once quantity must split and deposit only the requested items")

slots[1].stackCount = 7
local flag = { name = "Bank Item", link = bankLink, quality = 3, itemLevel = 10, remaining = 10 }
profile.bankItemsOnce[key] = flag
module:DepositBankFlaggedItems()
assert(not slots[1] and flag.remaining == 3 and profile.bankItemsOnce[key] == flag,
  "A quantity exceeding available stacks must retain its unfulfilled remainder")

slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050,
  quality = 3, stackCount = 10 }
flag.remaining = 3
slots[3] = { itemID = 106, itemName = "Keep Item", hyperlink = "keep-link", iconFileID = 1060, quality = 3 }
local before = #deposits
module:DepositBankFlaggedItems()
assert(#deposits == before and slots[1].stackCount == 10 and flag.remaining == 3
  and messages[#messages]:find("Make room", 1, true),
  "A partial deposit without a free compatible slot must leave the stack and quantity unchanged")

slots[2] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050,
  quality = 3, stackCount = 7 }
slots[3] = nil
flag.remaining = 12
module:DepositBankFlaggedItems()
assert(not slots[1] and slots[2].stackCount == 5 and not slots[3] and not profile.bankItemsOnce[key],
  "A Bank Once amount must span whole and partial stacks without depositing the remainder")

slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = bankLink, iconFileID = 1050,
  quality = 3, stackCount = 10 }
slots[2] = nil
flag.remaining = "invalid"
profile.bankItemsOnce[key] = flag
before = #deposits
module:DepositBankFlaggedItems()
assert(#deposits == before and flag.remaining == "invalid" and messages[#messages - 1]:find("invalid quantity", 1, true),
  "Invalid saved quantities must be reported rather than treated as unlimited")

flag.remaining = 3
local timers = {}
local after = C_Timer.After
local use = C_Container.UseContainerItem
C_Timer.After = function(delay, callback) timers[#timers + 1] = { delay = delay, callback = callback } end
C_Container.UseContainerItem = function() end
module:DepositBankFlaggedItems()
assert(not flag.uncertain, "Splitting must not mark a deposit as submitted before its staged stack is ready")
local staged = table.remove(timers, 1)
now = now + staged.delay
staged.callback()
assert(flag.uncertain, "A submitted deposit must remain quarantined across reloads until it is confirmed")
while #timers > 0 do
  local timer = table.remove(timers, 1)
  now = now + timer.delay
  timer.callback()
end
assert(flag.remaining == 3 and flag.uncertain and profile.bankItemsOnce[key] == flag and slots[1].stackCount == 7
  and slots[2].stackCount == 3 and messages[#messages]:find("could not be confirmed", 1, true),
  "A failed deposit must preserve its quantity and leave both staged and original stacks in the bags")
C_Timer.After, C_Container.UseContainerItem = after, use
before = #deposits
module:DepositBankFlaggedItems()
assert(#deposits == before and flag.uncertain,
  "An unconfirmed deposit must not be retried until the player checks and re-flags it")

do
  local build = upvalue(module.OnEnable, "buildFrame")
  local footer = upvalue(build, "createFooter")
  local quickSell = upvalue(footer, "quickSellAuctionItems")
  local oldGroups = upvalue(quickSell, "collectGroups", function()
    return { { statusKey = key, quality = 3, hyperlink = bankLink, itemID = 105, itemName = "Bank Item",
      entries = { { bagID = 0, slot = 1, count = 10 }, { bagID = 0, slot = 2, count = 7 } } } }
  end)
  local oldView = upvalue(quickSell, "selectedView", function() return "selling" end)
  local oldFilter = upvalue(quickSell, "filterAuctionEntries", function() return true end)
  local oldBlock = upvalue(quickSell, "isAuctionBlocked", function() return false end)
  local oldOpen = upvalue(quickSell, "auctionOpen", true)
  upvalue(quickSell, "frame", { IsShown = function() return true end })
  local queued
  SlackHacks.ListviewBagAuction = { QuickSell = function(items) queued = items end, GetQuote = function() end }
  local auctionFlag = { name = "Bank Item", link = bankLink, quality = 3, itemLevel = 10, remaining = 12 }
  profile.auctionItemsOnce[key] = auctionFlag
  quickSell()
  assert(#queued == 2 and queued[1].quantity == 10 and queued[2].quantity == 2
    and queued[1].canPost() and queued[2].canPost(),
    "Quick Sell must allocate one shared quantity across stacks without exceeding it")
  queued[1].onPending()
  assert(auctionFlag.uncertain and not queued[2].canPost(),
    "An in-flight post must remain quarantined across reloads until it is confirmed")
  queued[1].onPosted(10, queued[1].getRemaining())
  assert(auctionFlag.remaining == 2 and not auctionFlag.uncertain and queued[2].canPost(),
    "Only confirmed posts may consume an Auction Once quantity")
  queued[2].onPosted(2, queued[2].getRemaining())
  assert(not profile.auctionItemsOnce[key], "The Auction Once flag must clear after its quantity is posted")
  profile.auctionItemsOnce[key] = auctionFlag
  auctionFlag.remaining = 12
  quickSell()
  local replacement = { remaining = 5 }
  profile.auctionItemsOnce[key] = replacement
  assert(not queued[1].canPost(), "A replaced flag must stop a pending Quick Sell item")
  queued[1].onPosted(10, 12)
  assert(replacement.remaining == 5 and auctionFlag.remaining == 12,
    "Confirming an old post must not consume a replacement flag")
  profile.auctionItemsOnce[key] = { remaining = false }
  quickSell()
  assert(#queued == 0 and messages[#messages]:find("invalid quantity", 1, true),
    "An invalid Auction Once quantity must not become an unlimited posting")
  profile.auctionItemsOnce[key] = auctionFlag
  quickSell()
  queued[1].onUnconfirmed()
  assert(auctionFlag.uncertain and not queued[1].canPost(),
    "An unconfirmed auction must block retries until the player checks and re-flags it")
  auctionFlag.uncertain = nil
  profile.auctionItemsOnce[key] = { name = "Legacy", link = bankLink, quality = 3, itemLevel = 10 }
  quickSell()
  assert(#queued == 2 and queued[1].quantity == 10 and queued[2].quantity == 7
    and not queued[1].onPosted, "Existing one-time flags without quantities must retain their former behavior")
  profile.auctionItemsOnce[key] = nil
  local a = "|Hitem:105:0:0:0:0:0:0:0:70:64:0:1:101|h[Bank Item]|h"
  local b = "|Hitem:105:0:0:0:0:0:0:0:70:64:0:1:102|h[Bank Item]|h"
  local variantKey = statusKey("Bank Item", 3, 10, nil, a)
  local getInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(link)
    if link == a or link == b then return "Bank Item", link, 3, 10 end
    return getInfo(link)
  end
  slots[1] = { itemID = 105, itemName = "Bank Item", hyperlink = a, quality = 3, stackCount = 5 }
  slots[2] = { itemID = 105, itemName = "Bank Item", hyperlink = b, quality = 3, stackCount = 5 }
  slots[3] = nil
  profile.auctionItemsOnce[variantKey] = { link = a, remaining = 3 }
  upvalue(quickSell, "collectGroups", oldGroups)
  quickSell()
  assert(#queued == 1 and queued[1].link == a and queued[1].quantity == 3,
    "Quick Sell must queue only the flagged quality or bonus variant.")
  profile.auctionItemsOnce[variantKey], C_Item.GetItemInfo = nil, getInfo
  SlackHacks.ListviewBagAuction = nil
  upvalue(quickSell, "selectedView", oldView)
  upvalue(quickSell, "filterAuctionEntries", oldFilter)
  upvalue(quickSell, "isAuctionBlocked", oldBlock)
  upvalue(quickSell, "auctionOpen", oldOpen)
  upvalue(quickSell, "frame", false)
end

print("Listview bag bank deposit tests passed")
