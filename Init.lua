--INITIALIZE
local Self = LibStub("AceAddon-3.0"):NewAddon(
  "SlackHacks",
  "AceConsole-3.0",
  "AceEvent-3.0",
  "AceComm-3.0",
  "AceSerializer-3.0"
)
Self.config = LibStub("AceConfig-3.0")
Self.frame = CreateFrame("Frame", "SlackHacks")
Self.itemBindingFrame = CreateFrame("Frame", "SlackHacks Item Bindings")
Self.eventHooks = {}
_G.SlackHacks = Self
Self.Self = Self
setmetatable(Self, {__index = _G}) -- The global environment is now checked if a key is not found in addon
if _G.ColorMixin then Self.ColorMixin = _G.ColorMixin end
setfenv(1, Self) -- Namespace local to addon

addonName, addonTable = ...

SLACKHACKS_ICON = "Interface\\AddOns\\SlackHacks\\Assets\\SlackHacks.png"

CONFIG_VERSION = 21

-- The addon release (`## Version` in SlackHacks.toc) that first ships each config version, so any addon at or
-- above that release requires the matching CONFIG_MIGRATIONS entry. Development bookkeeping only; nothing reads
-- it at runtime. Config version 1 covers every release before v2. Add an entry whenever CONFIG_VERSION is bumped.
CONFIG_VERSION_RELEASES = {
  [1] = 1,
  [2] = 2,
  [3] = 4,
  [4] = 7,
  [5] = 10, -- Config v5-v7 predate the once-per-release rule and all shipped together.
  [6] = 10,
  [7] = 10,
  [8] = 12,
  [9] = 13,
  [10] = 17,
  [11] = 22,
  [12] = 26,
  [13] = 27,
  [14] = 28,
  [15] = 30,
  [16] = 34,
  [17] = 35,
  [18] = 38,
  [19] = 39,
  [20] = 45,
  [21] = 56,
}

function getAddonVersion()
  return tostring((C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("SlackHacks", "Version"))
    or (GetAddOnMetadata and GetAddOnMetadata("SlackHacks", "Version"))
    or "1")
end

Enum.SelfVendorMode = {
  CONSUMABLES = 1,
  OIL = 4,
  AUGMENT_RUNES = 5,
  VANTUS_RUNE = 6,
  AUGMENTS = 7,
  FLASK = 8,
  CRIT_FLASK = 9,
  MASTERY_FLASK = 10,
  HASTE_FLASK = 11,
  VERSATILITY_FLASK = 12,
}

function getBattletag()
  return select(2, BNGetInfo())
end

SLACKWISE_BATTLETAG = "Slackwise#1121"

function isSlackwise()
  return getBattletag() == SLACKWISE_BATTLETAG or false
end

--- Dispatch callbacks registered for an addon event.
---@param _ table Event frame.
---@param eventName string Event name.
---@param ... any Event arguments.
local function dispatchEventHooks(_, eventName, ...)
  local callbacks = Self.eventHooks[eventName]
  if not callbacks then return end
  for _, callback in ipairs(callbacks) do
    callback(eventName, ...)
  end
end

--- Register a callback for a game event.
---@param eventName string Event name to observe.
---@param callback function Callback receiving the event name and event arguments.
function Self:RegisterEventHook(eventName, callback)
  assert(type(eventName) == "string" and eventName ~= "", "eventName must be a non-empty string")
  assert(type(callback) == "function", "callback must be a function")

  local callbacks = self.eventHooks[eventName]
  if not callbacks then
    callbacks = {}
    self.eventHooks[eventName] = callbacks
    if not self.eventHookFrame then
      self.eventHookFrame = CreateFrame("Frame", "SlackHacksEventHooks")
      self.eventHookFrame:SetScript("OnEvent", dispatchEventHooks)
    end
    self.eventHookFrame:RegisterEvent(eventName)
  end

  for _, registeredCallback in ipairs(callbacks) do
    if registeredCallback == callback then return end
  end
  table.insert(callbacks, callback)
end

function isRetail()
  -- Official way Blizzard distinguishes between game clients: https://warcraft.wiki.gg/wiki/WOW_PROJECT_ID
  if WOW_PROJECT_ID == WOW_PROJECT_MAINLINE then
    return true
  else
    return false
  end
end

function isForever()
  -- Official way Blizzard distinguishes between game clients: https://warcraft.wiki.gg/wiki/WOW_PROJECT_ID
  if WOW_PROJECT_ID == WOW_PROJECT_CAMELOT then
    return true
  else
    return false
  end
end

function isClassic()
  -- Official way Blizzard distinguishes between game clients: https://warcraft.wiki.gg/wiki/WOW_PROJECT_ID
  if WOW_PROJECT_ID == WOW_PROJECT_CLASSIC then
    return true
  else
    return false
  end
end

--- Returns whether this is a client with Retail's modern UI: Retail itself, or WoW Forever, which is built on the
--- Retail client and ships the same FrameXML (DamageMeter, Objective Tracker, Blizzard_Menu, ScrollBox, UnitPopup).
---@return boolean modern True on Retail or Forever.
function isRetailOrForever()
  return isRetail() or isForever()
end

function getGameType()
  if isRetail() then
    return "RETAIL"
  elseif isForever() then
    return "FOREVER"
  elseif isClassic() then
    return "CLASSIC"
  else
    return "UNKNOWN" -- Uh oh
  end
end

COLOR_START = "\124c"
COLOR_END   = "\124r"

function color(color)
  return function(text)
    return COLOR_START .. "FF" .. color .. text .. COLOR_END
  end
end

grey = color("AAAAAA")

function icon(size)
  return "\124T" .. SLACKHACKS_ICON .. ":" .. (size or 16) .. "\124t"
end

--- Migrate one saved profile before AceDB materializes the new defaults.
---@param profile table|nil Saved profile.
local function migrateListviewBagOpeningProfile(profile)
  local bag = type(profile) == "table" and rawget(profile, "listviewBag")
  if type(bag) ~= "table" then return end
  local oldSetting = rawget(bag, "showListviewBag")
  -- Disabled/new profiles should receive the new defaults, not an implicit legacy false.
  if oldSetting == nil and (rawget(bag, "enabled") ~= true
      or rawget(bag, "interactions") or rawget(bag, "clicks") or rawget(bag, "bagBindings")) then return end
  local old = oldSetting == true
  if rawget(bag, "interactions") == nil then
    -- The old switch opened for these interactions, not every Blizzard interaction window.
    bag.interactions = { all = false, vendor = old, bank = old, auction = old, mail = old }
  end
  if rawget(bag, "clicks") == nil then bag.clicks = { all = old, backpack = old, reagent = old, specialty = old } end
  if rawget(bag, "bagBindings") == nil then bag.bagBindings = { backpack = old, allBags = old } end
  bag.showListviewBag = nil
end

--- Preserve each existing profile's replacement-bag choice in the new opening controls.
local function migrateListviewBagOpening()
  local migrated = {}
  for _, profile in pairs(Self.db.profiles or {}) do
    migrateListviewBagOpeningProfile(profile)
    migrated[profile] = true
  end
  if Self.db.profile and not migrated[Self.db.profile] then migrateListviewBagOpeningProfile(Self.db.profile) end
  Self.db.global.listviewBagOpeningVersion = 19
end

-- Maps a target config version to the function that migrates from (target - 1) to it.
-- CONFIG_VERSION_RELEASES records the addon release that first ships each one; the "Config vN, addon vX"
-- comments below mirror it.
--
-- Bump CONFIG_VERSION at most ONCE per release. If CONFIG_VERSION_RELEASES[CONFIG_VERSION] is already the
-- upcoming (unreleased) addon version, extend that entry instead of bumping again; otherwise bump it, add the
-- new migration here, and map it to the upcoming release in CONFIG_VERSION_RELEASES.
-- (Config v5-v7 predate this rule and all shipped together in addon v10.)
CONFIG_MIGRATIONS = {
  -- Config v2, shipped in addon v2.
  [2] = function()
    local function migrateProfile(p)
      if not p or type(p) ~= "table" then return end

      p.listviewBag = p.listviewBag or {}
      if p.listviewBag.trackCrestCurrencies == nil then
        p.listviewBag.trackCrestCurrencies = true
      end

      if type(p.minimapIcon) == "boolean" then
        p.minimapIcon = {
          enabled = p.minimapIcon,
          minimapPos = 220,
        }
      elseif p.minimapIcon == nil then
        p.minimapIcon = {
          enabled = true,
          minimapPos = 220,
        }
      elseif type(p.minimapIcon) == "table" then
        if p.minimapIcon.enabled == nil then
          p.minimapIcon.enabled = true
        end
        if p.minimapIcon.minimapPos == nil then
          p.minimapIcon.minimapPos = 220
        end
      end
    end

    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
      end
    end
    if Self.db.profile then
      migrateProfile(Self.db.profile)
    end

    -- Default error logging to true in version 2
    local g = Self.db.global
    if g then
      g.errorMinimap = nil
      g.logs = g.logs or {}
      g.logs.errorLoggingEnabled = true
      if Self.Debug and Self.Debug.RefreshErrorLogging then
        Self.Debug:RefreshErrorLogging()
      end
      if updateMinimapIcon then
        updateMinimapIcon()
      elseif Self.UpdateMinimapIcon then
        Self.UpdateMinimapIcon()
      end
    end
  end,
  -- Config v3, shipped in addon v4.
  [3] = function()
    -- Purge previous error logs for version 3
    local g = Self.db.global
    if g and g.logs and g.logs.error then
      wipe(g.logs.error)
    end
  end,
  -- Config v4, shipped in addon v7.
  [4] = function()
    -- Add the Quest / NPC module settings, all off by default.
    local QUEST_DEFAULTS = {
      enabled = false,
      autoAccept = false,
      autoComplete = false,
      autoClickFirstOption = false,
      numberKeys = false,
      questItemButton = false,
    }
    local function migrateProfile(p)
      if not p or type(p) ~= "table" then return end
      if type(p.quest) ~= "table" then
        p.quest = {}
      end
      for key, value in pairs(QUEST_DEFAULTS) do
        if p.quest[key] == nil then
          p.quest[key] = value
        end
      end
    end

    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
      end
    end
    if Self.db.profile then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v5, shipped in addon v10.
  [5] = function()
    -- Rename movableWindows -> windows and split it into nested `movable` and `scaling` tables. The old
    -- single `enabled` switch becomes both the overall Windows switch and the Movable Windows switch, so
    -- existing users keep the exact behavior they had.
    local function migrateProfile(p)
      if not p or type(p) ~= "table" then return end
      local old = p.movableWindows
      if type(old) ~= "table" then return end
      local enabled = old.enabled == true
      -- Merge into any existing `windows` table (AceDB may already have filled defaults into the current
      -- profile) and only copy values that were actually saved: AceDB strips default values on logout, so
      -- old fields are often nil, and every table the module indexes must exist afterwards.
      local w = type(p.windows) == "table" and p.windows or {}
      p.windows = w
      w.enabled = enabled
      w.movable = type(w.movable) == "table" and w.movable or {}
      w.scaling = type(w.scaling) == "table" and w.scaling or {}
      local function copy(dst, key, value)
        if value ~= nil then dst[key] = value end
      end
      w.movable.enabled = enabled
      copy(w.movable, "moveToasts", old.moveToasts)
      copy(w.movable, "modifierKey", old.modifierKey)
      copy(w.movable, "savePositionStrategy", old.savePositionStrategy)
      copy(w.movable, "toastPoints", old.toastPoints)
      w.movable.points = old.points or w.movable.points or {}
      copy(w.scaling, "enabled", old.enableScaling)
      copy(w.scaling, "modifierKey", old.scaleModifierKey)
      copy(w.scaling, "saveStrategy", old.saveScaleStrategy)
      w.scaling.scales = old.scales or w.scaling.scales or {}
      p.movableWindows = nil
    end

    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
      end
    end
    if Self.db.profile then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v6, shipped in addon v10.
  [6] = function()
    -- Toast moving and its saved position move up from windows.movable to the Windows level, and Zone Map
    -- scaling gets its own switch (defaulting on, since it was previously always active).
    local function migrateProfile(p)
      if not p or type(p) ~= "table" or type(p.windows) ~= "table" then return end
      local w = p.windows
      if type(w.movable) == "table" then
        -- A value saved under movable always wins: AceDB may already have copied a default into `windows`.
        if w.movable.moveToasts ~= nil then w.moveToasts = w.movable.moveToasts end
        if w.movable.toastPoints ~= nil then w.toastPoints = w.movable.toastPoints end
        w.movable.moveToasts = nil
        w.movable.toastPoints = nil
      end
      if rawget(w, "zoneMapScaling") == nil then w.zoneMapScaling = true end
      w.movable = type(w.movable) == "table" and w.movable or {}
      w.movable.points = w.movable.points or {}
      w.scaling = type(w.scaling) == "table" and w.scaling or {}
      w.scaling.scales = w.scaling.scales or {}
    end

    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
      end
    end
    if Self.db.profile then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v7, shipped in addon v10.
  [7] = function()
    -- Rename windows.moveToasts -> windows.movableToasts and windows.zoneMapScaling -> windows.scalingZoneMap.
    -- Only saved (raw) values are moved, so AceDB defaults never overwrite a user's choice.
    local function migrateProfile(p)
      if not p or type(p) ~= "table" or type(p.windows) ~= "table" then return end
      local w = p.windows
      if rawget(w, "moveToasts") ~= nil then
        w.movableToasts = rawget(w, "moveToasts")
        w.moveToasts = nil
      end
      if rawget(w, "zoneMapScaling") ~= nil then
        w.scalingZoneMap = rawget(w, "zoneMapScaling")
        w.zoneMapScaling = nil
      end
    end

    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
      end
    end
    if Self.db.profile then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v8, addon v12.
  --- Adds the opt-in Spacebar shortcut to every saved profile.
  [8] = function()
    --- Adds the opt-in Spacebar shortcut without changing existing quest settings.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      if type(p) ~= "table" then return end
      if type(p.quest) ~= "table" then p.quest = {} end
      if p.quest.spacebar == nil then p.quest.spacebar = false end
    end
    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do migrateProfile(p) end
    end
    migrateProfile(Self.db.profile)
  end,
  -- Config v9, addon v13.
  --- Moves the renamed Guild Member List's settings (infoDisplay.guildMemberList) to the Guildie List
  --- (infoDisplay.guildieList) in every saved profile, and splits Gear Stats from the Info Display's switch.
  [9] = function()
    --- Carries over the profile's saved Guild Member List settings under the Guildie List's key, and moves the
    --- Info Display's old on/off state to Gear Stats.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      if type(p) ~= "table" then return end
      -- Before v13 `infoDisplay.enabled` (default false) only meant "Gear Stats", kept in sync with
      -- charSheet.gearStats. It's now the master switch for every Info Display module (default true), so a profile
      -- that had it off keeps Gear Stats hidden instead and the other modules follow their own settings.
      -- Non-raw read, so the active profile gets AceDB's defaults-backed table; other profiles get a new one.
      local rawInfoDisplay = rawget(p, "infoDisplay")
      local wasEnabled = type(rawInfoDisplay) == "table" and rawget(rawInfoDisplay, "enabled") == true
      if not wasEnabled then
        local display = p.infoDisplay
        if type(display) ~= "table" then
          display = {}
          p.infoDisplay = display
        end
        if type(display.charSheet) ~= "table" then display.charSheet = {} end
        display.charSheet.gearStats = false
        -- Clear an explicit false so the new default (on) applies. A cleared value reads as on when the active
        -- profile is also iterated in Self.db.profiles; re-running this then only re-hides Gear Stats, so it's safe.
        display.enabled = nil
      end

      local infoDisplay = rawget(p, "infoDisplay")
      local old = type(infoDisplay) == "table" and rawget(infoDisplay, "guildMemberList")
      if type(old) ~= "table" then return end
      local new = infoDisplay.guildieList
      if type(new) ~= "table" then
        new = {}
        infoDisplay.guildieList = new
      end
      -- Only the raw (user-saved) values are copied, so unset keys keep falling back to the defaults.
      for key, value in pairs(old) do new[key] = value end
      infoDisplay.guildMemberList = nil
    end
    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do migrateProfile(p) end
    end
    migrateProfile(Self.db.profile)
  end,
  -- Config v10, addon v17.
  --- Add the opt-in Mythic-run restriction without changing existing NPC automation, and move the Consumable Buff
  --- Reminders' settings (`buffs`) under the new Reminders module (`reminders.buffs`).
  [10] = function()
    --- Copies saved values from one table into another, recursing into sub-tables that exist in both so the
    --- destination's AceDB defaults survive.
    ---@param source table Raw saved values.
    ---@param destination table
    local function mergeInto(source, destination)
      for key, value in pairs(source) do
        if type(value) == "table" and type(destination[key]) == "table" then
          mergeInto(value, destination[key])
        else
          destination[key] = value
        end
      end
    end
    --- Initialize the restriction and move the buff reminder settings in a saved profile, preserving explicit
    --- choices.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      if type(p) ~= "table" then return end
      if type(p.quest) ~= "table" then p.quest = {} end
      if p.quest.autoClickFirstOptionMythicOnly == nil then
        p.quest.autoClickFirstOptionMythicOnly = false
      end

      -- `buffs` has no defaults anymore, so rawget only finds what the user saved. The active profile also shows
      -- up in Self.db.profiles; once moved, `buffs` is gone, so running this again for it is a no-op.
      local oldBuffs = rawget(p, "buffs")
      if type(oldBuffs) == "table" then
        if type(p.reminders) ~= "table" then p.reminders = {} end
        if type(p.reminders.buffs) ~= "table" then p.reminders.buffs = {} end
        mergeInto(oldBuffs, p.reminders.buffs)
      end
      p.buffs = nil
    end
    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do migrateProfile(p) end
    end
    migrateProfile(Self.db.profile)
  end,
  -- Config v11, addon v22.
  --- Converts graphics values from opt-in overrides to always-applied settings.
  [11] = function()
    local legacyGraphicsOptions = {
      groundEffectDensity = { key = "enableGroundEffectDensity", default = 16 },
      groundEffectFade = { key = "enableGroundEffectFade", default = 70 },
      groundEffectDist = { key = "enableGroundEffectDist", default = 70 },
      lodObjectFadeScale = { key = "enableLodObjectFadeScale", default = 100 },
      lodObjectCullSize = { key = "enableLodObjectCullSize", default = 15 },
      terrainLodDist = { key = "enableTerrainLodDist", default = 400 },
      reflectionMode = { key = "enableReflectionMode", default = 0 },
      weatherDensity = { key = "enableWeatherDensity", default = 2 },
    }

    --- Returns the client default for a CVar, with a fallback for unavailable CVars.
    ---@param cvar string CVar name.
    ---@param fallback number Fallback default.
    ---@return number
    local function getDefault(cvar, fallback)
      local value = GetCVarDefault and GetCVarDefault(cvar)
      return tonumber(value) or fallback
    end

    --- Migrates legacy graphics overrides in one saved profile.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      local graphics = type(p) == "table" and rawget(p, "graphics")
      if type(graphics) ~= "table" then return end

      for key, legacy in pairs(legacyGraphicsOptions) do
        if rawget(graphics, legacy.key) ~= true then
          graphics[key] = getDefault(key, legacy.default)
        end
        graphics[legacy.key] = nil
      end
    end

    local migrated = {}
    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
        migrated[p] = true
      end
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v12, addon v26.
  --- Moves node settings into utilities.nodes.nameplates without changing saved choices.
  [12] = function()
    --- Migrates one profile's node settings to the current nested structure.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      local utilities = type(p) == "table" and rawget(p, "utilities")
      if type(utilities) ~= "table" then return end
      local legacyHighlights = rawget(utilities, "interactableNodeHighlights")
      local legacySparkles = rawget(utilities, "lootSparkles")
      local nodes = rawget(utilities, "nodes")
      if type(nodes) ~= "table" then
        nodes = {}
        utilities.nodes = nodes
      end
      local nameplates = rawget(nodes, "nameplates")
      if type(nameplates) ~= "table" then
        nameplates = {}
        nodes.nameplates = nameplates
      end

      --- Copies one saved option only when its new destination has no saved value.
      ---@param destination table Target config table.
      ---@param destinationKey string Target setting name.
      ---@param source table|nil Legacy config table.
      ---@param sourceKey string Legacy setting name.
      local function copyIfMissing(destination, destinationKey, source, sourceKey)
        if type(source) == "table" and rawget(destination, destinationKey) == nil then
          local value = rawget(source, sourceKey)
          if value ~= nil then destination[destinationKey] = value end
        end
      end

      copyIfMissing(nodes, "lootSparkles", legacyHighlights, "lootSparkles")
      copyIfMissing(nodes, "lootSparkles", legacyHighlights, "questItems")
      if rawget(nodes, "lootSparkles") == nil then
        if type(legacySparkles) == "table" then
          copyIfMissing(nodes, "lootSparkles", legacySparkles, "questItems")
        elseif type(legacySparkles) == "boolean" then
          nodes.lootSparkles = legacySparkles
        end
      end

      local masterKeys = { "nodeNameplates", "nodeIconsAndNameplates" }
      if rawget(nameplates, "enabled") == nil then
        for _, key in ipairs(masterKeys) do
          local value = type(legacyHighlights) == "table" and rawget(legacyHighlights, key)
          if value == nil then value = rawget(nodes, key) end
          if value ~= nil then
            nameplates.enabled = value
            break
          end
        end
      end
      local nameplateKeys = {
        { "ore", "nameplateOre", "sparkleOre" },
        { "herbs", "nameplateHerbs", "sparkleHerbs" },
        { "quest", "nameplateQuest", "sparkleQuest" },
        { "onlyInteractable", "onlyInteractableNameplates", "onlyInteractableNameplates" },
        { "textColor", "nodeNameplateTextColor", "nodeNameplateTextColor" }
      }
      for _, keys in ipairs(nameplateKeys) do
        local destinationKey, currentKey, oldKey = keys[1], keys[2], keys[3]
        if rawget(nameplates, destinationKey) == nil then
          local value = type(legacyHighlights) == "table" and rawget(legacyHighlights, currentKey)
          if value == nil then value = rawget(nodes, currentKey) end
          if value == nil then value = type(legacyHighlights) == "table"
            and rawget(legacyHighlights, oldKey) end
          if value == nil then value = type(legacySparkles) == "table" and rawget(legacySparkles, oldKey) end
          if value ~= nil then nameplates[destinationKey] = value end
        end
      end

      for _, key in ipairs(masterKeys) do nodes[key] = nil end
      for _, keys in ipairs(nameplateKeys) do
        nodes[keys[2]] = nil
        nodes[keys[3]] = nil
      end
      utilities.interactableNodeHighlights = nil
      utilities.lootSparkles = nil
    end

    local migrated = {}
    if Self.db.profiles then
      for _, p in pairs(Self.db.profiles) do
        migrateProfile(p)
        migrated[p] = true
      end
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end

    local global = Self.db.global
    if global then
      if rawget(global, "nodesSavedCVars") == nil then
        global.nodesSavedCVars = rawget(global, "interactableNodeHighlightsSavedCVars")
          or rawget(global, "lootSparklesSavedCVars")
      end
      global.interactableNodeHighlightsSavedCVars = nil
      global.lootSparklesSavedCVars = nil
    end
  end,
  -- Config v13, ships in addon v27.
  --- Renames Quest settings to Dialog in every profile, preserving legacy user choices.
  [13] = function()
    --- Moves legacy settings over the new defaults AceDB materializes in the active profile.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      if type(p) ~= "table" then return end
      local legacy = rawget(p, "quest")
      local dialog = rawget(p, "dialog")
      if type(dialog) ~= "table" then
        dialog = {}
        p.dialog = dialog
      end
      if type(legacy) == "table" then
        for key, value in pairs(legacy) do
          dialog[key] = value
        end
      end
      if rawget(dialog, "autoClickFirstOptionVendorOnly") == nil then
        dialog.autoClickFirstOptionVendorOnly = false
      end
      p.quest = nil
    end

    local migrated = {}
    for _, p in pairs(Self.db.profiles or {}) do
      migrateProfile(p)
      migrated[p] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v14, ships in addon v28.
  --- Moves casting-nameplate settings into Nameplates, preserving every profile's saved choices.
  [14] = function()
    --- Move the saved casting preference over AceDB defaults, leaving Paladin and new Combat settings intact.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      if type(p) ~= "table" then return end
      local legacy = rawget(p, "combat")
      if type(legacy) ~= "table" then return end
      if type(p.nameplates) ~= "table" then p.nameplates = {} end
      local value = rawget(legacy, "raiseCastingNameplates")
      if value ~= nil then p.nameplates.raiseCastingNameplates = value end
      legacy.raiseCastingNameplates = nil
    end

    local migrated = {}
    for _, p in pairs(Self.db.profiles or {}) do
      migrateProfile(p)
      migrated[p] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v15, ships in addon v30.
  --- Renames the vendor-only restriction to services-only and keeps existing Assist Tank Macro names.
  [15] = function()
    --- Moves renamed settings over any materialized AceDB defaults.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      if type(p) ~= "table" then return end
      local dialog = rawget(p, "dialog")
      if type(dialog) == "table" then
        local oldValue = rawget(dialog, "autoClickFirstOptionVendorOnly")
        if oldValue ~= nil then
          dialog.autoClickFirstOptionServicesOnly = oldValue
          dialog.autoClickFirstOptionVendorOnly = nil
        end
      end
      -- The default macro name became @TANK; enabled profiles keep the macro already on their bars.
      local combat = rawget(p, "combat")
      local assist = type(combat) == "table" and rawget(combat, "assistTankMacro")
      if type(assist) == "table" and rawget(assist, "enabled") == true and rawget(assist, "macroName") == nil then
        assist.macroName = "ASSIST_TANK"
      end
    end

    local migrated = {}
    for _, p in pairs(Self.db.profiles or {}) do
      migrateProfile(p)
      migrated[p] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v16, ships in addon v34.
  --- Remove unsupported grey-item flags and migrate one-time mail assignments in every saved profile.
  [16] = function()
    --- Remove flags whose saved status key or metadata identifies a grey item.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      local bag = type(p) == "table" and rawget(p, "listviewBag")
      if type(bag) ~= "table" then return end
      if type(rawget(bag, "mailAmounts")) == "table" then
        Self.ListviewBag:MigrateLegacyMailAmounts(bag)
      end
      if rawget(bag, "auctionIneligibleOverrides") == nil then
        bag.auctionIneligibleOverrides = {}
      end
      for _, field in ipairs({ "trashItems", "auctionItems", "bankItems", "mailItems" }) do
        local items = rawget(bag, field)
        if type(items) == "table" then
          for key, item in pairs(items) do
            -- The key is authoritative for matching, including legacy boolean entries.
            local quality
            if type(key) == "string" then quality = tonumber(key:match("\031(%d+)\031")) end
            if quality == nil and type(item) == "table"
              and (type(item.quality) == "number" or type(item.quality) == "string") then
              quality = tonumber(item.quality)
            end
            if quality == 0 then items[key] = nil end
          end
        end
      end
    end

    local migrated = {}
    for _, p in pairs(Self.db.profiles or {}) do
      migrateProfile(p)
      migrated[p] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v17, ships in addon v35.
  --- Move remembered Junk marks to exact item-variant keys and initialize temporary flag lists.
  [17] = function()
    --- Migrate a profile's Listview Bag Junk lists.
    ---@param p table|nil Saved profile.
    local function migrateProfile(p)
      local bag = type(p) == "table" and rawget(p, "listviewBag")
      if type(bag) ~= "table" then return end
      if type(rawget(bag, "trashItemsOnce")) ~= "table" then bag.trashItemsOnce = {} end
      if type(rawget(bag, "auctionItemsOnce")) ~= "table" then bag.auctionItemsOnce = {} end
      if type(rawget(bag, "bankItemsOnce")) ~= "table" then bag.bankItemsOnce = {} end
      if not Self.ListviewBag or type(Self.ListviewBag.MigrateLegacyJunkFlags) ~= "function" then
        for _, item in pairs(rawget(bag, "trashItems") or {}) do
          if type(item) == "table" and item.link then
            error("Listview Bag Junk migration is unavailable.")
          end
        end
        return
      end
      Self.ListviewBag:MigrateLegacyJunkFlags(bag)
    end
    local migrated = {}
    for _, p in pairs(Self.db.profiles or {}) do
      migrateProfile(p)
      migrated[p] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then
      migrateProfile(Self.db.profile)
    end
  end,
  -- Config v18, ships in addon v38.
  --- Initialize the opt-in ledger, split Mail/Sent actions, and retire removed filters without losing history.
  [18] = function()
    --- Preserve the former Inventory checkbox and combined Mailed recording choices.
    ---@param profile table Saved profile.
    local function migrateProfile(profile)
      Self.InventoryLog:MigrateProfileSettings(profile)
    end
    for _, profile in pairs(Self.db.profiles or {}) do migrateProfile(profile) end
    migrateProfile(Self.db.profile)
    --- Preserve character history and filters while splitting received Mail from outgoing Sent.
    ---@param character table Saved character data.
    local function migrateCharacter(character)
      Self.InventoryLog:MigrateCharacterSettings(character)
    end
    for _, character in pairs(Self.db.sv and Self.db.sv.char or {}) do migrateCharacter(character) end
    migrateCharacter(Self.db.char)
  end,
  -- Config v19, ships in addon v39.
  --- Clear old item flags and their queues before switching to variant-specific keys.
  [19] = function()
    local cleared = false
    --- Clear flag-specific data without materializing unrelated defaults.
    ---@param profile table|nil Saved profile.
    local function migrateProfile(profile)
      local bag = type(profile) == "table" and rawget(profile, "listviewBag")
      if type(bag) ~= "table" then return end
      for _, field in ipairs({
        "trashItems", "trashItemsOnce", "protectedItems", "auctionItems", "auctionItemsOnce",
        "bankItems", "bankItemsOnce", "mailItems", "mailAssignments", "mailQueues", "mailAmounts",
        "auctionIneligibleOverrides", "variantOverrides",
      }) do
        local value = rawget(bag, field)
        if type(value) == "table" and next(value) then cleared = true end
        bag[field] = nil
      end
    end
    local migrated = {}
    for _, profile in pairs(Self.db.profiles or {}) do
      migrateProfile(profile)
      migrated[profile] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then migrateProfile(Self.db.profile) end
    if cleared then
      prn("Listview Bag item flags and mail queues were cleared for the variant update. "
        .. "Reflag items, including protected items, before using Auto-Sell Junk.")
    end
    Self.db.global.listviewBagFlagResetVersion = 19
    migrateListviewBagOpening()
  end,
  -- Config v20, ships in addon v45.
  --- Clear shared flags and migrate inventory-log settings to source controls.
  [20] = function()
    local cleared = false
    --- Preserve an existing Banked choice without overriding an explicit Guild Banked choice.
    ---@param actions table|nil Saved recording or display preferences.
    local function splitBankActions(actions)
      if type(actions) == "table" and rawget(actions, "Guild Banked") == nil then
        local banked = rawget(actions, "Banked")
        if banked ~= nil then actions["Guild Banked"] = banked end
      end
    end
    --- Remove only old flag data, retaining recipients and unrelated preferences.
    ---@param profile table|nil Saved profile.
    local function clearProfile(profile)
      local log = type(profile) == "table" and rawget(profile, "inventoryLog")
      if type(log) == "table" then
        splitBankActions(rawget(log, "actionsToLog"))
        Self.InventoryLog:MigrateRecordingSources(profile)
      end
      local bag = type(profile) == "table" and rawget(profile, "listviewBag")
      if type(bag) ~= "table" then return end
      for _, field in ipairs({
        "protectedItems", "trashItems", "trashItemsOnce", "auctionItems", "auctionItemsOnce",
        "auctionIneligibleOverrides", "bankItems", "bankItemsOnce", "mailItems", "mailAssignments",
        "mailQueues", "mailAmounts", "variantOverrides",
      }) do
        local value = rawget(bag, field)
        if type(value) == "table" and next(value) then cleared = true end
        bag[field] = nil
      end
    end
    for _, profile in pairs(Self.db.profiles or {}) do clearProfile(profile) end
    clearProfile(Self.db.profile)
    --- Preserve each character's display filters and migrate identifiable historical actions.
    ---@param character table|nil Saved character.
    local function migrateCharacter(character)
      local log = type(character) == "table" and rawget(character, "inventoryLog")
      if type(log) == "table" then
        splitBankActions(rawget(log, "actions"))
        Self.InventoryLog:MigrateCharacterSettings(character)
      end
    end
    for _, character in pairs(Self.db.sv and Self.db.sv.char or {}) do migrateCharacter(character) end
    migrateCharacter(Self.db.char)
    if cleared then
      prn("Listview Bag flags and mail queues were cleared for per-character storage. "
        .. "Reflag items, including protected items, before using automatic selling.")
    end
  end,
  -- Config v21, ships in addon v56.
  --- Keep previously active cast raising enabled without activating disabled highlights.
  [21] = function()
    --- Migrate one profile's formerly independent cast-raising setting.
    ---@param profile table|nil Saved profile.
    local function migrateProfile(profile)
      local nameplates = type(profile) == "table" and rawget(profile, "nameplates")
      if type(nameplates) ~= "table" then return end
      if rawget(nameplates, "raiseCastingNameplates") == true and rawget(nameplates, "enabled") ~= true then
        nameplates.enabled = true
        if rawget(nameplates, "highlightEnemies") == true then nameplates.highlightEnemies = false end
      end
    end
    local migrated = {}
    for _, profile in pairs(Self.db.profiles or {}) do
      migrateProfile(profile)
      migrated[profile] = true
    end
    if Self.db.profile and not migrated[Self.db.profile] then migrateProfile(Self.db.profile) end
  end,
}

-- Version 1 predates this migration system entirely (no data shape changed getting to it), so it's the
-- only version allowed to have no migration function without being treated as unrecoverable.
CONFIG_RESET_POPUP = "SLACKHACKS_CONFIG_RESET"
StaticPopupDialogs[CONFIG_RESET_POPUP] = {
  text = "SlackHacks: your saved settings were reset to defaults because they were out of date or could not be loaded. Please review your settings.",
  button1 = OKAY,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  showAlert = true,
}

RESET_PROFILE_CONFIRM_POPUP = "SLACKHACKS_RESET_PROFILE_CONFIRM"
StaticPopupDialogs[RESET_PROFILE_CONFIRM_POPUP] = {
  text = "Are you sure you want to reset all SlackHacks settings for the current profile? This will wipe your profile settings and reset the addon (and may reload your UI).",
  button1 = YES,
  button2 = NO,
  OnAccept = function()
    resetCurrentProfileAndAddon()
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  showAlert = true,
}

function notifyConfigReset()
  StaticPopup_Show(CONFIG_RESET_POPUP)
end

function promptResetProfile()
  StaticPopup_Show(RESET_PROFILE_CONFIRM_POPUP)
end

-- Resets the current profile and reinitializes the entire addon state.
-- If an error occurs during reinitialization, it falls back to reloading the UI.
function resetCurrentProfileAndAddon()
  local ok, err = pcall(function()
    if Self.db then
      Self.db:ResetProfile()
      Self.db.global.configVersion = CONFIG_VERSION
      Self.db.global.addonVersion = getAddonVersion()
    end

    -- Reset addon state by disabling and re-enabling the addon and its modules
    Self:Disable()
    Self:Enable()

    local acr = LibStub("AceConfigRegistry-3.0", true)
    if acr then
      acr:NotifyChange("SlackHacks")
    end

    prn("profile and addon state have been reset to defaults.")
  end)

  if not ok then
    prn("error resetting addon (" .. tostring(err) .. "). Reloading UI...")
    ReloadUI()
  end
end

function hookResetProfileOption()
  if not (options and options.args and options.args.profiles and options.args.profiles.args) then
    return
  end
  local resetOpt = options.args.profiles.args.reset
  if resetOpt then
    resetOpt.func = function()
      promptResetProfile()
    end
    resetOpt.confirm = nil
  end
end

-- Resets the current profile back to defaults (leaves other profiles/characters alone, same as the
-- native AceDBOptions "Reset Profile" button) and informs the user via a popup.
function resetConfig(reason)
  log("Resetting SlackHacks config: " .. tostring(reason))
  if Self.db then
    Self.db:ResetProfile()
    Self.db.global.configVersion = CONFIG_VERSION
    Self.db.global.addonVersion = getAddonVersion()
  end
  notifyConfigReset()
end

function migrateConfig()
  local version = Self.db.global.configVersion or 0
  local pendingFlagReset = version == 19 and Self.db.global.listviewBagFlagResetVersion ~= 19
  local pendingBagOpening = version == 19 and Self.db.global.listviewBagOpeningVersion ~= 19
  if version == CONFIG_VERSION and not pendingFlagReset and not pendingBagOpening then
    return
  end
  if version > CONFIG_VERSION then
    -- Saved data is newer than this build of the addon (e.g. a downgrade/rollback) and can't be trusted.
    resetConfig("saved config version " .. version .. " is newer than CONFIG_VERSION " .. CONFIG_VERSION)
    return
  end
  local ok, err = pcall(function()
    -- Development builds already marked v19 current before this one-time flag reset was added.
    if pendingFlagReset then
      CONFIG_MIGRATIONS[19]()
      if version == CONFIG_VERSION then return end
    end
    if pendingBagOpening and not pendingFlagReset then
      migrateListviewBagOpening()
      if version == CONFIG_VERSION then return end
    end
    while version < CONFIG_VERSION do
      version = version + 1
      local migrate = CONFIG_MIGRATIONS[version]
      if migrate then
        migrate()
      elseif version > 1 then
        error("no migration function defined for config version " .. version)
      end
      Self.db.global.configVersion = version
    end
    -- Purge all previous errors during a config migration
    if Self.db.global and Self.db.global.logs and Self.db.global.logs.error then
      wipe(Self.db.global.logs.error)
    end
    if updateMinimapIcon then
      updateMinimapIcon()
    elseif Self.UpdateMinimapIcon then
      Self.UpdateMinimapIcon()
    end
  end)
  if not ok then
    resetConfig(err)
  end
end

-- Checks if the addon version has changed since the last load.
-- If updated, purges all previous errors and updates the stored addon version for maintenance.
function checkAddonVersionUpdate()
  if not Self.db or not Self.db.global then return end
  local currentVersion = getAddonVersion()
  local lastVersion = Self.db.global.addonVersion

  if lastVersion ~= currentVersion then
    if Self.db.global.logs and Self.db.global.logs.error then
      wipe(Self.db.global.logs.error)
    end
    if updateMinimapIcon then
      updateMinimapIcon()
    elseif Self.UpdateMinimapIcon then
      Self.UpdateMinimapIcon()
    end
  end

  Self.db.global.addonVersion = currentVersion
end

--Event Handlers
--- Initialize saved settings, options, and native integrations.
function Self:OnInitialize()
  -- A missing module is a load failure, not corrupt saved data; never reset settings for it.
  assert(Self.InventoryLog and type(Self.InventoryLog.GetItemIdentity) == "function",
    "Inventory Log failed to load; saved settings were not reset.")
  assert(Self.ListviewBag and type(Self.ListviewBag.MigrateLegacyJunkFlags) == "function",
    "Listview Bag failed to load; saved settings were not reset.")
  -- true = share one "Default" profile across all characters instead of a per-character profile
  local ok, err = pcall(function()
    -- Convert legacy opt-in before AceDB materializes enabled=false, so saved choices remain distinguishable.
    local saved = _G.SlackHacksDB
    local global = saved and saved.global
    local version = global and global.configVersion or 0
    for _, profile in pairs(saved and saved.profiles or {}) do
      Self.InventoryLog:MigrateProfileSettings(profile)
      if version <= 19 and (not global or global.listviewBagOpeningVersion ~= 19) then
        migrateListviewBagOpeningProfile(profile)
      end
    end
    Self.db = LibStub("AceDB-3.0"):New("SlackHacksDB", dbDefaults, true)
  end)
  if not ok or not Self.db then
    -- Saved variables were corrupted/unreadable: wipe and recreate from defaults rather than erroring out.
    prn("failed to load saved settings (" .. tostring(err) .. "), resetting to defaults.")
    _G.SlackHacksDB = nil
    Self.db = LibStub("AceDB-3.0"):New("SlackHacksDB", dbDefaults, true)
    notifyConfigReset()
  end

  -- One-time nudge for anyone still parked on an old auto-generated per-character profile (e.g. from
  -- before "Reset All Data" explicitly forced "Default", or a stale account predating this convention).
  local autoCharacterProfile = UnitName("player") .. " - " .. GetRealmName()
  if Self.db:GetCurrentProfile() == autoCharacterProfile then
    Self.db:SetProfile("Default")
  end

  registerOptions()
  Self:RegisterChatCommand("slack", handleSlashCommand)
  Self:RegisterChatCommand("slackhacks", handleSlashCommand)

  -- Disabling ActionCam warning/confirmation popup: https://github.com/mpstark/DynamicCam/blob/master/Core.lua#L628C1-L629C68
  -- As of a recent client update, this event is no longer dispatched to UIParent (or any other
  -- addon-visible frame) -- it's consumed internally by Blizzard_Game's own event dispatcher
  -- (Interface/AddOns/Blizzard_Game/Shared/EventRouting.lua), so UnregisterEvent on UIParent is a no-op.
  -- `GameEvent` is the (non-local, addon-accessible) table that owns that dispatcher.
  if GameEvent and GameEvent.UnregisterInternalEvent then
    GameEvent.UnregisterInternalEvent("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
  else
    UIParent:UnregisterEvent("EXPERIMENTAL_CVAR_CONFIRMATION_NEEDED")
  end
end

function isInitialized()
  -- Check for presence of last thing loaded at init
  return not not Self["configDialog"]
end