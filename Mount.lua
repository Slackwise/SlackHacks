setfenv(1, _G.SlackHacks)

function handleDragonriding()
  -- log("Aura handling dragonriding...")
  if isSlackwise() then
    if isDragonriding() then
      -- log("BINDING dragonriding")
      bindDragonriding()
    else
      -- log("UNBINDING dragonriding")
      unbindDragonriding()
    end
  end
end

isDragonridingBound = false

function bindDragonriding()
  if not InCombatLockdown() and not isDragonridingBound then
    SetOverrideBindingSpell(Self.frame, true, "BUTTON3",       "Skyward Ascent")   -- Fly up
    SetOverrideBindingSpell(Self.frame, true, "SHIFT-BUTTON3", "Surge Forward")    -- Fly forward
    SetOverrideBindingSpell(Self.frame, true, "CTRL-BUTTON3",  "Whirling Surge")   -- Fly forward x3
    SetOverrideBindingSpell(Self.frame, true, "BUTTON5",       "Aerial Halt")      -- Brake
    SetOverrideBindingSpell(Self.frame, true, "SHIFT-X",       "Second Wind")      -- Regen Vigor
    SetOverrideBindingSpell(Self.frame, true, "CTRL-X",        "Bronze Timelock")  -- Rewind Time
    if getClassName() == "DRUID" then
      SetOverrideBindingMacro(Self.frame, true, "X",             "X")      -- Moonkin or Brake
    else
      SetOverrideBindingSpell(Self.frame, true, "X",             "Aerial Halt")      -- Brake
    end
    isDragonridingBound = true
    -- log("Dragonriding keys BOUND")
  end 
end

function unbindDragonriding()
  if not InCombatLockdown() and isDragonridingBound then
    ClearOverrideBindings(Self.frame)
    isDragonridingBound = false
    -- log("Dragonriding keys CLEARED")
  end
end

SKYRIDING_SPELLID = 404464
STEADYFLIGHT_SPELLID = 404468
function isDragonriding()
  -- log("Checking if dragonriding...")
  -- Do not inspect mount auras while dismounted. Flight form is treated as mounted by this feature,
  -- even on clients where IsMounted() does not report it consistently.
  local isMounted = IsMounted() or GetShapeshiftForm() == 3
  if not isMounted then return false end

  local dragonridingSpellIds = C_MountJournal.GetCollectedDragonridingMounts()
  if not C_UnitAuras.GetPlayerAuraBySpellID(STEADYFLIGHT_SPELLID) and isActuallyFlyableArea() then
    if GetShapeshiftForm() == 3 then
      return true
    else
      for _, mountId in ipairs(dragonridingSpellIds) do
        local spellId = select(2, C_MountJournal.GetMountInfoByID(mountId))
        if C_UnitAuras.GetPlayerAuraBySpellID(spellId) then
          return true
        end
      end
    end
  end
  return false
end

MOUNTS_BY_USAGE = { }
MOUNTS_BY_SERVICE = { }

local staticConditionKeys = {
  flight = true, swimming = true, location = true, group = true, pvp = true,
  weather = true, time = true, specializations = true, equipment = true, outfits = true,
}
local resolvedMountNames = {}

--- Return whether a game API value is inaccessible to addon code.
---@param value any Value to inspect.
---@return boolean secret
local function isSecret(value)
  return _G.issecretvalue and _G.issecretvalue(value) or false
end

--- Resolve a mount journal ID or name to a currently usable mount.
---@param mount number|string Mount journal ID or exact mount name.
---@param lookup table Per-summon journal lookup state.
---@return number|nil mountID
local function resolveStaticMount(mount, lookup)
  assert((type(mount) == "number" and mount > 0) or (type(mount) == "string" and mount ~= ""),
    "Static mount must be a positive mount ID or non-empty mount name")
  local id = type(mount) == "number" and mount or MOUNT_IDS and MOUNT_IDS[mount]
  if id ~= nil then
    assert(type(id) == "number" and id > 0, "Static mount name maps to an invalid mount ID: " .. tostring(mount))
    if Self.Mounts:IsMountUsable(id) then return id end
    if type(mount) == "number" then return nil end
    local journalName = C_MountJournal.GetMountInfoByID(id)
    if isSecret(journalName) or journalName ~= nil then return nil end
  end

  id = resolvedMountNames[mount]
  if id and Self.Mounts:IsMountUsable(id) then return id end
  if not lookup.names then
    assert(C_MountJournal and C_MountJournal.GetMountIDs and C_MountJournal.GetMountInfoByID,
      "Mount journal lookup is unavailable")
    local ids = C_MountJournal.GetMountIDs()
    assert(not isSecret(ids) and type(ids) == "table", "Mount journal IDs are unavailable")
    lookup.names = {}
    for _, journalID in ipairs(ids) do
      if not isSecret(journalID) and type(journalID) == "number" then
        local name = C_MountJournal.GetMountInfoByID(journalID)
        if not isSecret(name) and type(name) == "string" then
          local candidates = lookup.names[name]
          if not candidates then
            candidates = {}
            lookup.names[name] = candidates
          end
          candidates[#candidates + 1] = journalID
        end
      end
    end
  end

  local candidates = lookup.names[mount]
  if not candidates then
    prn("static mount '" .. mount .. "' was not found in the mount journal.")
    return nil
  end
  for _, candidate in ipairs(candidates) do
    if Self.Mounts:IsMountUsable(candidate) then
      resolvedMountNames[mount] = candidate
      return candidate
    end
  end
end

--- Match the active transmog outfit by its saved name.
---@param name string Outfit name.
---@return boolean matches
local function matchesOutfitName(name)
  if not (C_TransmogOutfitInfo and C_TransmogOutfitInfo.GetActiveOutfitID
      and C_TransmogOutfitInfo.GetOutfitsInfo) then return false end
  local active = C_TransmogOutfitInfo.GetActiveOutfitID()
  local outfits = C_TransmogOutfitInfo.GetOutfitsInfo()
  if isSecret(active) or active == nil or isSecret(outfits) or type(outfits) ~= "table" then return false end
  for _, outfit in ipairs(outfits) do
    if not isSecret(outfit) and outfit and not isSecret(outfit.outfitID)
        and not isSecret(outfit.name) and outfit.outfitID == active and outfit.name == name then
      return true
    end
  end
  return false
end

--- Match static-only conditions and reuse the Mounts module's situation matcher.
---@param conditions table Rule conditions.
---@return boolean matches
local function matchesStaticConditions(conditions)
  local shared = {}
  for key, value in pairs(conditions) do
    if staticConditionKeys[key] then
      assert(type(value) == (key == "swimming" and "boolean" or "table"),
        "Invalid static mount condition type: " .. key)
      shared[key] = value
    elseif key == "FLYABLE" then
      assert(type(value) == "boolean", "Mount rule FLYABLE must be a boolean")
      assert(conditions.flight == nil, "Mount rule cannot combine FLYABLE and flight")
      shared.flight = { [value and "flyable" or "nonflyable"] = true }
    elseif key == "TRANSMOG" then
      assert(type(value) == "string" and value ~= "", "Mount rule TRANSMOG must be an outfit name")
    elseif key == "SPEC" then
      assert(type(value) == "string" and value ~= "", "Mount rule SPEC must be a specialization name")
    elseif key == "IN_GROUP" then
      assert(value == "any" or value == "party" or value == "raid" or value == "none",
        "Mount rule IN_GROUP must be any, party, raid, or none")
    elseif key == "MODIFIER" or key == "SUBMERGED" then
      assert(type(value) == "boolean", "Mount rule " .. key .. " must be a boolean")
    else
      error("Unknown static mount condition: " .. tostring(key))
    end
  end
  if conditions.TRANSMOG and not matchesOutfitName(conditions.TRANSMOG) then return false end
  if conditions.SPEC then
    if not (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization
        and C_SpecializationInfo.GetSpecializationInfo) then return false end
    local spec = getSpecName()
    if isSecret(spec) or spec ~= conditions.SPEC then return false end
  end
  local group = conditions.IN_GROUP
  if group then
    local grouped = IsInGroup()
    if isSecret(grouped) then return false end
    if group == "any" and not grouped or group == "none" and grouped then return false end
    if group == "party" or group == "raid" then
      if not grouped then return false end
      local raid = IsInRaid()
      if isSecret(raid) or (group == "raid") ~= not not raid then return false end
    end
  end
  if conditions.MODIFIER ~= nil then
    local modifier = IsModifierKeyDown()
    if isSecret(modifier) or not not modifier ~= conditions.MODIFIER then return false end
  end
  if conditions.SUBMERGED ~= nil then
    local submerged = IsSubmerged()
    if isSecret(submerged) or not not submerged ~= conditions.SUBMERGED then return false end
  end
  local matches, missing = Self.Mounts:MatchesSituation({ conditions = shared })
  if missing and #missing > 0 then
    prn("static mount rule references missing " .. table.concat(missing, ", ") .. ".")
  end
  return matches
end

--- Select the first matching usable rule, or a usable default, from one preset set.
---@param presets table|nil Static mount preset set.
---@param lookup table Per-summon journal lookup state.
---@return number|nil mountID
local function selectStaticMount(presets, lookup)
  if not presets then return nil end
  assert(type(presets) == "table", "Static mount preset set must be a table")
  for key in pairs(presets) do
    assert(key == "DEFAULT" or key == "RULES", "Unknown static mount preset field: " .. tostring(key))
  end
  assert(presets.RULES == nil or type(presets.RULES) == "table", "Static mount RULES must be a table")
  local rules, count, maxIndex = presets.RULES or {}, 0, 0
  for index in pairs(rules) do
    assert(type(index) == "number" and index > 0 and index % 1 == 0,
      "Static mount RULES must be an ordered array")
    count = count + 1
    maxIndex = math.max(maxIndex, index)
  end
  assert(count == maxIndex, "Static mount RULES cannot contain gaps")
  for _, rule in ipairs(rules) do
    assert(type(rule) == "table" and type(rule[1]) == "table", "Static mount rule needs a conditions table")
    assert((type(rule[2]) == "number" and rule[2] > 0) or (type(rule[2]) == "string" and rule[2] ~= ""),
      "Static mount rule needs a positive mount ID or non-empty mount name")
    for key in pairs(rule) do
      assert(key == 1 or key == 2, "Static mount rule must contain only conditions and mount ID")
    end
    if matchesStaticConditions(rule[1]) then
      local mountID = resolveStaticMount(rule[2], lookup)
      if mountID then return mountID end
    end
  end
  if presets.DEFAULT ~= nil then
    return resolveStaticMount(presets.DEFAULT, lookup)
  end
end

function mountByName(mountName)
  C_MountJournal.SummonByID(MOUNT_IDS[mountName])
end

function isAlternativeMountRequested()
  -- return IsControlKeyDown()
  return IsModifierKeyDown() -- This will ignore any modifiers used to trigger off a keybinding!
end

--- Use the enabled Mounts module or summon a static general or service mount.
---@param category string General or service mount action.
function summonMount(category)
  if Self.Mounts:IsEnabled() and db.char.mounts.enabled then
    Self.Mounts:Summon(category)
    return
  end
  assert(category == "general" or category == "repair" or category == "transmog"
      or category == "mail" or category == "auction", "Unknown static mount action: " .. tostring(category))
  if not Self.Mounts:IsSupported() then
    prn("the mount journal is not supported on this client.")
    return
  end
  if category ~= "general" and InCombatLockdown() then
    prn("mounts cannot be summoned during combat.")
    return
  end
  if IsMounted() then
    Dismount()
    return
  end

  if UnitUsingVehicle("player") then
    VehicleExit()
    return
  end

  local lookup = {}
  local mountID
  if category == "general" then
    local class = getClassName()
    local classPresets = class and MOUNTS_BY_USAGE[class]
    mountID = selectStaticMount(classPresets, lookup) or selectStaticMount(MOUNTS_BY_USAGE.DEFAULT, lookup) or 0
  else
    assert(type(MOUNTS_BY_SERVICE) == "table", "Static service mounts must be a table")
    local configured = MOUNTS_BY_SERVICE[category]
    if configured ~= nil then mountID = resolveStaticMount(configured, lookup) end
    if not mountID then
      prn("no usable static " .. category .. " mount is configured.")
      return
    end
  end
  C_MountJournal.SummonByID(mountID)
end