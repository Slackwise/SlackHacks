setfenv(1, _G.SlackHacks)

local module = Self.Nameplates

local active, pool, visible = {}, {}, {}
local warnedMissingBorder = false
local warnedUnsupportedHighlights = false
local highlighting = false

--- Return whether a client value is unavailable to addon code.
---@param value any Client value.
---@return boolean secret
local function isSecret(value)
  return _G.issecretvalue and _G.issecretvalue(value) or false
end

--- Check the client APIs shared by nameplate features.
---@return boolean supported
local function isSupported()
  return not not (C_NamePlate and C_NamePlate.GetNamePlates and C_NamePlate.GetNamePlateForUnit
    and UnitCanAttack)
end

--- Check the additional client APIs used to classify dungeon nameplates.
---@return boolean supported
local function isHighlightSupported()
  return not not (UnitEffectiveLevel and UnitHasPowerType and Enum and Enum.PowerType and Enum.PowerType.Mana)
end

--- Identify attackable dungeon NPCs in the caster or mini-boss categories.
---@param unit string Nameplate unit token.
---@return string|nil category Color key, or nil when required data is unavailable.
local function categoryForUnit(unit)
  local attackable = UnitCanAttack("player", unit)
  if isSecret(attackable) or not attackable then return end
  local player = UnitIsPlayer(unit)
  if isSecret(player) or player then return end
  local classification = UnitClassification(unit)
  if isSecret(classification) or not classification then return end

  if classification == "elite" or classification == "rareelite" or classification == "worldboss" then
    local level = UnitEffectiveLevel(unit)
    if not isSecret(level) and type(level) == "number" then
      if level == -1 then return end
      local playerLevel = UnitEffectiveLevel("player")
      if not isSecret(playerLevel) and type(playerLevel) == "number" and level >= playerLevel + 1 then
        local lieutenant = UnitIsLieutenant and UnitIsLieutenant(unit)
        if isSecret(lieutenant) then return end
        if not lieutenant and (level >= playerLevel + 2 or classification == "worldboss") then
          return
        end
        return "miniboss"
      end
    end
    -- If levels are restricted, the caster category can still be identified from mana.
  end

  -- The existing mini-enemy category takes precedence over casters, but is no longer highlighted.
  if classification == "normal" or classification == "minus" or classification == "trivial" then
    return
  end
  local mana = UnitHasPowerType(unit, Enum.PowerType.Mana)
  if isSecret(mana) then return end
  if mana then return "caster" end
end

--- Hide and recycle the overlay belonging to a disappearing nameplate.
---@param unit string Nameplate unit token.
local function release(unit)
  local highlight = active[unit]
  if not highlight then return end
  active[unit] = nil
  highlight.outline:Hide()
  highlight.glow:Hide()
  pool[#pool + 1] = highlight
end

--- Create or update a native-style outline without changing Blizzard's selection texture.
---@param unit string Nameplate unit token.
local function update(unit)
  local category = categoryForUnit(unit)
  if not category then release(unit); return end
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate or plate:IsForbidden() then release(unit); return end
  local host = plate.UnitFrame
  if not host or host:IsForbidden() then release(unit); return end
  local health = (host.HealthBarsContainer and host.HealthBarsContainer.healthBar) or host.healthBar
  if not health or health:IsForbidden() then release(unit); return end
  local selection = health.selectedBorder
  if not selection or selection:IsForbidden() then
    release(unit)
    if not warnedMissingBorder then
      warnedMissingBorder = true
      prn("nameplate highlights require the native selection border, which is unavailable on this client.")
    end
    return
  end
  local atlas = selection:GetAtlas()
  if isSecret(atlas) or type(atlas) ~= "string" or atlas == "" then
    atlas = NamePlateConstants and NamePlateConstants.SELECTED_BORDER_ATLAS
  end
  if not atlas then
    release(unit)
    if not warnedMissingBorder then
      warnedMissingBorder = true
      prn("nameplate highlights could not find the native selection artwork.")
    end
    return
  end
  -- Keep both layers behind Blizzard's target/focus border, which uses overlay sublevel 0.
  local highlight = active[unit] or table.remove(pool)
  if not highlight then
    highlight = {
      outline = health:CreateTexture(nil, "OVERLAY", nil, -2),
      glow = health:CreateTexture(nil, "OVERLAY", nil, -1),
    }
    highlight.glow:SetBlendMode("ADD")
  end
  active[unit] = highlight
  local outline, glow = highlight.outline, highlight.glow
  outline:SetParent(health)
  outline:ClearAllPoints()
  outline:SetAllPoints(selection)
  outline:SetAtlas(atlas, false)
  glow:SetParent(health)
  glow:ClearAllPoints()
  glow:SetPoint("TOPLEFT", selection, "TOPLEFT", -2, 2)
  glow:SetPoint("BOTTOMRIGHT", selection, "BOTTOMRIGHT", 2, -2)
  glow:SetAtlas(atlas, false)
  local color = db.profile.nameplates.colors[category]
  outline:SetVertexColor(color.r, color.g, color.b, 1)
  glow:SetVertexColor(color.r, color.g, color.b, 0.8)
  outline:Show()
  glow:Show()
end

--- Clear outlines while retaining their textures for later reuse.
local function clear()
  for unit in pairs(active) do release(unit) end
  for unit in pairs(visible) do visible[unit] = nil end
end

--- Refresh an arriving dungeon nameplate.
---@param _ string Event name.
---@param unit string Nameplate unit token.
function module:OnPlateAdded(_, unit)
  if not isSecret(unit) and type(unit) == "string" then
    if db.profile.nameplates.raiseCastingNameplates then self:OnCastPlateAdded(unit) end
    if highlighting then
      visible[unit] = true
      update(unit)
    end
  end
end

--- Remove an overlay when Blizzard recycles its nameplate.
---@param _ string Event name.
---@param unit string Nameplate unit token.
function module:OnPlateRemoved(_, unit)
  if not isSecret(unit) and type(unit) == "string" then
    self:StopTrackingCast(unit)
    visible[unit] = nil
    release(unit)
  end
end

--- Reclassify visible units when their faction or reaction changes.
---@param _ string Event name.
---@param unit string Changed unit token.
function module:OnFactionChanged(_, unit)
  if not isSecret(unit) and type(unit) == "string" and visible[unit] then update(unit) end
end

--- Apply the current profile, zone, and color preferences.
function module:Refresh()
  self:UnregisterAllEvents()
  clear()
  highlighting = false
  if not self:IsEnabled() then self:ResetCastLift(); return end
  local settings = db.profile.nameplates
  if settings.raiseCastingNameplates then
    self:RegisterCastEvents()
    self:RegisterEvent("NAME_PLATE_UNIT_ADDED", "OnPlateAdded")
  else
    self:ResetCastLift()
  end
  if not settings.highlightEnemies then return end
  if not isHighlightSupported() then
    if not warnedUnsupportedHighlights then
      warnedUnsupportedHighlights = true
      prn("nameplate highlights are not supported on this client.")
    end
    return
  end
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "Refresh")
  local _, instanceType = IsInInstance()
  if instanceType ~= "party" then return end
  highlighting = true
  if not settings.raiseCastingNameplates then self:RegisterEvent("NAME_PLATE_UNIT_ADDED", "OnPlateAdded") end
  self:RegisterEvent("NAME_PLATE_UNIT_REMOVED", "OnPlateRemoved")
  self:RegisterEvent("UNIT_FACTION", "OnFactionChanged")
  for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
    if not plate:IsForbidden() then
      local unit = plate.namePlateUnitToken
      if not isSecret(unit) and type(unit) == "string" then
        visible[unit] = true
        update(unit)
      end
    end
  end
end

--- Apply the active profile and discard tracking from the previous profile.
function module:SyncProfile()
  self:ResetCastLift()
  if db.profile.nameplates.enabled and isSupported() then
    if self:IsEnabled() then self:Refresh() else self:Enable() end
  else
    self:Disable()
    if db.profile.nameplates.enabled then prn("nameplates are not supported on this client.") end
  end
end

--- Persist and apply the nameplate module's master switch.
---@param enabled boolean Desired state.
function module:SetEnabled(enabled)
  if enabled and not isSupported() then
    prn("nameplates are not supported on this client.")
    return
  end
  db.profile.nameplates.enabled = enabled
  self:SyncProfile()
end

--- Bind profile changes and keep new highlights opt-in.
function module:OnInitialize()
  for _, event in ipairs({ "OnProfileChanged", "OnProfileCopied", "OnProfileReset", "OnDatabaseReset" }) do
    db.RegisterCallback(self, event, "SyncProfile")
  end
  local enabled = db.profile.nameplates.enabled
  if enabled and not isSupported() then
    prn("nameplates are not supported on this client.")
    enabled = false
  end
  self:SetEnabledState(enabled)
end

--- Start the enabled nameplate features.
function module:OnEnable()
  self:Refresh()
end

--- Remove subscriptions, restore levels, and hide module-owned overlays.
function module:OnDisable()
  self:UnregisterAllEvents()
  self:ResetCastLift()
  highlighting = false
  clear()
end
