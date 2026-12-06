setfenv(1, _G.SlackHacks)

-- A ready-check snapshot, updated only for the affected group member while the window is open.
local module = Self:NewModule("RaidStatus", "AceEvent-3.0", "AceConsole-3.0")
Self.RaidStatus = module

local categories = {
  { key = "food", name = "Food", short = "Food" },
  { key = "flask", name = "Flask", short = "Flask" },
  { key = "rune", name = "Augment Rune", short = "Rune" },
  { key = "vantus", name = "Vantus Rune", short = "Vantus" },
  { key = "intellect", name = "Arcane Intellect", short = "Int", class = "MAGE" },
  { key = "attackPower", name = "Battle Shout", short = "AP", class = "WARRIOR" },
  { key = "stamina", name = "Power Word: Fortitude", short = "Stam", class = "PRIEST" },
  { key = "versatility", name = "Mark of the Wild", short = "Vers", class = "DRUID" },
  { key = "mastery", name = "Skyfury", short = "Mast", class = "SHAMAN" },
  { key = "movement", name = "Blessing of the Bronze", short = "Move", class = "EVOKER" },
}
module.categories = categories

local spellCategories = {
  [1459] = "intellect", [6673] = "attackPower", [21562] = "stamina",
  [1126] = "versatility", [462854] = "mastery",
  [381732] = "movement", [381741] = "movement", [381746] = "movement",
  [381748] = "movement", [381749] = "movement", [381750] = "movement",
  [381751] = "movement", [381752] = "movement", [381753] = "movement",
  [381754] = "movement", [381756] = "movement", [381757] = "movement",
  [381758] = "movement",
  [1235057] = "flask", [1235111] = "flask", [1235110] = "flask", [1235108] = "flask",
  [1284617] = "food",
}
-- Midnight food strengths differ by stat family; compare each food with its own maximum.
local foodFamilies = {
  { index = 11, best = 50, spells = {
    1232324, 1232325, 1232582, 1232584, 1233407, 1233408, 1294727,
    1233713, 1233714, 1233723, 1233724, 1233725, 1233732, 1233733, 1232585, 1285644,
  } },
  { index = 9, best = 57, spells = {
    1219182, 1219183, 1219184, 1219185, 1232490, 1232491, 1232492, 1232493, 1232496, 1232498, 1232500, 1232501,
    1283372, 1284616, 1284617, 1284618, 1284619, 1233703, 1233704, 1233705, 1233706,
    1233715, 1233716, 1233717, 1233718, 1233720, 1233721, 1233722,
    1284641, 1284642, 1284643, 1284644, 1284647, 1284648, 1284649, 1284650,
  } },
  { index = 9, best = 22, spells = {
    1232313, 1232316, 1232317, 1232318, 1232320, 1232321, 1233400, 1233401, 1233402, 1233403, 1233404,
    1233405, 1233406, 1233707, 1233708, 1233709, 1233710, 1233711, 1233712, 1233719, 1233726, 1233727,
    1233728, 1233729, 1233730, 1233731,
  } },
  { index = 9, best = 64, spells = {
    1232086, 1232087, 1232089, 1232091, 1305151, 1305152, 1305154, 1305156,
    1232076, 1232078, 1232080, 1232082, 1305150, 1305153, 1305155, 1305157,
  } },
}
local foodBySpell = {}
for _, family in ipairs(foodFamilies) do
  for _, id in ipairs(family.spells) do
    foodBySpell[id] = family
    spellCategories[id] = "food"
  end
end
for _, id in ipairs(RUNE_BUFF_IDS) do spellCategories[id] = "rune" end

local HEADER_HEIGHT, ROW_HEIGHT, NAME_WIDTH, COLUMN_WIDTH, ICON_SIZE = 32, 20, 160, 45, 18
local MIN_HEIGHT, FOOTER_HEIGHT, MAX_FIT_HEIGHT = 150, 40, 400
local SCROLL_BAR_SPACE, SCROLL_BAR_IDLE_ALPHA, FADE_DURATION = 15, 0.3, 0.25
local SETTINGS_MENU_TAG = "MENU_SLACKHACKS_RAID_STATUS_SETTINGS"
local window, entries = nil, {}
local entriesByUnit = {}
local providers = {}
local availableCategories = {}
local unknownNameUnits, unknownClassUnits = {}, {}
local commandRegistered = false
local spellNames = {}
local minimized = false
local reopenAfterCombat = false
local nameColumnWidth = NAME_WIDTH
local positionSettings
local readyTextures = {
  ready = "Interface\\RaidFrame\\ReadyCheck-Ready",
  notready = "Interface\\RaidFrame\\ReadyCheck-NotReady",
  waiting = "Interface\\RaidFrame\\ReadyCheck-Waiting",
}

--- Returns whether a value is restricted by the client.
---@param value any Value to inspect.
---@return boolean secret Whether the value is secret.
local function isSecret(value)
  return _G.issecretvalue and _G.issecretvalue(value) or false
end

--- Returns the configured checks for this profile.
---@return table settings Raid Status settings.
local function settings()
  return db.profile.infoDisplay.raidStatus
end

--- Returns whether this module may run.
---@return boolean allowed Whether both switches and the client allow it.
local function isAllowed()
  return isRetail() and db.profile.infoDisplay.enabled and settings().enabled
end

local raidDifficulties = {
  [7] = "lfr", [17] = "lfr",
  [3] = "normal", [4] = "normal", [9] = "normal", [14] = "normal",
  [5] = "heroic", [6] = "heroic", [15] = "heroic", [16] = "mythic",
}

--- Checks the current leadership and raid difficulty without disabling eligibility listeners.
---@return boolean available Whether Raid Status can operate here.
---@return string|nil reason Explanation for an unavailable manual action.
function module:IsAvailable()
  if not isAllowed() then return false, "Enable Info Display and Raid Status in Options first." end
  if settings().onlyRaidLeader then
    local leader = UnitIsGroupLeader("player")
    if not IsInRaid() or isSecret(leader) or not leader then
      return false, "Only enable when Raid Leader is selected; you must be the raid leader."
    end
  end
  local _, instanceType, difficulty = GetInstanceInfo()
  if isSecret(instanceType) or isSecret(difficulty) then
    return false, "The current instance difficulty is unavailable."
  end
  if instanceType == "raid" then
    local key = raidDifficulties[difficulty]
    if not key or not settings().difficulties[key] then
      return false, "Raid Status is not enabled for this raid difficulty."
    end
  end
  return true
end

--- Gets a localized spell name when the client has it available.
---@param id number Spell ID.
---@return string|nil name Localized spell name.
local function spellName(id)
  if spellNames[id] then return spellNames[id] end
  local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
  if not isSecret(name) and type(name) == "string" then
    spellNames[id] = name
    return name
  end
end

--- Gets the localized Vantus Rune name prefix used by boss-specific buffs.
---@return string|nil prefix Prefix, or nil if its spell name is unavailable.
local function vantusPrefix()
  local name = spellName(237825)
  if not name then return end
  local separator = name:find(":", 1, true) or name:find("-", 1, true) or name:find("：", 1, true)
  if separator and separator > 1 then return name:sub(1, separator - 1) end
end

--- Classifies one readable helpful aura.
---@param aura table Aura data.
---@return string|nil key Matching category.
---@return boolean unknown Whether a secret field prevented classification.
local function classifyAura(aura)
  if isSecret(aura) or not aura or (_G.issecrettable and _G.issecrettable(aura)) then return nil, true end
  local id = aura.spellId
  if isSecret(id) then return nil, true end
  if id and spellCategories[id] then return spellCategories[id], false end
  local name, icon = aura.name, aura.icon
  if isSecret(name) or isSecret(icon) then return nil, true end
  local foodName = spellName(104280)
  if (foodName and name == foodName) or icon == 136000 or icon == 132805 or icon == 133950 then
    return "food", false
  end
  local prefix = vantusPrefix()
  if prefix and type(name) == "string" and name:sub(1, #prefix) == prefix then return "vantus", false end
  return nil, false
end

--- Determines the quality of a Midnight combat flask from its aura amount.
---@param aura table Flask aura data.
---@return string quality "yes" for maximum rank, "low" for rank one, or "unknown".
---@return string|nil reason Why the quality is unknown.
---@return number|nil amount Readable stat amount for display, even if unrecognized.
local function flaskQuality(aura)
  local points = aura.points
  if isSecret(points) then
    return "unknown", "flask quality data is restricted"
  end
  if type(points) ~= "table" then return "unknown", "flask quality data is unavailable" end
  if _G.issecrettable and _G.issecrettable(points) then
    return "unknown", "flask quality data is restricted"
  end
  local amount = points[1]
  if isSecret(amount) then return "unknown", "flask strength is restricted" end
  if type(amount) ~= "number" then return "unknown", "flask strength is unavailable" end
  -- The two Midnight combat-flask item ranks share a spell ID but provide 152 or 165 secondary stats.
  if amount == 165 then return "yes", nil, amount end
  if amount == 152 then return "low", nil, amount end
  return "unknown", "unrecognized flask strength " .. tostring(amount) .. " (expected 152 or 165)", amount
end

--- Determines whether food has the maximum strength for its Midnight stat family.
---@param aura table Food aura data.
---@param race string|nil Unlocalized player race, if available.
---@return string quality "yes", "low", or "unknown".
---@return string|nil reason Why the strength is unknown.
---@return number|nil amount Readable stat amount for display, before Pandaren normalization.
local function foodQuality(aura, race)
  local family = foodBySpell[aura.spellId]
  if not family then return "unknown", "food type is not recognized" end
  local points = aura.points
  if isSecret(points) then return "unknown", "food strength data is restricted" end
  if type(points) ~= "table" then return "unknown", "food strength data is unavailable" end
  if _G.issecrettable and _G.issecrettable(points) then
    return "unknown", "food strength data is restricted"
  end
  local strength = points[family.index]
  if isSecret(strength) then return "unknown", "food strength is restricted" end
  if type(strength) ~= "number" or strength <= 0 then return "unknown", "food strength is unavailable" end
  local amount = strength
  if not race then
    if strength < family.best then return "low", nil, amount end
    if strength >= family.best * 2 then return "yes", nil, amount end
    return "unknown", "player race is unavailable for food strength", amount
  end
  if race == "Pandaren" then strength = strength / 2 end
  return strength >= family.best and "yes" or "low", nil, amount
end

--- Scans one member; an incomplete or inaccessible scan never marks missing auras as absent.
---@param entry table Roster entry to update.
local function scan(entry)
  entry.buffs, entry.buffIcons, entry.auraIDs = {}, {}, {}
  entry.unknown, entry.unknownReason, entry.flaskQuality, entry.flaskReason = false, nil, nil, nil
  entry.foodQuality, entry.foodReason, entry.flaskAmount, entry.foodAmount = nil, nil, nil, nil
  local _, race = UnitRace(entry.unit)
  entry.race = not isSecret(race) and type(race) == "string" and race ~= "" and race or nil
  local connected, visible = UnitIsConnected(entry.unit), UnitIsVisible(entry.unit)
  if isSecret(connected) or isSecret(visible) then
    entry.unknownReason = "connection or visibility is restricted"
  elseif not connected then
    entry.unknownReason = "player is offline"
  elseif not visible then
    entry.unknownReason = "player is out of visibility range"
  elseif C_Secrets and C_Secrets.ShouldAurasBeSecret and C_Secrets.ShouldAurasBeSecret() then
    entry.unknownReason = "aura data is restricted by the client"
  elseif not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then
    entry.unknownReason = "the aura API is unavailable"
  end
  if entry.unknownReason then
    entry.unknown = true
    return
  end
  for index = 1, 255 do
    if C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
      and C_Secrets.ShouldUnitAuraIndexBeSecret(entry.unit, index, "HELPFUL") then
      entry.unknown = true
      entry.unknownReason = entry.unknownReason or "some auras are restricted by the client"
      break
    end
    -- The API can throw for a restricted aura rather than returning a secret value.
    local ok, aura = pcall(C_UnitAuras.GetAuraDataByIndex, entry.unit, index, "HELPFUL")
    if not ok or isSecret(aura) then
      entry.unknown = true
      entry.unknownReason = entry.unknownReason or "the client could not provide an aura"
      break
    end
    if not aura then return end
    local key, unknown = classifyAura(aura)
    if unknown then
      entry.unknown = true
      entry.unknownReason = entry.unknownReason or "some aura details are restricted"
    end
    if key then
      entry.buffs[key] = true
      if key == "flask" then
        local quality, reason, amount = flaskQuality(aura)
        if quality == "yes" or not entry.flaskQuality
          or (quality == "unknown" and entry.flaskQuality == "low") then
          entry.flaskQuality, entry.flaskReason, entry.flaskAmount = quality, reason, amount
        end
      elseif key == "food" then
        local quality, reason, amount = foodQuality(aura, entry.race)
        if quality == "yes" or not entry.foodQuality
          or (quality == "unknown" and entry.foodQuality == "low") then
          entry.foodQuality, entry.foodReason, entry.foodAmount = quality, reason, amount
        end
      end
      local icon = aura.icon
      if isSecret(icon) or not icon then
        local id = aura.spellId
        if not isSecret(id) and type(id) == "number" and C_Spell and C_Spell.GetSpellTexture then
          icon = C_Spell.GetSpellTexture(id)
        end
      end
      if not isSecret(icon) and icon then entry.buffIcons[key] = icon end
    end
    if key or unknown then
      if _G.issecrettable and _G.issecrettable(aura) then
        entry.unknown = true
        entry.unknownReason = entry.unknownReason or "some aura details are restricted"
      else
        local instanceID = aura.auraInstanceID
        if isSecret(instanceID) or not instanceID then
          entry.unknown = true
          entry.unknownReason = entry.unknownReason or "aura tracking information is unavailable"
        else entry.auraIDs[instanceID] = true end
      end
    end
  end
  -- The cap is a safety bound, not proof that the unit has no further auras.
  entry.unknown = true
  entry.unknownReason = entry.unknownReason or "the aura scan reached its limit"
end

--- Gets the display state for a check, preserving unknown results.
---@param entry table Roster entry.
---@param key string Category key.
---@return string status "yes", "no", "low", "exempt", or "unknown".
---@return string|nil reason Why the check is unknown.
local function status(entry, key)
  if key == "food" and entry.race == "EarthenDwarf" then return "exempt" end
  if entry.buffs[key] then
    if key == "flask" then return entry.flaskQuality, entry.flaskReason end
    if key == "food" then
      if not entry.race and entry.foodQuality == "low" then
        return "unknown", "player race is unavailable for food exemption"
      end
      return entry.foodQuality, entry.foodReason
    end
    return "yes"
  end
  if entry.unknown then return "unknown", entry.unknownReason end
  if key == "vantus" and not vantusPrefix() then return "unknown", "the Vantus Rune spell name is unavailable" end
  if key == "food" and not entry.race then return "unknown", "player race is unavailable for food exemption" end
  if key == "food" and not spellName(104280) then return "unknown", "the food spell name is unavailable" end
  return "no"
end

--- Builds the current group roster and tracks which class buffs can be supplied.
local function buildRoster()
  entries, entriesByUnit, providers, availableCategories = {}, {}, {}, {}
  unknownNameUnits, unknownClassUnits = {}, {}
  local raid = IsInRaid()
  local count = GetNumGroupMembers()
  local units = {}
  if raid then
    for i = 1, count do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, math.max(count - 1, 0) do units[#units + 1] = "party" .. i end
  end
  for _, unit in ipairs(units) do
    local name = GetUnitName(unit, true)
    local _, class = UnitClass(unit)
    local classKnown = not isSecret(class) and type(class) == "string" and class ~= ""
    local nameKnown = not isSecret(name) and name
    if classKnown then
      providers[class] = true
    else
      unknownClassUnits[#unknownClassUnits + 1] = nameKnown and name or unit
    end
    if nameKnown then
      local entry = { unit = unit, name = name, class = classKnown and class or nil }
      scan(entry)
      entries[#entries + 1] = entry
      entriesByUnit[unit] = entry
      if raid then
        local isPlayer = UnitIsUnit(unit, "player")
        if not isSecret(isPlayer) and isPlayer then entriesByUnit.player = entry end
      end
    else
      unknownNameUnits[#unknownNameUnits + 1] = unit
    end
  end
  for _, category in ipairs(categories) do
    if not category.class or providers[category.class] then
      availableCategories[#availableCategories + 1] = category
    end
  end
end

--- Renders a roster entry into a pooled ScrollBox row.
---@param row Frame Row frame.
---@param entry table Roster entry.
local function renderRow(row, entry)
  if not row.Name then
    row.ReadyIcon = row:CreateTexture(nil, "ARTWORK")
    row.ReadyIcon:SetSize(ICON_SIZE, ICON_SIZE)
    row.ReadyIcon:SetPoint("LEFT", 2, 0)
    row.ReadyUnknown = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.ReadyUnknown:SetPoint("CENTER", row.ReadyIcon)
    row.Name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.Name:SetPoint("LEFT", ICON_SIZE + 4, 0)
    row.Name:SetJustifyH("LEFT")
    row.Name:SetWordWrap(false)
    row.FlaskQuality = row:CreateTexture(nil, "OVERLAY")
    row.FlaskQuality:SetSize(12, 12)
    row.Columns = {}
    for i = 1, #categories do
      local icon = row:CreateTexture(nil, "ARTWORK")
      icon:SetSize(ICON_SIZE, ICON_SIZE)
      icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
      local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      text:SetPoint("CENTER", icon)
      -- Mirrors MRT's stat-amount overlay using Blizzard's item-count font.
      local amount = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
      amount:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 4, -1)
      amount:SetJustifyH("RIGHT")
      row.Columns[i] = { Icon = icon, Text = text, Amount = amount }
    end
  end
  if row.nameColumnWidth ~= nameColumnWidth then
    row.Name:SetWidth(math.max(nameColumnWidth - ICON_SIZE - 4, 1))
    for i, cell in ipairs(row.Columns) do
      cell.Icon:ClearAllPoints()
      cell.Icon:SetPoint("LEFT", nameColumnWidth + (i - 1) * COLUMN_WIDTH + (COLUMN_WIDTH - ICON_SIZE) / 2, 0)
    end
    row.nameColumnWidth = nameColumnWidth
  end
  row.entry = entry
  local ready = GetReadyCheckStatus(entry.unit)
  local readyTexture
  if not isSecret(ready) and type(ready) == "string" then readyTexture = readyTextures[ready] end
  row.ReadyIcon:SetTexture(readyTexture)
  row.ReadyIcon:SetShown(readyTexture ~= nil)
  row.ReadyUnknown:SetText(isSecret(ready) and "|cffffff00?|r" or "")
  row.Name:SetText(entry.name)
  row.FlaskQuality:Hide()
  for column, category in ipairs(availableCategories) do
    local value = status(entry, category.key)
    local cell = row.Columns[column]
    -- A known aura can have an unavailable icon; keep it distinct from a missing or unknown aura.
    local present = value ~= "exempt" and (value == "yes" or value == "low" or entry.buffs[category.key])
    cell.Icon:SetTexture(present and (entry.buffIcons[category.key] or 134400) or nil)
    cell.Icon:SetShown(present)
    local amount = present and (category.key == "flask" and entry.flaskAmount
      or category.key == "food" and entry.foodAmount)
    -- An unrecognized amount keeps the centered "?", so the overlay is only shown for known ranks.
    if amount and (value == "yes" or value == "low") then
      cell.Text:SetText("")
      cell.Amount:SetText(amount)
      if value == "yes" then cell.Amount:SetTextColor(0, 1, 0) else cell.Amount:SetTextColor(1, 0.1, 0.1) end
    else
      cell.Text:SetText(value == "unknown" and "|cffffff00?|r" or value == "exempt" and "|cffaaaaaaN/A|r" or "")
      cell.Amount:SetText("")
    end
    local quality = category.key == "flask" and
      (value == "yes" and "Professions-Icon-Quality-12-Tier2-Inv"
        or value == "low" and "Professions-Icon-Quality-12-Tier1-Inv")
    if quality then
      row.FlaskQuality:ClearAllPoints()
      -- The bottom-right corner holds the stat amount, so the rank badge sits top-left.
      row.FlaskQuality:SetPoint("TOPLEFT", cell.Icon, "TOPLEFT", -3, 2)
      row.FlaskQuality:SetAtlas(quality)
      row.FlaskQuality:Show()
    end
  end
  for i = #availableCategories + 1, #categories do
    row.Columns[i].Icon:Hide()
    row.Columns[i].Text:SetText("")
    row.Columns[i].Amount:SetText("")
  end
end

--- Saves the window's current anchor for the next login.
local function savePosition()
  local point, _, relativePoint, x, y = window:GetPoint()
  settings().point, settings().relativePoint, settings().x, settings().y = point, relativePoint, x, y
end

--- Restores the active profile's window anchor.
local function applyPosition()
  positionSettings = settings()
  window:ClearAllPoints()
  window:SetPoint(positionSettings.point, UIParent, positionSettings.relativePoint, positionSettings.x, positionSettings.y)
end

--- Fits the window to its roster and columns, or preserves its manually chosen size.
local function sizeWindow()
  if positionSettings ~= settings() then applyPosition() end
  local width = nameColumnWidth + #availableCategories * COLUMN_WIDTH + 45
  local screenWidth, screenHeight = UIParent:GetWidth(), UIParent:GetHeight()
  local minWidth = math.min(width, screenWidth)
  local minHeight = math.min(MIN_HEIGHT, screenHeight)
  window:SetResizeBounds(minWidth, minHeight, screenWidth, screenHeight)
  local fit = settings().fitToContent
  -- The fitted size is automatic, so manual resizing is only offered when fitting is off.
  if window.ResizeButton then window.ResizeButton:SetShown(not fit) end
  if window.isResizing then return end
  local height = HEADER_HEIGHT + ROW_HEIGHT + 2 + math.max(#entries, 1) * ROW_HEIGHT + FOOTER_HEIGHT
  local targetWidth = fit and minWidth or math.min(math.max(settings().width, minWidth), screenWidth)
  local targetHeight = fit and math.min(math.max(height, minHeight), MAX_FIT_HEIGHT, screenHeight)
    or math.min(math.max(settings().height, minHeight), screenHeight)
  if fit and not window.isMoving then
    -- Keep the top-left fixed as content changes, unless the fitted window would leave the screen.
    local left, top = window:GetLeft(), window:GetTop()
    if left and top then
      local newLeft = math.max(math.min(left, screenWidth - targetWidth), 0)
      local newTop = math.min(math.max(top, targetHeight), screenHeight)
      window:ClearAllPoints()
      window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", newLeft, newTop)
      savePosition()
    end
  end
  window:SetSize(targetWidth, targetHeight)
  window:SetHitRectInsets(0, 0, 0, minimized and (targetHeight - HEADER_HEIGHT) or 0)
end

--- Draws the available column headings and current roster.
local function render()
  if not window or not window:IsShown() then return end
  local widest = NAME_WIDTH
  for _, entry in ipairs(entries) do
    window.Measure:SetText(entry.name)
    widest = math.max(widest, math.ceil(window.Measure:GetUnboundedStringWidth()) + ICON_SIZE + 4)
  end
  nameColumnWidth = math.min(widest, math.max(UIParent:GetWidth() - #availableCategories * COLUMN_WIDTH - 45, 1))
  for column, category in ipairs(availableCategories) do
    window.Headings[column]:ClearAllPoints()
    window.Headings[column]:SetPoint("TOPLEFT", window.Header, "BOTTOMLEFT",
      5 + nameColumnWidth + (column - 1) * COLUMN_WIDTH, -2)
    window.Headings[column]:SetText(category.short)
  end
  for i = #availableCategories + 1, #categories do window.Headings[i]:SetText("") end
  sizeWindow()
  window.ScrollBox:SetDataProvider(CreateDataProvider(entries), ScrollBoxConstants.RetainScrollPosition)
end

--- Redraws a single visible member without rebuilding the scrolling list.
---@param entry table Roster entry.
local function redrawEntry(entry)
  --- Updates the matching pooled ScrollBox row.
  ---@param row Frame Pooled row.
  window.ScrollBox:ForEachFrame(function(row)
    if row.entry == entry then renderRow(row, entry) end
  end)
end

--- Collapses the body while leaving the header usable, as the Damage Meter does.
---@param value boolean Whether only the header should be visible.
local function setMinimized(value)
  minimized = value
  local suffix = value and "expand-all" or "collapse-all"
  window.MinimizeButton:GetNormalTexture():SetAtlas("ui-questtrackerbutton-" .. suffix,
    TextureKitConstants.UseAtlasSize)
  window.MinimizeButton:GetPushedTexture():SetAtlas("ui-questtrackerbutton-" .. suffix .. "-pressed",
    TextureKitConstants.UseAtlasSize)
  window.MinimizeContainer:SetShown(not value)
  window:SetHitRectInsets(0, 0, 0, value and (window:GetHeight() - HEADER_HEIGHT) or 0)
end

--- Fades the resize handle and scroll bar when the pointer leaves the window.
---@param self Frame The Raid Status window.
local function onHoverUpdate(self)
  if self:IsMouseOver() or self.isResizing then return end
  self.hovered = false
  self:SetScript("OnUpdate", nil)
  self.MinimizeContainer.ShowResizeButton:Play(true)
  self.MinimizeContainer.EmphasizeScrollBar:Play(true)
end

--- Emphasizes the resize handle and scroll bar while the window is hovered.
local function onWindowEnter()
  if window.hovered then return end
  window.hovered = true
  window:SetScript("OnUpdate", onHoverUpdate)
  window.MinimizeContainer.ShowResizeButton:Play()
  window.MinimizeContainer.EmphasizeScrollBar:Play()
end

--- Creates a Damage Meter-style alpha animation.
---@param region Region Region to animate.
---@param fromAlpha number Alpha when the window is not hovered.
---@return AnimationGroup group Animation, reversible with Play(true).
local function createFade(region, fromAlpha)
  region:SetAlpha(fromAlpha)
  local group = region:CreateAnimationGroup()
  group:SetToFinalAlpha(true)
  local alpha = group:CreateAnimation("Alpha")
  alpha:SetFromAlpha(fromAlpha)
  alpha:SetToAlpha(1)
  alpha:SetDuration(FADE_DURATION)
  return group
end

--- Builds the header cog's actions, including a way to close the window.
---@param _ Frame Cog button.
---@param rootDescription table Menu description.
local function buildSettingsMenu(_, rootDescription)
  rootDescription:SetTag(SETTINGS_MENU_TAG)
  rootDescription:CreateCheckbox("Fit to Content",
    --- Reads the automatic sizing preference.
    ---@return boolean enabled Whether fitting is enabled.
    function() return settings().fitToContent end,
    --- Toggles automatic sizing.
    function() module:SetFitToContent(not settings().fitToContent) end)
  --- Sends the current group report.
  rootDescription:CreateButton("Report", function() module:Report() end)
  --- Closes the window without disabling the module.
  rootDescription:CreateButton(CLOSE or "Close", function() window:Hide() end)
end

--- Creates the DamageMeterSessionWindow-style header, body and scrolling member list.
local function createWindow()
  window = CreateFrame("Frame", "SlackHacksRaidStatus", UIParent)
  window:Hide()
  window:SetSize(settings().width, settings().height)
  applyPosition()
  window:SetClampedToScreen(true)
  window:SetMovable(true)
  window:SetResizable(true)
  window:SetResizeBounds(NAME_WIDTH + 4 * COLUMN_WIDTH + 45, MIN_HEIGHT)
  window:EnableMouse(true)
  window:RegisterForDrag("LeftButton")
  --- Starts dragging the window when it is movable.
  ---@param self Frame The Raid Status window.
  window:SetScript("OnDragStart", function(self)
    if self:IsMovable() then
      self.isMoving = true
      self:StartMoving()
    end
  end)
  --- Stops dragging and persists the resulting position.
  ---@param self Frame The Raid Status window.
  window:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self.isMoving = false
    savePosition()
  end)
  window:SetScript("OnEnter", onWindowEnter)

  local header = window:CreateTexture(nil, "BACKGROUND")
  header:SetAtlas("ui-damagemeters-header-bar")
  header:SetHeight(HEADER_HEIGHT)
  header:SetPoint("TOPLEFT")
  header:SetPoint("TOPRIGHT")
  window.Header = header

  local minimizeButton = CreateFrame("Button", nil, window)
  minimizeButton:SetSize(18, 19)
  minimizeButton:SetPoint("TOPRIGHT", header, "TOPRIGHT", -3, -5)
  minimizeButton:SetNormalAtlas("ui-questtrackerbutton-collapse-all")
  minimizeButton:SetPushedAtlas("ui-questtrackerbutton-collapse-all-pressed")
  minimizeButton:SetHighlightAtlas("ui-questtrackerbutton-red-highlight", "ADD")
  --- Toggles the collapsed window state.
  minimizeButton:SetScript("OnClick", function() setMinimized(not minimized) end)
  window.MinimizeButton = minimizeButton

  local cog = createSettingsCog(window, buildSettingsMenu)
  cog:SetPoint("RIGHT", minimizeButton, "LEFT", -2, -2)
  window.SettingsDropdown = cog

  local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormalMed1")
  title:SetJustifyH("LEFT")
  title:SetWordWrap(false)
  title:SetPoint("TOPLEFT", header, "TOPLEFT", 8, -9)
  title:SetPoint("RIGHT", cog, "LEFT", -4, 0)
  title:SetText("Raid Status")
  window.Title = title

  local measure = window:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  measure:SetPoint("TOPLEFT")
  measure:SetAlpha(0)
  window.Measure = measure

  local container = CreateFrame("Frame", nil, window)
  container:SetAllPoints()
  container:SetUsingParentLevel(true)
  window.MinimizeContainer = container

  local background = container:CreateTexture(nil, "BACKGROUND")
  background:SetAtlas("damagemeters-background")
  background:SetAllPoints()
  background:SetAlpha(0.5)
  window.Background = background

  window.Headings = {}
  for i = 1, #categories do
    local heading = container:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    heading:SetSize(COLUMN_WIDTH, ROW_HEIGHT)
    heading:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 5 + NAME_WIDTH + (i - 1) * COLUMN_WIDTH, -2)
    window.Headings[i] = heading
  end
  local legend = container:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  legend:SetPoint("BOTTOMLEFT", 14, 14)
  legend:SetText("Icon: present   #: stat   ?: unknown   N/A: exempt")
  local report = CreateFrame("Button", nil, container, "UIPanelButtonTemplate")
  report:SetSize(85, 22)
  report:SetPoint("BOTTOMRIGHT", -55, 8)
  report:SetText("Report")
  legend:SetPoint("RIGHT", report, "LEFT", -6, 0)
  legend:SetWordWrap(false)
  --- Sends the current report when the button is clicked.
  report:SetScript("OnClick", function() module:Report() end)
  local scrollBox = CreateFrame("Frame", nil, container, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, container, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 0, 0)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 0, 8)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_HEIGHT)
  view:SetElementInitializer("Frame", renderRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
  local topLeft = CreateAnchor("TOPLEFT", header, "BOTTOMLEFT", 5, -ROW_HEIGHT - 2)
  ScrollUtil.AddManagedScrollBarVisibilityBehavior(scrollBox, scrollBar,
    { topLeft, CreateAnchor("BOTTOMRIGHT", -1 - SCROLL_BAR_SPACE, FOOTER_HEIGHT) },
    { topLeft, CreateAnchor("BOTTOMRIGHT", -1, FOOTER_HEIGHT) })
  window.ScrollBox = scrollBox

  local resizeButton = CreateFrame("Button", nil, container)
  resizeButton:SetSize(60, 60)
  resizeButton:SetPoint("BOTTOMRIGHT", 9, -8)
  resizeButton:SetNormalAtlas("damagemeters-scalehandle")
  resizeButton:SetHighlightAtlas("damagemeters-scalehandle-hover")
  resizeButton:SetPushedAtlas("damagemeters-scalehandle-pressed")
  resizeButton:SetScript("OnEnter", onWindowEnter)
  --- Starts resizing with the native handle's pressed appearance.
  ---@param self Button Resize handle.
  ---@param mouseButton string Mouse button.
  resizeButton:SetScript("OnMouseDown", function(self, mouseButton)
    if mouseButton ~= "LeftButton" or settings().fitToContent then return end
    self:SetButtonState("PUSHED", true)
    self:GetHighlightTexture():Hide()
    window.isResizing = true
    window:SetResizeBounds(math.min(nameColumnWidth + #availableCategories * COLUMN_WIDTH + 45, UIParent:GetWidth()),
      math.min(MIN_HEIGHT, UIParent:GetHeight()), UIParent:GetWidth(), UIParent:GetHeight())
    window:StartSizing("BOTTOMRIGHT")
  end)
  --- Stops resizing and restores the handle's normal appearance.
  ---@param self Button Resize handle.
  ---@param mouseButton string Mouse button.
  resizeButton:SetScript("OnMouseUp", function(self, mouseButton)
    if mouseButton ~= "LeftButton" then return end
    self:SetButtonState("NORMAL", false)
    self:GetHighlightTexture():Show()
    window.isResizing = false
    window:StopMovingOrSizing()
    settings().width, settings().height = window:GetWidth(), window:GetHeight()
    savePosition()
    sizeWindow()
  end)
  window.ResizeButton = resizeButton
  resizeButton:SetShown(not settings().fitToContent)
  container.ShowResizeButton = createFade(resizeButton, 0)
  container.EmphasizeScrollBar = createFade(scrollBar, SCROLL_BAR_IDLE_ALPHA)
  setMinimized(minimized)

  --- Stops aura updates, resizing, and hover work when the window closes.
  ---@param self Frame The Raid Status window.
  window:SetScript("OnHide", function(self)
    module:UnregisterEvent("UNIT_AURA")
    if self.isMoving then
      self:StopMovingOrSizing()
      self.isMoving = false
      savePosition()
    end
    if self.isResizing then
      self:StopMovingOrSizing()
      self.isResizing = false
      settings().width, settings().height = self:GetWidth(), self:GetHeight()
      savePosition()
      self.ResizeButton:SetButtonState("NORMAL", false)
      self.ResizeButton:GetHighlightTexture():Show()
    end
    self:SetScript("OnUpdate", nil)
    self.hovered = false
    self.MinimizeContainer.ShowResizeButton:Play(true)
    self.MinimizeContainer.EmphasizeScrollBar:Play(true)
  end)
end

--- Enables automatic fitting or restores the manually chosen window size.
---@param enabled boolean Whether to fit to the current roster.
function module:SetFitToContent(enabled)
  settings().fitToContent = enabled
  if window and window:IsShown() then sizeWindow() end
  local registry = LibStub and LibStub("AceConfigRegistry-3.0", true)
  if registry then registry:NotifyChange("SlackHacks") end
end

--- Refreshes the roster and displayed checks if the window is open.
function module:Refresh()
  if not self:IsAvailable() then
    reopenAfterCombat = false
    if window then window:Hide() end
    return
  end
  if InCombatLockdown() or not window or not window:IsShown() then return end
  buildRoster()
  render()
end

--- Shows the window and starts live aura updates.
function module:Show()
  if not self:IsAvailable() or InCombatLockdown() then return end
  if not window then createWindow() end
  setMinimized(false)
  buildRoster()
  window:Show()
  self:RegisterEvent("UNIT_AURA")
  render()
end

--- Reports selected checks, including raid warnings for low-quality consumables and uncheckable players,
--- followed by a summary of how many group members have all selected buffs.
---@param reuseRoster boolean|nil Use the just-scanned ready-check roster instead of scanning again.
function module:Report(reuseRoster)
  if not self:IsAvailable() then return end
  local destination = settings().reportDestination
  local inRaid = IsInRaid()
  if destination == "none" then
    if not inRaid then return end
    local hasSelection = false
    for _, category in ipairs(categories) do
      if settings()[category.key] then hasSelection = true; break end
    end
    if not hasSelection then return end
  end
  if InCombatLockdown() then
    Self:Print("Raid Status: Checks are unavailable during combat.")
    return
  end
  if destination ~= "group" and destination ~= "local" and destination ~= "none" then
    Self:Print("Raid Status: Invalid report destination; choose one in Options.")
    return
  end
  local channel
  if destination == "group" then
    channel = IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and "INSTANCE_CHAT"
      or IsInRaid() and "RAID" or IsInGroup() and "PARTY"
    if not channel then Self:Print("Raid Status: Join a group to send a report."); return end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
      Self:Print("Raid Status: Chat messaging is currently unavailable.")
      return
    end
  end
  if not reuseRoster then buildRoster() end
  local send = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage
  local unknown, selected = #unknownNameUnits > 0, false
  local sendFailed, raidSendFailed = false, false
  local unknownProviders, unknownEntries, unknownEntriesByEntry = {}, {}, {}
  local eligibleEntries, checkableEntries, incompleteEntries = {}, {}, {}
  --- Sends one report line and stops sending to that destination if the client rejects it.
  ---@param text string Message to send.
  ---@param raid boolean|nil Send this line to raid chat regardless of the configured destination.
  local function sendLine(text, raid)
    if raid and raidSendFailed or not raid and sendFailed then return end
    if not raid and destination == "none" then return end
    if not raid and destination == "local" then
      Self:Print(text)
      return
    end
    if raid and C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then
      raidSendFailed = true
      Self:Print("Raid Status: Raid chat messaging is currently unavailable.")
      return
    end
    local result = send(text, raid and "RAID" or channel)
    local success = Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
    if isSecret(result) or result == false or (type(result) == "number" and result ~= success) then
      if raid then raidSendFailed = true else sendFailed = true end
      Self:Print("Raid Status: The client could not send the complete report.")
    end
  end
  for _, category in ipairs(categories) do
    if settings()[category.key] then
      selected = true
      if category.class and #unknownClassUnits > 0 and not providers[category.class] then
        unknown = true
        unknownProviders[#unknownProviders + 1] = category.name
      end
    end
  end
  for _, category in ipairs(availableCategories) do
    if settings()[category.key] then
      local line = "Raid Status - " .. category.name .. ": "
      local prefix = line
      local lowLine = prefix
      for _, entry in ipairs(entries) do
        local value, reason = status(entry, category.key)
        if value ~= "exempt" then
          eligibleEntries[entry] = true
          if value ~= "unknown" then checkableEntries[entry] = true end
        end
        if value == "no" or value == "low" or value == "unknown" then incompleteEntries[entry] = true end
        if value == "unknown" then
          unknown = true
          local detail = unknownEntriesByEntry[entry]
          if not detail then
            detail = { name = entry.name, reasons = {}, checksByReason = {} }
            unknownEntriesByEntry[entry] = detail
            unknownEntries[#unknownEntries + 1] = detail
          end
          reason = reason or "reason unavailable"
          if not detail.checksByReason[reason] then
            detail.checksByReason[reason] = {}
            detail.reasons[#detail.reasons + 1] = reason
          end
          local checks = detail.checksByReason[reason]
          checks[#checks + 1] = category.name
        elseif value == "no" or value == "low" then
          -- Lower-rank flasks are reported as missing flasks; food keeps its rank note.
          local name = entry.name .. (value == "low" and category.key ~= "flask" and " (low rank)" or "")
          -- Low-rank lines use raid chat regardless of destination, so only split them out when the
          -- normal line would go elsewhere; otherwise one combined line avoids a duplicate prefix.
          if value == "low" and inRaid and channel ~= "RAID" then
            local addition = (lowLine == prefix and "" or ", ") .. name
            if #lowLine + #addition > 240 and lowLine ~= prefix then
              sendLine(lowLine, true)
              lowLine, addition = prefix, name
            end
            lowLine = lowLine .. addition
          else
            local addition = (line == prefix and "" or ", ") .. name
            if #line + #addition > 240 and line ~= prefix then
              sendLine(line)
              line, addition = prefix, name
            end
            line = line .. addition
          end
        end
      end
      if line ~= prefix then sendLine(line) end
      if lowLine ~= prefix then sendLine(lowLine, true) end
    end
  end
  if inRaid and selected then
    local prefix = "Raid Status - Could not check players: "
    local line = prefix
    --- Adds one player to the raid warning, splitting before the chat limit.
    ---@param name string Player name or unit token.
    local function addUncheckable(name)
      local addition = (line == prefix and "" or ", ") .. name
      if #line + #addition > 240 and line ~= prefix then
        sendLine(line, true)
        line, addition = prefix, name
      end
      line = line .. addition
    end
    for _, unit in ipairs(unknownNameUnits) do addUncheckable(unit) end
    for _, entry in ipairs(entries) do
      if eligibleEntries[entry] and not checkableEntries[entry] then addUncheckable(entry.name) end
    end
    if line ~= prefix then sendLine(line, true) end
  end
  if destination == "none" then
    render()
    return
  end
  if not selected then
    Self:Print("Raid Status: Select at least one check before reporting.")
    render()
    return
  end
  if unknown then
    if #unknownNameUnits > 0 then
      Self:Print("Raid Status: Could not identify group members: " .. table.concat(unknownNameUnits, ", ") .. ".")
    end
    if #unknownProviders > 0 then
      Self:Print("Raid Status: Cannot determine providers for " .. table.concat(unknownProviders, ", ")
        .. "; class unavailable for " .. table.concat(unknownClassUnits, ", ") .. ".")
    end
    for _, detail in ipairs(unknownEntries) do
      local checks = {}
      for _, reason in ipairs(detail.reasons) do
        checks[#checks + 1] = table.concat(detail.checksByReason[reason], ", ") .. " (" .. reason .. ")"
      end
      Self:Print("Raid Status: " .. detail.name .. ": could not check " .. table.concat(checks, "; ") .. ".")
    end
  end
  -- Unidentified members are counted in the group size but can never be confirmed as fully buffed.
  local total, complete = #entries + #unknownNameUnits, 0
  for _, entry in ipairs(entries) do
    if not incompleteEntries[entry] then complete = complete + 1 end
  end
  if complete == total and not unknown then
    sendLine("Raid Status: All buffs present!")
  else
    sendLine(("Raid Status: %d/%d players have all buffs."):format(complete, total))
  end
  render()
end

--- Checks whether a manual action is available and explains any restriction.
---@return boolean allowed Whether the action can run.
local function canRequest()
  local available, reason = module:IsAvailable()
  if not isRetail() then
    Self:Print("Raid Status: This feature is only available on Retail.")
  elseif not available then
    Self:Print("Raid Status: " .. reason)
  elseif InCombatLockdown() then
    Self:Print("Raid Status: Checks are unavailable during combat.")
  else
    return true
  end
  return false
end

--- Runs an explicitly requested report, explaining when the module is unavailable.
function module:RequestReport()
  if canRequest() then self:Report() end
end

--- Opens the window on request, explaining when the module is unavailable.
function module:RequestWindow()
  if canRequest() then self:Show() end
end

--- Toggles the window without sending a report.
function module:ToggleWindow()
  if window and window:IsShown() then window:Hide() else self:RequestWindow() end
end

--- Refreshes a visible row only when an aura change may affect a tracked check.
---@param event string Event name.
---@param unit string Changed unit token.
---@param updateInfo table|nil Aura update details.
function module:UNIT_AURA(event, unit, updateInfo)
  if not self:IsAvailable() then self:Refresh(); return end
  if InCombatLockdown() or not window or not window:IsShown() or isSecret(unit) then return end
  local entry = entriesByUnit[unit]
  if not entry then return end
  local changed = not updateInfo or isSecret(updateInfo)
    or (_G.issecrettable and _G.issecrettable(updateInfo))
  if not changed then
    local full = updateInfo.isFullUpdate
    changed = isSecret(full) or full
  end
  if not changed and _G.issecrettable then
    changed = _G.issecrettable(updateInfo.addedAuras)
      or _G.issecrettable(updateInfo.removedAuraInstanceIDs)
      or _G.issecrettable(updateInfo.updatedAuraInstanceIDs)
  end
  if not changed then
    changed = isSecret(updateInfo.addedAuras) or isSecret(updateInfo.removedAuraInstanceIDs)
      or isSecret(updateInfo.updatedAuraInstanceIDs)
  end
  if not changed then
    for _, aura in ipairs(updateInfo.addedAuras or {}) do
      local key, unknown = classifyAura(aura)
      if key or unknown then changed = true; break end
    end
  end
  if not changed then
    for _, id in ipairs(updateInfo.removedAuraInstanceIDs or {}) do
      if isSecret(id) or entry.auraIDs[id] then changed = true; break end
    end
  end
  if not changed then
    for _, id in ipairs(updateInfo.updatedAuraInstanceIDs or {}) do
      if isSecret(id) or entry.auraIDs[id] then changed = true; break end
      -- A restricted lookup can throw even if the update's instance ID was readable.
      local ok, aura = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, id)
      if not ok or isSecret(aura) then changed = true; break end
      if aura then
        local key, unknown = classifyAura(aura)
        if key or unknown then changed = true; break end
      end
    end
  end
  if changed then
    scan(entry)
    redrawEntry(entry)
  end
end

--- Opens the window and reports selected checks at the start of a ready check.
function module:READY_CHECK()
  self:Show()
  self:Report(true)
end

--- Updates ready states or the roster when group information changes.
function module:GROUP_ROSTER_UPDATE()
  self:Refresh()
end

--- Hides the window and stops aura updates during combat.
function module:PLAYER_REGEN_DISABLED()
  if window and window:IsShown() then
    reopenAfterCombat = true
    window:Hide()
  end
end

--- Restores a previously visible window and refreshes it after combat.
function module:PLAYER_REGEN_ENABLED()
  if reopenAfterCombat then
    reopenAfterCombat = false
    self:Show()
  end
end

--- Updates the responding member's displayed ready-check state.
---@param event string Event name.
---@param unit string Responding unit token.
function module:READY_CHECK_CONFIRM(event, unit)
  if not window or not window:IsShown() or isSecret(unit) then return end
  local entry = entriesByUnit[unit]
  if entry then redrawEntry(entry) end
end

--- Updates the displayed final ready-check response states.
function module:READY_CHECK_FINISHED()
  if window and window:IsShown() then render() end
end

--- Handles the manual window and report commands.
---@param input string Slash command arguments.
function module:HandleCommand(input)
  if input:match("^%s*report%s*$") then self:RequestReport()
  elseif input:match("^%s*$") then self:RequestWindow()
  else Self:Print("Raid Status: Use /shraidstatus or /shraidstatus report.") end
end

--- Enables or disables this sub-module and saves the choice.
---@param enabled boolean Desired state.
function module:SetEnabled(enabled)
  settings().enabled = enabled
  if enabled then self:Enable() else self:Disable() end
end

--- Keeps the module inactive when its switches or client do not allow it.
function module:OnInitialize()
  if not isAllowed() then self:Disable() end
end

--- Registers ready checks and the manual command.
function module:OnEnable()
  if not isAllowed() then self:Disable(); return end
  self:RegisterEvent("READY_CHECK")
  self:RegisterEvent("READY_CHECK_CONFIRM")
  self:RegisterEvent("READY_CHECK_FINISHED")
  self:RegisterEvent("GROUP_ROSTER_UPDATE")
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "Refresh")
  self:RegisterEvent("PLAYER_DIFFICULTY_CHANGED", "Refresh")
  self:RegisterEvent("PLAYER_REGEN_DISABLED")
  self:RegisterEvent("PLAYER_REGEN_ENABLED")
  if SlashCmdList and SlashCmdList.ACECONSOLE_SHRAIDSTATUS then
    Self:Print("Raid Status: /shraidstatus is already registered by another addon.")
  else
    self:RegisterChatCommand("shraidstatus", "HandleCommand")
    commandRegistered = true
  end
end

--- Removes listeners and hides the window without changing saved preferences.
function module:OnDisable()
  self:UnregisterAllEvents()
  if commandRegistered then
    self:UnregisterChatCommand("shraidstatus")
    commandRegistered = false
  end
  if window then window:Hide() end
  reopenAfterCombat = false
  entries, entriesByUnit, providers, availableCategories = {}, {}, {}, {}
  unknownNameUnits, unknownClassUnits = {}, {}
end
