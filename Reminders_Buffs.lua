setfenv(1, _G.SlackHacks)

--[[
  Reminds the player to keep up raid/dungeon consumables (food, flask, oil, augment rune) by showing
  clickable icons out of combat. Aura events only invalidate the cache; a 0.5-second check coalesces
  scans and updates duration/expiration warnings without repeatedly rebuilding secure buttons.
  Combat hides every reminder and stops tracking; leaving combat starts a fresh out-of-combat check.

  A sub-module of Reminders (Reminders.lua): it only shows while both its own setting and the Reminders master
  switch are on.
]]--

local module = Self:NewModule("Buffs", "AceEvent-3.0")
Self.Buffs = module

local AURA_BUTTON_WIDTH = 30

local MYTHIC_DUNGEON_DIFFICULTY_IDS = { [8] = true, [23] = true } -- Mythic Keystone, Mythic (non-keystone)
local RAID_DIFFICULTY_IDS = { [14] = true, [15] = true, [16] = true } -- Normal, Heroic, Mythic raid (excludes LFR = 17)

local MYTHIC_DUNGEON_THRESHOLD_SECONDS = 40 * 60
local RAID_THRESHOLD_SECONDS = 15 * 60
local runeBuffIDSet = {}
local foodBuffIDSet = { [1284617] = true }
local flaskBuffIDSet = { [1235057] = true, [1235111] = true, [1235110] = true, [1235108] = true }
local foodBuffName = C_Spell and C_Spell.GetSpellName(104280)

-- Buff categories, in display order. `itemNames` key into StaticData's ITEM_NAMES table.
local BUFF_CATEGORIES = {
  {
    dbKey = "food",
    label = "Food",
    icon = 133943,
    itemNames = FOOD_ITEM_NAMES,
    itemIDs = FOOD_ITEM_IDS,
    matchAura = function(auraName, spellID)
      if foodBuffIDSet[spellID] or (foodBuffName and auraName == foodBuffName) then return true end
      return type(auraName) == "string" and auraName:find("Well Fed", 1, true) ~= nil
    end,
  },
  {
    dbKey = "flask",
    label = "Flask",
    icon = 132380,
    itemNames = FLASK_ITEM_NAMES,
    itemIDs = FLASK_ITEM_IDS,
    matchAura = function(auraName, spellID, itemNameSet)
      return flaskBuffIDSet[spellID] == true or itemNameSet[auraName] == true
    end,
  },
  {
    dbKey = "oil",
    label = "Oil",
    icon = 7548987,
    itemNames = OIL_ITEM_NAMES,
    itemIDs = OIL_ITEM_IDS,
    matchAura = function(_, spellID) return spellID == 1237006 end,
  },
  {
    dbKey = "rune",
    label = "Augment Rune",
    icon = 4549099,
    itemNames = RUNE_ITEM_NAMES,
    itemIDs = RUNE_ITEM_IDS,
    matchAura = function(_, spellID) return runeBuffIDSet[spellID] == true end,
  },
}

for _, category in ipairs(BUFF_CATEGORIES) do
  local itemNameSet = {}
  for _, itemName in ipairs(category.itemNames) do
    itemNameSet[itemName] = true
  end
  category.itemNameSet = itemNameSet
end

for _, spellID in ipairs(RUNE_BUFF_IDS) do
  runeBuffIDSet[spellID] = true
end

local container
local iconButtons = {}
local selection
local editModeDialog
local isEditing = false
local menuFrame
local menuRows = {}
local menuCloseTimer
local auraEventRegistered = false
local trackedAuras = {}
local cachedAuraExpirations = {}
local auraCacheInitialized = false
local auraCheckTimer
local auraDirty = true
local displayedCategories
local auraScanRestricted = false

--- Returns whether a value is restricted by the client.
---@param value any Value to inspect.
---@return boolean secret Whether the value cannot be inspected.
local function isSecret(value)
  return issecretvalue and issecretvalue(value) or false
end

local function closeContextMenu()
  if InCombatLockdown() then return end
  if menuCloseTimer then
    menuCloseTimer:Cancel()
    menuCloseTimer = nil
  end
  if menuFrame then
    menuFrame:Hide()
    menuFrame.anchorButton = nil
    menuFrame.category = nil
  end
end

--- Closes the menu shortly after the mouse leaves both the anchor icon and the menu panel.
local function scheduleMenuClose()
  if menuCloseTimer then
    menuCloseTimer:Cancel()
  end
  menuCloseTimer = C_Timer.NewTimer(0.25, function()
    menuCloseTimer = nil
    if not menuFrame then return end
    if menuFrame:IsMouseOver() then return end
    local anchor = menuFrame.anchorButton
    if anchor and anchor:IsMouseOver() then return end
    closeContextMenu()
  end)
end

local function cancelMenuClose()
  if menuCloseTimer then
    menuCloseTimer:Cancel()
    menuCloseTimer = nil
  end
end

local QUALITY_ATLAS_BY_ITEM_ID = {
  [241320] = "Professions-Icon-Quality-12-Tier2-Inv",
  [241321] = "Professions-Icon-Quality-12-Tier1-Inv",
  [241322] = "Professions-Icon-Quality-12-Tier2-Inv",
  [241323] = "Professions-Icon-Quality-12-Tier1-Inv",
  [241324] = "Professions-Icon-Quality-12-Tier2-Inv",
  [241325] = "Professions-Icon-Quality-12-Tier1-Inv",
  [241326] = "Professions-Icon-Quality-12-Tier2-Inv",
  [241327] = "Professions-Icon-Quality-12-Tier1-Inv",
  [243733] = "Professions-Icon-Quality-12-Tier1-Inv",
  [243734] = "Professions-Icon-Quality-12-Tier2-Inv",
}

--- Updates Blizzard's proc glow only when its requested state changes.
---@param button table Reminder button.
---@param enabled boolean Whether to show the glow.
local function setNativeOverlayGlow(button, enabled)
  enabled = not not enabled
  if button.reminderGlowEnabled == enabled then return end
  button.reminderGlowEnabled = enabled
  if ActionButtonSpellAlertManager then
    if enabled then
      ActionButtonSpellAlertManager:ShowAlert(button)
    else
      ActionButtonSpellAlertManager:HideAlert(button)
    end
  elseif enabled and ActionButton_ShowOverlayGlow then
    ActionButton_ShowOverlayGlow(button)
  elseif not enabled and ActionButton_HideOverlayGlow then
    ActionButton_HideOverlayGlow(button)
  end
end

local function categoryItemIDs(category)
  if category.resolvedItemIDs then return category.resolvedItemIDs end

  local ids, seen = {}, {}
  for _, itemName in ipairs(category.itemNames) do
    local itemID = ITEM_NAMES and ITEM_NAMES[itemName]
    if itemID and not seen[itemID] then
      seen[itemID] = true
      table.insert(ids, itemID)
    end
  end
  for _, itemID in ipairs(category.itemIDs or {}) do
    if not seen[itemID] then
      seen[itemID] = true
      table.insert(ids, itemID)
    end
  end
  category.resolvedItemIDs = ids
  return category.resolvedItemIDs
end

local function categoryIcon(category)
  return category.icon or SLACKHACKS_ICON
end

local function lastUsedItems()
  local buffs = db.profile.reminders.buffs
  buffs.lastUsedItems = buffs.lastUsedItems or {}
  return buffs.lastUsedItems
end

local function lastUsedItemID(category)
  return lastUsedItems()[category.dbKey]
end

--- Returns false if a secret aura (e.g. right as a Mythic+ key or encounter starts) aborted the scan
--- partway through, so the caller knows not to trust it as a complete picture of the player's auras.
---@param callback function Receives each aura and reports whether its fields are readable.
---@return boolean complete Whether the entire scan completed.
---@return string|nil reason API error details, when available.
local function forEachPlayerBuff(callback)
  if InCombatLockdown() then return false end
  local i = 1
  while true do
    -- A secret aura throws instead of returning nil while tainted; stop rather than keep hitting it.
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok then
      return false, not isSecret(aura) and type(aura) == "string" and aura or nil
    end
    if isSecret(aura) or (issecrettable and aura and issecrettable(aura)) then return false end
    if not aura then break end
    if not callback(aura) then return false end
    i = i + 1
  end
  return true
end

local function recalculateAuraExpirations()
  wipe(cachedAuraExpirations)
  for _, aura in pairs(trackedAuras) do
    local current = cachedAuraExpirations[aura.categoryKey]
    if aura.expiration == 0 then
      cachedAuraExpirations[aura.categoryKey] = 0
    elseif current ~= 0 and (not current or aura.expiration > current) then
      cachedAuraExpirations[aura.categoryKey] = aura.expiration
    end
  end
end

--- Records one readable consumable aura during a complete out-of-combat scan.
---@param aura table Aura data.
---@return boolean readable Whether classification was possible.
local function trackAura(aura)
  local auraInstanceID = aura.auraInstanceID
  if isSecret(auraInstanceID) or isSecret(aura.name) or isSecret(aura.spellId) then return false end
  if not auraInstanceID then return true end

  for _, category in ipairs(BUFF_CATEGORIES) do
    if category.dbKey ~= "oil" and category.matchAura(aura.name, aura.spellId, category.itemNameSet) then
      if isSecret(aura.expirationTime) then return false end
      trackedAuras[auraInstanceID] = {
        categoryKey = category.dbKey,
        expiration = aura.expirationTime or 0,
      }
      return true
    end
  end
  return true
end

--- Atomically rebuilds the aura cache, preserving the previous state when data is restricted.
---@return boolean complete Whether all aura data could be inspected.
local function rebuildAuraCache()
  local previousTrackedAuras = trackedAuras
  trackedAuras = {}
  local complete, reason = forEachPlayerBuff(trackAura)
  if complete then
    recalculateAuraExpirations()
    auraCacheInitialized = true
    auraScanRestricted = false
    return true
  else
    -- Auras are secret for now; keep the last known-good state instead of showing every buff as missing.
    trackedAuras = previousTrackedAuras
    if not auraScanRestricted then
      log("Buffs: aura scan unavailable; retaining the previous cache" .. (reason and ": " .. reason or ""))
    end
    auraScanRestricted = true
    return false
  end
end

local function oilBuffExpiration()
  if not GetWeaponEnchantInfo then return nil end
  local hasMainHandEnchant, mainHandExpiration, _, _, hasOffHandEnchant, offHandExpiration = GetWeaponEnchantInfo()
  local expiration
  if hasMainHandEnchant and mainHandExpiration then
    expiration = GetTime() + (mainHandExpiration / 1000)
  end
  if hasOffHandEnchant and offHandExpiration then
    local offHandEnd = GetTime() + (offHandExpiration / 1000)
    expiration = not expiration and offHandEnd or math.max(expiration, offHandEnd)
  end
  if expiration then return expiration end
  return nil
end

--- Returns the latest expiration time (seconds, epoch-relative via GetTime()) for a matching buff on the
--- player, `0` if a matching permanent buff is found, or `nil` if the buff isn't active at all.
local function categoryBuffExpiration(category)
  if category.dbKey == "oil" then
    return oilBuffExpiration()
  end
  return cachedAuraExpirations[category.dbKey]
end

--- Treats an elapsed cached expiration as missing even before an aura removal event arrives.
---@param expiration number|nil Buff expiration, with zero meaning permanent.
---@return boolean missing Whether the buff is absent or expired.
local function buffIsMissing(expiration)
  return not expiration or expiration > 0 and expiration <= GetTime()
end

--- Which items in the player's bags can currently fulfill this category, with their bag/slot/count.
local function categoryBagItems(category)
  local items = {}
  for _, itemID in ipairs(categoryItemIDs(category)) do
    local count = C_Item.GetItemCount(itemID)
    if count > 0 then
      local bag, slot = findBagItem(itemID)
      local itemName = C_Item.GetItemNameByID(itemID) or ITEM_NAMES_BY_ID and ITEM_NAMES_BY_ID[itemID] or tostring(itemID)
      local qualityInfo = C_TradeSkillUI and C_TradeSkillUI.GetItemReagentQualityInfo and C_TradeSkillUI.GetItemReagentQualityInfo(itemID)
      local qualityAtlas = qualityInfo and qualityInfo.iconChat or QUALITY_ATLAS_BY_ITEM_ID[itemID]
      table.insert(items, {
        itemID = itemID,
        itemName = itemName,
        count = count,
        bag = bag,
        slot = slot,
        icon = C_Item.GetItemIconByID(itemID),
        qualityAtlas = qualityAtlas,
        qualityMarkup = qualityAtlas and CreateAtlasMarkup(qualityAtlas, 24, 24, 0, 0) or "",
      })
    end
  end
  return items
end

local function currentContentContext()
  local inInstance, instanceType = IsInInstance()
  if not inInstance then return nil end
  local _, _, difficultyID = GetInstanceInfo()
  if instanceType == "party" and MYTHIC_DUNGEON_DIFFICULTY_IDS[difficultyID] then
    return "mythicDungeon"
  elseif instanceType == "raid" and RAID_DIFFICULTY_IDS[difficultyID] then
    return "raid"
  end
  return nil
end

--- Returns whether buff reminders may run: its own setting and the Reminders module's master switch are both on.
---@return boolean active
local function isActive()
  return module:IsEnabled() and db.profile.reminders.enabled and db.profile.reminders.buffs.enabled
end

--- Returns whether any enabled reminder needs player aura data rather than a weapon-enchant check.
---@return boolean needed Whether food, flask, or rune tracking is enabled.
local function hasAuraCategories()
  local categories = db.profile.reminders.buffs.categories
  return categories.food or categories.flask or categories.rune or false
end

--- Checks enabled categories and content before running any periodic reminder work.
---@return boolean track Whether out-of-combat tracking is needed in this content.
local function shouldTrackAuras()
  if not isActive() then return false end
  if not (hasAuraCategories() or db.profile.reminders.buffs.categories.oil) then return false end
  local inInstance = IsInInstance()
  if not inInstance then return false end
  local debugging = isDebugging()
  if debugging then return true end

  local context = currentContentContext()
  if not context or not (IsInGroup() or IsInRaid()) then return false end
  if context == "mythicDungeon" then return db.profile.reminders.buffs.contentTypes.mythicDungeons end
  if context == "raid" then return db.profile.reminders.buffs.contentTypes.nonLfrRaids end
  return false
end

local function contextIsEnabled(context)
  if context == "mythicDungeon" then return db.profile.reminders.buffs.contentTypes.mythicDungeons end
  if context == "raid" then return db.profile.reminders.buffs.contentTypes.nonLfrRaids end
  return false
end

local function thresholdSecondsForContext(context)
  if context == "mythicDungeon" then
    if C_ChallengeMode and C_ChallengeMode.GetActiveChallengeMapID then
      local mapChallengeModeID = C_ChallengeMode.GetActiveChallengeMapID()
      if mapChallengeModeID then
        local _, _, timeLimit = C_ChallengeMode.GetMapUIInfo(mapChallengeModeID)
        if timeLimit then return timeLimit end
      end
    end
    return MYTHIC_DUNGEON_THRESHOLD_SECONDS
  end
  if context == "raid" then return RAID_THRESHOLD_SECONDS end
end

--- Whether a category should currently be shown: always if the buff is entirely missing, otherwise
--- only once its remaining duration drops to/under the content's threshold.
---@param category table Buff category.
---@param context string|nil Current enabled content type.
---@return boolean show Whether a reminder is needed.
local function categoryShouldShow(category, context)
  if not db.profile.reminders.buffs.categories[category.dbKey] then return false end
  local expiration = categoryBuffExpiration(category)
  if buffIsMissing(expiration) then return true end
  if expiration == 0 then return false end -- permanent buff present, nothing to remind about
  if not db.profile.reminders.buffs.showIfExpiring then return false end
  local threshold = thresholdSecondsForContext(context)
  if not threshold then return false end
  return (expiration - GetTime()) <= threshold
end

local function activeCategories()
  if InCombatLockdown() then return {} end
  if not isActive() then return {} end
  local debugging = isDebugging()
  local context = currentContentContext()
  if not debugging and (not context or not contextIsEnabled(context)) then return {} end
  if not debugging and not (IsInGroup() or IsInRaid()) then return {} end

  local active = {}
  for _, category in ipairs(BUFF_CATEGORIES) do
    if categoryShouldShow(category, context) then table.insert(active, category) end
  end
  return active
end

--- Stops every aura check and listener, requiring a fresh cache when tracking resumes.
local function stopAuraChecks()
  if auraEventRegistered then
    module:UnregisterEvent("UNIT_AURA")
    auraEventRegistered = false
  end
  if auraCheckTimer then auraCheckTimer:Cancel(); auraCheckTimer = nil end
  auraCacheInitialized = false
end

--- Maintains one bounded aura/duration check only in enabled content outside combat and Edit Mode.
local function updateAuraEventRegistration()
  local shouldRegister = not InCombatLockdown() and not isEditing and shouldTrackAuras()
  if shouldRegister and not auraEventRegistered then
    auraDirty = true
    module:RegisterEvent("UNIT_AURA")
    auraEventRegistered = true
    auraCheckTimer = C_Timer.NewTicker(0.5, function() module:CheckBuffs() end)
    log("Buffs: registered UNIT_AURA")
  elseif not shouldRegister and auraEventRegistered then
    stopAuraChecks()
    log("Buffs: deregistered UNIT_AURA")
  end
end

--- Marks player aura data dirty without inspecting event payloads or scanning synchronously.
---@param event string Event name.
---@param unit string Unit whose auras changed.
function module:UNIT_AURA(event, unit)
  if InCombatLockdown() or isSecret(unit) or unit ~= "player" then return end
  auraDirty = true
end

local function hideBuffs()
  if not container then return end
  closeContextMenu()
  if InCombatLockdown() then return end -- the visibility state driver already hides it in combat
  container:Hide()
  for _, button in pairs(iconButtons) do
    button:Hide()
  end
end

local function updateDuration(button)
  if GetCVarBool and not GetCVarBool("buffDurations") then
    button.duration:Hide()
    return
  end

  local expiration = button.expirationTime
  if not expiration or expiration <= 0 then
    button.duration:Hide()
    return
  end

  local timeLeft = math.max(expiration - GetTime(), 0)
  if timeLeft <= 0 then
    button.duration:Hide()
    return
  end

  button.duration:SetFormattedText(SecondsToTimeAbbrev(timeLeft))
  if timeLeft < (BUFF_DURATION_WARNING_TIME or 90) then
    button.duration:SetTextColor(HIGHLIGHT_FONT_COLOR:GetRGB())
  else
    button.duration:SetTextColor(NORMAL_FONT_COLOR:GetRGB())
  end
  button.duration:Show()
end

local function updatePosition()
  if not container then return end
  container:ClearAllPoints()
  local buffsDb = db.profile.reminders.buffs
  local point = buffsDb.point or "TOP"
  local relativePoint = buffsDb.relativePoint or point
  local x = buffsDb.x or 0
  local y = buffsDb.y or -130
  container:SetPoint(point, UIParent, relativePoint, x, y)
end

--- Creates the native secure parent, which hides every reminder during combat.
local function createContainer()
  if container then return end
  container = CreateFrame("Frame", "SlackHacksBuffReminders", UIParent, "SecureHandlerStateTemplate")
  container:SetMovable(true)
  container:SetClampedToScreen(true)
  container:SetDontSavePosition(true)
  local scale = (db.profile.reminders.buffs.iconSize or 100) / 100
  container:SetScale(scale)
  container:SetSize(AURA_BUTTON_WIDTH, AURA_BUTTON_WIDTH)
  updatePosition()
  RegisterStateDriver(container, "visibility", "[combat] hide; show")
end

local function setButtonAction(button, category, item, onlyLeftClick)
  if not button or InCombatLockdown() then return end

  button:SetAttribute("type", nil)
  button:SetAttribute("item", nil)
  button:SetAttribute("macrotext", nil)
  button:SetAttribute("unit", nil)
  button:SetAttribute("type1", nil)
  button:SetAttribute("item1", nil)
  button:SetAttribute("macrotext1", nil)
  button:SetAttribute("unit1", nil)

  if not item or not category then return end

  local typeAttr = onlyLeftClick and "type1" or "type"
  local macroAttr = onlyLeftClick and "macrotext1" or "macrotext"

  if category.dbKey == "oil" then
    button:SetAttribute(typeAttr, "macro")
    button:SetAttribute(macroAttr, "/use item:" .. item.itemID .. "\n/use 16")
  else
    button:SetAttribute(typeAttr, "macro")
    button:SetAttribute(macroAttr, "/use item:" .. item.itemID)
  end
end

--- Prepares the selected out-of-combat item action.
---@param button table Reminder button.
---@param category table Buff category.
---@param itemID number|nil Selected item.
local function configureDefaultItem(button, category, itemID)
  button.defaultItemID = itemID
  setButtonAction(button, category, itemID and { itemID = itemID } or nil, true)
end

--- Saves the default item without assuming its buff has been applied.
---@param button table Reminder icon.
---@param category table Buff category.
---@param item table Selected bag item.
local function rememberDefaultItem(button, category, item)
  if not button or not category or not item then return end
  lastUsedItems()[category.dbKey] = item.itemID
  configureDefaultItem(button, category, item.itemID)
  button.icon:SetTexture(item.icon or categoryIcon(category))
  button.hasDefaultItem = true
  setNativeOverlayGlow(button, db.profile.reminders.buffs.showGlow and buffIsMissing(button.expirationTime))
end

local function createMenuRow(index)
  local row = CreateFrame("Button", "SlackHacksBuffMenuRow" .. index, menuFrame, "BackdropTemplate, SecureActionButtonTemplate")
  row:SetHeight(24)
  row:RegisterForClicks("AnyUp", "AnyDown") -- secure item/macro click only fires reliably with both registered

  local highlight = row:CreateTexture(nil, "HIGHLIGHT")
  highlight:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
  highlight:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -1)
  highlight:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -2, 1)
  highlight:SetVertexColor(1, 1, 1, 0.35)
  highlight:SetBlendMode("ADD")
  row.highlight = highlight

  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("LEFT", row, "LEFT", 4, 0)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  row.icon = icon

  local count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
  count:SetJustifyH("RIGHT")
  row.count = count

  local name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  name:SetPoint("LEFT", icon, "RIGHT", 6, 0)
  name:SetPoint("RIGHT", count, "LEFT", -26, 0) -- leaves room for the quality icon after the name
  name:SetJustifyH("LEFT")
  name:SetWordWrap(false)
  row.name = name

  local quality = row:CreateTexture(nil, "OVERLAY")
  quality:SetSize(16, 16)
  row.quality = quality

  row:SetScript("OnEnter", function(self)
    cancelMenuClose()
    if self.itemID then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetItemByID(self.itemID)
      GameTooltip:Show()
    end
  end)

  row:SetScript("OnLeave", function(self)
    GameTooltip_Hide()
    scheduleMenuClose()
  end)

  row:SetScript("PostClick", function(self)
    local anchor = menuFrame and menuFrame.anchorButton
    local category = menuFrame and menuFrame.category
    if anchor and category and self.item then
      rememberDefaultItem(anchor, category, self.item)
    end
    closeContextMenu()
  end)

  return row
end

local function getMenuRow(index)
  menuRows[index] = menuRows[index] or createMenuRow(index)
  return menuRows[index]
end

--- Creates the selection menu with secure combat hiding for its item-action children.
local function createContextMenu()
  if menuFrame then return end

  menuFrame = CreateFrame("Frame", "SlackHacksBuffContextMenu", UIParent, "BackdropTemplate, SecureHandlerStateTemplate")
  menuFrame:SetAttribute("_onstate-combat", [[
    if newstate == "combat" then self:Hide() end
  ]])
  RegisterStateDriver(menuFrame, "combat", "[combat] combat; nocombat")
  menuFrame:SetFrameStrata("DIALOG")
  menuFrame:SetClampedToScreen(true)
  menuFrame:EnableMouse(true)
  local background = menuFrame:CreateTexture(nil, "BACKGROUND")
  background:SetAtlas("common-dropdown-c-bg")
  background:SetPoint("TOPLEFT", -17, 12)
  background:SetPoint("BOTTOMRIGHT", 17, -22)
  menuFrame.background = background
  menuFrame:SetScript("OnEnter", cancelMenuClose)
  menuFrame:SetScript("OnLeave", scheduleMenuClose)
  menuFrame:Hide()
end

local function openContextMenu(anchorButton, category, items)
  if InCombatLockdown() then return end
  createContextMenu()

  if menuFrame:IsShown() and menuFrame.anchorButton == anchorButton then
    closeContextMenu()
    return
  end

  if not items or #items == 0 then
    closeContextMenu()
    return
  end

  menuFrame.anchorButton = anchorButton
  menuFrame.category = category

  local rowHeight = 24
  local rowGap = 2
  local padding = 6
  local menuWidth = 240

  for index, item in ipairs(items) do
    local row = getMenuRow(index)
    row.itemID = item.itemID
    row.item = item
    row:SetWidth(menuWidth - (padding * 2))
    row:SetHeight(rowHeight)
    row.icon:SetTexture(item.icon or SLACKHACKS_ICON)
    row.name:SetText(item.itemName or "")
    row.count:SetText("(" .. (item.count or 0) .. ")")

    row.quality:ClearAllPoints()
    if item.qualityAtlas then
      row.quality:SetAtlas(item.qualityAtlas)
      row.quality:SetPoint("LEFT", row.name, "LEFT", (row.name:GetStringWidth() or 0) + 4, 0)
      row.quality:Show()
    else
      row.quality:Hide()
    end

    setButtonAction(row, category, item, false)
    row:ClearAllPoints()
    local offsetY = -padding - ((index - 1) * (rowHeight + rowGap))
    row:SetPoint("TOPLEFT", menuFrame, "TOPLEFT", padding, offsetY)
    row:Show()
  end

  for index = #items + 1, #menuRows do
    local row = menuRows[index]
    row:Hide()
    row.item = nil
    setButtonAction(row, nil, nil, false)
  end

  local totalHeight = (padding * 2) + (#items * rowHeight) + ((#items - 1) * rowGap)
  menuFrame:SetSize(menuWidth, totalHeight)

  menuFrame:ClearAllPoints()
  local top = anchorButton:GetTop() or 0
  if top > (GetScreenHeight() / 2) then
    menuFrame:SetPoint("TOPLEFT", anchorButton, "BOTTOMLEFT", 0, -4)
  else
    menuFrame:SetPoint("BOTTOMLEFT", anchorButton, "TOPLEFT", 0, 4)
  end

  GameTooltip_Hide()
  menuFrame:Show()
end

--- Anchors a button's duration label above or below its icon per the "durationPosition" setting.
local function setDurationPosition(duration)
  duration:ClearAllPoints()
  if db.profile.reminders.buffs.durationPosition == "above" then
    duration:SetPoint("BOTTOM", duration:GetParent(), "TOP", 0, 2)
  else
    duration:SetPoint("TOP", duration:GetParent(), "BOTTOM", 0, -2)
  end
end

--- Builds one reminder icon button for a category, once. Uses AuraButtonTemplate (for the standard
--- aura look) combined with SecureActionButtonTemplate for out-of-combat item use.
local function createIconButton(category)
  local button = CreateFrame("Button", "SlackHacksBuffReminder" .. category.dbKey, container, "AuraButtonTemplate, SecureActionButtonTemplate")
  button:SetSize(AURA_BUTTON_WIDTH, AURA_BUTTON_WIDTH)
  button:RegisterForClicks("AnyUp", "AnyDown")

  local icon = button.Icon
  button.icon = icon
  button.TempEnchantBorder:Hide()

  local duration = button:CreateFontString(nil, "OVERLAY", DEFAULT_AURA_DURATION_FONT or "GameFontNormalSmall")
  setDurationPosition(duration)
  duration:SetJustifyH("CENTER")
  duration:Hide()
  button.duration = duration
  button.category = category

  button:SetScript("OnHide", function(self)
    setNativeOverlayGlow(self, false)
    self.duration:Hide()
  end)

  button:SetScript("OnEnter", function(self)
    cancelMenuClose()
    if menuFrame and menuFrame:IsShown() and menuFrame.anchorButton == self then
      return
    end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.category.label)
    if self.defaultItemID then
      local itemName = C_Item.GetItemNameByID(self.defaultItemID) or ITEM_NAMES_BY_ID and ITEM_NAMES_BY_ID[self.defaultItemID] or "selected item"
      GameTooltip:AddLine("Left-click uses " .. itemName .. ".", 1, 1, 1)
    else
      GameTooltip:AddLine("No item selected.", 1, 1, 1)
    end
    if not InCombatLockdown() then
      GameTooltip:AddLine("Right-click to select an item.", 1, 1, 1)
    end
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function(self)
    GameTooltip_Hide()
    if menuFrame and menuFrame:IsShown() and menuFrame.anchorButton == self then
      scheduleMenuClose()
    end
  end)

  button:SetScript("PreClick", function(self, mouseButton)
    if mouseButton ~= "RightButton" or InCombatLockdown() then return end
    local items = categoryBagItems(self.category)
    if #items == 0 then
      prn("No " .. self.category.label .. " items in inventory.")
      return
    end

    openContextMenu(self, self.category, items)
  end)

  return button
end

--- Gets (creating on first use) the reminder icon button for a category.
local function iconButton(category)
  iconButtons[category.dbKey] = iconButtons[category.dbKey] or createIconButton(category)
  return iconButtons[category.dbKey]
end

--- Rebuilds the container's size/position and every icon button's texture/attributes/anchor from a list
--- of active categories, or all categories during Edit Mode. Never changes protected frames in combat.
---@param active table Categories to display in order.
local function layoutIcons(active)
  if InCombatLockdown() then return end

  local count = #active
  if count == 0 and not isEditing then
    closeContextMenu()
    for _, button in pairs(iconButtons) do
      button:Hide()
    end
    return
  end

  local scale = (db.profile.reminders.buffs.iconSize or 100) / 100
  container:SetScale(scale)
  local totalWidth = (count * AURA_BUTTON_WIDTH) + ((count - 1) * db.profile.reminders.buffs.iconGap)
  container:SetSize(math.max(totalWidth, AURA_BUTTON_WIDTH), AURA_BUTTON_WIDTH)
  updatePosition()

  local visibleButtons = {}
  for index, category in ipairs(active) do
    local button = iconButton(category)
    visibleButtons[category.dbKey] = true
    button.expirationTime = categoryBuffExpiration(category)
    setDurationPosition(button.duration)
    if not isEditing then
      updateDuration(button)
    else
      button.duration:Hide()
    end
    local defaultItemID = lastUsedItemID(category)
    configureDefaultItem(button, category, defaultItemID)
    button.icon:SetTexture(defaultItemID and C_Item.GetItemIconByID(defaultItemID) or categoryIcon(category))
    button:Show()
    button.hasDefaultItem = defaultItemID ~= nil

    setNativeOverlayGlow(button, (not isEditing) and db.profile.reminders.buffs.showGlow and buffIsMissing(button.expirationTime))

    button:ClearAllPoints()
    local offsetX = (index - 1) * (AURA_BUTTON_WIDTH + db.profile.reminders.buffs.iconGap)
    button:SetPoint("LEFT", container, "LEFT", offsetX, 0)
  end

  for categoryKey, button in pairs(iconButtons) do
    if not visibleButtons[categoryKey] then
      button:Hide()
    end
  end

  container:Show()
end

--- Coalesces dirty aura scans to at most two per second and updates only changed reminder layouts.
--- Oil and expiration thresholds are checked without bag scans or additional timers.
function module:CheckBuffs()
  if InCombatLockdown() then return end
  if not shouldTrackAuras() or isEditing then
    self:Refresh()
    return
  end
  local hasAuraCategory = hasAuraCategories()
  -- Oil is a weapon enchant, not an aura; an oil-only setup never needs aura enumeration.
  if hasAuraCategory and (auraDirty or not auraCacheInitialized) then
    auraDirty = not rebuildAuraCache()
  end
  if hasAuraCategory and not auraCacheInitialized then return end
  local active = activeCategories()
  local keys = {}
  for _, category in ipairs(active) do keys[#keys + 1] = category.dbKey end
  local signature = table.concat(keys, ",")
  if displayedCategories ~= signature then
    displayedCategories = signature
    layoutIcons(active)
  else
    for _, button in pairs(iconButtons) do
      if button:IsShown() then
        button.expirationTime = categoryBuffExpiration(button.category)
        updateDuration(button)
        setNativeOverlayGlow(button, db.profile.reminders.buffs.showGlow and buffIsMissing(button.expirationTime))
      end
    end
  end
end

--- Begins dragging the (unlocked, edit-mode) container. Blocked in combat since moving a secure frame
--- is itself restricted while InCombatLockdown().
local function onDragStart()
  if InCombatLockdown() then return end
  if container then
    container:StartMoving()
  end
end

--- Ends the drag and persists the container's new anchor point/offset to the profile.
local function onDragStop()
  if InCombatLockdown() then return end
  if not container then return end
  container:StopMovingOrSizing()

  local point, relativeTo, relativePoint, x, y = container:GetPoint(1)
  if point then
    db.profile.reminders.buffs.point = point
    db.profile.reminders.buffs.relativePoint = relativePoint or point
    db.profile.reminders.buffs.x = math.floor(x + 0.5)
    db.profile.reminders.buffs.y = math.floor(y + 0.5)
  end
  updatePosition()
end

--- Builds (once) the Edit Mode settings dialog: a plain frame with checkboxes/sliders/dropdowns bound
--- directly to `db.profile.reminders.buffs`. Each control's callback re-runs `layoutIcons`/`module:Refresh()`
--- immediately so changes preview live while still in edit mode.
local function createEditModeDialog()
  if editModeDialog then return editModeDialog end

  local dialog = CreateFrame("Frame", "SlackHacksBuffsEditModeDialog", UIParent, "BackdropTemplate")
  dialog:SetSize(340, 470)
  dialog:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
  dialog:SetMovable(true)
  dialog:SetClampedToScreen(true)
  dialog:SetDontSavePosition(true)
  dialog:SetFrameStrata("DIALOG")
  dialog:SetFrameLevel(200)
  dialog:EnableMouse(true)
  dialog:RegisterForDrag("LeftButton")
  dialog:SetScript("OnDragStart", dialog.StartMoving)
  dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
  dialog:Hide()

  local border = CreateFrame("Frame", nil, dialog, "DialogBorderTranslucentTemplate")

  local title = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
  title:SetPoint("TOP", dialog, "TOP", 0, -16)
  title:SetText("Buff Reminders")
  dialog.Title = title

  local closeButton = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
  closeButton:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -2, -2)
  closeButton:SetScript("OnClick", function()
    dialog:Hide()
    if selection and selection.ShowHighlighted then
      selection:ShowHighlighted()
    end
  end)

  local controls = {}

  local function addDivider(yOffset)
    local divider = dialog:CreateTexture(nil, "ARTWORK")
    divider:SetSize(300, 8)
    divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
    divider:SetPoint("TOP", dialog, "TOP", 0, yOffset)
    return yOffset - 12
  end

  local function addHeader(text, yOffset)
    local header = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", dialog, "TOPLEFT", 20, yOffset)
    header:SetText(text)
    return yOffset - 22
  end

  local function addCheckbox(label, getFunc, setFunc, yOffset, tooltip, dependents)
    local cb = CreateFrame("CheckButton", nil, dialog, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", dialog, "TOPLEFT", 18, yOffset)
    cb.text:SetText(label)
    cb.text:SetFontObject("GameFontHighlight")
    local function updateDependents(checked)
      if dependents then
        for _, dep in ipairs(dependents) do
          dep:SetEnabled(checked)
        end
      end
    end
    cb:SetScript("OnClick", function(self)
      local isChecked = self:GetChecked()
      setFunc(isChecked)
      updateDependents(isChecked)
      if isEditing then
        layoutIcons(BUFF_CATEGORIES)
      else
        module:Refresh()
      end
    end)
    if tooltip then
      cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(label, 1, 1, 1)
        GameTooltip:AddLine(tooltip, nil, nil, nil, true)
        GameTooltip:Show()
      end)
      cb:SetScript("OnLeave", function()
        GameTooltip_Hide()
      end)
    end
    table.insert(controls, function()
      local checked = getFunc()
      cb:SetChecked(checked)
      updateDependents(checked)
    end)
    return cb, yOffset - 24
  end

  local function addSlider(label, minVal, maxVal, step, getFunc, setFunc, yOffset, formatFunc)
    local frame = CreateFrame("Frame", nil, dialog)
    frame:SetSize(300, 36)
    frame:SetPoint("TOPLEFT", dialog, "TOPLEFT", 20, yOffset)

    local lbl = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    lbl:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    lbl:SetText(label)

    local valText = frame:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    valText:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, 0)

    local slider = CreateFrame("Slider", nil, frame, "OptionsSliderTemplate")
    slider:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", 0, -4)
    slider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -4)
    slider:SetMinMaxValues(minVal, maxVal)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    slider.Low:SetText("")
    slider.High:SetText("")
    slider.Text:SetText("")

    local function updateValue(val)
      if formatFunc then
        valText:SetText(formatFunc(val))
      else
        valText:SetText(tostring(math.floor(val + 0.5)))
      end
    end

    slider:SetScript("OnValueChanged", function(self, val)
      updateValue(val)
      setFunc(val)
      if isEditing then
        layoutIcons(BUFF_CATEGORIES)
      else
        module:Refresh()
      end
    end)

    table.insert(controls, function()
      local cur = getFunc() or minVal
      slider:SetValue(cur)
      updateValue(cur)
    end)

    return yOffset - 44
  end

  local dropdownCounter = 0
  local function addDropdown(label, options, order, getFunc, setFunc, yOffset)
    local frame = CreateFrame("Frame", nil, dialog)
    frame:SetSize(300, 46)
    frame:SetPoint("TOPLEFT", dialog, "TOPLEFT", 4, yOffset)

    local lbl = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    lbl:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, 0)
    lbl:SetText(label)

    dropdownCounter = dropdownCounter + 1
    local dropdown = CreateFrame("Frame", "SlackHacksBuffsEditModeDropdown" .. dropdownCounter, frame, "UIDropDownMenuTemplate")
    dropdown:SetPoint("TOPLEFT", lbl, "BOTTOMLEFT", -16, -4)
    UIDropDownMenu_SetWidth(dropdown, 260)

    local function onSelect(_, value)
      setFunc(value)
      UIDropDownMenu_SetSelectedValue(dropdown, value)
      UIDropDownMenu_SetText(dropdown, options[value])
      if isEditing then
        layoutIcons(BUFF_CATEGORIES)
      else
        module:Refresh()
      end
    end

    UIDropDownMenu_Initialize(dropdown, function(_, level)
      for _, value in ipairs(order) do
        local info = UIDropDownMenu_CreateInfo()
        info.text = options[value]
        info.value = value
        info.func = onSelect
        info.checked = (getFunc() == value)
        UIDropDownMenu_AddButton(info, level)
      end
    end)

    frame.SetEnabled = function(_, enabled)
      if enabled then
        UIDropDownMenu_EnableDropDown(dropdown)
      else
        UIDropDownMenu_DisableDropDown(dropdown)
      end
    end

    table.insert(controls, function()
      local cur = getFunc()
      UIDropDownMenu_SetSelectedValue(dropdown, cur)
      UIDropDownMenu_SetText(dropdown, options[cur] or cur)
    end)

    return frame, yOffset - 46
  end

  local curY = -46
  _, curY = addCheckbox("Show Item Proc Glow",
    function() return db.profile.reminders.buffs.showGlow end,
    function(v) db.profile.reminders.buffs.showGlow = v end,
    curY, "Show the golden animated alert glow around items ready to use.")

  curY = addDivider(curY - 2)
  curY = addHeader("Buff Expiration", curY)
  local durationPositionDependents = {}
  local showIfExpiringCb
  showIfExpiringCb, curY = addCheckbox("Show Expiring Before Boss / Timer",
    function() return db.profile.reminders.buffs.showIfExpiring end,
    function(v) db.profile.reminders.buffs.showIfExpiring = v end,
    curY, "Show reminders when a timed buff will expire before the instance/encounter ends.",
    durationPositionDependents)
  local durationPositionFrame
  durationPositionFrame, curY = addDropdown("Duration Remaining Position",
    { above = "Above Icon", below = "Below Icon" }, { "above", "below" },
    function() return db.profile.reminders.buffs.durationPosition end,
    function(v) db.profile.reminders.buffs.durationPosition = v end,
    curY)
  table.insert(durationPositionDependents, durationPositionFrame)

  curY = addDivider(curY - 2)
  curY = addHeader("Where to Remind", curY)
  _, curY = addCheckbox("In Mythic Dungeons",
    function() return db.profile.reminders.buffs.contentTypes.mythicDungeons end,
    function(v) db.profile.reminders.buffs.contentTypes.mythicDungeons = v end,
    curY)
  _, curY = addCheckbox("In (Non-LFR) Raids",
    function() return db.profile.reminders.buffs.contentTypes.nonLfrRaids end,
    function(v) db.profile.reminders.buffs.contentTypes.nonLfrRaids = v end,
    curY)

  curY = addDivider(curY - 2)
  curY = addHeader("Buffs to Track", curY)
  _, curY = addCheckbox("Food Buff",
    function() return db.profile.reminders.buffs.categories.food end,
    function(v) db.profile.reminders.buffs.categories.food = v end,
    curY)
  _, curY = addCheckbox("Flask Buff",
    function() return db.profile.reminders.buffs.categories.flask end,
    function(v) db.profile.reminders.buffs.categories.flask = v end,
    curY)
  _, curY = addCheckbox("Oil Buff",
    function() return db.profile.reminders.buffs.categories.oil end,
    function(v) db.profile.reminders.buffs.categories.oil = v end,
    curY)
  _, curY = addCheckbox("Augment Rune Buff",
    function() return db.profile.reminders.buffs.categories.rune end,
    function(v) db.profile.reminders.buffs.categories.rune = v end,
    curY)

  curY = addDivider(curY - 2)
  curY = addSlider("Icon Size", 50, 300, 5,
    function() return db.profile.reminders.buffs.iconSize end,
    function(v) db.profile.reminders.buffs.iconSize = v end,
    curY, function(v) return math.floor(v + 0.5) .. "%" end)
  curY = addSlider("Icon Gap", 0, 100, 1,
    function() return db.profile.reminders.buffs.iconGap end,
    function(v) db.profile.reminders.buffs.iconGap = v end,
    curY, function(v) return math.floor(v + 0.5) .. "px" end)

  dialog:SetHeight(math.abs(curY) + 24)

  function dialog:RefreshValues()
    for _, fn in ipairs(controls) do
      fn()
    end
  end

  editModeDialog = dialog
  return dialog
end

--- Shows or hides the Edit Mode settings dialog, refreshing its controls from the db first when shown.
local function showEditModeDialog(show)
  if not show and not editModeDialog then return end
  local dlg = createEditModeDialog()
  if show then
    dlg:RefreshValues()
    dlg:Show()
  else
    dlg:Hide()
  end
end

--- Builds (once) the draggable selection outline shown around the container while in Edit Mode. Prefers
--- Blizzard's own "EditModeSystemSelectionTemplate" (matches native Edit Mode elements visually) and
--- falls back to a hand-rolled bordered frame via pcall, since that template isn't guaranteed to exist
--- on every client build.
local function createSelection()
  if selection then return selection end
  if not container then createContainer() end

  local success, sel = pcall(CreateFrame, "Frame", "SlackHacksBuffsEditModeSelection", container, "EditModeSystemSelectionTemplate")
  if success and sel then
    selection = sel
    selection:SetAllPoints(container)
    selection:SetFrameStrata(container:GetFrameStrata())
    selection:SetFrameLevel(container:GetFrameLevel() + 20)
    selection:EnableMouse(true)
    selection:RegisterForDrag("LeftButton")
    selection:SetScript("OnDragStart", onDragStart)
    selection:SetScript("OnDragStop", onDragStop)
    selection.system = {
      GetSystemName = function()
        return "Buff Reminders"
      end
    }
    if selection.SetSelectionText then
      selection:SetSelectionText("Buff Reminders")
    elseif selection.Label then
      selection.Label:SetText("Buff Reminders")
    end
    selection:SetScript("OnMouseDown", function(self)
      if InCombatLockdown() then return end
      if EditModeManagerFrame and EditModeManagerFrame.ClearSelectedSystem then
        EditModeManagerFrame:ClearSelectedSystem()
      end
      if self.ShowSelected then
        self:ShowSelected(true)
      end
      showEditModeDialog(true)
    end)
  else
    local f = CreateFrame("Frame", "SlackHacksBuffsEditModeSelection", container, "BackdropTemplate")
    f:SetAllPoints(container)
    f:SetFrameStrata(container:GetFrameStrata())
    f:SetFrameLevel(container:GetFrameLevel() + 20)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetBackdrop({
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12,
      insets = { left = 2, right = 2, top = 2, bottom = 2 }
    })
    f:SetBackdropBorderColor(0.2, 0.6, 1.0, 0.8)
    local label = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("CENTER", f, "CENTER", 0, 0)
    label:SetText("Buff Reminders")
    f.Label = label
    f.ShowHighlighted = function(self)
      self:SetBackdropBorderColor(0.2, 0.6, 1.0, 0.8)
      self:Show()
    end
    f.ShowSelected = function(self)
      self:SetBackdropBorderColor(1.0, 0.82, 0.0, 1.0)
      self:Show()
    end
    f:SetScript("OnDragStart", onDragStart)
    f:SetScript("OnDragStop", onDragStop)
    f:SetScript("OnMouseDown", function(self)
      self:ShowSelected()
      showEditModeDialog(true)
    end)
    selection = f
  end

  return selection
end

--- Enters Edit Mode, previewing reminders only while both reminder switches are enabled.
local function enterEditMode()
  if isEditing or InCombatLockdown() then return end
  isEditing = true
  module:Refresh()
end

--- Leaves Edit Mode preview and immediately re-runs a normal Refresh() so real content gating resumes.
local function exitEditMode()
  if not isEditing then return end
  isEditing = false
  showEditModeDialog(false)
  if selection and not InCombatLockdown() then
    selection:Hide()
  end
  module:Refresh()
end

--- Reconfigures reminders for explicit settings/content changes; aura checks handle routine updates.
--- Waits for the first complete aura snapshot before displaying real reminders after tracking resumes.
function module:Refresh()
  displayedCategories = nil
  auraDirty = true
  updateAuraEventRegistration()
  if InCombatLockdown() then return end
  if isEditing then
    if isActive() then
      createContainer()
      layoutIcons(BUFF_CATEGORIES)
      local wasVisible = selection and selection:IsShown()
      local sel = createSelection()
      sel:Show()
      if not wasVisible and sel.ShowHighlighted then sel:ShowHighlighted() end
    else
      showEditModeDialog(false)
      if selection then selection:Hide() end
      hideBuffs()
    end
    return
  end
  createContainer()
  layoutIcons(auraEventRegistered and hasAuraCategories() and not auraCacheInitialized and {} or activeCategories())
end

--- AceDB "OnDatabaseReset" callback (profile reset/wiped): clears all in-memory aura-tracking state
--- before refreshing, while retaining Edit Mode status so the preview follows the reset settings.
function module:OnDatabaseReset()
  wipe(trackedAuras)
  wipe(cachedAuraExpirations)
  auraCacheInitialized = false
  hideBuffs()
  self:Refresh()
end

--- Invalidates the next out-of-combat snapshot after login or resurrection.
function module:PLAYER_ALIVE()
  auraDirty = true
end

--- AceAddon lifecycle: creates the icons up front and wires up Blizzard's Edit Mode system so this module
--- participates in the native Edit Mode UI like a first-party HUD element.
function module:OnInitialize()
  createContainer()
  for _, category in ipairs(BUFF_CATEGORIES) do
    iconButton(category)
  end
  db:RegisterCallback("OnDatabaseReset", module.OnDatabaseReset, module)

  if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", enterEditMode, module)
    EventRegistry:RegisterCallback("EditMode.Exit", exitEditMode, module)
  end

  if EditModeManagerFrame then
    hooksecurefunc(EditModeManagerFrame, "EnterEditMode", enterEditMode)
    hooksecurefunc(EditModeManagerFrame, "ExitEditMode", exitEditMode)
    if EditModeManagerFrame.SelectSystem then
      hooksecurefunc(EditModeManagerFrame, "SelectSystem", function()
        showEditModeDialog(false)
        if isEditing and isActive() and selection and selection.ShowHighlighted then
          selection:ShowHighlighted()
        end
      end)
    end
  end

  if EditModeSystemSettingsDialog then
    EditModeSystemSettingsDialog:HookScript("OnShow", function()
      showEditModeDialog(false)
      if isEditing and isActive() and selection and selection.ShowHighlighted then
        selection:ShowHighlighted()
      end
    end)
  end
end

--- AceAddon lifecycle: registers every event this module reacts to and does an initial Refresh() (or
--- re-enters Edit Mode, if the player was already in it, e.g. across a /reload).
function module:OnEnable()
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "Refresh")
  self:RegisterEvent("GROUP_ROSTER_UPDATE", "Refresh")
  self:RegisterEvent("CHALLENGE_MODE_START", "Refresh")
  self:RegisterEvent("PLAYER_REGEN_DISABLED")
  self:RegisterEvent("PLAYER_REGEN_ENABLED")
  self:RegisterEvent("PLAYER_ALIVE")
  if EditModeManagerFrame and EditModeManagerFrame.IsEditModeActive and EditModeManagerFrame:IsEditModeActive() then
    enterEditMode()
  else
    self:Refresh()
  end
end

--- Stops tracking and hides reminders on combat entry; no reminder behavior runs during combat.
function module:PLAYER_REGEN_DISABLED()
  stopAuraChecks()
  cancelMenuClose()
  if isEditing then
    isEditing = false
    showEditModeDialog(false)
  end
  hideBuffs()
end

--- Leaving combat: a full Refresh() re-establishes real (non-stale) icon layout/attributes now that
--- secure-frame changes are allowed again.
function module:PLAYER_REGEN_ENABLED()
  if selection then selection:Hide() end
  self:Refresh()
end

--- AceAddon lifecycle: tears down everything owned by this module when disabled (e.g. by another addon
--- or `/reload` while this module is off).
function module:OnDisable()
  self:UnregisterAllEvents()
  auraEventRegistered = false
  stopAuraChecks()
  cancelMenuClose()
  closeContextMenu()
  if isEditing then
    exitEditMode()
  end
  hideBuffs()
  if InCombatLockdown() then
    -- The secure parent is hidden now; finish hiding its children before it returns out of combat.
    self:RegisterEvent("PLAYER_REGEN_ENABLED", "OnDisable")
  end
end
