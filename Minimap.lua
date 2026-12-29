setfenv(1, _G.SlackHacks)

--[[
  Recreates the core feature set of the "Mappy" minimap addon (shape, opacity/fading, coordinates, and
  visibility toggles for the zone text/clock/calendar/tracking/extra minimap buttons/border) with simpler
  code and no multi-profile system. Minimap's position, size, icon scale, and rotation are left entirely
  to Blizzard's own Edit Mode, since Minimap (unlike our custom Buffs container) is already a native Edit
  Mode system -- we just attach our own options window to it when it's selected there.
]]--

local module = Self:NewModule("Minimap", "AceEvent-3.0")
Self.Minimap = module

local ROUND_MASK_TEXTURE = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local SQUARE_MASK_TEXTURE = "Interface\\BUTTONS\\WHITE8X8"
local SQUARE_CLUSTER_WIDTH_EXTRA = 8
local SQUARE_CLUSTER_HEIGHT_EXTRA = 23
local SQUARE_FOREVER_CLUSTER_HEIGHT_EXTRA = 0

-- Edit Mode square selection highlight ("blue box") offsets relative to MinimapCluster.
-- Fine-tunes the Edit Mode selection boundary to align pixel-perfect with our square border.
-- Positive 'top' extends upward; positive 'bottom' insets upward (shortening the box).
-- Positive 'left' insets rightward; positive 'right' extends rightward.
local SQUARE_SELECTION_OFFSETS = {
  RETAIL = {
    left = 4,
    top = 0,
    right = 0,
    bottom = 1, -- 1px shorter in Retail
  },
  FOREVER = {
    left = 4,
    top = 3,
    right = 0,
    bottom = -1, -- 1px longer in Forever
  },
  DEFAULT = {
    left = 4,
    top = 0,
    right = 0,
    bottom = 0,
  },
}
module.selectionOffsets = SQUARE_SELECTION_OFFSETS

-- Falls back to Blizzard's untouched defaults whenever the module is disabled.
local DEFAULT_VISUALS = {
  shape = "circle",
  showIconsOnHover = false,
  showAddonIconsOnHover = false,
  hideDiel = false,
  showAllMinimapTracking = false,
  alpha = 100,
  fadeEnabled = false,
  combatAlpha = 100,
  movingAlpha = 100,
  showZoneText = true,
  showClock = true,
  showTracking = true,
  showCalendar = true,
  showInstanceDifficulty = true,
  showExpansionLandingPage = true,
  showAddonCompartment = true,
  addonsInCompartment = false,
}

local isSquareMaskApplied = false

--- Returns whether the profile has enabled the module and Ace3 has it active.
---@return boolean - True when minimap mutations are allowed.
local function isModuleEnabled()
  return (db and db.profile and db.profile.minimap and db.profile.minimap.enabled) and module:IsEnabled()
end

--- Returns the active profile settings, or native-looking defaults during early startup.
---@return table - Minimap settings safe to read before the database exists.
local function settings()
  if db and db.profile and db.profile.minimap then
    if db.profile.minimap.showExpansionLandingPage == nil and db.profile.minimap.showGarrison ~= nil then
      db.profile.minimap.showExpansionLandingPage = db.profile.minimap.showGarrison
      db.profile.minimap.showGarrison = nil
    end
    return db.profile.minimap
  end
  return DEFAULT_VISUALS
end

--- Provides the Blizzard-facing shape query used by minimap button addons.
---@return string - `SQUARE` while square mode is active, otherwise `ROUND`.
function _G.GetMinimapShape()
  if isModuleEnabled() and settings().shape == "square" then
    return "SQUARE"
  end
  return "ROUND"
end

local isInCombat = false
local isMoving = false
local savedCoordsState
local userWantedRotateMinimap
local optionsDialog
local squareBorderFrame
local titleBarFrame
local titleBarZoneFallbackButton
local titleBarIconRow
local addonIconsContainer
local hoverLeaveTimer
local applyTitleBarLayout
local setFrameStrataSafe
local setFrameLevelRecursive
local positionAddonButtonOnBorder
local updateHoverVisibility
local isButtonShown
local isBlizzardFrame
local disableAllStacking
local registeredButtons = {}
local registeredButtonsByFrame = {}
local addonButtons = {}
local addonButtonsByFrame = {}
local compartmentHiddenButtons = {}
local compartmentRestoreFrame
local hoverContainerButtons = {}
local origMinimapClusterLayout
local origMinimapClusterWidth, origMinimapClusterHeight
local origMinimapClusterHitInsets
local origMinimapContainerPoints
local squareMinimapWidth, squareMinimapHeight
local origContainerScale
local isSquareClusterApplied = false
local savedZoneBorder
local origSetHeaderUnderneath
local origSetRotateMinimap
local origShouldShowSetting
local origSetEditModeScale
local layoutPending = false

--- Forces square minimaps to remain unrotated while remembering the user's preference.
-- Blizzard's square mask cannot represent a rotating world map cleanly, so the CVar is temporarily
-- overridden. The saved preference is restored when returning to round mode or disabling the module.
local function applyMinimapRotation()
  if not isModuleEnabled() then return end
  local isSquare = (settings().shape == "square")
  if isSquare then
    local currentCVar = GetCVar("rotateMinimap")
    if currentCVar == "1" then
      userWantedRotateMinimap = true
      if db and db.profile and db.profile.minimap then
        db.profile.minimap.savedRotateMinimap = true
      end
      SetCVar("rotateMinimap", 0)
    elseif userWantedRotateMinimap == nil and db and db.profile and db.profile.minimap and db.profile.minimap.savedRotateMinimap then
      userWantedRotateMinimap = true
      SetCVar("rotateMinimap", 0)
    end
  else
    if MinimapCluster and MinimapCluster.GetSettingValueBool and Enum and Enum.EditModeMinimapSetting and MinimapCluster.HasSetting and MinimapCluster:HasSetting(Enum.EditModeMinimapSetting.RotateMinimap) then
      local wantRotate = MinimapCluster:GetSettingValueBool(Enum.EditModeMinimapSetting.RotateMinimap)
      SetCVar("rotateMinimap", wantRotate and 1 or 0)
      userWantedRotateMinimap = nil
      if db and db.profile and db.profile.minimap then
        db.profile.minimap.savedRotateMinimap = nil
      end
    elseif userWantedRotateMinimap or (db and db.profile and db.profile.minimap and db.profile.minimap.savedRotateMinimap) then
      SetCVar("rotateMinimap", 1)
      userWantedRotateMinimap = nil
      if db and db.profile and db.profile.minimap then
        db.profile.minimap.savedRotateMinimap = nil
      end
    end
  end
end

--- Restores `rotateMinimap` from Blizzard Edit Mode or the preference saved by square mode.
local function restoreMinimapRotation()
  if MinimapCluster and MinimapCluster.GetSettingValueBool and Enum and Enum.EditModeMinimapSetting and MinimapCluster.HasSetting and MinimapCluster:HasSetting(Enum.EditModeMinimapSetting.RotateMinimap) then
    local wantRotate = MinimapCluster:GetSettingValueBool(Enum.EditModeMinimapSetting.RotateMinimap)
    SetCVar("rotateMinimap", wantRotate and 1 or 0)
    userWantedRotateMinimap = nil
    if db and db.profile and db.profile.minimap then
      db.profile.minimap.savedRotateMinimap = nil
    end
  elseif userWantedRotateMinimap or (db and db.profile and db.profile.minimap and db.profile.minimap.savedRotateMinimap) then
    SetCVar("rotateMinimap", 1)
    userWantedRotateMinimap = nil
    if db and db.profile and db.profile.minimap then
      db.profile.minimap.savedRotateMinimap = nil
    end
  end
end

--- Resolves the mail indicator across Retail and older client frame layouts.
---@return Frame|nil - Native mail button, if this client exposes one.
local function getMailButton()
  if MinimapCluster and MinimapCluster.IndicatorFrame and MinimapCluster.IndicatorFrame.MailFrame then
    return MinimapCluster.IndicatorFrame.MailFrame
  end
  if MiniMapMailFrame then
    return MiniMapMailFrame
  end
  return nil
end

--- Resolves the Retail crafting-order indicator without touching non-Retail clients.
---@return Frame|nil - Native crafting-order button, if available.
local function getCraftingOrderButton()
  if not isRetail() then return nil end
  if MinimapCluster and MinimapCluster.IndicatorFrame and MinimapCluster.IndicatorFrame.CraftingOrderFrame then
    return MinimapCluster.IndicatorFrame.CraftingOrderFrame
  end
  if MiniMapCraftingOrderFrame then
    return MiniMapCraftingOrderFrame
  end
  return nil
end

--- Resolves the instance-difficulty indicator across current and legacy frame names.
---@return Frame|nil - Native difficulty button, if available.
local function getInstanceDifficultyButton()
  if MinimapCluster and MinimapCluster.InstanceDifficulty then
    return MinimapCluster.InstanceDifficulty
  end
  if GuildInstanceDifficulty then
    return GuildInstanceDifficulty
  end
  return nil
end

--- Resolves the current expansion landing-page button.
---@return Frame|nil - Retail or legacy landing page button.
local function getExpansionLandingPageButton()
  return ExpansionLandingPageMinimapButton or GarrisonLandingPageMinimapButton
end

--- Checks Blizzard's own landing-page visibility gate before exposing the button.
-- This avoids the legacy API's stale type, which can provide a title even when its backing
-- covenant/expansion data is nil; making that button clickable then crashes Blizzard tooltip/toggle
-- code. `pcall` also makes this probe harmless across API versions.
---@return boolean - True only when the button is valid and should be shown.
local function isExpansionLandingPageAvailable()
  if not isRetail() then return false end
  local btn = getExpansionLandingPageButton()
  if not btn then return false end

  -- Newer expansions route through ExpansionOverlay mode (not the legacy type system) --
  -- trust Blizzard's own resolved title/description as the availability signal there.
  if btn.IsExpansionOverlayMode and btn:IsExpansionOverlayMode() then
    return btn.title ~= nil and btn.title ~= ""
  end

  -- Legacy mode: mirror Blizzard's own RefreshButton() visibility gate
  -- (C_Garrison.IsLandingPageMinimapButtonVisible) instead of re-deriving availability ourselves.
  -- GetLandingPageGarrisonType() can resolve to a stale/inapplicable type (e.g. Shadowlands Covenant
  -- with no active covenant chosen) whose title Blizzard still populates -- forcing the button
  -- visible/clickable in that state crashes Blizzard's own SetTooltip/ToggleLandingPage/
  -- UpdateButtonTextures (nil title / nil covenantData) since it was never meant to be shown.
  if C_Garrison and C_Garrison.GetLandingPageGarrisonType and C_Garrison.IsLandingPageMinimapButtonVisible then
    local typeOk, gType = pcall(C_Garrison.GetLandingPageGarrisonType)
    if typeOk and gType and gType > 0 then
      local visOk, visible = pcall(C_Garrison.IsLandingPageMinimapButtonVisible, gType)
      if visOk then return visible and true or false end
    end
    return false
  end

  -- Fallback for clients without the modern landing page API (shouldn't normally be reached on retail).
  if C_PlayerInfo and C_PlayerInfo.CanPlayerUseExpansionLandingPage then
    local ok, canUse = pcall(C_PlayerInfo.CanPlayerUseExpansionLandingPage)
    if ok and canUse then return true end
  end
  if GarrisonLandingPage_HasGarrison then
    local ok, hasGarrison = pcall(GarrisonLandingPage_HasGarrison)
    if ok and hasGarrison then return true end
  end
  return false
end

--- Returns standard Blizzard-owned indicators managed by the title bar.
---@return table - Ordered list of currently available native buttons.
local function getStandardMinimapIcons()
  local list = {}
  if GameTimeFrame then table.insert(list, GameTimeFrame) end
  if MinimapCluster and MinimapCluster.Tracking then table.insert(list, MinimapCluster.Tracking) end
  if TimeManagerClockButton then table.insert(list, TimeManagerClockButton) end
  local mail = getMailButton()
  if mail then table.insert(list, mail) end
  local crafting = getCraftingOrderButton()
  if crafting then table.insert(list, crafting) end
  local diff = getInstanceDifficultyButton()
  if diff then table.insert(list, diff) end
  local landingPage = getExpansionLandingPageButton()
  if landingPage then table.insert(list, landingPage) end
  if AddonCompartmentFrame then table.insert(list, AddonCompartmentFrame) end
  if MinimapCluster and MinimapCluster.DielFrame then table.insert(list, MinimapCluster.DielFrame) end
  return list
end

--- Returns extra native indicators that may need hiding in square mode.
---@return table - Buttons including legacy frames that are absent on newer clients.
local function extraButtons()
  local mail = getMailButton()
  local crafting = getCraftingOrderButton()
  local diff = getInstanceDifficultyButton()
  local landingPage = getExpansionLandingPageButton()
  return {
    mail,
    crafting,
    diff,
    landingPage,
    AddonCompartmentFrame,
    MiniMapBattlefieldFrame,
    MiniMapMeetingStoneFrame,
    MiniMapVoiceChatFrame,
    FeedbackUIButton,
  }
end

--- Show/hide is deferred (skipped, not queued) while in combat; PLAYER_REGEN_ENABLED re-applies everything.
---@param frame Frame|nil - Frame whose visibility should change.
---@param shown boolean - Desired visibility.
local function setShownSafely(frame, shown)
  if not frame or InCombatLockdown() then return end
  frame:SetShown(shown)
end

--- Applies the selected minimap mask, reverting only a mask installed by this module.
local function applyShape()
  if not isModuleEnabled() then return end
  if not _G.Minimap.SetMaskTexture then return end -- not available on this client build; shape stays default
  if settings().shape == "square" then
    _G.Minimap:SetMaskTexture(SQUARE_MASK_TEXTURE)
    isSquareMaskApplied = true
  elseif isSquareMaskApplied then
    -- Only revert a mask we ourselves swapped in; never touch Blizzard's own default round mask otherwise.
    _G.Minimap:SetMaskTexture(ROUND_MASK_TEXTURE)
    isSquareMaskApplied = false
  end
end

--- Applies configured alpha, including combat/movement fades and the indoor full-alpha safeguard.
local function applyAlpha()
  if not isModuleEnabled() then return end
  local mm = settings()
  local alphaPercent = mm.alpha or 100
  if mm.fadeEnabled then
    if isInCombat then
      alphaPercent = mm.combatAlpha or alphaPercent
    elseif isMoving then
      alphaPercent = mm.movingAlpha or alphaPercent
    end
  end
  if alphaPercent > 0 and IsIndoors() then
    alphaPercent = 100 -- avoid a solid-black minimap indoors at less than full alpha
  end
  local clampedPercent = math.max(0, math.min(100, alphaPercent)) -- avoid relying on the global `Clamp`
  local alpha = clampedPercent / 100

  if MinimapCluster then
    MinimapCluster:SetAlpha(alpha)
  end

  -- If Minimap is not a child of MinimapCluster, set its alpha directly;
  -- otherwise, it inherits MinimapCluster's alpha (keep its own local alpha at 1 to prevent double-fading).
  if not MinimapCluster or (_G.Minimap:GetParent() ~= MinimapCluster and _G.Minimap:GetParent() ~= (MinimapCluster and MinimapCluster.MinimapContainer)) then
    _G.Minimap:SetAlpha(alpha)
  else
    _G.Minimap:SetAlpha(1)
  end

  if squareBorderFrame and squareBorderFrame:GetParent() ~= MinimapCluster then
    squareBorderFrame:SetAlpha(alpha)
  end
  if titleBarFrame and titleBarFrame:GetParent() ~= MinimapCluster then
    titleBarFrame:SetAlpha(alpha)
  end
  if addonIconsContainer and addonIconsContainer:GetParent() ~= MinimapCluster and addonIconsContainer:GetParent() ~= titleBarFrame then
    addonIconsContainer:SetAlpha(alpha)
  end
end

--- Resolves Blizzard's player-coordinate widget across client layouts.
---@return Frame|nil - Coordinate overlay frame, if present.
local function getBlizzardPlayerCoords()
  if MinimapCluster and MinimapCluster.MinimapContainer and MinimapCluster.MinimapContainer.PlayerCoords then
    return MinimapCluster.MinimapContainer.PlayerCoords
  end
  if MinimapCluster and MinimapCluster.PlayerCoords then
    return MinimapCluster.PlayerCoords
  end
  if _G.Minimap and _G.Minimap.PlayerCoords then
    return _G.Minimap.PlayerCoords
  end
  if _G.PlayerCoords then
    return _G.PlayerCoords
  end
  return nil
end

--- Restores the coordinate widget's parent, anchors, level, strata, and overridden methods.
local function restoreCoordinates()
  local coords = getBlizzardPlayerCoords()
  if not coords then return end

  if coords.slackHacksRealSetPoint then
    coords.SetPoint = coords.slackHacksRealSetPoint
    coords.ClearAllPoints = coords.slackHacksRealClearAllPoints
    coords.slackHacksRealSetPoint = nil
    coords.slackHacksRealClearAllPoints = nil
  end

  if savedCoordsState then
    if savedCoordsState.parent then
      coords:SetParent(savedCoordsState.parent)
    end
    coords:SetFrameStrata(savedCoordsState.strata)
    coords:SetFrameLevel(savedCoordsState.level)
    coords:ClearAllPoints()
    for _, a in ipairs(savedCoordsState.anchors) do
      coords:SetPoint(a.point, a.relativeTo, a.relativePoint, a.x, a.y)
    end
    savedCoordsState = nil
  end
end

--- Pins Blizzard's coordinate widget inside the square minimap without letting later layout calls move it.
-- Its methods are temporarily no-ops because Blizzard can re-anchor this protected overlay during its
-- own refresh. The original methods and every anchor are restored when leaving square mode.
local function applyCoordinates()
  if not isModuleEnabled() then return end
  local coords = getBlizzardPlayerCoords()
  if not coords then return end

  if settings().shape == "square" then
    if not savedCoordsState then
      local ok, numPoints = pcall(coords.GetNumPoints, coords)
      local anchors = {}
      if ok and numPoints then
        for i = 1, numPoints do
          local pOk, point, relativeTo, relativePoint, x, y = pcall(coords.GetPoint, coords, i)
          if pOk and point then
            table.insert(anchors, { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y })
          end
        end
      end
      savedCoordsState = {
        parent = coords:GetParent(),
        level = coords:GetFrameLevel(),
        strata = coords:GetFrameStrata(),
        anchors = anchors,
      }
    end

    if not coords.slackHacksRealSetPoint then
      coords.slackHacksRealSetPoint = coords.SetPoint
      coords.slackHacksRealClearAllPoints = coords.ClearAllPoints
      coords.SetPoint = function() end
      coords.ClearAllPoints = function() end
    end

    coords:SetParent(_G.Minimap)
    coords:SetFrameStrata(_G.Minimap:GetFrameStrata())
    coords:SetFrameLevel(_G.Minimap:GetFrameLevel() + 5)
    coords.slackHacksRealClearAllPoints(coords)
    coords.slackHacksRealSetPoint(coords, "BOTTOM", _G.Minimap, "BOTTOM", 0, 4)
  else
    restoreCoordinates()
  end
end

--- Resolves the native zone-text button, including the legacy global fallback.
---@return Button|nil - Blizzard zone-text button.
local function getZoneTextButton()
  return (MinimapCluster and MinimapCluster.ZoneTextButton) or _G.MinimapZoneTextButton
end

--- Applies the zone-text visibility setting without mutating the native button's behavior.
local function applyZoneText()
  if not isModuleEnabled() then return end
  local mm = settings()
  local zoneButton = getZoneTextButton()
  setShownSafely(zoneButton, mm.showZoneText)
end

--- Returns all native icon frames whose borders may need to be hidden or restored.
---@return table - Native indicator frames and tracking sub-button.
local function getAllBlizzardIcons()
  local list = getStandardMinimapIcons()
  if AddonCompartmentFrame then table.insert(list, AddonCompartmentFrame) end
  if MinimapCluster and MinimapCluster.Tracking and MinimapCluster.Tracking.Button then
    table.insert(list, MinimapCluster.Tracking.Button)
  end
  return list
end

--- Hides or restores Blizzard border textures without replacing their click behavior.
---@param removeBorders boolean - True to hide border art while retaining the frames.
local function applyBlizzardIconBorders(removeBorders)
  for _, btn in ipairs(getAllBlizzardIcons()) do
    if btn.slackHacksCreatedBorder then
      btn.slackHacksCreatedBorder:Hide()
      btn.slackHacksCreatedBorder:SetTexture(nil)
      btn.slackHacksCreatedBorder = nil
    end

    if btn == TimeManagerClockButton and TimeManagerClockBackground then
      TimeManagerClockBackground:SetAlpha(removeBorders and 0 or 1)
    end

    local ok, regions = pcall(function() return { btn:GetRegions() } end)
    if ok and regions then
      for _, r in ipairs(regions) do
        if r:IsObjectType("Texture") then
          local tex = r:GetTexture()
          local atlas = r.GetAtlas and r:GetAtlas()
          local isBorder = (tex == 136430)
            or (type(tex) == "string" and (tex:find("MiniMap%-TrackingBorder") or tex:find("UI%-Minimap%-Background")))
            or (tex == 136467)
            or (atlas and (atlas:lower():find("frame%-cycle") or atlas:lower():find("tracking%-border") or atlas:lower():find("button%-border")))

          if btn == TimeManagerClockButton then
            isBorder = true
          end

          if isBorder then
            r:SetAlpha(removeBorders and 0 or 1)
          end
        end
      end
    end
  end
end

--- Applies the clock visibility setting.
local function applyClock()
  if not isModuleEnabled() then return end
  local mm = settings()
  setShownSafely(TimeManagerClockButton, mm.showClock)
end

--- Applies the calendar visibility setting.
local function applyCalendar()
  if not isModuleEnabled() then return end
  setShownSafely(GameTimeFrame, settings().showCalendar)
end

--- MinimapCluster.DielFrame is the oversized day/night ("diel" = 24-hour cycle) sun/moon icon shown on
--- Classic/Forever's minimap; it has no counterpart shown on Retail's minimap.
local function applyDielFrame()
  if not isModuleEnabled() then return end
  local mm = settings()
  local shown = true
  if mm.shape == "square" then
    shown = false -- doesn't fit the title bar; always hidden there
  elseif not isRetail() and mm.hideDiel then
    shown = false
  end
  setShownSafely(MinimapCluster and MinimapCluster.DielFrame, shown)
end

--- Applies the tracking-button visibility setting.
local function applyTracking()
  if not isModuleEnabled() then return end
  setShownSafely(MinimapCluster and MinimapCluster.Tracking, settings().showTracking)
end

--- Applies the optional `minimapTrackingShowAll` CVar setting.
local function applyTrackingCVar()
  if not isModuleEnabled() then return end
  if settings().showAllMinimapTracking then
    ensureCVar("minimapTrackingShowAll", 1) -- Show all minimap tracking options (including turning off target tracking!)
  else
    ensureCVar("minimapTrackingShowAll", GetCVarDefault("minimapTrackingShowAll"))
  end
end

--- Places or hides secondary minimap buttons in square mode.
-- The actual show/hide calls are combat-gated because several Blizzard minimap frames are protected.
local function applyExtraButtons()
  if not isModuleEnabled() then return end
  local isSquare = (settings().shape == "square")
  if not isSquare then return end

  local legacyExtras = {
    MiniMapBattlefieldFrame,
    MiniMapMeetingStoneFrame,
    MiniMapVoiceChatFrame,
    FeedbackUIButton,
  }
  for _, btn in ipairs(legacyExtras) do
    setShownSafely(btn, false)
  end
end

--- Same nine-slice border art used by many Blizzard windows, but the plain rectangular layout (no
--- portrait icon/title notch cut into the top-left corner like the Spellbook's own frame has).
--- Drawn above _G.Minimap so the NineSlice metal corners and beveled edges neatly enclose the map
--- texture without clipping or inner seams, matching how Blizzard's SpellBook and DefaultPanelTemplate work.
--- Also hosts a 2D backing frame behind _G.Minimap using Blizzard's FlatPanelBackgroundTemplate so
--- curved bottom corners (uiframebackground-nineslice-cornerbottom...) fill the perimeter inset without bleeding.
---@return Frame - The cached square border frame.
local function createSquareBorder()
  if squareBorderFrame then return squareBorderFrame end
  local frame = CreateFrame("Frame", "SlackHacksMinimapSquareBorder", MinimapCluster or _G.Minimap)
  frame.layoutType = "ButtonFrameTemplateNoPortrait"
  frame:SetFrameStrata(_G.Minimap:GetFrameStrata())
  frame:SetFrameLevel(math.max(500, _G.Minimap:GetFrameLevel() + 5))
  frame:EnableMouse(false)
  frame:SetPoint("TOPLEFT", MinimapCluster or _G.Minimap, "TOPLEFT", 0, 0)
  frame:SetPoint("BOTTOMRIGHT", MinimapCluster or _G.Minimap, "BOTTOMRIGHT", 0, 0)

  -- 2D backing frame sitting behind _G.Minimap to provide a clean dark inset behind the map viewport.
  -- Uses Blizzard's FlatPanelBackgroundTemplate which has curved corner textures matching the nine-slice art.
  local backing = CreateFrame("Frame", "SlackHacksMinimapSquareBacking", frame, "FlatPanelBackgroundTemplate")
  backing:SetFrameStrata(_G.Minimap:GetFrameStrata())
  backing:SetFrameLevel(math.max(1, _G.Minimap:GetFrameLevel() - 1))
  backing:EnableMouse(false)
  backing:ClearAllPoints()
  backing:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -21)
  backing:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -2, 2)

  local bgColor = PANEL_BACKGROUND_COLOR or (CreateColor and CreateColor(0.08, 0.08, 0.08, 1))
  if bgColor then
    if backing.BottomLeft then backing.BottomLeft:SetVertexColor(bgColor:GetRGBA()) end
    if backing.BottomRight then backing.BottomRight:SetVertexColor(bgColor:GetRGBA()) end
    if backing.BottomEdge then backing.BottomEdge:SetVertexColor(bgColor:GetRGBA()) end
    if backing.TopSection then backing.TopSection:SetVertexColor(bgColor:GetRGBA()) end
  end

  local nineSlice = CreateFrame("Frame", nil, frame, "NineSlicePanelTemplate")
  nineSlice:EnableMouse(false)

  -- Re-assert AFTER creating the nine-slice (its OnLoad can flip mouse back on for a draggable-dialog
  -- style frame). Also HookScript OnShow, since Show()/re-layout can retrigger the same behavior later
  -- (confirmed via /framestack: this border kept winning mouse focus over the map/POI pins underneath it
  -- even after the one-time post-creation EnableMouse(false) call).
  frame:EnableMouse(false)
  frame:HookScript("OnShow", function(self) self:EnableMouse(false) end)

  squareBorderFrame = frame
  return frame
end

--- Snapshots native cluster geometry before square mode takes ownership of it.
-- The snapshot is refreshed whenever we genuinely re-enter from round mode so Edit Mode resizes made
-- while square mode is active are reflected when the native round layout is restored.
local function cacheMinimapClusterDefaults()
  if not MinimapCluster then return end
  -- Re-snapshot every time we're coming from genuine round state (not just once ever) --
  -- otherwise a mid-session Edit Mode resize of the minimap while square mode is active
  -- goes unnoticed, and restoring round mode later reverts to the stale, now-mismatched
  -- cluster/border size while the actual Minimap texture keeps its new (larger) size.
  if isSquareClusterApplied then return end
  if MinimapCluster.GetWidth and MinimapCluster:GetWidth() > 0 then
    origMinimapClusterWidth = MinimapCluster:GetWidth()
    origMinimapClusterHeight = MinimapCluster:GetHeight()
  end
  if MinimapCluster.GetHitRectInsets then
    origMinimapClusterHitInsets = { MinimapCluster:GetHitRectInsets() }
  end
  if _G.Minimap and _G.Minimap.GetWidth and _G.Minimap:GetWidth() > 0 then
    squareMinimapWidth = _G.Minimap:GetWidth()
    squareMinimapHeight = _G.Minimap:GetHeight()
  end
  local container = MinimapCluster.MinimapContainer
  if container and container.GetScale then
    origContainerScale = container:GetScale()
  end
  if container and container.GetNumPoints and container:GetNumPoints() > 0 then
    origMinimapContainerPoints = {}
    for i = 1, container:GetNumPoints() do
      local point, relativeTo, relativePoint, offsetX, offsetY = container:GetPoint(i)
      origMinimapContainerPoints[i] = {
        point = point,
        relativeTo = relativeTo,
        relativePoint = relativePoint,
        offsetX = offsetX,
        offsetY = offsetY,
      }
    end
  end
end

--- Converts the native minimap size and container scale into visible square dimensions.
---@return number, number, number - Visual width, visual height, and container scale.
local function getSquareMinimapDimensions()
  local container = MinimapCluster and MinimapCluster.MinimapContainer
  local scale = (container and container:GetScale()) or 1
  if not scale or scale <= 0 then scale = 1 end
  local mmW = squareMinimapWidth or 198
  local mmH = squareMinimapHeight or 198
  local visualW = math.floor((mmW * scale) + 0.5)
  local visualH = math.floor((mmH * scale) + 0.5)
  return visualW, visualH, scale
end

--- Returns the active square Edit Mode selection offsets (left, top, right, bottom) for the current (or specified) game client.
---@param clientKey string|nil - "RETAIL", "FOREVER", "CLASSIC", or current client if nil.
---@return number, number, number, number - left, top, right, bottom offsets
local function getSquareSelectionOffsets(clientKey)
  local offsets = module.selectionOffsets or SQUARE_SELECTION_OFFSETS
  local key = clientKey
    or (isRetail and isRetail() and "RETAIL")
    or (isForever and isForever() and "FOREVER")
    or (isClassic and isClassic() and "CLASSIC")
    or "DEFAULT"
  local cfg = offsets[key] or offsets.DEFAULT or SQUARE_SELECTION_OFFSETS.DEFAULT
  return cfg.left or 0, cfg.top or 0, cfg.right or 0, cfg.bottom or 0
end

--- Snaps Edit Mode Selection directly to MinimapCluster so its blue drag bounds and snapping match.
local function applySquareSelectionBounds()
  if not (MinimapCluster and MinimapCluster.Selection) then return end
  local selLeft, selTop, selRight, selBottom = getSquareSelectionOffsets()
  MinimapCluster.Selection:ClearAllPoints()
  MinimapCluster.Selection:SetPoint("TOPLEFT", MinimapCluster, "TOPLEFT", selLeft, selTop)
  MinimapCluster.Selection:SetPoint("BOTTOMRIGHT", MinimapCluster, "BOTTOMRIGHT", selRight, selBottom)
  if MinimapCluster.Selection.SetClipsChildren then
    MinimapCluster.Selection:SetClipsChildren(true)
  end
end

--- Hides the new native zone-text background while retaining its original visibility.
local function hideZoneTextBorder()
  local border = MinimapCluster and MinimapCluster.ZoneTextButton and MinimapCluster.ZoneTextButton.BorderTop
  if not border then return end
  if not savedZoneBorder then
    savedZoneBorder = { frame = border, shown = border:IsShown() }
  end
  if not border.slackHacksHookedOnShow then
    border.slackHacksHookedOnShow = true
    --- Keeps Blizzard from showing the native background over the square title bar.
    ---@param self Frame - Native zone-text background.
    border:HookScript("OnShow", function(self)
      if savedZoneBorder and savedZoneBorder.frame == self then self:Hide() end
    end)
  end
  border:Hide()
end

--- Restores the zone-text background's visibility from before square mode.
local function restoreZoneTextBorder()
  if not savedZoneBorder then return end
  local saved = savedZoneBorder
  savedZoneBorder = nil
  saved.frame:SetShown(saved.shown)
end

--- Replaces Blizzard's round cluster layout with the square border/title-bar geometry.
-- This is skipped in combat because cluster sizing and anchoring are protected; the regen event calls
-- `ApplyAll` to catch up. Blizzard's layout method is temporarily neutralized so it cannot immediately
-- undo the custom points.
local function applySquareMinimapCluster()
  if not MinimapCluster then return end
  if InCombatLockdown() then return end -- MinimapCluster:SetSize() is protected in combat; PLAYER_REGEN_ENABLED re-applies
  cacheMinimapClusterDefaults()
  hideZoneTextBorder()

  -- Disable Blizzard's MinimapCluster layout so it doesn't fight our sizing or points
  if not origMinimapClusterLayout and MinimapCluster.Layout then
    origMinimapClusterLayout = MinimapCluster.Layout
  end
  MinimapCluster.Layout = function() end

  -- Remove/hide the native header (BorderTop) and related elements in square mode
  if MinimapCluster.BorderTop then
    MinimapCluster.BorderTop:SetAlpha(0)
    MinimapCluster.BorderTop:Hide()
    MinimapCluster.BorderTop.ignoreInLayout = true
  end
  if MinimapCluster.IndicatorFrame then
    MinimapCluster.IndicatorFrame:Hide()
  end
  if MinimapCluster.GamepadButtons then
    MinimapCluster.GamepadButtons:Hide()
  end
  if MinimapCluster.SetClipsChildren then
    MinimapCluster:SetClipsChildren(false)
  end

  -- Position MinimapContainer so the map sits cleanly below the title bar and within the borders
  local visualW, visualH, scale = getSquareMinimapDimensions()
  local container = MinimapCluster.MinimapContainer
  if container then
    container:ClearAllPoints()
    container:SetPoint("CENTER", MinimapCluster, "CENTER", 2 / scale, -9 / scale)
  end

  -- Size MinimapCluster to match the visible square minimap + border
  MinimapCluster:SetSize(visualW + SQUARE_CLUSTER_WIDTH_EXTRA, visualH + SQUARE_CLUSTER_HEIGHT_EXTRA + (isForever() and SQUARE_FOREVER_CLUSTER_HEIGHT_EXTRA or 0))
  if MinimapCluster.SetHitRectInsets then
    MinimapCluster:SetHitRectInsets(0, 0, 0, 0)
  end

  applySquareSelectionBounds()

  -- Keep the square border anchored to MinimapCluster; Edit Mode selection offsets match its bounds.
  local border = createSquareBorder()
  if border then
    border:ClearAllPoints()
    border:SetPoint("TOPLEFT", MinimapCluster, "TOPLEFT", 0, 0)
    border:SetPoint("BOTTOMRIGHT", MinimapCluster, "BOTTOMRIGHT", 0, 0)
    border:Show()
    border:EnableMouse(false) -- OnShow only refires the hook on hidden->shown transitions, not repeat Show() calls while already shown
  end

  if MinimapCluster.UpdateClampOffsets then
    MinimapCluster:UpdateClampOffsets()
  end

  isSquareClusterApplied = true
end

--- Restores native cluster geometry, anchors, Edit Mode settings, and layout behavior.
-- Native indicators are detached before the indicator frame is shown; otherwise Blizzard can evaluate
-- a stale custom anchor and report a circular-anchor error during its own layout cascade.
local function restoreRoundMinimapCluster()
  restoreZoneTextBorder()
  if not MinimapCluster or not isSquareClusterApplied then return end
  if InCombatLockdown() then return end -- MinimapCluster:SetSize() is protected in combat; PLAYER_REGEN_ENABLED re-applies

  -- Unhijack/restore Mail, Crafting Orders, GameTimeFrame, Tracking, etc. to their native anchors
  -- BEFORE showing IndicatorFrame -- otherwise Blizzard's own layout cascade (triggered by Show())
  -- can hit a stale real anchor still pointing into our title bar hierarchy and throw a circular
  -- anchor error ("Cannot anchor to a region dependent on it").
  disableAllStacking()

  -- Restore MinimapContainer points
  local container = MinimapCluster.MinimapContainer
  if container then
    container:ClearAllPoints()
    if origMinimapContainerPoints and #origMinimapContainerPoints > 0 then
      for _, pt in ipairs(origMinimapContainerPoints) do
        container:SetPoint(pt.point, pt.relativeTo, pt.relativePoint, pt.offsetX, pt.offsetY)
      end
    elseif container.defaultFramePoints then
      local scale = container:GetScale() or 1
      for _, value in ipairs(container.defaultFramePoints) do
        container:SetPoint(value.point, value.relativeTo, value.relativePoint, value.offsetX / scale, value.offsetY / scale)
      end
    else
      container:SetPoint("TOP", MinimapCluster, "TOP", 10, -30)
    end
  end

  -- Restore MinimapCluster size and insets, scaled up/down to match any Edit Mode size change
  -- made while square mode was active (our cached round dimensions are otherwise stale, leaving
  -- the round border sized for the old scale while the actual Minimap texture uses the new one).
  local currentScale = container and container.GetScale and container:GetScale()
  local scaleRatio = 1
  if currentScale and currentScale > 0 and origContainerScale and origContainerScale > 0 then
    scaleRatio = currentScale / origContainerScale
  end
  MinimapCluster:SetSize((origMinimapClusterWidth or 256) * scaleRatio, (origMinimapClusterHeight or 256) * scaleRatio)
  if MinimapCluster.SetHitRectInsets then
    if origMinimapClusterHitInsets then
      MinimapCluster:SetHitRectInsets(unpack(origMinimapClusterHitInsets))
    else
      MinimapCluster:SetHitRectInsets(30, 10, 0, 30)
    end
  end

  -- Restore native header and indicator frame
  if MinimapCluster.BorderTop then
    MinimapCluster.BorderTop:SetAlpha(1)
    MinimapCluster.BorderTop:Show()
    MinimapCluster.BorderTop.ignoreInLayout = nil
  end
  if MinimapCluster.IndicatorFrame then
    MinimapCluster.IndicatorFrame:Show()
  end
  if MinimapCluster.GamepadButtons then
    MinimapCluster.GamepadButtons:Show()
  end

  -- Restore Edit Mode selection
  if MinimapCluster.Selection then
    MinimapCluster.Selection:ClearAllPoints()
    MinimapCluster.Selection:SetAllPoints(MinimapCluster)
    if MinimapCluster.Selection.SetClipsChildren then
      MinimapCluster.Selection:SetClipsChildren(false)
    end
  end
  if MinimapCluster.UpdateClampOffsets then
    MinimapCluster:UpdateClampOffsets()
  end

  -- Restore Layout
  if origMinimapClusterLayout then
    MinimapCluster.Layout = origMinimapClusterLayout
  end

  -- Re-apply Blizzard's saved HeaderUnderneath and RotateMinimap settings
  local isHeaderUnderneath = false
  if MinimapCluster.GetSettingValueBool and Enum and Enum.EditModeMinimapSetting and MinimapCluster.HasSetting and MinimapCluster:HasSetting(Enum.EditModeMinimapSetting.HeaderUnderneath) then
    isHeaderUnderneath = MinimapCluster:GetSettingValueBool(Enum.EditModeMinimapSetting.HeaderUnderneath)
  end
  if origSetHeaderUnderneath then
    pcall(origSetHeaderUnderneath, MinimapCluster, isHeaderUnderneath)
  elseif MinimapCluster.SetHeaderUnderneath then
    pcall(MinimapCluster.SetHeaderUnderneath, MinimapCluster, isHeaderUnderneath)
  end

  local isRotateMinimap = false
  if MinimapCluster.GetSettingValueBool and Enum and Enum.EditModeMinimapSetting and MinimapCluster.HasSetting and MinimapCluster:HasSetting(Enum.EditModeMinimapSetting.RotateMinimap) then
    isRotateMinimap = MinimapCluster:GetSettingValueBool(Enum.EditModeMinimapSetting.RotateMinimap)
  end
  if origSetRotateMinimap then
    pcall(origSetRotateMinimap, MinimapCluster, isRotateMinimap)
  elseif MinimapCluster.SetRotateMinimap then
    pcall(MinimapCluster.SetRotateMinimap, MinimapCluster, isRotateMinimap)
  end

  if MinimapCluster.Layout then
    pcall(function() MinimapCluster:Layout() end)
  end

  isSquareClusterApplied = false
end

--- Chooses square or native Edit Mode selection bounds based on current settings.
local function updateEditModeSelectionBounds()
  if not (MinimapCluster and MinimapCluster.Selection) then return end
  if not isModuleEnabled() then
    restoreRoundMinimapCluster()
    return
  end
  local mm = settings()
  if mm.shape == "square" then
    applySquareMinimapCluster()
    applySquareSelectionBounds()
  else
    restoreRoundMinimapCluster()
  end
end

--- Applies the border presentation and keeps Edit Mode's selection rectangle aligned with it.
local function applyBorder()
  if not isModuleEnabled() then return end
  local mm = settings()
  local isSquare = (mm.shape == "square")
  if MinimapBackdrop then
    MinimapBackdrop:SetAlpha(isSquare and 0 or 1)
  end
  if isSquare then
    applySquareMinimapCluster()
    applyBlizzardIconBorders(true)
  else
    if squareBorderFrame then
      squareBorderFrame:Hide()
    end
    applyBlizzardIconBorders(false)
    restoreRoundMinimapCluster()
  end
  updateEditModeSelectionBounds()
end

local TITLE_BAR_HEIGHT = 18
local TITLE_BAR_ICON_SCALE = 0.7
local TITLE_BAR_CLOCK_SCALE = 1.1 -- the clock's text/frame proportions read as too small at the icon scale
local TITLE_BAR_EXPANSION_LANDING_PAGE_SCALE = 0.7
local TITLE_BAR_CALENDAR_TRACKING_SCALE = 1.05
local TITLE_BAR_ADDON_COMPARTMENT_SIZE_DELTA = 1
local TITLE_BAR_CALENDAR_Y_OFFSET = -1 -- calendar icon/date art sits slightly higher within its frame than other icons
local TITLE_BAR_TRACKING_Y_OFFSET = 2 -- lifts tracking to vertically align with title bar
local TITLE_BAR_ADDON_COMPARTMENT_Y_OFFSET = isRetail() and 1 or 0 -- Retail: raises addon compartment one pixel
local TITLE_BAR_ICON_Y_OFFSET = isRetail() and -1 or 0 -- shifts non-clock title-bar icons down on Retail
local TITLE_BAR_CLOCK_Y_OFFSET = isRetail() and -2 or -1 -- Retail: shifts clock down one additional pixel
local TITLE_BAR_CLOCK_X_OFFSET = isRetail() and 6 or 3 -- Retail: shifts clock 3 pixels farther right; preserve Forever
local TITLE_BAR_ZONE_X_OFFSET = isRetail() and -2 or 0 -- Retail: shifts zone text three pixels left from its previous position
local TITLE_BAR_ZONE_Y_OFFSET = isRetail() and -1 or 0 -- Retail: shifts zone text down one pixel
local TITLE_BAR_CLOCK_WIDTH_DELTA = -10 -- shorten clock width by 10 pixels
local TITLE_BAR_RETAIL_MAIL_Y_OFFSET = isRetail() and 2 or 0 -- Retail: raises mail two pixels
local TITLE_BAR_RETAIL_CALENDAR_Y_OFFSET = isRetail() and -0.5 or 0 -- Retail: lowers calendar half a pixel

--- Sits in the visual banner area of the square border, hosting the zone text (left) and shrunk
--- minimap icons (right) in square mode. Parented to the minimap itself (not the border) so it isn't
--- hidden when "Show Border" is off. Anchored just inside the border's own box near its top edge --
--- matching Blizzard's own TitleContainer convention (PortraitFrameBaseTemplate/DefaultPanelBaseTemplate
--- anchor their title text at y=-1 relative to the frame box; the banner artwork itself bleeds upward
--- past that box via the nine-slice corner atlas's own y offset, so the box's top edge is already where
--- the readable part of the banner sits, not further above it).
--- Frame level 510 matches Blizzard's own PortraitFrameTemplate TitleContainer convention: the
--- NineSlicePanelTemplate border art is hardcoded to level 500, so 510 is what actually draws above it.
---@return Frame - Cached title-bar frame.
local function createTitleBar()
  if titleBarFrame then return titleBarFrame end
  local border = createSquareBorder()
  local frame = CreateFrame("Frame", "SlackHacksMinimapTitleBar", MinimapCluster or _G.Minimap)
  frame:SetHeight(TITLE_BAR_HEIGHT)
  frame:SetPoint("TOPLEFT", border, "TOPLEFT", 12, -2)
  frame:SetPoint("TOPRIGHT", border, "TOPRIGHT", -12, -2)
  frame:SetFrameStrata(_G.Minimap:GetFrameStrata())
  frame:SetFrameLevel(510)

  -- A shared wrapper so every repositioned icon anchors to the same reference frame (same strata/level
  -- as the bar itself) instead of each one separately guessing at the bar's own edge.
  local iconRow = CreateFrame("Frame", "SlackHacksMinimapTitleBarIcons", frame)
  iconRow:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  iconRow:SetSize(1, TITLE_BAR_HEIGHT)
  iconRow:SetFrameStrata(frame:GetFrameStrata())
  iconRow:SetFrameLevel(510)
  titleBarIconRow = iconRow

  titleBarFrame = frame
  return frame
end

--- Purely a positioning/hit-test reference frame -- never a real parent for Blizzard's own buttons.
--- (Blizzard's OnClick handlers for things like AddonCompartmentFrame/Tracking/Calendar rely on their
--- native ancestry (MinimapCluster) and get silently tainted/broken if reparented to a plain addon-created
--- frame, even though tooltips still work fine since those are insecure.) Always shown so `isMinimapHovered()`
--- can treat its rect as "still hovering the icon group", independent of any individual button's visibility.
---@return Frame - Transparent hit-test container; it is not a button parent.
local function createAddonIconsContainer()
  if addonIconsContainer then return addonIconsContainer end
  local container = CreateFrame("Frame", "SlackHacksMinimapAddonIconsContainer", titleBarFrame or MinimapCluster or UIParent)
  container:SetHeight(TITLE_BAR_HEIGHT)
  container:SetFrameStrata("DIALOG")
  container:SetFrameLevel(525)
  addonIconsContainer = container
  return container
end

--- Safely tests pointer state across frame API generations.
---@param region Frame|nil - Candidate region.
---@return boolean - True when the pointer is currently over the shown region.
local function isRegionMouseOver(region)
  if not region or not region.IsShown or not region:IsShown() then return false end
  local ok, result = pcall(function()
    if region.IsMouseOver then
      return region:IsMouseOver()
    elseif MouseIsOver then
      return MouseIsOver(region)
    end
    return false
  end)
  return ok and (result == true)
end

--- Returns true while the pointer is over the map, title bar, border, or any managed icon.
---@return boolean - Whether hover-only controls should be visible.
local function isMinimapHovered()
  if isRegionMouseOver(_G.Minimap)
     or isRegionMouseOver(titleBarFrame)
     or isRegionMouseOver(squareBorderFrame)
     or isRegionMouseOver(addonIconsContainer)
     or isRegionMouseOver(MinimapCluster) then
    return true
  end
  local zoneButton = getZoneTextButton()
  if isRegionMouseOver(zoneButton) or isRegionMouseOver(titleBarZoneFallbackButton) then
    return true
  end
  for _, icon in ipairs(getStandardMinimapIcons()) do
    if isRegionMouseOver(icon) then return true end
  end
  if isRegionMouseOver(AddonCompartmentFrame) then
    return true
  end
  if addonButtons then
    for _, btn in ipairs(addonButtons) do
      if isRegionMouseOver(btn) then return true end
    end
  end
  return false
end

--- Cancels a pending delayed hover-leave check.
local function cancelHoverLeaveCheck()
  if hoverLeaveTimer then
    hoverLeaveTimer:Cancel()
    hoverLeaveTimer = nil
  end
end

--- Delays the hover-leave decision so moving between adjacent icon frames does not flicker them.
local function scheduleHoverLeaveCheck()
  cancelHoverLeaveCheck()
  hoverLeaveTimer = C_Timer.NewTimer(0.05, function()
    hoverLeaveTimer = nil
    if not isMinimapHovered() then
      updateHoverVisibility(false)
    end
  end)
end

--- Shows or fades hover-managed buttons while leaving their native scripts alive.
-- Alpha is intentional here: hiding/re-showing Blizzard buttons races their protected/native layout
-- code and previously broke Calendar, Addon Compartment, and landing-page clicks.
---@param hovered boolean|nil - Explicit hover state, or nil to calculate it.
updateHoverVisibility = function(hovered)
  if not isModuleEnabled() then return end
  if hovered == nil then
    hovered = isMinimapHovered()
  end

  local mm = settings()
  local isSquare = (mm.shape == "square")

  if isSquare then
    if addonIconsContainer then
      addonIconsContainer:Show() -- always shown, purely a hit-test rect; individual buttons fade below
    end

    -- SetAlpha only, never SetShown/Hide -- matches the already-reliable corner-icon technique below,
    -- and keeps every button's OnClick/OnEnter fully live even while faded out, instead of racing
    -- Blizzard's own Show/Hide (protected, and inconsistent across buttons).
    for _, btn in ipairs(hoverContainerButtons) do
      if btn then
        btn:SetAlpha(hovered and 1 or 0)
      end
    end

    if mm.showAddonIconsOnHover and not mm.addonsInCompartment then
      for _, btn in ipairs(addonButtons) do
        if btn then
          btn:SetAlpha(hovered and 1 or 0)
        end
      end
    else
      for _, btn in ipairs(addonButtons) do
        if btn then
          btn:SetAlpha(1)
        end
      end
    end
  else
    -- Round mode -- showIconsOnHover is square-only now, so standard icons always stay fully visible here.
    local stdIcons = getStandardMinimapIcons()
    for _, icon in ipairs(stdIcons) do
      if icon and icon ~= (MinimapCluster and MinimapCluster.DielFrame and mm.hideDiel and MinimapCluster.DielFrame) then
        icon:SetAlpha(1)
      end
    end

    local function setAddonAlpha(btn)
      if btn then
        if mm.showAddonIconsOnHover then
          btn:SetAlpha(hovered and 1 or 0)
        else
          btn:SetAlpha(1)
        end
      end
    end

    for _, btn in ipairs(addonButtons) do
      setAddonAlpha(btn)
    end
  end

end

--- Installs additive hover enter/leave hooks once per frame.
---@param frame Frame|nil - Frame participating in minimap hover detection.
local function hookHoverFrame(frame)
  if not frame or frame.slackHacksHoverHooked then return end
  frame.slackHacksHoverHooked = true
  if frame.HookScript then
    frame:HookScript("OnEnter", function()
      cancelHoverLeaveCheck()
      updateHoverVisibility(true)
    end)
    frame:HookScript("OnLeave", function()
      scheduleHoverLeaveCheck()
    end)
  end
end

--- Returns Blizzard's zone button or creates a functional fallback for clients without one.
---@param parent Frame - Parent for the fallback button.
---@return Button|nil - Native or fallback world-map button.
local function getOrCreateZoneButton(parent)
  local btn = getZoneTextButton()
  if btn then return btn end
  if not titleBarZoneFallbackButton then
    local fallback = CreateFrame("Button", "SlackHacksMinimapZoneButtonFallback", parent)
    local text = fallback:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("LEFT", fallback, "LEFT", 0, 0)
    text:SetPoint("RIGHT", fallback, "RIGHT", 0, 0)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    fallback.Text = text
    fallback:SetScript("OnClick", function()
      if ToggleWorldMap then ToggleWorldMap() end
    end)
    fallback:SetScript("OnEnter", function(self)
      if C_GameRules and C_GameRules.IsGameRuleActive and C_GameRules.IsGameRuleActive(Enum.GameRule.WorldMapDisabled) then
        return
      end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      local pvpType, isSubZonePvP, factionName = C_PvP and C_PvP.GetZonePVPInfo and C_PvP.GetZonePVPInfo()
      if Minimap_SetTooltip then
        Minimap_SetTooltip(pvpType, factionName)
      end
      if MicroButtonTooltipText and WORLDMAP_BUTTON then
        GameTooltip:AddLine(MicroButtonTooltipText(WORLDMAP_BUTTON, "TOGGLEWORLDMAP"))
      elseif WORLDMAP_BUTTON then
        GameTooltip:AddLine(WORLDMAP_BUTTON)
      end
      GameTooltip:Show()
    end)
    fallback:SetScript("OnLeave", function()
      GameTooltip_Hide()
    end)
    titleBarZoneFallbackButton = fallback
  end
  return titleBarZoneFallbackButton
end

--- Refreshes zone text and asks Blizzard to recalculate related minimap state.
local function updateZoneText()
  local fs = _G.MinimapZoneText or (titleBarZoneFallbackButton and titleBarZoneFallbackButton.Text)
  if fs and GetMinimapZoneText then
    fs:SetText(GetMinimapZoneText() or "")
  end
  if Minimap_Update then
    pcall(Minimap_Update)
  end
end

--- Finds a button's existing border texture across template and client-version layouts.
---@param button Button|nil - Button to inspect.
---@return Texture|nil - Existing border texture, if found.
local function findButtonBorder(button)
  if not button then return nil end
  if button.border and button.border.SetAtlas then
    return button.border
  end
  if button.Border and button.Border.SetAtlas then
    return button.Border
  end
  local name = button.GetName and button:GetName()
  if name and _G[name .. "Border"] and _G[name .. "Border"].SetAtlas then
    return _G[name .. "Border"]
  end
  local ok, regions = pcall(function() return { button:GetRegions() } end)
  if ok and regions then
    for _, region in ipairs(regions) do
      if region:IsObjectType("Texture") then
        local tex = region:GetTexture()
        if tex == 136430 or (type(tex) == "string" and tex:find("MiniMap%-TrackingBorder")) then
          return region
        end
      end
    end
  end
  return nil
end

--- Mappy-style button manipulation: save initial anchors, parent, scale, strata, and level.
---@param button Frame - Native or addon button being temporarily managed.
local function saveButtonState(button)
  if button.slackHacksSaved then return end
  local saved = {
    anchors = {},
    parent = button:GetParent(),
    scale = button:GetScale(),
    strata = button:GetFrameStrata(),
    level = button:GetFrameLevel(),
    width = button:GetWidth(),
    height = button:GetHeight(),
  }
  local ok, numPoints = pcall(button.GetNumPoints, button)
  if ok and numPoints then
    for i = 1, numPoints do
      local pOk, point, relativeTo, relativePoint, x, y = pcall(button.GetPoint, button, i)
      if pOk and point then
        saved.anchors[point] = { relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y }
      end
    end
  end

  if isForever() and button == AddonCompartmentFrame then
    saved.compartmentTextures = {}
    for _, texture in ipairs({ button:GetRegions() }) do
      if texture:IsObjectType("Texture") and texture:GetAtlas() == "ui-hud-minimap-addon-indicator" then
        local state = {
          frame = texture,
          width = texture:GetWidth(),
          height = texture:GetHeight(),
          points = {},
        }
        for i = 1, texture:GetNumPoints() do
          table.insert(state.points, { texture:GetPoint(i) })
        end
        table.insert(saved.compartmentTextures, state)
      end
    end
  end

  if button == getZoneTextButton() then
    local fs = (button.GetFontString and button:GetFontString()) or _G.MinimapZoneText
    if fs then
      local fsSaved = {
        frame = fs,
        fontObject = fs:GetFontObject(),
        justifyH = fs:GetJustifyH(),
        points = {},
        textures = {},
      }
      local function saveTextures(frame)
        local regionsOk, regions = pcall(function() return { frame:GetRegions() } end)
        if regionsOk then
          for _, region in ipairs(regions) do
            if region:IsObjectType("Texture") then
              table.insert(fsSaved.textures, {
                frame = region,
                alpha = region:GetAlpha(),
              })
            end
          end
        end
        local childrenOk, children = pcall(function() return { frame:GetChildren() } end)
        if childrenOk then
          for _, child in ipairs(children) do
            saveTextures(child)
          end
        end
      end
      if isForever() then
        saveTextures(button)
      end
      if fs.CanWordWrap then
        fsSaved.wordWrap = fs:CanWordWrap()
      end
      local fsOk, fsNumPoints = pcall(fs.GetNumPoints, fs)
      if fsOk and fsNumPoints then
        for i = 1, fsNumPoints do
          local pOk, point, relativeTo, relativePoint, x, y = pcall(fs.GetPoint, fs, i)
          if pOk and point then
            table.insert(fsSaved.points, { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y })
          end
        end
      end
      saved.fontString = fsSaved
    end
  end

  local border = findButtonBorder(button)
  if border then
    local borderSaved = {
      frame = border,
      texture = border:GetTexture(),
      atlas = border.GetAtlas and border:GetAtlas(),
      shown = border:IsShown(),
      width = border:GetWidth(),
      height = border:GetHeight(),
      points = {},
    }
    local bOk, bNumPoints = pcall(border.GetNumPoints, border)
    if bOk and bNumPoints then
      for i = 1, bNumPoints do
        local pOk, point, relativeTo, relativePoint, x, y = pcall(border.GetPoint, border, i)
        if pOk and point then
          table.insert(borderSaved.points, { point = point, relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y })
        end
      end
    end
    saved.border = borderSaved
  end

  button.slackHacksSaved = saved
end

--- Restores a button and its font/border regions to the exact saved native state.
---@param button Frame - Button previously passed to `saveButtonState`.
local function restoreButtonState(button)
  local saved = button.slackHacksSaved
  if not saved then return end

  if saved.parent then
    button:SetParent(saved.parent)
  end
  if saved.scale then
    button:SetScale(saved.scale)
  end
  if saved.strata then
    button:SetFrameStrata(saved.strata)
  end
  if saved.level then
    button:SetFrameLevel(saved.level)
  end
  if saved.width and saved.width > 0 then
    button:SetWidth(saved.width)
  end
  if saved.height and saved.height > 0 then
    button:SetHeight(saved.height)
  end
  button:ClearAllPoints()
  for point, info in pairs(saved.anchors) do
    if info.relativeTo then
      button:SetPoint(point, info.relativeTo, info.relativePoint, info.x, info.y)
    else
      button:SetPoint(point, info.x, info.y)
    end
  end

  if saved.fontString and saved.fontString.frame then
    local fs = saved.fontString.frame
    fs:ClearAllPoints()
    for _, p in ipairs(saved.fontString.points) do
      if p.relativeTo then
        fs:SetPoint(p.point, p.relativeTo, p.relativePoint, p.x, p.y)
      else
        fs:SetPoint(p.point, p.x, p.y)
      end
    end
    if saved.fontString.fontObject then
      fs:SetFontObject(saved.fontString.fontObject)
    end
    if saved.fontString.justifyH then
      fs:SetJustifyH(saved.fontString.justifyH)
    end
    if saved.fontString.wordWrap ~= nil and fs.SetWordWrap then
      fs:SetWordWrap(saved.fontString.wordWrap)
    end
    for _, texture in ipairs(saved.fontString.textures or {}) do
      texture.frame:SetAlpha(texture.alpha)
    end
  end

  if saved.border then
    local border = saved.border.frame or findButtonBorder(button)
    if border then
      border:ClearAllPoints()
      for _, p in ipairs(saved.border.points) do
        if p.relativeTo then
          border:SetPoint(p.point, p.relativeTo, p.relativePoint, p.x, p.y)
        else
          border:SetPoint(p.point, p.x, p.y)
        end
      end
      if saved.border.width and saved.border.height and saved.border.width > 0 and saved.border.height > 0 then
        border:SetSize(saved.border.width, saved.border.height)
      end
      if saved.border.atlas and saved.border.atlas ~= "" and border.SetAtlas then
        border:SetAtlas(saved.border.atlas)
      elseif saved.border.texture then
        border:SetTexture(saved.border.texture)
      end
      border:SetTexCoord(0, 1, 0, 1)
      if saved.border.shown then
        border:Show()
      else
        border:Hide()
      end
    end
  end

  for _, state in ipairs(saved.compartmentTextures or {}) do
    state.frame:ClearAllPoints()
    state.frame:SetSize(state.width, state.height)
    for _, point in ipairs(state.points) do
      state.frame:SetPoint(unpack(point))
    end
  end

  if button.slackHacksCreatedBorder then
    button.slackHacksCreatedBorder:Hide()
    button.slackHacksCreatedBorder:SetTexture(nil)
    button.slackHacksCreatedBorder = nil
  end

  button.slackHacksSaved = nil
end

--=====================================================================
-- Addon Button Diel Border Reskinning (Forever only)
--=====================================================================

local DIEL_BORDER_ATLAS = "ui-hud-minimap-frame-cycle"

--- Returns an existing border or creates an overlay border for an addon button.
---@param button Button - Addon button to inspect.
---@return Texture|nil - Border texture.
local function getOrCreateButtonBorder(button)
  local border = findButtonBorder(button)
  if border then return border end
  local created = button:CreateTexture(nil, "OVERLAY")
  button.slackHacksCreatedBorder = created
  return created
end

--- Applies Forever's native cycle border art to one addon button.
---@param button Button|nil - Addon button to reskin.
local function applyCycleBorderToAddonButton(button)
  if not button or not isForever() then return end
  saveButtonState(button)
  local border = getOrCreateButtonBorder(button)
  if not border then return end

  if border.SetAtlas then
    border:SetAtlas(DIEL_BORDER_ATLAS)
  end
  border:SetTexCoord(0, 1, 0, 1)

  local btnW = button:GetWidth()
  local size = (btnW and btnW > 10) and btnW or 32

  border:ClearAllPoints()
  border:SetPoint("CENTER", button, "CENTER", 0, 0)
  border:SetSize(size, size)
  border:Show()
end

--- Applies the Forever cycle border to all discovered non-Blizzard buttons.
local function applyAllAddonButtonBorders()
  if not isForever() then return end
  for _, btn in ipairs(addonButtons) do
    if btn and not isBlizzardFrame(btn) then
      applyCycleBorderToAddonButton(btn)
    end
  end
end

--- Restores all discovered addon buttons after temporary border reskinning.
local function restoreAllAddonButtonBorders()
  for _, btn in ipairs(addonButtons) do
    if btn and not isBlizzardFrame(btn) then
      restoreButtonState(btn)
    end
  end
end

--- Chooses the frame that represents the visible square border.
---@return Frame - Border, cluster, or minimap fallback.
local function getSquareBorderTargetFrame()
  if squareBorderFrame and squareBorderFrame:IsShown() and squareBorderFrame:GetWidth() > 0 then
    return squareBorderFrame
  end
  if MinimapCluster and MinimapCluster:GetWidth() > 0 then
    return MinimapCluster
  end
  return _G.Minimap
end

--- Returns the target frame and half-extents used for square-edge positioning.
---@return Frame, number, number - Target, horizontal radius, vertical radius.
local function getSquareBorderDimensions()
  local target = getSquareBorderTargetFrame()
  local tw = target:GetWidth() or 200
  local th = target:GetHeight() or 200
  local radiusX = (tw / 2) + 2
  local radiusY = (th / 2) + 2
  return target, radiusX, radiusY
end

--- Intersects a ray at an angle with a rectangle's edge.
---@param angleDeg number - Angle in degrees.
---@param radiusX number - Horizontal half-extent.
---@param radiusY number - Vertical half-extent.
---@return number, number - Edge-relative x and y offsets.
local function getSquarePositionForAngle(angleDeg, radiusX, radiusY)
  local angleRad = math.rad(angleDeg)
  local cosA = math.cos(angleRad)
  local sinA = math.sin(angleRad)
  local absCos = math.abs(cosA)
  local absSin = math.abs(sinA)
  local dist
  if absCos * radiusY > absSin * radiusX then
    dist = radiusX / (absCos > 0.0001 and absCos or 0.0001)
  else
    dist = radiusY / (absSin > 0.0001 and absSin or 0.0001)
  end
  return cosA * dist, sinA * dist
end

--- Builds the exclusion set used to distinguish native minimap frames from addon buttons.
---@return table - Set keyed by known frames and names.
local function getIgnoreFramesMap()
  local ignore = {
    Minimap = true,
    MinimapBackdrop = true,
    MinimapCluster = true,
    MiniMapPing = true,
    MinimapToggleButton = true,
    MinimapZoneTextButton = true,
    TimeManagerClockButton = true,
    GameTimeFrame = true,
    MiniMapBattlefieldFrame = true,
    MiniMapMeetingStoneFrame = true,
    MiniMapVoiceChatFrame = true,
    FeedbackUIButton = true,
    MiniMapLFGFrame = true,
    QueueStatusButton = true,
    QueueStatusMinimapButton = true,
    QueueStatusButtonIcon = true,
    GuildInstanceDifficulty = true,
    ExpansionLandingPageMinimapButton = true,
    GarrisonLandingPageMinimapButton = true,
    AddonCompartmentFrame = true,
    CT_RASetsFrame = true,
    SlackHacksMinimapSquareBorder = true,
    SlackHacksMinimapTitleBar = true,
    SlackHacksMinimapTitleBarIcons = true,
    SlackHacksMinimapAddonIconsContainer = true,
    SlackHacksMinimapOptionsDialog = true,
    MiniMapMailFrame = true,
    MiniMapCraftingOrderFrame = true,
  }
  for name in pairs(ignore) do
    if _G[name] then ignore[_G[name]] = true end
  end
  if MinimapCluster then
    ignore[MinimapCluster] = true
    if MinimapCluster.ZoneTextButton then ignore[MinimapCluster.ZoneTextButton] = true end
    if MinimapCluster.Tracking then
      ignore[MinimapCluster.Tracking] = true
      if MinimapCluster.Tracking.Button then ignore[MinimapCluster.Tracking.Button] = true end
    end
    if MinimapCluster.DielFrame then ignore[MinimapCluster.DielFrame] = true end
    if MinimapCluster.InstanceDifficulty then ignore[MinimapCluster.InstanceDifficulty] = true end
    if MinimapCluster.BorderTop then ignore[MinimapCluster.BorderTop] = true end
    if MinimapCluster.MinimapContainer then ignore[MinimapCluster.MinimapContainer] = true end
    if MinimapCluster.IndicatorFrame then
      ignore[MinimapCluster.IndicatorFrame] = true
      if MinimapCluster.IndicatorFrame.MailFrame then ignore[MinimapCluster.IndicatorFrame.MailFrame] = true end
      if MinimapCluster.IndicatorFrame.CraftingOrderFrame then ignore[MinimapCluster.IndicatorFrame.CraftingOrderFrame] = true end
    end
    if MinimapCluster.GamepadButtons then ignore[MinimapCluster.GamepadButtons] = true end
  end
  if _G.Minimap then
    ignore[_G.Minimap] = true
    if _G.Minimap.ZoomIn then ignore[_G.Minimap.ZoomIn] = true end
    if _G.Minimap.ZoomOut then ignore[_G.Minimap.ZoomOut] = true end
    if _G.Minimap.ZoomHitArea then ignore[_G.Minimap.ZoomHitArea] = true end
  end
  if squareBorderFrame then ignore[squareBorderFrame] = true end
  if titleBarFrame then ignore[titleBarFrame] = true end
  if titleBarIconRow then ignore[titleBarIconRow] = true end
  if addonIconsContainer then ignore[addonIconsContainer] = true end
  local blizzCoords = getBlizzardPlayerCoords()
  if blizzCoords then ignore[blizzCoords] = true end
  return ignore
end

--- Classifies a frame as Blizzard-owned or one of this module's infrastructure frames.
---@param frame Frame|nil - Candidate frame.
---@return boolean - True when the frame must not be repositioned as an addon button.
isBlizzardFrame = function(frame)
  if not frame then return true end
  local ignore = getIgnoreFramesMap()
  if ignore[frame] then return true end
  local name = frame.GetName and frame:GetName()
  if name and (ignore[name] or name:find("^Minimap") or name:find("^MiniMap") or name:find("^TimeManager") or name:find("^GameTimeFrame")) then
    return true
  end
  return false
end

--- Mappy-style hooks: when Blizzard or third-party addons call SetPoint, ClearAllPoints,
--- SetFrameStrata, or SetFrameLevel while stacked, record their intent into saved state
--- rather than letting them fight or displace the title bar layout.
---@param self Frame - Hooked button.
---@param point string - Anchor point being assigned.
---@param relativeTo Frame|nil - Relative frame.
---@param relativePoint string|nil - Relative anchor point.
---@param x number|nil - Horizontal offset.
---@param y number|nil - Vertical offset.
local function buttonSaveSetPoint(self, point, relativeTo, relativePoint, x, y)
  if not self.slackHacksSaved then return end
  -- SetPoint also accepts (point, x, y) and (point, relativeFrame, x, y).
  if type(relativeTo) == "number" then
    x, y, relativeTo, relativePoint = relativeTo, relativePoint, nil, nil
  elseif type(relativePoint) == "number" then
    x, y, relativePoint = relativePoint, x, nil
  end
  self.slackHacksSaved.anchors[point] = {
    relativeTo = relativeTo, relativePoint = relativePoint, x = x, y = y,
  }

  -- In square mode, if this is an addon button anchored to Minimap, snap to square border
  if not self.isDraggingOnSquareBorder and addonButtonsByFrame[self] then
    local relativeFrame = relativeTo or self.slackHacksSaved.parent
    if type(relativeFrame) == "string" then relativeFrame = _G[relativeFrame] end
    if point == "CENTER" and (relativePoint == nil or relativePoint == "CENTER") and relativeFrame == _G.Minimap
      and type(x) == "number" and type(y) == "number" and (x ~= 0 or y ~= 0) then
      self.slackHacksAngle = math.deg(math.atan2(y, x)) % 360
    end
    positionAddonButtonOnBorder(self)
  end
end

--- Saves an addon's requested parent while retaining the square-border parent.
---@param self Frame - Hooked addon button.
---@param parent Frame - Requested native parent.
local function buttonSaveSetParent(self, parent)
  if not self.slackHacksSaved then return end
  self.slackHacksSaved.parent = parent
  positionAddonButtonOnBorder(self)
end

--- Records that a stacked button has no anchors after ClearAllPoints.
---@param self Frame - Hooked button.
local function buttonSaveClearAllPoints(self)
  if not self.slackHacksSaved then return end
  wipe(self.slackHacksSaved.anchors)
end

--- Records a requested frame strata while a button is temporarily stacked.
---@param self Frame - Hooked button.
---@param strata string - Requested strata.
local function buttonSaveSetFrameStrata(self, strata)
  if not self.slackHacksSaved then return end
  self.slackHacksSaved.strata = strata
  if addonButtonsByFrame[self] then positionAddonButtonOnBorder(self) end
end

--- Records a requested frame level while a button is temporarily stacked.
---@param self Frame - Hooked button.
---@param level number - Requested level.
local function buttonSaveSetFrameLevel(self, level)
  if not self.slackHacksSaved then return end
  self.slackHacksSaved.level = level
  if addonButtonsByFrame[self] then positionAddonButtonOnBorder(self) end
end

--- Coalesces repeated layout requests into one next-tick title-bar rebuild.
-- Deferral avoids rebuilding while Blizzard is still processing a show/hide cascade and gives pooled
-- minimap buttons time to settle their native visibility first.
local function scheduleTitleBarLayout()
  if layoutPending then return end
  layoutPending = true
  C_Timer.After(0, function()
    layoutPending = false
    if applyTitleBarLayout then applyTitleBarLayout() end
  end)
end

--- Requests a title-bar rebuild when a managed button changes visibility.
local function onButtonVisibilityChanged()
  if settings().shape == "square" then
    scheduleTitleBarLayout()
  end
end

--- Installs or removes the temporary SetPoint/level hooks used by Mappy-style stacking.
---@param button Frame - Button whose native layout must be preserved.
---@param enable boolean - Whether custom stacking is active.
local function enableButtonStacking(button, enable)
  if enable then
    if not button.slackHacksRealSetPoint then
      saveButtonState(button)

      button.slackHacksRealSetPoint = button.SetPoint
      button.slackHacksRealClearAllPoints = button.ClearAllPoints
      button.slackHacksRealSetFrameStrata = button.SetFrameStrata
      button.slackHacksRealSetFrameLevel = button.SetFrameLevel

      button.SetPoint = buttonSaveSetPoint
      button.ClearAllPoints = buttonSaveClearAllPoints
      button.SetFrameStrata = buttonSaveSetFrameStrata
      button.SetFrameLevel = buttonSaveSetFrameLevel
      if addonButtonsByFrame[button] then
        button.slackHacksRealSetParent = button.SetParent
        button.SetParent = buttonSaveSetParent
      end

      if not button.slackHacksHooksInstalled then
        button:HookScript("OnHide", onButtonVisibilityChanged)
        button:HookScript("OnShow", onButtonVisibilityChanged)
        button.slackHacksHooksInstalled = true
      end
    end
    button.slackHacksStackingActive = true
  else
    if button.slackHacksRealSetPoint then
      button.SetPoint = button.slackHacksRealSetPoint
      button.ClearAllPoints = button.slackHacksRealClearAllPoints
      button.SetFrameStrata = button.slackHacksRealSetFrameStrata
      button.SetFrameLevel = button.slackHacksRealSetFrameLevel

      button.slackHacksRealSetPoint = nil
      button.slackHacksRealClearAllPoints = nil
      button.slackHacksRealSetFrameStrata = nil
      button.slackHacksRealSetFrameLevel = nil
      button.slackHacksStackingActive = false
      button.isDraggingOnSquareBorder = nil
      button.slackHacksAngle = nil
      if button.slackHacksRealSetParent then
        button.SetParent = button.slackHacksRealSetParent
        button.slackHacksRealSetParent = nil
      end

      restoreButtonState(button)
    end
  end
end

--- Registers a native or fallback button once and hooks its hover lifecycle.
---@param button Frame|nil - Button to register.
local function registerButton(button)
  if not button or registeredButtonsByFrame[button] then return end
  registeredButtonsByFrame[button] = true
  table.insert(registeredButtons, button)
  if not button.slackHacksHooksInstalled then
    button:HookScript("OnHide", onButtonVisibilityChanged)
    button:HookScript("OnShow", onButtonVisibilityChanged)
    button.slackHacksHooksInstalled = true
  end
  hookHoverFrame(button)
end

--- Registers an addon-owned button in the discovered-button collections.
---@param button Frame|nil - Addon minimap button.
local function registerAddonButton(button)
  if not button or addonButtonsByFrame[button] then return end
  addonButtonsByFrame[button] = true
  table.insert(addonButtons, button)
  registerButton(button)
end

--- Derives a readable label from a data object, global name, or fallback.
---@param button Frame - Addon button.
---@return string - Display label.
local function getAddonButtonDisplayName(button)
  if button.dataObject and type(button.dataObject.label) == "string" and button.dataObject.label ~= "" then
    return button.dataObject.label
  end
  if button.dataObject and type(button.dataObject.text) == "string" and button.dataObject.text ~= "" then
    return button.dataObject.text
  end
  local name = button.GetName and button:GetName()
  if name and type(name) == "string" and name ~= "" then
    local clean = name:gsub("^LibDBIcon%d*_", ""):gsub("^MiniMap", ""):gsub("Button$", ""):gsub("Frame$", ""):gsub("_", " ")
    if clean ~= "" then
      return clean
    end
    return name
  end
  return "Addon"
end

--- Resolves an addon button's icon texture across LibDBIcon and legacy frame shapes.
---@param button Frame - Addon button.
---@return any - Texture path, file ID, or fallback icon ID.
local function getAddonButtonIcon(button)
  if button.icon and button.icon.GetTexture and button.icon:GetTexture() then
    return button.icon:GetTexture()
  end
  if button.dataObject and button.dataObject.icon then
    return button.dataObject.icon
  end
  local name = button.GetName and button:GetName()
  if name and _G[name .. "Icon"] and _G[name .. "Icon"].GetTexture then
    local tex = _G[name .. "Icon"]:GetTexture()
    if tex then return tex end
  end
  local ok, regions = pcall(function() return { button:GetRegions() } end)
  if ok and regions then
    for _, r in ipairs(regions) do
      if r:IsObjectType("Texture") and r ~= button.slackHacksCreatedBorder then
        local tex = r:GetTexture()
        if tex and tex ~= 136430 and tex ~= 136467 then return tex end
      end
    end
  end
  return 134400
end

--- Normalizes a compartment label for comparison without display formatting or a trailing version.
---@param name string|nil - Addon or button label.
---@return string|nil - Case-insensitive label, or nil when unavailable.
local function normalizeAddonName(name)
  if type(name) ~= "string" or name == "" then return nil end
  if C_StringUtil and C_StringUtil.StripHyperlinks then
    name = C_StringUtil.StripHyperlinks(name)
  end
  name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  -- Some broker labels append a version while the native compartment uses the addon title.
  name = name:gsub("%s+v%d[%d%.]*$", "")
  if name == "" then return nil end
  return name
end

--- Checks existing compartment labels against a button's data-object and library names.
---@param button Frame - Addon minimap button.
---@return boolean - Whether an existing entry already represents the button.
local function hasAddonCompartmentEntry(button)
  local names = {}
  --- Adds a usable comparison label.
  ---@param name string|nil - Candidate label.
  local function addName(name)
    name = normalizeAddonName(name)
    if name then names[name] = true end
  end
  addName(getAddonButtonDisplayName(button))
  if button.dataObject then
    addName(button.dataObject.label)
    addName(button.dataObject.text)
  end
  local frameName = button.GetName and button:GetName()
  if frameName then
    local addonName = frameName:match("^LibDBIcon%d*_(.+)$")
    addName(addonName)
    if addonName and C_AddOns and C_AddOns.GetAddOnInfo then
      local _, title = C_AddOns.GetAddOnInfo(addonName)
      addName(title)
    end
  end
  for _, entry in ipairs(AddonCompartmentFrame.registeredAddons) do
    local name = normalizeAddonName(entry.text)
    if name and names[name] then return true end
  end
  return false
end

--- Removes synthetic SlackHacks entries from Blizzard's Addon Compartment.
local function clearAddonCompartmentEntries()
  if not (AddonCompartmentFrame and AddonCompartmentFrame.registeredAddons) then return end
  local changed = false
  for i = #AddonCompartmentFrame.registeredAddons, 1, -1 do
    local entry = AddonCompartmentFrame.registeredAddons[i]
    if entry and entry.isSlackHacks then
      table.remove(AddonCompartmentFrame.registeredAddons, i)
      changed = true
    end
  end
  if changed and AddonCompartmentFrame.UpdateDisplay then
    AddonCompartmentFrame:UpdateDisplay()
  end
end

--- Makes Addon Compartment text match the neighboring clock or restores its original font.
---@param matchClock boolean|nil - Match clock proportions when true; restore when false/nil.
local function applyAddonCompartmentFontSize(matchClock)
  if not AddonCompartmentFrame then return end
  local fs = AddonCompartmentFrame.Text
    or (AddonCompartmentFrame.GetFontString and AddonCompartmentFrame:GetFontString())
  if not fs then
    local ok, regions = pcall(function() return { AddonCompartmentFrame:GetRegions() } end)
    if ok and regions then
      for _, r in ipairs(regions) do
        if r:IsObjectType("FontString") then
          fs = r
          break
        end
      end
    end
  end
  if not fs or not fs.GetFont or not fs.SetFont then return end

  if not AddonCompartmentFrame.slackHacksOrigFont then
    local fontFile, fontHeight, fontFlags = fs:GetFont()
    if fontHeight and fontHeight > 0 then
      AddonCompartmentFrame.slackHacksOrigFont = {
        fontFile = fontFile,
        fontHeight = fontHeight,
        fontFlags = fontFlags,
      }
    end
  end

  local orig = AddonCompartmentFrame.slackHacksOrigFont
  if not orig then return end

  if matchClock then
    local targetHeight = orig.fontHeight
    local clockFs = (TimeManagerClockButton and TimeManagerClockButton.GetFontString and TimeManagerClockButton:GetFontString())
      or (TimeManagerClockButton and TimeManagerClockButton.Text)
    if not clockFs and TimeManagerClockButton then
      local ok, regions = pcall(function() return { TimeManagerClockButton:GetRegions() } end)
      if ok and regions then
        for _, r in ipairs(regions) do
          if r:IsObjectType("FontString") then
            clockFs = r
            break
          end
        end
      end
    end

    if clockFs and clockFs.GetFont then
      local _, clockHeight = clockFs:GetFont()
      if clockHeight and clockHeight > 0 then
        -- Scale by relative frame scales (clock scale / compartment scale) so effective rendered size matches
        local clockEffectiveScale = TITLE_BAR_CLOCK_SCALE / TITLE_BAR_CALENDAR_TRACKING_SCALE
        targetHeight = math.floor(clockHeight * clockEffectiveScale + 0.5) + 2
      else
        targetHeight = targetHeight + 2
      end
    else
      targetHeight = targetHeight + 2
    end

    fs:SetFont(orig.fontFile, targetHeight, orig.fontFlags)
  else
    fs:SetFont(orig.fontFile, orig.fontHeight, orig.fontFlags)
  end
end

--- Mirrors discovered addon buttons into Addon Compartment when configured.
-- Entries invoke the original button scripts rather than reparenting the buttons, preserving native
-- ancestry and avoiding taint in Blizzard's click handlers.
local function syncAddonCompartmentEntries()
  if not (AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon and AddonCompartmentFrame.registeredAddons) then return end
  clearAddonCompartmentEntries()

  if not settings().addonsInCompartment then
    return
  end

  for _, btn in ipairs(addonButtons) do
    if not isBlizzardFrame(btn) and not hasAddonCompartmentEntry(btn) then
      local displayName = getAddonButtonDisplayName(btn)
      local iconTex = getAddonButtonIcon(btn)
      local entry = {
        text = displayName,
        icon = iconTex,
        notCheckable = true,
        registerForAnyClick = true,
        isSlackHacks = true,
        sourceButton = btn,
        func = function(menuBtn, menuInputData, menu)
          local mouseBtn = (menuInputData and menuInputData.buttonName) or "LeftButton"
          local script = btn:GetScript("OnClick")
          if script then
            script(btn, mouseBtn, false)
          elseif btn.Click then
            btn:Click(mouseBtn)
          end
        end,
        funcOnEnter = function(menuBtn, menuInputData, menu)
          local script = btn:GetScript("OnEnter")
          if script then
            script(btn)
          end
        end,
        funcOnLeave = function(menuBtn, menuInputData, menu)
          local script = btn:GetScript("OnLeave")
          if script then
            script(btn)
          else
            GameTooltip_Hide()
          end
        end,
      }
      AddonCompartmentFrame:RegisterAddon(entry)
    end
  end
  if AddonCompartmentFrame.UpdateDisplay then
    AddonCompartmentFrame:UpdateDisplay()
  end
end

--- Uses the addon's current saved angle before cached placement or the button's current center.
---@param button Frame - Addon button.
---@return number - Position angle in degrees.
local function getButtonAngle(button)
  if button.db and button.db.minimapPos then
    return button.db.minimapPos
  end
  if button.minimapPos then
    return button.minimapPos
  end
  if button.slackHacksAngle then
    return button.slackHacksAngle
  end
  local bx, by = button:GetCenter()
  local target = (settings().shape == "square" and getSquareBorderTargetFrame()) or _G.Minimap
  local mx, my = target:GetCenter()
  if bx and by and mx and my then
    local relativeScale = button:GetEffectiveScale() / target:GetEffectiveScale()
    bx, by = bx * relativeScale, by * relativeScale
    return math.deg(math.atan2(by - my, bx - mx)) % 360
  end
  return 225
end

--- Updates a dragged addon button's angle and clamps it to the square border edge.
---@param self Frame - Dragged addon button.
local function onAddonButtonDragUpdate(self)
  if not self.isDraggingOnSquareBorder or not isModuleEnabled()
    or settings().shape ~= "square" or settings().addonsInCompartment then return end
  local target = getSquareBorderTargetFrame()
  local mx, my = target:GetCenter()
  local px, py = GetCursorPosition()
  local scale = target:GetEffectiveScale()
  px, py = px / scale, py / scale
  local angle = math.deg(math.atan2(py - my, px - mx)) % 360
  if self.db then
    self.db.minimapPos = angle
  end
  self.minimapPos = angle
  self.slackHacksAngle = angle

  positionAddonButtonOnBorder(self)
end

-- The per-frame cursor tracking lives on our own frame: LibDBIcon (and similar addons) call
-- SetScript("OnUpdate") on the button when a drag starts and stops, which discards hooks on it.
local dragDriver

--- Ends square-border dragging while leaving the addon's own update cleanup intact.
---@param self Frame - Dragged addon button.
local function onAddonButtonDragStop(self)
  if not self.isDraggingOnSquareBorder then return end
  -- The addon's updater may have saved a round-map angle last, so take the border angle once more.
  onAddonButtonDragUpdate(self)
  self.isDraggingOnSquareBorder = nil
  dragDriver:SetScript("OnUpdate", nil)
  positionAddonButtonOnBorder(self)
  if self.UnlockHighlight then self:UnlockHighlight() end
end

--- Begins square-border dragging without replacing the button's click behavior.
---@param self Frame - Dragged addon button.
local function onAddonButtonDragStart(self)
  if not self.slackHacksStackingActive or not isModuleEnabled()
    or settings().shape ~= "square" or settings().addonsInCompartment then return end
  self.isDraggingOnSquareBorder = true
  if self.LockHighlight then self:LockHighlight() end
  positionAddonButtonOnBorder(self)
  if GameTooltip then GameTooltip:Hide() end

  dragDriver = dragDriver or CreateFrame("Frame")
  --- Follows the cursor until the drag ends, is cancelled, or the button is hidden.
  ---@param driver Frame - Frame owning the temporary update script.
  dragDriver:SetScript("OnUpdate", function(driver)
    if not self.isDraggingOnSquareBorder then
      driver:SetScript("OnUpdate", nil)
    elseif not self:IsVisible() then
      -- Hidden frames might never receive OnDragStop.
      onAddonButtonDragStop(self)
    else
      onAddonButtonDragUpdate(self)
    end
  end)
end

--- Adds drag hooks to an addon button once.
---@param button Frame - Addon button to make draggable.
local function enableAddonButtonDragging(button)
  if not button.slackHacksDragHooked then
    button.slackHacksDragHooked = true
    button:RegisterForDrag("LeftButton")
    button:HookScript("OnDragStart", onAddonButtonDragStart)
    button:HookScript("OnDragStop", onAddonButtonDragStop)
  end
end

--- Calls the saved native SetFrameStrata when stacking hooks are active.
---@param frame Frame - Frame being adjusted.
---@param strata string - Desired frame strata.
setFrameStrataSafe = function(frame, strata)
  if frame.slackHacksRealSetFrameStrata then
    frame.slackHacksRealSetFrameStrata(frame, strata)
  else
    frame:SetFrameStrata(strata)
  end
end

--- Mappy's recursive frame level setter: ensures child icons/textures shift frame level
--- along with the button so no child elements draw behind the nine-slice border (level 500).
---@param frame Frame - Frame and descendants to raise.
---@param level number - Target frame level.
setFrameLevelRecursive = function(frame, level)
  local oldLevel = frame:GetFrameLevel()
  local offset = level - oldLevel

  if frame.slackHacksRealSetFrameLevel then
    frame.slackHacksRealSetFrameLevel(frame, level)
  else
    frame:SetFrameLevel(level)
  end

  local ok, children = pcall(function() return { frame:GetChildren() } end)
  if ok and children then
    for _, child in ipairs(children) do
      local childLevel = child:GetFrameLevel() + offset
      childLevel = math.max(level + 1, childLevel)
      setFrameLevelRecursive(child, childLevel)
    end
  end
end

--- Places a managed addon button on the square edge above the border and its child textures.
---@param button Frame - Addon minimap button.
positionAddonButtonOnBorder = function(button)
  if not isModuleEnabled() or settings().shape ~= "square" or settings().addonsInCompartment
    or not button.slackHacksRealSetPoint or not button.slackHacksRealSetParent then return end
  local target, radiusX, radiusY = getSquareBorderDimensions()
  if button:GetParent() ~= target then
    button.slackHacksRealSetParent(button, target)
  end
  local angle = getButtonAngle(button)
  button.slackHacksAngle = angle
  local x, y = getSquarePositionForAngle(angle, radiusX, radiusY)
  -- SetPoint offsets use the button's scale; convert the border's coordinates for scaled icons.
  local offsetScale = target:GetEffectiveScale() / button:GetEffectiveScale()
  button.slackHacksRealClearAllPoints(button)
  button.slackHacksRealSetPoint(button, "CENTER", target, "CENTER", x * offsetScale, y * offsetScale)
  local strata = target:GetFrameStrata()
  if strata ~= "FULLSCREEN" and strata ~= "FULLSCREEN_DIALOG" and strata ~= "TOOLTIP" then
    strata = "DIALOG"
  end
  setFrameStrataSafe(button, strata)
  setFrameLevelRecursive(button, math.max(525, target:GetFrameLevel() + 10))
  if button.Raise then button:Raise() end
end

--- Lays out visible addon buttons around the square edge, or folds them into Addon Compartment.
local function layoutAddonButtonsOnBorder()
  if settings().shape ~= "square" then return end

  if settings().addonsInCompartment then
    return
  end

  for _, button in ipairs(addonButtons) do
    if button and not isBlizzardFrame(button) then
      local shouldShow = button:IsShown()
      if button.db and button.db.hide ~= nil then
        shouldShow = not button.db.hide
      end
      if shouldShow and not compartmentHiddenButtons[button] then
        saveButtonState(button)
        enableButtonStacking(button, true)
        enableAddonButtonDragging(button)

        positionAddonButtonOnBorder(button)
        button:Show()
      end
    end
  end
end

--- Restores only buttons hidden by the compartment feature, respecting current addon preferences.
local function restoreCompartmentButtons()
  if InCombatLockdown() then return end
  for btn in pairs(compartmentHiddenButtons) do
    compartmentHiddenButtons[btn] = nil
    if not (btn.db and btn.db.hide) then
      btn:Show()
    end
  end
end

--- Synchronizes compartment entries and button visibility for either minimap shape.
local function applyAddonCompartment()
  syncAddonCompartmentEntries()
  if InCombatLockdown() then return end
  local fold = settings().addonsInCompartment
    and AddonCompartmentFrame and AddonCompartmentFrame.RegisterAddon and AddonCompartmentFrame.registeredAddons
  if not fold then
    restoreCompartmentButtons()
    return
  end
  for _, btn in ipairs(addonButtons) do
    if not isBlizzardFrame(btn) and btn:IsShown() then
      compartmentHiddenButtons[btn] = true
      btn:Hide()
    end
  end
end

--- Reschedules mirroring when another addon registers a native compartment entry.
---@param frame Frame - Addon Compartment frame.
---@param entry table - Newly registered entry.
local function onCompartmentAddonRegistered(frame, entry)
  if isModuleEnabled() and settings().addonsInCompartment and entry and not entry.isSlackHacks then
    scheduleTitleBarLayout()
  end
end

--- Reschedules mirroring after Blizzard registers entries from addon metadata.
local function onCompartmentAddonsRegistered()
  if isModuleEnabled() and settings().addonsInCompartment then
    scheduleTitleBarLayout()
  end
end

--- Restores folded buttons after combat if the feature remains disabled.
---@param frame Frame - One-shot event frame.
local function onCompartmentRestoreAfterCombat(frame)
  frame:UnregisterEvent("PLAYER_REGEN_ENABLED")
  if not isModuleEnabled() or not settings().addonsInCompartment then
    restoreCompartmentButtons()
  end
end

--- Removes all temporary stacking, hover, border, and compartment state before native layout resumes.
-- The discovered addon list intentionally survives this cleanup: round mode still uses it for hover
-- fading and compartment mirroring.
disableAllStacking = function()
  -- These were only ever faded via SetAlpha while hidden-until-hover in square mode (never SetShown),
  -- so just restore full opacity before handing them back to Blizzard's own show/hide logic.
  for _, btn in ipairs(hoverContainerButtons) do
    if btn then btn:SetAlpha(1) end
  end
  wipe(hoverContainerButtons)

  local diff = getInstanceDifficultyButton()
  local zoneButton = getZoneTextButton()

  -- Native anchors can point back to buttons that depend on them in the square layout.
  -- Detach every managed button first so restoring one cannot create a temporary cycle.
  for _, button in ipairs(registeredButtons) do
    if button.slackHacksRealClearAllPoints then
      button.slackHacksRealClearAllPoints(button)
    end
  end
  if diff and not registeredButtonsByFrame[diff] and diff.slackHacksRealClearAllPoints then
    diff.slackHacksRealClearAllPoints(diff)
  end
  if zoneButton and not registeredButtonsByFrame[zoneButton] and zoneButton.slackHacksRealClearAllPoints then
    zoneButton.slackHacksRealClearAllPoints(zoneButton)
  end

  for _, button in ipairs(registeredButtons) do
    enableButtonStacking(button, false)
  end
  wipe(registeredButtons)
  wipe(registeredButtonsByFrame)
  -- Deliberately NOT wiping addonButtons/addonButtonsByFrame here -- round mode still needs the
  -- discovered list for "Show Addon Icons on Hover"/"Move Addon Icons to Addon Compartment".

  if diff then enableButtonStacking(diff, false) end

  clearAddonCompartmentEntries()
  applyBlizzardIconBorders(false)

  if zoneButton then
    enableButtonStacking(zoneButton, false)
  end
  if titleBarZoneFallbackButton then
    titleBarZoneFallbackButton:Hide()
  end
  if addonIconsContainer then
    addonIconsContainer:Hide()
  end
  cancelHoverLeaveCheck()
end

--- Discovers visible addon minimap buttons from LibDBIcon, direct children, and known legacy names.
---@return table - Unique addon button frames.
local function getExistingAddonButtons()
  local buttons = {}
  local seen = {}

  -- 1. LibDBIcon-1.0 registered buttons (covers almost 100% of modern addons)
  local ldbi = LibStub and LibStub("LibDBIcon-1.0", true)
  if ldbi and ldbi.objects then
    for name, button in pairs(ldbi.objects) do
      if button and not seen[button] and not isBlizzardFrame(button) then
        local shown = button:IsShown()
        if button.db and button.db.hide ~= nil and not compartmentHiddenButtons[button] then
          shown = not button.db.hide
        end
        if shown or compartmentHiddenButtons[button] then
          table.insert(buttons, button)
          seen[button] = true
        end
      end
    end
  end

  -- 2. Direct children of Minimap that are buttons, shown, and not Blizzard.
  -- IMPORTANT: quest POI icons and gathering-node ("Find Herbs"/"Find Minerals") vignette icons are also
  -- pooled Button-type frames parented directly to Minimap, but unlike real addon minimap buttons they are
  -- anonymous (no global name, since they come from a CreateFramePool and are reused/repositioned every
  -- refresh) -- require a real name (and a plausible icon-button size) so we never hijack SetPoint/parent
  -- on Blizzard's own native quest/node icons.
  if _G.Minimap and _G.Minimap.GetChildren then
    local ok, children = pcall(function() return { _G.Minimap:GetChildren() } end)
    if ok and children then
      for _, child in ipairs(children) do
        if child and not seen[child] and not isBlizzardFrame(child) and child:IsShown() then
          local okType, objType = pcall(child.GetObjectType, child)
          local name = child.GetName and child:GetName()
          local w = child.GetWidth and child:GetWidth() or 0
          local h = child.GetHeight and child:GetHeight() or 0
          if okType and objType == "Button" and name and w >= 14 and w <= 64 and h >= 14 and h <= 64 then
            table.insert(buttons, child)
            seen[child] = true
          end
        end
      end
    end
  end

  -- 3. Specific known legacy addon buttons (only if shown)
  local knownLegacy = { "CT_RASets_Button", "MBB_MinimapButtonFrame", "WIM3MinimapButton" }
  for _, name in ipairs(knownLegacy) do
    local btn = _G[name]
    if btn and not seen[btn] and not isBlizzardFrame(btn) and btn:IsShown() then
      table.insert(buttons, btn)
      seen[btn] = true
    end
  end

  -- Hidden buttons are absent from ordinary child scans but must remain registered until restored.
  for button in pairs(compartmentHiddenButtons) do
    if not seen[button] then
      table.insert(buttons, button)
      seen[button] = true
    end
  end

  -- Reparented legacy icons are no longer Minimap children; keep their layout hooks registered.
  for _, button in ipairs(addonButtons) do
    if not seen[button] and button.slackHacksStackingActive then
      table.insert(buttons, button)
      seen[button] = true
    end
  end

  return buttons
end

--- Refreshes the discovered addon-button registry and applies Forever border art when relevant.
local function discoverAddonButtons()
  local found = getExistingAddonButtons()
  wipe(addonButtons)
  wipe(addonButtonsByFrame)
  for _, btn in ipairs(found) do
    registerAddonButton(btn)
    if isForever() then
      applyCycleBorderToAddonButton(btn)
    end
  end
end

--- Computes whether a managed button should be visible under current settings and client state.
---@param button Frame - Candidate minimap button.
---@return boolean - Desired visibility.
isButtonShown = function(button)
  if not button then return false end
  local mail = getMailButton()
  local crafting = getCraftingOrderButton()
  local diff = getInstanceDifficultyButton()
  local landingPage = getExpansionLandingPageButton()

  if settings().shape == "square" then
    if button == mail then
      return HasNewMail and HasNewMail() and button:IsShown()
    end
    if button == crafting then
      if not isRetail() then return false end
      return (crafting.countInfos and #crafting.countInfos > 0) and button:IsShown()
    end
    if button == diff then
      return settings().showInstanceDifficulty and true or false
    end
    if button == landingPage then
      return settings().showExpansionLandingPage and isExpansionLandingPageAvailable()
    end
    if button == TimeManagerClockButton then
      return settings().showClock and true or false
    end
    if button == GameTimeFrame then
      return settings().showCalendar and true or false
    end
    if button == (MinimapCluster and MinimapCluster.Tracking) then
      return settings().showTracking and true or false
    end
    if button == AddonCompartmentFrame then
      return settings().showAddonCompartment and true or false
    end
  end

  if not isRetail() and (button == crafting or button == landingPage) then
    return false
  end

  return button:IsShown()
end

--- Positions the instance-difficulty button below the square title bar.
local function layoutCornerIcons()
  local mm = settings()
  local isSquare = (mm.shape == "square")

  local diff = getInstanceDifficultyButton()
  if diff then
    if isSquare then
      registerButton(diff)
      enableButtonStacking(diff, true)
      diff:SetParent(MinimapCluster or _G.Minimap)
      diff:SetScale(TITLE_BAR_ICON_SCALE)
      setFrameStrataSafe(diff, "DIALOG")
      setFrameLevelRecursive(diff, 525)
      if diff.Raise then diff:Raise() end
      diff.slackHacksRealClearAllPoints(diff)
      -- Anchored below the title bar (which overlaps the top strip of the map texture in square mode),
      -- not the full _G.Minimap frame rect, so it lands on the visible map surface instead of the bar.
      diff.slackHacksRealSetPoint(diff, "TOPRIGHT", titleBarFrame, "BOTTOMRIGHT", 4, -4)

      -- Not part of the hidden-until-hover group -- always visible unless the user hides it via
      -- the "Show Instance Difficulty" option (native Blizzard visibility/content is otherwise trusted).
      setShownSafely(diff, mm.showInstanceDifficulty)
      diff:SetAlpha(1)
    else
      enableButtonStacking(diff, false)
    end
  end
end

--- Restores native frame dimensions and removes Forever's compartment texture insets for title-bar layout.
---@param button Frame - Title-bar button being laid out.
local function matchTrackingButtonSize(button)
  if not isForever() or (button ~= GameTimeFrame and button ~= AddonCompartmentFrame) then return end
  local saved = button.slackHacksSaved
  if saved and saved.width and saved.height then
    button:SetSize(saved.width, saved.height)
  end
  for _, state in ipairs((saved and saved.compartmentTextures) or {}) do
    state.frame:ClearAllPoints()
    state.frame:SetAllPoints(button)
  end
end

--- Returns the scaled width and scale used for a title-bar button.
---@param button Frame - Button to size.
---@return number, number - Rendered width and scale.
local function getButtonScaledWidth(button)
  local scale = TITLE_BAR_ICON_SCALE
  local btnW = button:GetWidth()
  local nativeWidth = btnW and btnW > 0 and btnW or 32
  if button == TimeManagerClockButton then
    scale = TITLE_BAR_CLOCK_SCALE
  elseif button == getExpansionLandingPageButton() then
    scale = TITLE_BAR_EXPANSION_LANDING_PAGE_SCALE
  elseif button == AddonCompartmentFrame then
    scale = TITLE_BAR_CALENDAR_TRACKING_SCALE
      + (isForever() and 0 or TITLE_BAR_ADDON_COMPARTMENT_SIZE_DELTA / nativeWidth)
  elseif button == GameTimeFrame or button == (MinimapCluster and MinimapCluster.Tracking) then
    scale = TITLE_BAR_CALENDAR_TRACKING_SCALE
  end
  if isForever() and (button == GameTimeFrame or button == AddonCompartmentFrame) then
    local tracking = MinimapCluster and MinimapCluster.Tracking and MinimapCluster.Tracking.Button
    local height = button:GetHeight()
    if tracking and height > 0 then
      scale = tracking:GetHeight() * tracking:GetScale() * TITLE_BAR_CALENDAR_TRACKING_SCALE / height
    end
    if button == AddonCompartmentFrame and height > 0 then
      scale = scale + (TITLE_BAR_ADDON_COMPARTMENT_SIZE_DELTA + 1) / height
    end
  end
  if isRetail() and button == getMailButton() then
    local tracking = MinimapCluster and MinimapCluster.Tracking and MinimapCluster.Tracking.Button
    local parentScale = (MinimapCluster or _G.Minimap):GetEffectiveScale()
    local mailHeight = button.slackHacksSaved and button.slackHacksSaved.height or button:GetHeight()
    if tracking and mailHeight > 0 and parentScale > 0 then
      -- Compare rendered heights, since tracking inherits its wrapper's scale while mail does not.
      scale = tracking:GetHeight() * tracking:GetEffectiveScale() / (mailHeight * parentScale)
    end
  end
  if button == TimeManagerClockButton and button.slackHacksSaved and button.slackHacksSaved.width then
    btnW = math.max(10, button.slackHacksSaved.width + TITLE_BAR_CLOCK_WIDTH_DELTA)
  end
  if isForever() and button == AddonCompartmentFrame then
    local tracking = MinimapCluster and MinimapCluster.Tracking and MinimapCluster.Tracking.Button
    if tracking then
      button:SetHeight(tracking:GetHeight() * tracking:GetScale() * TITLE_BAR_CALENDAR_TRACKING_SCALE / scale)
    end
    -- Compensate for transparent atlas margins without changing the clickable frame or row spacing.
    for _, state in ipairs((button.slackHacksSaved and button.slackHacksSaved.compartmentTextures) or {}) do
      state.frame:ClearAllPoints()
      state.frame:SetPoint("TOPLEFT", button, "TOPLEFT", -1 / scale, 1 / scale)
      state.frame:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 1 / scale, -1 / scale)
    end
  end
  return (btnW and btnW > 0 and btnW or 32) * scale, scale
end

--- Returns the small vertical adjustment needed for a title-bar button.
---@param button Frame - Button to position.
---@return number - Y offset in title-bar coordinates.
local function getButtonYOffset(button)
  if button == TimeManagerClockButton then
    return TITLE_BAR_CLOCK_Y_OFFSET
  end

  local yOffset = 0
  if isForever() and (button == GameTimeFrame or button == AddonCompartmentFrame
      or button == (MinimapCluster and MinimapCluster.Tracking)) then
    yOffset = TITLE_BAR_TRACKING_Y_OFFSET - 1
    if button == AddonCompartmentFrame then
      yOffset = yOffset - 0.5
    end
  elseif button == GameTimeFrame then
    yOffset = TITLE_BAR_CALENDAR_Y_OFFSET + TITLE_BAR_RETAIL_CALENDAR_Y_OFFSET
  elseif button == (MinimapCluster and MinimapCluster.Tracking) then
    yOffset = TITLE_BAR_TRACKING_Y_OFFSET
  elseif button == AddonCompartmentFrame then
    yOffset = TITLE_BAR_ADDON_COMPARTMENT_Y_OFFSET
  elseif button == getMailButton() then
    yOffset = TITLE_BAR_RETAIL_MAIL_Y_OFFSET
  end
  return yOffset + TITLE_BAR_ICON_Y_OFFSET
end

--- Converts Forever's absolute row offsets into offsets relative to the preceding scaled button.
---@param button Frame - Button being positioned.
---@param previous Frame|nil - Previous button in the same row.
---@return number - Relative Y offset in the button's coordinates.
local function getButtonAnchorYOffset(button, previous)
  local yOffset = getButtonYOffset(button)
  if isForever() then
    if previous then
      yOffset = yOffset - getButtonYOffset(previous)
    end
    yOffset = yOffset / button:GetScale()
  end
  return yOffset
end

--- Builds the list of buttons for the permanent title bar flow.
--- Right-to-left layout order: Clock, Mail, Crafting Orders, standard icons (if not hover-only),
--- and Addon Compartment / Expansion Landing Page (if not hover-only).
---@return table - Buttons in right-to-left flow order.
local function getTitleBarFlowButtons()
  local mm = settings()
  local list = {}

  -- 1. Clock (rightmost)
  if mm.showClock and TimeManagerClockButton then
    table.insert(list, TimeManagerClockButton)
  end

  -- 2. Mail (left of Clock, only shown when mail exists)
  local mail = getMailButton()
  if mail then
    table.insert(list, mail)
  end

  -- 3. Crafting Orders (left of Mail, only shown when orders exist)
  local crafting = getCraftingOrderButton()
  if crafting then
    table.insert(list, crafting)
  end

  if not mm.showIconsOnHover then
    if mm.showCalendar and GameTimeFrame then
      table.insert(list, GameTimeFrame)
    end
    if mm.showTracking and MinimapCluster and MinimapCluster.Tracking then
      table.insert(list, MinimapCluster.Tracking)
    end
    if mm.showAddonCompartment and AddonCompartmentFrame then
      table.insert(list, AddonCompartmentFrame)
    end
  end

  return list
end

--- Builds the hover-only flow, keeping the expansion button at the far-left edge.
---@return table - Buttons in right-to-left hover order.
local function getHoverButtons()
  local mm = settings()
  local list = {}

  if mm.showIconsOnHover then
    if mm.showCalendar and GameTimeFrame then
      table.insert(list, GameTimeFrame)
    end
    if mm.showTracking and MinimapCluster and MinimapCluster.Tracking then
      table.insert(list, MinimapCluster.Tracking)
    end
    -- Second from the left, right after the Expansion Landing Page icon appended below -- it's a Blizzard
    -- icon, not a 3rd-party addon icon, so it's governed by showIconsOnHover like Calendar/Tracking.
    if mm.showAddonCompartment and AddonCompartmentFrame then
      table.insert(list, AddonCompartmentFrame)
    end
  end

  -- Keep the expansion button in the hover container even when Blizzard icons are otherwise persistent.
  -- Appending it last makes it the far-left item because the list is laid out right-to-left.
  local landingPage = getExpansionLandingPageButton()
  if mm.showExpansionLandingPage and landingPage then
    table.insert(list, landingPage)
  end

  return list
end

--- Positions the unified zone text button on the left side of the title bar, stretching
--- from the left edge up to the right-side icons, preserving world map click and tooltip details.
---@param previous Frame|nil - Last right-side icon, used as the zone-text right anchor.
local function layoutTitleBarZoneButton(previous)
  if not titleBarFrame then return end
  local mm = settings()
  local zoneButton = getOrCreateZoneButton(titleBarFrame)
  if not zoneButton then return end

  if not mm.showZoneText then
    zoneButton:Hide()
    return
  end

  registerButton(zoneButton)
  enableButtonStacking(zoneButton, true)
  zoneButton:SetParent(MinimapCluster or _G.Minimap)
  zoneButton:SetScale(1)
  setFrameStrataSafe(zoneButton, titleBarFrame:GetFrameStrata())
  setFrameLevelRecursive(zoneButton, titleBarFrame:GetFrameLevel() + 2)

  if not zoneButton.tooltipText and MicroButtonTooltipText and WORLDMAP_BUTTON then
    zoneButton.tooltipText = MicroButtonTooltipText(WORLDMAP_BUTTON, "TOGGLEWORLDMAP")
  end

  local fs = (zoneButton.GetFontString and zoneButton:GetFontString()) or _G.MinimapZoneText or zoneButton.Text
  if fs then
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", zoneButton, "LEFT", 0, 0)
    fs:SetPoint("RIGHT", zoneButton, "RIGHT", 0, 0)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then
      fs:SetWordWrap(false)
    end
    fs:SetFontObject("GameFontNormalSmall")
  end

  zoneButton.slackHacksRealClearAllPoints(zoneButton)
  zoneButton.slackHacksRealSetPoint(zoneButton, "LEFT", titleBarFrame, "LEFT", TITLE_BAR_ZONE_X_OFFSET, 0)
  zoneButton.slackHacksRealSetPoint(zoneButton, "TOP", titleBarFrame, "TOP", 0, TITLE_BAR_ZONE_Y_OFFSET)
  zoneButton.slackHacksRealSetPoint(zoneButton, "BOTTOM", titleBarFrame, "BOTTOM", 0, TITLE_BAR_ZONE_Y_OFFSET)
  if previous then
    zoneButton.slackHacksRealSetPoint(zoneButton, "RIGHT", previous, "LEFT", -4, 0)
  else
    zoneButton.slackHacksRealSetPoint(zoneButton, "RIGHT", titleBarFrame, "RIGHT", 0, 0)
  end
  zoneButton:Show()
  updateZoneText()
  local saved = zoneButton.slackHacksSaved
  if isForever() and saved and saved.fontString then
    for _, texture in ipairs(saved.fontString.textures or {}) do
      texture.frame:SetAlpha(0)
    end
  end
end

--- Lays out icons hidden without hover in a separate container frame with a HIGH frame strata.
--- Taken out of the title bar flow so it never clips or constrains the zone text button.
--- Only visible when hovering over the minimap.
---@param anchorRightTo Frame|nil - Permanent-flow icon to place the container beside.
local function layoutAddonIconsContainer(anchorRightTo)
  if not titleBarFrame then return end
  local container = createAddonIconsContainer()
  hookHoverFrame(container)

  container:ClearAllPoints()
  if anchorRightTo then
    container:SetPoint("RIGHT", anchorRightTo, "LEFT", -2, 0)
  else
    container:SetPoint("RIGHT", titleBarFrame, "RIGHT", 0, 0)
  end
  container:SetPoint("TOP", titleBarFrame, "TOP", 0, 0)
  container:SetPoint("BOTTOM", titleBarFrame, "BOTTOM", 0, 0)

  local hoverButtons = getHoverButtons()
  local totalWidth = 0
  local buttonGap = 2
  local previousHover = nil
  wipe(hoverContainerButtons)

  for _, button in ipairs(hoverButtons) do
    registerButton(button)
    if isButtonShown(button) then
      table.insert(hoverContainerButtons, button)
      enableButtonStacking(button, true)
      -- Reparent to MinimapCluster (Blizzard's own expected ancestor for these buttons), never to our
      -- custom `container` -- OnClick handlers for things like AddonCompartmentFrame/Tracking rely on
      -- their native ancestry and silently break (while tooltips keep working) if reparented elsewhere.
      button:SetParent(MinimapCluster or _G.Minimap)
      -- Real Show() here (not alpha) -- the button genuinely belongs in the flow; visibility of the
      -- hidden-until-hover group itself is driven purely by SetAlpha in updateHoverVisibility, same
      -- proven technique already used for the corner Instance Difficulty icon -- never SetShown,
      -- which is what broke Calendar/AddonCompartment/Expansion Landing Page clicks previously.
      setShownSafely(button, true)
      matchTrackingButtonSize(button)
      local scaledW, scale = getButtonScaledWidth(button)
      button:SetScale(scale)
      setFrameStrataSafe(button, "DIALOG")
      setFrameLevelRecursive(button, 525)
      if button.Raise then button:Raise() end
      button.slackHacksRealClearAllPoints(button)
      local isSubsequent = (previousHover ~= nil)
      local yOffset = getButtonAnchorYOffset(button, previousHover)
      if previousHover then
        button.slackHacksRealSetPoint(button, "RIGHT", previousHover, "LEFT", -buttonGap, yOffset)
      else
        button.slackHacksRealSetPoint(button, "RIGHT", container, "RIGHT", 0, yOffset)
      end
      previousHover = button
      totalWidth = totalWidth + scaledW + (isSubsequent and buttonGap or 0)
    else
      setShownSafely(button, false)
    end
  end

  container:SetWidth(math.max(1, totalWidth))
  updateHoverVisibility()
end

--- Shrinks and lines up the minimap buttons along the right side of the title bar,
--- ordered right-to-left: Clock, standard icons, addon compartment.
---@return nil
local function layoutTitleBarIcons()
  local row = titleBarIconRow
  if not row then return end

  local buttons = getTitleBarFlowButtons()
  local previous = nil

  for _, button in ipairs(buttons) do
    registerButton(button)
    if isButtonShown(button) then
      enableButtonStacking(button, true)
      button:SetParent(MinimapCluster or _G.Minimap)
      -- Permanent-flow buttons are always fully visible -- reset Shown/alpha in case this button was
      -- previously managed by the hidden-until-hover container (which hides via SetShown/fades via alpha).
      setShownSafely(button, true)
      button:SetAlpha(1)
      matchTrackingButtonSize(button)
      local _, scale = getButtonScaledWidth(button)
      if button == TimeManagerClockButton and button.slackHacksSaved and button.slackHacksSaved.width then
        button:SetWidth(math.max(10, button.slackHacksSaved.width + TITLE_BAR_CLOCK_WIDTH_DELTA))
      end
      button:SetScale(scale)
      local yOffset = getButtonAnchorYOffset(button, previous)
      setFrameStrataSafe(button, row:GetFrameStrata())
      setFrameLevelRecursive(button, row:GetFrameLevel() + 1)
      button.slackHacksRealClearAllPoints(button)
      local xOffset = (button == TimeManagerClockButton) and TITLE_BAR_CLOCK_X_OFFSET or 0
      if previous then
        button.slackHacksRealSetPoint(button, "RIGHT", previous, "LEFT", -2 + xOffset, yOffset)
      else
        button.slackHacksRealSetPoint(button, "RIGHT", row, "RIGHT", xOffset, yOffset)
      end
      previous = button
    else
      setShownSafely(button, false)
    end
  end

  layoutTitleBarZoneButton(previous)
  layoutAddonIconsContainer(previous)
  layoutCornerIcons()
  layoutAddonButtonsOnBorder()
end

--- Rebuilds square or round layout after discovery and native visibility changes.
-- Round mode restores every native object; square mode installs the border, title bar, hover hooks,
-- and icon flow while preserving native button ancestry for clicks.
applyTitleBarLayout = function()
  if not isModuleEnabled() then return end
  local mm = settings()
  discoverAddonButtons()
  if mm.shape ~= "square" then
    if titleBarFrame then titleBarFrame:Hide() end
    if addonIconsContainer then addonIconsContainer:Hide() end
    cancelHoverLeaveCheck()
    disableAllStacking()
    applyAddonCompartment()
    restoreRoundMinimapCluster()
    applyAddonCompartmentFontSize(nil)
    updateEditModeSelectionBounds()
    updateHoverVisibility()
    if Minimap_Update then
      pcall(Minimap_Update)
    end
    return
  end

  applyAddonCompartment()
  applySquareMinimapCluster()
  if _G.Minimap.SetClipsChildren then
    _G.Minimap:SetClipsChildren(false)
  end

  local bar = createTitleBar()
  bar:Show()
  hookHoverFrame(_G.Minimap)
  hookHoverFrame(titleBarFrame)
  hookHoverFrame(squareBorderFrame)
  hookHoverFrame(MinimapCluster)
  local zb = getZoneTextButton()
  if zb then hookHoverFrame(zb) end
  for _, icon in ipairs(getStandardMinimapIcons()) do
    hookHoverFrame(icon)
  end

  applyBlizzardIconBorders(true)
  applyAddonCompartmentFontSize(true)
  layoutTitleBarIcons()
  updateEditModeSelectionBounds()
end

--- Applies every minimap setting in dependency order.
-- Shape/rotation and protected geometry run before child layout; cleanup is centralized in `OnDisable`.
function module:ApplyAll()
  if not (db and db.profile and db.profile.minimap and db.profile.minimap.enabled) then
    if self:IsEnabled() then
      self:Disable()
    end
    return
  end
  if not self:IsEnabled() then
    self:Enable()
    return
  end

  applyShape()
  applyMinimapRotation()
  applyAlpha()
  applyCoordinates()
  applyZoneText()
  applyClock()
  applyCalendar()
  applyDielFrame()
  applyTracking()
  applyTrackingCVar()
  applyExtraButtons()
  applyBorder()
  applyTitleBarLayout()
  applyAllAddonButtonBorders()
  updateHoverVisibility()

  if EditModeSystemSettingsDialog and EditModeSystemSettingsDialog:IsShown() and EditModeSystemSettingsDialog.attachedToSystem == MinimapCluster then
    EditModeSystemSettingsDialog:UpdateDialog(MinimapCluster)
  end
end
module.Refresh = module.ApplyAll

--- Adjusts the square Edit Mode selection ("blue box") offsets at runtime for testing/tweaking.
--- Can accept either individual values (top, bottom, left, right) or a table { top=..., bottom=..., left=..., right=... }.
--- Example in-game: `/run SlackHacks.Minimap:SetSelectionOffsets({ bottom = 0 })`
---@param topOrTable number|table|nil
---@param bottom number|nil
---@param left number|nil
---@param right number|nil
---@param clientKey string|nil - "RETAIL", "FOREVER", "CLASSIC", or current client if nil.
function module:SetSelectionOffsets(topOrTable, bottom, left, right, clientKey)
  local top = topOrTable
  if type(topOrTable) == "table" then
    top = topOrTable.top
    bottom = topOrTable.bottom
    left = topOrTable.left
    right = topOrTable.right
    clientKey = clientKey or topOrTable.clientKey
  end
  local key = clientKey
    or (isRetail and isRetail() and "RETAIL")
    or (isForever and isForever() and "FOREVER")
    or (isClassic and isClassic() and "CLASSIC")
    or "DEFAULT"
  self.selectionOffsets = self.selectionOffsets or SQUARE_SELECTION_OFFSETS
  local cfg = self.selectionOffsets[key]
  if not cfg then
    cfg = {}
    self.selectionOffsets[key] = cfg
  end
  if top ~= nil then cfg.top = top end
  if bottom ~= nil then cfg.bottom = bottom end
  if left ~= nil then cfg.left = left end
  if right ~= nil then cfg.right = right end
  applySquareSelectionBounds()
end

--- Returns the current square Edit Mode selection ("blue box") offsets (left, top, right, bottom).
---@param clientKey string|nil
---@return number, number, number, number - left, top, right, bottom offsets
function module:GetSelectionOffsets(clientKey)
  return getSquareSelectionOffsets(clientKey)
end

--=====================================================================
-- "SlackHacks Minimap Options" window, opened via Blizzard's Edit Mode
--=====================================================================

--- Creates the custom options dialog and its setting-bound controls.
---@return Frame - Options dialog with a `RefreshValues` method.
local function createOptionsDialog()
  local dialog = CreateFrame("Frame", "SlackHacksMinimapOptionsDialog", UIParent, "BackdropTemplate")
  dialog:SetSize(320, 100) -- height is recalculated below once all controls are laid out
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

  CreateFrame("Frame", nil, dialog, "DialogBorderTranslucentTemplate")

  local title = dialog:CreateFontString(nil, "ARTWORK", "GameFontHighlightLarge")
  title:SetPoint("TOP", dialog, "TOP", 0, -16)
  title:SetText("SlackHacks Minimap Options")

  local closeButton = CreateFrame("Button", nil, dialog, "UIPanelCloseButton")
  closeButton:SetPoint("TOPRIGHT", dialog, "TOPRIGHT", -2, -2)
  closeButton:SetScript("OnClick", function() dialog:Hide() end)

  local controls = {}

  --- Adds a non-interactive section heading and returns the next vertical position.
  ---@param text string - Heading text.
  ---@param yOffset number - Current top offset.
  ---@return number - Next top offset.
  local function addHeader(text, yOffset)
    local header = dialog:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", dialog, "TOPLEFT", 20, yOffset)
    header:SetText(text)
    return yOffset - 22
  end

  --- Adds a visual divider and returns the next vertical position.
  ---@param yOffset number - Current top offset.
  ---@return number - Next top offset.
  local function addDivider(yOffset)
    local divider = dialog:CreateTexture(nil, "ARTWORK")
    divider:SetSize(280, 8)
    divider:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-OnlineDivider")
    divider:SetPoint("TOP", dialog, "TOP", 0, yOffset)
    return yOffset - 12
  end

  --- Adds a checkbox bound to profile getters/setters and optional dependent controls.
  ---@param label string - Checkbox label.
  ---@param getFunc fun():boolean - Reads the current value.
  ---@param setFunc fun(value:boolean) - Persists a new value.
  ---@param yOffset number - Current top offset.
  ---@param dependents table|nil - Controls enabled by this checkbox.
  ---@return CheckButton, number - Checkbox and next top offset.
  local function addCheckbox(label, getFunc, setFunc, yOffset, dependents)
    local cb = CreateFrame("CheckButton", nil, dialog, "UICheckButtonTemplate")
    cb:SetPoint("TOPLEFT", dialog, "TOPLEFT", 18, yOffset)
    cb.text:SetText(label)
    cb.text:SetFontObject("GameFontHighlight")
    --- Enables or disables controls dependent on this checkbox.
    ---@param checked boolean - Whether the parent option is enabled.
    local function updateDependents(checked)
      if dependents then
        for _, dep in ipairs(dependents) do dep:SetEnabled(checked) end
      end
    end
    cb:SetScript("OnClick", function(self)
      local checked = self:GetChecked()
      setFunc(checked)
      updateDependents(checked)
      module:ApplyAll()
    end)
    table.insert(controls, function()
      local checked = getFunc()
      cb:SetChecked(checked)
      updateDependents(checked)
    end)
    return cb, yOffset - 24
  end

  --- Adds a numeric slider bound to profile getters/setters.
  ---@param label string - Slider label.
  ---@param minVal number - Minimum value.
  ---@param maxVal number - Maximum value.
  ---@param step number - Slider step.
  ---@param getFunc fun():number - Reads the current value.
  ---@param setFunc fun(value:number) - Persists a new value.
  ---@param yOffset number - Current top offset.
  ---@param formatFunc fun(value:number):string|nil - Optional display formatter.
  ---@return Frame, number - Slider wrapper and next top offset.
  local function addSlider(label, minVal, maxVal, step, getFunc, setFunc, yOffset, formatFunc)
    local frame = CreateFrame("Frame", nil, dialog)
    frame:SetSize(280, 36)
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

    --- Updates the visible slider value without changing the setting.
    ---@param val number - Value to display.
    local function updateValue(val)
      valText:SetText(formatFunc and formatFunc(val) or tostring(math.floor(val + 0.5)))
    end

    slider:SetScript("OnValueChanged", function(_, val)
      updateValue(val)
      setFunc(val)
      module:ApplyAll()
    end)

    table.insert(controls, function()
      local cur = getFunc() or minVal
      slider:SetValue(cur)
      updateValue(cur)
    end)

    frame.SetEnabled = function(_, enable) slider:SetEnabled(enable) end

    return frame, yOffset - 44
  end

  local percentFormat = function(v) return math.floor(v + 0.5) .. "%" end

  local curY = -46
  _, curY = addCheckbox("Enable Minimap Enhancements",
    function() return db.profile.minimap.enabled end,
    function(v) db.profile.minimap.enabled = v end,
    curY)

  curY = addDivider(curY - 2)
  _, curY = addCheckbox("Show All Tracking Options",
    function() return db.profile.minimap.showAllMinimapTracking end,
    function(v) db.profile.minimap.showAllMinimapTracking = v end,
    curY)
  _, curY = addCheckbox("Show Addon Icons on Hover Only",
    function() return db.profile.minimap.showAddonIconsOnHover end,
    function(v) db.profile.minimap.showAddonIconsOnHover = v end,
    curY)
  _, curY = addCheckbox("Move Addon Icons to Addon Compartment",
    function() return db.profile.minimap.addonsInCompartment end,
    function(v) db.profile.minimap.addonsInCompartment = v end,
    curY)
  if not isRetail() then
    _, curY = addCheckbox("Hide Day/Night Icon",
      function() return db.profile.minimap.hideDiel end,
      function(v) db.profile.minimap.hideDiel = v end,
      curY)
  end

  curY = addDivider(curY - 2)
  curY = addHeader("Opacity", curY)
  curY = select(2, addSlider("Opacity", 0, 100, 1,
    function() return db.profile.minimap.alpha end,
    function(v) db.profile.minimap.alpha = v end,
    curY, percentFormat))
  local fadeDependents = {}
  local fadeCb
  fadeCb, curY = addCheckbox("Fade Based on Combat / Movement",
    function() return db.profile.minimap.fadeEnabled end,
    function(v) db.profile.minimap.fadeEnabled = v end,
    curY, fadeDependents)
  local combatSlider
  combatSlider, curY = addSlider("Combat Opacity", 0, 100, 1,
    function() return db.profile.minimap.combatAlpha end,
    function(v) db.profile.minimap.combatAlpha = v end,
    curY, percentFormat)
  table.insert(fadeDependents, combatSlider)
  local movingSlider
  movingSlider, curY = addSlider("Moving Opacity", 0, 100, 1,
    function() return db.profile.minimap.movingAlpha end,
    function(v) db.profile.minimap.movingAlpha = v end,
    curY, percentFormat)
  table.insert(fadeDependents, movingSlider)

  curY = addDivider(curY - 2)
  curY = addHeader("Square Minimap", curY)
  local squareDependents = {}
  local squareCb
  squareCb, curY = addCheckbox("Enable",
    function() return db.profile.minimap.shape == "square" end,
    function(v)
      db.profile.minimap.shape = v and "square" or "circle"
    end,
    curY, squareDependents)
  local cb
  cb, curY = addCheckbox("Show Blizzard Icons On Hover",
    function() return db.profile.minimap.showIconsOnHover end,
    function(v) db.profile.minimap.showIconsOnHover = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Zone Text",
    function() return db.profile.minimap.showZoneText end,
    function(v) db.profile.minimap.showZoneText = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Clock",
    function() return db.profile.minimap.showClock end,
    function(v) db.profile.minimap.showClock = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Tracking",
    function() return db.profile.minimap.showTracking end,
    function(v) db.profile.minimap.showTracking = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Calendar",
    function() return db.profile.minimap.showCalendar end,
    function(v) db.profile.minimap.showCalendar = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Instance Difficulty",
    function() return db.profile.minimap.showInstanceDifficulty end,
    function(v) db.profile.minimap.showInstanceDifficulty = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Expansion Landing Page",
    function() return db.profile.minimap.showExpansionLandingPage end,
    function(v) db.profile.minimap.showExpansionLandingPage = v end,
    curY)
  table.insert(squareDependents, cb)
  cb, curY = addCheckbox("Show Addon Compartment",
    function() return db.profile.minimap.showAddonCompartment end,
    function(v) db.profile.minimap.showAddonCompartment = v end,
    curY)
  table.insert(squareDependents, cb)

  dialog:SetHeight(math.abs(curY) + 24)

  --- Refreshes every control from the current profile and reapplies square-only dependencies.
  function dialog:RefreshValues()
    for _, fn in ipairs(controls) do fn() end
    local isSquare = (db.profile.minimap.shape == "square")
    for _, dep in ipairs(squareDependents) do
      dep:SetEnabled(isSquare)
    end
  end

  return dialog
end

--- Shows, hides, and positions the options dialog beside Blizzard's Edit Mode panel.
---@param show boolean - Whether the dialog should be visible.
local function showOptionsDialog(show)
  if not optionsDialog then
    if not show then return end
    optionsDialog = createOptionsDialog()
  end
  if not show then
    optionsDialog:Hide()
    return
  end
  optionsDialog:RefreshValues()
  optionsDialog:ClearAllPoints()
  if EditModeSystemSettingsDialog and EditModeSystemSettingsDialog:IsShown() then
    optionsDialog:SetPoint("TOPLEFT", EditModeSystemSettingsDialog, "TOPRIGHT", 10, 0)
  else
    optionsDialog:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
  end
  optionsDialog:Show()
end

--- Attaches our options window to Blizzard's own Edit Mode settings dialog whenever the Minimap
--- system (a native Edit Mode system, unlike our custom Buffs container) is the one selected.
-- Several hooks are compatibility shims: square mode owns the visual header and rotation, so Blizzard
-- is told those settings are unavailable and its setters are intercepted while square mode is active.
local function registerEditModeHooks()
  if MinimapCluster and not origSetHeaderUnderneath and MinimapCluster.SetHeaderUnderneath then
    origSetHeaderUnderneath = MinimapCluster.SetHeaderUnderneath
    MinimapCluster.SetHeaderUnderneath = function(self, headerUnderneath)
      if isModuleEnabled() and settings().shape == "square" then
        if self.BorderTop then
          self.BorderTop:SetAlpha(0)
          self.BorderTop:Hide()
          self.BorderTop.ignoreInLayout = true
        end
        applySquareMinimapCluster()
        return
      end
      return origSetHeaderUnderneath(self, headerUnderneath)
    end
  end

  if MinimapCluster and not origSetRotateMinimap and MinimapCluster.SetRotateMinimap then
    origSetRotateMinimap = MinimapCluster.SetRotateMinimap
    MinimapCluster.SetRotateMinimap = function(self, rotateMinimap)
      if isModuleEnabled() and settings().shape == "square" then
        local wantRotate = (rotateMinimap == true or rotateMinimap == 1)
        if wantRotate then
          userWantedRotateMinimap = true
          if db and db.profile and db.profile.minimap then
            db.profile.minimap.savedRotateMinimap = true
          end
        end
        SetCVar("rotateMinimap", 0)
        return
      end
      return origSetRotateMinimap(self, rotateMinimap)
    end
  end

  if MinimapCluster and not origShouldShowSetting and MinimapCluster.ShouldShowSetting then
    origShouldShowSetting = MinimapCluster.ShouldShowSetting
    MinimapCluster.ShouldShowSetting = function(self, setting)
      if isModuleEnabled() and settings().shape == "square" then
        if Enum and Enum.EditModeMinimapSetting then
          if setting == Enum.EditModeMinimapSetting.HeaderUnderneath then
            return false
          elseif setting == Enum.EditModeMinimapSetting.RotateMinimap then
            return false
          end
        end
      end
      if origShouldShowSetting then
        return origShouldShowSetting(self, setting)
      end
      return self.HasSetting and self:HasSetting(setting)
    end
  end

  if MinimapCluster and not origSetEditModeScale and MinimapCluster.SetEditModeScale then
    origSetEditModeScale = MinimapCluster.SetEditModeScale
    hooksecurefunc(MinimapCluster, "SetEditModeScale", function(self, scale)
      if isModuleEnabled() and settings().shape == "square" then
        applySquareMinimapCluster()
        updateEditModeSelectionBounds()
        scheduleTitleBarLayout()
      end
    end)
  end

  if MinimapCluster and MinimapCluster.BorderTop and not MinimapCluster.BorderTop.slackHacksHookedOnShow then
    MinimapCluster.BorderTop.slackHacksHookedOnShow = true
    MinimapCluster.BorderTop:HookScript("OnShow", function(self)
      if isModuleEnabled() and settings().shape == "square" then
        self:Hide()
        self:SetAlpha(0)
        self.ignoreInLayout = true
      end
    end)
  end

  if MinimapCluster and MinimapCluster.AnchorSelectionFrame then
    hooksecurefunc(MinimapCluster, "AnchorSelectionFrame", updateEditModeSelectionBounds)
  end

  if not (EditModeManagerFrame and EditModeSystemSettingsDialog and Enum.EditModeSystem) then return end

  hooksecurefunc(EditModeSystemSettingsDialog, "AttachToSystemFrame", function(_, systemFrame)
    showOptionsDialog(systemFrame and systemFrame.system == Enum.EditModeSystem.Minimap)
  end)
  EditModeSystemSettingsDialog:HookScript("OnHide", function() showOptionsDialog(false) end)

  if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", updateEditModeSelectionBounds, module)
    EventRegistry:RegisterCallback("EditMode.Exit", function()
      showOptionsDialog(false)
      updateEditModeSelectionBounds()
    end, module)
  end
end

--=====================================================================
-- Lifecycle
--=====================================================================

--- Ace3 initialization: installs Edit Mode hooks and database reset refresh behavior.
function module:OnInitialize()
  registerEditModeHooks()
  db:RegisterCallback("OnDatabaseReset", module.ApplyAll, module)
  if not (db and db.profile and db.profile.minimap and db.profile.minimap.enabled) then
    self:SetEnabledState(false)
  end
end

--- Ace3 enable hook: registers events and applies the configured minimap presentation.
function module:OnEnable()
  if not (db and db.profile and db.profile.minimap and db.profile.minimap.enabled) then
    self:SetEnabledState(false)
    return
  end
  if AddonCompartmentFrame and hooksecurefunc and not AddonCompartmentFrame.slackHacksRegistrationHooked then
    if AddonCompartmentFrame.RegisterAddon then
      hooksecurefunc(AddonCompartmentFrame, "RegisterAddon", onCompartmentAddonRegistered)
    end
    if AddonCompartmentFrame.RegisterAddons then
      hooksecurefunc(AddonCompartmentFrame, "RegisterAddons", onCompartmentAddonsRegistered)
    end
    AddonCompartmentFrame.slackHacksRegistrationHooked = true
  end
  self:RegisterEvent("PLAYER_ENTERING_WORLD", "ApplyAll")
  self:RegisterEvent("ZONE_CHANGED_INDOORS", "ApplyAll")
  self:RegisterEvent("ZONE_CHANGED", "ApplyAll")
  self:RegisterEvent("ZONE_CHANGED_NEW_AREA", "ApplyAll")
  self:RegisterEvent("PLAYER_DIFFICULTY_CHANGED", "ApplyAll")
  self:RegisterEvent("UPDATE_INSTANCE_INFO", "ApplyAll")
  self:RegisterEvent("GROUP_ROSTER_UPDATE", "ApplyAll")
  self:RegisterEvent("UPDATE_PENDING_MAIL", "ApplyAll")
  if isRetail() and (not C_EventUtils or C_EventUtils.IsEventValid("GARRISON_LANDING_PAGE_UPDATED")) then
    self:RegisterEvent("GARRISON_LANDING_PAGE_UPDATED", "ApplyAll")
  end
  self:RegisterEvent("PLAYER_REGEN_ENABLED")
  self:RegisterEvent("PLAYER_REGEN_DISABLED")
  self:RegisterEvent("PLAYER_STARTED_MOVING")
  self:RegisterEvent("PLAYER_STOPPED_MOVING")
  self:RegisterEvent("CVAR_UPDATE")
  self:RegisterEvent("ADDON_LOADED")
  self:ApplyAll()
end

--- Rebuilds deferred layout after another addon finishes loading.
function module:ADDON_LOADED()
  scheduleTitleBarLayout()
end

--- Prevents external CVar changes from rotating a square minimap.
---@param event string - AceEvent event name.
---@param cvarName string - CVar that changed.
function module:CVAR_UPDATE(event, cvarName)
  if cvarName == "rotateMinimap" then
    if isModuleEnabled() and settings().shape == "square" then
      if GetCVar("rotateMinimap") == "1" then
        userWantedRotateMinimap = true
        if db and db.profile and db.profile.minimap then
          db.profile.minimap.savedRotateMinimap = true
        end
        SetCVar("rotateMinimap", 0)
      end
    end
  end
end

--- Records combat state and applies the appropriate alpha immediately.
function module:PLAYER_REGEN_DISABLED()
  if not isModuleEnabled() then return end
  isInCombat = true
  applyAlpha()
end

--- Leaves combat and reapplies skipped protected-frame changes.
function module:PLAYER_REGEN_ENABLED()
  if not isModuleEnabled() then return end
  isInCombat = false
  self:ApplyAll() -- catch up any show/hide changes that were skipped while in combat
end

--- Records movement state and applies the configured moving alpha.
function module:PLAYER_STARTED_MOVING()
  if not isModuleEnabled() then return end
  isMoving = true
  applyAlpha()
end

--- Clears movement state and returns to the normal/combat alpha.
function module:PLAYER_STOPPED_MOVING()
  if not isModuleEnabled() then return end
  isMoving = false
  applyAlpha()
end

--- Restores every native minimap visual, layout hook, CVar, and discovered addon button.
-- Restoration is skipped for protected Show calls during combat; normal Blizzard events will reconcile
-- those frames after combat. This makes disabling the module reversible instead of leaving a hybrid UI.
function module:OnDisable()
  self:UnregisterAllEvents()
  if InCombatLockdown() and next(compartmentHiddenButtons) then
    if not compartmentRestoreFrame then
      compartmentRestoreFrame = CreateFrame("Frame")
      compartmentRestoreFrame:SetScript("OnEvent", onCompartmentRestoreAfterCombat)
    end
    compartmentRestoreFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
  else
    restoreCompartmentButtons()
  end
  cancelHoverLeaveCheck()
  restoreMinimapRotation()
  restoreCoordinates()
  clearAddonCompartmentEntries()
  applyAddonCompartmentFontSize(nil)
  applyBlizzardIconBorders(false)
  if squareBorderFrame then squareBorderFrame:Hide() end
  if titleBarFrame then titleBarFrame:Hide() end
  if addonIconsContainer then addonIconsContainer:Hide() end
  disableAllStacking()
  restoreRoundMinimapCluster()
  if MinimapCluster then
    MinimapCluster:SetAlpha(1)
  end
  if EditModeSystemSettingsDialog and EditModeSystemSettingsDialog:IsShown() and EditModeSystemSettingsDialog.attachedToSystem == MinimapCluster then
    EditModeSystemSettingsDialog:UpdateDialog(MinimapCluster)
  end
  if _G.Minimap.SetMaskTexture then _G.Minimap:SetMaskTexture(ROUND_MASK_TEXTURE) end
  _G.Minimap:SetAlpha(1)
  if not InCombatLockdown() then
    if MinimapCluster and MinimapCluster.ZoneTextButton then MinimapCluster.ZoneTextButton:Show() end
    if TimeManagerClockButton then TimeManagerClockButton:Show() end
    if GameTimeFrame then GameTimeFrame:Show() end
    if MinimapCluster and MinimapCluster.DielFrame then MinimapCluster.DielFrame:Show() end
    if MinimapCluster and MinimapCluster.Tracking then MinimapCluster.Tracking:Show() end
    local mail = getMailButton()
    local crafting = getCraftingOrderButton()
    for _, button in ipairs(extraButtons()) do
      if button and button ~= mail and button ~= crafting then button:Show() end
    end
    if mail and HasNewMail and HasNewMail() then
      mail:Show()
    end
    if crafting and crafting.countInfos and #crafting.countInfos > 0 then
      crafting:Show()
    end
    for _, icon in ipairs(getStandardMinimapIcons()) do
      if icon then icon:SetAlpha(1) end
    end
    if AddonCompartmentFrame then AddonCompartmentFrame:SetAlpha(1) end
    for _, btn in ipairs(addonButtons) do
      if btn then
        btn:SetAlpha(1)
      end
    end
    restoreAllAddonButtonBorders()
  end
  wipe(addonButtons)
  wipe(addonButtonsByFrame)
  if MinimapBackdrop then MinimapBackdrop:SetAlpha(1) end
  ensureCVar("minimapTrackingShowAll", GetCVarDefault("minimapTrackingShowAll"))
end
