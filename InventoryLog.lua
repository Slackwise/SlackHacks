setfenv(1, _G.SlackHacks)
local module = Self:NewModule("InventoryLog", "AceEvent-3.0", "AceTimer-3.0", "AceHook-3.0")
Self.InventoryLog = module

module.SOURCES = {
  { id = "Loot", legacy = { "Looted" } },
  { id = "Quest", legacy = { "Quest" } },
  { id = "Gather", legacy = { "Gathered" } },
  { id = "Vendor", legacy = { "Sold", "Purchased" } },
  { id = "Auction House", legacy = { "Auctioned" } },
  { id = "Mail", legacy = { "Mail", "Sent" } },
  { id = "Bank", legacy = { "Banked", "Bank Withdrawn" } },
  { id = "Guild Bank", legacy = { "Guild Banked", "Guild Bank Withdrawn" } },
  { id = "Destroyed", legacy = { "Destroyed" } },
  { id = "Trade", legacy = { "Traded" } },
}

-- Keep existing action IDs for saved history and filters; only their visible labels change.
local actionDefinitions = {
  { "Looted", "Looted", "Loot" }, { "Quest", "Quest", "Quest" }, { "Gathered", "Gathered", "Gather" },
  { "Sold", "Sold", "Vendor" }, { "Purchased", "Purchased", "Vendor" },
  { "Auctioned", "Auctioned", "Auction House" }, { "Auction", "Auction", "Auction House" },
  { "Banked", "Deposited", "Bank" }, { "Bank Withdrawn", "Withdrawn", "Bank" },
  { "Guild Banked", "Deposited (Guild)", "Guild Bank" },
  { "Guild Bank Withdrawn", "Withdrawn (Guild)", "Guild Bank" },
  { "Mail", "Received", "Mail" }, { "Sent", "Sent", "Mail" },
  { "Destroyed", "Destroyed", "Destroyed" },
  { "Traded", "Traded Away", "Trade" }, { "Trade Received", "Trade Received", "Trade" },
}
local actionNames, actionSources = {}, {}
module.ACTIONS = {}
for _, action in ipairs(actionDefinitions) do
  local id, name, source = unpack(action)
  actionNames[id], actionSources[id] = name, source
  module.ACTIONS[#module.ACTIONS + 1] = { id = id, name = name }
end

local CORRELATION_SECONDS = 5
local ROW_HEIGHT = 23
local PAPER_ICON = "Interface\\Icons\\INV_Scroll_03"
local snapshot, pending, metadataCache, identityCache = nil, {}, {}, {}
local bankBaseline, guildBankBaseline
local auctionRequests = {}
local merchantOpen, bankOpen, guildBankOpen, tradeOpen = false, false, false, false
local loot, tradeItems, outgoingMail = {}, {}, {}
local inbox = {}
local questTitleRequests = {}
local pendingQuestTitles = 0
local lootSourceRetries = {}
local legacyAuctionLink, legacyAuctionRequest, outgoingMailRecipient
local lastCursorLink, gatheringUntil, gatheringKind, reconcileQueue, lootSourceQueue
local window
local observing, trackingSources = false, false

local trackingEvents = {
  BAG_UPDATE_DELAYED = "QueueReconcile", PLAYER_EQUIPMENT_CHANGED = "QueueReconcile",
  MAIL_SEND_INFO_UPDATE = "QueueReconcile", TRADE_PLAYER_ITEM_CHANGED = "OnTradeUpdated",
  TRADE_TARGET_ITEM_CHANGED = "OnTradeUpdated", TRADE_ACCEPT_UPDATE = "OnTradeUpdated",
  BANKFRAME_OPENED = "OnInteraction", BANKFRAME_CLOSED = "OnInteraction",
  GUILDBANKFRAME_OPENED = "OnInteraction", GUILDBANKFRAME_CLOSED = "OnInteraction",
  TRADE_SHOW = "OnInteraction", TRADE_CLOSED = "OnInteraction",
  MERCHANT_SHOW = "OnInteraction", MERCHANT_CLOSED = "OnInteraction",
  PLAYER_ENTERING_WORLD = "ResetTracking", BAG_UPDATE = "OnAcquiredBagUpdate",
  GUILDBANKBAGSLOTS_CHANGED = "OnGuildBankUpdate", CURSOR_CHANGED = "OnCursorChanged",
  LOOT_READY = "OnLootOpened", LOOT_OPENED = "OnLootOpened", LOOT_SLOT_CLEARED = "OnLootSlotCleared",
  UNIT_SPELLCAST_SUCCEEDED = "OnSpellSucceeded", QUEST_LOOT_RECEIVED = "OnQuestLootReceived",
  UI_INFO_MESSAGE = "OnInfoMessage", MAIL_SEND_SUCCESS = "OnMailSuccess", MAIL_FAILED = "OnMailFailed",
  MAIL_SHOW = "OnInboxUpdate", MAIL_INBOX_UPDATE = "OnInboxUpdate", MAIL_CLOSED = "OnInboxUpdate",
}

--- Register shared correlation events only while at least one source needs them.
---@param active boolean Whether inventory tracking is active.
function module:SetTrackingEvents(active)
  for event, handler in pairs(trackingEvents) do
    if active then self:RegisterEvent(event, handler) else self:UnregisterEvent(event) end
  end
  if GetAuctionSellItemInfo then
    if active then self:RegisterEvent("NEW_AUCTION_UPDATE", "OnAuctionSellChanged")
    else self:UnregisterEvent("NEW_AUCTION_UPDATE") end
  end
end

--- Identify auction-house attachments using the sender captured from the inbox.
---@param sender string|nil Inbox sender.
---@return boolean auction Whether the sender contains the requested Auction House name.
local function isAuctionSender(sender)
  return sender ~= nil and sender:lower():find("auction house", 1, true) ~= nil
end

--- Preserve explicit mail choices when splitting the former combined action into Mail and Sent.
---@param actions table Recording preferences or character display filters.
local function migrateMailActions(actions)
  local mailed = rawget(actions, "Mailed")
  if mailed == nil then return end
  for _, action in ipairs({ "Mail", "Sent" }) do
    if rawget(actions, action) == nil then actions[action] = mailed end
  end
  actions.Mailed = nil
end

--- Migrate the former Inventory checkbox and combined mail action into standalone settings.
---@param profile table Saved profile, including profiles from earlier v38 development builds.
function module:MigrateProfileSettings(profile)
  local config = profile.inventoryLog or {}
  profile.inventoryLog = config
  local inventory = rawget(profile, "inventory")
  local legacy = type(inventory) == "table" and rawget(inventory, "inventoryLogEnabled")
  if rawget(config, "enabled") == nil then config.enabled = legacy == true end
  if type(inventory) == "table" then inventory.inventoryLogEnabled = nil end
  if config.entriesToKeep == nil then config.entriesToKeep = 3000 end
  if config.actionsToLog == nil then config.actionsToLog = {} end
  config.actionsToLog.Unknown, config.actionsToLog.Used = nil, nil
  migrateMailActions(config.actionsToLog)
end

--- Preserve legacy recording choices when combining actions into source controls.
---@param profile table Saved profile.
function module:MigrateRecordingSources(profile)
  local config = profile.inventoryLog
  local sources = rawget(config, "sourcesToLog")
  if not sources then
    sources = {}
    config.sourcesToLog = sources
  end
  if not rawget(config, "sourcesMigrated") then
    local legacy = rawget(config, "actionsToLog") or {}
    for _, source in ipairs(self.SOURCES) do
      if rawget(sources, source.id) == nil then
        local disabled = true
        for _, action in ipairs(source.legacy) do
          local choice = rawget(legacy, action)
          if choice == nil and (action == "Mail" or action == "Sent") then choice = rawget(legacy, "Mailed") end
          if choice ~= false then disabled = false; break end
        end
        if disabled then sources[source.id] = false end
      end
    end
  end
  -- AceDB can discard default-valued source tables; never reapply obsolete action choices afterward.
  config.sourcesMigrated = true
end

--- Migrate identifiable mail and trade history and retire removed ledger filters.
---@param character table Saved character data, including earlier v38 development builds.
function module:MigrateCharacterSettings(character)
  character.inventoryLog = character.inventoryLog or {}
  local data = character.inventoryLog
  for _, field in ipairs({ "entries", "actions", "bindings", "categories" }) do
    data[field] = data[field] or {}
  end
  data.categories.special = nil
  data.actions.Unknown, data.actions.Used, data.actions.Created = nil, nil, nil
  migrateMailActions(data.actions)
  if rawget(data.actions, "Trade Received") == nil then
    data.actions["Trade Received"] = rawget(data.actions, "Traded")
  end
  -- Resolve former Essentials through item metadata when the cache becomes available.
  for _, entry in ipairs(data.entries) do
    if entry.category == "special" then entry.category = nil end
    if entry.action == "Mailed" then
      entry.action = entry.direction == 1 and "Mail" or "Sent"
      -- Older received entries never captured a sender; any legacy counterparty is not trustworthy.
      if entry.direction == 1 then entry.counterparty = nil end
    elseif entry.action == "Traded" and entry.direction == 1 then
      entry.action = "Trade Received"
    elseif entry.action == "Mail" and isAuctionSender(entry.counterparty) then
      entry.action = "Auction"
      if rawget(data.actions, "Auction") == nil then data.actions.Auction = rawget(data.actions, "Mail") end
    end
  end
end

--- Return module settings, preserving choices made before the standalone section existed.
---@return table config Active profile's logging preferences.
function module:GetSettings()
  self:MigrateProfileSettings(Self.db.profile)
  self:MigrateRecordingSources(Self.db.profile)
  return Self.db.profile.inventoryLog
end

--- Return the current character's ledger, independent of the active profile.
---@return table ledger Saved entries and filter selections.
local function ledger()
  return Self.db.char.inventoryLog
end

--- Read a cached localized quest title without inventing a name for older records.
---@param questID number|nil Quest ID captured with the reward.
---@return string|nil title Available native quest title.
local function questTitle(questID)
  if type(questID) ~= "number" or questID <= 0
    or not C_QuestLog or not C_QuestLog.GetTitleForQuestID then return nil end
  local title = C_QuestLog.GetTitleForQuestID(questID)
  return title ~= "" and title or nil
end

--- Report whether item logging is enabled for the current profile.
---@return boolean enabled Whether to observe inventory changes.
function module:IsLoggingEnabled()
  return self:GetSettings().enabled == true
end

--- Report whether at least one source is configured to record inventory changes.
---@return boolean enabled Whether inventory tracking is needed.
function module:HasRecordingSources()
  local sources = self:GetSettings().sourcesToLog
  for _, source in ipairs(self.SOURCES) do
    if sources[source.id] ~= false then return true end
  end
  return false
end

--- Change one source and establish a fresh baseline when tracking starts or stops.
---@param source string Recording source.
---@param enabled boolean Whether to record the source.
function module:SetRecordingSource(source, enabled)
  local wasTracking = self:HasRecordingSources()
  self:GetSettings().sourcesToLog[source] = enabled
  if observing and wasTracking ~= self:HasRecordingSources() then self:ResetTracking() end
end

--- Report whether the module's current lifecycle permits inventory observation.
---@return boolean active Whether observation is running, independently of saved preferences.
function module:IsObserving()
  return observing
end

--- Extract a variant identity without hyperlink presentation or viewer-dependent item fields.
---@param link string|nil Item hyperlink.
---@return string|nil identity Item modifiers, or the original non-item link.
local function itemIdentity(link)
  if not link then return nil end
  local cache = observing and trackingSources and identityCache
  if cache and cache[link] then return cache[link] end
  local payload = link:match("|H(item:[^|]+)|h") or link
  if not payload:match("^item:") then
    if cache then cache[link] = payload end
    return payload
  end
  local fields = {}
  for field in (payload .. ":"):gmatch("(.-):") do fields[#fields + 1] = field end
  -- With the "item" prefix included, fields 10/11 are link level and viewing specialization.
  -- Keep all physical modifiers, including random-property seeds and bonus IDs, unchanged.
  if fields[10] then fields[10] = "0" end
  if fields[11] then fields[11] = "0" end
  -- Native links can represent absent modifiers with empty fields or omit a zero-valued tail.
  for index, field in ipairs(fields) do
    if field == "" then fields[index] = "0" end
  end
  for index = #fields, 3, -1 do
    if fields[index] ~= "0" then break end
    fields[index] = nil
  end
  local identity = table.concat(fields, ":")
  if cache then cache[link] = identity end
  return identity
end

--- Return the stable identity shared by inventory tracking and item flags.
---@param link string|nil Item hyperlink.
---@return string|nil identity Item identity without presentation or viewer context.
function module:GetItemIdentity(link)
  return itemIdentity(link)
end

--- Add quantities by stable variant without losing the item's original hyperlink or metadata.
---@param items table Aggregates indexed by stable item variant.
---@param item table Item metadata, including its link.
---@param count number Quantity to add.
local function addItem(items, item, count)
  local identity = itemIdentity(item.link)
  local existing = items[identity]
  if not existing then
    existing = {}
    for key, value in pairs(item) do existing[key] = value end
    existing.count = 0
    items[identity] = existing
  end
  existing.count = existing.count + count
end

--- Capture mail/trade attachments as inventory until the transaction actually succeeds.
---@param kind string "mail", "player", or "target".
---@return table items Attached items indexed by stable variant.
local function attachments(kind)
  local items = {}
  for slot = 1, (kind == "mail" and (ATTACHMENTS_MAX_SEND or 12) or 6) do
    local link, count
    if kind == "mail" then
      link = GetSendMailItemLink and GetSendMailItemLink(slot)
      if link then count = select(4, GetSendMailItem(slot)) end
    elseif kind == "player" then
      link = GetTradePlayerItemLink and GetTradePlayerItemLink(slot)
      if link then count = select(3, GetTradePlayerItemInfo(slot)) end
    else
      link = GetTradeTargetItemLink and GetTradeTargetItemLink(slot)
      if link then count = select(3, GetTradeTargetItemInfo(slot)) end
    end
    if link and count and count > 0 then addItem(items, { link = link }, count) end
  end
  return items
end

--- Read visible bank quantities without rescanning player bags or equipped items.
---@param playerBags table Player bag identifiers to exclude.
---@param lastBag number Highest player bag identifier.
---@param raw boolean|nil Preserve links for deferred identity processing.
---@return table bank Quantities indexed by identity, or by original link when raw.
local function readBank(playerBags, lastBag, raw)
  local bank = {}
  if bankOpen then
    local bankBags = { [BANK_CONTAINER or -1] = true }
    if REAGENTBANK_CONTAINER then bankBags[REAGENTBANK_CONTAINER] = true end
    for bag = lastBag + 1, lastBag + (NUM_BANKBAGSLOTS or 7) do bankBags[bag] = true end
    if C_Bank and C_Bank.FetchViewableBankTypes and C_Bank.FetchPurchasedBankTabIDs then
      for _, bankType in ipairs(C_Bank.FetchViewableBankTypes()) do
        for _, bag in ipairs(C_Bank.FetchPurchasedBankTabIDs(bankType)) do bankBags[bag] = true end
      end
    end
    for bag in pairs(bankBags) do
      if not playerBags[bag] then
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
          local info = C_Container.GetContainerItemInfo(bag, slot)
          if info and info.hyperlink then
            local identity = raw and info.hyperlink or itemIdentity(info.hyperlink)
            bank[identity] = (bank[identity] or 0) + info.stackCount
          end
        end
      end
    end
  end
  return bank
end

--- Read accessible guild-bank quantities separately from personal and account banks.
---@param raw boolean|nil Preserve links for deferred identity processing.
---@return table bank Guild-bank quantities indexed by identity, or by original link when raw.
local function readGuildBank(raw)
  local bank = {}
  if guildBankOpen and GetNumGuildBankTabs then
    for tab = 1, GetNumGuildBankTabs() do
      for slot = 1, 98 do
        local link = GetGuildBankItemLink(tab, slot)
        if link then
          local count = select(2, GetGuildBankItemInfo(tab, slot))
          local identity = raw and link or itemIdentity(link)
          bank[identity] = (bank[identity] or 0) + count
        end
      end
    end
  end
  return bank
end

--- Convert the captured opening quantities after the window can render.
---@param raw table Quantities indexed by original item link.
---@return table bank Quantities indexed by stable item identity.
local function normalizeBankBaseline(raw)
  local bank = {}
  for link, count in pairs(raw) do
    local identity = itemIdentity(link)
    bank[identity] = (bank[identity] or 0) + count
  end
  return bank
end

--- Read a stable total of bags, equipped items, and uncommitted outgoing attachments.
---@param captured table|nil Native inventory already read by an acquisition check.
---@return table state Totals, bag-slot identities, and visible bank quantities.
local function readInventory(captured)
  local state = { items = {}, slots = {} }
  local playerBags = {}
  local lastBag = 0
  for _, bag in ipairs(captured and captured.bagIDs or Self.ListviewBag:GetInventoryBagIDs()) do
    lastBag = math.max(lastBag, bag)
    playerBags[bag] = true
    local size = captured and captured.bags[bag].size or C_Container.GetContainerNumSlots(bag)
    for slot = 1, size do
      local info
      if captured then info = captured.bags[bag].slots[slot]
      else info = C_Container.GetContainerItemInfo(bag, slot) end
      if info and info.hyperlink then
        local key = info.hyperlink .. ":" .. tostring(info.isBound)
        local item = metadataCache[key]
        if not item then
          item = Self.ListviewBag:GetInventoryLogMetadata(bag, slot, info)
          if item.name then metadataCache[key] = item end
        end
        addItem(state.items, item, info.stackCount)
        state.slots[bag .. ":" .. slot] = { link = item.link, count = info.stackCount, item = item }
      end
    end
  end
  -- Equipped gear and bag containers are still owned; equipping them is not a gain or loss.
  for slot = 1, lastBag + 19 do
    local equipped = captured and captured.equipment[slot]
    local link
    if captured then link = equipped and equipped.link
    else link = GetInventoryItemLink and GetInventoryItemLink("player", slot) end
    if link then
      local old = snapshot and snapshot.items[itemIdentity(link)]
      addItem(state.items, old or Self.ListviewBag:GetInventoryLogMetadata(nil, nil,
        { hyperlink = link, isBound = true }),
        equipped and equipped.count or GetInventoryItemCount("player", slot))
    end
  end
  local heldMail = captured and captured.mail or attachments("mail")
  -- Server responses can outlive the visible attachment slots. Keep submitted mail in escrow.
  for identity, item in pairs(outgoingMail) do
    local held = heldMail[identity] and heldMail[identity].count or 0
    if held < item.count then addItem(heldMail, item, item.count - held) end
  end
  for _, item in pairs(heldMail) do
    addItem(state.items, snapshot and snapshot.items[itemIdentity(item.link)] or item, item.count)
  end
  if tradeOpen then
    for _, item in pairs(captured and captured.trade or attachments("player")) do
      addItem(state.items, snapshot and snapshot.items[itemIdentity(item.link)] or item, item.count)
    end
  end
  state.bank, state.guildBank = readBank(playerBags, lastBag), readGuildBank()
  return state
end

--- Read candidate quantities cheaply and reuse native bag data if a gain needs reconciliation.
---@param candidates table Item identities eligible for immediate acquisition checks.
---@return table|nil captured Inventory data when a candidate gained quantity.
local function captureAcquisition(candidates)
  local captured = { bagIDs = Self.ListviewBag:GetInventoryBagIDs(), bags = {}, equipment = {} }
  local counts, lastBag = {}, 0
  for identity in pairs(candidates) do counts[identity] = 0 end
  --- Count only item variants that can confirm a pending acquisition.
  ---@param link string Item hyperlink.
  ---@param count number Quantity.
  local function countCandidate(link, count)
    local identity = itemIdentity(link)
    if counts[identity] ~= nil then counts[identity] = counts[identity] + count end
  end
  for _, bag in ipairs(captured.bagIDs) do
    lastBag = math.max(lastBag, bag)
    local contents = { size = C_Container.GetContainerNumSlots(bag), slots = {} }
    captured.bags[bag] = contents
    for slot = 1, contents.size do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      if info and info.hyperlink then
        contents.slots[slot] = info
        countCandidate(info.hyperlink, info.stackCount)
      end
    end
  end
  for slot = 1, lastBag + 19 do
    local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
    if link then
      local count = GetInventoryItemCount("player", slot)
      captured.equipment[slot] = { link = link, count = count }
      countCandidate(link, count)
    end
  end
  captured.mail = attachments("mail")
  for identity in pairs(candidates) do
    local held = captured.mail[identity]
    local outgoing = outgoingMail[identity]
    counts[identity] = counts[identity] + math.max(held and held.count or 0, outgoing and outgoing.count or 0)
  end
  if tradeOpen then
    captured.trade = attachments("player")
    for identity, item in pairs(captured.trade) do
      if counts[identity] ~= nil then counts[identity] = counts[identity] + item.count end
    end
  end
  for identity, count in pairs(counts) do
    local before = snapshot.items[identity]
    if count > (before and before.count or 0) then return captured end
  end
end

--- Remember an action candidate; only a matching inventory delta commits a log entry.
---@param action string Action label.
---@param link string Exact item link.
---@param count number Maximum quantity attributable to this action.
---@param direction number 1 for incoming items, -1 for outgoing items.
---@param item table|nil Metadata of the exact source slot when known.
---@param details table|nil Loot source and location captured before the slot disappears.
---@param counterparty string|nil Mail sender captured before an inbox attachment is claimed.
---@return table|nil candidate Pending correlation, if logging is enabled.
function module:Expect(action, link, count, direction, item, details, counterparty)
  if not observing or not trackingSources or not self:IsLoggingEnabled()
    or not link or count <= 0 then return end
  local candidate = { action = action, link = link, identity = itemIdentity(link), remaining = count,
    direction = direction, item = item, details = details, counterparty = counterparty,
    expires = GetTime() + CORRELATION_SECONDS }
  pending[#pending + 1] = candidate
  self:QueueReconcile()
  return candidate
end

--- Append a selected, confirmed item change without pruning on the hot path.
---@param item table Captured metadata.
---@param action string Action label.
---@param count number Changed quantity.
---@param direction number Sign of the inventory change.
---@param counterparty string|nil Mail sender, recipient, or trade partner captured before confirmation.
---@param details table|nil Captured loot or quest metadata; absent on older history.
function module:Record(item, action, count, direction, counterparty, details)
  if not observing or not self:IsLoggingEnabled() then return end
  -- Retired actions remain readable in saved history, but must never create new records.
  local source = actionSources[action]
  if not source then return end
  -- Suppress records, not action correlation, so later changes still use the correct baseline.
  if self:GetSettings().sourcesToLog[source] == false then return end
  local category = item.classID and Self.ListviewBag:GetInventoryLogCategory(item) or item.category
  local entry = { timestamp = time(), link = item.link, itemID = item.itemID, icon = item.icon,
    name = item.name, binding = item.binding, category = category, stackSize = item.stackSize,
    action = action, quantity = count, direction = direction, counterparty = counterparty,
    lootSource = details and details.lootSource, lootLocation = details and details.lootLocation,
    questID = details and details.questID, questName = details and details.questName }
  table.insert(ledger().entries, entry)
  if details and details.lootEntries then
    details.lootEntries[#details.lootEntries + 1] = entry
  end
end

--- Commit server-confirmed transfers and offset the baseline to prevent duplicate delta records.
---@param action string Confirmed transaction type.
---@param items table Transferred quantities containing their original links.
---@param direction number Sign of the transfer.
---@param counterparty string|nil Mail recipient or trade partner captured before confirmation.
---@param details table|nil Quest metadata captured with an award.
function module:ConfirmTransfers(action, items, direction, counterparty, details)
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  if not next(items) then return end
  local current = direction > 0 and readInventory()
  for _, transfer in pairs(items) do
    local identity = itemIdentity(transfer.link)
    local item = direction > 0 and current.items[identity] or snapshot and snapshot.items[identity]
    item = item or Self.ListviewBag:GetInventoryLogMetadata(nil, nil, { hyperlink = transfer.link })
    self:Record(item, action, transfer.count, direction, counterparty, details)
    -- Recording both sides matters when a trade exchanges identical items and its net delta is zero.
    if snapshot then addItem(snapshot.items, item, direction * transfer.count) end
  end
end

--- Record confirmed transactions and advance the baseline without logging unmatched changes.
---@param current table|nil Inventory already read by the current acquisition handler.
function module:Reconcile(current)
  if reconcileQueue then reconcileQueue:CancelAll() end
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  -- A picked-up/split stack has temporarily left its slot. Wait until it is placed or deleted.
  if GetCursorInfo and GetCursorInfo() == "item" then return end
  -- The raw baseline must be finalized before comparing an action that arrived before the timer.
  if snapshot and bankBaseline then
    snapshot.bank, bankBaseline = normalizeBankBaseline(bankBaseline), nil
  end
  if snapshot and guildBankBaseline then
    snapshot.guildBank, guildBankBaseline = normalizeBankBaseline(guildBankBaseline), nil
  end
  current = current or readInventory()
  if snapshot then
    local identities = {}
    for identity in pairs(snapshot.items) do identities[identity] = true end
    for identity in pairs(current.items) do identities[identity] = true end
    for identity in pairs(identities) do
      local before, after = snapshot.items[identity], current.items[identity]
      local delta = (after and after.count or 0) - (before and before.count or 0)
      if delta ~= 0 then
        local direction, remaining = delta > 0 and 1 or -1, math.abs(delta)
        local item = direction > 0 and after or before
        -- A transfer changes bank and player inventory in opposite directions.
        local bankGain = (current.bank[identity] or 0) - (snapshot.bank[identity] or 0)
        if bankGain * direction < 0 then
          local count = math.min(remaining, math.abs(bankGain))
          self:Record(item, direction < 0 and "Banked" or "Bank Withdrawn", count, direction)
          remaining = remaining - count
        end
        local guildGain = (current.guildBank[identity] or 0) - (snapshot.guildBank[identity] or 0)
        if guildGain * direction < 0 and remaining > 0 then
          local count = math.min(remaining, math.abs(guildGain))
          self:Record(item, direction < 0 and "Guild Banked" or "Guild Bank Withdrawn", count, direction)
          remaining = remaining - count
        end
        for _, candidate in ipairs(pending) do
          if remaining == 0 then break end
          if candidate.expires >= GetTime() and candidate.identity == identity
            and candidate.direction == direction and candidate.remaining > 0 then
            local count = math.min(remaining, candidate.remaining)
            self:Record(candidate.item or item, candidate.action, count, direction, candidate.counterparty, candidate.details)
            candidate.remaining = candidate.remaining - count
            remaining = remaining - count
          end
        end
      end
    end
  end
  snapshot = current
  lastCursorLink = nil
  for index = #pending, 1, -1 do
    if pending[index].remaining == 0 or pending[index].expires < GetTime() then
      table.remove(pending, index)
    end
  end
  self:Refresh()
end

--- Performs a scheduled inventory reconciliation.
---@return string result Deferred worker status.
local function reconcileDeferred()
  module:Reconcile()
  return "done"
end
local RECONCILE_WORK = { key = "reconcile", initialDelay = 0.3 }

--- Coalesce native notifications so attachment and bag updates settle before comparison.
function module:QueueReconcile()
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  if not reconcileQueue then reconcileQueue = Scheduler:New() end
  reconcileQueue:Enqueue(reconcileDeferred, RECONCILE_WORK)
end

--- Capture acquisitions before immediate consumption or resale can hide a net-zero delta.
function module:OnAcquiredBagUpdate()
  if not observing or not trackingSources or not self:IsLoggingEnabled() or not snapshot then return end
  local candidates = {}
  for _, candidate in ipairs(pending) do
    if (candidate.action == "Purchased" or candidate.action == "Auction"
      or (candidate.action == "Mail" and candidate.direction == 1))
      and candidate.remaining > 0 and candidate.expires >= GetTime() then
      candidates[candidate.identity] = true
    end
  end
  if not next(candidates) then return end
  local captured = captureAcquisition(candidates)
  -- Leave unrelated updates coalesced so their loot, mail, and equipment notifications can settle.
  if captured then self:Reconcile(readInventory(captured)) end
end

--- Establish a fresh baseline without reporting existing possessions.
function module:ResetTracking()
  if not observing then return end
  if reconcileQueue then reconcileQueue:CancelAll() end
  if lootSourceQueue then lootSourceQueue:CancelAll() end
  lootSourceRetries = {}
  pending, metadataCache, identityCache, snapshot, auctionRequests = {}, {}, {}, nil, {}
  bankBaseline, guildBankBaseline = nil, nil
  loot, tradeItems, outgoingMail = {}, {}, {}
  inbox = {}
  legacyAuctionLink, legacyAuctionRequest, outgoingMailRecipient = nil, nil, nil
  lastCursorLink, gatheringUntil, gatheringKind = nil, nil, nil
  merchantOpen = MerchantFrame and MerchantFrame:IsShown() or false
  bankOpen = BankFrame and BankFrame:IsShown() or false
  guildBankOpen = GuildBankFrame and GuildBankFrame:IsShown() or false
  tradeOpen = TradeFrame and TradeFrame:IsShown() or false
  local wasTracking = trackingSources
  trackingSources = self:IsLoggingEnabled() and self:HasRecordingSources()
  if trackingSources ~= wasTracking then self:SetTrackingEvents(trackingSources) end
  if trackingSources then
    if not GetCursorInfo or GetCursorInfo() ~= "item" then snapshot = readInventory() end
    self:OnInboxUpdate()
  end
  self:Refresh()
end

--- Synchronize the Ace3 module with a selected/copied/reset profile without clearing history.
function module:SyncProfile()
  local enabled = self:IsLoggingEnabled()
  if not Self:IsEnabled() then self:SetEnabledState(enabled); return end
  local wasObserving = observing
  if enabled then
    self:Enable()
    if wasObserving then self:ResetTracking() end
  else
    self:Disable()
  end
end

--- Clear this character's saved entries without interrupting pending transactions.
function module:ClearLog()
  wipe(ledger().entries)
  if window then
    window.filtered = {}
    for _, row in ipairs(window.rows) do row.entry = nil; row:Hide() end
  end
  self:Refresh()
  local registry = LibStub("AceConfigRegistry-3.0", true)
  if registry then registry:NotifyChange("SlackHacks") end
end

--- Ask before clearing history, optionally after disabling the module.
---@param disabledProfile table|nil Profile whose module was just disabled.
function module:RequestClearLog(disabledProfile)
  local id = disabledProfile and "SLACKHACKS_DISABLE_INVENTORY_LOG_CLEAR" or "SLACKHACKS_CLEAR_INVENTORY_LOG"
  StaticPopupDialogs[id] = {
    text = disabledProfile and "Inventory Log is disabled. Also clear this character's inventory log?"
      or "Clear this character's inventory log? This cannot be undone.",
    button1 = YES,
    button2 = NO,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    --- Only clear the captured character history and a still-disabled profile.
    ---@param _ table Confirmation dialog.
    ---@param data table Captured ledger and optional disabled profile.
    OnAccept = function(_, data)
      if ledger() ~= data.ledger or (data.profile and
        (Self.db.profile ~= data.profile or module:IsLoggingEnabled())) then
        prn("The profile or Inventory Log setting changed; the log was not cleared.")
        return
      end
      module:ClearLog()
    end,
  }
  if not StaticPopup_Show(id, nil, nil, { ledger = ledger(), profile = disabledProfile }) then
    prn("The Inventory Log confirmation could not be shown; existing logs were kept.")
  end
end

--- Enable/disable the Ace3 module and offer to clear history when disabling it.
---@param enabled boolean Whether to observe new changes.
function module:SetLoggingEnabled(enabled)
  local config = self:GetSettings()
  local wasEnabled = config.enabled
  config.enabled = enabled == true
  self:SyncProfile()
  if wasEnabled and not config.enabled and #ledger().entries > 0 then
    self:RequestClearLog(Self.db.profile)
  end
  local registry = LibStub("AceConfigRegistry-3.0", true)
  if registry then registry:NotifyChange("SlackHacks") end
end

--- Validate the numeric retention input without imposing an arbitrary upper limit.
---@param value string|number Retention input.
---@return boolean|string valid True or an AceConfig validation message.
function module:ValidateEntriesToKeep(value)
  local count = tonumber(value)
  if count and count >= 1 and count < math.huge and count == math.floor(count) then return true end
  return "Enter a positive whole number of log entries."
end

--- Apply a valid retention limit and prune once when the preference changes.
---@param value string|number Retention input.
function module:SetEntriesToKeep(value)
  local valid = self:ValidateEntriesToKeep(value)
  if valid ~= true then prn(valid); return end
  self:GetSettings().entriesToKeep = tonumber(value)
  self:Purge()
end

--- Periodically keep only the newest entries, allowing overflow between maintenance passes.
function module:Purge()
  if not observing then return end
  local entries = ledger().entries
  local retention = self:GetSettings().entriesToKeep
  local excess = #entries - retention
  if excess <= 0 then return end
  for i = 1, retention do entries[i] = entries[i + excess] end
  for i = #entries, retention + 1, -1 do entries[i] = nil end
  self:Refresh()
end

--- Remember the item on the cursor before a possible confirmed deletion.
function module:OnCursorChanged()
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  local kind, _, link = GetCursorInfo()
  if kind == "item" then lastCursorLink = link end
  self:QueueReconcile()
end

--- Report whether Blizzard has restricted a value in tainted addon execution.
---@param value any Native API value.
---@return boolean secret Whether the value is secret.
local function isSecret(value)
  return _G.issecretvalue and _G.issecretvalue(value) or false
end

--- Resolve a verified, non-secret unit name for a corpse GUID.
---@param unit string|nil Native unit token.
---@param guid string Corpse GUID.
---@return string|nil name Verified unit name, when accessible.
local function lootUnitName(unit, guid)
  if isSecret(unit) or not unit then return nil end
  local unitGUID = UnitGUID(unit)
  if isSecret(unitGUID) or unitGUID ~= guid then return nil end
  local name = UnitName(unit)
  if isSecret(name) or not name or name == "" then return nil end
  return name
end

--- Resolve actual corpse GUIDs to available native unit names without guessing from the current target.
---@param sources table Alternating source GUIDs and quantities from GetLootSourceInfo.
---@return string|nil name Source names, or nil when any source cannot be identified.
local function lootSourceName(sources)
  local names, seen = {}, {}
  for index = 1, #sources, 2 do
    local guid = sources[index]
    if isSecret(guid) or type(guid) ~= "string" then return nil end
    local unit = UnitTokenFromGUID and UnitTokenFromGUID(guid)
    local name = lootUnitName(unit, guid)
    if not name then
      for _, token in ipairs({ "target", "mouseover", "focus" }) do
        name = lootUnitName(token, guid)
        if name then break end
      end
    end
    if not name then return nil end
    if not seen[name] then names[#names + 1], seen[name] = name, true end
  end
  return #names > 0 and table.concat(names, ", ") or nil
end

--- Performs the queued loot-source lookup after combat.
---@return string result Deferred worker status.
local function resolveLootSourcesDeferred()
  module:OnCombatEnded()
  return "done"
end
local LOOT_SOURCE_WORK = { key = "lootSources", afterCombat = true }

--- Retry an unresolved loot source after combat and update any already-recorded entries.
---@param details table Loot details shared with pending inventory correlations.
local function retryLootSourceAfterCombat(details)
  details.lootEntries = {}
  lootSourceRetries[#lootSourceRetries + 1] = details
  if not lootSourceQueue then lootSourceQueue = Scheduler:New() end
  lootSourceQueue:Enqueue(resolveLootSourcesDeferred, LOOT_SOURCE_WORK)
end

--- Resolve queued loot sources once after combat, while this observation session is still active.
function module:OnCombatEnded()
  if not observing or InCombatLockdown() then return end
  if lootSourceQueue then lootSourceQueue:CancelAll() end
  local retries, changed = lootSourceRetries, false
  lootSourceRetries = {}
  for _, details in ipairs(retries) do
    local name = lootSourceName(details.sources)
    if name then
      details.lootSource = name
      for _, entry in ipairs(details.lootEntries) do entry.lootSource = name end
      changed = changed or #details.lootEntries > 0
    end
    details.lootEntries = nil
  end
  if changed then self:Refresh() end
end

--- Capture the native subzone and zone at loot time, omitting unavailable or duplicate names.
---@return string|nil location Loot location.
local function lootLocation()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  if zone == "" and GetZoneText then zone = GetZoneText() or "" end
  local subzone = GetSubZoneText and GetSubZoneText() or ""
  if subzone ~= "" and zone ~= "" and subzone ~= zone then return subzone .. ", " .. zone end
  return subzone ~= "" and subzone or zone ~= "" and zone or nil
end

--- Capture loot identities, source names, and location before cleared slots disappear.
---@param event string Native loot-ready/open event.
function module:OnLootOpened(event)
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  if event == "LOOT_OPENED" and next(loot) then return end
  loot = {}
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    if link then
      local count = select(3, GetLootSlotInfo(slot))
      local sources = { GetLootSourceInfo(slot) }
      local action, skinning, gatheringNode, fishing
      if IsFishingLoot and IsFishingLoot() then
        action = "Gathered"
        fishing = true
      elseif #sources > 0 then
        local corpses = true
        local nodes = true
        for i = 1, #sources, 2 do
          local guid = sources[i]
          if isSecret(guid) or type(guid) ~= "string" then
            corpses, nodes = false, false
            break
          end
          if not guid:match("^Creature%-") then corpses = false end
          if not guid:match("^GameObject%-") then nodes = false end
        end
        if gatheringUntil and gatheringUntil >= GetTime()
          and ((gatheringKind == 8613 and corpses) or (gatheringKind ~= 8613 and nodes)) then
          action = "Gathered"
          skinning = gatheringKind == 8613 and corpses
          gatheringNode = nodes and (gatheringKind == 2575 or gatheringKind == 2366)
          fishing = gatheringKind == 7620 and nodes
        elseif corpses then
          action = "Looted"
        end
      end
      local creatureLoot = action == "Looted" or skinning
      loot[slot] = { link = link, count = count, action = action,
        sources = creatureLoot and sources or nil,
        lootSource = creatureLoot and lootSourceName(sources) or nil,
        lootLocation = (creatureLoot or gatheringNode or fishing) and lootLocation() or nil }
    end
  end
  gatheringUntil, gatheringKind = nil, nil
end

--- Attribute a cleared loot slot only if that item actually enters the player's inventory.
---@param event string Native event.
---@param slot number Cleared loot slot.
function module:OnLootSlotCleared(event, slot)
  if not observing or not trackingSources then return end
  local item = loot[slot]
  if item then
    if item.sources and not item.lootSource then
      item.lootSource = lootSourceName(item.sources)
    end
    if item.action then
      local candidate = self:Expect(item.action, item.link, item.count, 1, nil, item)
      if candidate and item.sources and not item.lootSource and InCombatLockdown() then
        retryLootSourceAfterCombat(item)
      end
    end
    loot[slot] = nil
  end
  self:QueueReconcile()
end

--- Recognize localized gathering casts without logging spell reagent or item consumption.
---@param event string Native event.
---@param unit string Casting unit.
---@param castGUID string Cast identity.
---@param spellID number Completed spell.
function module:OnSpellSucceeded(event, unit, castGUID, spellID)
  if not observing or not trackingSources or unit ~= "player" or not self:IsLoggingEnabled() then return end
  local getName = C_Spell and C_Spell.GetSpellName or GetSpellInfo
  local name = getName(spellID)
  for _, id in ipairs({ 2575, 2366, 8613, 7620 }) do
    local professionName = getName(id)
    if name and professionName and name == professionName then
      gatheringUntil = GetTime() + CORRELATION_SECONDS
      gatheringKind = id
      return
    end
  end
end

--- Record the actual item award rather than relying on reward-dialog data or turn-in ordering.
---@param event string Native reward event.
---@param questID number Quest that awarded the item.
---@param link string Actual reward hyperlink.
---@param quantity number Awarded item quantity.
function module:OnQuestLootReceived(event, questID, link, quantity)
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  if type(link) ~= "string" or link == "" or type(quantity) ~= "number" or quantity < 1
    or quantity >= math.huge or quantity ~= math.floor(quantity) then
    prn("Could not identify a confirmed quest reward; its inventory change will remain unattributed.")
    return
  end
  -- QUEST_LOOT_RECEIVED is the native award confirmation, even before QUEST_TURNED_IN.
  local title = questTitle(questID)
  self:ConfirmTransfers("Quest", { { link = link, count = quantity } }, 1, nil,
    { questID = questID, questName = title })
  if not title and type(questID) == "number" and questID > 0 and C_QuestLog
    and C_QuestLog.RequestLoadQuestByID and questTitleRequests[questID] == nil
    and self:GetSettings().sourcesToLog.Quest ~= false then
    questTitleRequests[questID] = true
    pendingQuestTitles = pendingQuestTitles + 1
    self:RegisterEvent("QUEST_DATA_LOAD_RESULT", "OnQuestDataLoaded")
    C_QuestLog.RequestLoadQuestByID(questID)
  end
  self:QueueReconcile()
end

--- Fill recorded quest titles after Blizzard completes an optional metadata request.
---@param event string Native quest-data event.
---@param questID number Loaded quest ID.
---@param success boolean Whether the request succeeded.
function module:OnQuestDataLoaded(event, questID, success)
  if not observing then return end
  if questTitleRequests[questID] ~= true then return end
  questTitleRequests[questID] = false
  pendingQuestTitles = pendingQuestTitles - 1
  if pendingQuestTitles == 0 then self:UnregisterEvent("QUEST_DATA_LOAD_RESULT") end
  local title = success and questTitle(questID)
  if not title then
    prn("Could not load the quest name for Inventory Log (quest " .. questID .. ").")
    return
  end
  for _, entry in ipairs(ledger().entries) do
    if entry.action == "Quest" and entry.questID == questID and not entry.questName then entry.questName = title end
  end
  self:Refresh()
end

--- Capture both sides and the partner of a trade before the native window clears them.
function module:OnTradeUpdated()
  if not observing or not trackingSources or not self:IsLoggingEnabled() or not tradeOpen then return end
  tradeItems = { player = attachments("player"), target = attachments("target"),
    counterparty = tradeItems.counterparty or unitFullName("NPC") }
  self:QueueReconcile()
end

--- Remember the selected legacy auction variant before posting clears its sell-slot data.
function module:OnAuctionSellChanged()
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  local itemID, guid = select(10, GetAuctionSellItemInfo())
  if not itemID and not guid then self:QueueReconcile(); return end
  legacyAuctionLink = guid and C_Item.GetItemLinkByGUID and C_Item.GetItemLinkByGUID(guid)
  if not legacyAuctionLink and snapshot and itemID then
    -- Older clients without GUID links are safe only when the owned item ID has one variant.
    for _, item in pairs(snapshot.items) do
      if item.itemID == itemID then
        if legacyAuctionLink then legacyAuctionLink = nil; break end
        legacyAuctionLink = item.link
      end
    end
  end
  self:QueueReconcile()
end

--- Attribute traded items only after Blizzard announces a successful transaction.
---@param event string Native event.
---@param messageType number Native message identifier.
---@param message string Localized message.
function module:OnInfoMessage(event, messageType, message)
  if not observing or not trackingSources then return end
  if message ~= ERR_TRADE_COMPLETE then return end
  self:ConfirmTransfers("Traded", tradeItems.player or {}, -1, tradeItems.counterparty)
  self:ConfirmTransfers("Trade Received", tradeItems.target or {}, 1, tradeItems.counterparty)
  tradeItems = {}
  self:QueueReconcile()
end

--- Attribute outgoing attachments after the server confirms mail delivery.
function module:OnMailSuccess()
  if not observing or not trackingSources then return end
  local sent, recipient = outgoingMail, outgoingMailRecipient
  outgoingMail, outgoingMailRecipient = {}, nil
  self:ConfirmTransfers("Sent", sent, -1, recipient)
  self:QueueReconcile()
end

--- Release submitted-mail escrow after failure; returning draft items are not new acquisitions.
function module:OnMailFailed()
  if not observing or not trackingSources then return end
  outgoingMail, outgoingMailRecipient = {}, nil
  self:QueueReconcile()
end

--- Cache inbox senders and attachments before native pickup requests remove their information.
---@param event string|nil Native mailbox event, or nil for a baseline or pickup-time refresh.
function module:OnInboxUpdate(event)
  if not observing or not trackingSources then return end
  local previous = inbox
  inbox = {}
  if event == "MAIL_CLOSED" or not GetInboxNumItems or not GetInboxItemLink
    or not GetInboxItem then return end
  if event ~= "MAIL_SHOW" and not (MailFrame and MailFrame:IsShown()) then return end
  local messageCount = GetInboxNumItems()
  -- Removing a message shifts inbox indices; its request token must not belong to the next message.
  if messageCount < #previous then previous = {} end
  for index = 1, messageCount do
    inbox[index] = {}
    local sender = GetInboxHeaderInfo and select(3, GetInboxHeaderInfo(index))
    if sender == "" then sender = nil end
    for slot = 1, (ATTACHMENTS_MAX_RECEIVE or ATTACHMENTS_MAX or 16) do
      local link = GetInboxItemLink(index, slot)
      local count = link and select(4, GetInboxItem(index, slot))
      if link and count and count > 0 then
        local old = previous[index] and previous[index][slot]
        -- Keep the request token across refreshes so repeated pickup clicks cannot double-count a gain.
        inbox[index][slot] = old and old.link == link and old.count == count and old.sender == sender and old
          or { link = link, count = count, sender = sender }
      end
    end
  end
end

--- Track merchant context and refresh accessible bank/trade holdings at native interaction boundaries.
---@param event string Native open/close event.
function module:OnInteraction(event)
  if not observing or not trackingSources or not self:IsLoggingEnabled() then return end
  if event == "MERCHANT_SHOW" then
    -- Automatic sales can run during this event before Blizzard shows MerchantFrame.
    merchantOpen = true
  elseif event == "MERCHANT_CLOSED" then
    merchantOpen = false
  elseif event == "BANKFRAME_OPENED" or event == "GUILDBANKFRAME_OPENED" then
    local alreadyOpen = event == "BANKFRAME_OPENED" and bankOpen or event == "GUILDBANKFRAME_OPENED" and guildBankOpen
    if event == "BANKFRAME_OPENED" then bankOpen = true else guildBankOpen = true end
    -- Opening a bank must not make all of its pre-existing contents look like new deposits.
    if snapshot and not alreadyOpen then
      if event == "BANKFRAME_OPENED" then
        local playerBags, lastBag = {}, 0
        for _, bag in ipairs(Self.ListviewBag:GetInventoryBagIDs()) do
          playerBags[bag], lastBag = true, math.max(lastBag, bag)
        end
        bankBaseline = readBank(playerBags, lastBag, true)
      else
        guildBankBaseline = readGuildBank(true)
      end
    end
  elseif event == "BANKFRAME_CLOSED" or event == "GUILDBANKFRAME_CLOSED" then
    self:Reconcile()
    if event == "BANKFRAME_CLOSED" then
      bankOpen = false
      bankBaseline = nil
      if snapshot then snapshot.bank = {} end
    else
      guildBankOpen = false
      guildBankBaseline = nil
      if snapshot then snapshot.guildBank = {} end
    end
  elseif event == "TRADE_SHOW" then
    tradeOpen = true
    tradeItems = { counterparty = unitFullName("NPC") }
  elseif event == "TRADE_CLOSED" then
    tradeOpen = false
  end

  self:QueueReconcile()
end

--- Reconcile guild-bank updates with nearby player bag changes.
function module:OnGuildBankUpdate()
  if observing and guildBankOpen then self:QueueReconcile() end
end

--- Renew a confirmed request, restoring it if it expired while the native dialog was open.
---@param candidate table Pending action.
local function renewExpectedAction(candidate)
  candidate.expires = GetTime() + CORRELATION_SECONDS
  for _, entry in ipairs(pending) do
    if entry == candidate then module:QueueReconcile(); return end
  end
  pending[#pending + 1] = candidate
  module:QueueReconcile()
end

--- Observe protected requests without initiating any protected action ourselves.
function module:InstallHooks()
  --- Remember sold quantities from the last stable bag slots.
  ---@param bag number Bag identifier.
  ---@param slot number Slot identifier.
  ---@param onSelf boolean|nil True when explicitly using rather than selling the item.
  local function sold(bag, slot, onSelf)
    if not observing or not trackingSources or onSelf or not module:IsLoggingEnabled()
      or not (merchantOpen or (MerchantFrame and MerchantFrame:IsShown())) then return end
    local item = snapshot and snapshot.slots[bag .. ":" .. slot]
    if item then module:Expect("Sold", item.link, item.count, -1, item.item) end
  end
  self:SecureHook(C_Container, "UseContainerItem", sold)
  if BuyMerchantItem then
    --- Attribute only confirmed gains, using the requested units or the vendor's default bundle.
    ---@param index number Merchant item index.
    ---@param quantity number|nil Explicit units; nil buys the displayed bundle.
    self:SecureHook("BuyMerchantItem", function(index, quantity)
      if not observing or not trackingSources or not module:IsLoggingEnabled() then return end
      local link = GetMerchantItemLink(index)
      if quantity == nil then
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
          local info = C_MerchantFrame.GetItemInfo(index)
          quantity = info and info.stackCount
        elseif GetMerchantItemInfo then
          quantity = select(4, GetMerchantItemInfo(index))
        end
      end
      if not link or not quantity or quantity <= 0 then
        prn("Could not identify the requested vendor purchase; its inventory change will remain unattributed.")
        return
      end
      module:Expect("Purchased", link, quantity, 1)
      module:OnAcquiredBagUpdate()
    end)
  end
  if C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then
    --- Observe Blizzard's bulk sale without bypassing its own eligibility checks.
    self:SecureHook(C_MerchantFrame, "SellAllJunkItems", function()
      if not observing or not trackingSources or not module:IsLoggingEnabled() or not snapshot
        or not (merchantOpen or (MerchantFrame and MerchantFrame:IsShown())) then return end
      for _, item in pairs(snapshot.items) do
        if item.quality == 0 then module:Expect("Sold", item.link, item.count, -1) end
      end
    end)
  end
  if DeleteCursorItem then
    --- Confirm deletion through the matching negative delta.
    self:SecureHook("DeleteCursorItem", function()
      if not observing or not trackingSources then return end
      local item = snapshot and snapshot.items[itemIdentity(lastCursorLink)]
      if item then module:Expect("Destroyed", item.link, item.count, -1) end
      module:QueueReconcile()
    end)
  end
  if SendMail then
    --- Keep the submitted recipient and draft until MAIL_SEND_SUCCESS confirms delivery.
    ---@param recipient string Mail recipient passed to Blizzard's send request.
    self:SecureHook("SendMail", function(recipient)
      if observing and trackingSources and module:IsLoggingEnabled() then
        outgoingMail = attachments("mail")
        outgoingMailRecipient = recipient
        module:Reconcile()
      end
    end)
  end
  --- Correlate requested inbox attachments with actual gains, not merely opening or returning mail.
  ---@param index number Inbox message index.
  ---@param slot number|nil Attachment index; nil requests all attachments.
  local function receivedMail(index, slot)
    if not observing or not trackingSources or not module:IsLoggingEnabled() then return end
    local items = inbox[index]
    local refresh = not items or not next(items) or (slot and not items[slot])
    if GetInboxNumItems and GetInboxItemLink and GetInboxItem then
      local sender = GetInboxHeaderInfo and select(3, GetInboxHeaderInfo(index))
      local reindexed = GetInboxNumItems() < #inbox
      if sender == "" then sender = nil end
      for attachment = slot or 1, slot or (ATTACHMENTS_MAX_RECEIVE or ATTACHMENTS_MAX or 16) do
        local link = GetInboxItemLink(index, attachment)
        local count = link and select(4, GetInboxItem(index, attachment))
        if link and count and count > 0 then
          local old = items and items[attachment]
          -- A removed message can shift another into the same index before MAIL_INBOX_UPDATE.
          if reindexed or not old or old.link ~= link
            or old.count ~= count or old.sender ~= sender then
            refresh = true
            break
          end
        end
      end
    end
    -- Keep cached attachments when the native pickup already hid their live data.
    if refresh then
      module:OnInboxUpdate()
      items = inbox[index]
    end
    if not items or (slot and not items[slot]) then
      prn("Could not identify the requested mail attachments; their inventory changes will remain unattributed.")
      return
    end
    for attachment, item in pairs(items) do
      if not slot or attachment == slot then
        if not item.request or item.request.remaining == 0 or item.request.expires < GetTime() then
          local auction = isAuctionSender(item.sender)
          item.request = module:Expect(auction and "Auction" or "Mail", item.link, item.count, 1, nil, nil, item.sender)
        end
      end
    end
    module:OnAcquiredBagUpdate()
  end
  if TakeInboxItem then
    --- Observe a single native attachment pickup, including the legacy default attachment.
    ---@param index number Inbox message index.
    ---@param slot number|nil Attachment index.
    self:SecureHook("TakeInboxItem", function(index, slot) receivedMail(index, slot or 1) end)
  end
  if AutoLootMailItem then self:SecureHook("AutoLootMailItem", receivedMail) end
  --- Capture auction requests; failed/cancelled requests have no matching item loss.
  ---@param location table Native item location.
  ---@param duration number Listing duration.
  ---@param quantity number Requested quantity.
  local function auctioned(location, duration, quantity)
    if not observing or not trackingSources or not module:IsLoggingEnabled()
      or not snapshot or not location:IsBagAndSlot() then return end
    local bag, slot = location:GetBagAndSlot()
    local item = snapshot.slots[bag .. ":" .. slot]
    if item then
      auctionRequests[bag .. ":" .. slot] = module:Expect("Auctioned", item.link, quantity, -1, item.item)
    end
  end
  --- Refresh a delayed confirmation without counting Post and ConfirmPost as two transactions.
  ---@param location table Native item location.
  ---@param duration number Listing duration.
  ---@param quantity number Confirmed quantity.
  local function auctionConfirmed(location, duration, quantity)
    if not observing or not trackingSources or not module:IsLoggingEnabled() or not location:IsBagAndSlot() then return end
    local bag, slot = location:GetBagAndSlot()
    local candidate = auctionRequests[bag .. ":" .. slot]
    if candidate and candidate.remaining == quantity then
      renewExpectedAction(candidate)
    else
      auctioned(location, duration, quantity)
    end
  end
  if C_AuctionHouse then
    for _, method in ipairs({ "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity" }) do
      if C_AuctionHouse[method] then
        self:SecureHook(C_AuctionHouse, method, method:match("^Confirm") and auctionConfirmed or auctioned)
      end
    end
  end
  if PostAuction or StartAuction then
    --- Observe legacy posting requests; the selected sell slot still belongs to the player's bags.
    ---@param minimumBid number Minimum bid.
    ---@param buyout number Buyout.
    ---@param duration number Listing duration.
    ---@param stackSize number Items per listing.
    ---@param numStacks number Number of listings.
    ---@param confirmed boolean|nil Whether this is a delayed native confirmation.
    local function legacyPosted(minimumBid, buyout, duration, stackSize, numStacks, confirmed)
      if not observing or not trackingSources or not module:IsLoggingEnabled() or not legacyAuctionLink then return end
      local quantity = stackSize * numStacks
      if confirmed and legacyAuctionRequest and legacyAuctionRequest.link == legacyAuctionLink
        and legacyAuctionRequest.remaining == quantity then
        renewExpectedAction(legacyAuctionRequest)
      else
        legacyAuctionRequest = module:Expect("Auctioned", legacyAuctionLink, quantity, -1)
      end
    end
    if PostAuction then self:SecureHook("PostAuction", legacyPosted) end
    if StartAuction then self:SecureHook("StartAuction", legacyPosted) end
  end
end

--- Keep profile callbacks available even while the logging module is disabled.
function module:OnInitialize()
  self:MigrateCharacterSettings(Self.db.char)
  Self.db.RegisterCallback(self, "OnProfileChanged", "SyncProfile")
  Self.db.RegisterCallback(self, "OnProfileCopied", "SyncProfile")
  Self.db.RegisterCallback(self, "OnProfileReset", "SyncProfile")
  self:SetEnabledState(self:IsLoggingEnabled())
end

--- Start observation and periodic maintenance independently of replacement bags.
function module:OnEnable()
  if not self:IsLoggingEnabled() then self:Disable(); return end
  self:InstallHooks()
  observing = true
  self:ResetTracking()
  self:Purge()
  self:ScheduleRepeatingTimer("Purge", 300)
end

--- Stop observations and hide the ledger when the module or its parent is disabled.
function module:OnDisable()
  -- AceAddon preserves a child's desired enabledState when its parent shuts down.
  observing, trackingSources = false, false
  self:UnregisterAllEvents()
  if reconcileQueue then reconcileQueue:CancelAll() end
  if lootSourceQueue then lootSourceQueue:CancelAll() end
  self:CancelAllTimers()
  -- Blizzard secure hooks cannot be removed; AceHook stops dispatching their observation callbacks.
  self:UnhookAll()
  merchantOpen, bankOpen, guildBankOpen, tradeOpen = false, false, false, false
  pending, metadataCache, identityCache, auctionRequests = {}, {}, {}, {}
  bankBaseline, guildBankBaseline = nil, nil
  loot, tradeItems, outgoingMail = {}, {}, {}
  lootSourceRetries, questTitleRequests = {}, {}
  pendingQuestTitles = 0
  legacyAuctionLink, legacyAuctionRequest, outgoingMailRecipient = nil, nil, nil
  lastCursorLink, gatheringUntil, gatheringKind = nil, nil, nil
  snapshot, inbox = nil, {}
  if window then window:Hide() end
end

--- Select newest-first entries using the ledger's action, binding, and normal item-category filters.
---@param query string Search text.
---@return table entries Matching saved entries, newest first.
function module:GetFilteredEntries(query)
  local data, entries = ledger(), {}
  query = query:lower()
  for index = #data.entries, 1, -1 do
    local entry = data.entries[index]
    if data.actions[entry.action] ~= false and data.bindings[entry.binding or "unbound"] ~= false
      and data.categories[entry.category or "other"] ~= false
      and (query == "" or (entry.name or entry.link):lower():find(query, 1, true)) then
      entries[#entries + 1] = entry
    end
  end
  return entries
end

--- Format signed quantities without guessing missing counts or displaying redundant singleton counts.
---@param entry table Saved ledger entry.
---@param includeSingle boolean|nil Include nonstackable singletons in detailed tooltips.
---@return string text Quantity, or empty when unknown or redundant.
local function quantityText(entry, includeSingle)
  local count = entry.quantity
  if type(count) ~= "number" or count < 1 or count >= math.huge or count ~= math.floor(count) then return "" end
  if not includeSingle and count == 1 and entry.stackSize == 1 then return "" end
  local sign = entry.direction == 1 and "+" or entry.direction == -1 and "-" or ""
  return sign .. count
end

--- Populate only viewport rows; thousands of saved records do not create thousands of widgets.
local function renderViewport()
  local first = math.floor(window.scroll:GetVerticalScroll() / ROW_HEIGHT) + 1
  local count = math.ceil(window.scroll:GetHeight() / ROW_HEIGHT) + 1
  -- Inherit Send Mail's dark parchment text color, keeping the ledger's compact font sizes.
  local font = MailTextFontNormal:GetFont()
  for index = 1, math.max(count, #window.rows) do
    local row = window.rows[index]
    if not row and index <= count then
      row = CreateFrame("Button", nil, window.scrollChild)
      window.rows[index] = row
      row:SetHeight(ROW_HEIGHT)
      row.shade = row:CreateTexture(nil, "BACKGROUND")
      row.shade:SetPoint("TOPLEFT", 0, -1)
      row.shade:SetPoint("BOTTOMRIGHT", 0, 1)
      row.shade:SetColorTexture(1, 1, 1, 1)
      row.quantity = row:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
      row.quantity:SetFont(font, 9)
      row.quantity:SetPoint("LEFT", 0, 0)
      -- Borrow five pixels from Item so signed two-digit quantities fit in native fonts.
      row.quantity:SetWidth(23)
      row.quantity:SetWordWrap(false)
      row.quantity:SetJustifyH("RIGHT")
      row.timestamp = row:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
      row.timestamp:SetFont(font, 7)
      row.timestamp:SetWidth(59)
      row.timestamp:SetPoint("RIGHT", 0, 0)
      row.timestamp:SetWordWrap(false)
      row.timestamp:SetJustifyH("LEFT")
      row.icon = row:CreateTexture(nil, "ARTWORK")
      row.icon:SetSize(16, 16)
      row.icon:SetPoint("LEFT", 29, 0)
      row.item = row:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
      row.item:SetFont(font, 9)
      row.item:SetPoint("LEFT", 49, 0)
      row.item:SetPoint("RIGHT", -140, 0)
      row.item:SetHeight(ROW_HEIGHT - 2)
      row.item:SetJustifyH("LEFT")
      row.action = row:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
      row.action:SetFont(font, 9)
      row.action:SetPoint("LEFT", 208, 0)
      row.action:SetWidth(69)
      row.action:SetHeight(12)
      row.action:SetWordWrap(false)
      row.action:SetJustifyH("LEFT")
      row.counterparty = row:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
      row.counterparty:SetFont(font, 7)
      row.counterparty:SetPoint("LEFT", 208, -6)
      row.counterparty:SetWidth(69)
      row.counterparty:SetHeight(10)
      row.counterparty:SetWordWrap(false)
      row.counterparty:SetJustifyH("LEFT")
      row.lootLocation = row:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
      row.lootLocation:SetFont(font, 6)
      row.lootLocation:SetPoint("LEFT", 208, -8)
      row.lootLocation:SetWidth(69)
      row.lootLocation:SetHeight(7)
      row.lootLocation:SetWordWrap(false)
      row.lootLocation:SetJustifyH("LEFT")
      --- Show full quantities and item details, including items no longer in any bag.
      ---@param button table Visible ledger row.
      row:SetScript("OnEnter", function(button)
        local entry = button.entry
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(entry.link)
        local quantity = quantityText(entry, true)
        if quantity ~= "" then GameTooltip:AddLine("Quantity: " .. quantity, 1, 1, 1) end
        if entry.action == "Quest" and entry.questName then
          GameTooltip:AddLine("Quest: " .. entry.questName, 1, 1, 1, true)
        end
        if entry.action == "Mail" or entry.action == "Auction" then
          GameTooltip:AddLine(entry.counterparty and ("Mail from: " .. entry.counterparty)
            or "Mail received (sender unavailable)", 1, 1, 1, true)
        elseif entry.counterparty then
          local label = entry.action == "Sent" and "Sent to: "
            or (entry.direction < 0 and "Traded to: " or "Traded from: ")
          GameTooltip:AddLine(label .. entry.counterparty, 1, 1, 1, true)
        end
        if entry.action == "Looted" or entry.action == "Gathered" then
          if entry.lootSource then
            local label = entry.action == "Gathered" and "Skinned from: " or "Looted from: "
            GameTooltip:AddLine(label .. entry.lootSource, 1, 1, 1, true)
          end
          if entry.lootLocation then GameTooltip:AddLine("Location: " .. entry.lootLocation, 1, 1, 1, true) end
        end
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", GameTooltip_Hide)
      --- Preserve normal chat-link insertion and modified item clicks.
      row:SetScript("OnClick", function(button)
        HandleModifiedItemClick(button.entry.link)
      end)
    end
    if row then
      local entry = index <= count and window.filtered[first + index - 1]
      row:SetShown(entry ~= nil and entry ~= false)
      if entry then
        row.entry = entry
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", window.scrollChild, "TOPLEFT", 0, -(first + index - 2) * ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", window.scrollChild, "TOPRIGHT", 0, -(first + index - 2) * ROW_HEIGHT)
        -- Stripe by filtered entry position, not the recycled widget, so colors stay stable while scrolling.
        local gradient = window.rowGradients[(first + index) % 2 + 1]
        row.shade:SetGradient("HORIZONTAL", gradient[1], gradient[2])
        row.quantity:SetText(quantityText(entry))
        if entry.direction == 1 then
          row.quantity:SetTextColor(GREEN_FONT_COLOR.r, GREEN_FONT_COLOR.g, GREEN_FONT_COLOR.b)
        elseif entry.direction == -1 then
          row.quantity:SetTextColor(RED_FONT_COLOR.r, RED_FONT_COLOR.g, RED_FONT_COLOR.b)
        else
          row.quantity:SetTextColor(MailTextFontNormal:GetTextColor())
        end
        -- A deliberately narrow Qty. column must not turn larger known counts into misleading ellipses.
        if row.quantity:GetStringWidth() > row.quantity:GetWidth() then row.quantity:SetText("") end
        row.timestamp:SetText(date("%m/%d %I:%M%p", entry.timestamp):lower())
        row.icon:SetTexture(entry.icon or PAPER_ICON)
        row.item:SetText(entry.link)
        local counterparty = (entry.action == "Mail" or entry.action == "Auction" or entry.action == "Sent"
          or entry.action == "Traded" or entry.action == "Trade Received")
          and entry.counterparty
        local secondary = counterparty or (entry.action == "Quest" and entry.questName)
        local creatureLoot = entry.action == "Looted" or entry.action == "Gathered"
        local source = creatureLoot and entry.lootSource
        local location = creatureLoot and entry.lootLocation
        local hasLootDetails = source or location
        row.action:ClearAllPoints()
        row.action:SetPoint("LEFT", 208, hasLootDetails and (source and 7.5 or 5) or secondary and 5 or 0)
        row.action:SetFont(font, hasLootDetails and 7 or 9)
        row.action:SetHeight(hasLootDetails and 8 or 12)
        row.action:SetText(actionNames[entry.action] or entry.action)
        -- Longer action names must fit the fixed-width column without overlapping the timestamp.
        local actionSize = hasLootDetails and 7 or 9
        while actionSize > 6 and row.action:GetStringWidth() > row.action:GetWidth() do
          actionSize = actionSize - 1
          row.action:SetFont(font, actionSize)
        end
        row.counterparty:ClearAllPoints()
        row.counterparty:SetPoint("LEFT", 208, hasLootDetails and 0 or -6)
        row.counterparty:SetFont(font, hasLootDetails and 6 or 7)
        row.counterparty:SetHeight(hasLootDetails and 7 or 10)
        local detail = source or secondary
        row.counterparty:SetText(detail or "")
        row.counterparty:SetShown(detail ~= nil and detail ~= false)
        row.lootLocation:ClearAllPoints()
        row.lootLocation:SetPoint("LEFT", 208, source and -8 or -6)
        row.lootLocation:SetText(location or "")
        row.lootLocation:SetShown(location ~= nil and location ~= false)
      end
    end
  end
end

--- Refresh visible results without disturbing the user's scroll position.
function module:Refresh()
  if not observing or not window or not window:IsShown() then return end
  for _, entry in ipairs(ledger().entries) do
    if entry.action == "Quest" and not entry.questName then entry.questName = questTitle(entry.questID) end
    if not entry.name or not entry.category or not entry.stackSize then
      local item = Self.ListviewBag:GetInventoryLogMetadata(nil, nil,
        { hyperlink = entry.link, isBound = entry.binding == "soulbound" })
      entry.name, entry.icon, entry.category = entry.name or item.name, entry.icon or item.icon,
        entry.category or item.category
      entry.stackSize = item.stackSize
    end
  end
  window.filtered = self:GetFilteredEntries(window.search:GetText() or "")
  Self.ListviewBag:UpdateInventoryLogFiltersLabel(window.filters, self)
  window.scrollChild:SetHeight(math.max(1, #window.filtered * ROW_HEIGHT))
  local maximum = math.max(0, #window.filtered * ROW_HEIGHT - window.scroll:GetHeight())
  window.scroll:SetVerticalScroll(math.min(window.scroll:GetVerticalScroll(), maximum))
  renderViewport()
  window.empty:SetShown(#window.filtered == 0)
  window.empty:SetText((self:IsLoggingEnabled() or #ledger().entries > 0) and "No matching inventory log entries."
    or "Inventory logging is disabled.\nEnable Inventory Log in Inventory settings or the bag menu.")
end

--- Reuse Send Mail's native chrome, input borders, stationery, and scrollbar for the ledger.
local function createWindow()
  window = CreateFrame("Frame", "SlackHacksInventoryLogFrame", UIParent, "ButtonFrameTemplate")
  window.rowGradients = {
    { CreateColor(0, 0, 0, 0.28), CreateColor(0, 0, 0, 0.14) },
    { CreateColor(0, 0, 0, 0.18), CreateColor(0, 0, 0, 0.08) },
  }
  window:SetWidth(410)
  window:SetPoint("CENTER")
  window:SetFrameStrata("DIALOG")
  window:SetToplevel(true)
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  window:SetScript("OnDragStart", window.StartMoving)
  window:SetScript("OnDragStop", window.StopMovingOrSizing)
  window:SetTitle("Inventory Log")
  window:SetPortraitToAsset(PAPER_ICON)
  ButtonFrameTemplate_HideButtonBar(window)
  window.header = CreateFrame("Frame", nil, window)
  window.header:SetPoint("TOPLEFT", 12, -28)
  window.header:SetPoint("TOPRIGHT", -14, -28)
  window.header:SetHeight(26)
  -- BagSearchBoxTemplate inherits this look, but its OnHide clears Blizzard's global bag search.
  window.search = CreateFrame("EditBox", "SlackHacksInventoryLogSearch", window.header, "SearchBoxTemplate")
  window.search:SetSize(182, 20)
  window.search:SetPoint("TOPLEFT", 68, 0)
  window.search:SetAutoFocus(false)
  window.search:SetFontObject(ChatFontNormal)
  -- Retain native search/clear behavior, but use SendMailSubjectEditBox's rectangular input artwork.
  for _, part in ipairs({ { "Left", 0, 0.0625 }, { "Middle", 0.0625, 0.9375 },
    { "Right", 0.9375, 1 } }) do
    local texture = window.search[part[1]]
    texture:SetTexture("Interface\\Common\\Common-Input-Border")
    texture:SetTexCoord(part[2], part[3], 0, 0.625)
  end
  window.search.Left:ClearAllPoints()
  window.search.Left:SetSize(8, 20)
  window.search.Left:SetPoint("TOPLEFT", -8, 0)
  window.search.Right:ClearAllPoints()
  window.search.Right:SetSize(8, 20)
  window.search.Right:SetPoint("TOPRIGHT", 8, 0)
  --- Apply ledger search without changing Blizzard's global bag-search state.
  window.search:SetScript("OnTextChanged", function(editBox)
    SearchBoxTemplate_OnTextChanged(editBox)
    window.scroll:SetVerticalScroll(0)
    module:Refresh()
  end)
  if MenuUtil and MenuUtil.CreateContextMenu then
    window.filters = CreateFrame("DropdownButton", "SlackHacksInventoryLogFilters", window.header,
      "WowStyle1DropdownTemplate")
    window.filters:SetWidth(118)
    window.filters:SetPoint("TOPRIGHT", 0, 2)
    --- Build the same native filter menu as the bag, substituting Actions for Flags.
    window.filters:SetupMenu(function(anchor, root)
      Self.ListviewBag:OpenInventoryLogFilters(anchor, root, module)
    end)
    window.filters:OverrideText("Filters")
  else
    window.filters = CreateFrame("Frame", "SlackHacksInventoryLogFilters", window.header, "UIDropDownMenuTemplate")
    window.filters.legacy = true
    window.filters:SetPoint("TOPRIGHT", 18, 4)
    UIDropDownMenu_SetWidth(window.filters, 104)
    UIDropDownMenu_SetText(window.filters, "Filters")
    --- Open the shared legacy filter menu on clients without modern dropdowns.
    _G[window.filters:GetName() .. "Button"]:SetScript("OnClick", function()
      Self.ListviewBag:OpenInventoryLogFilters(window.filters, nil, module)
    end)
  end
  window.columns = CreateFrame("Frame", nil, window)
  window.columns:SetPoint("TOPLEFT", 12, -64)
  window.columns:SetPoint("TOPRIGHT", -32, -64)
  window.columns:SetHeight(16)
  -- Align Item with its link text, leaving the icon's header space for the wider Qty. label.
  local positions = { 0, 49, 208, 283 }
  for index, label in ipairs({ "Qty.", "Item", "Action", "Timestamp" }) do
    local heading = window.columns:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
    heading:SetPoint("BOTTOMLEFT", positions[index], 0)
    heading:SetText(label)
  end
  window.scroll = CreateFrame("ScrollFrame", "SlackHacksInventoryLogScroll", window, "ScrollFrameTemplate")
  window.scroll:SetPoint("TOPLEFT", 12, -84)
  window.scroll:SetPoint("BOTTOMRIGHT", -32, 16)
  window.scroll.ScrollBar:ClearAllPoints()
  window.scroll.ScrollBar:SetPoint("TOPLEFT", window.scroll, "TOPRIGHT", 10, -4)
  window.scroll.ScrollBar:SetPoint("BOTTOMLEFT", window.scroll, "BOTTOMRIGHT", 10, 3)
  -- Send Mail uses two stationery pieces, not the inbox's UI-MailFrameBG texture.
  window.stationeryLeft = window.scroll:CreateTexture(nil, "BACKGROUND")
  window.stationeryLeft:SetTexture("Interface\\Stationery\\stationerytest1")
  window.stationeryLeft:SetPoint("TOPLEFT")
  window.stationeryLeft:SetPoint("BOTTOMLEFT")
  window.stationeryLeft:SetWidth(366 * 252 / 316)
  window.stationeryRight = window.scroll:CreateTexture(nil, "BACKGROUND")
  window.stationeryRight:SetTexture("Interface\\Stationery\\stationerytest2")
  window.stationeryRight:SetPoint("TOPLEFT", window.stationeryLeft, "TOPRIGHT")
  window.stationeryRight:SetPoint("BOTTOMRIGHT")
  window.scrollChild = CreateFrame("Frame", nil, window.scroll)
  -- The stationery's transparent right edge is not usable paper; keep row shading and text inside it.
  window.scrollChild:SetSize(366 - 24, 1)
  window.scroll:SetScrollChild(window.scrollChild)
  window.rows, window.filtered = {}, {}
  window.scroll:HookScript("OnVerticalScroll", renderViewport)
  window.empty = window:CreateFontString(nil, "ARTWORK", "MailTextFontNormal")
  window.empty:SetPoint("TOPLEFT", window.scroll, "TOPLEFT", 12, -12)
  window.empty:SetPoint("TOPRIGHT", window.scroll, "TOPRIGHT", -12, -12)
  window.empty:SetJustifyH("CENTER")
  --- Refit the ledger and update results each time it is opened.
  window:SetScript("OnShow", function()
    if observing then module:RegisterEvent("GET_ITEM_INFO_RECEIVED", "Refresh") end
    -- MailFrame is load-on-demand; its native ButtonFrameTemplate height is 424 before it loads.
    window:SetHeight(math.min((MailFrame and MailFrame:GetHeight() or 424) * 1.5, UIParent:GetHeight() * 0.9))
    module:Refresh()
  end)
  --- Stop listening for item metadata while the ledger is hidden.
  window:SetScript("OnHide", function()
    module:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
  end)
  window:Hide()
  table.insert(UISpecialFrames, window:GetName())
end

--- Open the ledger only after disabled logging is confirmed and enabled.
function module:Open()
  if self:IsLoggingEnabled() then
    if not window then createWindow() end
    window:Show()
    window:Raise()
    self:Refresh()
    return
  end
  if window then window:Hide() end
  local id = "SLACKHACKS_ENABLE_INVENTORY_LOG"
  StaticPopupDialogs[id] = {
    text = "Inventory logging is disabled. Enable Inventory Log?",
    button1 = YES,
    button2 = NO,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    --- Enable the confirmed profile, then open its ledger.
    ---@param _ table Confirmation dialog.
    ---@param data table Captured profile and settings.
    OnAccept = function(_, data)
      if Self.db.profile ~= data.profile or module:GetSettings() ~= data.settings then
        prn("The profile changed; Inventory Log was not enabled or opened.")
        return
      end
      if not module:IsLoggingEnabled() then module:SetLoggingEnabled(true) end
      module:Open()
    end,
  }
  if not StaticPopup_Show(id, nil, nil, { profile = Self.db.profile, settings = self:GetSettings() }) then
    prn("The Inventory Log enable confirmation could not be shown; logging remains disabled.")
  end
end

--- Add the open action to shared modern or legacy bag menus.
---@param root table|nil Modern menu root.
---@param menu table|nil Legacy menu entries.
function module:AddMenu(root, menu)
  --- Open this character's ledger and offer to enable disabled logging.
  local function open() module:Open() end
  if root then
    root:CreateButton("Open Inventory Log", open)
  else
    menu[#menu + 1] = { text = "Open Inventory Log", notCheckable = true, func = open }
  end
end

--- Turn the footer's capacity-adjacent icon into an accessible ledger button.
---@param button table Native button.
function module:ConfigureButton(button)
  button:SetNormalTexture(PAPER_ICON)
  button:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  --- Explain the ledger and the current observation preference.
  button:SetScript("OnEnter", function(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText("Inventory Log")
    GameTooltip:AddLine("View recent item activity.", 1, 1, 1)
    if not module:IsLoggingEnabled() then
      GameTooltip:AddLine("Enable Inventory Log to open the window. You will be asked to confirm.",
        1, 0.82, 0, true)
    end
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", GameTooltip_Hide)
  --- Open the ledger and offer to enable disabled logging.
  button:SetScript("OnClick", function() module:Open() end)
end
