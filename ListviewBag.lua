setfenv(1, _G.SlackHacks)

--[[
  ListviewBag: a simplified, sortable list-view alternative to the default grid-style bag window.
  Reuses Blizzard's own bag data APIs (C_Container) and as many native widgets/templates as possible
  (NineSlicePanelTemplate border, UIPanelCloseButton, UICheckButtonTemplate, UIPanelScrollFrameTemplate,
  StackSplitFrame) so the window looks/feels like a first-party Blizzard panel. Row buttons use
  Blizzard's ContainerFrameItemButtonTemplate for native item click/use behavior; custom row visuals
  sit around that button while its Blizzard click handler remains intact.
]]--

local module = Self:NewModule("ListviewBag", "AceEvent-3.0")
Self.ListviewBag = module
local gear = Self.ListviewBagGear

--=====================================================================
-- Constants
--=====================================================================

local FRAME_NAME = "SlackHacksListviewBagFrame"
-- Blizzard's ContainerFrame_IsReagentBag uses container ID 5; Enum.BagIndex has no ReagentBag field.
local REAGENT_BAG_ID = 5
local ROW_HEIGHT = 20
local COLLAPSE_WIDTH = ROW_HEIGHT
local STATUS_WIDTH = 20
local CELL_PAD = 4
local WINDOW_WIDTH = 700 -- must comfortably fit every fixed column + the name column's minimum width,
                         -- or trailing columns (e.g. Bind) get clipped outside the scroll frame's bounds
local WINDOW_HEIGHT = 460 -- a bit taller than before to make room for the search box row
local SORT_ARROW_TEXTURE = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"

-- Reorderable columns (Collapse/expand and Lock/Trash status are pinned to the far left and are not
-- part of this list -- reordering them away from the row's leading edge would be confusing).
local COLUMN_DEFS = {
  quantity =  { label = "Qty",   width = 36 },
  name =      { label = "Name",  width = 200, flexible = true },
  ilvl =      { label = "iLvl",  width = 60 },
  upgrade =   { label = "Upgrade", width = 185 },
  vendor =    { label = "Vendor", width = 52 },
  auction =   { label = "Auction", width = 105 },
  armorType = { label = "Type",  width = 70 },
  armorSlot = { label = "Slot",  width = 70 },
  bind =      { label = "|TInterface\\AddOns\\SlackHacks\\Assets\\bind-icons-texture:18:18:0:0:128:64:38:58:7:28|t", width = 24 },
}
local DEFAULT_COLUMN_ORDER = { "quantity", "name", "ilvl", "armorType", "armorSlot", "bind" }
local VIEWS = {
  { id = "default", name = "General View" },
  { id = "selling", name = "Selling View" },
  { id = "gear", name = "Gear View" },
}

-- English-only track-name recognizer used to pull the gear "track" (e.g. "Champion 5/6") out of the
-- tooltip, since there is no direct API exposing it -- this is a deliberate, documented simplification.
local TRACK_NAMES = { Explorer = true, Adventurer = true, Veteran = true, Champion = true, Hero = true, Myth = true, Awakened = true }

local ARMOR_CLASS_ID = (Enum.ItemClass and Enum.ItemClass.Armor) or 4
local PROJECTILE_CLASS_ID = (Enum.ItemClass and Enum.ItemClass.Projectile) or 6
local ARROW_SUBCLASS_ID = 2
local SHOT_SUBCLASS_ID = 3
-- These Forever classes can learn both bows and guns, even before training the individual skill.
local RANGED_AMMO_CLASSES = { HUNTER = true, ROGUE = true, WARRIOR = true }
-- Monks can use mana as Mistweavers; hunters use mana in Forever but focus on Retail.
local MANA_CLASSES = {
  DRUID = true, EVOKER = true, MAGE = true, MONK = true, PALADIN = true,
  PRIEST = true, SHAMAN = true, WARLOCK = true,
}
local sortColumn
local sortAscending = true
local temporaryView
local auctionOpen = false

local function sortValueBefore(left, right)
  if left == right then return nil end
  if sortAscending then return left < right end
  return left > right
end

local PROTECT_ICON_ATLAS = "ui-castingbar-shield"
local PROTECT_STATUS = { id = "protect", name = "Protect", field = "protectedItems", atlas = PROTECT_ICON_ATLAS, sortOrder = 5 }
local ITEM_STATUSES = {
  { id = "vendor", name = "Junk", field = "trashItems", onceField = "trashItemsOnce", atlas = "bags-junkcoin", sortOrder = 1 },
  { id = "auction", name = "Auction", field = "auctionItems", onceField = "auctionItemsOnce", icon = "Interface\\Minimap\\Tracking\\Auctioneer", sortOrder = 2 },
  PROTECT_STATUS,
  { id = "bank", name = "Bank", field = "bankItems", onceField = "bankItemsOnce", icon = "Interface\\Minimap\\Tracking\\Banker", sortOrder = 4 },
  { id = "mail", name = "Mail", field = "mailItems", icon = "Interface\\Minimap\\Tracking\\Mailbox", sortOrder = 3 },
}
-- The flag menu lists Protect last; ITEM_STATUSES keeps its order because code indexes it positionally.
local ITEM_STATUS_MENU_ORDER = {}
for _, status in ipairs(ITEM_STATUSES) do
  if status ~= PROTECT_STATUS then ITEM_STATUS_MENU_ORDER[#ITEM_STATUS_MENU_ORDER + 1] = status end
end
ITEM_STATUS_MENU_ORDER[#ITEM_STATUS_MENU_ORDER + 1] = PROTECT_STATUS
local ITEM_CATEGORIES = {
  { id = "equipment", name = "Equipment" },
  { id = "consumables", name = "Consumables" },
  { id = "professionGoods", name = "Profession Goods" },
  { id = "junk", name = "Junk" },
  { id = "quest", name = "Quest Items" },
  { id = "reagents", name = "Reagents" },
  -- Preserve the saved key when changing the displayed name.
  { id = "special", name = "Essentials" },
  { id = "other", name = "Other" },
}
local INVENTORY_LOG_CATEGORIES = {}
for _, category in ipairs(ITEM_CATEGORIES) do
  if category.id ~= "special" then INVENTORY_LOG_CATEGORIES[#INVENTORY_LOG_CATEGORIES + 1] = category end
end
local BINDING_FILTERS = {
  { id = "unbound", name = "Unbound" },
  { id = "soulbound", name = "Soulbound" },
  { id = "warbound", name = "Warbound", retailOnly = true },
}
-- These edible Forever fish can also be crafting reagents; item class alone cannot distinguish them
-- from inedible fish. Keep the IDs independent of localized item names.
local FOREVER_EDIBLE_RAW_FISH_IDS = {
  [4603] = true, -- Raw Spotted Yellowtail
  [6289] = true, -- Raw Longjaw Mud Snapper
  [6291] = true, -- Raw Brilliant Smallfish
  [6299] = true, -- Sickly Looking Fish
  [6303] = true, -- Raw Slitherskin Mackerel
  [6308] = true, -- Raw Bristle Whisker Catfish
  [6317] = true, -- Raw Loch Frenzy
  [6361] = true, -- Raw Rainbow Fin Albacore
  [6362] = true, -- Raw Rockscale Cod
  [6458] = true, -- Oil Covered Fish
  [6522] = true, -- Deviate Fish
  [8365] = true, -- Raw Mithril Head Trout
  [12238] = true, -- Darkshore Grouper
  [13754] = true, -- Raw Glossy Mightfish
  [13755] = true, -- Raw Winter Squid
  [13756] = true, -- Raw Summer Bass
  [13758] = true, -- Raw Redgill
  [13759] = true, -- Raw Nightfin Snapper
  [13760] = true, -- Raw Sunscale Salmon
  [13888] = true, -- Darkclaw Lobster
  [13889] = true, -- Raw Whitescale Salmon
  [13893] = true, -- Large Raw Mightfish
  [21071] = true, -- Raw Sagefish
  [21153] = true, -- Raw Greater Sagefish
}
-- Item-cache misses do not establish availability, and DoesItemExistByID is unreliable on Retail.
module.ESSENTIAL_ITEMS = {
  { id = 6948, name = "Hearthstone" },
  { id = 211527, name = "Cozy Sleeping Bag", unavailableRetail = true },
  { id = 280612, name = "Night Watchman's Torch", foreverOnly = true },
  { id = 2901, name = "Mining Pick" },
  { id = 7005, name = "Skinning Knife" },
  { id = 5956, name = "Blacksmith Hammer" },
  { id = 4471, name = "Flint and Tinder", unavailableRetail = true },
  { id = 6219, name = "Arclight Spanner" },
  { id = 10498, name = "Gyromatic Micro-Adjustor" },
  { id = 6256, name = "Fishing Poles (All)", category = true },
  { id = 20815, name = "Jeweler's Toolset", unavailableForever = true },
  { id = 20824, name = "Simple Grinder", unavailableRetail = true, unavailableForever = true },
  { id = 40892, name = "Hammer Pick", unavailableForever = true },
  { id = 40893, name = "Bladed Pickaxe", unavailableForever = true },
  { id = 40772, name = "Gnomish Army Knife", unavailableForever = true },
  { id = 6218, name = "Runed Copper Rod", group = "rods" },
  { id = 6339, name = "Runed Silver Rod", group = "rods", unavailableRetail = true },
  { id = 11130, name = "Runed Golden Rod", group = "rods", unavailableRetail = true },
  { id = 11145, name = "Runed Truesilver Rod", group = "rods", unavailableRetail = true },
  { id = 16207, name = "Runed Arcanite Rod", group = "rods", unavailableRetail = true },
  { id = 22461, name = "Runed Fel Iron Rod", group = "rods", unavailableRetail = true, unavailableForever = true },
  { id = 22462, name = "Runed Adamantite Rod", group = "rods", unavailableRetail = true, unavailableForever = true },
  { id = 22463, name = "Runed Eternium Rod", group = "rods", unavailableRetail = true, unavailableForever = true },
  { id = 44452, name = "Runed Titanium Rod", group = "rods", unavailableRetail = true, unavailableForever = true },
  { id = 52723, name = "Runed Elementium Rod", group = "rods", unavailableRetail = true, unavailableForever = true },
  { id = 164766, name = "Iwen's Enchanting Rod", group = "rods", unavailableForever = true },
  { id = 5175, name = "Earth Totem", group = "totems", unavailableRetail = true },
  { id = 5176, name = "Fire Totem", group = "totems", unavailableRetail = true },
  { id = 5177, name = "Water Totem", group = "totems", unavailableRetail = true },
  { id = 5178, name = "Air Totem", group = "totems", unavailableRetail = true },
  { id = 46978, name = "Totem of the Earthen Ring", group = "totems", unavailableRetail = true, unavailableForever = true },
}
local ESSENTIAL_ITEM_IDS = {}
for _, item in ipairs(module.ESSENTIAL_ITEMS) do ESSENTIAL_ITEM_IDS[item.id] = item end
local SOUL_SHARD_ITEM_ID = 6265

--- Exclude known unavailable items without treating an uncached item as missing.
---@param itemID number Item identifier.
---@return boolean available Whether the item is not known to be unavailable on this client.
function module:IsEssentialItemAvailable(itemID)
  local item = ESSENTIAL_ITEM_IDS[itemID]
  return not (isRetail() and (itemID == SOUL_SHARD_ITEM_ID or item and item.unavailableRetail)
    or item and (item.foreverOnly and not isForever() or item.unavailableForever and isForever()))
end
-- Potion subclasses do not distinguish health from mana. Supplement the shared best-use lists
-- without changing the potions selected by those bindings; rejuvenation potions belong to both.
-- Item IDs are maintained from Warcraft Wiki's healing, mana, and rejuvenation potion categories.
local ADDITIONAL_HEALTH_POTIONS = {
  [4596] = true, -- Discolored / Minor Discolored Healing Potion
  [247239] = true, [247240] = true, [247241] = true, [247242] = true, [241650] = true, -- Forever discolored potions
  [169451] = true, [136569] = true, [127834] = true, -- Abyssal, Aged, Ancient
  [43531] = true, [32947] = true, [32905] = true, -- Argent, Auchenai, Nethergon Vapor
  [142325] = true, [167917] = true, [18839] = true, -- Brawler's Ancient/Coastal, Combat
  [187802] = true, [33934] = true, [124660] = true, -- Cosmic, Crystal, Darkmoon
  [43569] = true, [175241] = true, [124661] = true, -- Endless, Expedition, Gladiator's
  [33092] = true, [109223] = true, [64994] = true, -- Injector, Healing Tonic, Hellscream's
  [180317] = true, [144396] = true, -- Soulful, Valorous
  [241298] = true, [241299] = true, -- Amani Extract
  [244835] = true, [244838] = true, [244839] = true, -- Invigorating
  [241304] = true, [241305] = true, -- Silvermoon
  [271883] = true, [271884] = true, -- Concentrated Silvermoon
}
local ADDITIONAL_MANA_POTIONS = {
  [43530] = true, [32948] = true, [63145] = true, -- Argent, Auchenai, Baradin's
  [32783] = true, [32909] = true, [32902] = true, -- Blue Ogre Brew, Special, Nethergon Energy
  [18841] = true, [109226] = true, [43570] = true, -- Combat, Draenic Channeled, Endless
  [64993] = true, [40067] = true, [31855] = true, -- Hellscream's, Icy, Major Combat
  [152495] = true, [57194] = true, [168502] = true, -- Coastal, Concentration, Reconstitution
  [180318] = true, [28101] = true, -- Soulful, Unstable
  [212245] = true, [212246] = true, [212247] = true, -- Slumbering Soul Serum
  [241300] = true, [241301] = true, [245916] = true, [245917] = true, -- Lightfused and Fleeting
  [241294] = true, [241295] = true, [245904] = true, [245905] = true, -- Devoured Dreams and Fleeting
}
local REJUVENATION_POTIONS = {
  [2456] = true, [9144] = true, -- Minor Rejuvenation, Wildvine
  [12190] = true, [20002] = true, [22836] = true, -- Dreamless Sleep potions
  [22850] = true, [34440] = true, [40077] = true, -- Super Rejuvenation, Mad and Crazy Alchemist's
  [40081] = true, [40087] = true, [44698] = true, -- Nightmares, Powerful Rejuvenation, Intravenous
  [57099] = true, [57193] = true, [67415] = true, -- Mysterious, Mighty Rejuvenation, Draught of War
  [76094] = true, [113585] = true, [163082] = true, -- Alchemist's, Iron Horde, Coastal
  [171269] = true, [241306] = true, [241307] = true, -- Spiritual, Refreshing Serum
}
-- Forever may report older bandages as generic consumables rather than the Retail subclass.
local ADDITIONAL_BANDAGES = {
  [19307] = true, -- Alterac Heavy Runecloth Bandage
  [20065] = true, [20066] = true, [20067] = true, -- Arathi Basin bandages
  [20232] = true, [20234] = true, [20235] = true, -- Defiler's bandages
  [20237] = true, [20243] = true, [20244] = true, -- Highlander's bandages
  [19066] = true, [19067] = true, [19068] = true, -- Warsong Gulch bandages
  [232433] = true, -- Dense Runecloth Bandage
}
local EQUIPMENT_SLOTS = {
  INVTYPE_HEAD = true, INVTYPE_NECK = true, INVTYPE_SHOULDER = true, INVTYPE_BODY = true,
  INVTYPE_CHEST = true, INVTYPE_WAIST = true, INVTYPE_LEGS = true, INVTYPE_FEET = true,
  INVTYPE_WRIST = true, INVTYPE_HAND = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true,
  INVTYPE_WEAPON = true, INVTYPE_SHIELD = true, INVTYPE_RANGED = true, INVTYPE_CLOAK = true,
  INVTYPE_2HWEAPON = true, INVTYPE_TABARD = true, INVTYPE_ROBE = true, INVTYPE_WEAPONMAINHAND = true,
  INVTYPE_WEAPONOFFHAND = true, INVTYPE_HOLDABLE = true, INVTYPE_THROWN = true, INVTYPE_RANGEDRIGHT = true,
  INVTYPE_RELIC = true,
}

local BIND_ICON_TEXTURE = "Interface\\AddOns\\SlackHacks\\Assets\\bind-icons-texture"
local CREST_CURRENCY_IDS = { 3446, 3445, 3444, 3443, 3442 }
local SUPPLY_MARGIN = 8
local FOOTER_ICON_SIZE = 16
local FOOTER_ICON_GAP = 2

--=====================================================================
-- Small helpers
--=====================================================================

-- Tracks which SplitStack closures are already our own auto-place wrapper, so re-hooking
-- OnModifiedClick on every click doesn't wrap an already-wrapped function again.
local autoPlaceSplitStacks = setmetatable({}, { __mode = "k" })

--- Return the backpack, equipped bags, and the modern client's reagent bag.
---@return table bagIDs Container IDs used for display and bag actions.
local function bagIDs()
  local ids = { 0, 1, 2, 3, 4 }
  if isRetailOrForever() then
    ids[#ids + 1] = REAGENT_BAG_ID
  end
  return ids
end

--- Share the actual player containers with independent inventory observers.
---@return table containers Backpack, equipped bags, and the supported reagent bag.
function module:GetInventoryBagIDs()
  return bagIDs()
end

--- Find distinct inventory items whose names contain the entered text.
---@param query string Search text.
---@return table items Matching item metadata, keyed by item ID.
---@return boolean incomplete Whether any item names are still unavailable.
function module:SearchInventoryItems(query)
  local items, incomplete = {}, false
  local search = query:lower()
  if search == "" then return items, incomplete end
  for _, bagID in ipairs(bagIDs()) do
    for slot = 1, C_Container.GetContainerNumSlots(bagID) do
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      if info and info.itemID and not items[info.itemID] then
        local name, link, icon = info.itemName, info.hyperlink, info.iconFileID
        if not name or not link or not icon then
          local cachedName, cachedLink, _, _, _, _, _, _, _, cachedIcon = C_Item.GetItemInfo(link or info.itemID)
          name, link, icon = name or cachedName, link or cachedLink, icon or cachedIcon
        end
        if not name then
          incomplete = true
        elseif name:lower():find(search, 1, true) then
          items[info.itemID] = { name = name, link = link, icon = icon }
        end
      end
    end
  end
  return items, incomplete
end

local legacyMailWarnings = setmetatable({}, { __mode = "k" })

--- Convert the earlier single one-time amount into a queue without creating a default recipient.
---@param bag table Saved profile bag settings.
function module:MigrateLegacyMailAmounts(bag)
  local amounts = rawget(bag, "mailAmounts")
  if type(amounts) ~= "table" then return end
  local assignments = rawget(bag, "mailAssignments")
  local queues = rawget(bag, "mailQueues")
  for key, amount in pairs(amounts) do
    local recipient = type(assignments) == "table" and assignments[key]
    if recipient and type(amount) == "table" and type(amount.remaining) == "number" and amount.remaining > 0 then
      if not queues then queues = {}; bag.mailQueues = queues end
      queues[key] = queues[key] or {}
      table.insert(queues[key], 1, { recipient = recipient, remaining = amount.remaining })
      assignments[key], amounts[key] = nil, nil
    elseif not legacyMailWarnings[bag] then
      legacyMailWarnings[bag] = true
      prn("A saved one-time mail assignment could not be migrated; its original data was retained.")
    end
  end
  if not next(amounts) then bag.mailAmounts = nil end
end

-- A stable context keeps asynchronous actions tied to their profile while flag data belongs to the character.
local bagState = {
  fields = {
    protectedItems = true, trashItems = true, trashItemsOnce = true,
    auctionItems = true, auctionItemsOnce = true, auctionIneligibleOverrides = true,
    bankItems = true, bankItemsOnce = true, mailItems = true,
  },
}

--- Return current-character flags independently of the selected profile.
---@return table flags Saved character flag data.
function module:GetCharacterFlags()
  return db.char.listviewBag
end

--- Clear profile-scoped recipient assignments after a recipient list is replaced or deleted.
---@param event string AceDB callback event.
---@param database table AceDB database.
---@param profileName string|nil Deleted or copied profile name.
function module:OnRecipientProfileReset(event, database, profileName)
  local name = event == "OnProfileDeleted" and profileName or database:GetCurrentProfile()
  for _, character in pairs(database.sv and database.sv.char or {}) do
    local flags = rawget(character, "listviewBag")
    local profiles = type(flags) == "table" and rawget(flags, "mailByProfile")
    if type(profiles) == "table" then profiles[name] = nil end
  end
  bagState.profile = nil
end

--- Check whether another profile still has a mail assignment for an item.
---@param key string Item flag key.
---@return boolean assigned Whether a remembered recipient or queued item remains.
function bagState.hasMailAssignment(key)
  for _, mail in pairs(module:GetCharacterFlags().mailByProfile or {}) do
    if mail.mailAssignments and mail.mailAssignments[key]
      or mail.mailQueues and mail.mailQueues[key] and #mail.mailQueues[key] > 0 then return true end
  end
  return false
end

--- Return a stable view combining profile preferences with character-owned flags.
---@return table settings Current profile and character bag context.
local function settings()
  local profile, character = db.profile.listviewBag, module:GetCharacterFlags()
  local profileName = db:GetCurrentProfile()
  if bagState.profile ~= profile or bagState.character ~= character or bagState.profileName ~= profileName then
    character.mailByProfile = character.mailByProfile or {}
    local mail = character.mailByProfile[profileName]
    if not mail then
      mail = { mailAssignments = {}, mailQueues = {} }
      character.mailByProfile[profileName] = mail
    end
    bagState.profile, bagState.character, bagState.profileName = profile, character, profileName
    bagState.view = setmetatable({}, {
      --- Read a flag, profile-specific mail assignment, or normal profile preference.
      ---@param _ table Bag context.
      ---@param key string Setting name.
      ---@return any value Setting value.
      __index = function(_, key)
        if bagState.fields[key] then return character[key] end
        if key == "mailAssignments" or key == "mailQueues" then return mail[key] end
        return profile[key]
      end,
      --- Write to the owning saved-variable scope.
      ---@param _ table Bag context.
      ---@param key string Setting name.
      ---@param value any Setting value.
      __newindex = function(_, key, value)
        if bagState.fields[key] then character[key] = value
        elseif key == "mailAssignments" or key == "mailQueues" then mail[key] = value
        else profile[key] = value end
      end,
    })
  end
  local listviewSettings = bagState.view
  for _, status in ipairs(ITEM_STATUSES) do
    listviewSettings[status.field] = listviewSettings[status.field] or {}
    if status.onceField then listviewSettings[status.onceField] = listviewSettings[status.onceField] or {} end
  end
  listviewSettings.flagFilters = listviewSettings.flagFilters or {}
  listviewSettings.bindingFilters = listviewSettings.bindingFilters or {}
  listviewSettings.categoryFilters = listviewSettings.categoryFilters or {}
  listviewSettings.mailRecipients = listviewSettings.mailRecipients or {}
  listviewSettings.mailAssignments = listviewSettings.mailAssignments or {}
  listviewSettings.mailQueues = listviewSettings.mailQueues or {}
  listviewSettings.auctionIneligibleOverrides = listviewSettings.auctionIneligibleOverrides or {}
  listviewSettings.essentialItems = listviewSettings.essentialItems or {}
  listviewSettings.customEssentialItems = listviewSettings.customEssentialItems or {}
  local columnOrder = listviewSettings and listviewSettings.columnOrder
  if columnOrder then
    for index = #columnOrder, 1, -1 do
      if columnOrder[index] == "quality" then
        table.remove(columnOrder, index)
      end
    end
  end
  return listviewSettings
end

--- Return the selected view, treating older profiles as the default view.
---@return string view View identifier.
local function selectedView()
  local view = temporaryView or settings().view
  for _, entry in ipairs(VIEWS) do
    if entry.id == view then return view end
  end
  return "default"
end

--- Derive view-specific columns without changing the saved default column order.
---@return table columns Active column identifiers.
local function activeColumns()
  local columns = {}
  local view = selectedView()
  for _, id in ipairs(settings().columnOrder or DEFAULT_COLUMN_ORDER) do
    if id == "ilvl" and view == "selling" then
      columns[#columns + 1] = "vendor"
      columns[#columns + 1] = "auction"
    else
      if id == "ilvl" and view == "gear" then columns[#columns + 1] = "upgrade" end
      columns[#columns + 1] = id
    end
  end
  return columns
end

local junk = {}

--- Return the item's selected status, prioritizing non-junk flags for older overlapping marks.
---@param key string Item status key.
---@param quality number|nil Item quality, if known.
---@param link string|nil Item hyperlink.
---@param itemLevel number|nil Item level.
---@param upgradeTrack string|nil Item upgrade track.
---@return table|nil status Selected status definition.
local function getItemStatus(key, quality, link, itemLevel, upgradeTrack)
  local listviewSettings = settings()
  if listviewSettings.protectedItems[key] ~= nil then return PROTECT_STATUS end
  if quality == 0 then return nil end
  for index = 2, #ITEM_STATUSES do
    local status = ITEM_STATUSES[index]
    if listviewSettings[status.field][key] ~= nil
      or status.onceField and listviewSettings[status.onceField][key] ~= nil then
      return status
    end
  end
  local variantKey = junk.variantKey(link, quality, itemLevel, upgradeTrack)
  local oneTimeTrash = listviewSettings.trashItemsOnce or {}
  if variantKey and (listviewSettings.trashItems[variantKey] ~= nil or oneTimeTrash[variantKey] ~= nil)
    or listviewSettings.trashItems[key] ~= nil then
    return ITEM_STATUSES[1]
  end
end

--- Check both the saved setting and the actual Ace module state.
---@return boolean enabled Whether Listview Bag behavior is active.
local function isModuleEnabled()
  return settings().enabled and module:IsEnabled()
end

--- Build a status key for an exact physical item variant.
---@param itemName string|nil Item name.
---@param quality number|nil Item quality.
---@param itemLevel number|nil Item level.
---@param upgradeTrack string|nil Item upgrade track.
---@param link string|nil Item hyperlink.
---@return string key Exact variant key, or the legacy key if the link is unavailable.
local function itemStatusKey(itemName, quality, itemLevel, upgradeTrack, link)
  local key = table.concat({ itemName or "", quality or 0, itemLevel or 0, upgradeTrack or "" }, "\031")
  local identity = junk.identity(link)
  return identity and (key .. "\031variant\031" .. identity) or key
end

--- Extract the item's modifier payload without its localized display name.
---@param link string|nil Item hyperlink.
---@return string|nil identity Stable link identity.
junk.identity = function(link)
  if type(link) ~= "string" or link == "" then return nil end
  local identity = Self.InventoryLog:GetItemIdentity(link)
  return identity:match("^item:(.*)$") or identity
end

--- Build a stable Junk key that distinguishes hyperlink modifiers and item metadata.
---@param link string|nil Item hyperlink.
---@param quality number|nil Item quality.
---@param itemLevel number|nil Item level.
---@param upgradeTrack string|nil Item upgrade track.
---@return string|nil key Exact item-variant key, or nil when no link is available.
junk.variantKey = function(link, quality, itemLevel, upgradeTrack)
  if type(link) ~= "string" or link == "" then return nil end
  local identity = junk.identity(link)
  return table.concat({ "item", identity, quality or 0, itemLevel or 0, upgradeTrack or "" }, "\031")
end

--- Move legacy Junk entries to their exact item-variant keys when saved links are available.
---@param listviewSettings table Saved Listview Bag settings.
function module:MigrateLegacyJunkFlags(listviewSettings)
  if type(listviewSettings) ~= "table" then return end
  if type(listviewSettings.trashItems) ~= "table" then listviewSettings.trashItems = {} end
  if type(listviewSettings.trashItemsOnce) ~= "table" then listviewSettings.trashItemsOnce = {} end
  local migrations = {}
  for key, entry in pairs(listviewSettings.trashItems) do
    if type(entry) == "table" and entry.link then
      local keyQuality, keyLevel, keyTrack
      if type(key) == "string" then
        keyQuality, keyLevel, keyTrack = key:match("^[^\031]*\031(%d+)\031(%d+)\031([^\031]*)")
      end
      local quality = entry.quality or tonumber(keyQuality)
      local itemLevel = entry.itemLevel or tonumber(keyLevel)
      local upgradeTrack = entry.upgradeTrack
      if upgradeTrack == nil then upgradeTrack = keyTrack end
      local variantKey = quality ~= nil and itemLevel ~= nil
        and junk.variantKey(entry.link, quality, itemLevel, upgradeTrack)
      if variantKey and key ~= variantKey then
        migrations[#migrations + 1] = { oldKey = key, newKey = variantKey, entry = entry }
      end
    end
  end
  for _, migration in ipairs(migrations) do
    if listviewSettings.trashItems[migration.newKey] == nil then
      listviewSettings.trashItems[migration.newKey] = migration.entry
      listviewSettings.trashItems[migration.oldKey] = nil
    else
      prn("A saved Junk variant conflicts with another entry; both were retained for review.")
    end
  end
end

--- Build a separate key for an auction-ineligible copy.
---@param key string Original item status key.
---@param soulbound boolean Whether the copy is character-bound.
---@return string key Variant item status key.
local function ineligibleStatusKey(key, soulbound)
  return key .. "\031auction-ineligible" .. (soulbound and "\031soulbound" or "")
end

--- Resolve separately edited flags for auction-ineligible copies.
---@param key string Original item status key.
---@param eligible boolean|nil Whether this copy can be auctioned.
---@param bag table Current bag settings.
---@param soulbound boolean Whether the copy is character-bound.
---@return string key Effective item status key.
local function effectiveStatusKey(key, eligible, bag, soulbound)
  local variant = ineligibleStatusKey(key, soulbound)
  if eligible == nil and bag.auctionIneligibleOverrides[variant] then
    -- Neither saved flag can safely be attributed to an unvalidated copy.
    return key .. "\031auction-unknown"
  end
  local sharedMail = soulbound and bag.mailItems[key] ~= nil and bag.protectedItems[key] == nil
    and bag.bankItems[key] == nil and bag.bankItemsOnce[key] == nil
  if eligible == false and bag.auctionItems[key] ~= nil and not bag.auctionIneligibleOverrides[variant]
    and (bag.protectedItems[key] ~= nil or bag.bankItems[key] ~= nil or bag.bankItemsOnce[key] ~= nil) then
    -- Older profiles may have overlapping flags; do not drop their protection on ineligible copies.
    bag.protectedItems[variant] = bag.protectedItems[key]
    bag.bankItems[variant] = bag.bankItems[key]
    bag.auctionIneligibleOverrides[variant] = true
  end
  if eligible == false and (bag.auctionIneligibleOverrides[variant] or bag.auctionItems[key] ~= nil
    or bag.auctionItemsOnce[key] ~= nil or sharedMail) then
    return variant
  end
  return key
end

--- Check whether a flag prevents vendor sales.
---@param key string Item status key.
---@return boolean protected Whether the item is protected.
local function isProtectedItem(key)
  local listviewSettings = settings()
  return listviewSettings.protectedItems[key] ~= nil or listviewSettings.bankItems[key] ~= nil
    or listviewSettings.bankItemsOnce[key] ~= nil or listviewSettings.auctionItems[key] ~= nil
    or listviewSettings.auctionItemsOnce[key] ~= nil or listviewSettings.mailItems[key] ~= nil
end

local function isTrashItem(key, link, quality, itemLevel, upgradeTrack)
  local bag = settings()
  local variantKey = junk.variantKey(link, quality, itemLevel, upgradeTrack)
  if variantKey then
    if (bag.trashItemsOnce or {})[variantKey] ~= nil then return true, variantKey, true end
    if bag.trashItems[variantKey] ~= nil then return true, variantKey, false end
  end
  if bag.trashItems[key] ~= nil then return true, key, false end
  return false
end

--=====================================================================
-- Item inspection (bind label + gear track use the tooltip since neither is exposed by a direct API)
--=====================================================================

-- Older clients need a scanner; prefer native tooltip data to avoid building frames and running tooltip hooks.
local scanTooltip = CreateFrame("GameTooltip", "SlackHacksListviewBagScanTooltip", nil, "GameTooltipTemplate")
scanTooltip:Hide()

--- Read bind and upgrade text without retaining an active native item tooltip between scans.
---@param bagID number Container identifier.
---@param slot number Container slot.
---@return table lines Captured tooltip text, or no lines if the native scan fails.
local function scanBagItemLines(bagID, slot)
  local lines = {}
  if C_TooltipInfo and C_TooltipInfo.GetBagItem then
    local data = C_TooltipInfo.GetBagItem(bagID, slot)
    for _, line in ipairs(data and data.lines or {}) do
      if line.leftText then lines[#lines + 1] = line.leftText end
    end
    return lines
  end
  local ok = pcall(function()
    scanTooltip:SetOwner(UIParent, "ANCHOR_NONE")
    scanTooltip:ClearLines()
    scanTooltip:SetBagItem(bagID, slot)
    for i = 1, scanTooltip:NumLines() do
      local fs = _G["SlackHacksListviewBagScanTooltipTextLeft" .. i]
      if fs then
        lines[#lines + 1] = fs:GetText()
      end
    end
  end)
  -- SetBagItem shows the tooltip even with ANCHOR_NONE; hiding releases its live item data.
  scanTooltip:Hide()
  if not ok then
    return {}
  end
  return lines
end

-- Reads the bag item's tooltip and looks for one of Blizzard's own localized bind-status lines. This
-- is more reliable than guessing at Enum.ItemBind values (which vary by bind type/expansion) since it
-- reuses the exact strings the tooltip itself would show, and is automatically correct for any locale.
local function getBindInfo(bagID, slot, itemLink)
  local itemInfo = C_Container.GetContainerItemInfo(bagID, slot)
  local bindType = select(14, C_Item.GetItemInfo(itemLink))
  local accountBound = false
  for _, text in ipairs(scanBagItemLines(bagID, slot)) do
    if text == ITEM_SOULBOUND then
      return "Soulbound", bindType, false, itemInfo and itemInfo.isBound
    elseif text == ITEM_ACCOUNTBOUND or text == ITEM_BIND_TO_ACCOUNT or text == ITEM_BNETACCOUNTBOUND
      or text == ITEM_BIND_TO_BNETACCOUNT or text == ITEM_ACCOUNTBOUND_UNTIL_EQUIP
      or text == ITEM_BIND_TO_ACCOUNT_UNTIL_EQUIP or text == ITEM_BNETACCOUNTBOUND_UNTIL_EQUIP then
      accountBound = true
    end
  end
  if accountBound then
    return "Warbound", bindType, true, itemInfo and itemInfo.isBound
  end
  if bindType == 1 then
    return "Soulbound", bindType, false, itemInfo and itemInfo.isBound
  elseif bindType == 2 then
    return "BoE", bindType, false, itemInfo and itemInfo.isBound
  elseif bindType == 3 then
    return "BoU", bindType, false, itemInfo and itemInfo.isBound
  elseif bindType == 4 then
    return "Quest", bindType, false, itemInfo and itemInfo.isBound
  end
  return "", bindType, false, itemInfo and itemInfo.isBound
end

--- Check whether a bag item is bound to this character rather than the account.
---@param bagID number Bag identifier.
---@param slot number Bag slot.
---@param info table Current container item information.
---@return boolean soulbound Whether the item is character-bound.
local function isSoulboundBagItem(bagID, slot, info)
  if not info.isBound then return false end
  local _, _, accountBound = getBindInfo(bagID, slot, info.hyperlink)
  return not accountBound
end

--- Check whether the client can validate individual auction items.
---@return boolean available Whether auction eligibility can be checked.
local function auctionEligibilityAvailable()
  return C_AuctionHouse and type(C_AuctionHouse.IsSellItemValid) == "function"
    and ItemLocation and type(ItemLocation.CreateFromBagAndSlot) == "function" or false
end

--- Check a live bag stack against the requirements for an Auction flag.
---@param bagID number Bag identifier.
---@param slot number Bag slot.
---@param info table Container item information.
---@param accountBound boolean Whether the item is account-bound.
---@return boolean|nil eligible Nil if the item or auction data is unavailable.
local function auctionFlagEligibility(bagID, slot, info, accountBound)
  if info.isBound or accountBound then return false end
  if not info.hyperlink then return nil end
  if not auctionEligibilityAvailable() then return nil end
  local location = ItemLocation:CreateFromBagAndSlot(bagID, slot)
  if not location or not location:IsValid() then return nil end
  local valid = C_AuctionHouse.IsSellItemValid(location, false)
  if type(valid) == "boolean" then return valid end
end

-- Extracts the upgrade track (e.g. "Champion 5/6") from the tooltip. There's no direct API for
-- this -- every addon that shows it does the same tooltip-line scan.
local function getUpgradeTrack(bagID, slot)
  for _, text in ipairs(scanBagItemLines(bagID, slot)) do
    local plainText = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local track, cur, max = plainText:match("(%a+)%s+(%d+)%s*/%s*(%d+)")
    if track and TRACK_NAMES[track] then
      return track:sub(1, 1):upper() .. cur
    end
  end
  return nil
end

--=====================================================================
-- Row data collection
--=====================================================================

--- Group items from all available bags, including the reagent bag.
---@return table groups Combined item rows and their underlying bag slots.
-- Walks every tracked bag slot and groups identical items (same hyperlink) into one combined row, the
-- same way the default UI's "combined bags" view merges stacks together. Each group remembers every
-- underlying bagID/slot ("entries") so actions (locking, dragging, splitting) can still reach the real
-- item(s) once expanded.
local function collectGroups(includeAllItems)
  local groups, order = {}, {}
  local selling = selectedView() == "selling"
  for _, bagID in ipairs(bagIDs()) do
    local numSlots = C_Container.GetContainerNumSlots(bagID)
    for slot = 1, numSlots do
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      if info and info.itemID and (includeAllItems or not info.isFiltered)
        and (includeAllItems or not selling or not info.hasNoValue) then
        local bindLabel, bindType, accountBound, isBound = getBindInfo(bagID, slot, info.hyperlink)
        local auctionEligible = auctionFlagEligibility(bagID, slot, info, accountBound)
        local binding = accountBound and isRetail() and "warbound"
          or (isBound or accountBound) and "soulbound" or "unbound"
        -- Copies with the same link can have different binding and auction eligibility.
        local key = tostring(info.hyperlink or info.itemID) .. "\031" .. binding
          .. (info.isBound and "\031bound" or "\031unbound")
          .. (auctionEligible == nil and "\031auction-unknown" or auctionEligible and "\031auction-yes" or "\031auction-no")
        local group = groups[key]
        if not group then
          group = {
            key = key,
            itemID = info.itemID,
            hyperlink = info.hyperlink,
            itemName = info.itemName,
            icon = info.iconFileID,
            quality = info.quality,
            bindLabel = bindLabel,
            bindType = bindType,
            accountBound = accountBound,
            isBound = isBound,
            binding = binding,
            auctionEligible = auctionEligible,
            soulbound = info.isBound and not accountBound or false,
            count = 0,
            entries = {},
          }
          groups[key] = group
          order[#order + 1] = group
        end
        group.count = group.count + (info.stackCount or 1)
        group.entries[#group.entries + 1] = { bagID = bagID, slot = slot, count = info.stackCount or 1, isBound = info.isBound }
      end
    end
  end

  -- Decorate each group with the details that need a slower lookup (GetItemInfo/tooltip), using the
  -- group's first entry as the representative bag slot for bind/track text.
  for _, group in ipairs(order) do
    local itemName, itemLink, quality, itemLevel, _, itemType, itemSubType, _, itemEquipLoc, _, sellPrice,
      classID, subclassID, _, _, _, isCraftingReagent = C_Item.GetItemInfo(group.hyperlink)
    group.itemName = itemName or group.itemName
    group.quality = group.quality or quality
    if C_TradeSkillUI and C_TradeSkillUI.GetItemCraftedQualityByItemInfo then
      local ok, craftedQuality = pcall(C_TradeSkillUI.GetItemCraftedQualityByItemInfo, group.hyperlink)
      group.craftedQuality = ok and craftedQuality or nil
    end
    local qualityInfo = C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityInfo
      and C_TradeSkillUI.GetItemReagentQualityInfo(group.itemID)
    group.qualityAtlas = qualityInfo and qualityInfo.iconChat
      or group.craftedQuality and group.craftedQuality > 0
      and "Professions-Icon-Quality-12-Tier" .. group.craftedQuality .. "-Inv"
    local first = group.entries[1]
    group.itemLevel = C_Item.GetDetailedItemLevelInfo(group.hyperlink) or itemLevel
    group.upgradeTrack = first and getUpgradeTrack(first.bagID, first.slot) or nil
    group.isArmor = classID == ARMOR_CLASS_ID
    group.isEquipment = (classID == ARMOR_CLASS_ID or classID == 2) and EQUIPMENT_SLOTS[itemEquipLoc]
      and (itemEquipLoc ~= "INVTYPE_RELIC" or not isRetail())
    group.classID, group.subclassID, group.equipLoc, group.sellPrice, group.isCraftingReagent =
      classID, subclassID, itemEquipLoc, sellPrice, isCraftingReagent
    if group.isArmor or (selectedView() == "gear" and group.isEquipment) then
      group.armorType = itemSubType
      group.armorSlot = itemEquipLoc and _G[itemEquipLoc]
    end
    if selectedView() == "gear" and gear then
      group.comparisons, group.itemStats = gear.CompareItem(group.hyperlink, itemEquipLoc)
    elseif selectedView() == "selling" and Self.ListviewBagAuction and not group.isBound and not group.accountBound then
      group.auction = Self.ListviewBagAuction.GetQuote(group.hyperlink, function()
        if module.Refresh then module:Refresh() end
      end)
    end
    group.statusBaseKey = itemStatusKey(group.itemName, group.quality, group.itemLevel, group.upgradeTrack,
      group.hyperlink)
    group.statusKey = effectiveStatusKey(group.statusBaseKey, group.auctionEligible, settings(), group.soulbound)
    group.statusContext = {
      baseKey = group.statusBaseKey, eligible = group.auctionEligible, entries = group.entries,
      itemID = group.itemID, link = group.hyperlink, bag = settings(), soulbound = group.soulbound,
    }
    if sortColumn == "flag" then
      local status = getItemStatus(group.statusKey, group.quality, group.hyperlink,
        group.itemLevel, group.upgradeTrack)
      group.flagSortOrder = status and status.sortOrder or 0
    end
    group.statusInfo = {
      name = group.itemName,
      quality = group.quality,
      itemLevel = group.itemLevel,
      upgradeTrack = group.upgradeTrack,
      link = group.hyperlink,
      icon = group.icon,
    }
  end

  table.sort(order, function(a, b)
    if not a or not b then return a ~= nil end
    local result
    if sortColumn == "quantity" then
      result = sortValueBefore(a.count, b.count)
    elseif sortColumn == "name" then
      result = sortValueBefore((a.itemName or ""):lower(), (b.itemName or ""):lower())
    elseif sortColumn == "ilvl" then
      result = sortValueBefore(a.itemLevel or 0, b.itemLevel or 0)
    elseif sortColumn == "armorType" then
      result = sortValueBefore(a.armorType or "", b.armorType or "")
    elseif sortColumn == "armorSlot" then
      result = sortValueBefore(a.armorSlot or "", b.armorSlot or "")
    elseif sortColumn == "bind" then
      result = sortValueBefore(a.bindLabel or "", b.bindLabel or "")
    elseif sortColumn == "vendor" then
      result = sortValueBefore(a.sellPrice or 0, b.sellPrice or 0)
    elseif sortColumn == "auction" then
      result = sortValueBefore(a.auction and a.auction.minimum or 0, b.auction and b.auction.minimum or 0)
    elseif sortColumn == "upgrade" then
      local ap, as, bp, bs = 0, 0, 0, 0
      for _, comparison in ipairs(a.comparisons or {}) do
        ap, as = ap + comparison.primary, as + comparison.secondary
      end
      for _, comparison in ipairs(b.comparisons or {}) do
        bp, bs = bp + comparison.primary, bs + comparison.secondary
      end
      result = sortValueBefore(ap, bp) or (ap == bp and sortValueBefore(as, bs))
    elseif sortColumn == "flag" then
      result = sortValueBefore(a.flagSortOrder, b.flagSortOrder)
    else
      if a.quality ~= b.quality then return (a.quality or -1) > (b.quality or -1) end
    end
    if result ~= nil then return result end
    return (a.itemName or "") < (b.itemName or "")
  end)

  return order
end

--- Remove one-time marks when no matching item variant remains in the player's bags.
---@param bag table Current Listview Bag settings.
---@return boolean removed Whether one-time entries were removed.
junk.reconcileOneTimeFlags = function(bag)
  local needsPresenceCheck = false
  for _, status in ipairs(ITEM_STATUSES) do
    if status.onceField then
      for _, entry in pairs(bag[status.onceField]) do
        if type(entry) == "table" and entry.link and type(entry.remaining) ~= "number" then
          needsPresenceCheck = true
          break
        end
      end
    end
    if needsPresenceCheck then break end
  end
  -- Quantity-limited flags are reconciled by their transfer jobs, not by whether an item is still carried.
  if not needsPresenceCheck then return false end
  local present, complete = {}, true
  for _, status in ipairs(ITEM_STATUSES) do
    if status.onceField then present[status.onceField] = {} end
  end
  for _, group in ipairs(collectGroups(true)) do
    if group.hyperlink and group.quality ~= nil and group.itemLevel ~= nil then
      local variantKey = junk.variantKey(group.hyperlink, group.quality, group.itemLevel, group.upgradeTrack)
      if variantKey then
        for field in pairs(present) do present[field][variantKey] = true end
      else
        complete = false
      end
    else
      complete = false
    end
  end
  if not complete then return false end

  local removed = false
  for _, status in ipairs(ITEM_STATUSES) do
    if status.onceField then
      for key, entry in pairs(bag[status.onceField]) do
        local variantKey = type(entry) == "table" and junk.variantKey(
          entry.link, entry.quality, entry.itemLevel, entry.upgradeTrack)
        if variantKey and not present[status.onceField][variantKey]
          and not (type(entry) == "table" and type(entry.remaining) == "number") then
          bag[status.onceField][key] = nil
          removed = true
        end
      end
    end
  end
  return removed
end

--=====================================================================
-- Frame construction (declared up front, built lazily the first time the module is enabled)
--=====================================================================

local frame, content, scrollFrame, scrollChild, headerFrame, footer, searchBox
local bankDeposit = { generation = 0 }
local headerButtons = {}
local columnLayout = {}
local rowPool = {}
local expandedGroups = {}
local bagKeyBindingButton
local layoutHeaders, renderRows, positionRowCells, layoutFrame
local updateAuctionView
local sellMarkedTrashItems, updateMerchantJunkButton
-- Tracked from MERCHANT_SHOW/MERCHANT_CLOSED rather than MerchantFrame:IsShown(), because Blizzard's
-- frame may not have shown/hidden yet when our handler for the same event runs.
local merchantOpen = false
local mailOpen = false
local bankOpen = false
local guildBankOpen = false
local trackedCursorItem

--- Validate an optional saved one-time quantity while preserving legacy unlimited flags.
---@param entry any Saved one-time flag.
---@return boolean valid Whether its quantity is usable or absent.
function bankDeposit.ValidAmount(entry)
  if type(entry) ~= "table" then return true end
  local amount = entry.remaining
  return amount == nil or type(amount) == "number" and amount > 0
    and amount <= 9007199254740991 and amount == math.floor(amount)
end

--- Find an empty slot suitable for staging a split stack.
---@param sourceBag number Bag containing the original stack.
---@return number|nil bagID Bag identifier.
---@return number|nil slot Empty slot.
function bankDeposit.FindSplitSlot(sourceBag)
  --- Find an empty slot in one bag.
  ---@param bagID number Bag identifier.
  ---@return number|nil slot Empty slot.
  local function emptySlot(bagID)
    for slot = 1, C_Container.GetContainerNumSlots(bagID) do
      if not C_Container.GetContainerItemInfo(bagID, slot) then return slot end
    end
  end
  local slot = emptySlot(sourceBag)
  if slot then return sourceBag, slot end
  for _, bagID in ipairs(bagIDs()) do
    if bagID ~= sourceBag and (bagID == 0 or select(2, C_Container.GetContainerNumFreeSlots(bagID)) == 0) then
      slot = emptySlot(bagID)
      if slot then return bagID, slot end
    end
  end
end

--- Split and verify a partial stack before an automated bank or auction operation uses it.
---@param item table Original bag location, link, count, and requested quantity.
---@param valid function Reports whether the operation is still current.
---@param done function Receives the staged bag and slot, or nil and an error.
function module:StageFlaggedStack(item, valid, done)
  if not valid() then done(nil, nil, "The item flag or operation changed."); return end
  if GetCursorInfo() then done(nil, nil, "Put down the item on your cursor first."); return end
  local info = C_Container.GetContainerItemInfo(item.bagID, item.slot)
  if not info or info.isLocked or info.hyperlink ~= item.link or (info.stackCount or 1) ~= item.count then
    done(nil, nil, "The item changed before its stack could be split.")
    return
  end
  local bagID, slot = bankDeposit.FindSplitSlot(item.bagID)
  if not bagID then done(nil, nil, "Make room in a compatible bag before splitting the stack."); return end
  C_Container.SplitContainerItem(item.bagID, item.slot, item.quantity)
  local cursorType, _, cursorLink = GetCursorInfo()
  if cursorType ~= "item" or cursorLink ~= item.link then
    done(nil, nil, "Unable to split the item; check the item on your cursor.")
    return
  end
  C_Container.PickupContainerItem(bagID, slot)
  if GetCursorInfo() then
    done(nil, nil, "Unable to place the split stack; return the item on your cursor to your bags.")
    return
  end
  local elapsed, delay = 0.1, 0.1
  --- Wait for Blizzard to finish placing the exact requested stack.
  local function check()
    if not valid() then done(nil, nil, "The operation changed while splitting the stack."); return end
    local staged = C_Container.GetContainerItemInfo(bagID, slot)
    if staged and not staged.isLocked and staged.hyperlink == item.link and staged.stackCount == item.quantity then
      done(bagID, slot)
    elseif elapsed >= 3 then
      done(nil, nil, "The split stack could not be confirmed.")
    else
      delay = math.min(delay + 0.1, 3 - elapsed)
      elapsed = elapsed + delay
      C_Timer.After(delay, check)
    end
  end
  C_Timer.After(delay, check)
end

--- Verify that deposited items have left the player's bags before removing their Bank flags.
---@param bag table Profile settings captured when the deposit began.
---@param pendingKeys table Status keys awaiting verification.
function bankDeposit.Verify(bag, pendingKeys)
  local startedAt = GetTime()
  local delay = 0.1
  local generation = bankDeposit.generation

  --- Recheck remaining stacks and remove only flags for fully deposited items.
  local function check()
    if generation ~= bankDeposit.generation or settings() ~= bag then
      bankDeposit.inProgress = false
      if bankDeposit.button then bankDeposit.button:Enable() end
      return
    end

    local present = {}
    for _, group in ipairs(collectGroups(true)) do
      present[group.statusKey] = true
      present[group.hyperlink or ("item:" .. group.itemID)] = true
    end

    for key, identities in pairs(pendingKeys) do
      local remaining = present[key]
      for identity in pairs(identities) do
        if present[identity] then remaining = true; break end
      end
      if not remaining then
        bag.bankItems[key] = nil
        bag.bankItemsOnce[key] = nil
        pendingKeys[key] = nil
      end
    end

    if next(pendingKeys) and GetTime() - startedAt < 3 then
      delay = math.min(delay + 0.1, 0.5)
      C_Timer.After(delay, check)
      return
    end

    bankDeposit.inProgress = false
    if bankDeposit.button then bankDeposit.button:Enable() end
    module:Refresh()
    local registry = LibStub("AceConfigRegistry-3.0", true)
    if registry then registry:NotifyChange("SlackHacks") end
  end

  C_Timer.After(delay, check)
end

--- Deposit carried items that have the Bank flag into the currently selected bank.
---@param bankType number|nil Optional bank type, defaulting to the active BankFrame tab.
function module:DepositBankFlaggedItems(bankType)
  if not isModuleEnabled() then return end
  if not C_Bank or not C_Container.UseContainerItem or not BankFrame or not BankFrame:IsShown() then
    prn("The bank is not available for depositing items.")
    return
  end

  bankType = bankType or (BankFrame.GetActiveBankType and BankFrame:GetActiveBankType())
  if bankType == nil or (C_Bank.CanUseBank and not C_Bank.CanUseBank(bankType)) then
    prn("The selected bank is not available.")
    return
  end
  if bankDeposit.inProgress then return end

  local bag = settings()
  local targets, finiteTargets, pendingKeys, planned, skipped = {}, {}, {}, {}, 0
  for _, group in ipairs(collectGroups(true)) do
    local key = group.statusKey
    if bag.bankItems[key] ~= nil or bag.bankItemsOnce[key] ~= nil then
      local once = bag.bankItemsOnce[key]
      if type(once) == "table" and once.uncertain then
        prn("A Bank Once deposit could not be confirmed; check your bank and flag the item again.")
      elseif not bankDeposit.ValidAmount(once) then
        prn("A Bank Once flag has an invalid quantity; select its quantity again.")
      else
        for _, entry in ipairs(group.entries) do
          local info = C_Container.GetContainerItemInfo(entry.bagID, entry.slot)
          if info and not info.isLocked then
            local location = ItemLocation:CreateFromBagAndSlot(entry.bagID, entry.slot)
            local allowed = location and location:IsValid()
              and (not C_Bank.IsItemAllowedInBankType or C_Bank.IsItemAllowedInBankType(bankType, location))
            local refundable = allowed and Enum.BankType and bankType == Enum.BankType.Account
              and C_Item.CanBeRefunded and C_Item.CanBeRefunded(location)
            if allowed and not refundable then
              if type(once) == "table" and type(once.remaining) == "number" then
                local available = planned[key]
                if available == nil then available = once.remaining end
                local quantity = math.min(entry.count, available)
                if quantity > 0 then
                  finiteTargets[#finiteTargets + 1] = { bagID = entry.bagID, slot = entry.slot,
                    link = group.hyperlink, count = entry.count, quantity = quantity, key = key, flag = once }
                  planned[key] = available - quantity
                end
              else
                targets[#targets + 1] = { bagID = entry.bagID, slot = entry.slot }
                pendingKeys[key] = pendingKeys[key] or {}
                pendingKeys[key][group.hyperlink or ("item:" .. group.itemID)] = true
              end
            else
              skipped = skipped + 1
            end
          elseif info then
            skipped = skipped + 1
          end
        end
      end
    end
  end

  if #targets == 0 and #finiteTargets == 0 then
    prn(skipped > 0 and "Some Bank-flagged items cannot be deposited into this bank."
      or "No eligible Bank-flagged items were found in your bags.")
    return
  end

  bankDeposit.inProgress = true
  bankDeposit.generation = bankDeposit.generation + 1
  if bankDeposit.button then bankDeposit.button:Disable() end
  if skipped > 0 then
    prn("Some Bank-flagged items cannot be deposited into this bank.")
  end
  local generation = bankDeposit.generation
  --- Stop or finish finite deposits before issuing the existing unlimited deposits.
  ---@param message string|nil Failure to report instead of continuing.
  local function finish(message)
    if generation ~= bankDeposit.generation then return end
    if message then prn(message) end
    if not message and isModuleEnabled() and settings() == bag and BankFrame:IsShown() then
      for _, target in ipairs(targets) do
        C_Container.UseContainerItem(target.bagID, target.slot, nil, bankType, false)
      end
    end
    bankDeposit.Verify(bag, pendingKeys)
  end
  local index = 1
  --- Deposit one verified stack at a time so only confirmed quantities consume the flag.
  local function advance()
    if generation ~= bankDeposit.generation then return end
    local target = finiteTargets[index]
    if not target then finish(); return end
    --- Verify that the bank, profile, and requested quantity have not changed.
    ---@return boolean valid Whether this deposit may still proceed.
    local function valid()
      return generation == bankDeposit.generation and isModuleEnabled() and settings() == bag
        and BankFrame:IsShown() and (not BankFrame.GetActiveBankType or BankFrame:GetActiveBankType() == bankType)
        and (not C_Bank.CanUseBank or C_Bank.CanUseBank(bankType))
        and bag.bankItemsOnce[target.key] == target.flag and not target.flag.uncertain
        and target.flag.remaining >= target.quantity
    end
    if not valid() then
      finish("Bank deposit stopped because the bank, item flag, or profile changed.")
      return
    end
    --- Deposit the staged or original stack and confirm that it left its slot.
    ---@param bagID number|nil Bag containing the staged stack.
    ---@param slot number|nil Slot containing the staged stack.
    ---@param errorMessage string|nil Staging failure explanation.
    local function deposit(bagID, slot, errorMessage)
      if not bagID then finish("Bank deposit stopped: " .. errorMessage); return end
      if not valid() then finish("Bank deposit stopped because the bank, item flag, or profile changed."); return end
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      local location = ItemLocation:CreateFromBagAndSlot(bagID, slot)
      if not info or info.isLocked or info.hyperlink ~= target.link
        or (info.stackCount or 1) ~= target.quantity or not location or not location:IsValid()
        or (C_Bank.IsItemAllowedInBankType and not C_Bank.IsItemAllowedInBankType(bankType, location))
        or (Enum.BankType and bankType == Enum.BankType.Account and C_Item.CanBeRefunded
          and C_Item.CanBeRefunded(location)) then
        finish("Bank deposit stopped because the item or bank eligibility changed.")
        return
      end
      local remainingBefore = target.flag.remaining
      -- Persist the unresolved transfer before sending it so a reload cannot silently retry it.
      target.flag.uncertain = true
      C_Container.UseContainerItem(bagID, slot, nil, bankType, false)
      local elapsed, delay = 0.1, 0.1
      --- Wait for the deposited stack to leave its original slot.
      local function confirm()
        local current = C_Container.GetContainerItemInfo(bagID, slot)
        if not current then
          if bag.bankItemsOnce[target.key] ~= target.flag or target.flag.remaining ~= remainingBefore then
            if bag.bankItemsOnce[target.key] == target.flag then target.flag.uncertain = true end
            finish("A Bank Once flag changed during deposit; check its remaining quantity.")
            return
          end
          target.flag.uncertain = nil
          target.flag.remaining = target.flag.remaining - target.quantity
          if target.flag.remaining <= 0 then bag.bankItemsOnce[target.key] = nil end
          index = index + 1
          advance()
        elseif elapsed >= 3 then
          if bag.bankItemsOnce[target.key] == target.flag then target.flag.uncertain = true end
          finish("Bank deposit could not be confirmed; check your bank and flag the item again.")
        else
          delay = math.min(delay + 0.1, 3 - elapsed)
          elapsed = elapsed + delay
          C_Timer.After(delay, confirm)
        end
      end
      C_Timer.After(delay, confirm)
    end
    if target.quantity < target.count then
      module:StageFlaggedStack(target, valid, deposit)
    else
      deposit(target.bagID, target.slot)
    end
  end
  advance()
end

--- Start a manual deposit from the BankFrame button.
---@return nil
function bankDeposit.OnClick()
  module:DepositBankFlaggedItems()
end

--- Show a short explanation of the selective bank deposit.
---@param button table Deposit button.
function bankDeposit.OnEnter(button)
  GameTooltip:SetOwner(button, "ANCHOR_TOP")
  GameTooltip:SetText("Deposits eligible items flagged for Bank.")
  GameTooltip:AddLine("Items that cannot be deposited remain flagged.", 1, 1, 1, true)
  GameTooltip:Show()
end

--- Hide the bank deposit button tooltip.
function bankDeposit.OnLeave()
  GameTooltip:Hide()
end

--- Run a deferred automatic deposit after Blizzard finishes opening the bank panel.
---@return nil
function bankDeposit.RunScheduled()
  local bag = bankDeposit.scheduledProfile
  bankDeposit.scheduledProfile = nil
  if bag and bankOpen and isModuleEnabled() and settings() == bag and bag.autoDepositBankItems
    and BankFrame and BankFrame:IsShown() then
    module:DepositBankFlaggedItems()
  end
end

--- Schedule an automatic deposit for the current profile when the bank opens.
function bankDeposit.ScheduleAuto()
  local bag = settings()
  if not bag.autoDepositBankItems or not C_Timer then return end
  bankDeposit.scheduledProfile = bag
  C_Timer.After(0.2, bankDeposit.RunScheduled)
end

--- Add the flagged-item deposit button beside Blizzard's bank search field.
function bankDeposit.InstallButton()
  if not BankFrame or not BankItemSearchBox then return end
  if not bankDeposit.button then
    bankDeposit.button = CreateFrame("Button", "SlackHacksBankDepositFlaggedItemsButton",
      BankFrame, "UIPanelButtonTemplate")
    bankDeposit.button:SetSize(185, 22)
    bankDeposit.button:SetPoint("RIGHT", BankItemSearchBox, "LEFT", -8, 0)
    bankDeposit.button:SetText("Deposit Bank Flagged Items")
    bankDeposit.button:SetScript("OnClick", bankDeposit.OnClick)
    bankDeposit.button:SetScript("OnEnter", bankDeposit.OnEnter)
    bankDeposit.button:SetScript("OnLeave", bankDeposit.OnLeave)
  end
  bankDeposit.button:Show()
end

--- Return the fixed width for a column in the selected client and view.
---@param colID string Column identifier.
---@param view string View identifier.
---@param forever boolean Whether the Forever client is active.
---@param retail boolean Whether the Retail client is active.
---@return number width Column width.
local function fixedColumnWidth(colID, view, forever, retail)
  local width = COLUMN_DEFS[colID].width
  if view == "gear" and (colID == "armorType" or colID == "armorSlot") then width = 52 end
  if forever then
    local reclaimed = COLUMN_DEFS.ilvl.width / 2
    if colID == "ilvl" then return reclaimed end
    if view == "gear" and colID == "upgrade" or view == "selling" and colID == "vendor" then
      return width + reclaimed
    end
  elseif retail and view == "gear" then
    local reclaimed = COLUMN_DEFS.ilvl.width * 0.3
    if colID == "ilvl" then return width - reclaimed end
    if colID == "upgrade" then return width + reclaimed end
  end
  return width
end

--- Distribute column widths, giving the name column the remaining space.
local function computeLayout()
  local contentWidth = scrollChild:GetWidth()
  local fixedWidth = 0
  local columns = activeColumns()
  local view = selectedView()
  local forever = isForever()
  local retail = isRetail()
  for _, colID in ipairs(columns) do
    local def = COLUMN_DEFS[colID]
    if not def.flexible then
      local width = fixedColumnWidth(colID, view, forever, retail)
      fixedWidth = fixedWidth + width + CELL_PAD
    end
  end
  local minimumName = view == "gear" and 115 or COLUMN_DEFS.name.width
  local flexWidth = math.max(minimumName, contentWidth - COLLAPSE_WIDTH - STATUS_WIDTH - fixedWidth - CELL_PAD)

  local x = COLLAPSE_WIDTH + CELL_PAD
  columnLayout = {}
  for _, colID in ipairs(columns) do
    local def = COLUMN_DEFS[colID]
    local width = def.flexible and flexWidth or fixedColumnWidth(colID, view, forever, retail)
    columnLayout[colID] = { x = x, width = width }
    x = x + width + CELL_PAD
  end
end

-- Column headers are draggable buttons; dropping one near another header swaps their order. This is a
-- simple "closest header wins" reorder (no drag ghost) rather than a fully animated reflow, per the
-- "simplest implementation" guidance.
local draggingColumn

--- Select a sort column or reverse its current direction.
---@param colID string Column identifier.
local function selectSortColumn(colID)
  if sortColumn == colID then
    sortAscending = not sortAscending
  else
    sortColumn = colID
    sortAscending = true
  end
  renderRows()
end

local function onHeaderDragStart(self)
  if selectedView() ~= "default" then return end
  draggingColumn = self.columnID
end

local function onHeaderDragStop(self)
  if not draggingColumn then return end
  local order = settings().columnOrder
  local myIndex
  for i, id in ipairs(order) do
    if id == draggingColumn then myIndex = i end
  end
  if myIndex then
    local cursorX = GetCursorPosition() / (self:GetEffectiveScale())
    local bestIndex, bestDist = myIndex, nil
    for i, id in ipairs(order) do
      local btn = headerButtons[id]
      local left = btn:GetLeft()
      if left then
        local center = left + btn:GetWidth() / 2
        local dist = math.abs(center - cursorX)
        if not bestDist or dist < bestDist then
          bestDist, bestIndex = dist, i
        end
      end
    end
    if bestIndex ~= myIndex then
      table.remove(order, myIndex)
      table.insert(order, bestIndex, draggingColumn)
      layoutHeaders()
      renderRows()
    end
  end
  draggingColumn = nil
end

layoutHeaders = function()
  computeLayout()

  -- Blizzard's own ColumnDisplayMixin:LayoutColumns() (confirmed via SharedUIPanelTemplates.lua) builds
  -- and positions the header buttons itself (BOTTOMLEFT-chained, real "ColumnDisplayButtonTemplate" art)
  -- -- reused directly instead of hand-positioning plain buttons, which is what didn't look right before.
  local columnInfo = {}
  local order = activeColumns()
  for index, colID in ipairs(order) do
    local width = columnLayout[colID].width
    if index < #order then
      width = width + CELL_PAD + 2
    end
    columnInfo[#columnInfo + 1] = { title = COLUMN_DEFS[colID].label, width = width }
  end
  headerFrame:LayoutColumns(columnInfo)

  -- LayoutColumns sets each header's ID to its 1-based position in columnInfo -- used here (rather than
  -- relying on the FramePool's active-object iteration order, which isn't guaranteed) to reattach our
  -- own column identity and drag-to-reorder scripts on top of Blizzard's real header buttons.
  wipe(headerButtons)
  for header in headerFrame.columnHeaders:EnumerateActive() do
    local colID = order[header:GetID()]
    header.columnID = colID
    if not header.sortIcon then
      header.sortIcon = header:CreateTexture(nil, "OVERLAY")
      header.sortIcon:SetTexture(SORT_ARROW_TEXTURE)
      header.sortIcon:SetSize(10, 10)
      header.sortIcon:SetPoint("RIGHT", header, "RIGHT", -3, 0)
    end
    header.sortIcon:SetShown(sortColumn == colID)
    if sortColumn == colID then
      header.sortIcon:SetRotation(sortAscending and math.pi / 2 or -math.pi / 2)
    end
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", onHeaderDragStart)
    header:SetScript("OnDragStop", onHeaderDragStop)
    headerButtons[colID] = header
  end
  local flagSortIcon = content.statusHeaderButton.sortIcon
  flagSortIcon:SetShown(sortColumn == "flag")
  if sortColumn == "flag" then
    flagSortIcon:SetRotation(sortAscending and math.pi / 2 or -math.pi / 2)
  end
end

--=====================================================================
-- Row widgets
--=====================================================================

--- Classify an item for the bag filters and mail summaries.
---@param group table Collected item and its metadata.
---@param bag table|nil Current bag settings, if already available.
---@param ignoreEssentials boolean|nil Use normal item categories without Listview Bag overrides.
---@return string category Item category identifier.
local function itemCategory(group, bag, ignoreEssentials)
  -- The game does not expose its sorter classification. Resolve overlapping item properties
  -- in priority order, independently of which filters are enabled.
  if not ignoreEssentials then
    bag = bag or settings()
    local arrow = group.classID == PROJECTILE_CLASS_ID and group.subclassID == ARROW_SUBCLASS_ID
    local professionTool = group.classID == 19 and group.equipLoc == "INVTYPE_PROFESSION_TOOL"
    local fishingPole = group.classID == 2 and group.subclassID == 20
      or professionTool and group.subclassID == 9
    local enchantingRod = professionTool and group.subclassID == 8
    if not (arrow and isRetail()) and module:IsEssentialItemAvailable(group.itemID)
      and (bag.customEssentialItems[group.itemID]
        or (ESSENTIAL_ITEM_IDS[group.itemID] and bag.essentialItems[group.itemID] ~= false)
        or (fishingPole and bag.essentialItems[6256] ~= false)
        or (enchantingRod and bag.essentialItems[6218] ~= false)
        or (group.itemID == SOUL_SHARD_ITEM_ID and bag.essentialItems.soulShards)
        or (arrow and bag.essentialItems.arrows)) then
      return "special"
    end
  end
  if (FOREVER_EDIBLE_RAW_FISH_IDS[group.itemID]
    or (group.classID == PROJECTILE_CLASS_ID and group.subclassID == ARROW_SUBCLASS_ID)) and isForever() then
    return "consumables"
  elseif group.classID == 12 or group.bindType == 4 then
    return "quest"
  elseif group.quality == 0 and group.sellPrice ~= nil then
    return "junk"
  elseif group.isCraftingReagent then
    return "reagents"
  elseif EQUIPMENT_SLOTS[group.equipLoc] and (group.equipLoc ~= "INVTYPE_RELIC" or not isRetail()) then
    return "equipment"
  elseif group.classID == 0 then
    return "consumables"
  elseif group.classID == 7 then
    return "professionGoods"
  end
  return "other"
end

--- Capture ledger metadata using native item categories without Listview Bag Essentials overrides.
---@param bagID number|nil Container identifier; nil for equipped or cached items.
---@param slot number|nil Container slot.
---@param info table Container item information or a cached hyperlink.
---@return table item Serializable metadata for a ledger entry.
function module:GetInventoryLogMetadata(bagID, slot, info)
  local name, _, quality, _, _, _, _, stackSize, equipLoc, icon, sellPrice, classID, subclassID,
    bindType, _, _, isCraftingReagent = C_Item.GetItemInfo(info.hyperlink)
  local accountBound, bound = false, info.isBound
  if bagID ~= nil then
    local label
    label, bindType, accountBound, bound = getBindInfo(bagID, slot, info.hyperlink)
    bound = bound or label == "Soulbound"
  end
  local item = { link = info.hyperlink, name = name,
    itemID = info.itemID or tonumber(info.hyperlink:match("item:(%d+)")),
    quality = info.quality or quality, stackSize = stackSize, equipLoc = equipLoc, icon = info.iconFileID or icon,
    sellPrice = sellPrice, classID = classID, subclassID = subclassID, bindType = bindType,
    isCraftingReagent = isCraftingReagent }
  item.binding = accountBound and isRetail() and "warbound"
    or (bound or accountBound) and "soulbound" or "unbound"
  if name then item.category = itemCategory(item, nil, true) end
  return item
end

--- Classify cached ledger metadata independently of Listview Bag Essentials preferences.
---@param item table Cached static item metadata.
---@return string category Current item category identifier.
function module:GetInventoryLogCategory(item)
  return itemCategory(item, nil, true)
end

--- Check an item against the selected flag, binding, and item-category filters.
---@param group table Collected item and its metadata.
---@return boolean matches Whether the item is visible.
local function matchesFilters(group)
  local bag = settings()
  local status = getItemStatus(group.statusKey, group.quality, group.hyperlink,
    group.itemLevel, group.upgradeTrack)
  if bag.flagFilters[status and status.id or "unflagged"] == false then return false end
  local binding = group.binding or (group.accountBound and isRetail() and "warbound")
    or (group.isBound or group.accountBound) and "soulbound" or "unbound"
  if bag.bindingFilters[binding] == false then return false end
  local category = itemCategory(group, bag)
  if category == "consumables" and FOREVER_EDIBLE_RAW_FISH_IDS[group.itemID] and isForever() then
    return bag.categoryFilters.consumables ~= false or bag.categoryFilters.reagents ~= false
  end
  return bag.categoryFilters[category] ~= false
end

--- Check whether a flag prevents auctioning through the list view.
---@param key string Item status key.
---@param quality number|nil Item quality.
---@param bag table Current bag settings.
---@return boolean blocked Whether an auction is blocked.
local function isAuctionBlocked(key, quality, bag)
  return bag.protectedItems[key] ~= nil
    or quality ~= 0 and (bag.bankItems[key] ~= nil or bag.bankItemsOnce[key] ~= nil or bag.mailItems[key] ~= nil)
end

--- Keep only bag slots that Blizzard considers eligible for auction.
---@param group table Collected item and its bag entries.
---@return boolean eligible Whether the group has any sellable entries.
local function filterAuctionEntries(group)
  if group.isBound or group.accountBound or type(group.sellPrice) ~= "number" or group.sellPrice <= 0
    or isAuctionBlocked(group.statusKey, group.quality, settings()) then return false end
  local entries, count = {}, 0
  for _, entry in ipairs(group.entries) do
    local location = ItemLocation:CreateFromBagAndSlot(entry.bagID, entry.slot)
    if location:IsValid() and C_AuctionHouse.IsSellItemValid(location, false) then
      entries[#entries + 1] = entry
      count = count + entry.count
    end
  end
  group.entries, group.count = entries, count
  return #entries > 0
end

--- Initialize the additive gear-filter settings for existing profiles.
---@return table filters Gear filter settings.
local function gearFilters()
  local bag = settings()
  bag.gearFilters = bag.gearFilters or {}
  local filters = bag.gearFilters
  filters.types = filters.types or {}
  filters.slots = filters.slots or {}
  filters.stats = filters.stats or {}
  return filters
end

--- Check a gear item against its type, slot, stat, and downgrade filters.
---@param group table Collected item and comparisons.
---@return boolean matches Whether the item is visible in Gear view.
local function matchesGearFilters(group)
  if not gear or not gear.GetSlots(group.equipLoc) then return false end
  local filters = gearFilters()
  local typeKey = tostring(group.classID) .. ":" .. tostring(group.subclassID)
  local choices = gear.FilterChoices(EQUIPMENT_SLOTS)
  for _, section in ipairs({ choices[1], choices[2] }) do
    local key = section.key == "types" and typeKey or group.equipLoc
    local choice = section.byKey[key]
    if choice and not gear.ChoiceEnabled(filters[section.key], choice) then return false end
  end
  if filters.types[typeKey] == false or filters.slots[group.equipLoc] == false then return false end
  if filters.downgradeOnly and not gear.IsDowngrade(group.comparisons) then return false end
  if not next(filters.stats) then return true end
  local restricted = false
  for _, choice in ipairs(choices[3].entries) do
    if not gear.ChoiceEnabled(filters.stats, choice) then
      restricted = true
      break
    end
  end
  if not restricted then return true end
  for _, choice in ipairs(choices[3].entries) do
    if gear.ChoiceEnabled(filters.stats, choice) then
      if gear.StatChoiceMatches(choice, group.itemStats) then return true end
    end
  end
  local sturdy = choices[3].byKey.ITEM_MOD_CR_STURDINESS_SHORT
  if sturdy and gear.ChoiceEnabled(filters.stats, sturdy)
    and group.entries and group.entries[1] and _G.ITEM_MOD_CR_STURDINESS_SHORT then
    -- Indestructible may be a tooltip-only property rather than a numeric item stat.
    local first = group.entries[1]
    for _, line in ipairs(scanBagItemLines(first.bagID, first.slot)) do
      if line == _G.ITEM_MOD_CR_STURDINESS_SHORT then return true end
    end
  end
  return false
end

local refreshMailSendButton

--- Recheck a row's live items before changing their flags.
---@param context table|nil Captured row and bag slots.
---@param selected table|nil Requested status.
---@return boolean valid Whether the selection is still valid.
local function validateStatusContext(context, selected)
  if not context then
    if selected and selected.id == "auction" then
      prn("The item location is unavailable; select it again.")
      return false
    end
    return true
  end
  if context.bag ~= settings() or not context.entries or #context.entries == 0 then
    prn("The item or profile changed; select it again.")
    return false
  end
  if context.eligible == nil
    and context.bag.auctionIneligibleOverrides[ineligibleStatusKey(context.baseKey, context.soulbound)] then
    prn("Auction eligibility is not yet available; select the item again when it can be checked.")
    return false
  end
  for _, entry in ipairs(context.entries) do
    local info = C_Container.GetContainerItemInfo(entry.bagID, entry.slot)
    if not info or info.itemID ~= context.itemID or info.hyperlink ~= context.link then
      prn("The item changed; select it again.")
      return false
    end
    local _, _, accountBound = getBindInfo(entry.bagID, entry.slot, info.hyperlink)
    if selected and selected.id == "mail" and info.isBound and not accountBound then
      prn("Soulbound items cannot be mailed.")
      return false
    end
    if selected and selected.id == "vendor" then
      local sellPrice = select(11, C_Item.GetItemInfo(info.hyperlink))
      if info.hasNoValue or type(sellPrice) == "number" and sellPrice <= 0 then
        prn("This item cannot be sold to a vendor.")
        return false
      elseif type(sellPrice) ~= "number" then
        prn("The item's vendor price is not yet available.")
        return false
      end
    end
    if (info.isBound and not accountBound or false) ~= context.soulbound then
      prn("The item's binding changed; select it again.")
      return false
    end
    local eligible = auctionFlagEligibility(entry.bagID, entry.slot, info, accountBound)
    if selected and selected.id == "auction" and eligible ~= true then
      prn(eligible == false and "This item cannot be auctioned." or "Auction eligibility is not yet available.")
      return false
    end
    if eligible ~= context.eligible then
      prn("The item's auction eligibility changed; select it again.")
      return false
    end
  end
  return true
end

--- Set an item's status while retaining metadata and optionally limiting writes to Junk (Once).
---@param key string Item status key.
---@param statusInfo table Item metadata to save.
---@param selected table|nil Status definition, or nil to clear.
---@param context table|nil Captured row and bag slots.
---@param flagMode string|nil "once" for temporary flags; otherwise remember the flag.
---@param onlyJunkOnce boolean|nil Update only the exact variant's one-time Junk flag.
---@return string|nil key Saved key, or nil if validation failed.
local function setItemStatus(key, statusInfo, selected, context, flagMode, onlyJunkOnce)
  if not isModuleEnabled() then return end
  if onlyJunkOnce and selected and selected ~= ITEM_STATUSES[1] then
    prn("Right-click can only toggle the Junk (Once) flag.")
    return
  end
  if selected and (statusInfo.quality == nil or (statusInfo.quality == 0 and selected ~= PROTECT_STATUS)) then
    prn(statusInfo.quality == 0 and "Grey items can only be protected." or "Item quality is not yet available.")
    return
  end
  local variantKey = junk.variantKey(statusInfo.link, statusInfo.quality,
    statusInfo.itemLevel, statusInfo.upgradeTrack)
  if (context or onlyJunkOnce or selected) and not variantKey then
    prn("The item's exact variation is not available; try flagging it again when its link is loaded.")
    return
  end
  if selected and (not statusInfo.name or statusInfo.itemLevel == nil) then
    prn("Item information is not yet available; try flagging it again.")
    return
  end
  if not validateStatusContext(context, selected) then return end
  local listviewSettings = settings()
  if context and effectiveStatusKey(context.baseKey, context.eligible, listviewSettings, context.soulbound) ~= key then
    prn("The item's flag changed; select it again.")
    return
  end
  --- Refresh the affected bag, merchant, mail, and settings controls after either kind of flag write.
  local function refresh()
    if refreshMailSendButton then refreshMailSendButton() end
    renderRows()
    updateMerchantJunkButton()
    local registry = LibStub("AceConfigRegistry-3.0", true)
    if registry then registry:NotifyChange("SlackHacks") end
  end
  if onlyJunkOnce then
    listviewSettings.trashItemsOnce[variantKey] = selected and statusInfo or nil
    refresh()
    return key
  end
  if context and context.eligible == false then
    key = ineligibleStatusKey(context.baseKey, context.soulbound)
    listviewSettings.auctionIneligibleOverrides[key] = true
  elseif context and selected and selected.id == "auction" then
    for _, soulbound in ipairs({ false, true }) do
      local variant = ineligibleStatusKey(context.baseKey, soulbound)
      if not listviewSettings.auctionIneligibleOverrides[variant] then
        -- Preserve shared flags without duplicating mail quotas or assigning Mail to soulbound copies.
        for _, status in ipairs(ITEM_STATUSES) do
          if status.id ~= "auction" and (not soulbound or status.id ~= "mail") then
            listviewSettings[status.field][variant] = listviewSettings[status.field][context.baseKey]
          end
        end
        if not soulbound then
          for _, mail in pairs(module:GetCharacterFlags().mailByProfile) do
            if mail.mailAssignments then mail.mailAssignments[variant] = mail.mailAssignments[context.baseKey] end
            if mail.mailQueues then mail.mailQueues[variant] = mail.mailQueues[context.baseKey] end
          end
        end
        listviewSettings.auctionIneligibleOverrides[variant] = true
      end
    end
  end
  for _, status in ipairs(ITEM_STATUSES) do
    listviewSettings[status.field][key] = nil
    if status.onceField then listviewSettings[status.onceField][key] = nil end
  end
  if variantKey then
    listviewSettings.trashItems[variantKey] = nil
    listviewSettings.trashItemsOnce[variantKey] = nil
  end
  for _, mail in pairs(module:GetCharacterFlags().mailByProfile) do
    if mail.mailAssignments then mail.mailAssignments[key] = nil end
    if mail.mailQueues then mail.mailQueues[key] = nil end
  end
  if selected and selected.onceField and flagMode == "once" then
    local flagKey = selected == ITEM_STATUSES[1] and variantKey or key
    listviewSettings[selected.onceField][flagKey] = statusInfo
  elseif selected == ITEM_STATUSES[1] then
    listviewSettings.trashItems[variantKey] = statusInfo
  elseif selected then
    listviewSettings[selected.field][key] = statusInfo
  end
  refresh()
  return key
end

--- Return the blocked interaction for this flag and the currently open windows.
---@param key string Item status key.
---@param quality number|nil Item quality.
---@return string|nil action Blocked action, or nil if interaction is allowed.
local function blockedItemAction(key, quality)
  if not isModuleEnabled() then return nil end
  local bag = settings()
  local protected = bag.protectedItems[key] ~= nil
    or quality ~= 0 and (bag.bankItems[key] ~= nil or bag.bankItemsOnce[key] ~= nil)
  local auction = quality ~= 0 and (bag.auctionItems[key] ~= nil or bag.auctionItemsOnce[key] ~= nil)
  local mail = quality ~= 0 and bag.mailItems[key] ~= nil
  if merchantOpen and (protected or auction or mail) then
    return "vendoring"
  end
  if auctionOpen and isAuctionBlocked(key, quality, bag) then
    return "auctioning"
  end
  if mailOpen and protected then
    return "mailing"
  end
  if (bankOpen or guildBankOpen) and mail then
    return "banking"
  end
end

--- Remember an item picked up through a list-view row.
---@param row table Item row at the time of pickup.
local function rememberPickedUpItem(row)
  if not isModuleEnabled() then return end
  local cursorType, _, link = GetCursorInfo()
  if cursorType == "item" and link and link == row.hyperlink then
    trackedCursorItem = { key = row.statusKey, quality = row.statusInfo.quality, link = link }
  else
    trackedCursorItem = nil
  end
end

--- Return a tracked cursor item if the newly opened destination conflicts with its flag.
local function returnBlockedCursorItem()
  if not isModuleEnabled() then return end
  if not trackedCursorItem then return end
  local cursorType, _, link = GetCursorInfo()
  if cursorType ~= "item" or link ~= trackedCursorItem.link then
    trackedCursorItem = nil
    return
  end
  local action = blockedItemAction(trackedCursorItem.key, trackedCursorItem.quality)
  if action then
    ClearCursor()
    local remainingType, _, remainingLink = GetCursorInfo()
    if remainingType == "item" and remainingLink == link then
      prn("This item's flag prevents " .. action .. "; please return it to your bags.")
    else
      trackedCursorItem = nil
      prn("This item's flag prevents " .. action .. "; the item was returned to your bags.")
    end
  end
end

--- Update a row's interaction blocker for the currently open windows.
---@param row table Item row.
---@param key string Item status key.
---@param quality number|nil Item quality.
local function updateInteractionBlocker(row, key, quality)
  row.actionBlocker.blockedAction = blockedItemAction(key, quality)
  row.actionBlocker:SetShown(row.actionBlocker.blockedAction ~= nil)
end

--- Format a status icon and label for either context-menu implementation.
---@param status table Item status definition.
---@return string label Icon markup followed by the status name.
local function statusMenuLabel(status)
  local icon = status.atlas and CreateAtlasMarkup(status.atlas, 16, 16)
    or "|T" .. status.icon .. ":16:16|t"
  return icon .. " " .. status.name
end

local recipientPicker, mailAmountPrompt
local mailSelection, pendingMail, mailJob
local mailSendPending = false
local mailHooksInstalled = false
local pendingMailEvents

--- Return the first queued recipient, or the default once the queue is empty.
---@param bag table Profile bag settings.
---@param key string Item status key.
---@return number|nil id Active recipient identifier.
---@return table|nil entry Active one-time queue entry.
local function activeMailRecipient(bag, key)
  local queue = bag.mailQueues[key]
  local entry = queue and queue[1]
  if entry then return entry.recipient, entry end
  return bag.mailAssignments[key], nil
end

--- Check whether a prepared attachment conflicts with the current queue or default.
---@return boolean stale Whether the draft must be changed before sending.
local function hasStaleMailAttachments()
  if not mailSelection then return false end
  for slot = 1, ATTACHMENTS_MAX_SEND do
    if HasSendMailItem(slot) then
      if mailSelection.invalidAttachments and mailSelection.invalidAttachments[slot] then return true end
      local _, itemID, _, count = GetSendMailItem(slot)
      local link = GetSendMailItemLink(slot)
      local expected = mailSelection.attachments[slot]
      if expected and expected.itemID == itemID and expected.link == link then
        local recipient, amount = activeMailRecipient(mailSelection.bag, expected.statusKey)
        if settings() ~= mailSelection.bag or recipient ~= mailSelection.id or amount ~= expected.amount
          or getItemStatus(expected.statusKey) ~= ITEM_STATUSES[5]
          or (expected.amount and count ~= expected.count) then
          return true
        end
      else
        -- A moved or extra matching stack cannot safely be credited to a one-time queue.
        for _, item in pairs(mailSelection.attachments) do
          if item.itemID == itemID and item.link == link then
            local recipient, amount = activeMailRecipient(mailSelection.bag, item.statusKey)
            if item.amount or settings() ~= mailSelection.bag or recipient ~= mailSelection.id
              or amount ~= item.amount or getItemStatus(item.statusKey) ~= ITEM_STATUSES[5] then return true end
          end
        end
      end
    end
  end
  return false
end

--- Update the send button when a flag or recipient changes an already-prepared draft.
refreshMailSendButton = function()
  if SendMailFrame and SendMailFrame:IsShown() and mailSelection then
    if hasStaleMailAttachments() then
      prn("The mail queue changed; remove the affected attachments or prepare the draft again.")
    end
    SendMailFrame_CanSend()
  end
end

--- Collect bag stacks assigned to each mail recipient, regardless of display filters.
---@param bag table Current profile bag settings.
---@return table items Recipient IDs mapped to bag stacks.
local function collectRecipientMailItems(bag)
  local items = {}
  for _, bagID in ipairs(bagIDs()) do
    for slot = 1, C_Container.GetContainerNumSlots(bagID) do
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      if info and info.itemID and info.hyperlink then
        local name, _, quality, level, _, _, _, _, equipLoc, _, sellPrice, classID, subclassID, bindType, _, _, reagent =
          C_Item.GetItemInfo(info.hyperlink)
        name = name or info.itemName
        quality = info.quality or quality
        if name and classID ~= nil and quality and quality ~= 0 then
          local track = getUpgradeTrack(bagID, slot)
          local baseKey = itemStatusKey(name, quality,
            C_Item.GetDetailedItemLevelInfo(info.hyperlink) or level, track, info.hyperlink)
          local _, _, accountBound = getBindInfo(bagID, slot, info.hyperlink)
          local eligible = auctionFlagEligibility(bagID, slot, info, accountBound)
          local key = effectiveStatusKey(baseKey, eligible, bag, info.isBound and not accountBound)
          local id, amount = activeMailRecipient(bag, key)
          if id and bag.mailRecipients[id] and getItemStatus(key) == ITEM_STATUSES[5]
            and not (info.isBound and not accountBound) then
            items[id] = items[id] or {}
            items[id][#items[id] + 1] = {
              bagID = bagID, slot = slot, itemID = info.itemID, link = info.hyperlink,
              name = name, count = info.stackCount or 1, locked = info.isLocked, statusKey = key, amount = amount,
              category = itemCategory({
                itemID = info.itemID, quality = quality, classID = classID, subclassID = subclassID, bindType = bindType,
                equipLoc = equipLoc, sellPrice = sellPrice, isCraftingReagent = reagent,
              }),
            }
          end
        end
      end
    end
  end
  return items
end

--- Select stacks that are currently available to attach.
---@param items table Recipient's bag stacks.
---@return table available Unlocked stacks.
local function unlockedMailItems(items)
  local available, reserved = {}, {}
  for _, item in ipairs(items or {}) do
    if not item.locked then
      local amount = item.amount
      local remaining = amount and amount.remaining - (reserved[item.statusKey] or 0)
      local count = remaining and math.min(item.count, remaining) or item.count
      if count > 0 then
        item.sendCount, item.amount = count, amount
        reserved[item.statusKey] = (reserved[item.statusKey] or 0) + count
        available[#available + 1] = item
      end
    end
  end
  return available
end

local MAIL_CATEGORY_SHORT = {
  equipment = "Equip.", consumables = "Cons.", professionGoods = "Prof. Goods",
  junk = "Junk", quest = "Quest", reagents = "Reag.", special = "Ess.", other = "Other",
}
local MAIL_CATEGORY_TINY = {
  equipment = "Equip", consumables = "Cons", professionGoods = "Prof",
  junk = "Junk", quest = "Quest", reagents = "Reag", special = "Ess", other = "Other",
}

--- Summarize attached stacks within the native 64-character subject limit.
---@param items table Confirmed attachments and their categories.
---@return string subject Mail subject.
local function mailSubject(items)
  if #items == 1 then return items[1].name end
  local counts, total = {}, 0
  for _, item in ipairs(items) do
    counts[item.category] = (counts[item.category] or 0) + item.count
    total = total + item.count
  end
  for style = 1, 3 do
    local parts = {}
    for _, category in ipairs(ITEM_CATEGORIES) do
      if counts[category.id] then
        local label = style == 1 and category.name
          or style == 2 and MAIL_CATEGORY_SHORT[category.id] or MAIL_CATEGORY_TINY[category.id]
        parts[#parts + 1] = style == 3 and (label .. ":" .. counts[category.id])
          or (label .. " (" .. counts[category.id] .. ")")
      end
    end
    local subject = table.concat(parts, style == 3 and " " or ", ")
    if #subject <= 64 then return subject end
  end
  return "Items (" .. total .. ")"
end

--- Capture the compose fields and attachments before asking to replace a draft.
---@return table draft Current draft state.
local function captureMailDraft()
  local draft = {
    name = SendMailNameEditBox:GetText(), subject = SendMailSubjectEditBox:GetText(),
    body = SendMailBodyEditBox:GetText(), money = MoneyInputFrame_GetCopper(SendMailMoney),
    cod = SendMailCODButton:GetChecked(), previousItem = SendMailFrame.previousItem, attachments = {},
  }
  for index = 1, ATTACHMENTS_MAX_SEND do
    if HasSendMailItem(index) then
      local _, itemID, _, count = GetSendMailItem(index)
      draft.attachments[index] = { itemID = itemID, count = count, link = GetSendMailItemLink(index) }
    end
  end
  return draft
end

--- Determine whether a captured draft contains anything the player could lose.
---@param draft table Captured compose state.
---@return boolean occupied Whether the draft contains data.
local function mailDraftOccupied(draft)
  return draft.name ~= "" or draft.subject ~= "" or draft.body ~= "" or draft.money > 0
    or next(draft.attachments) ~= nil
end

--- Compare a draft with the state shown in a replacement confirmation.
---@param original table Confirmed draft state.
---@param current table Current draft state.
---@return boolean matches Whether the draft is unchanged.
local function sameMailDraft(original, current)
  if original.name ~= current.name or original.subject ~= current.subject or original.body ~= current.body
    or original.money ~= current.money or original.cod ~= current.cod then return false end
  for index = 1, ATTACHMENTS_MAX_SEND do
    local a, b = original.attachments[index], current.attachments[index]
    if (a == nil) ~= (b == nil) or (a and (a.itemID ~= b.itemID or a.count ~= b.count or a.link ~= b.link)) then
      return false
    end
  end
  return true
end

--- Stop an attachment operation and restore Blizzard's normal send-button state.
---@param message string|nil Failure explanation.
local function stopMailJob(message)
  local cursorType, _, cursorLink = GetCursorInfo()
  if message and mailJob and mailJob.waiting and mailJob.waiting.split and cursorType == "item"
    and cursorLink == mailJob.waiting.item.link then
    message = message .. " Return the item on your cursor to your bags."
  end
  if message and mailJob and mailJob.selection then mailJob.selection.uncertain = true end
  mailJob = nil
  if SendMailFrame and SendMailFrame:IsShown() then SendMailFrame_CanSend() end
  if message then prn(message) end
  if recipientPicker and recipientPicker:IsShown() and recipientPicker.mailMode then
    if recipientPicker.bag ~= settings() then recipientPicker:Hide() else recipientPicker.refreshRecipients() end
  end
end

--- Find a compatible empty slot for confirming a split stack.
---@param sourceBag number Bag containing the original stack.
---@return number|nil bagID Bag identifier.
---@return number|nil slot Empty slot.
local function findMailSplitSlot(sourceBag)
  return bankDeposit.FindSplitSlot(sourceBag)
end

--- Attach the item on the cursor and wait for Blizzard to confirm its quantity.
---@param job table Active mail preparation.
---@param item table Expected bag item and quantity.
---@return boolean started Whether attachment confirmation is pending.
local function attachMailCursor(job, item)
  if HasSendMailItem(job.index) then
    stopMailJob("The mail attachment slot changed; return the item on your cursor to your bags.")
    return false
  end
  ClickSendMailItemButton(job.index)
  if GetCursorInfo() then
    ClearCursor()
    stopMailJob("Unable to attach " .. (item.name or "the item") .. "; check whether it can be mailed.")
    return false
  end
  job.waiting = { slot = job.index, item = item }
  return true
end

--- Continue clearing or attaching one stack after the client confirms the preceding operation.
---@param job table Active operation.
local function advanceMailJob(job)
  if mailJob ~= job then return end
  if not isModuleEnabled() or settings() ~= job.bag or not SendMailFrame:IsShown()
    or job.bag.mailRecipients[job.id] ~= job.recipient then
    stopMailJob("Mail preparation stopped because the recipient or mail window changed.")
    return
  end
  if job.waiting and job.waiting.split then
    local item = job.waiting.item
    local current = C_Container.GetContainerItemInfo(job.waiting.bagID, job.waiting.slot)
    local recipient, amount = activeMailRecipient(job.bag, item.statusKey)
    if SendMailNameEditBox:GetText() ~= job.recipient.character or GetCursorInfo()
      or recipient ~= job.id or amount ~= item.amount or getItemStatus(item.statusKey) ~= ITEM_STATUSES[5]
      or (current and (current.itemID ~= item.itemID or current.hyperlink ~= item.link)) then
      stopMailJob("The split item, recipient, or mail queue changed; select the recipient again.")
      return
    end
    -- Cursor information has no quantity; verify the staged stack after the asynchronous split settles.
    if current and not current.isLocked and current.stackCount == item.sendCount then
      if isSoulboundBagItem(job.waiting.bagID, job.waiting.slot, current) then
        stopMailJob("The item became soulbound; select the recipient again.")
        return
      end
      C_Container.PickupContainerItem(job.waiting.bagID, job.waiting.slot)
      local cursorType, _, cursorLink = GetCursorInfo()
      if cursorType ~= "item" or cursorLink ~= item.link then
        stopMailJob("Unable to pick up the confirmed split stack for mailing.")
        return
      end
      job.attempts = 0
      if not attachMailCursor(job, item) then return end
      C_Timer.After(0.1, function() advanceMailJob(job) end)
    else
      if job.waiting.elapsed >= 3 then
        stopMailJob("The item split did not finish; select the recipient again.")
        return
      end
      local delay = math.min(job.waiting.delay + 0.1, 3 - job.waiting.elapsed)
      job.waiting.delay = delay
      job.waiting.elapsed = job.waiting.elapsed + delay
      C_Timer.After(delay, function() advanceMailJob(job) end)
    end
    return
  elseif job.waiting then
    local present = HasSendMailItem(job.waiting.slot)
    if (job.phase == "clearing" and not present) or (job.phase == "attaching" and present) then
      if job.phase == "attaching" then
        local _, itemID, _, count = GetSendMailItem(job.waiting.slot)
        if itemID ~= job.waiting.item.itemID or count ~= job.waiting.item.sendCount
          or GetSendMailItemLink(job.waiting.slot) ~= job.waiting.item.link then
          job.selection.invalidAttachments = job.selection.invalidAttachments or {}
          job.selection.invalidAttachments[job.waiting.slot] = true
          stopMailJob("Mail preparation stopped because an attachment changed; remove it before sending.")
          return
        end
        local item = job.waiting.item
        local attached = {
          itemID = item.itemID, link = item.link, name = item.name, count = item.sendCount,
          category = item.category, statusKey = item.statusKey, amount = item.amount,
        }
        job.attached[#job.attached + 1] = attached
        job.selection.attachments[job.waiting.slot] = attached
      end
      job.waiting = nil
      job.attempts = 0
      job.index = job.index + 1
    else
      job.attempts = job.attempts + 1
      if job.attempts >= 200 then
        if job.phase == "attaching" then
          job.selection.invalidAttachments = job.selection.invalidAttachments or {}
          job.selection.invalidAttachments[job.waiting.slot] = true
        end
        stopMailJob("Mail preparation timed out; check the attachments and any confirmation dialogs.")
        return
      end
      C_Timer.After(0.1, function() advanceMailJob(job) end)
      return
    end
  end
  if job.phase == "clearing" then
    local current = captureMailDraft()
    local allRemoved = not next(current.attachments)
    for index = 1, job.index - 1 do
      if job.draft.attachments[index] then
        if current.attachments[index] then
          stopMailJob("The mail attachments changed; select the recipient again.")
          return
        end
        current.attachments[index] = job.draft.attachments[index]
      end
    end
    -- Blizzard updates its automatic subject and COD mode as attachments are removed.
    if job.draft.subject == job.draft.previousItem and current.subject == current.previousItem then
      current.subject = job.draft.subject
    end
    if job.index > 1 and allRemoved then current.cod = job.draft.cod end
    if not sameMailDraft(job.draft, current) then
      stopMailJob("The mail draft changed; select the recipient again.")
      return
    end
    while job.index <= ATTACHMENTS_MAX_SEND and not job.draft.attachments[job.index] do
      job.index = job.index + 1
    end
    if job.index <= ATTACHMENTS_MAX_SEND then
      ClickSendMailItemButton(job.index, true)
      job.waiting = { slot = job.index }
    else
      SendMailFrame_Reset()
      job.phase, job.index = "attaching", 1
      job.items = unlockedMailItems(collectRecipientMailItems(job.bag)[job.id])
      SendMailNameEditBox:SetText(job.recipient.character)
    end
  end
  if job.phase == "attaching" and not job.waiting then
    if SendMailNameEditBox:GetText() ~= job.recipient.character then
      stopMailJob("The mail recipient changed; attachment preparation stopped.")
      return
    end
    local item = job.items[job.index]
    if not item or job.index > ATTACHMENTS_MAX_SEND then
      if #job.attached > 0 then
        local subject = SendMailSubjectEditBox:GetText()
        if subject == "" or subject == SendMailFrame.previousItem then
          SendMailSubjectEditBox:SetText(mailSubject(job.attached))
        else
          prn("The mail subject was changed, so it was left unchanged.")
        end
      else
        prn("No available items are marked for this recipient.")
      end
      stopMailJob()
      return
    end
    local current = C_Container.GetContainerItemInfo(item.bagID, item.slot)
    local recipient, amount = activeMailRecipient(job.bag, item.statusKey)
    if not current or current.isLocked or current.itemID ~= item.itemID or current.hyperlink ~= item.link
      or (current.stackCount or 1) ~= item.count or recipient ~= job.id or amount ~= item.amount
      or getItemStatus(item.statusKey) ~= ITEM_STATUSES[5] or GetCursorInfo()
      or isSoulboundBagItem(item.bagID, item.slot, current) then
      stopMailJob("A bag item or the cursor changed; select the recipient again.")
      return
    end
    if item.sendCount < item.count then
      local splitBag, splitSlot = findMailSplitSlot(item.bagID)
      if not splitBag then
        stopMailJob("Make room in a compatible bag before preparing a partial stack for mail.")
        return
      end
      C_Container.SplitContainerItem(item.bagID, item.slot, item.sendCount)
      local cursorType, _, cursorLink = GetCursorInfo()
      if cursorType ~= "item" or cursorLink ~= item.link then
        stopMailJob("Unable to split " .. (item.name or "the item") .. " for mailing.")
        return
      end
      C_Container.PickupContainerItem(splitBag, splitSlot)
      if GetCursorInfo() then
        stopMailJob("Unable to place the split stack in a bag; return the item on your cursor to your bags.")
        return
      end
      job.waiting = { split = true, item = item, bagID = splitBag, slot = splitSlot, delay = 0.1, elapsed = 0.1 }
    else
      C_Container.PickupContainerItem(item.bagID, item.slot)
      local cursorType, _, cursorLink = GetCursorInfo()
      if cursorType ~= "item" or cursorLink ~= item.link then
        stopMailJob("Unable to pick up " .. (item.name or "the item") .. " for mailing.")
        return
      end
      if not attachMailCursor(job, item) then return end
    end
  end
  C_Timer.After(0.1, function() advanceMailJob(job) end)
end

--- Start preparing a recipient's mail after any replacement has been confirmed.
---@param bag table Current profile bag settings.
---@param id number Recipient identifier.
---@param recipient table Recipient data.
---@param draft table Confirmed current draft.
local function startRecipientMail(bag, id, recipient, draft)
  if mailJob then prn("Wait for the current mail preparation to finish."); return end
  if mailSendPending then prn("Wait for the current mail to finish sending."); return end
  if not SendMailFrame:IsShown() or bag ~= settings() or bag.mailRecipients[id] ~= recipient then
    prn("The mail window or recipient changed; select the recipient again.")
    return
  end
  if GetCursorInfo() then prn("Put down the item on your cursor before preparing mail."); return end
  if not sameMailDraft(draft, captureMailDraft()) then
    prn("The mail draft changed; select the recipient again.")
    return
  end
  local items = unlockedMailItems(collectRecipientMailItems(bag)[id])
  if #items == 0 then prn("No unlocked items are available for this recipient."); return end
  mailSelection = { bag = bag, id = id, recipient = recipient, attachments = {} }
  mailJob = {
    bag = bag, id = id, recipient = recipient, draft = draft, items = items, attached = {},
    selection = mailSelection,
    phase = mailDraftOccupied(draft) and "clearing" or "attaching", index = 1, attempts = 0,
  }
  if mailJob.phase == "attaching" then SendMailNameEditBox:SetText(recipient.character) end
  SendMailMailButton:Disable()
  advanceMailJob(mailJob)
end

--- Remove a recipient and unassign its items without clearing their Mail flags.
---@param bag table Profile bag settings.
---@param id number Recipient identifier.
local function deleteMailRecipient(bag, id)
  bag.mailRecipients[id] = nil
  local name = db:GetCurrentProfile()
  for _, character in pairs(db.sv and db.sv.char or {}) do
    local flags = rawget(character, "listviewBag")
    local profiles = type(flags) == "table" and rawget(flags, "mailByProfile")
    local mail = type(profiles) == "table" and profiles[name]
    if mail then
      for key, recipientID in pairs(mail.mailAssignments or {}) do
        if recipientID == id then mail.mailAssignments[key] = nil end
      end
      for key, queue in pairs(mail.mailQueues or {}) do
        for index = #queue, 1, -1 do
          if queue[index].recipient == id then table.remove(queue, index) end
        end
        if #queue == 0 then mail.mailQueues[key] = nil end
      end
    end
  end
  refreshMailSendButton()
end

--- Apply a recipient and optional one-time quantity after validating the open selection.
---@param picker table Visible recipient picker or quantity prompt.
---@param choice table Recipient and original flag state.
---@param amount number|nil One-time quantity, or nil to remember all.
local function applyMailChoice(picker, choice, amount)
  local bag, key = choice.bag, choice.key
  local status = getItemStatus(key, choice.statusInfo.quality)
  if not isModuleEnabled() or not picker:IsShown() or picker.bag ~= bag or bag ~= settings()
    or bag.mailRecipients[choice.id] ~= choice.recipient or status ~= choice.previousStatus
    or (status and bag[status.field][key] ~= choice.previousValue)
    or bag.mailAssignments[key] ~= choice.previousRecipient
    or (bag.mailQueues[key] and bag.mailQueues[key][1]) ~= choice.previousHead then
    prn("The item, recipient, or profile changed; select the recipient again.")
    if mailAmountPrompt then mailAmountPrompt:Hide() end
    return
  end
  if not validateStatusContext(choice.context, ITEM_STATUSES[5]) then return end
  if choice.context and effectiveStatusKey(choice.context.baseKey, choice.context.eligible, bag,
    choice.context.soulbound) ~= key then
    prn("The item's flag changed; select the recipient again.")
    return
  end
  if status == ITEM_STATUSES[5] and choice.context and choice.context.eligible == false
    and key == choice.context.baseKey then
    local variant = ineligibleStatusKey(key, choice.context.soulbound)
    -- Move finite queues instead of duplicating them when a shared Mail flag is separated.
    bag.auctionIneligibleOverrides[variant] = true
    bag.mailItems[variant] = bag.mailItems[key]
    for _, mail in pairs(module:GetCharacterFlags().mailByProfile) do
      if mail.mailAssignments then mail.mailAssignments[variant] = mail.mailAssignments[key] end
      if mail.mailQueues then mail.mailQueues[variant], mail.mailQueues[key] = mail.mailQueues[key], nil end
    end
    key = variant
  elseif status ~= ITEM_STATUSES[5] then
    key = setItemStatus(key, choice.statusInfo, ITEM_STATUSES[5], choice.context)
    if not key then return end
  end
  if amount then
    bag.mailQueues[key] = bag.mailQueues[key] or {}
    table.insert(bag.mailQueues[key], 1, { recipient = choice.id, remaining = amount })
  else
    bag.mailAssignments[key] = choice.id
  end
  refreshMailSendButton()
  renderRows()
  picker:Hide()
end

--- Replace the recipient picker with a quantity prompt at the same anchor.
---@param picker table Recipient picker.
---@param choice table Recipient and original flag state.
local function openMailAmountPrompt(picker, choice)
  local quantity = 0
  for _, group in ipairs(collectGroups(true)) do
    if group.hyperlink == choice.statusInfo.link and not group.soulbound then
      quantity = quantity + group.count
    end
  end
  if quantity == 0 then
    prn("This item is no longer available for mailing in your bags; select the item again.")
    return
  end
  if not mailAmountPrompt then
    local prompt = CreateFrame("Frame", "SlackHacksMailAmountPrompt", frame, "SimplePanelTemplate")
    prompt:SetSize(350, 300)
    prompt:SetFrameStrata("DIALOG")
    prompt:SetToplevel(true)
    prompt:SetClampedToScreen(true)
    prompt.Inset:Hide()
    prompt.Bg:SetHorizTile(false)
    prompt.Bg:SetVertTile(false)
    prompt.Bg:SetTexture("Interface\\MailFrame\\UI-MailFrameBG")
    -- The inbox artwork is 512 square; crop its occupied upper-left area to fit this smaller panel.
    prompt.Bg:SetTexCoord(0, 320 / 512, 0, 224 / 512)
    prompt.Bg:SetVertexColor(1, 1, 1, 1)
    prompt.Bg:ClearAllPoints()
    prompt.Bg:SetPoint("TOPLEFT", 0, -6)
    prompt.Bg:SetPoint("BOTTOMRIGHT", -4, 3)
    local headline = prompt:CreateTexture(nil, "BACKGROUND")
    headline:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    headline:SetBlendMode("ADD")
    headline:SetVertexColor(0.1, 0.1, 0.1, 1)
    headline:SetHeight(26)
    headline:SetPoint("TOPLEFT", 40, -21)
    headline:SetPoint("TOPRIGHT", -40, -21)
    local title = prompt:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -21)
    title:SetPoint("TOPRIGHT", -14, -21)
    title:SetHeight(26)
    title:SetJustifyH("CENTER")
    title:SetText("Queue Mail Item")
    local sendTo = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    sendTo:SetPoint("TOP", 0, -100)
    sendTo:SetJustifyH("CENTER")
    sendTo:SetTextColor(0.65, 0.65, 0.65)
    sendTo:SetText("Send to:")
    prompt.recipient = prompt:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    prompt.recipient:SetPoint("TOP", 0, -116)
    prompt.recipient:SetWidth(318)
    prompt.recipient:SetHeight(28)
    prompt.recipient:SetJustifyH("CENTER")
    prompt.character = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    prompt.character:SetPoint("TOP", prompt.recipient, "BOTTOM", 0, -4)
    prompt.character:SetJustifyH("CENTER")
    prompt.character:SetTextColor(0.65, 0.65, 0.65)
    prompt.item = CreateFrame("Button", nil, prompt)
    prompt.item:SetSize(318, 32)
    prompt.item:SetPoint("TOP", 0, -56)
    prompt.item.text = prompt.item:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    prompt.item.text:SetAllPoints()
    prompt.item.text:SetJustifyH("CENTER")
    --- Show the selected item's tooltip before its quantity is queued.
    ---@param self table Item preview button.
    prompt.item:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(prompt.choice.statusInfo.link)
      GameTooltip:Show()
    end)
    prompt.item:SetScript("OnLeave", GameTooltip_Hide)
    local quantityLabel = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    quantityLabel:SetPoint("TOPLEFT", 70, -178)
    quantityLabel:SetText("Quantity:")
    local queueLabel = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    queueLabel:SetPoint("TOP", 0, -216)
    queueLabel:SetWidth(318)
    queueLabel:SetText("Added to the front of this item's mail queue.")
    prompt.amount = CreateFrame("EditBox", nil, prompt, "InputBoxTemplate")
    prompt.amount:SetSize(100, 20)
    prompt.amount:SetPoint("LEFT", quantityLabel, "RIGHT", 12, 0)
    prompt.amount:SetAutoFocus(false)
    prompt.amount:SetNumeric(true)
    local once = CreateFrame("Button", nil, prompt, "SharedButtonSmallTemplate")
    once:SetSize(120, 22)
    once:SetPoint("BOTTOM", 0, 16)
    once:SetText("Enqueue")
    --- Validate and save the requested one-time quantity.
    local function enqueue()
      local text = prompt.amount:GetText()
      local value = text:match("^%d+$") and tonumber(text)
      if not value or value < 1 or value > 9007199254740991 then
        prn("Enter a positive whole number for the mail amount.")
        prompt.amount:SetFocus()
        return
      end
      applyMailChoice(prompt, prompt.choice, value)
    end
    once:SetScript("OnClick", enqueue)
    prompt.amount:SetScript("OnEnterPressed", enqueue)
    --- Release keyboard focus when the prompt is closed or replaced.
    prompt:SetScript("OnHide", function() prompt.amount:ClearFocus() end)
    CreateFrame("Button", nil, prompt, "UIPanelCloseButtonDefaultAnchors")
    mailAmountPrompt = prompt
  end
  mailAmountPrompt:Hide()
  mailAmountPrompt:SetParent(picker:GetParent())
  mailAmountPrompt.bag = choice.bag
  mailAmountPrompt.choice = choice
  mailAmountPrompt:ClearAllPoints()
  mailAmountPrompt:SetPoint(picker:GetPoint(1))
  mailAmountPrompt.recipient:SetText("|T" .. (choice.recipient.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    .. ":24:24|t " .. choice.recipient.nickname)
  mailAmountPrompt.character:SetText(choice.recipient.character)
  local itemIcon = choice.statusInfo.icon
    or select(10, C_Item.GetItemInfo(choice.statusInfo.link)) or "Interface\\Icons\\INV_Misc_QuestionMark"
  mailAmountPrompt.item.text:SetText("|T" .. itemIcon .. ":24:24|t " .. choice.statusInfo.link)
  mailAmountPrompt.amount:SetText(tostring(quantity))
  picker:Hide()
  mailAmountPrompt:Show()
  mailAmountPrompt.amount:SetFocus()
  mailAmountPrompt.amount:HighlightText()
end

--- Ask how many stackable items to bank or auction once.
---@param anchor table Flag button.
---@param key string Item status key.
---@param info table Item metadata.
---@param status table Bank or Auction flag.
---@param context table|nil Captured item locations.
function bankDeposit.OpenAmountPrompt(anchor, key, info, status, context)
  if not validateStatusContext(context, status) then return end
  local bag, quantity = settings(), 0
  for _, group in ipairs(collectGroups(true)) do
    if group.statusKey == key and group.hyperlink == info.link
      and (status.id ~= "auction" or group.auctionEligible == true) then
      quantity = quantity + group.count
    end
  end
  if quantity < 1 then prn("The item is no longer available; select it again."); return end
  if not bankDeposit.amountPrompt then
    local prompt = CreateFrame("Frame", "SlackHacksFlagAmountPrompt", frame, "SimplePanelTemplate")
    prompt:SetSize(350, 220)
    prompt:SetFrameStrata("DIALOG")
    prompt:SetToplevel(true)
    prompt:SetClampedToScreen(true)
    prompt.Inset:Hide()
    prompt.Bg:ClearAllPoints()
    prompt.Bg:SetPoint("TOPLEFT", 0, -6)
    prompt.Bg:SetPoint("BOTTOMRIGHT", -4, 3)
    local headline = prompt:CreateTexture(nil, "BACKGROUND")
    headline:SetTexture("Interface\\QuestFrame\\UI-QuestLogTitleHighlight")
    headline:SetBlendMode("ADD")
    headline:SetVertexColor(0.1, 0.1, 0.1, 1)
    headline:SetHeight(26)
    headline:SetPoint("TOPLEFT", 40, -21)
    headline:SetPoint("TOPRIGHT", -40, -21)
    prompt.title = prompt:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    prompt.title:SetPoint("TOPLEFT", 12, -21)
    prompt.title:SetPoint("TOPRIGHT", -14, -21)
    prompt.title:SetHeight(26)
    prompt.title:SetJustifyH("CENTER")
    prompt.item = CreateFrame("Button", nil, prompt)
    prompt.item:SetSize(318, 32)
    prompt.item:SetPoint("TOP", 0, -62)
    prompt.item.text = prompt.item:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    prompt.item.text:SetAllPoints()
    prompt.item.text:SetJustifyH("CENTER")
    --- Show the item tooltip while choosing its quantity.
    prompt.item:SetScript("OnEnter", function()
      GameTooltip:SetOwner(prompt.item, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(prompt.choice.info.link)
      GameTooltip:Show()
    end)
    prompt.item:SetScript("OnLeave", GameTooltip_Hide)
    local label = prompt:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", 70, -120)
    label:SetText("Quantity:")
    prompt.amount = CreateFrame("EditBox", nil, prompt, "InputBoxTemplate")
    prompt.amount:SetSize(100, 20)
    prompt.amount:SetPoint("LEFT", label, "RIGHT", 12, 0)
    prompt.amount:SetAutoFocus(false)
    prompt.amount:SetNumeric(true)
    local accept = CreateFrame("Button", nil, prompt, "SharedButtonSmallTemplate")
    accept:SetSize(120, 22)
    accept:SetPoint("BOTTOM", 0, 16)
    accept:SetText(ACCEPT)
    --- Validate the amount and the original selection before changing the flag.
    local function apply()
      local choice = prompt.choice
      local text = prompt.amount:GetText()
      local amount = text:match("^%d+$") and tonumber(text)
      if not amount or amount < 1 or amount > 9007199254740991 then
        prn("Enter a positive whole number for the quantity.")
        prompt.amount:SetFocus()
        return
      end
      if not isModuleEnabled() or settings() ~= choice.bag then
        prn("The item or profile changed; select it again.")
        prompt:Hide()
        return
      end
      for _, entry in ipairs(ITEM_STATUSES) do
        if choice.bag[entry.field][choice.key] ~= choice.flags[entry.field]
          or entry.onceField and choice.bag[entry.onceField][choice.key] ~= choice.flags[entry.onceField] then
          prn("The item's flag changed; select it again.")
          prompt:Hide()
          return
        end
      end
      if choice.bag.trashItems[choice.variant] ~= choice.trash
        or choice.bag.trashItemsOnce[choice.variant] ~= choice.trashOnce
        or choice.bag.mailAssignments[choice.key] ~= choice.mailRecipient
        or choice.bag.mailQueues[choice.key] ~= choice.mailQueue then
        prn("The item's flag changed; select it again.")
        prompt:Hide()
        return
      end
      local saved = {}
      for field, value in pairs(choice.info) do saved[field] = value end
      saved.remaining, saved.uncertain = amount, nil
      if setItemStatus(choice.key, saved, choice.status, choice.context, "once") then prompt:Hide() end
    end
    accept:SetScript("OnClick", apply)
    prompt.amount:SetScript("OnEnterPressed", apply)
    --- Release keyboard focus when the quantity prompt closes.
    prompt:SetScript("OnHide", function() prompt.amount:ClearFocus() end)
    CreateFrame("Button", nil, prompt, "UIPanelCloseButtonDefaultAnchors")
    bankDeposit.amountPrompt = prompt
  end
  local prompt = bankDeposit.amountPrompt
  prompt:Hide()
  local flags = {}
  for _, entry in ipairs(ITEM_STATUSES) do
    flags[entry.field] = bag[entry.field][key]
    if entry.onceField then flags[entry.onceField] = bag[entry.onceField][key] end
  end
  local variant = junk.variantKey(info.link, info.quality, info.itemLevel, info.upgradeTrack)
  prompt.choice = { bag = bag, key = key, info = info, status = status, context = context, flags = flags,
    variant = variant, trash = variant and bag.trashItems[variant],
    trashOnce = variant and bag.trashItemsOnce[variant], mailRecipient = bag.mailAssignments[key],
    mailQueue = bag.mailQueues[key] }
  prompt.title:SetText(status.name .. " Once Quantity")
  local icon = info.icon or select(10, C_Item.GetItemInfo(info.link)) or "Interface\\Icons\\INV_Misc_QuestionMark"
  prompt.item.text:SetText("|T" .. icon .. ":24:24|t " .. info.link)
  prompt.amount:SetText(tostring(quantity))
  prompt:ClearAllPoints()
  prompt:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0)
  prompt:Show()
  prompt.amount:SetFocus()
  prompt.amount:HighlightText()
end

--- Open the recipient picker without changing the item's existing flag.
---@param anchor table Flag button.
---@param key string Item status key.
---@param statusInfo table Item metadata.
---@param mailMode boolean|nil Whether the picker is opened from the Send Mail tab.
---@param context table|nil Captured row and bag slots.
---@param flagMode string|nil "once" for a queued quantity or "always" for a default recipient.
local function openMailRecipientPicker(anchor, key, statusInfo, mailMode, context, flagMode)
  if mailMode and not next(collectRecipientMailItems(settings())) then return end
  if not recipientPicker then
    local forever = isForever()
    -- Retail's base template has no background behind the inset and exposes the world around its edges.
    local picker = CreateFrame("Frame", "SlackHacksMailRecipientPicker", frame,
      forever and "DefaultPanelBaseTemplate" or "DefaultPanelTemplate")
    picker:Hide()
    -- Forever's outfit-card artwork extends to 194 pixels despite the 169-pixel row template.
    picker:SetSize(forever and 245 or 220, forever and 459 or 451)
    picker:SetFrameStrata("DIALOG")
    picker:SetClampedToScreen(true)
    picker.TitleContainer.TitleText:SetText("Mail Recipients")
    local inset = CreateFrame("Frame", nil, picker, "InsetFrameTemplate")
    inset:SetPoint("TOPLEFT", 6, -21)
    inset:SetPoint("BOTTOMRIGHT", -6, 4)
    if forever then
      -- Match Forever's CharacterFrameRightPaneHost; Retail uses the inset itself.
      inset.Bg:SetHorizTile(false)
      inset.Bg:SetVertTile(false)
      inset.Bg:SetAtlas("UI-Character-Info-Stat-BG")
      local border = inset:CreateTexture(nil, "BORDER")
      border:SetAtlas("common-insideframe", true)
      border:SetPoint("TOPLEFT", inset, "TOPLEFT", 1, 1)
      border:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -4, 2)
    else
      -- Keep the tiled marble inside the Retail inset's nine-slice border.
      inset.Bg:ClearAllPoints()
      inset.Bg:SetPoint("TOPLEFT", inset, "TOPLEFT", 3, -3)
      inset.Bg:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -3, 3)
    end
    CreateFrame("Button", nil, picker, "UIPanelCloseButtonDefaultAnchors")

    local scrollBox = CreateFrame("Frame", nil, picker, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", forever and 11 or 12, -29)
    scrollBox:SetPoint("BOTTOMRIGHT", forever and -26 or -36, forever and 64 or 56)
    local scrollBar = CreateFrame("EventFrame", nil, picker, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", forever and -5 or 8, forever and -12 or 0)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", forever and 0 or 8, forever and 0 or 30)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(44)
    view:SetPadding(0, 0, 3, 0, 2)

    local newRecipient
    --- Refresh the list from the profile that opened the picker.
    local function refreshRecipients()
      local elements = {}
      local available = picker.mailMode and collectRecipientMailItems(picker.bag) or nil
      for id, recipient in pairs(picker.bag.mailRecipients) do
        elements[#elements + 1] = { id = id, recipient = recipient, enabled = not available or available[id] ~= nil }
      end
      table.sort(elements, function(a, b)
        return a.recipient.nickname:lower() < b.recipient.nickname:lower()
      end)
      if not forever then
        for index, element in ipairs(elements) do element.index = index end
        newRecipient.BgTop:SetShown(#elements == 0)
        if #elements == 0 then newRecipient.BgMiddle:SetPoint("TOP", newRecipient.BgTop, "BOTTOM")
        else newRecipient.BgMiddle:SetPoint("TOP") end
      end
      scrollBox:SetDataProvider(CreateDataProvider(elements), ScrollBoxConstants.RetainScrollPosition)
    end

    --- Create the mail autocomplete field inside the icon picker.
    ---@param region table Space reserved by the reusable popup.
    ---@return table controls Recipient controls.
    local function createRecipientControls(region)
      local label = region:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      label:SetPoint("TOPLEFT", 0, -5)
      label:SetText("Send to Character Name:")
      local box = CreateFrame("EditBox", nil, region, "InputBoxTemplate,AutoCompleteEditBoxTemplate")
      box:SetSize(250, 20)
      box:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 8, -5)
      box:SetAutoFocus(false)
      box:SetMaxLetters(77)
      AutoCompleteEditBox_SetAutoCompleteSource(box, C_AutoComplete.GetAutoCompleteResults,
        AUTOCOMPLETE_LIST.MAIL.include, AUTOCOMPLETE_LIST.MAIL.exclude)
      box.addHighlightedText = true
      box.autoCompleteContext = "mail"
      box:SetScript("OnTextChanged", function(self, userInput) AutoCompleteEditBox_OnTextChanged(self, userInput) end)
      box:SetScript("OnTabPressed", function(self)
        if not AutoCompleteEditBox_OnTabPressed(self) then self:ClearFocus() end
      end)
      box:SetScript("OnEnterPressed", function(self)
        if not AutoCompleteEditBox_OnEnterPressed(self) then self:ClearFocus() end
      end)
      box:SetScript("OnEscapePressed", function(self)
        if not AutoCompleteEditBox_OnEscapePressed(self) then self:ClearFocus() end
      end)
      box:SetScript("OnEditFocusLost", function(self)
        AutoCompleteEditBox_OnEditFocusLost(self)
        EditBox_ClearHighlight(self)
      end)
      return { name = box }
    end

    picker.popup = CreateIconNamePopupFrame(picker, {
      nameLabel = "Nickname:",
      createExtraControls = createRecipientControls,
      onConfirm = function(nickname, icon, controls)
        if picker.bag ~= settings() then picker:Hide(); return false end
        local character = controls.name:GetText():match("^%s*(.-)%s*$")
        if character == "" then
          prn("Enter a character name for the mail recipient.")
          controls.name:SetFocus()
          return false
        end
        local editing = picker.editingRecipient
        if editing then
          if picker.bag.mailRecipients[editing.id] ~= editing.recipient then
            prn("The mail recipient no longer exists; please reopen the recipient list.")
            return false
          end
          editing.recipient.nickname = nickname
          editing.recipient.character = character
          editing.recipient.icon = icon
          picker.editingRecipient = nil
          renderRows()
        else
          local id = 1
          while picker.bag.mailRecipients[id] do id = id + 1 end
          picker.bag.mailRecipients[id] = { nickname = nickname, character = character, icon = icon }
        end
        controls.name:SetText("")
        refreshRecipients()
        return true
      end,
    })
    picker:SetScript("OnHide", function(self)
      self.popup:Hide()
      if mailAmountPrompt then mailAmountPrompt:Hide() end
      self.editingRecipient = nil
      if self.mailMode then
        if mailJob then stopMailJob("Mail preparation stopped because the recipient window was closed.") end
      end
    end)

    if forever then
      newRecipient = CreateFrame("Button", nil, picker, "PaperDollTertiaryButtonTemplate")
      newRecipient:SetSize(180, 34)
      -- The native template's label has no parentKey or ButtonText, so update its font string directly.
      local label
      for _, region in ipairs({ newRecipient:GetRegions() }) do
        if region:GetObjectType() == "FontString" then label = region; break end
      end
      assert(label, "PaperDollTertiaryButtonTemplate is missing its label")
      label:ClearAllPoints()
      label:SetPoint("LEFT", 35, 0)
      label:SetPoint("RIGHT", -6, 0)
      label:SetJustifyH("LEFT")
      label:SetWordWrap(false)
      label:SetText("New Mail Recipient")
      local plus = newRecipient:CreateTexture(nil, "ARTWORK")
      plus:SetAtlas("UI-Character-Info-Icon-Add", true)
      plus:SetPoint("LEFT", 13, 0)
      local divider = picker:CreateTexture(nil, "BORDER")
      divider:SetAtlas("UI-Character-Info-ScrollLine", true)
      divider:SetPoint("TOP", scrollBox, "BOTTOM")
    else
      -- Retail renders its new-set control as a gear-set row; keep it outside our scrolling list.
      newRecipient = CreateFrame("Button", nil, picker, "GearSetButtonTemplate")
      newRecipient:SetSize(191, 44)
      -- The native row background has fixed-width textures that do not resize with the button.
      newRecipient.BgTop:SetWidth(191)
      newRecipient.BgMiddle:SetWidth(190)
      newRecipient.BgBottom:SetWidth(191)
      newRecipient.text:ClearAllPoints()
      newRecipient.text:SetPoint("LEFT", newRecipient, "LEFT", 44, 0)
      newRecipient.text:SetPoint("RIGHT", newRecipient, "RIGHT", -5, 0)
      newRecipient.text:SetWordWrap(false)
      newRecipient.text:SetText("New Mail Recipient")
      newRecipient.text:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
      newRecipient.icon:SetTexture("Interface\\PaperDollInfoFrame\\Character-Plus")
      newRecipient.icon:SetSize(30, 30)
      newRecipient.icon:ClearAllPoints()
      newRecipient.icon:SetPoint("LEFT", 7, 0)
      newRecipient.Check:Hide()
      newRecipient.SpecRing:Hide()
      newRecipient.SpecIcon:Hide()
      newRecipient.SelectedBar:Hide()
      newRecipient.HighlightBar:Hide()
      newRecipient.Stripe:Hide()
      newRecipient.BgBottom:Show()
      newRecipient.BgMiddle:SetPoint("BOTTOM", newRecipient.BgBottom, "TOP")
      newRecipient.DeleteButton:Hide()
      newRecipient.EditButton:Hide()
      newRecipient:SetScript("OnDoubleClick", nil)
      newRecipient:SetScript("OnDragStart", nil)
      newRecipient:SetScript("OnEnter", function(self) self.HighlightBar:Show() end)
      newRecipient:SetScript("OnLeave", function(self) self.HighlightBar:Hide() end)
    end
    if forever then newRecipient:SetPoint("BOTTOM", picker, "BOTTOM", 0, 12)
    else
      newRecipient:ClearAllPoints()
      newRecipient:SetPoint("TOPLEFT", scrollBox, "BOTTOMLEFT", 3, 0)
    end
    newRecipient:SetScript("OnClick", function()
      if picker.bag ~= settings() then picker:Hide(); return end
      picker.editingRecipient = nil
      picker.popup.extraControls.name:SetText("")
      picker.popup:Open()
    end)

    StaticPopupDialogs.SLACKHACKS_DELETE_MAIL_RECIPIENT = {
      text = "Delete mail recipient %s?",
      button1 = DELETE,
      button2 = CANCEL,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      OnAccept = function(_, data)
        if data.bag ~= settings() or data.bag.mailRecipients[data.id] ~= data.recipient then return end
        if picker.bag == data.bag and picker.editingRecipient
          and picker.editingRecipient.recipient == data.recipient then
          picker.popup:Hide()
          picker.editingRecipient = nil
        end
        deleteMailRecipient(data.bag, data.id)
        if picker:IsShown() and picker.bag == data.bag then refreshRecipients() end
        renderRows()
      end,
    }

    StaticPopupDialogs.SLACKHACKS_REPLACE_MAIL_DRAFT = {
      text = "Replace the current mail draft? Attached items will be returned to your bags.",
      button1 = ACCEPT,
      button2 = CANCEL,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      OnAccept = function(_, data)
        if not picker:IsShown() or not picker.mailMode or picker.bag ~= data.bag then
          prn("The mail recipient window changed; select the recipient again.")
          return
        end
        startRecipientMail(data.bag, data.id, data.recipient, data.draft)
      end,
    }

    view:SetElementInitializer("GearSetButtonTemplate", function(row, element)
      row:SetEnabled(element.enabled)
      row:SetAlpha(element.enabled and 1 or 0.45)
      if not forever then
        row.BgTop:SetShown(element.index == 1)
        if element.index == 1 then row.BgMiddle:SetPoint("TOP", row.BgTop, "BOTTOM")
        else row.BgMiddle:SetPoint("TOP") end
        row.BgBottom:Hide()
        row.BgMiddle:SetPoint("BOTTOM")
        if element.index % 2 == 0 then
          -- Match the equipment manager's locally scoped stripe color.
          row.Stripe:SetColorTexture(0.9, 0.9, 1)
          row.Stripe:SetAlpha(0.1)
          row.Stripe:Show()
        else
          row.Stripe:Hide()
        end
      end
      row.text:ClearAllPoints()
      row.text:SetPoint("TOPLEFT", row, "TOPLEFT", forever and 55 or 44, -7)
      row.text:SetPoint("TOPRIGHT", row, "TOPRIGHT", forever and -55 or -36, -7)
      row.text:SetHeight(14)
      row.text:SetWordWrap(false)
      row.text:SetText(element.recipient.nickname)
      if not row.characterText then
        row.characterText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.characterText:SetPoint("TOPLEFT", row.text, "BOTTOMLEFT", 0, -1)
        row.characterText:SetPoint("TOPRIGHT", row.text, "BOTTOMRIGHT", 0, -1)
        row.characterText:SetHeight(12)
        row.characterText:SetJustifyH("LEFT")
        row.characterText:SetWordWrap(false)
        row.characterText:SetTextColor(1, 1, 1)
      end
      row.characterText:SetText(element.recipient.character)
      row.icon:SetTexture(element.recipient.icon)
      row.SpecRing:Hide()
      row.SpecIcon:Hide()
      row.SelectedBar:Hide()
      row.HighlightBar:Hide()
      row.DeleteButton:ClearAllPoints()
      row.DeleteButton:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", forever and -21 or -2, 2)
      row.DeleteButton:Show()
      row.EditButton:ClearAllPoints()
      row.EditButton:SetPoint("RIGHT", row.DeleteButton, "LEFT", -1, 0)
      row.EditButton:Show()
      row.EditButton:SetScript("OnMouseDown", nil)
      row.EditButton:SetScript("OnEnter", function(self)
        self.texture:SetAlpha(1)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Edit mail recipient")
      end)
      row.EditButton:SetScript("OnClick", function()
        if picker.bag ~= settings() then picker:Hide(); return end
        if picker.bag.mailRecipients[element.id] ~= element.recipient then
          prn("The mail recipient no longer exists; please reopen the recipient list.")
          refreshRecipients()
          return
        end
        picker.editingRecipient = element
        picker.popup:Open(element.recipient.nickname, element.recipient.icon)
        picker.popup.extraControls.name:SetText(element.recipient.character)
      end)
      -- The native template operates on equipment sets, so replace every equipment action.
      row:SetScript("OnDoubleClick", nil)
      row:SetScript("OnDragStart", nil)
      row:SetScript("OnEnter", function(self) self.HighlightBar:Show() end)
      row:SetScript("OnLeave", function(self) self.HighlightBar:Hide(); GameTooltip:Hide() end)
      row:SetScript("OnClick", function()
        if picker.bag ~= settings() then picker:Hide(); return end
        if picker.mailMode then
          if not element.enabled then return end
          if picker.bag.mailRecipients[element.id] ~= element.recipient then
            prn("The mail recipient no longer exists; please reopen the recipient list.")
            refreshRecipients()
            return
          end
          if mailJob then prn("Wait for the current mail preparation to finish."); return end
          local draft = captureMailDraft()
          if mailDraftOccupied(draft) then
            local dialog = StaticPopup_Show("SLACKHACKS_REPLACE_MAIL_DRAFT", nil, nil,
              { bag = picker.bag, id = element.id, recipient = element.recipient, draft = draft })
            if not dialog then prn("Unable to show the mail draft replacement confirmation.") end
          else
            startRecipientMail(picker.bag, element.id, element.recipient, draft)
          end
          return
        end
        if picker.bag.mailRecipients[element.id] ~= element.recipient then
          prn("The mail recipient no longer exists; please reopen the recipient list.")
          refreshRecipients()
        else
          local info = picker.statusInfo
          local status = getItemStatus(picker.key, info.quality)
          local choice = {
            bag = picker.bag, key = picker.key, statusInfo = info, context = picker.statusContext,
            id = element.id, recipient = element.recipient,
            previousStatus = status, previousValue = status and picker.bag[status.field][picker.key],
            previousRecipient = picker.bag.mailAssignments[picker.key],
            previousHead = picker.bag.mailQueues[picker.key] and picker.bag.mailQueues[picker.key][1],
          }
          if picker.flagMode == "always" then
            applyMailChoice(picker, choice)
          elseif not info.link then
            prn("Item information is not yet available; select the recipient again.")
          else
            local stackSize = select(8, C_Item.GetItemInfo(info.link))
            if type(stackSize) ~= "number" then
              prn("Item stack information is not yet available; select the recipient again.")
            elseif stackSize > 1 then
              openMailAmountPrompt(picker, choice)
            else
              applyMailChoice(picker, choice, 1)
            end
          end
        end
      end)
      row.DeleteButton:SetScript("OnClick", function()
        local dialog = StaticPopup_Show("SLACKHACKS_DELETE_MAIL_RECIPIENT", element.recipient.nickname, nil,
          { bag = picker.bag, id = element.id, recipient = element.recipient })
        if not dialog then prn("Unable to show the mail recipient deletion confirmation.") end
      end)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
    picker.refreshRecipients = refreshRecipients
    recipientPicker = picker
  end
  recipientPicker:Hide()
  recipientPicker:SetParent(mailMode and UIParent or frame)
  recipientPicker.bag = settings()
  recipientPicker.mailMode = mailMode
  recipientPicker.key = key
  recipientPicker.statusInfo = statusInfo
  recipientPicker.statusContext = context
  recipientPicker.flagMode = flagMode or "always"
  recipientPicker:ClearAllPoints()
  recipientPicker:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0)
  recipientPicker.refreshRecipients()
  recipientPicker:Show()
end

--- Install send-tab hooks once Blizzard's mail UI has loaded.
local function installMailHooks()
  if mailHooksInstalled or not MailFrame or not SendMailFrame then return end
  mailHooksInstalled = true
  -- AceEvent unregisters a disabled module, but an in-flight send still needs to settle its quota.
  pendingMailEvents = CreateFrame("Frame")
  --- Settle a tracked send even if Listview Bag was disabled while it was in flight.
  ---@param _ table Event frame.
  ---@param event string Mail result event.
  pendingMailEvents:SetScript("OnEvent", function(_, event)
    if event == "MAIL_SEND_SUCCESS" then module:OnMailSendSuccess() else module:OnMailSendFailed() end
  end)
  SendMailFrame:HookScript("OnShow", function()
    if isModuleEnabled() and MailFrame:IsShown() then openMailRecipientPicker(MailFrame, nil, nil, true) end
  end)
  SendMailFrame:HookScript("OnHide", function()
    if recipientPicker and recipientPicker.mailMode then recipientPicker:Hide() end
    mailSelection = nil
  end)
  hooksecurefunc("SendMailFrame_CanSend", function()
    if isModuleEnabled() and (mailJob or hasStaleMailAttachments()) then SendMailMailButton:Disable() end
  end)
  hooksecurefunc("SendMail", function(name)
    pendingMail = nil
    if isModuleEnabled() and SendMailFrame:IsShown() then mailSendPending = true end
    if isModuleEnabled() and mailSelection and not mailJob and SendMailFrame:IsShown()
      and type(name) == "string" and name:lower() == mailSelection.recipient.character:lower() then
      local sent, uncertain = {}, mailSelection.uncertain
      for slot, item in pairs(mailSelection.attachments) do
        if item.amount then
          local _, itemID, _, count = GetSendMailItem(slot)
          if itemID == item.itemID and count == item.count and GetSendMailItemLink(slot) == item.link then
            sent[#sent + 1] = item
          else
            -- A manually changed attachment cannot safely be credited to a one-time quota.
            uncertain = true
          end
        else
          sent[#sent + 1] = item
        end
      end
      for slot = 1, ATTACHMENTS_MAX_SEND do
        if not mailSelection.attachments[slot] and HasSendMailItem(slot) then
          local _, itemID = GetSendMailItem(slot)
          local link = GetSendMailItemLink(slot)
          for _, item in pairs(mailSelection.attachments) do
            if item.amount and item.itemID == itemID and item.link == link then uncertain = true end
          end
        end
      end
      pendingMail = { selection = mailSelection, character = name, items = sent, uncertain = uncertain }
      pendingMailEvents:RegisterEvent("MAIL_SEND_SUCCESS")
      pendingMailEvents:RegisterEvent("MAIL_FAILED")
    end
  end)
end

--- Return whether a flag is currently marked Once or Always.
---@param status table Flag definition.
---@param key string Item status key.
---@param statusInfo table Item metadata.
---@return string|nil mode Current duration, if flagged.
junk.flagMode = function(status, key, statusInfo)
  local bag = settings()
  local flagKey = status == ITEM_STATUSES[1]
    and junk.variantKey(statusInfo.link, statusInfo.quality, statusInfo.itemLevel, statusInfo.upgradeTrack)
    or key
  if status.onceField and flagKey and bag[status.onceField][flagKey] ~= nil then return "once" end
  if flagKey and bag[status.field][flagKey] ~= nil then return "always" end
  if status == ITEM_STATUSES[1] and bag.trashItems[key] ~= nil then return "always" end
end

--- Check a duration choice, including Mail's independent queue and default recipient.
---@param key string Item status key.
---@param statusInfo table Item metadata.
---@param status table Selected flag.
---@param mode string "once" or "always".
---@return boolean checked Whether this duration choice is active.
local function isItemStatusMode(key, statusInfo, status, mode)
  if getItemStatus(key, statusInfo.quality, statusInfo.link,
    statusInfo.itemLevel, statusInfo.upgradeTrack) ~= status then return false end
  if status.id == "mail" then
    local bag = settings()
    if mode == "always" then return bag.mailAssignments[key] ~= nil end
    return bag.mailQueues[key] ~= nil and #bag.mailQueues[key] > 0
  end
  return junk.flagMode(status, key, statusInfo) == mode
end

--- Select a flag, requesting a recipient before applying Mail.
---@param anchor table Flag button.
---@param key string Item status key.
---@param statusInfo table Item metadata.
---@param status table Selected flag.
---@param context table|nil Captured row and bag slots.
---@param flagMode string|nil "once" or "always" for flags with duration choices.
local function selectItemStatus(anchor, key, statusInfo, status, context, flagMode)
  if status.id == "mail" then
    if statusInfo.quality == nil or statusInfo.quality == 0 then
      setItemStatus(key, statusInfo, status, context)
    elseif validateStatusContext(context, status) then
      openMailRecipientPicker(anchor, key, statusInfo, nil, context, flagMode)
    end
  elseif status.onceField then
    if flagMode == "once" and (status.id == "bank" or status.id == "auction")
      and statusInfo.quality and statusInfo.quality ~= 0 then
      local stackSize = statusInfo.link and C_Item and C_Item.GetItemInfo
        and select(8, C_Item.GetItemInfo(statusInfo.link))
      if type(stackSize) ~= "number" then
        prn("Item stack information is not yet available; select the item again.")
      elseif stackSize > 1 then
        bankDeposit.OpenAmountPrompt(anchor, key, statusInfo, status, context)
      else
        setItemStatus(key, statusInfo, status, context, flagMode)
      end
    else
      setItemStatus(key, statusInfo, status, context, flagMode)
    end
  else
    setItemStatus(key, statusInfo, status, context)
  end
end

--- Open a menu for selecting or clearing the item's single status.
---@param anchor table Status button.
---@param key string Item status key.
---@param statusInfo table Item metadata to save.
---@param context table|nil Captured row and bag slots.
local function openItemStatusMenu(anchor, key, statusInfo, context)
  GameTooltip:Hide()
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(anchor, function(_, root)
      root:CreateTitle("Flag item for:")
      root:CreateRadio("None", function()
        return not getItemStatus(key, statusInfo.quality, statusInfo.link,
          statusInfo.itemLevel, statusInfo.upgradeTrack)
      end,
        function() setItemStatus(key, statusInfo, nil, context) end)
      for _, entry in ipairs(ITEM_STATUS_MENU_ORDER) do
        local status = entry
        if statusInfo.quality ~= 0 or status == PROTECT_STATUS then
          local label = statusMenuLabel(status)
          if status.onceField or status.id == "mail" then
            local submenu = root:CreateButton(label)
            for _, mode in ipairs({ "once", "always" }) do
              local flagMode = mode
              local modeLabel = flagMode == "once" and "Once" or "Always"
              submenu:CreateRadio(modeLabel,
                function()
                  return isItemStatusMode(key, statusInfo, status, flagMode)
                end,
                function() selectItemStatus(anchor, key, statusInfo, status, context, flagMode) end)
            end
          else
            root:CreateRadio(label, function()
              return getItemStatus(key, statusInfo.quality, statusInfo.link,
                statusInfo.itemLevel, statusInfo.upgradeTrack) == status
            end,
              function() selectItemStatus(anchor, key, statusInfo, status, context) end)
          end
        end
      end
    end)
  else
    local menu = {
      { text = "Flag item for:", isTitle = true, notCheckable = true },
      { text = "None", checked = function()
        return not getItemStatus(key, statusInfo.quality, statusInfo.link,
          statusInfo.itemLevel, statusInfo.upgradeTrack)
      end,
        func = function() setItemStatus(key, statusInfo, nil, context) end },
    }
    for _, entry in ipairs(ITEM_STATUS_MENU_ORDER) do
      local status = entry
      if statusInfo.quality ~= 0 or status == PROTECT_STATUS then
        if status.onceField or status.id == "mail" then
          local submenu = {}
          for _, mode in ipairs({ "once", "always" }) do
            local flagMode = mode
            submenu[#submenu + 1] = {
              text = flagMode == "once" and "Once" or "Always",
              checked = function()
                return isItemStatusMode(key, statusInfo, status, flagMode)
              end,
              func = function() selectItemStatus(anchor, key, statusInfo, status, context, flagMode) end,
            }
          end
          menu[#menu + 1] = {
            text = statusMenuLabel(status),
            notCheckable = true,
            hasArrow = true,
            menuList = submenu,
          }
        else
          menu[#menu + 1] = {
            text = statusMenuLabel(status),
            checked = function()
              return getItemStatus(key, statusInfo.quality, statusInfo.link,
                statusInfo.itemLevel, statusInfo.upgradeTrack) == status
            end,
            func = function() selectItemStatus(anchor, key, statusInfo, status, context) end,
          }
        end
      end
    end
    if not module.statusMenu then
      module.statusMenu = CreateFrame("Frame", "SlackHacksListviewBagStatusMenu", UIParent, "UIDropDownMenuTemplate")
    end
    EasyMenu(menu, module.statusMenu, "cursor", 0, 0, "MENU")
  end
end

--- Show the selected status icon, or an ellipsis for an unmarked item.
---@param button table Item status button.
---@param status table|nil Selected status definition.
local function updateStatusButton(button, status)
  if status then
    if status.atlas then
      button.icon:SetAtlas(status.atlas)
    else
      button.icon:SetTexture(status.icon)
      -- A previous atlas may have left cropped texture coordinates on this reused row.
      button.icon:SetTexCoord(0, 1, 0, 1)
    end
    button.icon:Show()
    button.text:Hide()
  else
    button.icon:Hide()
    button.text:Show()
  end
end

local tooltipFonts = {}
local tooltipFontHooked = false

--- Restore the shared tooltip's modified line fonts before it is reused.
local function restoreTooltipFonts()
  for _, saved in ipairs(tooltipFonts) do
    saved.text:SetFont(saved.path, saved.size, saved.flags)
  end
  wipe(tooltipFonts)
end

--- Shrink both columns of the current tooltip line.
local function shrinkTooltipLine()
  if not tooltipFontHooked then
    GameTooltip:HookScript("OnTooltipCleared", restoreTooltipFonts)
    tooltipFontHooked = true
  end
  local line = GameTooltip:NumLines()
  for _, side in ipairs({ "Left", "Right" }) do
    local text = _G["GameTooltipText" .. side .. line]
    if text then
      local path, size, flags = text:GetFont()
      if path and size then
        tooltipFonts[#tooltipFonts + 1] = { text = text, path = path, size = size, flags = flags }
        text:SetFont(path, math.max(6, size - 2), flags)
      end
    end
  end
end

--- Create a bag row and its status controls.
---@param index number Row index.
---@return table row Bag row.
local function createRow(index)
  local holder = CreateFrame("Frame", nil, scrollChild)
  holder:SetHeight(ROW_HEIGHT)

  local row = CreateFrame("Button", "SlackHacksListviewBagRow" .. index, holder, "ContainerFrameItemButtonTemplate")
  row.holder = holder
  row:SetFrameLevel(holder:GetFrameLevel() + 1)
  row:ClearAllPoints()
  row:SetAllPoints(holder)
  row:SetHeight(ROW_HEIGHT)

  if row:GetNormalTexture() then row:SetNormalTexture(nil) end
  if row:GetHighlightTexture() then row:SetHighlightTexture(nil) end
  for _, region in ipairs({ row:GetRegions() }) do
    if region.Hide and region ~= row then
      region:Hide()
    end
  end

  -- Same row hover-highlight bar and alternating-row background strip the Guild/Community roster list
  -- uses (CommunitiesMemberListEntryTemplate), reused here instead of a custom highlight color.
  row:SetHighlightTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar", "ADD")
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints()
  row.stripe:SetTexture("Interface\\GuildFrame\\GuildFrame")
  row.stripe:SetTexCoord(0.36230469, 0.38183594, 0.95898438, 0.99804688)

  row.collapseBtn = CreateFrame("Button", nil, row)
  row.collapseBtn:SetSize(COLLAPSE_WIDTH, ROW_HEIGHT)
  row.collapseBtn:SetPoint("LEFT", row, "LEFT", 0, 0)
  row.collapseBtn:SetFrameLevel(row:GetFrameLevel() + 2)
  row.collapseBtn.text = row.collapseBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  row.collapseBtn.text:SetAllPoints()
  row.collapseBtn.text:SetJustifyH("CENTER")
  row.collapseBtn:SetScript("OnClick", function()
    local groupKey = row.groupKey
    expandedGroups[groupKey] = not expandedGroups[groupKey]
    renderRows()
  end)
  row.collapseBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(expandedGroups[row.groupKey] and "Combine Stacks" or "Show Stacks")
    GameTooltip:Show()
  end)
  row.collapseBtn:SetScript("OnLeave", GameTooltip_Hide)

  row.statusBtn = CreateFrame("Button", nil, row)
  row.statusBtn:SetSize(STATUS_WIDTH, STATUS_WIDTH)
  row.statusBtn:SetPoint("RIGHT", row, "RIGHT", 0, 0)
  row.statusBtn:SetFrameLevel(row:GetFrameLevel() + 2)
  row.statusBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row.statusBtn.icon = row.statusBtn:CreateTexture(nil, "ARTWORK")
  row.statusBtn.icon:SetSize(14, 14)
  row.statusBtn.icon:SetPoint("CENTER")
  row.statusBtn.text = row.statusBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  row.statusBtn.text:SetAllPoints()
  row.statusBtn.text:SetJustifyH("CENTER")
  row.statusBtn.text:SetText("...")
  --- Choose flags with left-click or toggle a one-time Junk flag with right-click.
  ---@param self table Native flag button.
  ---@param button string Clicked mouse button.
  row.statusBtn:SetScript("OnClick", function(self, button)
    if not isModuleEnabled() then return end
    if row.statusInfo.quality == nil then
      prn("Item quality is not yet available.")
      return
    end
    if button == "RightButton" then
      if row.statusInfo.quality == 0 then
        prn("Grey items can only be protected using the flag menu.")
        return
      end
      local status = getItemStatus(row.statusKey, row.statusInfo.quality, row.statusInfo.link,
        row.statusInfo.itemLevel, row.statusInfo.upgradeTrack)
      if status == ITEM_STATUSES[1] then
        if junk.flagMode(status, row.statusKey, row.statusInfo) == "once" then
          setItemStatus(row.statusKey, row.statusInfo, nil, row.statusContext, "once", true)
        else
          prn("This item is already marked as Junk.")
        end
      elseif not status then
        setItemStatus(row.statusKey, row.statusInfo, ITEM_STATUSES[1], row.statusContext, "once", true)
      else
        prn("Use the flag menu to change this item's " .. status.name .. " flag.")
      end
    elseif button == "LeftButton" then
      openItemStatusMenu(self, row.statusKey, row.statusInfo, row.statusContext)
    end
  end)
  --- Explain the current flag and the available mouse actions.
  ---@param self table Native flag button.
  row.statusBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    local status = getItemStatus(row.statusKey, row.statusInfo.quality, row.statusInfo.link,
      row.statusInfo.itemLevel, row.statusInfo.upgradeTrack)
    if row.statusInfo.quality == nil then
      GameTooltip:SetText("Item quality is not yet available.")
    else
      local label = status and status.name
      local mode = status and status.onceField and junk.flagMode(status, row.statusKey, row.statusInfo)
      if mode then label = label .. (mode == "once" and " (Once)" or " (Always)") end
      GameTooltip:SetText(status and ("Flagged for: " .. label) or "Click to Flag:")
      if status and mode == "once" and (status.id == "bank" or status.id == "auction") then
        local entry = settings()[status.onceField][row.statusKey]
        if type(entry) == "table" and type(entry.remaining) == "number" then
          GameTooltip:AddLine("Quantity remaining: " .. tostring(entry.remaining), 1, 1, 1)
          if entry.uncertain then
            GameTooltip:AddLine("Check the previous transfer and flag this item again.", 1, 0.3, 0.3, true)
          end
        end
      end
      if status and status.id == "mail" then
        local bag = settings()
        local queue = bag.mailQueues[row.statusKey]
        local defaultID = bag.mailAssignments[row.statusKey]
        GameTooltip:AddLine("Mail Queue:", 1, 1, 1)
        if queue and #queue > 0 then
          for _, entry in ipairs(queue) do
            local recipient = bag.mailRecipients[entry.recipient]
            local name = recipient and recipient.nickname or "Unavailable"
            GameTooltip:AddLine("  - " .. name .. " (" .. entry.remaining .. " pending)", 1, 1, 1)
            shrinkTooltipLine()
          end
        end
        if defaultID then
          local recipient = bag.mailRecipients[defaultID]
          local name = recipient and recipient.nickname or "Unavailable"
          GameTooltip:AddLine("  - " .. name .. " (default)", 1, 1, 1)
          shrinkTooltipLine()
        elseif not queue or #queue == 0 then
          GameTooltip:AddLine("  None", 1, 1, 1)
          shrinkTooltipLine()
        end
      end
      local rightClick = row.statusInfo.quality == 0 and "Grey items can only be protected."
        or status and (status ~= ITEM_STATUSES[1] or mode ~= "once") and "Right-click cannot change this flag."
        or "Right-click to toggle Junk (Once) flag."
      local instructionColor = status and status.id == "mail" and 0.6 or 1
      GameTooltip:AddLine("Left-click to choose flag.\n" .. rightClick,
        instructionColor, instructionColor, instructionColor, true)
      if row.statusInfo.quality == 0 then
        GameTooltip:AddLine("Blizzard's Sell All Junk and Auto-Sell ALL Grey Items ignore protection.", 1, 0.8, 0, true)
      end
    end
    GameTooltip:Show()
  end)
  row.statusBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Block pickup as well as right-click while a conflicting destination is open; the flag remains clickable.
  row.actionBlocker = CreateFrame("Button", nil, row)
  row.actionBlocker:SetPoint("TOPLEFT", row, "TOPLEFT", COLLAPSE_WIDTH, 0)
  row.actionBlocker:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -STATUS_WIDTH, 0)
  row.actionBlocker:SetFrameLevel(row:GetFrameLevel() + 1)
  row.actionBlocker:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row.actionBlocker:RegisterForDrag("LeftButton")
  row.actionBlocker:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if row.hyperlink then GameTooltip:SetHyperlink(row.hyperlink) else GameTooltip:SetText(row.itemName or "Item") end
    GameTooltip:AddLine("This item's flag prevents " .. self.blockedAction .. ".", 1, 0.3, 0.3, true)
    GameTooltip:Show()
  end)
  row.actionBlocker:SetScript("OnLeave", GameTooltip_Hide)
  --- Explain why a click or drag is blocked.
  ---@param self table Interaction-blocking button.
  local function reportBlockedAction(self)
    prn("This item's flag prevents " .. self.blockedAction .. ".")
  end
  row.actionBlocker:SetScript("OnClick", reportBlockedAction)
  row.actionBlocker:SetScript("OnDragStart", reportBlockedAction)

  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(ROW_HEIGHT - 4, ROW_HEIGHT - 4)

  row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.nameText:SetJustifyH("LEFT")

  row.qualitySwatch = row:CreateTexture(nil, "ARTWORK")
  row.qualitySwatch:SetSize(16, 16)

  row.quantityText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.ilvlText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.upgradeText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  local upgradeFont, upgradeSize, upgradeFlags = row.upgradeText:GetFont()
  if upgradeFont and upgradeSize then row.upgradeText:SetFont(upgradeFont, math.max(6, upgradeSize - 2), upgradeFlags) end
  row.upgradeText:SetWordWrap(true)
  row.vendorText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.auctionText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.quantityText:SetJustifyH("RIGHT")
  row.ilvlText:SetJustifyH("LEFT")
  row.vendorText:SetJustifyH("RIGHT")
  row.auctionText:SetJustifyH("RIGHT")
  row.armorTypeText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.armorSlotText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  row.bindIcon = row:CreateTexture(nil, "ARTWORK")
  row.bindIcon:SetSize(18, 18)

  row:HookScript("OnEnter", function(self)
    if not row.primaryEntry and row.hyperlink then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetHyperlink(row.hyperlink)
      GameTooltip:Show()
    end
    if selectedView() == "selling" and row.auctionData and GameTooltip:IsOwned(self) then
      local quote = row.auctionData
      GameTooltip:AddLine("Auction price (" .. quote.source .. ")", 1, 1, 1)
      if quote.minimum then GameTooltip:AddDoubleLine("Lowest per item", GetMoneyString(quote.minimum, true)) end
      if quote.average then GameTooltip:AddDoubleLine("Average per item", GetMoneyString(quote.average, true)) end
      if quote.source == "Auctionator" and not quote.average then
        GameTooltip:AddLine("Listing average unavailable in Auctionator's cache.", 0.7, 0.7, 0.7)
      end
      if quote.timestamp then
        GameTooltip:AddLine("Cached: " .. date("%Y-%m-%d %H:%M", quote.timestamp), 0.7, 0.7, 0.7)
      elseif quote.ageDays then
        GameTooltip:AddLine(("Last scan: %d day(s) ago"):format(quote.ageDays), 0.7, 0.7, 0.7)
      end
      GameTooltip:Show()
    elseif selectedView() == "gear" and row.comparisons and gear and GameTooltip:IsOwned(self) then
      GameTooltip:AddLine("Compared with equipped gear:", 1, 1, 1)
      for _, comparison in ipairs(row.comparisons) do
        GameTooltip:AddLine(gear.FormatComparison(comparison, #row.comparisons > 1), 1, 1, 1, true)
      end
      GameTooltip:Show()
    end
  end)

  -- Keep the flag key while the item is on the cursor, even if its row is later recycled.
  row:HookScript("OnClick", function(self, button)
    if button == "LeftButton" then rememberPickedUpItem(self) end
  end)
  row:HookScript("OnDragStart", rememberPickedUpItem)

  -- Blizzard's own split dialog (opened by its inherited OnModifiedClick) leaves the split stack on
  -- the cursor, requiring the player to click a bag slot to place it. Hooking (not replacing)
  -- OnModifiedClick lets us wrap the SplitStack closure it just set -- after Blizzard's own split
  -- call -- so the split amount gets auto-placed into a free slot instead.
  hooksecurefunc(row, "OnModifiedClick", function(self)
    local splitStack = self.SplitStack
    if type(splitStack) == "function" and not autoPlaceSplitStacks[splitStack] then
      local splitItem = { hyperlink = self.hyperlink, statusKey = self.statusKey, statusInfo = self.statusInfo }
      local wrapped = function(splitSelf, split)
        splitStack(splitSelf, split)
        rememberPickedUpItem(splitItem)
        if GetCursorInfo() then
          local emptyBagID, emptySlot = findEmptyBagSlot()
          if emptyBagID then
            C_Container.PickupContainerItem(emptyBagID, emptySlot)
          end
        end
      end
      autoPlaceSplitStacks[wrapped] = true
      self.SplitStack = wrapped
    end
  end)
  return row
end

local function acquireRow(index)
  local row = rowPool[index]
  if not row then
    row = createRow(index)
    rowPool[index] = row
  end
  return row
end

positionRowCells = function(row)
  row.icon:ClearAllPoints()
  row.nameText:ClearAllPoints()
  row.qualitySwatch:ClearAllPoints()
  row.bindIcon:ClearAllPoints()
  local nameLayout = columnLayout.name
  local indent = row.isChild and 14 or 0
  row.icon:SetPoint("LEFT", row, "LEFT", nameLayout.x + indent, 0)
  row.nameText:SetPoint("LEFT", row.icon, "RIGHT", 3, 0)
  row.nameText:SetWidth(math.max(20, nameLayout.width - indent - ROW_HEIGHT - 19))

  for _, colID in ipairs({ "quantity", "ilvl", "upgrade", "vendor", "auction", "armorType", "armorSlot" }) do
    local cell = row[colID .. "Text"]
    cell:ClearAllPoints()
    local layout = columnLayout[colID]
    cell:SetShown(layout ~= nil)
    if layout then
      cell:SetPoint("LEFT", row, "LEFT", layout.x, 0)
      cell:SetWidth(layout.width)
    end
  end

  local qualityOffset = math.min(row.nameText:GetStringWidth(), row.nameText:GetWidth())
  row.qualitySwatch:SetPoint("LEFT", row.nameText, "LEFT", qualityOffset + 4, 0)
  row.bindIcon:SetPoint("LEFT", row, "LEFT", columnLayout.bind.x + (columnLayout.bind.width - 10) / 2, 0)
end

--=====================================================================
-- Rendering
--=====================================================================

-- Flattens grouped items into the final display list: one row per group, plus (when expanded) one
-- child row per underlying bag slot so a specific stack can be dragged/split/locked individually.
--- Build display rows for groups that match the selected filters.
---@return table rows Visible item rows.
local function buildDisplayRows()
  local groups = collectGroups()
  local rows = {}
  local view = selectedView()
  local filterAuction = view == "selling" and auctionOpen and auctionEligibilityAvailable()
  for _, group in ipairs(groups) do
    if (view ~= "selling" or type(group.sellPrice) == "number" and group.sellPrice > 0)
      and matchesFilters(group) and (view ~= "gear" or matchesGearFilters(group))
      and (not filterAuction or filterAuctionEntries(group)) then
      group.isGroupHeader = #group.entries > 1
      rows[#rows + 1] = group
      if group.isGroupHeader and expandedGroups[group.key] then
        for _, entry in ipairs(group.entries) do
          rows[#rows + 1] = {
            isChild = true,
            groupKey = group.key,
            itemID = group.itemID,
            hyperlink = group.hyperlink,
            itemName = group.itemName,
            icon = group.icon,
            quality = group.quality,
            craftedQuality = group.craftedQuality,
            qualityAtlas = group.qualityAtlas,
            count = entry.count,
            entries = { entry },
            isArmor = group.isArmor,
            isEquipment = group.isEquipment,
            itemLevel = group.itemLevel,
            upgradeTrack = group.upgradeTrack,
            armorType = group.armorType,
            armorSlot = group.armorSlot,
            comparisons = group.comparisons,
            itemStats = group.itemStats,
            sellPrice = group.sellPrice,
            auction = group.auction,
            bindLabel = group.bindLabel,
            bindType = group.bindType,
            accountBound = group.accountBound,
            isBound = entry.isBound,
            statusKey = group.statusKey,
            statusContext = group.statusContext,
            statusInfo = group.statusInfo,
          }
        end
      end
    end
  end
  return rows
end

renderRows = function()
  if junk.deferInteractionWork then return end
  if not frame or not frame:IsShown() then return end
  layoutHeaders()

  local rows = buildDisplayRows()
  local y = 0
  for i, data in ipairs(rows) do
    local row = acquireRow(i)
    row.holder:SetHeight(ROW_HEIGHT)
    row:SetHeight(ROW_HEIGHT)
    row.holder:ClearAllPoints()
    row.holder:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -y)
    row.holder:SetPoint("RIGHT", scrollChild, "RIGHT", 0, 0)
    row.holder:Show()
    row:Show()
    row.stripe:SetShown(i % 2 == 0) -- alternating-row banding, same look as the guild roster list
    row.itemID = data.itemID
    row.itemName = data.itemName
    row.hyperlink = data.hyperlink
    row.isChild = data.isChild
    row.groupKey = data.isGroupHeader and data.key or nil
    row.statusKey = data.statusKey
    row.statusInfo = data.statusInfo
    row.statusContext = data.statusContext
    row.comparisons = data.comparisons
    row.auctionData = not data.isBound and not data.accountBound and data.auction or nil
    row.primaryEntry = data.entries and data.entries[1]
    row.locked = isProtectedItem(data.statusKey)
    row.holder:SetID(row.primaryEntry and row.primaryEntry.bagID or 0)
    row:SetID(row.primaryEntry and row.primaryEntry.slot or 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    updateInteractionBlocker(row, data.statusKey, data.quality)

    if data.isGroupHeader then
      row.collapseBtn:Show()
      row.collapseBtn.text:SetText(expandedGroups[data.key] and "-" or "+")
    else
      row.collapseBtn:Hide()
    end

    updateStatusButton(row.statusBtn, getItemStatus(data.statusKey, data.quality,
      data.hyperlink, data.itemLevel, data.upgradeTrack))

    row.icon:SetTexture(data.icon)
    local qualityColor = ITEM_QUALITY_COLORS[data.quality or 1] or ITEM_QUALITY_COLORS[1]
    row.nameText:SetText(data.itemName or "?")
    if qualityColor then
      row.nameText:SetTextColor(qualityColor.color:GetRGB())
    end
    if data.qualityAtlas then
      row.qualitySwatch:SetAtlas(data.qualityAtlas)
      row.qualitySwatch:Show()
    else
      row.qualitySwatch:Hide()
    end

    row.quantityText:SetText((data.count or 1) > 1 and tostring(data.count) or "")
    row.vendorText:SetText(selectedView() == "selling" and data.sellPrice and data.sellPrice > 0
      and GetMoneyString(data.sellPrice, true) or "")
    if selectedView() ~= "selling" then
      row.auctionText:SetText("")
    elseif data.accountBound then
      row.auctionText:SetText("|cff9d9d9dWarbound|r")
    elseif data.isBound then
      row.auctionText:SetText("|cff9d9d9dSoulbound|r")
    elseif data.auction and data.auction.minimum then
      local trend = data.auction.trend
      local suffix = trend and (" |c%s%s%%|r"):format(
        trend.direction == "up" and "ff40ff40" or trend.direction == "down" and "ffff4040" or "ffbfbfbf",
        trend.percent > 0 and ("+" .. trend.percent) or tostring(trend.percent)) or ""
      row.auctionText:SetText(GetMoneyString(data.auction.minimum, true) .. suffix)
    elseif data.auction and data.auction.timestamp then
      row.auctionText:SetText("|cff9d9d9dNo listings|r")
    else
      row.auctionText:SetText("|cff9d9d9dUnavailable|r")
    end
    if data.comparisons then
      local text = {}
      for _, comparison in ipairs(data.comparisons) do
        text[#text + 1] = gear.FormatComparison(comparison, #data.comparisons > 1)
      end
      row.upgradeText:SetText(table.concat(text, "\n"))
    else
      row.upgradeText:SetText("")
    end
    if (data.isArmor or selectedView() == "gear" and data.isEquipment) and data.itemLevel then
      local upgradeTrack = data.upgradeTrack and (" |cff9d9d9d" .. data.upgradeTrack .. "|r") or ""
      row.ilvlText:SetText(tostring(data.itemLevel) .. upgradeTrack)
    else
      row.ilvlText:SetText("")
    end
    local showEquipment = data.isArmor or selectedView() == "gear" and data.isEquipment
    row.armorTypeText:SetText(showEquipment and data.armorType or "")
    row.armorSlotText:SetText(showEquipment and data.armorSlot or "")
    if data.bindType and data.bindType > 0 then
      local bindType = data.bindType == 4 and 1 or data.bindType
      local x = (bindType - 1) / 4
      local y = data.isBound and 0 or 0.5
      if data.accountBound then
        if bindType == 1 then
          x = 0.75
        elseif bindType == 2 then
          x = data.isBound and 0 or 0.75
        end
      end
      row.bindIcon:SetTexture(BIND_ICON_TEXTURE)
      row.bindIcon:SetTexCoord(x, x + 0.25, y, y + 0.5)
      row.bindIcon:Show()
    else
      row.bindIcon:Hide()
    end

    positionRowCells(row)
    local height = ROW_HEIGHT
    if selectedView() == "gear" and data.comparisons then
      local textHeight = row.upgradeText:GetStringHeight()
      if textHeight then height = math.max(height, math.ceil(textHeight) + 4) end
    end
    row.holder:SetHeight(height)
    row:SetHeight(height)
    y = y + height
  end
  scrollChild:SetHeight(math.max(scrollFrame:GetHeight(), y))

  for i = #rows + 1, #rowPool do
    rowPool[i].holder:Hide()
  end
end

--=====================================================================
-- Footer: bag slots, gold, tracked currencies, and a Currency panel shortcut
--=====================================================================

local function crestTokenOnEnter(self)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetCurrencyByID(self.currencyID)
  GameTooltip:Show()
end

local function crestTokenOnClick(self)
  if IsModifiedClick("CHATLINK") and HandleModifiedItemClick(C_CurrencyInfo.GetCurrencyLink(self.currencyID)) then
    return
  end
  ToggleCharacter("TokenFrame")
end

--- Refresh current-season crest buttons on Retail.
---@param self table Crest currency frame.
local function updateCrestFrame(self)
  self.tokenPool:ReleaseAll()
  self.Tokens = {}
  self.numWatchedTokens = 0
  if not isRetail() then return end
  for _, currencyID in ipairs(CREST_CURRENCY_IDS) do
    local info = C_CurrencyInfo.GetCurrencyInfo(currencyID)
    if info then
      local token = self.tokenPool:Acquire()
      token.currencyID = currencyID
      token.Icon:SetTexture(info.iconFileID)
      local quantity = info.quantity or 0
      local text = BreakUpLargeNumbers(quantity)
      if strlenutf8(text) > 5 then text = AbbreviateNumbers(quantity) end
      token.Count:SetText(text)
      token:SetScript("OnEnter", crestTokenOnEnter)
      token:SetScript("OnClick", crestTokenOnClick)
      token:ClearAllPoints()
      token:SetPoint("LEFT", self, "LEFT", 13 + #self.Tokens * token:GetWidth(), -1)
      token:Show()
      self.Tokens[#self.Tokens + 1] = token
    end
  end
  self.numWatchedTokens = #self.Tokens
end

--- Size a token frame to its native currency buttons.
---@param currencyFrame table Currency token frame.
---@return number width Total frame width.
local function resizeCurrencyFrame(currencyFrame)
  local width = 26
  for _, token in ipairs(currencyFrame.Tokens or {}) do
    width = width + token:GetWidth()
  end
  currencyFrame:SetWidth(width)
  return width
end

--- Size the currency frame and return its visible width.
---@param currencyFrame table Currency token frame.
---@return number width Visible frame width, or zero when hidden.
local function sizeCurrencyFrame(currencyFrame)
  local width = resizeCurrencyFrame(currencyFrame)
  local shown = currencyFrame:ShouldShow()
  currencyFrame:SetShown(shown)
  return shown and width or 0
end

--- Update the dropdown label to count filters that restrict the displayed items.
---@param button table|nil Target dropdown; defaults to the bag's dropdown.
---@param log table|nil Inventory Log module when updating its separate filters.
local function updateFiltersLabel(button, log)
  local data = log and Self.db.char.inventoryLog
  local bag = data and { flagFilters = data.actions, bindingFilters = data.bindings, categoryFilters = data.categories }
    or settings()
  button = button or footer.filtersButton
  local count = 0
  if not log and bag.flagFilters.unflagged == false then count = count + 1 end
  for _, status in ipairs(log and log.ACTIONS or ITEM_STATUSES) do
    if bag.flagFilters[status.id] == false then count = count + 1 end
  end
  for _, binding in ipairs(BINDING_FILTERS) do
    if (not binding.retailOnly or isRetail()) and bag.bindingFilters[binding.id] == false then count = count + 1 end
  end
  for _, category in ipairs(log and INVENTORY_LOG_CATEGORIES or ITEM_CATEGORIES) do
    if bag.categoryFilters[category.id] == false then count = count + 1 end
  end
  local label = ("Filters (%s)"):format(count == 0 and "None" or count)
  if button.legacy then
    UIDropDownMenu_SetText(button, label)
  else
    button:OverrideText(label)
  end
end

--- Reuse the bag's filtered-count label for the ledger dropdown.
---@param button table Ledger filter dropdown.
---@param log table Inventory Log module.
function module:UpdateInventoryLogFiltersLabel(button, log)
  updateFiltersLabel(button, log)
end

--- Choose a white-to-red color based on the proportion of remaining warning-range slots.
---@param totalSlots number Counted bag capacity.
---@param freeSlots number Available counted slots.
---@return string color Color-code prefix for the slot count.
local function slotCountColor(totalSlots, freeSlots)
  -- Start warning at roughly 7.5% free, bounded from three slots for a backpack to six for large bags.
  local warningSlots = math.min(6, math.max(3, math.ceil(totalSlots * 0.075)))
  local pressure = math.max(0, math.min(1, (warningSlots + 1 - freeSlots) / (warningSlots + 1)))
  local green, blue
  if pressure <= 1 / 3 then
    green, blue = 1, 1 - pressure * 3
  elseif pressure <= 2 / 3 then
    green, blue = 1 - (pressure * 3 - 1) / 2, 0
  else
    green, blue = (3 - pressure * 3) / 2, 0
  end
  return ("|cffff%02x%02x"):format(math.floor(green * 255 + 0.5), math.floor(blue * 255 + 0.5))
end

--- Add an item stack to a named tooltip breakdown.
---@param breakdown table Item variants keyed by link or item ID.
---@param info table Container item information.
---@param name string|nil Item name.
---@param link string|nil Item link.
---@param itemLevel number|nil Base item level.
---@param icon number|string|nil Item icon.
---@param quality number|nil Item quality.
---@param bagID number|nil Bag containing the item.
---@param slot number|nil Slot containing the item.
local function addSlotBreakdown(breakdown, info, name, link, itemLevel, icon, quality, bagID, slot)
  local key = link or info.itemID
  local entry = breakdown[key]
  if not entry then
    entry = { label = link or name or ("Item #" .. info.itemID), name = name or "", count = 0, icon = icon,
      itemID = info.itemID, link = link, quality = quality or info.quality, bagID = bagID, slot = slot,
      itemLevel = C_Item.GetDetailedItemLevelInfo(link or info.itemID) or itemLevel }
    breakdown[key] = entry
  else
    entry.icon = entry.icon or icon
    entry.itemLevel = entry.itemLevel or itemLevel
    entry.quality = entry.quality or quality or info.quality
  end
  entry.count = entry.count + (info.stackCount or 1)
end

--- Add a bag item to the consumable categories it belongs to.
---@param lists table Bandage, health, and mana breakdowns.
---@param info table Container item information.
---@param name string|nil Item name.
---@param link string|nil Item hyperlink.
---@param itemLevel number|nil Item level.
---@param icon number|string|nil Item icon.
---@param quality number|nil Item quality.
---@param classID number|nil Item class.
---@param subclassID number|nil Item subclass.
---@param showMana boolean Whether the player's class can use mana.
---@param bagID number Bag identifier.
---@param slot number Bag slot.
local function addConsumableBreakdowns(lists, info, name, link, itemLevel, icon, quality, classID, subclassID, showMana, bagID, slot)
  local id = info.itemID
  if (BEST_ITEMS and BEST_ITEMS.BEST_BANDAGES[id]) or ADDITIONAL_BANDAGES[id]
    or (classID == 0 and subclassID == ((Enum.ItemConsumableSubclass and Enum.ItemConsumableSubclass.Bandage) or 7)) then
    addSlotBreakdown(lists.bandages, info, name, link, itemLevel, icon, quality, bagID, slot)
  end
  if (BEST_ITEMS and BEST_ITEMS.BEST_HEALING_POTIONS[id])
    or ADDITIONAL_HEALTH_POTIONS[id] or REJUVENATION_POTIONS[id] then
    addSlotBreakdown(lists.health, info, name, link, itemLevel, icon, quality, bagID, slot)
  end
  if showMana and ((BEST_ITEMS and BEST_ITEMS.BEST_MANA_POTIONS[id])
    or ADDITIONAL_MANA_POTIONS[id] or REJUVENATION_POTIONS[id]) then
    addSlotBreakdown(lists.mana, info, name, link, itemLevel, icon, quality, bagID, slot)
  end
end

--- Add an inline item icon when its texture is available.
---@param label string Item label.
---@param icon number|string|nil Item icon.
---@return string text Label with icon markup.
local function slotItemLabel(label, icon)
  return icon and ("|T%s:18:18|t %s"):format(icon, label) or label
end

local slotItemLoads = {}

--- Display individual item variants and, optionally, their total in the inventory tooltip.
---@param title string Breakdown heading.
---@param breakdown table Item variants keyed by link or item ID.
---@param showTotal boolean Whether to display the combined quantity.
---@param hideHeading boolean|nil Hide the heading when entries are present.
local function showSlotBreakdown(title, breakdown, showTotal, hideHeading)
  local entries, total = {}, 0
  for _, entry in pairs(breakdown) do
    entries[#entries + 1] = entry
    if showTotal then total = total + entry.count end
  end
  table.sort(entries, function(a, b)
    if (a.itemLevel or -1) ~= (b.itemLevel or -1) then return (a.itemLevel or -1) > (b.itemLevel or -1) end
    if a.name ~= b.name then return a.name < b.name end
    return a.label < b.label
  end)
  if #entries == 0 then
    GameTooltip:AddDoubleLine(title, "(None)", 1, 1, 1, 1, 1, 1)
  elseif showTotal then
    GameTooltip:AddDoubleLine(title, tostring(total), 1, 1, 1, 1, 1, 1)
  elseif not hideHeading then
    GameTooltip:AddLine(title, 1, 1, 1)
  end
  for _, entry in ipairs(entries) do
    GameTooltip:AddDoubleLine(slotItemLabel(entry.label, entry.icon), tostring(entry.count), 1, 1, 1, 1, 1, 1)
    shrinkTooltipLine()
  end
end

--- Record an item whose tooltip data is incomplete.
---@param missing table Items with incomplete data, keyed by item ID.
---@param itemID number Item identifier.
---@param label string Item link or fallback label.
---@param required boolean Whether visible or classification data is missing.
local function markSlotItemMissing(missing, itemID, label, required)
  local entry = missing[itemID]
  if not entry then
    entry = { label = label }
    missing[itemID] = entry
  end
  entry.required = entry.required or required
end

--- Show physical capacity and inventory statistics, independent of active bag filters.
---@param owner table Mouse-enabled slot-count frame.
local function showSlotTooltip(owner)
  if not isModuleEnabled() then return end
  local totalSlots, freeSlots, reagentSlots, reagentFree = 0, 0, 0, 0
  local ammoSlots, ammoFree, ammoBagName = 0, 0, nil
  local categories, ammo, bandages, health, mana = {}, {}, {}, {}, {}
  local consumables = { bandages = bandages, health = health, mana = mana }
  local shards, shardIcon, missing = 0, nil, {}
  local bag = settings()
  local forever = isForever()
  local class = select(2, UnitClass("player"))
  local showAmmo = forever and RANGED_AMMO_CLASSES[class]
  local showMana = MANA_CLASSES[class] or (forever and class == "HUNTER")
  for _, bagID in ipairs(bagIDs()) do
    local slots = C_Container.GetContainerNumSlots(bagID)
    local free, family = C_Container.GetContainerNumFreeSlots(bagID)
    if bagID == REAGENT_BAG_ID then
      reagentSlots, reagentFree = slots, free
    elseif forever and family and family % 4 ~= 0 and slots > 0 then
      -- Bag family bits 1 and 2 identify quivers and ammunition pouches.
      local name = family % 4 == 1 and "Quiver" or family % 4 == 2 and "Shot bag" or "Ammo bag"
      ammoBagName = ammoBagName and ammoBagName ~= name and "Ammo bag" or ammoBagName or name
      ammoSlots, ammoFree = ammoSlots + slots, ammoFree + free
    else
      totalSlots, freeSlots = totalSlots + slots, freeSlots + free
    end
    for slot = 1, slots do
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      if info and info.itemID then
        local name, link, quality, itemLevel, _, _, _, _, equipLoc, itemIcon, sellPrice, classID, subclassID,
          bindType, _, _, isCraftingReagent = C_Item.GetItemInfo(info.hyperlink or info.itemID)
        if not name and info.hyperlink then
          name, link, quality, itemLevel, _, _, _, _, equipLoc, itemIcon, sellPrice, classID, subclassID,
            bindType, _, _, isCraftingReagent = C_Item.GetItemInfo(info.itemID)
          link = info.hyperlink
        end
        name, link, quality = name or info.itemName, link or info.hyperlink, quality or info.quality
        itemIcon = info.iconFileID or itemIcon
        local count = info.stackCount or 1
        if classID == nil or quality == nil or sellPrice == nil then
          markSlotItemMissing(missing, info.itemID, link or name or ("Item #" .. info.itemID), true)
        else
          local group = { itemID = info.itemID, classID = classID, subclassID = subclassID,
            quality = quality, equipLoc = equipLoc, sellPrice = sellPrice, bindType = bindType,
            isCraftingReagent = isCraftingReagent }
          local category = itemCategory(group, bag)
          categories[category] = (categories[category] or 0) + count
          -- Match the filters: edible Forever fish belong to both categories unless Essential.
          if category == "consumables" and forever and FOREVER_EDIBLE_RAW_FISH_IDS[info.itemID] then
            categories.reagents = (categories.reagents or 0) + count
          end
        end
        if showAmmo and classID == PROJECTILE_CLASS_ID
          and (subclassID == ARROW_SUBCLASS_ID or subclassID == SHOT_SUBCLASS_ID) then
          addSlotBreakdown(ammo, info, name, link, itemLevel, itemIcon)
        end
        if forever and class == "WARLOCK" and info.itemID == SOUL_SHARD_ITEM_ID then
          shards, shardIcon = shards + count, shardIcon or itemIcon
        end
        addConsumableBreakdowns(consumables, info, name, link, itemLevel, itemIcon, quality,
          classID, subclassID, showMana, bagID, slot)
        if not name then
          markSlotItemMissing(missing, info.itemID, link or ("Item #" .. info.itemID), true)
        end
      end
    end
  end

  if shards > 0 and not shardIcon then
    markSlotItemMissing(missing, SOUL_SHARD_ITEM_ID, "Soul Shards", true)
  end
  for _, breakdown in ipairs({ ammo, bandages, health, mana }) do
    for _, entry in pairs(breakdown) do
      if entry.itemLevel == nil or not entry.icon then
        markSlotItemMissing(missing, entry.itemID, entry.label, not entry.icon)
      end
    end
  end

  local loading, unavailable = {}, {}
  for itemID, entry in pairs(missing) do
    local cached = C_Item.IsItemDataCachedByID and C_Item.IsItemDataCachedByID(itemID)
    if cached then
      -- Non-equipment may lack an item level even after its data has loaded.
      if entry.required then unavailable[#unavailable + 1] = entry.label end
    elseif slotItemLoads[itemID] == "failed" then
      unavailable[#unavailable + 1] = entry.label
    else
      if C_Item.RequestLoadItemDataByID and not slotItemLoads[itemID] then
        slotItemLoads[itemID] = "pending"
        C_Item.RequestLoadItemDataByID(itemID)
      end
      loading[#loading + 1] = entry.label
    end
  end
  table.sort(loading)
  table.sort(unavailable)
  restoreTooltipFonts()
  GameTooltip:SetOwner(owner, "ANCHOR_TOPLEFT")
  GameTooltip:SetText("Inventory Summary")
  GameTooltip:AddDoubleLine("Normal bags", ("%d / %d (%d free)"):format(totalSlots - freeSlots, totalSlots, freeSlots),
    1, 1, 1, 1, 1, 1)
  if isRetailOrForever() then
    GameTooltip:AddDoubleLine("Reagent bag", ("%d / %d (%d free)"):format(
      reagentSlots - reagentFree, reagentSlots, reagentFree), 1, 1, 1, 1, 1, 1)
  end
  if ammoBagName then
    GameTooltip:AddDoubleLine(ammoBagName, ("%d / %d (%d free)"):format(
      ammoSlots - ammoFree, ammoSlots, ammoFree), 1, 1, 1, 1, 1, 1)
  end
  GameTooltip:AddLine("Categories", 1, 0.82, 0)
  for _, category in ipairs(ITEM_CATEGORIES) do
    GameTooltip:AddDoubleLine(category.name, tostring(categories[category.id] or 0), 1, 1, 1, 1, 1, 1)
    shrinkTooltipLine()
  end
  if showAmmo then
    GameTooltip:AddLine("Ammo", 1, 0.82, 0)
    if next(ammo) then
      showSlotBreakdown("Ammo", ammo, false, true)
    else
      GameTooltip:AddLine("(None)", 1, 1, 1)
    end
  end
  GameTooltip:AddLine("Consumables", 1, 0.82, 0)
  if forever and class == "WARLOCK" then
    GameTooltip:AddDoubleLine(slotItemLabel("Soul Shards", shardIcon),
      shards > 0 and tostring(shards) or "(None)", 1, 1, 1, 1, 1, 1)
  end
  showSlotBreakdown("Bandages", bandages, true)
  showSlotBreakdown("Health Potions", health, true)
  if showMana then
    showSlotBreakdown("Mana Potions", mana, true)
  end
  if #loading > 0 then
    GameTooltip:AddLine("Item information is still loading:", 1, 0.82, 0)
    for index = 1, math.min(5, #loading) do GameTooltip:AddLine(loading[index], 1, 0.82, 0) end
    if #loading > 5 then GameTooltip:AddLine(("%d more..."):format(#loading - 5), 1, 0.82, 0) end
  end
  if #unavailable > 0 then
    GameTooltip:AddLine("Item information is unavailable:", 1, 0.82, 0)
    for index = 1, math.min(5, #unavailable) do GameTooltip:AddLine(unavailable[index], 1, 0.82, 0) end
    if #unavailable > 5 then GameTooltip:AddLine(("%d more..."):format(#unavailable - 5), 1, 0.82, 0) end
  end
  GameTooltip:Show()
end

--- Collect equipped arrows or thrown durability and Warlock Soul Shards.
---@return table supplies Ordered available footer entries.
local function collectFooterSupplies()
  local result = {}
  local class = select(2, UnitClass("player"))
  local rangedSlot = GetInventorySlotInfo("RangedSlot")
  local rangedItem = rangedSlot and (GetInventoryItemLink("player", rangedSlot) or GetInventoryItemID("player", rangedSlot))
  local equipLoc = rangedItem and select(4, C_Item.GetItemInfoInstant(rangedItem))
  if equipLoc == "INVTYPE_THROWN" then
    local current, maximum = GetInventoryItemDurability(rangedSlot)
    local available = current and maximum and maximum > 0
    result[#result + 1] = { inventorySlot = rangedSlot, icon = GetInventoryItemTexture("player", rangedSlot),
      text = available and (current .. "/" .. maximum) or "?",
      unavailable = not available and "Durability unavailable." or nil }
  else
    local ammoSlot = GetInventorySlotInfo("AmmoSlot")
    local ammoID = ammoSlot and GetInventoryItemID("player", ammoSlot)
    local ammoIcon, classID, subclassID
    if ammoID then ammoIcon, classID, subclassID = select(5, C_Item.GetItemInfoInstant(ammoID)) end
    if classID == PROJECTILE_CLASS_ID and subclassID == ARROW_SUBCLASS_ID then
      local count = GetInventoryItemCount("player", ammoSlot)
      result[#result + 1] = { inventorySlot = ammoSlot, icon = GetInventoryItemTexture("player", ammoSlot) or ammoIcon,
        text = count and tostring(count) or "?", unavailable = not count and "Ammunition count unavailable." or nil }
    end
  end
  local shard
  if class == "WARLOCK" then
    for _, bagID in ipairs(bagIDs()) do
      for slot = 1, C_Container.GetContainerNumSlots(bagID) do
        local info = C_Container.GetContainerItemInfo(bagID, slot)
        if info and info.itemID == SOUL_SHARD_ITEM_ID then
          local icon = info.iconFileID or select(10, C_Item.GetItemInfo(info.hyperlink or info.itemID))
          if not shard then shard = { bagID = bagID, slot = slot, itemID = info.itemID, icon = icon, count = 0 } end
          shard.icon = shard.icon or icon
          shard.count = shard.count + (info.stackCount or 1)
        end
      end
    end
  end
  if shard then
    shard.text = tostring(shard.count)
    result[#result + 1] = shard
  end
  return result
end

--- Show the native tooltip for a footer item.
---@param button table Supply button.
local function supplyOnEnter(button)
  GameTooltip:SetOwner(button, "ANCHOR_TOPLEFT")
  if button.supply.inventorySlot then
    GameTooltip:SetInventoryItem("player", button.supply.inventorySlot)
  else
    GameTooltip:SetBagItem(button.supply.bagID, button.supply.slot)
  end
  if button.supply.unavailable then GameTooltip:AddLine(button.supply.unavailable, 1, 0.82, 0) end
  GameTooltip:Show()
end

--- Update the compact item strip and return its measured width.
---@param supplyFrame table Frame containing the supply buttons.
---@return number width Strip width, or zero when not shown.
local function updateSupplyFrame(supplyFrame)
  local items = isForever() and collectFooterSupplies() or {}
  local width = 0
  for index, item in ipairs(items) do
    local button = supplyFrame.buttons[index]
    if not button then
      button = CreateFrame("Frame", nil, supplyFrame)
      button:SetHeight(20)
      button:EnableMouse(true)
      button.Icon = button:CreateTexture(nil, "ARTWORK")
      button.Icon:SetSize(FOOTER_ICON_SIZE, FOOTER_ICON_SIZE)
      button.Count = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      button.Count:SetPoint("LEFT", button, "LEFT")
      button.Icon:SetPoint("LEFT", button.Count, "RIGHT", FOOTER_ICON_GAP, 0)
      button:SetScript("OnEnter", supplyOnEnter)
      button:SetScript("OnLeave", GameTooltip_Hide)
      supplyFrame.buttons[index] = button
    end
    button.supply = item
    button.Icon:SetTexture(item.icon or 134400)
    button.Count:SetText(item.text)
    button:ClearAllPoints()
    button:SetPoint("LEFT", supplyFrame, "LEFT", width, 0)
    button:SetWidth(FOOTER_ICON_SIZE + FOOTER_ICON_GAP + button.Count:GetStringWidth())
    button:Show()
    width = width + button:GetWidth() + 4
    if GameTooltip:IsOwned(button) then supplyOnEnter(button) end
  end
  for index = #items + 1, #supplyFrame.buttons do
    local button = supplyFrame.buttons[index]
    if GameTooltip:IsOwned(button) then GameTooltip:Hide() end
    button:Hide()
  end
  if width > 0 then width = width - 4 end
  supplyFrame:SetWidth(math.max(1, width))
  supplyFrame:SetShown(width > 0)
  return width
end

--- Refresh the footer slots, balances, and filter summary.
local function updateFooter()
  updateFiltersLabel()
  local totalSlots, freeSlots = 0, 0
  for _, bagID in ipairs(bagIDs()) do
    local slots = C_Container.GetContainerNumSlots(bagID)
    local free = C_Container.GetContainerNumFreeSlots(bagID)
    if bagID == REAGENT_BAG_ID then
      -- Reagent-only space counts as one slot at most, since it cannot hold general items.
      free = slots > 0 and free > 0 and 1 or 0
      slots = slots > 0 and 1 or 0
    end
    totalSlots = totalSlots + slots
    freeSlots = freeSlots + free
  end
  footer.slotCount:SetText(("%s%d / %d|r"):format(
    slotCountColor(totalSlots, freeSlots), totalSlots - freeSlots, totalSlots))
  MoneyFrame_Update(footer.moneyFrame:GetName(), GetMoney())
  footer.moneyFrame:SetWidth(footer.moneyFrame:GetWidth() + 13)
  footer.tokenFrame:Update()
  local tokenWidth = sizeCurrencyFrame(footer.tokenFrame)
  footer.crestFrame:Update()
  local crestWidth = sizeCurrencyFrame(footer.crestFrame)
  local supplyWidth = updateSupplyFrame(footer.supplyFrame)
  local width = footer.moneyFrame:GetWidth()
  footer.tokenFrame:ClearAllPoints()
  footer.tokenFrame:SetPoint("RIGHT", footer.moneyFrame, "LEFT", -4, 0)
  if tokenWidth > 0 then width = width + tokenWidth + 4 end
  footer.crestFrame:ClearAllPoints()
  if tokenWidth > 0 then
    footer.crestFrame:SetPoint("RIGHT", footer.tokenFrame, "LEFT", -4, 0)
  else
    footer.crestFrame:SetPoint("RIGHT", footer.moneyFrame, "LEFT", -4, 0)
  end
  if crestWidth > 0 then width = width + crestWidth + 4 end

  footer.slotCount:SetFont(footer.slotFont, footer.slotFontSize, footer.slotFontFlags)
  local available = footer:GetWidth() - 12 - (supplyWidth > 0 and SUPPLY_MARGIN or 0)
  local combinedWidth = width + supplyWidth
  local textWidth = footer.slotCount:GetStringWidth()
  local iconWidth = FOOTER_ICON_SIZE + FOOTER_ICON_GAP
  local slotWidth = textWidth + iconWidth
  local scale
  local iconScale = 1
  if supplyWidth > 0 then
    -- Keep the slot text and the supply text at the same effective size when the footer is crowded.
    scale = math.min(1, math.max(0.01, available / (combinedWidth + slotWidth)))
    footer.slotCount:SetFont(footer.slotFont, footer.slotFontSize * scale, footer.slotFontFlags)
    iconScale = scale
  else
    if combinedWidth + slotWidth > available and textWidth > 0 then
      local fontSize = math.max(math.min(7, footer.slotFontSize),
        math.floor(footer.slotFontSize * (available - combinedWidth - iconWidth) / textWidth))
      footer.slotCount:SetFont(footer.slotFont, fontSize, footer.slotFontFlags)
    end
    slotWidth = footer.slotCount:GetStringWidth() + iconWidth
    scale = math.min(1, math.max(0.01, (available - slotWidth) / combinedWidth))
  end
  footer.slotIcon:SetSize(FOOTER_ICON_SIZE * iconScale, FOOTER_ICON_SIZE * iconScale)
  footer.slotIcon:ClearAllPoints()
  footer.slotIcon:SetPoint("LEFT", footer.slotCount, "RIGHT", FOOTER_ICON_GAP * iconScale, 0)
  slotWidth = footer.slotCount:GetStringWidth() + iconWidth * iconScale
  footer.balanceContents:SetWidth(width)
  footer.balanceContents:SetScale(scale)
  footer.balances:SetWidth(width * scale)
  footer.supplyFrame:SetScale(scale)
  footer.supplies:SetWidth(math.max(1, supplyWidth * scale))
  footer.slotHover:SetWidth(slotWidth)
  if GameTooltip:IsOwned(footer.slotHover) then showSlotTooltip(footer.slotHover) end
end

--- Populate the native filters dropdown or open its legacy menu.
---@param anchor table Filters dropdown.
---@param root table|nil Modern menu description, absent for the legacy menu.
---@param log table|nil Ledger owner; defaults to the Listview Bag.
local function openFiltersMenu(anchor, root, log)
  local data = log and Self.db.char.inventoryLog
  local bag = data and { flagFilters = data.actions, bindingFilters = data.bindings, categoryFilters = data.categories }
    or settings()
  local statuses = log and log.ACTIONS or ITEM_STATUSES
  --- Refresh the owning view without sharing its filter state with the other window.
  local function refresh()
    if log then log:Refresh() else updateFiltersLabel(); renderRows() end
  end
  --- Set every visible filter without changing recording preferences or other settings.
  ---@param checked boolean Whether to select every visible filter.
  local function setAll(checked)
    if not log then bag.flagFilters.unflagged = checked end
    for _, status in ipairs(statuses) do bag.flagFilters[status.id] = checked end
    for _, binding in ipairs(BINDING_FILTERS) do
      if not binding.retailOnly or isRetail() then bag.bindingFilters[binding.id] = checked end
    end
    for _, category in ipairs(log and INVENTORY_LOG_CATEGORIES or ITEM_CATEGORIES) do
      bag.categoryFilters[category.id] = checked
    end
    refresh()
  end
  --- Enable every visible filter.
  local function checkAll()
    setAll(true)
  end
  --- Uncheck every visible filter.
  local function uncheckAll()
    setAll(false)
  end
  --- Toggle a filter and refresh the displayed rows.
  ---@param filters table Saved filter values.
  ---@param key string Filter key.
  local function toggle(filters, key)
    filters[key] = filters[key] == false
    refresh()
  end
  if root then
    local checkAllButton = root:CreateButton("Show All", checkAll)
    checkAllButton:SetResponse(MenuResponse.Refresh)
    root:CreateButton("Uncheck All", uncheckAll):SetResponse(MenuResponse.Refresh)
    root:CreateTitle(log and "Actions" or "Flags")
    if not log then
      root:CreateCheckbox("Unflagged", function() return bag.flagFilters.unflagged ~= false end,
        function() toggle(bag.flagFilters, "unflagged") end)
    end
    for _, entry in ipairs(statuses) do
      local status = entry
      root:CreateCheckbox(status.name, function() return bag.flagFilters[status.id] ~= false end,
        function() toggle(bag.flagFilters, status.id) end)
    end
    root:CreateDivider()
    root:CreateTitle("Binding")
    for _, entry in ipairs(BINDING_FILTERS) do
      local binding = entry
      if not binding.retailOnly or isRetail() then
        root:CreateCheckbox(binding.name, function() return bag.bindingFilters[binding.id] ~= false end,
          function() toggle(bag.bindingFilters, binding.id) end)
      end
    end
    root:CreateDivider()
    root:CreateTitle("Categories")
    for _, entry in ipairs(log and INVENTORY_LOG_CATEGORIES or ITEM_CATEGORIES) do
      local category = entry
      root:CreateCheckbox(category.name, function() return bag.categoryFilters[category.id] ~= false end,
        function() toggle(bag.categoryFilters, category.id) end)
    end
  else
    local menu = {
      { text = "Show All", notCheckable = true, keepShownOnClick = true, func = checkAll },
      { text = "Uncheck All", notCheckable = true, keepShownOnClick = true, func = uncheckAll },
    }
    menu[#menu + 1] = { text = log and "Actions" or "Flags", isTitle = true, notCheckable = true }
    if not log then
      menu[#menu + 1] = { text = "Unflagged", isNotRadio = true, keepShownOnClick = true,
        checked = function() return bag.flagFilters.unflagged ~= false end,
        func = function() toggle(bag.flagFilters, "unflagged") end }
    end
    for _, entry in ipairs(statuses) do
      local status = entry
      menu[#menu + 1] = { text = status.name, isNotRadio = true, keepShownOnClick = true,
        checked = function() return bag.flagFilters[status.id] ~= false end,
        func = function() toggle(bag.flagFilters, status.id) end }
    end
    menu[#menu + 1] = { text = "Binding", isTitle = true, notCheckable = true }
    for _, entry in ipairs(BINDING_FILTERS) do
      local binding = entry
      if not binding.retailOnly or isRetail() then
        menu[#menu + 1] = { text = binding.name, isNotRadio = true, keepShownOnClick = true,
          checked = function() return bag.bindingFilters[binding.id] ~= false end,
          func = function() toggle(bag.bindingFilters, binding.id) end }
      end
    end
    menu[#menu + 1] = { text = "Categories", isTitle = true, notCheckable = true }
    for _, entry in ipairs(log and INVENTORY_LOG_CATEGORIES or ITEM_CATEGORIES) do
      local category = entry
      menu[#menu + 1] = { text = category.name, isNotRadio = true, keepShownOnClick = true,
        checked = function() return bag.categoryFilters[category.id] ~= false end,
        func = function() toggle(bag.categoryFilters, category.id) end }
    end
    local owner = log or module
    if not owner.filtersMenu then
      owner.filtersMenu = CreateFrame("Frame", log and "SlackHacksInventoryLogFiltersMenu"
        or "SlackHacksListviewBagFiltersMenu", UIParent, "UIDropDownMenuTemplate")
    end
    EasyMenu(menu, owner.filtersMenu, "cursor", 0, 0, "MENU")
  end
end

--- Reuse the bag's filter presentation for the ledger without sharing saved selections.
---@param anchor table Filter dropdown.
---@param root table|nil Modern menu root.
---@param log table Inventory Log module.
function module:OpenInventoryLogFilters(anchor, root, log)
  openFiltersMenu(anchor, root, log)
end

--- Update view controls and the space available to the search box.
local function updateViewControls()
  if not footer then return end
  local view = selectedView()
  local label = VIEWS[1].name
  for _, entry in ipairs(VIEWS) do
    if entry.id == view then label = entry.name; break end
  end
  if footer.viewsButton.legacy then UIDropDownMenu_SetText(footer.viewsButton, label)
  else footer.viewsButton:OverrideText(label) end
  footer.gearFiltersButton:SetShown(view == "gear")
  local showAuctionRefresh = view == "selling"
    and not (Self.ListviewBagAuction and Self.ListviewBagAuction.HasAuctionator())
  footer.auctionRefresh:SetShown(showAuctionRefresh)
  footer.auctionRefresh:SetEnabled(auctionOpen)
  footer.quickSell:SetShown(view == "selling")
  footer.quickSell:SetEnabled(auctionOpen)
  footer.quickSell:ClearAllPoints()
  footer.quickSell:SetPoint("RIGHT", showAuctionRefresh and footer.auctionRefresh or footer.viewsButton, "LEFT", -4, 0)
  if searchBox then searchBox:SetWidth(view == "gear" and 90 or 180) end
end

--- Select a view without modifying the default column order or existing filters.
---@param view string View identifier.
---@param temporary boolean|nil Whether to leave the saved view unchanged.
local function selectView(view, temporary)
  if auctionOpen and (view ~= "selling" or not temporary) then return end
  if temporary then temporaryView = view else temporaryView = nil; settings().view = view end
  sortColumn = nil
  sortAscending = true
  updateViewControls()
  renderRows()
  if Self.ListviewBagAuction then Self.ListviewBagAuction.Cancel() end
end

--- Populate the native view selector or its legacy equivalent.
---@param anchor table Dropdown frame.
---@param root table|nil Modern menu description.
local function openViewsMenu(anchor, root)
  if root then
    for _, entry in ipairs(VIEWS) do
      local view = entry
      local radio = root:CreateRadio(view.name, function() return selectedView() == view.id end,
        function() selectView(view.id) end)
      if radio and radio.SetEnabled then radio:SetEnabled(not auctionOpen or view.id == "selling") end
    end
  else
    local menu = {}
    for _, entry in ipairs(VIEWS) do
      local view = entry
      menu[#menu + 1] = { text = view.name, checked = function() return selectedView() == view.id end,
        func = function() selectView(view.id) end, disabled = auctionOpen and view.id ~= "selling" }
    end
    if not module.viewsMenu then
      module.viewsMenu = CreateFrame("Frame", "SlackHacksListviewBagViewsMenu", UIParent, "UIDropDownMenuTemplate")
    end
    EasyMenu(menu, module.viewsMenu, "cursor", 0, 0, "MENU")
  end
end

--- Populate the Gear view's grouped filters.
---@param anchor table Dropdown frame.
---@param root table|nil Modern menu description.
local function openGearFiltersMenu(anchor, root)
  local filters = gearFilters()
  local groups = gear.FilterChoices(EQUIPMENT_SLOTS)
  --- Restore all gear filters.
  local function showAll()
    filters.types, filters.slots, filters.stats = {}, {}, {}
    filters.downgradeOnly = false
    renderRows()
  end
  --- Uncheck all available gear filters.
  local function uncheckAll()
    for _, group in ipairs(groups) do
      for _, choice in ipairs(group.entries) do
        for _, key in ipairs(choice.keys) do filters[group.key][key] = false end
      end
    end
    filters.downgradeOnly = false
    renderRows()
  end
  --- Toggle a filter and refresh the view.
  ---@param group string Filter group.
  ---@param choice table Grouped filter identifiers.
  local function toggle(group, choice)
    local value
    if gear.ChoiceEnabled(filters[group], choice) then value = false end
    for _, key in ipairs(choice.keys) do filters[group][key] = value end
    renderRows()
  end
  --- Toggle the strict downgrade filter.
  local function toggleDowngrade()
    filters.downgradeOnly = not filters.downgradeOnly
    renderRows()
  end
  if root then
    root:CreateButton("Show All", showAll):SetResponse(MenuResponse.Refresh)
    root:CreateButton("Uncheck All", uncheckAll):SetResponse(MenuResponse.Refresh)
    root:CreateCheckbox("Downgrade Only", function() return filters.downgradeOnly end, toggleDowngrade)
    for _, entry in ipairs(groups) do
      local group = entry
      local submenu = root:CreateButton(group.name)
      if submenu.SetScrollMode then submenu:SetScrollMode(350) end
      for _, value in ipairs(group.entries) do
        local choice = value
        submenu:CreateCheckbox(choice.name, function() return gear.ChoiceEnabled(filters[group.key], choice) end,
          function() toggle(group.key, choice) end)
      end
    end
  else
    local menu = {
      { text = "Show All", notCheckable = true, keepShownOnClick = true, func = showAll },
      { text = "Uncheck All", notCheckable = true, keepShownOnClick = true, func = uncheckAll },
      { text = "Downgrade Only", isNotRadio = true, keepShownOnClick = true,
        checked = function() return filters.downgradeOnly end, func = toggleDowngrade },
    }
    for _, entry in ipairs(groups) do
      local group = entry
      local submenu = {}
      for _, value in ipairs(group.entries) do
        local choice = value
        submenu[#submenu + 1] = { text = choice.name, isNotRadio = true, keepShownOnClick = true,
          checked = function() return gear.ChoiceEnabled(filters[group.key], choice) end,
          func = function() toggle(group.key, choice) end }
      end
      menu[#menu + 1] = { text = group.name, notCheckable = true, hasArrow = true, menuList = submenu }
    end
    if not module.gearFiltersMenu then
      module.gearFiltersMenu = CreateFrame("Frame", "SlackHacksListviewBagGearFiltersMenu", UIParent, "UIDropDownMenuTemplate")
    end
    EasyMenu(menu, module.gearFiltersMenu, "cursor", 0, 0, "MENU")
  end
end

--- Refresh auction prices only on explicit request while the auction house is open.
updateAuctionView = function()
  local prices = Self.ListviewBagAuction
  if not prices then return end
  prices.Cancel()
  if selectedView() ~= "selling" or not auctionOpen or not frame or not frame:IsShown() then return end
  if prices.HasAuctionator() then renderRows(); return end
  local items = {}
  for _, group in ipairs(collectGroups()) do
    local entry = group.entries[1]
    if entry and group.hyperlink and not group.isBound and not group.accountBound then
      items[#items + 1] = { link = group.hyperlink, bagID = entry.bagID, slot = entry.slot }
    end
  end
  prices.Start(items, renderRows)
end

--- Start Quick Sell for every currently flagged, eligible Auction stack.
local function quickSellAuctionItems()
  local prices = Self.ListviewBagAuction
  if not prices or selectedView() ~= "selling" or not auctionOpen or not frame or not frame:IsShown() then return end
  if prices.IsQuickSellBusy and prices.IsQuickSellBusy() then
    prices.QuickSell(nil, renderRows)
    return
  end
  local bag = settings()
  local items, planned = {}, {}
  for _, group in ipairs(collectGroups()) do
    local key = group.statusKey
    local flagged = bag.auctionItems[key] ~= nil or bag.auctionItemsOnce[key] ~= nil
    if flagged and type(bag.auctionItemsOnce[key]) == "table" and bag.auctionItemsOnce[key].uncertain then
      prn("An Auction Once post could not be confirmed; check your auctions and flag the item again.")
    elseif flagged and not bankDeposit.ValidAmount(bag.auctionItemsOnce[key]) then
      prn("An Auction Once flag has an invalid quantity; select its quantity again.")
    elseif flagged and filterAuctionEntries(group) then
      for _, entry in ipairs(group.entries) do
        local itemKey, itemQuality = key, group.quality
        local once = bag.auctionItemsOnce[itemKey]
        local finite = type(once) == "table" and type(once.remaining) == "number"
        local available = finite and (planned[itemKey] or once.remaining) or entry.count
        local quantity = math.min(entry.count, available)
        if quantity > 0 then
          if finite then planned[itemKey] = available - quantity end
          items[#items + 1] = {
            link = group.hyperlink, itemID = group.itemID, name = group.itemName,
            bagID = entry.bagID, slot = entry.slot, count = entry.count, quantity = quantity,
            --- Recheck the flag and eligibility before staging or posting.
            ---@return boolean allowed Whether this stack may still be posted.
            canPost = function()
              local current = settings()
              return current == bag and (finite and current.auctionItemsOnce[itemKey] == once
                and not once.uncertain and once.remaining >= quantity or not finite
                and (current.auctionItems[itemKey] ~= nil or current.auctionItemsOnce[itemKey] ~= nil))
                and not isAuctionBlocked(itemKey, itemQuality, current)
            end,
            --- Capture the quota immediately before submission.
            ---@return number remaining Unfulfilled quantity.
            getRemaining = finite and function() return once.remaining end or nil,
            --- Persist the unresolved post until its inventory change is confirmed.
            onPending = finite and function() once.uncertain = true end or nil,
            --- Consume a confirmed post only if its quota was not replaced or edited.
            ---@param posted number Confirmed posted quantity.
            ---@param previous number Quantity at submission.
            onPosted = finite and function(posted, previous)
              if bag.auctionItemsOnce[itemKey] ~= once or once.remaining ~= previous then
                if bag.auctionItemsOnce[itemKey] == once then once.uncertain = true end
                prn("An Auction Once flag changed during posting; check its remaining quantity.")
                return
              end
              once.uncertain = nil
              once.remaining = once.remaining - posted
              if once.remaining <= 0 then bag.auctionItemsOnce[itemKey] = nil end
            end or nil,
            --- Block retries after an unconfirmed post.
            onUnconfirmed = finite and function()
              if bag.auctionItemsOnce[itemKey] == once then once.uncertain = true end
              prn("An Auction Once post could not be confirmed; check your auctions and flag the item again.")
            end or nil,
          }
        end
      end
    end
  end
  prices.QuickSell(items, renderRows)
end

--- Create the window footer and its filter controls.
local function createFooter()
  footer = CreateFrame("Frame", nil, content)
  footer:SetHeight(20)
  footer:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 8, 8)
  footer:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -8, 8)

  -- Same tiled background bar as the column header (and Blizzard's own ColumnDisplayTemplate), so the
  -- footer reads as a matching bar rather than plain floating text.
  footer.Bg = footer:CreateTexture(nil, "BACKGROUND")
  footer.Bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", true, true)
  footer.Bg:SetAllPoints()

  footer.slotCount = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  footer.slotCount:SetPoint("LEFT", footer, "LEFT", 4, 0)
  footer.slotFont, footer.slotFontSize, footer.slotFontFlags = footer.slotCount:GetFont()
  footer.slotIcon = CreateFrame("Button", nil, footer)
  Self.InventoryLog:ConfigureButton(footer.slotIcon)

  footer.slotHover = CreateFrame("Frame", nil, footer)
  footer.slotHover:SetPoint("LEFT", footer.slotCount, "LEFT")
  footer.slotHover:SetHeight(20)
  footer.slotHover:EnableMouse(true)
  footer.slotHover:SetScript("OnEnter", showSlotTooltip)
  footer.slotHover:SetScript("OnLeave", GameTooltip_Hide)
  -- Capacity hover includes the icon's space; put the ledger button above that mouse region.
  footer.slotIcon:SetFrameLevel(footer.slotHover:GetFrameLevel() + 1)

  footer.balances = CreateFrame("Frame", nil, footer)
  footer.balances:SetSize(168, 20)
  footer.balances:SetPoint("BOTTOMRIGHT", footer, "BOTTOMRIGHT", -4, 0)

  footer.balanceContents = CreateFrame("Frame", nil, footer.balances)
  footer.balanceContents:SetSize(168, 20)
  footer.balanceContents:SetPoint("RIGHT", footer.balances, "RIGHT")

  footer.moneyFrame = CreateFrame("Frame", "SlackHacksListviewBagMoneyFrame", footer.balanceContents, "ContainerMoneyFrameTemplate")
  footer.moneyFrame:SetSize(168, 16)
  footer.moneyFrame:SetPoint("RIGHT", footer.balanceContents, "RIGHT", 0, 0)
  MoneyFrame_SetMaxDisplayWidth(footer.moneyFrame, 168)

  if MenuUtil and MenuUtil.CreateContextMenu then
    footer.filtersButton = CreateFrame("DropdownButton", "SlackHacksListviewBagFiltersButton", content, "WowStyle1DropdownTemplate")
    footer.filtersButton:SetWidth(130)
    footer.filtersButton:SetupMenu(openFiltersMenu)
  else
    footer.filtersButton = CreateFrame("Frame", "SlackHacksListviewBagFiltersButton", content, "UIDropDownMenuTemplate")
    footer.filtersButton.legacy = true
    UIDropDownMenu_SetWidth(footer.filtersButton, 130)
    _G[footer.filtersButton:GetName() .. "Button"]:SetScript("OnClick", function()
      openFiltersMenu(footer.filtersButton)
    end)
  end
  footer.filtersButton:SetFrameLevel(content:GetFrameLevel() + 1)
  footer.filtersButton:SetPoint("RIGHT", content.openBagsButton, "LEFT", -4, 0)
  updateFiltersLabel()

  if MenuUtil and MenuUtil.CreateContextMenu then
    footer.viewsButton = CreateFrame("DropdownButton", "SlackHacksListviewBagViewsButton", content, "WowStyle1DropdownTemplate")
    footer.viewsButton:SetWidth(115)
    footer.viewsButton:SetupMenu(openViewsMenu)
    footer.gearFiltersButton = CreateFrame("DropdownButton", "SlackHacksListviewBagGearFiltersButton", content, "WowStyle1DropdownTemplate")
    footer.gearFiltersButton:SetWidth(110)
    footer.gearFiltersButton:SetupMenu(openGearFiltersMenu)
    footer.gearFiltersButton:OverrideText("Gear Filters")
  else
    footer.viewsButton = CreateFrame("Frame", "SlackHacksListviewBagViewsButton", content, "UIDropDownMenuTemplate")
    footer.viewsButton.legacy = true
    UIDropDownMenu_SetWidth(footer.viewsButton, 115)
    _G[footer.viewsButton:GetName() .. "Button"]:SetScript("OnClick", function() openViewsMenu(footer.viewsButton) end)
    footer.gearFiltersButton = CreateFrame("Frame", "SlackHacksListviewBagGearFiltersButton", content, "UIDropDownMenuTemplate")
    footer.gearFiltersButton.legacy = true
    UIDropDownMenu_SetWidth(footer.gearFiltersButton, 110)
    UIDropDownMenu_SetText(footer.gearFiltersButton, "Gear Filters")
    _G[footer.gearFiltersButton:GetName() .. "Button"]:SetScript("OnClick", function() openGearFiltersMenu(footer.gearFiltersButton) end)
  end
  footer.viewsButton:SetFrameLevel(content:GetFrameLevel() + 1)
  footer.viewsButton:SetPoint("RIGHT", footer.filtersButton, "LEFT", -4, 0)
  footer.gearFiltersButton:SetFrameLevel(content:GetFrameLevel() + 1)
  footer.gearFiltersButton:SetPoint("RIGHT", footer.viewsButton, "LEFT", -4, 0)
  footer.auctionRefresh = CreateFrame("Button", "SlackHacksListviewBagAuctionRefresh", content)
  footer.auctionRefresh:SetSize(14, 14)
  footer.auctionRefresh:SetPoint("RIGHT", footer.viewsButton, "LEFT", -4, 0)
  footer.auctionRefresh:SetNormalTexture("Interface\\Buttons\\UI-RefreshButton")
  footer.auctionRefresh:SetDisabledTexture("Interface\\Buttons\\UI-RefreshButton")
  footer.auctionRefresh:GetDisabledTexture():SetDesaturated(true)
  footer.auctionRefresh:GetDisabledTexture():SetVertexColor(0.5, 0.5, 0.5)
  footer.auctionRefresh:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  footer.auctionRefresh:SetMotionScriptsWhileDisabled(true)
  footer.auctionRefresh:SetScript("OnClick", updateAuctionView)
  footer.auctionRefresh:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Refresh Auction Prices")
    local hint = not auctionOpen and "Open the Auction House to refresh prices."
      or "Check auction prices for items in your bags."
    GameTooltip:AddLine(hint, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  footer.auctionRefresh:SetScript("OnLeave", GameTooltip_Hide)
  footer.quickSell = CreateFrame("Button", "SlackHacksListviewBagQuickSell", content)
  footer.quickSell:SetSize(16, 16)
  footer.quickSell:SetNormalTexture("Interface\\Minimap\\Tracking\\Auctioneer")
  footer.quickSell:SetDisabledTexture("Interface\\Minimap\\Tracking\\Auctioneer")
  footer.quickSell:GetDisabledTexture():SetDesaturated(true)
  footer.quickSell:GetDisabledTexture():SetVertexColor(0.5, 0.5, 0.5)
  footer.quickSell:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  footer.quickSell:SetMotionScriptsWhileDisabled(true)
  footer.quickSell:SetScript("OnClick", quickSellAuctionItems)
  footer.quickSell:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Quick Sell")
    GameTooltip:AddLine("Auto-sell Auction flagged items for the default value the Auction House assigns it.", 1, 1, 1, true)
    GameTooltip:AddLine("Blizzard requires a click for each posting; click again or use Post Next for each item.",
      0.6, 0.6, 0.6, true)
    if not auctionOpen then
      GameTooltip:AddLine("Open the Auction House to use Quick Sell.", 1, 0.8, 0.2, true)
    end
    GameTooltip:Show()
  end)
  footer.quickSell:SetScript("OnLeave", GameTooltip_Hide)
  updateViewControls()

  if C_AddOns and C_AddOns.LoadAddOn then
    C_AddOns.LoadAddOn("Blizzard_TokenUI")
  else
    UIParentLoadAddOn("Blizzard_TokenUI")
  end
  footer.tokenFrame = CreateFrame("Frame", nil, footer.balanceContents, "BackpackTokenFrameTemplate")
  footer.tokenFrame:SetIsCombinedInventory(true)
  footer.tokenFrame.GetMaxTokensWatched = function() return 3 end
  local nativeAnchorTokens = footer.tokenFrame.UpdateTokenAnchoring
  --- Size the frame before Blizzard positions its native currency buttons.
  ---@param self table Watched currency frame.
  footer.tokenFrame.UpdateTokenAnchoring = function(self)
    resizeCurrencyFrame(self)
    nativeAnchorTokens(self)
  end
  footer.tokenFrame:SetWidth(150)
  footer.tokenFrame:SetPoint("RIGHT", footer.moneyFrame, "LEFT", -4, 0)

  footer.crestFrame = CreateFrame("Frame", nil, footer.balanceContents, "BackpackTokenFrameTemplate")
  footer.crestFrame:SetIsCombinedInventory(true)
  footer.crestFrame.Update = updateCrestFrame
  footer.crestFrame:SetWidth(276)
  footer.crestFrame:SetPoint("RIGHT", footer.tokenFrame, "LEFT", -4, 0)
  footer.supplies = CreateFrame("Frame", nil, footer)
  footer.supplies:SetHeight(20)
  footer.supplies:SetPoint("LEFT", footer.slotIcon, "RIGHT", SUPPLY_MARGIN, 0)
  footer.supplyFrame = CreateFrame("Frame", nil, footer.supplies)
  footer.supplyFrame:SetPoint("LEFT", footer.supplies, "LEFT")
  footer.supplyFrame.buttons = {}
  footer.supplyFrame:SetHeight(20)
end

--=====================================================================
-- Toggling the list view vs. the default bag windows
--=====================================================================

--- Visit native bag frames, including frames Blizzard creates after addon initialization.
---@param callback function Receives each native bag frame.
local function forEachDefaultBagFrame(callback)
  for name, obj in pairs(_G) do
    if type(name) == "string" and type(obj) == "table" and obj.IsShown
        and (name == "ContainerFrameCombinedBags" or name:match("^ContainerFrame%d+$")) then
      callback(obj)
    end
  end
end

-- Calling CloseAllBags/OpenAllBags/ToggleAllBags from addon code makes Blizzard reinitialize its pooled
-- bag item buttons while tainted, which later blames SlackHacks for UseContainerItem in the default bags.
-- Like Sorted, the default bag frames are instead reparented under a hidden frame; Blizzard still opens
-- and closes them itself, they just aren't visible while the list view is active.
local suppressedBagsParent = CreateFrame("Frame", nil, UIParent)
suppressedBagsParent:SetAllPoints()
suppressedBagsParent:Hide()
local originalBagParents = {}

--- Hide native bag frames without invoking Blizzard's protected bag functions.
local function hideDefaultBags()
  --- Preserve the parent of each native frame before suppressing it.
  ---@param defaultFrame table Native bag frame.
  forEachDefaultBagFrame(function(defaultFrame)
    if defaultFrame:GetParent() ~= suppressedBagsParent then
      originalBagParents[defaultFrame] = defaultFrame:GetParent()
      defaultFrame:SetParent(suppressedBagsParent)
    end
  end)
end

--- Restore only frames previously hidden by this module.
local function showDefaultBags()
  -- BAG_OPEN can fire once per bag; searching all globals on every event stalls native opens.
  for defaultFrame, parent in pairs(originalBagParents) do
    defaultFrame:SetParent(parent)
    originalBagParents[defaultFrame] = nil
  end
end

local openingDefaultBags = false
local function openDefaultBagsTemporarily()
  frame:Hide()
  showDefaultBags()
  openingDefaultBags = true
  local success, message = pcall(function()
    for _, bagID in ipairs(bagIDs()) do
      OpenBag(bagID)
    end
  end)
  openingDefaultBags = false
  if not success then error(message, 0) end
end

--- Switch the menu's replacement mode by updating the opening preferences together.
---@param show boolean Whether to enable replacement opening.
local function setShowListviewBag(show)
  local bag = settings()
  bag.interactions.all, bag.clicks.all = show, show
  bag.bagBindings.backpack, bag.bagBindings.allBags = show, show
  if not show then
    for _, key in ipairs({ "vendor", "bank", "auction", "mail" }) do bag.interactions[key] = false end
    for _, key in ipairs({ "backpack", "reagent", "specialty" }) do bag.clicks[key] = false end
  end
  if show then
    hideDefaultBags()
    module:UpdateListViewBindings()
    frame:Show()
  else
    frame:Hide()
    module:UpdateListViewBindings()
    showDefaultBags()
  end
end

--- Switch between the list view and Blizzard's default bags.
---@param show boolean Whether the list view replaces the default bags.
function module:SetShowListviewBag(show)
  if not isModuleEnabled() then return end
  setShowListviewBag(show)
end

--- Switch to replacement bags, asking before enabling a disabled Listview Bag module.
function module:RequestShowListviewBag()
  --- Enable the module and show the replacement view without changing unrelated settings.
  local function switch()
    local config = settings()
    config.enabled = true
    if not module:IsEnabled() then module:Enable() end
    setShowListviewBag(true)
    local registry = LibStub("AceConfigRegistry-3.0", true)
    if registry then registry:NotifyChange("SlackHacks") end
  end
  if isModuleEnabled() then switch(); return end
  local id = "SLACKHACKS_ENABLE_LISTVIEW_BAG"
  StaticPopupDialogs[id] = {
    text = "Listview Bag is disabled. Enable the module and switch to Listview Bag?",
    button1 = YES,
    button2 = NO,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    --- Apply only to the profile and bag settings for which confirmation was requested.
    ---@param _ table Confirmation dialog.
    ---@param data table Captured profile and settings.
    OnAccept = function(_, data)
      if db.profile ~= data.profile or settings() ~= data.settings then
        prn("The profile changed; Listview Bag was not enabled or opened.")
        return
      end
      switch()
    end,
  }
  if not StaticPopup_Show(id, nil, nil, { profile = db.profile, settings = settings() }) then
    prn("The Listview Bag enable confirmation could not be shown; the bag view was not changed.")
  end
end

--- Set automatic bank depositing and deposit immediately if the bank is open.
---@param enabled boolean Whether to automatically deposit Bank-flagged items.
function module:SetAutoDepositBankItems(enabled)
  settings().autoDepositBankItems = enabled
  if enabled and BankFrame and BankFrame:IsShown() then
    self:DepositBankFlaggedItems()
  end
  local registry = LibStub("AceConfigRegistry-3.0", true)
  if registry then registry:NotifyChange("SlackHacks") end
end

--- Set automatic junk selling and offer to disable Blizzard's separate grey-item option.
---@param enabled boolean Whether to automatically sell unprotected junk.
function module:SetAutoSellJunk(enabled)
  local profile = db.profile
  local bag = settings()
  local wasEnabled = bag.autoSellMarkedItems
  bag.autoSellMarkedItems = enabled
  if wasEnabled and not enabled and profile.inventory.autoSellGreyItems then
    StaticPopupDialogs.SLACKHACKS_DISABLE_AUTO_SELL_GREYS = {
      text = "Also disable Auto-Sell ALL Grey Items? Otherwise Blizzard will sell every grey item, including protected items.",
      button1 = YES,
      button2 = NO,
      timeout = 0,
      whileDead = true,
      hideOnEscape = true,
      OnAccept = function(_, data)
        if db.profile ~= data or data.listviewBag.autoSellMarkedItems then
          prn("The profile or auto-sell setting changed; Auto-Sell ALL Grey Items was not changed.")
          return
        end
        data.inventory.autoSellGreyItems = false
        local registry = LibStub("AceConfigRegistry-3.0", true)
        if registry then registry:NotifyChange("SlackHacks") end
      end,
    }
    if not StaticPopup_Show("SLACKHACKS_DISABLE_AUTO_SELL_GREYS", nil, nil, profile) then
      prn("Auto-Sell ALL Grey Items is still enabled and will sell protected grey items.")
    end
  end
  local registry = LibStub("AceConfigRegistry-3.0", true)
  if registry then registry:NotifyChange("SlackHacks") end
end

--- Open the shared list-view bag settings menu from its portrait or cog.
---@param anchor table Portrait or cog button.
local function openBagSettingsMenu(anchor)
  if not isModuleEnabled() then return end
  GameTooltip:Hide()
  --- Permanently switch to Blizzard's bags.
  local function switchToDefault()
    if isModuleEnabled() then setShowListviewBag(false) end
  end
  --- Report whether automatic junk selling is enabled.
  ---@return boolean enabled Whether automatic junk selling is enabled.
  local function autoSell() return settings().autoSellMarkedItems end
  --- Toggle automatic junk selling.
  local function toggleAutoSell()
    if isModuleEnabled() then module:SetAutoSellJunk(not settings().autoSellMarkedItems) end
  end
  --- Report whether automatic bank depositing is enabled.
  ---@return boolean enabled Whether automatic bank depositing is enabled.
  local function autoDeposit() return settings().autoDepositBankItems end
  --- Toggle automatic depositing of Bank-flagged items.
  local function toggleAutoDeposit()
    if isModuleEnabled() then module:SetAutoDepositBankItems(not settings().autoDepositBankItems) end
  end
  --- Open the Listview Bag options.
  local function openBagOptions()
    if isModuleEnabled() then openOptions("inventory", "listviewBag") end
  end
  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(anchor, function(_, root)
      root:CreateButton("Switch back to default bags", switchToDefault)
      root:CreateCheckbox("Auto-Deposit Bank Items", autoDeposit, toggleAutoDeposit)
      root:CreateCheckbox("Auto-Sell Junk", autoSell, toggleAutoSell)
      Self.InventoryLog:AddMenu(root)
      root:CreateButton("Open Settings", openBagOptions)
    end)
  else
    local menu = {
      { text = "Switch back to default bags", notCheckable = true, func = switchToDefault },
    }
    menu[#menu + 1] = { text = "Auto-Deposit Bank Items", isNotRadio = true, keepShownOnClick = true,
      checked = autoDeposit, func = toggleAutoDeposit }
    menu[#menu + 1] = { text = "Auto-Sell Junk", isNotRadio = true, keepShownOnClick = true,
      checked = autoSell, func = toggleAutoSell }
    Self.InventoryLog:AddMenu(nil, menu)
    menu[#menu + 1] = { text = "Open Settings", notCheckable = true, func = openBagOptions }
    if not module.bagSettingsMenu then
      module.bagSettingsMenu = CreateFrame("Frame", "SlackHacksListviewBagSettingsMenu", UIParent, "UIDropDownMenuTemplate")
    end
    EasyMenu(menu, module.bagSettingsMenu, "cursor", 0, 0, "MENU")
  end
end

-- Keep related opening state together because this module is close to Lua's local-variable limit.
local bagOpening = { hookedButtons = {} }
--- Coalesce expensive bag work until after an interaction or loot window can be displayed.
function bagOpening.deferRendering()
  if junk.deferInteractionWork then return end
  junk.deferInteractionWork = true
  local generation = bagOpening.renderGeneration or 0
  C_Timer.After(0.1, function()
    if generation ~= (bagOpening.renderGeneration or 0) then return end
    junk.deferInteractionWork = nil
    if not isModuleEnabled() then return end
    if bagOpening.reconcilePending then
      bagOpening.reconcilePending, bagOpening.refreshPending = nil, nil
      module:OnBagUpdateDelayed()
    elseif bagOpening.refreshPending then
      bagOpening.refreshPending = nil
      module:Refresh()
    else
      renderRows()
      if frame and frame:IsShown() then updateFooter() end
      updateMerchantJunkButton()
    end
  end)
end
--- Refresh native key overrides, deferring protected changes during combat.
local function updateListViewBindings()
  if not bagKeyBindingButton or InCombatLockdown() then return end
  local enabled = isModuleEnabled()
  local bindings = settings().bagBindings
  local backpack1, backpack2 = GetBindingKey("TOGGLEBACKPACK")
  local all1, all2 = GetBindingKey("OPENALLBAGS")
  -- Override updates can themselves fire UPDATE_BINDINGS; compare saved keys before rebuilding.
  local signature = table.concat({ tostring(enabled), tostring(bindings.backpack), tostring(bindings.allBags),
    backpack1 or "", backpack2 or "", all1 or "", all2 or "" }, "\031")
  if signature == bagOpening.bindingSignature then return end
  bagOpening.bindingSignature = signature
  ClearOverrideBindings(bagKeyBindingButton)
  if not enabled then return end
  for _, key in pairs({ bindings.backpack and backpack1, bindings.backpack and backpack2,
    bindings.allBags and all1, bindings.allBags and all2 }) do
    if key then
      SetOverrideBindingClick(bagKeyBindingButton, true, key, bagKeyBindingButton:GetName())
    end
  end
end

bagOpening.interactionOptions = {
  MERCHANT_SHOW = "vendor", BANKFRAME_OPENED = "bank", GUILDBANKFRAME_OPENED = "bank",
  AUCTION_HOUSE_SHOW = "auction", MAIL_SHOW = "mail",
}

--- Check whether a particular interaction opens the list view.
---@param event string Interaction event.
---@return boolean enabled Whether the interaction is selected.
function bagOpening.interactionEnabled(event)
  local choice = bagOpening.interactionOptions[event]
  local options = settings().interactions
  return options.all or choice ~= nil and options[choice] or false
end

--- Toggle the list view independently of the native bag binding overrides.
function module:ToggleListviewBag()
  if not isModuleEnabled() then
    prn("Enable Listview Bag before opening it.")
    return
  end
  if frame:IsShown() then frame:Hide() else hideDefaultBags(); frame:Show() end
end

--- Open the list view for a selected interaction.
---@param event string Interaction event.
function bagOpening.openForInteraction(event)
  if bagOpening.interactionEnabled(event) then hideDefaultBags(); frame:Show() end
end

local bagMenuHooksInstalled = false
local function installBagMenuOptions()
  if bagMenuHooksInstalled or not Menu or not Menu.ModifyMenu then return end
  bagMenuHooksInstalled = true
  for _, menuTag in ipairs({ "MENU_CONTAINER_FRAME", "MENU_CONTAINER_FRAME_COMBINED" }) do
    Menu.ModifyMenu(menuTag, function(_, rootDescription)
      rootDescription:CreateDivider()
      rootDescription:CreateTitle("|cffffd100SlackHacks|r")
      --- Ask before enabling replacement bags from Blizzard's menu.
      rootDescription:CreateButton("Switch to Listview Bag", function()
        module:RequestShowListviewBag()
      end)
      Self.InventoryLog:AddMenu(rootDescription)
    end)
  end
end

--- Handle Blizzard's interaction-owned all-bags opens, including interactions without individual controls.
function bagOpening.hookInteractionBagOpen()
  if bagOpening.interactionHookInstalled or not _G.OpenAllBags then return end
  bagOpening.interactionHookInstalled = true
  --- Distinguish frame-owned interaction opens from an ordinary all-bags shortcut.
  ---@param owner table|nil Frame requesting the bags.
  hooksecurefunc("OpenAllBags", function(owner)
    if not owner or openingDefaultBags or not isModuleEnabled() then return end
    local event
    if owner == MerchantFrame then event = "MERCHANT_SHOW"
    elseif owner == BankFrame or owner == GuildBankFrame then event = "BANKFRAME_OPENED"
    elseif owner == MailFrame then event = "MAIL_SHOW"
    elseif owner == AuctionHouseFrame or owner == AuctionFrame then event = "AUCTION_HOUSE_SHOW" end
    if settings().interactions.all or event and bagOpening.interactionEnabled(event) then
      bagOpening.deferRendering()
      hideDefaultBags()
      frame:Show()
    end
  end)
end

--- Restore native bags after Blizzard handles an unoverridden bag shortcut.
function bagOpening.hookNativeBagToggles()
  if bagOpening.nativeBagToggleHooksInstalled or not _G.ToggleAllBags or not _G.ToggleBackpack then return end
  bagOpening.nativeBagToggleHooksInstalled = true
  -- Native toggles can reuse a shown frame without firing BAG_OPEN, leaving it under the hidden parent.
  --- Restore the frames after Blizzard finishes its toggle.
  local function restoreNativeBags()
    if not openingDefaultBags and isModuleEnabled() then showDefaultBags() end
  end
  hooksecurefunc("ToggleAllBags", restoreNativeBags)
  hooksecurefunc("ToggleBackpack", restoreNativeBags)
end

--- Hook physical bag clicks, not the same native functions invoked by unoverridden keybindings.
function bagOpening.hookBagButtons()
  local buttons = { "MainMenuBarBackpackButton", "CharacterReagentBag0Slot" }
  for index = 0, 3 do buttons[#buttons + 1] = "CharacterBag" .. index .. "Slot" end
  for _, name in ipairs(buttons) do
    local button = _G[name]
    if button and not bagOpening.hookedButtons[button] then
      bagOpening.hookedButtons[button] = true
      local validClick = false
      --- Ignore item placement, modified clicks, and keybind-mode clicks.
      ---@param _ table Bag button.
      ---@param mouseButton string Mouse button.
      button:HookScript("OnMouseDown", function(_, mouseButton)
        validClick = mouseButton == "LeftButton" and not GetCursorInfo()
          and not IsModifiedClick() and not (KeybindFrames_InQuickKeybindMode and KeybindFrames_InQuickKeybindMode())
      end)
      --- Follow the preference for the clicked bag without intercepting other bags.
      ---@param self table Bag button.
      ---@param mouseButton string Mouse button.
      button:HookScript("OnClick", function(self, mouseButton)
        if mouseButton ~= "LeftButton" or not validClick then return end
        validClick = false
        if not isModuleEnabled() then return end
        local bagID = self.GetBagID and self:GetBagID()
        if bagID == nil then
          if name == "MainMenuBarBackpackButton" then bagID = 0
          elseif name == "CharacterReagentBag0Slot" then bagID = REAGENT_BAG_ID
          else bagID = 4 - tonumber(name:match("CharacterBag(%d)Slot")) end
        end
        local options = settings().clicks
        local _, family = C_Container.GetContainerNumFreeSlots(bagID)
        local selected = options.all or bagID == 0 and options.backpack
          or bagID == REAGENT_BAG_ID and options.reagent
          or bagID ~= 0 and bagID ~= REAGENT_BAG_ID and family and family % 8 ~= 0 and options.specialty
        if selected then module:ToggleListviewBag() else showDefaultBags() end
      end)
    end
  end
end

local function refreshFooter()
  if not junk.deferInteractionWork and frame and frame:IsShown() then
    updateFooter()
  end
end

--=====================================================================
-- Frame construction
--=====================================================================

--- Build the list-view bag window and its controls.
local function buildFrame()
  if frame then return end

  frame = CreateFrame("Frame", FRAME_NAME, UIParent)
  frame:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  frame:Hide()
  tinsert(UISpecialFrames, FRAME_NAME) -- lets Escape close it, like every other Blizzard panel

  -- Reuses Blizzard's own portrait-window chrome exactly (confirmed via wow-ui-source's
  -- SharedUIPanelTemplates.xml): a portrait-style border with a round icon in the top-left corner.
  frame.layoutType = "PortraitFrameTemplate"

  -- PortraitFrameTexturedBaseTemplate's own Bg/TopTileStreaks -- the same Rock tile + streak art used
  -- by ColumnDisplayTemplate below, so the window body and the column header bar match instead of
  -- clashing (a flat solid fill next to a tiled header looked mismatched).
  frame.Background = CreateFrame("Frame", nil, frame)
  frame.Background:SetFrameLevel(1) -- must stay below the NineSlice's hardcoded frameLevel of 500
  frame.Bg = frame.Background:CreateTexture(nil, "BACKGROUND")
  frame.Bg:SetTexture("Interface\\FrameGeneral\\UI-Background-Rock", true, true)
  frame.Bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 2, -21)
  frame.Bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)
  frame.TopTileStreaks = frame.Background:CreateTexture(nil, "BORDER")
  frame.TopTileStreaks:SetAtlas("_UI-Frame-TopTileStreaks", true)
  frame.TopTileStreaks:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -21)
  frame.TopTileStreaks:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -2, -21)

  frame.NineSlice = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
  frame.NineSlice:SetAllPoints()

  content = CreateFrame("Frame", nil, frame)
  content:SetAllPoints()
  content:SetFrameLevel(600) -- above the NineSlice border's hardcoded frameLevel of 500

  -- Blizzard's own PortraitContainer sits BELOW the NineSlice border (frame level base+400 vs.
  -- base+500) so the border's decorative ring art draws on top of/around the portrait icon instead of
  -- covering it -- a plain child of `content` (level 600) would render over the ring and hide it.
  local portraitContainer = CreateFrame("Frame", nil, frame)
  content.portrait = portraitContainer:CreateTexture(nil, "OVERLAY")
  content.portrait:SetSize(62, 62)
  content.portrait:SetPoint("TOPLEFT", frame, "TOPLEFT", -5, 7)
  content.portrait:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
  local portraitMask = portraitContainer:CreateMaskTexture()
  portraitMask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  portraitMask:SetAllPoints(content.portrait)
  content.portrait:AddMaskTexture(portraitMask)

  -- Invisible click target for the settings menu, above the border so it's always clickable; the actual
  -- portrait icon underneath (see portraitContainer above) is what's visually framed by the border ring.
  local portraitButton = CreateFrame("Button", nil, content)
  portraitButton:SetAllPoints(content.portrait)
  portraitButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  portraitButton:SetScript("OnClick", openBagSettingsMenu)
  portraitButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Bag Settings")
    GameTooltip:Show()
  end)
  portraitButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- Matches PortraitFrameBaseTemplate's own TitleContainer anchors/frame level exactly.
  content.title = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  content.title:SetPoint("TOP", content, "TOP", 0, -6)
  content.title:SetPoint("LEFT", content, "TOPLEFT", 58, 0)
  content.title:SetPoint("RIGHT", content, "TOPRIGHT", -24, 0)
  content.title:SetText((UnitName("player") or "Character") .. "'s Inventory")

  -- The whole top strip is a native move handle (StartMoving/StopMovingOrSizing), matching how every
  -- other Blizzard window is dragged. Starts right of the portrait icon so it doesn't steal clicks
  -- from the settings button sitting on top of that icon.
  local dragHandle = CreateFrame("Frame", nil, content)
  dragHandle:SetPoint("TOPLEFT", content, "TOPLEFT", 58, 0)
  dragHandle:SetPoint("TOPRIGHT", content, "TOPRIGHT", -28, 0)
  dragHandle:SetHeight(20)
  dragHandle:EnableMouse(true)
  frame:SetMovable(true)
  dragHandle:RegisterForDrag("LeftButton")
  dragHandle:SetScript("OnDragStart", function() frame:StartMoving() end)
  dragHandle:SetScript("OnDragStop", function()
    frame:StopMovingOrSizing()
    local point, _, relPoint, x, y = frame:GetPoint()
    settings().point = { point, relPoint, x, y }
  end)

  content.closeButton = CreateFrame("Button", nil, content, "UIPanelCloseButtonDefaultAnchors")
  content.closeButton:SetScript("OnClick", function() frame:Hide() end) -- just closes; doesn't change the view mode

  content.settingsButton = CreateFrame("Button", nil, content)
  content.settingsButton:SetSize(24, 24)
  content.settingsButton:SetPoint("TOPRIGHT", content, "TOPRIGHT", -8, -32)
  content.settingsButton:SetNormalAtlas("common-dropdown-a-button-settings-shadowless")
  content.settingsButton:SetPushedAtlas("common-dropdown-a-button-settings-pressed-shadowless")
  content.settingsButton:SetHighlightAtlas("common-dropdown-a-button-settings-hover-shadowless")
  -- The cog atlas has transparent padding, mostly below the artwork; enlarge and lower it to match the backpack.
  for _, texture in ipairs({ content.settingsButton:GetNormalTexture(), content.settingsButton:GetPushedTexture(),
    content.settingsButton:GetHighlightTexture() }) do
    texture:ClearAllPoints()
    texture:SetSize(33, 33)
    texture:SetPoint("CENTER", content.settingsButton, "CENTER", 0, -3)
  end
  content.settingsButton:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  content.settingsButton:SetScript("OnClick", openBagSettingsMenu)
  content.settingsButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Bag Settings")
    GameTooltip:Show()
  end)
  content.settingsButton:SetScript("OnLeave", GameTooltip_Hide)

  content.openBagsButton = CreateFrame("Button", nil, content)
  content.openBagsButton:SetSize(24, 24)
  content.openBagsButton:SetPoint("RIGHT", content.settingsButton, "LEFT", -4, 0)
  content.openBagsButton:SetNormalTexture("Interface\\Buttons\\Button-Backpack-Up")
  content.openBagsButton:SetPushedTexture("Interface\\Buttons\\Button-Backpack-Down")
  content.openBagsButton:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square")
  content.openBagsButton:SetScript("OnClick", function()
    if isModuleEnabled() then openDefaultBagsTemporarily() end
  end)
  content.openBagsButton:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Open Bags (Temporarily)")
    GameTooltip:AddLine("Show the Blizzard default bag temporarily. You can toggle it permanently in the cog menu.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  content.openBagsButton:SetScript("OnLeave", GameTooltip_Hide)

  bagKeyBindingButton = CreateFrame("Button", "SlackHacksListviewBagToggleButton", UIParent)
  bagKeyBindingButton:SetSize(1, 1)
  bagKeyBindingButton:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -10, 10)
  bagKeyBindingButton:SetAlpha(0)
  -- This frame survives module disable, so deferred combat-time cleanup still runs.
  bagKeyBindingButton:RegisterEvent("PLAYER_REGEN_ENABLED")
  --- Apply deferred override changes after combat.
  bagKeyBindingButton:SetScript("OnEvent", function() module:UpdateListViewBindings() end)
  --- Toggle the list for overridden native shortcuts.
  bagKeyBindingButton:SetScript("OnClick", function()
    if isModuleEnabled() then module:ToggleListviewBag() end
  end)

  searchBox = CreateFrame("EditBox", "SlackHacksListviewBagSearchBox", content, "BagSearchBoxTemplate")
  table.insert(ITEM_SEARCHBAR_LIST, searchBox:GetName())
  searchBox:SetSize(200, 20)
  searchBox:SetPoint("TOPLEFT", content, "TOPLEFT", 62, -32)

  -- Keep the native column buttons, but let the window's own header texture show behind them.
  -- Inset by COLLAPSE_WIDTH so its first column aligns with the row cells after the pinned expand cell.
  headerFrame = CreateFrame("Frame", nil, content, "ColumnDisplayTemplate")
  headerFrame:SetHeight(30)
  headerFrame:SetPoint("TOPLEFT", content, "TOPLEFT", 10 + COLLAPSE_WIDTH, -56)
  headerFrame:SetPoint("TOPRIGHT", content, "TOPRIGHT", -10, -56)
  headerFrame.Background:Hide()
  headerFrame.TopTileStreaks:Hide()
  headerFrame.sortingFunction = function(_, columnIndex)
    selectSortColumn(activeColumns()[columnIndex])
  end
  content.statusHeaderButton = CreateFrame("Button", nil, headerFrame, "ColumnDisplayButtonNoScriptsTemplate")
  content.statusHeaderButton:SetSize(24, 24)
  content.statusHeaderButton:SetPoint("BOTTOM", headerFrame, "BOTTOMRIGHT", -30, 1)
  content.statusHeaderButton:SetText(CreateAtlasMarkup("Flag-2", 14, 14))
  content.statusHeaderButton.sortIcon = content.statusHeaderButton:CreateTexture(nil, "OVERLAY")
  content.statusHeaderButton.sortIcon:SetTexture(SORT_ARROW_TEXTURE)
  content.statusHeaderButton.sortIcon:SetSize(8, 8)
  content.statusHeaderButton.sortIcon:SetPoint("LEFT", content.statusHeaderButton, "RIGHT", 0, 0)
  content.statusHeaderButton.sortIcon:Hide()
  content.statusHeaderButton:SetScript("OnClick", function() selectSortColumn("flag") end)

  -- Recessed marble list panel behind the rows, matching the guild roster's own InsetFrameTemplate look.
  local listInset = CreateFrame("Frame", nil, content, "InsetFrameTemplate")
  content.listInset = listInset
  listInset:SetPoint("TOPLEFT", headerFrame, "BOTTOMLEFT", -4 - COLLAPSE_WIDTH, 0)
  listInset:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -4, 30)

  scrollFrame = CreateFrame("ScrollFrame", nil, content, "UIPanelScrollFrameTemplate")
  scrollFrame:SetPoint("TOPLEFT", headerFrame, "BOTTOMLEFT", -COLLAPSE_WIDTH - 2, -4)
  scrollFrame:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -30, 34)

  scrollChild = CreateFrame("Frame", nil, scrollFrame)
  scrollChild:SetWidth(1) -- resized in layoutFrame()
  scrollFrame:SetScrollChild(scrollChild)

  createFooter()

  frame:SetScript("OnShow", function()
    layoutFrame()
    renderRows()
    if not junk.deferInteractionWork then updateFooter() end
    updateViewControls()
  end)
  frame:SetScript("OnHide", function()
    if Self.ListviewBagAuction then Self.ListviewBagAuction.Cancel() end
  end)

  if settings().point then
    local point, relPoint, x, y = unpack(settings().point)
    frame:ClearAllPoints()
    frame:SetPoint(point, UIParent, relPoint, x, y)
  end
end

layoutFrame = function()
  scrollChild:SetWidth(scrollFrame:GetWidth())
  layoutHeaders()
end

--=====================================================================
-- Selling marked "trash" items at a merchant
--=====================================================================

-- Mirrors sellGreyItems()'s existing pattern in Core.lua (C_Container.UseContainerItem at a merchant
-- sells the item) but drives off the player's own per-item/per-armor-piece "trash" flags instead of
-- quality.

--- Visit sellable marked items and, when requested, unprotected grey items.
-- Skip items without vendor value and locked items already being sold or otherwise in use.
---@param callback function|nil Called with bag ID and slot for each sellable item.
---@param includeGrey boolean|nil Whether to include unprotected grey items.
---@return number count Number of sellable slots found.
---@return number unavailable Number of slots whose item information is incomplete.
local function forEachSellableTrashSlot(callback, includeGrey)
  local count, unavailable = 0, 0
  for _, bagID in ipairs(bagIDs()) do
    for slot = 1, C_Container.GetContainerNumSlots(bagID) do
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      if info and info.itemID and not info.hasNoValue and not info.isLocked then
        local itemName, itemLink, quality, itemLevel
        if info.hyperlink then
          itemName, itemLink, quality, itemLevel = C_Item.GetItemInfo(info.hyperlink)
        end
        local itemQuality = info.quality or quality
        local level = info.hyperlink and C_Item.GetDetailedItemLevelInfo(info.hyperlink) or itemLevel
        -- An incomplete status key cannot reliably match a saved protection flag.
        if itemName and itemQuality ~= nil and level ~= nil then
          local upgradeTrack = getUpgradeTrack(bagID, slot)
          local baseKey = itemStatusKey(itemName, itemQuality, level, upgradeTrack, info.hyperlink)
          local _, _, accountBound = getBindInfo(bagID, slot, info.hyperlink)
          local eligible = auctionFlagEligibility(bagID, slot, info, accountBound)
          local bag = settings()
          local soulbound = info.isBound and not accountBound
          if eligible == nil and bag.auctionIneligibleOverrides[ineligibleStatusKey(baseKey, soulbound)] then
            unavailable = unavailable + 1
          else
            local key = effectiveStatusKey(baseKey, eligible, bag, soulbound)
            local grey = itemQuality == 0 and includeGrey and bag.protectedItems[key] == nil
            local marked, junkKey, oneTime
            if itemQuality ~= 0 then
              marked, junkKey, oneTime =
                isTrashItem(key, info.hyperlink, itemQuality, level, upgradeTrack)
            end
            marked = marked and not isProtectedItem(key)
            if grey or marked then
              count = count + 1
              if callback then callback(bagID, slot, junkKey, oneTime) end
            end
          end
        else
          unavailable = unavailable + 1
        end
      end
    end
  end
  return count, unavailable
end

--- Count copies of one exact Junk variant and report whether matching slots were fully resolved.
---@param variantKey string Exact item-variant key.
---@return number count Item quantity in the player's bags.
---@return boolean complete Whether all matching items had enough data to identify their variant.
junk.countVariantInBags = function(variantKey)
  local targetIdentity = variantKey:match("^[^\031]+\031([^\031]*)")
  local count, complete = 0, true
  for _, bagID in ipairs(bagIDs()) do
    for slot = 1, C_Container.GetContainerNumSlots(bagID) do
      local info = C_Container.GetContainerItemInfo(bagID, slot)
      if info and info.hyperlink and junk.identity(info.hyperlink) == targetIdentity then
        local itemName, _, quality, itemLevel = C_Item.GetItemInfo(info.hyperlink)
        quality = info.quality or quality
        local level = C_Item.GetDetailedItemLevelInfo(info.hyperlink) or itemLevel
        if itemName and quality ~= nil and level ~= nil then
          local track = getUpgradeTrack(bagID, slot)
          if junk.variantKey(info.hyperlink, quality, level, track) == variantKey then
            local baseKey = itemStatusKey(itemName, quality, level, track, info.hyperlink)
            local _, _, accountBound = getBindInfo(bagID, slot, info.hyperlink)
            local soulbound = info.isBound and not accountBound
            local eligible = auctionFlagEligibility(bagID, slot, info, accountBound)
            local bag = settings()
            if eligible == nil and bag.auctionIneligibleOverrides[ineligibleStatusKey(baseKey, soulbound)] then
              complete = false
            else
              local key = effectiveStatusKey(baseKey, eligible, bag, soulbound)
              if not isProtectedItem(key) then
                count = count + (info.stackCount or 1)
              end
            end
          end
        else
          complete = false
        end
      end
    end
  end
  return count, complete
end

--- Retry bag verification after the merchant has had time to update inventory.
---@param bag table Profile whose one-time Junk entries are being verified.
---@param sales table Variant keys mapped to their pre-sale quantities.
---@param attempt number Current retry index.
junk.verifyOneTimeSales = function(bag, sales, attempt)
  local delays = { 0.1, 0.2, 0.4, 0.8, 1.6 }
  if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
    prn("One-time Junk sales could not be verified; their marks remain in the list.")
    return
  end
  C_Timer.After(delays[attempt], function()
    if settings() ~= bag then return end
    local once = bag.trashItemsOnce or {}
    local remaining, removed = {}, false
    for key, before in pairs(sales) do
      if once[key] ~= nil then
        local after, complete = junk.countVariantInBags(key)
        if complete and before ~= nil and after == 0 then
          once[key] = nil
          removed = true
        else
          remaining[key] = before
        end
      end
    end
    if removed then
      renderRows()
      updateMerchantJunkButton()
      local registry = LibStub and LibStub("AceConfigRegistry-3.0", true)
      if registry then registry:NotifyChange("SlackHacks") end
    end
    if next(remaining) then
      if attempt < #delays then
        junk.verifyOneTimeSales(bag, remaining, attempt + 1)
      else
        prn("Some one-time Junk marks remain because the corresponding sales could not be verified.")
      end
    end
  end)
end

--- Extend the native junk button's enabled state to include sellable marked items.
updateMerchantJunkButton = function()
  if junk.deferInteractionWork then return end
  if not merchantOpen or not isModuleEnabled() or not _G.MerchantSellAllJunkButton
    or not C_MerchantFrame or not C_MerchantFrame.GetNumJunkItems then return end
  local bag = settings()
  local hasItems = C_MerchantFrame.GetNumJunkItems() > 0
    or (next(bag.trashItems) ~= nil or next(bag.trashItemsOnce) ~= nil) and forEachSellableTrashSlot() > 0
  MerchantSellAllJunkButton.Icon:SetDesaturated(not hasItems)
  MerchantSellAllJunkButton:SetEnabled(hasItems)
end

--- Sell marked items and optionally unprotected greys, then refresh the native button state.
---@param includeGrey boolean|nil Whether to sell unprotected grey items too.
sellMarkedTrashItems = function(includeGrey)
  if not isModuleEnabled() then return end
  local bag, sales = settings(), {}
  --- Sell a slot and capture the starting quantity for any one-time Junk mark.
  ---@param bagID number Container ID.
  ---@param slot number Container slot.
  ---@param junkKey string|nil Exact Junk key.
  ---@param oneTime boolean|nil Whether this mark should be cleared after sale.
  local function sellSlot(bagID, slot, junkKey, oneTime)
    if oneTime and sales[junkKey] == nil then
      local before, complete = junk.countVariantInBags(junkKey)
      sales[junkKey] = complete and before or false
    end
    C_Container.UseContainerItem(bagID, slot)
  end
  local _, unavailable = forEachSellableTrashSlot(sellSlot, includeGrey)
  if next(sales) then
    for key, before in pairs(sales) do
      if before == false then sales[key] = nil end
    end
    if next(sales) then junk.verifyOneTimeSales(bag, sales, 1) end
  end
  if unavailable > 0 then
    prn("Some item details are not loaded, so those items could not be checked for sale. Try again when they are available.")
  end
  updateMerchantJunkButton()
end

junk.merchantHooked = false
junk.sellingNativeGreys = false

--- Invoke Blizzard's grey-only sale without adding Listview Bag's marked items.
function module:SellBlizzardGreyItems()
  junk.sellingNativeGreys = true
  local ok, message = pcall(C_MerchantFrame.SellAllJunkItems)
  junk.sellingNativeGreys = false
  if not ok then error(message, 0) end
end

--- Hook Blizzard's merchant updates and its actual sale, including the stored confirmation callback.
local function hookMerchantJunkButton()
  if junk.merchantHooked or not _G.MerchantFrame_Update or not _G.MerchantSellAllJunkButton
    or not C_MerchantFrame or not C_MerchantFrame.SellAllJunkItems
    or not C_MerchantFrame.GetNumJunkItems then return end
  junk.merchantHooked = true
  hooksecurefunc("MerchantFrame_Update", updateMerchantJunkButton)
  -- Blizzard stores the original confirmation function in popup data, so hooking its global name
  -- misses confirmation. Hook the API it calls instead, after Blizzard has started its sale.
  hooksecurefunc(C_MerchantFrame, "SellAllJunkItems", function()
    if merchantOpen and isModuleEnabled() and not junk.sellingNativeGreys then
      sellMarkedTrashItems()
    end
  end)
end

--=====================================================================
-- Lifecycle
--=====================================================================

function module:OnInitialize()
  db.RegisterCallback(self, "OnProfileReset", "OnRecipientProfileReset")
  db.RegisterCallback(self, "OnProfileCopied", "OnRecipientProfileReset")
  db.RegisterCallback(self, "OnProfileDeleted", "OnRecipientProfileReset")
  bagOpening.hookBagButtons()
  bagOpening.hookInteractionBagOpen()
  bagOpening.hookNativeBagToggles()
  installBagMenuOptions()
  if not isModuleEnabled() then
    self:SetEnabledState(false)
  end
end

function module:OnEnable()
  if not isModuleEnabled() then
    self:SetEnabledState(false)
    return
  end
  installBagMenuOptions()
  bagOpening.hookBagButtons()
  bagOpening.hookInteractionBagOpen()
  bagOpening.hookNativeBagToggles()
  buildFrame()
  merchantOpen = MerchantFrame and MerchantFrame:IsShown() or false
  mailOpen = MailFrame and MailFrame:IsShown() or false
  auctionOpen = (AuctionHouseFrame and AuctionHouseFrame:IsShown())
    or (AuctionFrame and AuctionFrame:IsShown()) or false
  if auctionOpen then
    if not auctionEligibilityAvailable() then
      prn("Auction eligibility is unavailable; Selling View cannot apply its Auction House filter.")
    end
    selectView("selling", true)
  else
    updateViewControls()
  end
  bankOpen = BankFrame and BankFrame:IsShown() or false
  guildBankOpen = GuildBankFrame and GuildBankFrame:IsShown() or false
  if bankOpen then
    bankDeposit.InstallButton()
    bankDeposit.ScheduleAuto()
  end
  hookMerchantJunkButton()
  installMailHooks()
  if MailFrame and SendMailFrame and SendMailFrame:IsShown() then
    openMailRecipientPicker(MailFrame, nil, nil, true)
  end
  updateMerchantJunkButton()
  self:RegisterEvent("BAG_OPEN", "OnNativeBagOpen")
  self:RegisterEvent("UPDATE_BINDINGS", "UpdateListViewBindings")
  self:RegisterEvent("BAG_UPDATE_DELAYED", "OnBagUpdateDelayed")
  self:RegisterEvent("INVENTORY_SEARCH_UPDATE", "Refresh")
  self:RegisterEvent("GET_ITEM_INFO_RECEIVED", "OnBagUpdateDelayed")
  self:RegisterEvent("LOOT_READY", "OnLootWindowOpen")
  self:RegisterEvent("LOOT_OPENED", "OnLootWindowOpen")
  self:RegisterEvent("ITEM_DATA_LOAD_RESULT", "OnSlotItemDataLoaded")
  self:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", "Refresh")
  self:RegisterEvent("UNIT_INVENTORY_CHANGED", "OnSupplyInventoryChanged")
  self:RegisterEvent("UPDATE_INVENTORY_DURABILITY", "RefreshFooter")
  self:RegisterEvent("PLAYER_MONEY", "RefreshFooter")
  self:RegisterEvent("CURRENCY_DISPLAY_UPDATE", "RefreshFooter")
  self:RegisterEvent("CURSOR_CHANGED", "OnCursorChanged")
  self:RegisterEvent("MERCHANT_SHOW")
  self:RegisterEvent("MERCHANT_CLOSED")
  self:RegisterEvent("MAIL_SHOW", "OnBagInteractionOpen")
  self:RegisterEvent("MAIL_CLOSED", "OnBagInteractionClosed")
  self:RegisterEvent("MAIL_SEND_SUCCESS", "OnMailSendSuccess")
  self:RegisterEvent("MAIL_FAILED", "OnMailSendFailed")
  self:RegisterEvent("MAIL_SEND_INFO_UPDATE", "OnMailInfoUpdate")
  self:RegisterEvent("ADDON_LOADED", "OnMailAddonLoaded")
  self:RegisterEvent("AUCTION_HOUSE_SHOW", "OnBagInteractionOpen")
  self:RegisterEvent("AUCTION_HOUSE_CLOSED", "OnBagInteractionClosed")
  self:RegisterEvent("BANKFRAME_OPENED", "OnBagInteractionOpen")
  self:RegisterEvent("BANKFRAME_CLOSED", "OnBagInteractionClosed")
  self:RegisterEvent("GUILDBANKFRAME_OPENED", "OnBagInteractionOpen")
  self:RegisterEvent("GUILDBANKFRAME_CLOSED", "OnBagInteractionClosed")
  self:RegisterEvent("TRADE_SHOW", "OnOtherBagInteractionOpen")
  if Enum.PlayerInteractionType then
    self:RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "OnOtherBagInteractionOpen")
  end
  EventRegistry:RegisterCallback("TokenFrame.OnTokenWatchChanged", self.RefreshFooter, self)
  self:UpdateListViewBindings()
  if merchantOpen then bagOpening.openForInteraction("MERCHANT_SHOW") end
  if mailOpen then bagOpening.openForInteraction("MAIL_SHOW") end
  if auctionOpen then bagOpening.openForInteraction("AUCTION_HOUSE_SHOW") end
  if bankOpen or guildBankOpen then bagOpening.openForInteraction("BANKFRAME_OPENED") end
end

function module:OnDisable()
  bagOpening.renderGeneration = (bagOpening.renderGeneration or 0) + 1
  bagOpening.merchantGeneration = (bagOpening.merchantGeneration or 0) + 1
  junk.deferInteractionWork = nil
  bagOpening.reconcilePending, bagOpening.refreshPending = nil, nil
  slotItemLoads = {}
  trackedCursorItem = nil
  if bankDeposit.button then bankDeposit.button:Hide() end
  if Self.ListviewBagAuction and Self.ListviewBagAuction.CancelQuickSell then
    Self.ListviewBagAuction.CancelQuickSell("Quick Sell cancelled because Listview Bag was disabled.")
  end
  if Self.ListviewBagAuction then Self.ListviewBagAuction.Cancel() end
  auctionOpen = false
  if temporaryView then temporaryView = nil; sortColumn = nil; sortAscending = true end
  if recipientPicker and recipientPicker.mailMode then recipientPicker:Hide() end
  if bankDeposit.amountPrompt then bankDeposit.amountPrompt:Hide() end
  if mailJob then stopMailJob("Mail preparation stopped because Listview Bag was disabled.") end
  mailSelection = nil
  if not pendingMail then mailSendPending = false end
  if frame then frame:Hide() end
  self:UpdateListViewBindings()
  showDefaultBags()
  EventRegistry:UnregisterCallback("TokenFrame.OnTokenWatchChanged", self)
  if merchantOpen and merchantJunkHooked then MerchantFrame_Update() end
end

--- Open the merchant view and announce vendor context before automatically selling junk.
function module:MERCHANT_SHOW()
  if not isModuleEnabled() then return end
  bagOpening.deferRendering()
  if Self.InventoryLog and Self.InventoryLog:IsObserving() then
    Self.InventoryLog:OnInteraction("MERCHANT_SHOW")
  end
  merchantOpen = true
  returnBlockedCursorItem()
  hookMerchantJunkButton()
  bagOpening.openForInteraction("MERCHANT_SHOW")
  if settings().autoSellMarkedItems then
    local bag = settings()
    bagOpening.merchantGeneration = (bagOpening.merchantGeneration or 0) + 1
    local generation = bagOpening.merchantGeneration
    --- Sell only if this is still the same merchant visit and profile.
    C_Timer.After(0.2, function()
      if generation == bagOpening.merchantGeneration and merchantOpen and isModuleEnabled()
        and settings() == bag and bag.autoSellMarkedItems and MerchantFrame and MerchantFrame:IsShown() then
        sellMarkedTrashItems(true)
      end
    end)
  end
  updateMerchantJunkButton()
  renderRows()
end

function module:MERCHANT_CLOSED()
  merchantOpen = false
  bagOpening.merchantGeneration = (bagOpening.merchantGeneration or 0) + 1
  renderRows()
end

--- Open for other supported interactions only when All interactions is selected.
---@param event string Interaction-open event.
function module:OnOtherBagInteractionOpen(event)
  if isModuleEnabled() then
    bagOpening.deferRendering()
    bagOpening.openForInteraction(event)
  end
end

--- Allow the native loot window to appear before refreshing the list-view inventory.
function module:OnLootWindowOpen()
  if isModuleEnabled() then bagOpening.deferRendering() end
end

--- Keep the list view open and refresh guards when an item-interaction window opens.
---@param event string Interaction-open event.
function module:OnBagInteractionOpen(event)
  if not isModuleEnabled() then return end
  bagOpening.deferRendering()
  if event == "MAIL_SHOW" then
    mailOpen = true
    installMailHooks()
    if MailFrame and SendMailFrame and SendMailFrame:IsShown() then
      openMailRecipientPicker(MailFrame, nil, nil, true)
    end
  end
  if event == "AUCTION_HOUSE_SHOW" and not auctionOpen then
    auctionOpen = true
    if not auctionEligibilityAvailable() then
      prn("Auction eligibility is unavailable; Selling View cannot apply its Auction House filter.")
    end
    selectView("selling", true)
  end
  if event == "BANKFRAME_OPENED" then
    bankOpen = true
    bankDeposit.InstallButton()
    bankDeposit.ScheduleAuto()
  end
  if event == "GUILDBANKFRAME_OPENED" then guildBankOpen = true end
  returnBlockedCursorItem()
  bagOpening.openForInteraction(event)
  renderRows()
end

--- Forget the list-view pickup when the cursor no longer holds that item.
function module:OnCursorChanged()
  if not trackedCursorItem then return end
  local cursorType, _, link = GetCursorInfo()
  if cursorType ~= "item" or link ~= trackedCursorItem.link then
    trackedCursorItem = nil
  end
end

--- Clear interaction state and refresh item guards when a window closes.
---@param event string Interaction-close event.
function module:OnBagInteractionClosed(event)
  if event == "MAIL_CLOSED" then
    mailOpen = false
    if recipientPicker and recipientPicker.mailMode then recipientPicker:Hide() end
  end
  if event == "AUCTION_HOUSE_CLOSED" then
    auctionOpen = false
    if Self.ListviewBagAuction and Self.ListviewBagAuction.CancelQuickSell then
      Self.ListviewBagAuction.CancelQuickSell("Quick Sell cancelled because the Auction House closed.")
    end
    if Self.ListviewBagAuction then Self.ListviewBagAuction.Cancel() end
    if temporaryView then temporaryView = nil; sortColumn = nil; sortAscending = true end
    updateViewControls()
  end
  if event == "BANKFRAME_CLOSED" then bankOpen = false end
  if event == "GUILDBANKFRAME_CLOSED" then guildBankOpen = false end
  renderRows()
end

--- Update controls or install mail hooks when a relevant addon loads.
---@param _ string Event name.
---@param addonName string Loaded addon.
function module:OnMailAddonLoaded(_, addonName)
  if addonName == "Blizzard_MainMenuBarBagButtons" then bagOpening.hookBagButtons() end
  if addonName == "Auctionator" then
    if Self.ListviewBagAuction and Self.ListviewBagAuction.HasAuctionator() then Self.ListviewBagAuction.Cancel() end
    updateViewControls()
    return
  end
  if addonName ~= "Blizzard_MailFrame" then return end
  installMailHooks()
  if mailOpen and MailFrame and SendMailFrame and SendMailFrame:IsShown() then
    openMailRecipientPicker(MailFrame, nil, nil, true)
  end
end

--- Refill the same recipient after Blizzard has reset the successfully sent draft.
function module:OnMailSendSuccess()
  local sent = pendingMail
  pendingMail = nil
  mailSendPending = false
  if pendingMailEvents then pendingMailEvents:UnregisterAllEvents() end
  if not sent then return end
  local selected = sent.selection
  local changed, stale = false, false
  for _, item in ipairs(sent.items) do
    local bag = selected.bag
    local recipient, amount = activeMailRecipient(bag, item.statusKey)
    if amount == item.amount and recipient == selected.id
      and bag.mailRecipients[selected.id] == selected.recipient and bag.mailItems[item.statusKey]
      and selected.recipient.character:lower() == sent.character:lower() then
      if item.amount then
        item.amount.remaining = item.amount.remaining - item.count
        if item.amount.remaining <= 0 then
          local queue = bag.mailQueues[item.statusKey]
          table.remove(queue, 1)
          if #queue == 0 then
            bag.mailQueues[item.statusKey] = nil
            if not bagState.hasMailAssignment(item.statusKey) then bag.mailItems[item.statusKey] = nil end
          end
        end
        changed = true
      end
    else
      stale = true
    end
  end
  if changed and isModuleEnabled() and settings() == selected.bag then
    renderRows()
    updateMerchantJunkButton()
    local registry = LibStub("AceConfigRegistry-3.0", true)
    if registry then registry:NotifyChange("SlackHacks") end
  end
  if sent.uncertain then
    prn("A one-time mail attachment changed; check the remaining amount before preparing more mail.")
    if recipientPicker and recipientPicker:IsShown() and recipientPicker.mailMode
      and recipientPicker.bag == selected.bag then recipientPicker.refreshRecipients() end
    return
  end
  if stale then
    prn("A one-time mail flag or recipient changed; select the recipient again.")
    if recipientPicker and recipientPicker:IsShown() and recipientPicker.mailMode
      and recipientPicker.bag == selected.bag then recipientPicker.refreshRecipients() end
    return
  end
  --- Wait for transient bag locks before preparing the next batch.
  ---@param attempts number Number of lock checks.
  local function prepareNextBatch(attempts)
    if not isModuleEnabled() or mailSelection ~= selected or settings() ~= selected.bag
      or not recipientPicker or not recipientPicker:IsShown() or not recipientPicker.mailMode
      or not SendMailFrame:IsShown() or selected.bag.mailRecipients[selected.id] ~= selected.recipient
      or selected.recipient.character:lower() ~= sent.character:lower() then return end
    local items = collectRecipientMailItems(selected.bag)[selected.id]
    if not items or #items == 0 then
      recipientPicker.refreshRecipients()
      return
    end
    if #unlockedMailItems(items) == 0 then
      if attempts < 20 then
        C_Timer.After(0.1, function() prepareNextBatch(attempts + 1) end)
      else
        prn("The remaining items are locked; select the recipient when they become available.")
        recipientPicker.refreshRecipients()
      end
      return
    end
    local draft = captureMailDraft()
    if mailDraftOccupied(draft) then
      prn("The mail draft changed after sending; select the recipient to prepare the next batch.")
      recipientPicker.refreshRecipients()
      return
    end
    startRecipientMail(selected.bag, selected.id, selected.recipient, draft)
  end
  C_Timer.After(0, function() prepareNextBatch(0) end)
end

--- Forget a failed send without preparing another batch.
function module:OnMailSendFailed()
  pendingMail = nil
  mailSendPending = false
  if pendingMailEvents then pendingMailEvents:UnregisterAllEvents() end
end

--- Refresh recipient availability after the compose attachments change.
function module:OnMailInfoUpdate()
  if not mailJob and recipientPicker and recipientPicker:IsShown() and recipientPicker.mailMode then
    recipientPicker.refreshRecipients()
  end
end

--- Restore native bags for native opens; interaction-owned opens are handled separately.
function module:OnNativeBagOpen()
  if openingDefaultBags then return end
  if not isModuleEnabled() then return end
  showDefaultBags()
end

function module:UpdateListViewBindings()
  updateListViewBindings()
end

function module:RefreshFooter()
  refreshFooter()
end

--- Update an outstanding inventory-summary item request.
---@param event string Event name.
---@param itemID number Requested item identifier.
---@param success boolean Whether item data loaded successfully.
function module:OnSlotItemDataLoaded(event, itemID, success)
  if not slotItemLoads[itemID] then return end
  if success then slotItemLoads[itemID] = nil else slotItemLoads[itemID] = "failed" end
  refreshFooter()
end

--- Clear one-time flags after their matching item variants leave the bags.
---@return nil
function module:OnBagUpdateDelayed()
  if not isModuleEnabled() then return end
  if junk.deferInteractionWork then
    bagOpening.reconcilePending = true
    return
  end
  local removed = junk.reconcileOneTimeFlags(settings())
  self:Refresh()
  if removed then
    local registry = LibStub("AceConfigRegistry-3.0", true)
    if registry then registry:NotifyChange("SlackHacks") end
  end
end

--- Refresh equipped ammunition when the player's inventory changes.
---@param event string Event name.
---@param unit string Unit whose inventory changed.
function module:OnSupplyInventoryChanged(event, unit)
  if unit == "player" then refreshFooter() end
end

function module:Refresh()
  if junk.deferInteractionWork then
    bagOpening.refreshPending = true
    return
  end
  if not frame then return end
  renderRows()
  updateMerchantJunkButton()
  if not mailJob and recipientPicker and recipientPicker:IsShown() and recipientPicker.mailMode then
    recipientPicker.refreshRecipients()
  end
  if frame:IsShown() then
    updateFooter()
  end
end
