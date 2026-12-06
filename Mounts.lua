setfenv(1, _G.SlackHacks)

local module = Self:NewModule("Mounts")
Self.Mounts = module

-- Mount journal IDs, rather than localized names, identify the services each mount provides.
local SERVICE_MOUNTS = {
  repair = { [280] = true, [284] = true, [460] = true, [1039] = true, [2237] = true, [2948] = true },
  transmog = { [460] = true, [2237] = true },
  mail = { [2265] = true, [2948] = true },
  auction = { [1039] = true, [2265] = true },
}

MOUNT_ACTIONS = {
  { key = "general", name = "General Mount", binding = "SLACKHACKS_GENERAL_MOUNT", static = true },
  { key = "overrideFlying", name = "Override Flyable Mount", binding = "SLACKHACKS_OVERRIDE_FLYING_MOUNT" },
  { key = "repair", name = "Repair Mount", binding = "SLACKHACKS_REPAIR_MOUNT", static = true },
  { key = "transmog", name = "Transmog Mount", binding = "SLACKHACKS_TRANSMOG_MOUNT", static = true },
  { key = "mail", name = "Mail Mount", binding = "SLACKHACKS_MAIL_MOUNT", static = true },
  { key = "auction", name = "Auction House Mount", binding = "SLACKHACKS_AUCTION_MOUNT", static = true },
  { key = "randomFavorite", name = "Random Favorite", binding = "SLACKHACKS_RANDOM_FAVORITE_MOUNT" },
  { key = "target", name = "Match-Target-Player Mount", binding = "SLACKHACKS_TARGET_MOUNT" },
}

-- The journal exposes MountType DB2 IDs, not their flight flags; unknown IDs must not be treated as flying.
local FLYING_MOUNT_TYPES = {
  [229] = true, [238] = true, [242] = true, [247] = true, [248] = true, [263] = true,
  [398] = true, [402] = true, [407] = true, [424] = true, [426] = true, [428] = true,
  [429] = true, [435] = true, [436] = true, [437] = true, [442] = true, [444] = true,
  [445] = true, [446] = true,
}

local DEFAULT_MOUNTS = {
  { key = "ground", name = "Ground Mount" },
  { key = "flying", name = "Flying Mount" },
  { key = "swimming", name = "Swimming Mount" },
  { key = "repair", name = "Repair Mount" },
  { key = "transmog", name = "Transmog Mount" },
  { key = "mail", name = "Mail Mount" },
  { key = "auction", name = "Auction House Mount" },
}

local GROUP_CONDITIONS = { "party", "raid", "allGuild" }
local SITUATION_VALUES = {
  flight = { nonflyable = "Non-Flyable Area", flyable = "Flyable Area" },
  location = { delve = "Delves", dungeon = "Dungeon", raid = "Raid", arena = "Arenas", battleground = "Battlegrounds" },
  pvp = { flagged = "Flagged", warmode = "War Mode" },
  weather = { clear = "Clear", rain = "Rain", snow = "Snow", sandstorm = "Sandstorm" },
  time = { morning = "Morning", midday = "Midday", evening = "Evening", night = "Night" },
}

--- Returns whether a value is unavailable to addon code because it is secret.
---@param value any Value returned by the client.
---@return boolean secret
local function isSecret(value)
  return _G.issecretvalue and _G.issecretvalue(value) or false
end

--- Returns this character's settings.
---@return table settings
local function settings()
  return db.char.mounts
end

--- Returns whether the client supplies the mount journal APIs used by this module.
---@return boolean supported
function module:IsSupported()
  return not not (C_MountJournal and C_MountJournal.GetMountIDs
    and C_MountJournal.GetMountInfoByID and C_MountJournal.SummonByID)
end

--- Enables or disables the module for the current character.
---@param enabled boolean Desired state.
function module:SetEnabled(enabled)
  if enabled and not self:IsSupported() then
    prn("the Mounts module is not supported on this client.")
    return
  end
  settings().enabled = enabled
  if enabled then self:Enable() else self:Disable() end
end

--- Initializes the module using this character's opt-in setting.
function module:OnInitialize()
  if not settings().enabled or not self:IsSupported() then
    if settings().enabled and not self:IsSupported() then
      prn("the Mounts module is not supported on this client.")
    end
    self:SetEnabledState(false)
  end
end

--- Returns whether the given mount is collected and usable in the current situation.
---@param mountID number|nil Mount journal ID.
---@return boolean usable
local function mountUsable(mountID)
  if type(mountID) ~= "number" or mountID <= 0 then return false end
  local name, _, _, _, usable, _, _, _, _, hidden, collected = C_MountJournal.GetMountInfoByID(mountID)
  if not name or not collected or hidden or not usable then return false end
  if C_MountJournal.GetMountUsabilityByID then
    -- Check the location as well as collection/class restrictions before choosing a fallback.
    return not not C_MountJournal.GetMountUsabilityByID(mountID, true)
  end
  return true
end

--- Check whether a mount can be summoned in the current situation.
---@param mountID number|nil Mount journal ID.
---@return boolean usable
function module:IsMountUsable(mountID)
  return mountUsable(mountID)
end

--- Lists collected mounts, optionally restricted to a known service and a name search.
---@param category string Mount action or contextual default.
---@param query string|nil Case-insensitive name fragment.
---@return table mounts Mount IDs mapped to localized names.
function module:GetMounts(category, query)
  local results = {}
  if not self:IsSupported() then return results end
  local service = SERVICE_MOUNTS[category]
  query = (query or ""):lower()
  for _, mountID in ipairs(C_MountJournal.GetMountIDs()) do
    if not service or service[mountID] then
      local name, _, _, _, _, _, _, _, _, hidden, collected = C_MountJournal.GetMountInfoByID(mountID)
      if name and collected and not hidden and name:lower():find(query, 1, true) then
        results[mountID] = name
      end
    end
  end
  return results
end

--- Checks a selected set, treating an empty set as no restriction.
---@param choices table|nil Saved selected values.
---@param value any Current value.
---@return boolean matches
local function matchesSelection(choices, value)
  if not choices or not next(choices) then return true end
  if isSecret(value) or value == nil then return false end
  return choices[value] == true
end

--- Returns the current instance category.
---@return string|nil category
local function currentLocation()
  local _, instanceType, difficulty = GetInstanceInfo()
  if isSecret(instanceType) then return nil end
  if instanceType == "scenario" and not isSecret(difficulty) and difficulty == 208 then return "delve" end
  if instanceType == "party" then return "dungeon" end
  if instanceType == "raid" then return "raid" end
  if instanceType == "arena" then return "arena" end
  if instanceType == "pvp" then return "battleground" end
end

--- Returns the current server-time category.
---@return string|nil category
local function currentTimeOfDay()
  local hour = GetGameTime and GetGameTime()
  if isSecret(hour) or hour == nil then return nil end
  if hour >= 6 and hour < 12 then return "morning" end
  if hour >= 12 and hour < 18 then return "midday" end
  if hour >= 18 and hour < 21 then return "evening" end
  return "night"
end

--- Returns the current weather category when the client exposes it.
---@return string|nil category
local function currentWeather()
  if not (C_Weather and C_Weather.GetCurrentWeather and Enum and Enum.WeatherType) then return nil end
  local info = C_Weather.GetCurrentWeather()
  if isSecret(info) or not info or isSecret(info.type) then return nil end
  local types = Enum.WeatherType
  if info.type == nil or info.type == types.Clear then return "clear" end
  if info.type == types.Rain then return "rain" end
  if info.type == types.Snow then return "snow" end
  if info.type == types.Sandstorm then return "sandstorm" end
end

--- Returns other group members as unit tokens.
---@return table|nil units Nil if a group member's identity is inaccessible.
local function groupUnits()
  local units = {}
  if not IsInGroup() then return units end
  local raid = IsInRaid()
  local count = raid and GetNumGroupMembers() or GetNumSubgroupMembers()
  for index = 1, count do
    local unit = (raid and "raid" or "party") .. index
    local isPlayer = UnitIsUnit(unit, "player")
    if isSecret(isPlayer) then return nil end
    if not isPlayer then units[#units + 1] = unit end
  end
  return units
end

--- Checks whether all group members belong to the player's guild.
---@return boolean matches
local function matchesAllGuildGroup()
  local units = groupUnits()
  if not units or #units == 0 then return false end
  local inGuild = IsInGuild()
  if isSecret(inGuild) or not inGuild or not UnitIsInMyGuild then return false end
  for _, unit in ipairs(units) do
    local exists = UnitExists(unit)
    local member
    if not isSecret(exists) and exists then member = UnitIsInMyGuild(unit) end
    if isSecret(member) or not member then return false end
  end
  return true
end

--- Checks selected equipment sets and reports missing IDs.
---@param choices table|nil Saved set IDs.
---@return boolean matches Whether an equipped set matches.
---@return table|nil missing Selected IDs that no longer exist.
local function matchesEquipment(choices)
  if not choices or not next(choices) then return true end
  if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetInfo) then return false end
  local missing, matches = {}, false
  for id, selected in pairs(choices) do
    if selected then
      local name, _, _, equipped = C_EquipmentSet.GetEquipmentSetInfo(id)
      if not isSecret(name) and not name then
        missing[#missing + 1] = tostring(id)
      elseif not isSecret(equipped) and equipped then
        matches = true
      end
    end
  end
  return matches, missing
end

--- Checks the active outfit and reports missing selected outfit IDs when identifiable.
---@param choices table|nil Saved outfit IDs.
---@return boolean matches Whether the active outfit matches.
---@return table|nil missing Selected IDs that no longer exist.
local function matchesOutfit(choices)
  if not choices or not next(choices) then return true end
  if not C_TransmogOutfitInfo then return false end
  local active = C_TransmogOutfitInfo.GetActiveOutfitID and C_TransmogOutfitInfo.GetActiveOutfitID()
  local activeMatches = matchesSelection(choices, active)
  if not C_TransmogOutfitInfo.GetOutfitsInfo then return activeMatches end
  local outfits = C_TransmogOutfitInfo.GetOutfitsInfo()
  if isSecret(outfits) or type(outfits) ~= "table" then return activeMatches end
  local available = {}
  for _, outfit in ipairs(outfits) do
    if isSecret(outfit) or not outfit or isSecret(outfit.outfitID) or not outfit.outfitID then return activeMatches end
    available[outfit.outfitID] = true
  end
  local missing = {}
  for id, selected in pairs(choices) do
    if selected and not available[id] then missing[#missing + 1] = tostring(id) end
  end
  return activeMatches and not not available[active], missing
end

--- Checks all enabled conditions in one saved situation.
---@param situation table Saved name, mount, and conditions.
---@return boolean matches
---@return table|nil missing Missing equipment or outfit IDs for an otherwise evaluated situation.
function module:MatchesSituation(situation)
  local c = situation.conditions
  if not c then return true end
  if c.flight and next(c.flight) then
    local flyable = isActuallyFlyableArea()
    if isSecret(flyable) or not matchesSelection(c.flight, flyable and "flyable" or "nonflyable") then return false end
  end
  if c.swimming then
    local swimming = IsSwimming()
    if isSecret(swimming) or not swimming then return false end
  end
  if c.location and next(c.location) then
    local location = currentLocation()
    if not matchesSelection(c.location, location) then return false end
  end
  if c.group and (c.group.party or c.group.raid) then
    local group = IsInGroup() and (IsInRaid() and "raid" or "party") or nil
    if not matchesSelection(c.group, group) then return false end
  end
  if c.group and c.group.allGuild and not matchesAllGuildGroup() then return false end
  if c.pvp and next(c.pvp) then
    local flagged = c.pvp.flagged and UnitIsPVP("player")
    local warMode = c.pvp.warmode and C_PvP and C_PvP.IsWarModeActive and C_PvP.IsWarModeActive()
    if isSecret(flagged) then flagged = false end
    if isSecret(warMode) then warMode = false end
    if not (flagged or warMode) then return false end
  end
  if c.weather and next(c.weather) and not matchesSelection(c.weather, currentWeather()) then return false end
  if c.time and next(c.time) and not matchesSelection(c.time, currentTimeOfDay()) then return false end
  if c.specializations and next(c.specializations) then
    local index = GetSpecialization and GetSpecialization()
    local specID = index and GetSpecializationInfo and GetSpecializationInfo(index)
    if not matchesSelection(c.specializations, specID) then return false end
  end
  local equipmentMatches, missingEquipment = matchesEquipment(c.equipment)
  local outfitMatches, missingOutfits = matchesOutfit(c.outfits)
  if not equipmentMatches or not outfitMatches then
    local missing = {}
    if not equipmentMatches and missingEquipment and #missingEquipment > 0 then
      table.sort(missingEquipment)
      missing[#missing + 1] = "equipment set ID(s) " .. table.concat(missingEquipment, ", ")
    end
    if not outfitMatches and missingOutfits and #missingOutfits > 0 then
      table.sort(missingOutfits)
      missing[#missing + 1] = "transmog outfit ID(s) " .. table.concat(missingOutfits, ", ")
    end
    return false, missing
  end
  return true
end

--- Finds the first usable situational or contextual general mount.
---@return number|nil mountID
function module:FindGeneralMount()
  for index, situation in ipairs(settings().situations) do
    if mountUsable(situation.mountID) then
      local matches, missing = self:MatchesSituation(situation)
      if matches then return situation.mountID end
      if missing and #missing > 0 then
        local name = situation.name and situation.name ~= "" and situation.name or ("Situation " .. index)
        prn(RED_FONT_COLOR:WrapTextInColorCode(
          ("Mounts: %s references missing %s. Update the situation."):format(name, table.concat(missing, " and "))))
      end
    end
  end
  local swimming = IsSwimming()
  if isSecret(swimming) then return nil end
  local category
  if swimming then
    category = "swimming"
  else
    local flyable = isActuallyFlyableArea()
    if isSecret(flyable) then return nil end
    category = flyable and "flying" or "ground"
  end
  local mountID = settings().defaults[category]
  if mountUsable(mountID) then return mountID end
end

--- Finds a usable configured service mount or a random usable mount with that service.
---@param category string Service action.
---@return number|nil mountID
local function findServiceMount(category)
  local service = SERVICE_MOUNTS[category]
  local preferred = settings().defaults[category]
  if preferred and service[preferred] and mountUsable(preferred) then return preferred end
  local candidates = {}
  for _, mountID in ipairs(C_MountJournal.GetMountIDs()) do
    if service[mountID] and mountUsable(mountID) then candidates[#candidates + 1] = mountID end
  end
  if #candidates > 0 then return candidates[math.random(#candidates)] end
end

--- Finds a collected mount matching an accessible target player's mount aura.
---@return number|nil mountID
function module:FindTargetMount()
  local exists = UnitExists("target")
  if isSecret(exists) or not exists or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
    and C_MountJournal.GetMountFromSpell) then return nil end
  local isPlayer = UnitIsPlayer("target")
  if isSecret(isPlayer) or not isPlayer then return nil end
  for index = 1, 255 do
    -- Secret aura IDs cannot be inspected; later non-secret auras may still identify the mount.
    if not (C_Secrets and C_Secrets.ShouldUnitAuraIndexBeSecret
      and C_Secrets.ShouldUnitAuraIndexBeSecret("target", index, "HELPFUL")) then
      local aura = C_UnitAuras.GetAuraDataByIndex("target", index, "HELPFUL")
      if isSecret(aura) then return nil end
      if not aura then break end
      local spellID = aura.spellId
      if not isSecret(spellID) and spellID then
        local mountID = C_MountJournal.GetMountFromSpell(spellID)
        if mountUsable(mountID) then return mountID end
      end
    end
  end
end

--- Chooses a usable favorite mount known to have flight capability.
---@return number|nil mountID
local function randomFavoriteFlyingMount()
  local candidates = {}
  for _, mountID in ipairs(C_MountJournal.GetMountIDs()) do
    local _, _, _, _, _, _, favorite = C_MountJournal.GetMountInfoByID(mountID)
    if not isSecret(favorite) and favorite and mountUsable(mountID) then
      local _, _, _, _, mountType = C_MountJournal.GetMountInfoExtraByID(mountID)
      if not isSecret(mountType) and FLYING_MOUNT_TYPES[mountType] then
        candidates[#candidates + 1] = mountID
      end
    end
  end
  if #candidates > 0 then return candidates[math.random(#candidates)] end
end

--- Dismounts or summons the selected mount for a binding.
---@param category string Mount action.
function module:Summon(category)
  if not self:IsEnabled() or not settings().enabled then
    prn("the Mounts module is disabled for this character.")
    return
  end
  if InCombatLockdown() then
    prn("mounts cannot be summoned during combat.")
    return
  end
  if IsMounted() then Dismount(); return end
  if UnitUsingVehicle("player") then VehicleExit(); return end
  if category == "randomFavorite" then
    C_MountJournal.SummonByID(0)
    return
  end
  if category == "overrideFlying" then
    local mountID = settings().defaults.flying
    if mountID then
      if not mountUsable(mountID) then
        prn("the configured flying mount cannot be used here.")
        return
      end
    else
      if not C_MountJournal.GetMountInfoExtraByID then
        prn("this client cannot identify flying favorite mounts.")
        return
      end
      mountID = randomFavoriteFlyingMount()
      if not mountID then
        prn("no usable favorite flying mount is available.")
        return
      end
    end
    C_MountJournal.SummonByID(mountID)
    return
  end
  if SERVICE_MOUNTS[category] then
    local mountID = findServiceMount(category)
    if not mountID then
      prn("no usable " .. category .. " mount is available.")
      return
    end
    C_MountJournal.SummonByID(mountID)
    return
  end
  local mountID
  if category == "target" then
    mountID = self:FindTargetMount()
  end
  mountID = mountID or self:FindGeneralMount() or 0
  C_MountJournal.SummonByID(mountID)
end

local searchStates = setmetatable({}, { __mode = "k" })
local defaultSearchStates = {}

--- Returns a temporary search state, separate from the character's saved choices.
---@param owner table|string Situation or default-action key.
---@param kind string Search kind.
---@return table state
local function searchState(owner, kind)
  local states = type(owner) == "table" and searchStates or defaultSearchStates
  states[owner] = states[owner] or {}
  states[owner][kind] = states[owner][kind] or { query = "" }
  return states[owner][kind]
end

--- Registers an AceGUI edit box that preserves focus when options refresh while typing.
function module:RegisterSearchControl()
  local gui = LibStub("AceGUI-3.0")
  local controlType = "SlackHacksMountSearch"
  if gui:GetWidgetVersion(controlType) then return end
  --- Creates a search edit box that restores focus after AceConfig rebuilds the panel.
  ---@return table widget
  gui:RegisterWidgetType(controlType, function()
    local widget = gui:Create("EditBox")
    local acquire, setCallback = widget.OnAcquire, widget.SetCallback
    widget.type = controlType
    --- Initializes the edit box without an Enter button.
    function widget:OnAcquire()
      acquire(self)
      self:DisableButton(true)
    end
    --- Tracks the replacement control for this particular search field.
    ---@param state table Temporary search state.
    function widget:SetCustomData(state)
      state.control = self
    end
    --- Refreshes the search when its text changes while preserving the insertion point.
    ---@param event string AceGUI callback name.
    ---@param callback function Callback installed by AceConfig.
    function widget:SetCallback(event, callback)
      setCallback(self, event, callback)
      if event == "OnEnterPressed" then
        --- Commits the current text through AceConfig.
        ---@param control table Edit box widget.
        ---@param _ string Callback event.
        ---@param value string Current text.
        setCallback(self, "OnTextChanged", function(control, _, value)
          if not control.editbox:HasFocus() then return end
          local option = control:GetUserData("option")
          local state = option and option.arg
          if not state then return end
          local cursor = control.editbox:GetCursorPosition()
          local root = control:GetUserData("rootframe")
          state.control = nil
          control:Fire("OnEnterPressed", value)
          local replacement = state.control
          if replacement and replacement:GetUserData("rootframe") == root then
            replacement:SetFocus()
            replacement.editbox:SetCursorPosition(cursor)
          end
        end)
      end
    end
    return widget
  end, 1)
end

--- Builds a searchable text field backed by temporary UI state.
---@param state table Search state.
---@param name string Field label.
---@param order number Display order.
---@return table option AceConfig option.
local function searchOption(state, name, order)
  return {
    type = "input", name = name, order = order, width = "full",
    dialogControl = "SlackHacksMountSearch", arg = state,
    --- Reads the current search.
    ---@return string query
    get = function() return state.query end,
    --- Updates the search without changing saved settings.
    ---@param _ table Option path.
    ---@param value string Search text.
    set = function(_, value) state.query = value end,
  }
end

--- Returns a display name for a selected mount.
---@param mountID number|nil Mount journal ID.
---@return string name
local function selectedMountName(mountID)
  if not mountID then return "None" end
  local name = C_MountJournal and C_MountJournal.GetMountInfoByID
    and C_MountJournal.GetMountInfoByID(mountID)
  return name or ("Unavailable mount (" .. tostring(mountID) .. ")")
end

--- Adds a search field and matching collected-mount selector.
---@param args table AceConfig options to populate.
---@param prefix string Unique option key prefix.
---@param label string Mount purpose.
---@param category string General or service category.
---@param state table Temporary search state.
---@param selection table Table holding the selected mount.
---@param field string Key in selection.
---@param order number First display order.
local function addMountSearch(args, prefix, label, category, state, selection, field, order)
  args[prefix .. "Current"] = {
    type = "description", order = order, width = "full",
    --- Shows the saved selection independently of the current search.
    ---@return string description
    name = function() return label .. ": " .. selectedMountName(selection[field]) end,
  }
  args[prefix .. "Search"] = searchOption(state, "Search " .. label, order + 0.1)
  args[prefix .. "Results"] = {
    type = "select", name = "Matching Mounts", order = order + 0.2, width = "double",
    --- Lists collected matching mounts without changing the mount journal's filters.
    ---@return table mounts Mount IDs and names.
    values = function() return module:GetMounts(category, state.query) end,
    --- Reads the saved mount.
    ---@return number|nil mountID
    get = function() return selection[field] end,
    --- Saves the chosen mount for this character.
    ---@param _ table Option path.
    ---@param mountID number Selected mount.
    set = function(_, mountID) selection[field] = mountID end,
    --- Waits for a search before showing potentially hundreds of mounts.
    ---@return boolean hidden
    hidden = function() return state.query:match("^%s*$") ~= nil end,
  }
  args[prefix .. "Clear"] = {
    type = "execute", name = "Clear", order = order + 0.3, width = "half",
    --- Disables clearing when no mount is saved.
    ---@return boolean disabled
    disabled = function() return selection[field] == nil end,
    --- Removes the saved selection.
    func = function() selection[field] = nil end,
  }
end

--- Returns available class specializations.
---@return table values Specialization IDs and localized names.
local function specializationValues()
  local values = {}
  if not (GetNumSpecializations and GetSpecializationInfo) then return values end
  for index = 1, GetNumSpecializations() do
    local id, name = GetSpecializationInfo(index)
    if id and name then values[id] = name end
  end
  return values
end

--- Returns the character's saved equipment sets.
---@return table values Equipment set IDs and names.
local function equipmentValues()
  local values = {}
  if not (C_EquipmentSet and C_EquipmentSet.GetEquipmentSetIDs and C_EquipmentSet.GetEquipmentSetInfo) then
    return values
  end
  for _, id in ipairs(C_EquipmentSet.GetEquipmentSetIDs()) do
    local name = C_EquipmentSet.GetEquipmentSetInfo(id)
    if name then values[id] = name end
  end
  return values
end

--- Returns saved transmog outfits on clients that support them.
---@return table values Outfit IDs and names.
local function outfitValues()
  local values = {}
  if not (C_TransmogOutfitInfo and C_TransmogOutfitInfo.GetOutfitsInfo) then return values end
  for _, outfit in ipairs(C_TransmogOutfitInfo.GetOutfitsInfo() or {}) do
    if outfit.outfitID and outfit.name then values[outfit.outfitID] = outfit.name end
  end
  return values
end

--- Builds a checkbox list whose selected values are ORed within the condition.
---@param conditions table Saved condition values.
---@param key string Condition key.
---@param name string Label.
---@param order number Display order.
---@param values table|function Available values.
---@return table option AceConfig multiselect.
local function conditionOptions(conditions, key, name, order, values)
  return {
    type = "multiselect", name = name, order = order, width = "full", values = values,
    --- Reads one selected value.
    ---@param _ table Option path.
    ---@param value any Value key.
    ---@return boolean selected
    get = function(_, value) return not not (conditions[key] and conditions[key][value]) end,
    --- Adds or removes one selected value.
    ---@param _ table Option path.
    ---@param value any Value key.
    ---@param selected boolean Selected state.
    set = function(_, value, selected)
      conditions[key] = conditions[key] or {}
      conditions[key][value] = selected and true or nil
    end,
  }
end

--- Builds the editable controls for a situation draft.
---@param situation table Situation draft.
---@return table group AceConfig group.
local function situationOptions(situation)
  local c = situation.conditions
  local args = {
    name = {
      type = "input", name = "Name", order = 1, width = "double",
      dialogControl = "SlackHacksMountSearch", arg = searchState(situation, "name"),
      --- Reads the group name.
      ---@return string name
      get = function() return situation.name end,
      --- Saves the group name.
      ---@param _ table Option path.
      ---@param value string Group name.
      set = function(_, value) situation.name = value end,
    },
    flight = conditionOptions(c, "flight", "Flight Area", 10, SITUATION_VALUES.flight),
    swimming = {
      type = "toggle", name = "Swimming", order = 11, width = "full",
      --- Reads the swimming condition.
      ---@return boolean enabled
      get = function() return not not c.swimming end,
      --- Enables or removes the swimming condition.
      ---@param _ table Option path.
      ---@param value boolean Enabled state.
      set = function(_, value) c.swimming = value and true or nil end,
    },
    location = conditionOptions(c, "location", "Location", 12, SITUATION_VALUES.location),
    group = {
      type = "multiselect", name = "In Group", order = 14, width = "full",
      values = { "In Party", "In Raid Group", "All Guild Group" },
      desc = "All Guild Group requires every group member to belong to your guild, in a party or raid.",
      --- Reads one group requirement.
      ---@param _ table Option path.
      ---@param value number Checkbox index.
      ---@return boolean selected
      get = function(_, value) return not not (c.group and c.group[GROUP_CONDITIONS[value]]) end,
      --- Sets one group requirement.
      ---@param _ table Option path.
      ---@param value number Checkbox index.
      ---@param selected boolean Selected state.
      set = function(_, value, selected)
        c.group = c.group or {}
        c.group[GROUP_CONDITIONS[value]] = selected and true or nil
      end,
    },
    pvp = conditionOptions(c, "pvp", "PvP Flagged", 19, SITUATION_VALUES.pvp),
    time = conditionOptions(c, "time", "Time of Day", 21, SITUATION_VALUES.time),
    specializations = conditionOptions(c, "specializations", "Specializations", 22, specializationValues),
    equipment = conditionOptions(c, "equipment", "Equipment Sets", 23, equipmentValues),
    outfits = conditionOptions(c, "outfits", "Transmog Outfit (Before Mounting)", 24, outfitValues),
  }
  args.time.desc = "Server time: morning 06:00-11:59, midday 12:00-17:59, evening 18:00-20:59, night 21:00-05:59."
  args.flight.desc = "Selected flight values are alternatives; separate conditions must all match."
  if C_Weather and C_Weather.GetCurrentWeather and Enum and Enum.WeatherType then
    args.weather = conditionOptions(c, "weather", "Weather", 20, SITUATION_VALUES.weather)
  end
  addMountSearch(args, "mount", "Mount", "general", searchState(situation, "mount"), situation, "mountID", 5)
  return { type = "group", name = "Situational Mount", args = args }
end

--- Summarizes the enabled conditions, preserving OR choices and the all-guild requirement.
---@param situation table Saved situation.
---@return string summary Human-readable condition summary.
local function situationSummary(situation)
  local c = situation.conditions or {}
  local parts = {}
  --- Adds the selected alternatives of a condition.
  ---@param key string Condition key.
  ---@param name string Condition label.
  ---@param values table Names for the saved choices.
  local function addChoices(key, name, values)
    local choices = {}
    for value, selected in pairs(c[key] or {}) do
      if selected then choices[#choices + 1] = values[value] or ("Unavailable (" .. tostring(value) .. ")") end
    end
    if #choices > 0 then
      table.sort(choices)
      parts[#parts + 1] = name .. ": " .. table.concat(choices, " or ")
    end
  end
  addChoices("flight", "Flight Area", SITUATION_VALUES.flight)
  if c.swimming then parts[#parts + 1] = "Swimming" end
  addChoices("location", "Location", SITUATION_VALUES.location)
  local group = c.group or {}
  local groupChoices = {}
  if group.party then groupChoices[#groupChoices + 1] = "In Party" end
  if group.raid then groupChoices[#groupChoices + 1] = "In Raid Group" end
  if #groupChoices > 0 then parts[#parts + 1] = table.concat(groupChoices, " or ") end
  if group.allGuild then parts[#parts + 1] = "All Guild Group" end
  addChoices("pvp", "PvP Flagged", SITUATION_VALUES.pvp)
  addChoices("weather", "Weather", SITUATION_VALUES.weather)
  addChoices("time", "Time of Day", SITUATION_VALUES.time)
  addChoices("specializations", "Specializations", specializationValues())
  addChoices("equipment", "Equipment Sets", equipmentValues())
  addChoices("outfits", "Transmog Outfit", outfitValues())
  return #parts > 0 and table.concat(parts, "\n") or "No conditions (always matches)"
end

local selectedSituation
local editor
local situationListScroll = {}
local EDITOR_APP = "SlackHacksMountSituation"

--- Finds a situation by identity, even after its priority changes.
---@param situation table|nil Situation to find.
---@return number|nil index Current position.
local function situationIndex(situation)
  for index, entry in ipairs(settings().situations) do
    if entry == situation then return index end
  end
end

--- Refreshes the main options page after a list or editor change.
local function refreshSituations()
  LibStub("AceConfigRegistry-3.0"):NotifyChange("SlackHacks")
end

--- Closes the editor without committing its draft.
local function closeSituationEditor()
  LibStub("AceConfigDialog-3.0"):Close(EDITOR_APP)
end

--- Commits the editor draft without changing the group's current priority.
local function saveSituationEditor()
  local current = editor
  if current.saved then return end
  local list = settings().situations
  local index = current.original and situationIndex(current.original)
  if current.original and not index then
    prn("the situation no longer exists; changes were not saved.")
    return
  end
  index = index or (#list + 1)
  list[index] = current.draft
  current.saved = true
  selectedSituation = current.draft
  closeSituationEditor()
  refreshSituations()
end

--- Adds editor-only controls to AceGUI's reusable frame and restores it on release.
---@param window table AceConfigDialog frame widget.
local function configureSituationWindow(window)
  local frame = window.frame
  if not frame.slackHacksSituationClose then
    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -5, -5)
    close:SetScript("OnClick", closeSituationEditor)
    frame.slackHacksSituationClose = close

    local save = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    save:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -137, 17)
    save:SetSize(100, 20)
    save:SetText(SAVE)
    save:SetScript("OnClick", saveSituationEditor)
    frame.slackHacksSituationSave = save
  end
  frame.slackHacksSituationClose:Show()
  frame.slackHacksSituationSave:Show()
  local status = window.statustext:GetParent()
  -- Leave room for Save next to AceGUI's existing footer Close button.
  status:ClearAllPoints()
  status:SetPoint("BOTTOMLEFT", 15, 15)
  status:SetPoint("BOTTOMRIGHT", -242, 15)
  --- Restores the pooled AceGUI frame for other configuration windows.
  window:SetCallback("OnRelease", function()
    frame.slackHacksSituationClose:Hide()
    frame.slackHacksSituationSave:Hide()
    status:ClearAllPoints()
    status:SetPoint("BOTTOMLEFT", 15, 15)
    status:SetPoint("BOTTOMRIGHT", -132, 15)
  end)
end

--- Opens a new or existing situation in a separate draft editor.
---@param situation table|nil Existing situation, or nil for a new one.
function module:OpenSituationEditor(situation)
  local dialog = LibStub("AceConfigDialog-3.0")
  local open = dialog.OpenFrames[EDITOR_APP]
  if open and open:IsShown() then
    open:Show()
    return
  end
  editor = { original = situation, draft = situation and CopyTable(situation) or { name = "", conditions = {} } }
  dialog:SetDefaultSize(EDITOR_APP, 600, 700)
  dialog:Open(EDITOR_APP)
  configureSituationWindow(dialog.OpenFrames[EDITOR_APP])
end

--- Builds the separate editor, whose changes are committed only by Save.
---@return table options AceConfig editor options.
function module:GetSituationEditorOptions()
  local current = editor
  local options = situationOptions(current.draft)
  options.name = current.original and "Edit Situation" or "New Situation"
  return options
end

--- Registers the AceGUI list and the separate situation editor.
function module:RegisterSituationControls()
  local gui = LibStub("AceGUI-3.0")
  local controlType = "SlackHacksSituationList"
  if not gui:GetWidgetVersion(controlType) then
    --- Creates a scrollable priority list with its action buttons.
    ---@return table widget AceGUI select control.
    gui:RegisterWidgetType(controlType, function()
      local widget = gui:Create("SimpleGroup")
      local acquire = widget.OnAcquire
      widget.type = controlType
      --- Initializes the fixed-height list container.
      function widget:OnAcquire()
        acquire(self)
        self:SetAutoAdjustHeight(false)
        self:SetHeight(170)
      end
      --- Accepts the select label; list entries provide their own labels.
      ---@param _ string Label.
      function widget:SetLabel(_) end
      --- Stores the ordered select entries.
      ---@param values table Situation names indexed by priority.
      function widget:SetList(values) self.values = values end
      --- Stores the selected priority.
      ---@param value number|nil Selected index.
      function widget:SetValue(value) self.value = value end
      --- Populates the list and buttons after AceConfig supplies the disabled state.
      ---@param disabled boolean Whether the module is disabled.
      function widget:SetDisabled(disabled)
        self:ReleaseChildren()
        self:SetLayout("Flow")
        local list = gui:Create("ScrollFrame")
        list:SetLayout("List")
        list:SetStatusTable(situationListScroll)
        list:SetRelativeWidth(0.68)
        list:SetHeight(165)
        self:AddChild(list)
        for index, name in ipairs(self.values) do
          local situation = settings().situations[index]
          local conditions = situation.conditions or {}
          local _, missingEquipment = matchesEquipment(conditions.equipment)
          local _, missingOutfits = matchesOutfit(conditions.outfits)
          local broken = (missingEquipment and #missingEquipment > 0) or (missingOutfits and #missingOutfits > 0)
          local box = gui:Create("InlineGroup")
          box:SetFullWidth(true)
          box:SetLayout("List")
          -- InlineGroup keeps its backdrop on the parent of its content frame.
          local backdrop = box.content:GetParent()
          if broken then
            backdrop:SetBackdropColor(0.35, 0.06, 0.06, index == self.value and 0.8 or 0.6)
            backdrop:SetBackdropBorderColor(index == self.value and 1 or 0.6, 0.12, 0.12)
          elseif index == self.value then
            backdrop:SetBackdropColor(0.35, 0.27, 0.08, 0.8)
            backdrop:SetBackdropBorderColor(0.85, 0.65, 0.15)
          end
          --- Selects this priority in the main options page.
          local function selectRow() self:Fire("OnValueChanged", index) end
          local title = gui:Create("InteractiveLabel")
          title:SetFullWidth(true)
          title:SetFontObject(GameFontNormal)
          title:SetText(name)
          title:SetDisabled(disabled)
          if broken then title:SetColor(1, 0.2, 0.2) else title:SetColor(1, 0.82, 0) end
          title:SetCallback("OnClick", selectRow)
          local mount = gui:Create("InteractiveLabel")
          mount:SetFullWidth(true)
          mount:SetText(selectedMountName(situation.mountID))
          mount:SetDisabled(disabled)
          mount:SetColor(0.53, 0.81, 0.98)
          mount:SetCallback("OnClick", selectRow)
          local summary = gui:Create("InteractiveLabel")
          summary:SetFullWidth(true)
          summary:SetText(situationSummary(situation))
          summary:SetDisabled(disabled)
          summary:SetCallback("OnClick", selectRow)
          box.frame:EnableMouse(not disabled)
          box.frame:SetScript("OnMouseDown", selectRow)
          --- Restores the pooled AceGUI container before another user acquires it.
          box:SetCallback("OnRelease", function()
            backdrop:SetBackdropColor(0.1, 0.1, 0.1, 0.5)
            backdrop:SetBackdropBorderColor(0.4, 0.4, 0.4)
            box.frame:SetScript("OnMouseDown", nil)
            box.frame:EnableMouse(false)
          end)
          box:AddChild(title)
          box:AddChild(mount)
          box:AddChild(summary)
          list:AddChild(box)
        end
        local actions = gui:Create("SimpleGroup")
        actions:SetRelativeWidth(0.3)
        actions:SetLayout("List")
        local buttons = {
          --- Opens a blank draft.
          { "New", disabled, function() module:OpenSituationEditor() end },
          --- Opens the selected group as a draft.
          { "Edit", disabled or not self.value, function() module:OpenSituationEditor(selectedSituation) end },
          --- Raises the selected group's priority.
          { "Up", disabled or not self.value or self.value == 1, function() module:MoveSituation(-1) end },
          --- Lowers the selected group's priority.
          { "Down", disabled or not self.value or self.value == #self.values, function() module:MoveSituation(1) end },
          --- Confirms deletion of the selected group.
          { "Delete", disabled or not self.value, function() module:ConfirmDeleteSituation() end },
        }
        for _, entry in ipairs(buttons) do
          local button = gui:Create("Button")
          button:SetFullWidth(true)
          button:SetText(entry[1])
          button:SetDisabled(entry[2])
          button:SetCallback("OnClick", entry[3])
          actions:AddChild(button)
        end
        self:AddChild(actions)
      end
      return widget
    end, 1)
  end
  --- Supplies the active draft to AceConfig.
  ---@return table options Editor options.
  LibStub("AceConfigRegistry-3.0"):RegisterOptionsTable(EDITOR_APP, function()
    return module:GetSituationEditorOptions()
  end)
end

--- Moves the selected situation one position without changing its contents.
---@param direction number Either -1 or 1.
function module:MoveSituation(direction)
  local list = settings().situations
  local index = situationIndex(selectedSituation)
  local destination = index and index + direction
  if not destination or destination < 1 or destination > #list then return end
  list[index], list[destination] = list[destination], list[index]
  refreshSituations()
end

--- Requests confirmation before deleting the selected situation.
function module:ConfirmDeleteSituation()
  if not situationIndex(selectedSituation) then return end
  local id = "SLACKHACKS_DELETE_MOUNT_SITUATION"
  StaticPopupDialogs[id] = {
    text = "Delete this situational mount group?",
    button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true,
    --- Deletes the originally selected group if it still exists.
    ---@param _ table Popup frame.
    ---@param situation table Situation selected when confirmation opened.
    OnAccept = function(_, situation)
      local index = situationIndex(situation)
      if not index then return end
      table.remove(settings().situations, index)
      if selectedSituation == situation then selectedSituation = nil end
      refreshSituations()
    end,
  }
  if not StaticPopup_Show(id, nil, nil, selectedSituation) then
    prn("could not open the confirmation to delete the situation.")
  end
end

--- Builds the Mounts options page using the addon's shared game-binding controls.
---@param bindingOption function Shared keybinding option builder.
---@return table group AceConfig Mounts page.
function module:GetOptions(bindingOption)
  local s = settings()
  local bindings, defaults, situations = {}, {}, {}
  --- Disables module-only binding controls while this character's module is off.
  ---@return boolean unavailable
  local function unavailable() return not s.enabled end
  for index, action in ipairs(MOUNT_ACTIONS) do
    for slot = 1, 2 do
      bindings[action.key .. slot] = bindingOption(action.binding, action.name, slot, index + slot / 10,
        not action.static and unavailable or nil)
    end
  end
  for index, choice in ipairs(DEFAULT_MOUNTS) do
    addMountSearch(defaults, choice.key, choice.name, choice.key,
      searchState(choice.key, "mount"), s.defaults, choice.key, index * 10)
  end
  situations.description = {
    type = "description", order = 0, width = "full",
    name = "The below created situations override the General Mount binding if ALL conditions are met. The list is processed top-to-bottom until a matching condition is met. If none is met, the default General Mount is summoned.",
  }
  situations.list = {
    type = "select", name = "Situations", order = 1, width = "full",
    dialogControl = "SlackHacksSituationList",
    --- Lists groups in priority order, including unnamed groups.
    ---@return table values Situation names.
    values = function()
      local values = {}
      for index, situation in ipairs(s.situations) do
        values[index] = situation.name and situation.name ~= "" and situation.name or ("Situation " .. index)
      end
      return values
    end,
    --- Returns the selected group's current position.
    ---@return number|nil index Selected priority.
    get = function() return situationIndex(selectedSituation) end,
    --- Selects a group without changing its priority.
    ---@param _ table Option path.
    ---@param index number Selected priority.
    set = function(_, index) selectedSituation = s.situations[index] end,
  }
  return {
    type = "group", name = "Mounts", order = 9.75,
    args = {
      enabled = {
        type = "toggle", name = "Enable Mounts Module", order = 1, width = "full",
        --- Reads this character's module setting.
        ---@return boolean enabled
        get = function() return s.enabled end,
        --- Applies this character's module setting.
        ---@param _ table Option path.
        ---@param value boolean Enabled state.
        set = function(_, value) module:SetEnabled(value) end,
      },
      keybindings = { type = "group", name = "Keybindings", inline = true, order = 2, args = bindings },
      defaults = { type = "group", name = "Default Mounts", inline = true, order = 3,
        disabled = unavailable, args = defaults },
      situations = { type = "group", name = "Situational Mounting", inline = true, order = 4,
        disabled = unavailable, args = situations },
    },
  }
end
