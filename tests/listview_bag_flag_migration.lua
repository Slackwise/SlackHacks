-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_flag_migration.lua

local addon = {}
--- Supply the addon used during initialization.
---@return table addon
function addon:NewAddon() return addon end
--- Supply the Listview Bag module during migration tests.
---@return table module
function addon:NewModule() return {} end
--- Supply the unused initialization libraries.
---@return table library
function LibStub() return addon end
--- Supply the unused initialization frames.
---@return table frame
function CreateFrame() return { SetOwner = function() end, SetAllPoints = function() end, Hide = function() end } end
Enum, StaticPopupDialogs = { ItemClass = {} }, {}
assert(loadfile("Init.lua"))()
assert(loadfile("ListviewBag.lua"))()
assert(loadfile("InventoryLog.lua"))()
--- Reject any migration that resets the user's configuration.
---@param reason string Reset reason.
function addon.resetConfig(reason) error(reason) end
local notices = {}
--- Record messages about cleared saved flags.
---@param message string User-facing notice.
function addon.prn(message) notices[#notices + 1] = message end
--- Clear an optional migrated log table.
---@param values table Table to clear.
function wipe(values) for key in pairs(values) do values[key] = nil end end

local grey = "Grey\0310\03110\031"
local common = "Common\0311\03110\031"
local pending = "Pending\0311\03110\031"
local fields = { "trashItems", "protectedItems", "auctionItems", "bankItems", "mailItems" }
--- Create a profile with legacy, current, and unknown-quality flags.
---@return table profile
local function makeProfile()
  local bag = { enabled = true }
  bag.trackCrestCurrencies = false
  for _, field in ipairs(fields) do
    bag[field] = {
      [grey] = true,
      [common] = { quality = 1 },
      legacyGrey = { name = "Grey", quality = 0 },
      unknown = { name = "Unknown" },
    }
  end
  bag.mailRecipients = { [3] = { nickname = "Alt", character = "Alt-Realm" } }
  bag.mailAssignments = { [common] = 3, [pending] = 3 }
  bag.mailAmounts = { [pending] = { remaining = 17 } }
  return { listviewBag = bag }
end
--- Confirm that old flags are cleared while unrelated settings survive migration.
---@param profile table Profile to check.
local function checkProfile(profile)
  local bag = profile.listviewBag
  assert(bag.enabled and bag.trackCrestCurrencies == false,
    "An existing disabled crest preference must remain available as the supplies selection")
  assert(bag.mailRecipients[3].character == "Alt-Realm", "Saved recipients must survive.")
  for _, field in ipairs({ "trashItems", "trashItemsOnce", "protectedItems", "auctionItems",
    "auctionItemsOnce", "bankItems", "bankItemsOnce", "mailItems", "mailAssignments",
    "mailQueues", "mailAmounts", "auctionIneligibleOverrides", "variantOverrides" }) do
    assert(rawget(bag, field) == nil, field .. " must be cleared during the flag reset")
  end
end

assert(addon.CONFIG_VERSION == 21 and addon.CONFIG_VERSION_RELEASES[18] == 38
  and addon.CONFIG_VERSION_RELEASES[19] == 39 and addon.CONFIG_VERSION_RELEASES[20] == 45
  and addon.CONFIG_VERSION_RELEASES[21] == 56)
for _, version in ipairs({ 0, 15 }) do
  local active, other, detached = makeProfile(), makeProfile(), makeProfile()
  addon.db = {
    char = {},
    global = { configVersion = version },
    profiles = { Default = active, Other = other },
    profile = detached,
  }
  addon.migrateConfig()
  assert(addon.db.global.configVersion == 21)
  assert(detached.inventoryLog.enabled == false and detached.inventoryLog.entriesToKeep == 3000
    and #addon.db.char.inventoryLog.entries == 0)
  checkProfile(active)
  checkProfile(other)
  checkProfile(detached)
end
local existing = makeProfile()
existing.listviewBag.auctionIneligibleOverrides = { existing = true }
addon.db = { global = { configVersion = 15 }, profile = existing, char = {} }
addon.migrateConfig()
checkProfile(existing)
local alreadyCurrent = makeProfile()
addon.db = { global = { configVersion = 16 }, profile = alreadyCurrent, char = {} }
addon.migrateConfig()
checkProfile(alreadyCurrent)

local history = { { link = "item:101", action = "Sold", quantity = 2, category = "special" },
  { link = "item:102", action = "Looted", quantity = 1, category = "equipment" },
  { link = "item:103", action = "Unknown", quantity = 3 },
  { link = "item:104", action = "Used", quantity = 1 },
  { link = "item:105", action = "Mailed", quantity = 2, direction = -1, counterparty = "Recipient-Realm" },
  { link = "item:106", action = "Mailed", quantity = 3, direction = 1, counterparty = "Untrusted Legacy Name" },
  { link = "item:107", action = "Mailed", quantity = 1, counterparty = "Older Recipient-Realm" } }
local activeCharacter = { inventoryLog = { entries = history, actions = { Sold = false, Banked = false, Mailed = false, Mail = true },
  categories = { special = false, consumables = false } } }
activeCharacter.inventoryLog.actions.Unknown, activeCharacter.inventoryLog.actions.Used = false, false
local otherCharacter = { reminders = { keep = true } }
local oldProfile = { inventory = { autoRepair = true, autoSellGreyItems = true } }
local optedIn = { inventory = { inventoryLogEnabled = true },
  inventoryLog = { actionsToLog = { Unknown = true, Used = false, Sold = false, Banked = false, Mailed = false, Sent = true } } }
addon.db = { global = { configVersion = 17 }, char = activeCharacter, profile = oldProfile,
  profiles = { Default = oldProfile, Other = optedIn }, sv = { char = { One = activeCharacter, Two = otherCharacter } } }
addon.migrateConfig()
assert(addon.db.global.configVersion == 21 and oldProfile.inventoryLog.enabled == false
  and oldProfile.inventory.autoRepair and oldProfile.inventory.autoSellGreyItems and optedIn.inventoryLog.enabled
  and optedIn.inventory.inventoryLogEnabled == nil,
  "The ledger migration must preserve existing inventory preferences and explicit opt-in")
assert(activeCharacter.inventoryLog.entries == history and activeCharacter.inventoryLog.actions.Sold == false
  and type(activeCharacter.inventoryLog.bindings) == "table" and #otherCharacter.inventoryLog.entries == 0
  and otherCharacter.reminders.keep, "Ledger initialization must preserve every character's existing data")
assert(history[1].category == nil and history[2].category == "equipment"
  and activeCharacter.inventoryLog.categories.special == nil
  and activeCharacter.inventoryLog.categories.consumables == false,
  "Migration must retire only the ledger's Essentials category and preserve unrelated categories and selections")
assert(activeCharacter.inventoryLog.actions.Unknown == nil and activeCharacter.inventoryLog.actions.Used == nil
  and optedIn.inventoryLog.actionsToLog.Unknown == nil and optedIn.inventoryLog.actionsToLog.Used == nil
  and optedIn.inventoryLog.actionsToLog.Sold == false
  and #history == 7 and history[3].action == "Unknown" and history[4].action == "Used",
  "Retiring actions must preserve historical entries and unrelated recording preferences")
assert(history[5].action == "Sent" and history[5].counterparty == "Recipient-Realm"
  and history[6].action == "Mail" and history[6].counterparty == nil
  and history[7].action == "Sent" and history[7].counterparty == "Older Recipient-Realm",
  "Legacy Mailed history must split by direction while preserving recipients and never inventing old senders")
assert(activeCharacter.inventoryLog.actions.Mailed == nil and activeCharacter.inventoryLog.actions.Mail == true
  and activeCharacter.inventoryLog.actions.Sent == false
  and optedIn.inventoryLog.actionsToLog.Mailed == nil and optedIn.inventoryLog.actionsToLog.Mail == false
  and optedIn.inventoryLog.actionsToLog.Sent == true,
  "Legacy mail choices must apply to both new actions without overriding explicit Mail or Sent settings")
assert(activeCharacter.inventoryLog.actions["Guild Banked"] == false
  and optedIn.inventoryLog.actionsToLog["Guild Banked"] == false,
  "Older migration paths must also preserve the Banked preferences for guild deposits")
do
  local originalDB = addon.db
  local first = { inventoryLog = { actionsToLog = { Banked = false } } }
  local explicit = { inventoryLog = { actionsToLog = { Banked = false, ["Guild Banked"] = true } } }
  local firstCharacter = { inventoryLog = { actions = { Banked = false },
    entries = { { action = "Banked", link = "item:101" } } } }
  local secondCharacter = { inventoryLog = { actions = { Banked = true, ["Guild Banked"] = false } } }
  addon.db = { global = { configVersion = 19 }, profile = first, profiles = { First = first, Second = explicit },
    char = firstCharacter, sv = { char = { One = firstCharacter, Two = secondCharacter } } }
  addon.migrateConfig()
  assert(first.inventoryLog.actionsToLog["Guild Banked"] == false
    and explicit.inventoryLog.actionsToLog["Guild Banked"] == true
    and firstCharacter.inventoryLog.actions["Guild Banked"] == false
    and secondCharacter.inventoryLog.actions["Guild Banked"] == false
    and firstCharacter.inventoryLog.entries[1].action == "Banked",
    "Migration must preserve explicit bank preferences and leave indistinguishable historical entries unchanged")
  addon.db = originalDB
end
do
  local originalDB = addon.db
  local first = { inventoryLog = { actionsToLog = {
    Sold = false, Purchased = true, Mail = false, Sent = false, Auctioned = false, Traded = false,
  } } }
  local second = { inventoryLog = { actionsToLog = { Sold = false, Purchased = false },
    sourcesToLog = { Vendor = true } } }
  local character = { inventoryLog = { actions = { Traded = false, Mail = false }, entries = {
    { action = "Traded", direction = 1, counterparty = "Partner" },
    { action = "Traded", direction = -1 }, { action = "Created" },
    { action = "Mail", direction = 1, counterparty = "Auction House" },
    { action = "Mail", direction = 1, counterparty = "Another Sender" },
  } } }
  local explicit = { inventoryLog = { actions = { Traded = false, ["Trade Received"] = true }, entries = {} } }
  addon.db = { global = { configVersion = 19 }, profile = first, profiles = { First = first, Second = second },
    char = character, sv = { char = { One = character, Two = explicit } } }
  addon.migrateConfig()
  assert(first.inventoryLog.sourcesToLog.Vendor ~= false
    and first.inventoryLog.sourcesToLog.Mail == false
    and first.inventoryLog.sourcesToLog["Auction House"] == false
    and first.inventoryLog.sourcesToLog.Trade == false
    and second.inventoryLog.sourcesToLog.Vendor == true,
    "Grouped settings must enable mixed choices, preserve all-disabled groups, and respect existing source choices")
  first.inventoryLog.sourcesToLog = nil
  addon.InventoryLog:MigrateRecordingSources(first)
  assert(first.inventoryLog.sourcesToLog.Mail ~= false and first.inventoryLog.sourcesMigrated,
    "Discarding default-valued sources must not reapply obsolete disabled action choices")
  assert(character.inventoryLog.entries[1].action == "Trade Received"
    and character.inventoryLog.entries[1].counterparty == "Partner"
    and character.inventoryLog.entries[2].action == "Traded"
    and character.inventoryLog.entries[3].action == "Created"
    and character.inventoryLog.entries[4].action == "Auction"
    and character.inventoryLog.entries[5].action == "Mail"
    and character.inventoryLog.actions.Auction == false
    and character.inventoryLog.actions["Trade Received"] == false
    and explicit.inventoryLog.actions["Trade Received"] == true,
    "Trade migration must split directions and preserve history and explicit display choices")
  addon.db = originalDB
end
local developmentProfile = {
  inventory = { inventoryLogEnabled = true, autoRepair = true },
  inventoryLog = setmetatable({}, { __index = { enabled = false, entriesToKeep = 3000 } }),
}
addon.db.profile, addon.db.global.configVersion = developmentProfile, 18
addon.migrateConfig()
assert(developmentProfile.inventory.inventoryLogEnabled, "An already-current config does not rerun migration 18")
history[1].category, activeCharacter.inventoryLog.categories.special = "special", false
activeCharacter.inventoryLog.actions.Unknown, activeCharacter.inventoryLog.actions.Used = false, false
history[#history + 1] = { link = "item:108", action = "Mailed", direction = 1 }
developmentProfile.inventoryLog.actionsToLog = { Mailed = false }
addon.InventoryLog:MigrateCharacterSettings(activeCharacter)
assert(history[1].category == nil and activeCharacter.inventoryLog.categories.special == nil
  and activeCharacter.inventoryLog.categories.consumables == false
  and activeCharacter.inventoryLog.actions.Unknown == nil and activeCharacter.inventoryLog.actions.Used == nil,
  "Already-current development characters must also retire the ledger-only Essentials filter")
assert(addon.InventoryLog:GetSettings().enabled and developmentProfile.inventory.inventoryLogEnabled == nil
  and developmentProfile.inventory.autoRepair,
  "Runtime migration must preserve v18 opt-in even when AceDB inherits a disabled default")
assert(history[#history].action == "Mail" and developmentProfile.inventoryLog.actionsToLog.Mail == false
  and developmentProfile.inventoryLog.actionsToLog.Sent == false
  and developmentProfile.inventoryLog.actionsToLog.Mailed == nil,
  "Already-current v38 development saves must also migrate combined mail history and preferences")
developmentProfile.inventory.inventoryLogEnabled = true
developmentProfile.inventoryLog.enabled = false
developmentProfile.inventoryLog.entriesToKeep = 17
developmentProfile.inventoryLog.actionsToLog = { Sold = false }
local recording = developmentProfile.inventoryLog.actionsToLog
assert(not addon.InventoryLog:GetSettings().enabled and developmentProfile.inventoryLog.entriesToKeep == 17
  and developmentProfile.inventoryLog.actionsToLog == recording,
  "Explicit standalone module choices must win over legacy settings")
alreadyCurrent.listviewBag.trashItems = {}
local legacyVariantKey = "Marked\0312\03130\031Champion"
local variantLink = "|cff0070dd|Hitem:42:123:4:5:6:7|h[Marked]|h|r"
alreadyCurrent.listviewBag.trashItems[legacyVariantKey] = {
  name = "Marked", link = variantLink, quality = 2, itemLevel = 30, upgradeTrack = "Champion",
}
addon.ListviewBag:MigrateLegacyJunkFlags(alreadyCurrent.listviewBag)
local migratedVariantKey = table.concat({ "item", "42:123:4:5:6:7", 2, 30, "Champion" }, "\031")
assert(alreadyCurrent.listviewBag.trashItems[migratedVariantKey]
  and not alreadyCurrent.listviewBag.trashItems[legacyVariantKey],
  "Remembered Junk marks with saved links must migrate to exact variant keys.")
local warnings = 0
local originalPrint = addon.prn
--- Count migration warnings without discarding malformed saved data.
function addon.prn() warnings = warnings + 1 end
local incomplete = { mailAssignments = {}, mailAmounts = { missing = { remaining = 2 } } }
addon.ListviewBag:MigrateLegacyMailAmounts(incomplete)
addon.ListviewBag:MigrateLegacyMailAmounts(incomplete)
assert(incomplete.mailAmounts.missing.remaining == 2 and warnings == 1,
  "Unmigratable legacy assignments must be retained and reported once")
addon.prn = originalPrint

-- Clear linked and linkless flags and all dependent data in every saved profile.
do
  local legacy = "Ore\0311\03110\031"
  local link = "|Hitem:100:0:0:0:0:0:0:0:70:64:0:1:101|h[Ore]|h"
  --- Create representative saved flags from before variant-aware matching.
  ---@return table profile Saved profile.
  local function linkedProfile()
    local entry = { name = "Ore", link = link, quality = 1, itemLevel = 10, remaining = 7, uncertain = true }
    return { listviewBag = {
      enabled = true, trackCrestCurrencies = false,
      mailRecipients = { [3] = { character = "Alt-Realm" } },
      trashItems = { [legacy] = true }, trashItemsOnce = { [legacy] = entry },
      auctionItemsOnce = { [legacy] = entry }, bankItemsOnce = { [legacy] = entry },
      auctionItems = { [legacy] = entry }, bankItems = { [legacy] = entry },
      protectedItems = { [legacy] = { name = "Ore" } },
      auctionIneligibleOverrides = { [legacy] = true }, variantOverrides = { [legacy] = true },
      mailItems = { [legacy] = entry }, mailAssignments = { [legacy] = 4 },
      mailQueues = { [legacy] = { { recipient = 4, remaining = 3 } } },
      mailAmounts = { [legacy] = { remaining = 5 } },
    } }
  end
  local active, other, detached = linkedProfile(), linkedProfile(), linkedProfile()
  addon.db = { global = { configVersion = 18 }, profile = detached,
    profiles = { Default = active, Other = other }, char = {} }
  local priorNotices = #notices
  addon.migrateConfig()
  for _, profile in ipairs({ active, other, detached }) do checkProfile(profile) end
  assert(#notices == priorNotices + 1 and notices[#notices]:find("protected items", 1, true),
    "The reset must warn that protection needs to be restored.")
  active.listviewBag.protectedItems = { new = true }
  addon.migrateConfig()
  assert(active.listviewBag.protectedItems.new, "A current config must not clear newly assigned flags.")
  local development, inactive = linkedProfile(), linkedProfile()
  local character = { listviewBag = { protectedItems = { retained = true } }, other = true }
  addon.db = { global = { configVersion = 19, listviewBagFlagResetVersion = 19,
    listviewBagOpeningVersion = 19 }, profile = development, profiles = { Default = development, Other = inactive },
    char = character, sv = { char = { One = character } } }
  addon.migrateConfig()
  checkProfile(development)
  checkProfile(inactive)
  assert(character.listviewBag.protectedItems.retained and character.other,
    "The reset must preserve unrelated character data")
  character.listviewBag.protectedItems.new = true
  addon.migrateConfig()
  assert(character.listviewBag.protectedItems.new and inactive.listviewBag.protectedItems == nil,
    "An already-v19 development save must be cleared exactly once.")
end
-- Preserve the former replacement choice in every profile, including already-v19 development saves.
do
  local on = { listviewBag = { enabled = true, showListviewBag = true, protectedItems = { keep = true } } }
  local off = { listviewBag = { enabled = true, showListviewBag = false } }
  local implicitOff = { listviewBag = { enabled = true } }
  addon.db = { global = { configVersion = 19, listviewBagFlagResetVersion = 19 },
    profiles = { On = on, Off = off }, profile = implicitOff }
  addon.migrateConfig()
  assert(not on.listviewBag.interactions.all and on.listviewBag.interactions.vendor
    and on.listviewBag.interactions.bank and on.listviewBag.interactions.auction and on.listviewBag.interactions.mail
    and on.listviewBag.clicks.all
    and on.listviewBag.bagBindings.backpack and on.listviewBag.bagBindings.allBags
    and on.listviewBag.showListviewBag == nil and on.listviewBag.protectedItems == nil)
  for _, profile in ipairs({ off, implicitOff }) do
    local bag = profile.listviewBag
    assert(not bag.interactions.all and not bag.interactions.vendor and not bag.interactions.bank
      and not bag.interactions.auction and not bag.interactions.mail and not bag.clicks.all
      and not bag.clicks.backpack and not bag.clicks.reagent and not bag.clicks.specialty
      and not bag.bagBindings.backpack and not bag.bagBindings.allBags)
  end
  on.listviewBag.clicks.all = false
  addon.migrateConfig()
  assert(not on.listviewBag.clicks.all and on.listviewBag.protectedItems == nil,
    "Already-migrated choices and flags must not be reset.")
end
-- Verify the reset against AceDB's materialized defaults and saved-variable reload.
do
  LibStub = nil
  assert(loadfile("Libs\\Ace3\\LibStub\\LibStub.lua"))()
  assert(loadfile("Libs\\Ace3\\CallbackHandler-1.0\\CallbackHandler-1.0.lua"))()
  --- Return the fixture faction.
  ---@return string faction Faction name.
  UnitFactionGroup = function() return "Alliance" end
  --- Return the fixture locale.
  ---@return string locale Locale name.
  GetLocale = function() return "enUS" end
  --- Return the fixture class.
  ---@return string name Class name.
  ---@return string token Class token.
  UnitClass = function() return "Mage", "MAGE" end
  --- Return the fixture race.
  ---@return string name Race name.
  ---@return string token Race token.
  UnitRace = function() return "Human", "Human" end
  --- Return the fixture realm.
  ---@return string realm Realm name.
  GetRealmName = function() return "Realm" end
  --- Return the fixture character name.
  ---@return string name Character name.
  UnitNameUnmodified = function() return "Player" end
  --- Return the fixture region name.
  ---@return string region Region name.
  GetCurrentRegionName = function() return "US" end
  --- Return the fixture region ID.
  ---@return number region Region ID.
  GetCurrentRegion = function() return 1 end
  strlenutf8 = string.len
  local frame = { scripts = {}, RegisterEvent = function() end }
  --- Capture the AceDB logout handler.
  ---@param event string Script name.
  ---@param handler function Script handler.
  function frame:SetScript(event, handler) self.scripts[event] = handler end
  --- Supply the AceDB event frame.
  ---@return table frame Event fixture.
  CreateFrame = function() return frame end
  assert(loadfile("Libs\\Ace3\\AceDB-3.0\\AceDB-3.0.lua"))()
  local saved = { global = { configVersion = 19, listviewBagFlagResetVersion = 19,
    listviewBagOpeningVersion = 19 }, profiles = { Default = makeProfile(), Other = makeProfile() },
    char = { ["Player - Realm"] = { unrelated = true } } }
  local defaults = { char = { listviewBag = { protectedItems = {}, mailByProfile = {} } },
    profile = { listviewBag = { enabled = true, mailRecipients = {} } }, global = {} }
  local aceDB = LibStub("AceDB-3.0")
  addon.db = aceDB:New(saved, defaults, true)
  local activeBag = addon.db.profile.listviewBag
  local flags = addon.db.char.listviewBag
  addon.migrateConfig()
  checkProfile(saved.profiles.Default)
  checkProfile(saved.profiles.Other)
  assert(flags and addon.db.char.unrelated and activeBag.mailRecipients[3],
    "Materialized defaults must not interfere with the reset")
  flags.protectedItems.new = true
  flags.mailByProfile.Default = { mailAssignments = { new = 3 }, mailQueues = {} }
  addon.db:SetProfile("Other")
  assert(addon.db.char.listviewBag.protectedItems.new and addon.db.profile.listviewBag.mailRecipients[3],
    "Character flags must survive an AceDB profile switch")
  frame.scripts.OnEvent(frame, "PLAYER_LOGOUT")
  addon.db = aceDB:New(saved, defaults, true)
  addon.migrateConfig()
  assert(addon.db.char.listviewBag.protectedItems.new
    and addon.db.char.listviewBag.mailByProfile.Default.mailAssignments.new == 3
    and not rawget(saved.profiles.Default.listviewBag, "protectedItems")
    and not rawget(saved.profiles.Other.listviewBag, "protectedItems"),
    "Reload must retain new character flags and leave old profile flags deleted")
end
print("Listview bag flag migration tests passed")
