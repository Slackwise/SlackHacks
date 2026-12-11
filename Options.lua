local addonName, addonTable = ...
setfenv(1, _G.SlackHacks)

local ADDON_DISPLAY_NAME = "SlackHacks v" .. getAddonVersion()

dbDefaults = {
  global = {
    configVersion = CONFIG_VERSION,
    addonVersion = nil,
    logs = {
      debug = {},
      error = {},
      isDebugging = false,
      errorLoggingEnabled = true,
      logPurgeEnabled = true,
      logPurgeHours = 48,
    },
  },
  char = {
    quests = { hidden = {} },
    mounts = { enabled = false, defaults = {}, situations = {} },
    inventoryLog = { entries = {}, actions = {}, bindings = {}, categories = {} },
    listviewBag = {
      protectedItems = {}, trashItems = {}, trashItemsOnce = {}, auctionItems = {}, auctionItemsOnce = {},
      auctionIneligibleOverrides = {}, bankItems = {}, bankItemsOnce = {}, mailItems = {}, mailByProfile = {},
    },
    cache = {
      lastKnownGildedStashesRemaining = nil,
      lastKnownGildedStashesResetAt = nil
    },
    reminders = {
      talents = {
        -- Keyed by specialization ID. Loadouts are trait config IDs; nil means "Off" (contexts) or "Use Default"
        -- (mythics, keyed by Mythic+ challenge map ID; raidBosses, keyed by encounter ID).
        specs = {
          ["*"] = {
            contexts = {},
            perMythicEnabled = false,
            mythics = {},
            -- Additive defaults: existing character/spec choices are unchanged; boss-room reminders are opt-in.
            perRaidBossEnabled = false,
            raidBosses = {}
          }
        }
      }
    }
  },
  profile = {
    minimapIcon = {
      enabled = true,
      minimapPos = 220,
    },
    inventory = {
      autoSellGreyItems = false,
      autoRepair = false,
      autoRepairMode = "personal",
      hideBagsFrame = false
    },
    inventoryLog = {
      enabled = false,
      entriesToKeep = 3000,
      actionsToLog = { ["*"] = true },
      sourcesToLog = { ["*"] = true },
    },
    listviewBag = {
      enabled = false,
      interactions = { all = true, vendor = true, bank = true, auction = true, mail = true },
      clicks = { all = true, backpack = true, reagent = true, specialty = true },
      bagBindings = { backpack = true, allBags = true },
      flagFilters = { ["*"] = true },
      categoryFilters = { ["*"] = true },
      -- Retain the retired preference so existing profiles remain unchanged.
      trackCrestCurrencies = true,
      columnOrder = { "quantity", "name", "ilvl", "armorType", "armorSlot", "bind" },
      autoDepositBankItems = false,
      mailRecipients = {},
      essentialItems = { arrows = false, soulShards = false },
      customEssentialItems = {},
      autoSellMarkedItems = false,
      point = nil
    },
    controls = {
      maximumCameraZoom = false,
      enableDynamicCamera = false
    },
    -- Additive utility defaults preserve existing profiles and keep native loot features opt-in.
    utilities = {
      tomtomWayCommand = false,
      addIconPickerSearch = false,
      autoOpenLootContainers = { ["*"] = false },
      nodes = {
        lootSparkles = false,
        nameplates = {
          enabled = false,
          ore = false,
          herbs = false,
          quest = false,
          onlyInteractable = false,
          textColor = {
            r = 1,
            g = 0.88,
            b = 0.52
          }
        }
      }
    },
    graphics = {
      enabled = false,
      groundEffectDensity = 16,
      groundEffectFade = 70,
      groundEffectDist = 70,
      lodObjectFadeScale = 100,
      lodObjectCullSize = 15,
      terrainLodDist = 400,
      resampleAlwaysSharpen = false,
      reflectionMode = 0,
      weatherDensity = 2,
      hdrOutput = false,
      hdrFactor = 2.0,
      enableHDRBrightness = false,
      hdrBrightness = 203,
      enableHDRPeakBrightness = false,
      hdrPeakBrightness = 400
    },
    mouseRing = {
      enabled = false,
      showOutOfCombat = false,
      scale = 50,
      opacity = 100,
      color = { r = 1, g = 1, b = 1 }
    },
    dialog = {
      enabled = false,
      autoAccept = false,
      autoComplete = false,
      autoClickFirstOption = false,
      autoClickFirstOptionMythicOnly = false,
      autoClickFirstOptionServicesOnly = false,
      numberKeys = false,
      spacebar = false,
      questItemButton = false
    },
    -- New opt-in module; additive defaults do not alter any existing saved settings.
    quests = {
      enabled = false,
      showAvailable = false,
      showHidden = false,
      showNameplateObjectives = true,
      altClickHide = true,
      showUnexplored = true,
      showNormal = true,
      showClass = true,
      showDungeon = true,
      showPvP = true,
      showProfession = true,
      showItemStart = true,
      showSeasonal = true,
      showRepeatable = true,
      showBooks = true,
      enablePinTracking = false,
    },
    combat = {
      assistTankMacro = {
        enabled = false,
        macroName = "@TANK",
        macroCommands = "#showtooltip\n/assist [group] TANK\n/startattack",
        useCustomMacro = false,
        addFocusAssist = true,
        assistCurrentTarget = false,
        tankMarkSkull = true
      },
      paladin = {
        trackHolyShockCharges = false,
        onlyInCombat = false,
        point = "CENTER",
        relativePoint = "CENTER",
        x = 0,
        y = 0
      }
    },
    nameplates = {
      raiseCastingNameplates = false,
      enabled = false,
      highlightEnemies = false,
      colors = {
        caster = { r = 0, g = 1, b = 1 },
        miniboss = { r = 1, g = 0.1, b = 1 },
      }
    },
    windows = {
      enabled = false, -- overall switch for the whole Windows module
      movableToasts = false, -- adds Blizzard's toast popups (loot, mounts, achievements, etc.) as a draggable box in the real Edit Mode
      scalingZoneMap = false, -- adds a "Change Scale" slider to the Zone Map tab's menu and applies its saved scale
      movable = {
        enabled = false, -- drag registered Blizzard windows by their title bar
        modifierKey = "NONE", -- "NONE" | "SHIFT" | "CTRL" | "ALT" -- held to drag a registered frame
        savePositionStrategy = "permanent", -- "off" | "session" | "permanent"
        points = {}
      },
      scaling = {
        enabled = false, -- modifierKey + mouse wheel over a title bar resizes a registered frame
        modifierKey = "NONE", -- "NONE" | "SHIFT" | "CTRL" | "ALT" -- held to scale a registered frame
        saveStrategy = "permanent", -- "off" | "session" | "permanent"
        scales = {}
      }
    },
    minimap = {
      enabled = false,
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
      addonsInCompartment = false
    },
    reminders = {
      enabled = false,
      buffs = {
        enabled = false,
        point = "TOP",
        relativePoint = "TOP",
        x = 0,
        y = -130,
        iconSize = 150,
        iconGap = 6,
        showGlow = true,
        showIfExpiring = true,
        durationPosition = "below",
        lastUsedItems = {},
        contentTypes = {
          mythicDungeons = true,
          nonLfrRaids = true
        },
        categories = {
          food = true,
          flask = true,
          oil = true,
          rune = false
        }
      },
      talents = {
        enabled = false,
        -- Position of the switch-talents prompt.
        prompt = {
          point = "TOP",
          relativePoint = "TOP",
          x = 0,
          y = -60
        }
      }
    },
    selfVendor = {
      enabled = false,
      source = "icyveins",
      requirePrefix = false,
      chatPrefix = "!",
      guildOnly = false,
      autoTradeMode = 0,
      autoTradeOffAfterGroup = false,
      modes = {
        [Enum.SelfVendorMode.CONSUMABLES] = { enabled = false },
        [Enum.SelfVendorMode.FLASK] = { enabled = false },
        [Enum.SelfVendorMode.OIL] = { enabled = false },
        [Enum.SelfVendorMode.AUGMENT_RUNES] = { enabled = false, runeQuantity = 5 },
        [Enum.SelfVendorMode.AUGMENTS] = { enabled = false },
        [Enum.SelfVendorMode.VANTUS_RUNE] = { enabled = false },
      }
    },
    infoDisplay = {
      enabled = false,
      raidStatus = {
        enabled = false,
        onlyRaidLeader = false,
        difficulties = { lfr = false, normal = true, heroic = true, mythic = true },
        reportDestination = "group",
        fitToContent = true, width = 655, height = 420,
        point = "CENTER", relativePoint = "CENTER", x = 0, y = 0,
        food = true, flask = true, rune = false, vantus = false,
        intellect = true, attackPower = true, stamina = true,
        versatility = true, mastery = true, movement = true,
      },
      weeklies = {
        enabled = false,
        trackDelves = false
      },
      charSheet = {
        enabled = false,
        gearStats = true,
        itemLevel = true,
        upgradeTrack = true,
        maxUpgradeStar = false,
        slotWatermark = true,
        secondaryStats = true,
        tertiaryStats = false,
        itemStats = true,
        highWatermarkColoring = true,
        enchants = true,
        gemSockets = true,
      },
      guildieList = {
        enabled = false,
        lockPosition = false,
        nonInteractive = false,
        minimized = false,
        fitToContent = true,
        opacity = 0.5, -- Edit Mode's default DamageMeter "Background Transparency" (50 -> 0.5 alpha).
        sortBy = "name", -- "name" or "zone"
        showInstanceIcons = true,
        showRankIcons = true,
        showFactionIcons = true,
        factionIconsOppositeOnly = true,
        showGroupIcons = true,
        point = "CENTER",
        relativePoint = "CENTER",
        x = 0,
        y = 0,
        width = 260,
        height = 200,
      },
      friendsList = {
        enabled = false,
        lockPosition = false,
        nonInteractive = false,
        minimized = false,
        fitToContent = true,
        opacity = 0.5, -- Edit Mode's default DamageMeter "Background Transparency" (50 -> 0.5 alpha).
        sortBy = "name", -- "name" (the friends list's order) or "zone"
        onlyFavorites = false,
        onlyWoW = true,
        onlySameWoWVersion = false, -- Only applies while onlyWoW is on.
        showInstanceIcons = true,
        showGameIcons = true,
        showFactionIcons = true,
        factionIconsOppositeOnly = true,
        showGroupIcons = true,
        point = "CENTER",
        relativePoint = "CENTER",
        x = 280, -- Beside the Guildie List's default spot rather than on top of it.
        y = 0,
        width = 300,
        height = 200,
      },
      -- The Players Online window that stacks the Friends and Guildie lists (InfoDisplay.lua).
      playersOnline = {
        stacked = false,
        lockPosition = false,
        nonInteractive = false,
        stackOrder = "friends", -- "friends" (Friends, Guildies) or "guildies" (Guildies, Friends)
        minimized = false,
        opacity = 0.5, -- Edit Mode's default DamageMeter "Background Transparency".
        fitToContent = true,
        collapsed = { friends = false, guildies = false }, -- Per-list section collapse state.
        point = "CENTER",
        relativePoint = "CENTER",
        x = 0,
        y = 0,
        width = 300,
        height = 300,
      }
    }
  }
}

-- Documentation for AceConfig "Options" tables: https://www.wowace.com/projects/ace3/pages/ace-config-3-0-options-tables

WIP_MODULES = {
  {
    key = { "reminders", "buffs" },
    name = "Consumable Buff Reminders",
    enableOptions = { { "enabled" } },
    disable = function()
      if Self.db and Self.db.profile and Self.db.profile.reminders then
        Self.db.profile.reminders.buffs.enabled = false
      end
      if Self.Buffs and Self.Buffs.Refresh then
        Self.Buffs:Refresh()
      end
    end
  },
  {
    key = "nameplates",
    name = "Nameplates",
    enableOptions = { { "raiseCastingNameplates" }, { "enabled" }, { "highlightEnemies" } },
    --- Disable casting-nameplate changes and clear active tracking.
    disable = function()
      if Self.db and Self.db.profile and Self.db.profile.nameplates then
        Self.db.profile.nameplates.raiseCastingNameplates = false
        Self.db.profile.nameplates.enabled = false
      end
      if Self.Nameplates then Self.Nameplates:Disable() end
    end
  },
  {
    key = { "combat", "paladin" },
    name = "Paladin",
    enableOptions = { { "trackHolyShockCharges" } },
    --- Disable the experimental Paladin tracker without affecting other Combat features.
    disable = function()
      if Self.db and Self.db.profile and Self.db.profile.combat then
        Self.db.profile.combat.paladin.trackHolyShockCharges = false
      end
      if Self.ChargeTracking and Self.ChargeTracking.Refresh then
        Self.ChargeTracking:Refresh()
      end
    end
  },
}

RETAIL_MODULES = {
  { key = "reminders", name = "Reminders" },
  { key = "vendor", name = "Self Vendor" },
  { key = { "infoDisplay", "weeklies" }, name = "Weeklies" },
}

-- Modules that need Retail's modern UI, which WoW Forever shares since it's built on the Retail client.
RETAIL_OR_FOREVER_MODULES = {
  { key = { "infoDisplay", "guildieList" }, name = "Guildie List" },
  { key = { "infoDisplay", "friendsList" }, name = "Friends List" },
}

-- mod.key is a plain string for a top-level options.args entry, or a table of keys to walk through
-- nested .args groups (e.g. {"inventory", "listviewBag"} ).
local function resolveOptionGroup(key)
  if type(key) == "string" then
    return options and options.args and options.args[key]
  end
  local group = options and options.args and options.args[key[1]]
  for i = 2, #key do
    group = group and group.args and group.args[key[i]]
  end
  return group
end

--- Ask for confirmation before turning on an experimental feature, but never when disabling it.
---@param _ table AceConfig option info.
---@param value boolean Requested enabled state.
---@return string|nil Warning text when enabling, or nil to skip confirmation.
local function confirmWIPEnable(_, value)
  if value then
    return "This is a Work In Progress (WIP) module and may not function correctly currently. Are you sure you want to enable it?"
  end
end

--- Decorate WIP groups and require confirmation for their feature-enabling checkboxes.
local function applyWIPOptionsDecoration()
  for _, mod in ipairs(WIP_MODULES) do
    local group = resolveOptionGroup(mod.key)
    if group then
      if not group.name:find("%(WIP%)") then
        group.name = "(WIP) " .. group.name
      end
      local originalDesc = group.desc or ""
      if not originalDesc:find("%[Work in Progress%]") then
        group.desc = "|cffff8000[Work in Progress]|r " .. originalDesc
      end
      group.icon = 134070
      for _, path in ipairs(mod.enableOptions or {}) do
        local option = group
        for _, key in ipairs(path) do
          option = option.args[key]
        end
        option.confirm = confirmWIPEnable
      end
      if group.args then
        -- In AceConfigDialog, negative orders sort AFTER positive orders (designed for bottom/footer buttons).
        -- To put something at the very top, order must be >= 0 and smaller than any positive order.
        -- Shift all existing non-negative args up by 1, and set wipWarning order = 0.
        for key, arg in pairs(group.args) do
          if key ~= "wipWarning" and type(arg) == "table" and type(arg.order) == "number" and arg.order >= 0 then
            arg.order = arg.order + 1
          end
        end

        group.args.wipWarning = {
          name = "|cffff8000Warning:|r This module is a work in progress and currently experimental. Use |cffffffff/slack wipoff|r to disable all WIP modules.",
          type = "description",
          order = 0
        }
      end
    end
  end
end

--- Ask before enabling Blizzard-frame modifications while EllesmereUI is loaded.
---@param _ table AceConfig option info.
---@param value boolean Requested enabled state.
---@return string|nil Warning text when confirmation is required.
local function confirmEllesmereUIEnable(_, value)
  if not value then return end
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
  if isLoaded and isLoaded("EllesmereUI") then
    return "EllesmereUI detected. This module modifies the standard Blizzard frames and will likely not work with your interface. Are you sure you want to enable it?"
  end
end

--- Require compatibility confirmation on controls that activate Blizzard-frame modifications.
local function applyEllesmereUIConfirmations()
  local paths = {
    { "inventory", "hideBagsFrame" },
    { "inventory", "listviewBag", "enabled" },
    { "minimap", "enabled" },
    { "infoDisplay", "weeklies", "enabled" },
    { "infoDisplay", "charSheet", "enabled" },
    { "windows", "enabled" },
    { "windows", "movableToasts" },
    { "windows", "scalingZoneMap" },
    { "windows", "movable", "enabled" },
    { "windows", "scaling", "enabled" },
  }
  for _, path in ipairs(paths) do
    local option = options
    for _, key in ipairs(path) do option = option.args[key] end
    option.confirm = confirmEllesmereUIEnable
  end
  --- Preserve the WIP warning and include the compatibility warning when EllesmereUI is loaded.
  ---@param info table AceConfig option info.
  ---@param value boolean Requested enabled state.
  ---@return string|nil Applicable warnings, or nil when disabling.
  local function confirmWIPAndEllesmere(info, value)
    local wipWarning = confirmWIPEnable(info, value)
    local compatibilityWarning = confirmEllesmereUIEnable(info, value)
    if compatibilityWarning then return wipWarning .. "\n\n" .. compatibilityWarning end
    return wipWarning
  end
  options.args.nameplates.args.raiseCastingNameplates.confirm = confirmWIPAndEllesmere
  options.args.nameplates.args.enabled.confirm = confirmWIPAndEllesmere
  options.args.nameplates.args.highlightEnemies.confirm = confirmWIPAndEllesmere
  -- The parent switch can reactivate these modules without touching their own checkboxes.
  --- Warn when enabling Info Display would also activate a potentially conflicting child.
  ---@param info table AceConfig option info.
  ---@param value boolean Requested enabled state.
  ---@return string|nil Compatibility warning, or nil.
  options.args.infoDisplay.args.enabled.confirm = function(info, value)
    if db.profile.infoDisplay.charSheet.enabled or db.profile.infoDisplay.weeklies.enabled then
      return confirmEllesmereUIEnable(info, value)
    end
  end
end

local function hideNonRetailOptions()
  for _, mod in ipairs(RETAIL_MODULES) do
    local group = resolveOptionGroup(mod.key)
    if group then
      group.hidden = function() return not isRetail() end
    end
  end
  for _, mod in ipairs(RETAIL_OR_FOREVER_MODULES) do
    local group = resolveOptionGroup(mod.key)
    if group then
      group.hidden = function() return not isRetailOrForever() end
    end
  end
end

--- Toggle the options window, or open it at a specific group without closing it.
---@param ... string Option-group keys to select.
function openOptions(...)
  local selectGroup = select("#", ...) > 0
  local acd
  if selectGroup then
    acd = LibStub("AceConfigDialog-3.0")
    acd:SelectGroup("SlackHacks", ...)
  end

  -- The untargeted options action toggles an already open panel.
  if not selectGroup and SettingsPanel and SettingsPanel:IsShown() then
    HideUIPanel(SettingsPanel)
    return
  end

  local categoryID = Self.configCategoryID or (Self.configDialog and Self.configDialog.name)
  if Settings and Settings.OpenToCategory and categoryID and not InCombatLockdown() then
    Settings.OpenToCategory(categoryID)
    return
  end

  if InterfaceOptionsFrame_OpenToCategory and Self.configDialog and not InCombatLockdown() then
    if not selectGroup and InterfaceOptionsFrame and InterfaceOptionsFrame:IsShown() then
      InterfaceOptionsFrame:Hide()
      return
    end
    InterfaceOptionsFrame_OpenToCategory(Self.configDialog)
    return
  end

  acd = acd or LibStub("AceConfigDialog-3.0")
  if not selectGroup and acd.OpenFrames and acd.OpenFrames["SlackHacks"] and acd.OpenFrames["SlackHacks"]:IsShown() then
    acd:Close("SlackHacks")
  else
    acd:Open("SlackHacks")
  end
end
toggleOptions = openOptions

function reportBugs()
  if Self.Debug and Self.Debug.ReportErrors then
    Self.Debug:ReportErrors()
  end
end

-----------------------------------------------------------------------
-- Minimap Addon Icon (LibDBIcon) & Context Menu
-----------------------------------------------------------------------

local MINIMAP_ICON_NAME = "SlackHacksErrorLog"
local minimapLDBObj = nil

local function isListviewBagActive()
  local profile = Self.db and Self.db.profile
  return profile and profile.listviewBag and profile.listviewBag.enabled
end

local function toggleListviewBag()
  local profile = Self.db and Self.db.profile
  if not profile then return end
  if not profile.listviewBag then profile.listviewBag = {} end
  local newState = not profile.listviewBag.enabled
  profile.listviewBag.enabled = newState
  if newState then
    if Self.ListviewBag then Self.ListviewBag:Enable() end
  else
    if Self.ListviewBag then Self.ListviewBag:Disable() end
  end
  local acr = LibStub and LibStub("AceConfigRegistry-3.0", true)
  if acr then acr:NotifyChange("SlackHacks") end
end

local function isSquareMinimapActive()
  local profile = Self.db and Self.db.profile
  return profile and profile.minimap and profile.minimap.enabled and profile.minimap.shape == "square"
end

local function toggleSquareMinimap()
  local profile = Self.db and Self.db.profile
  if not profile then return end
  if not profile.minimap then profile.minimap = {} end
  local isSquare = profile.minimap.enabled and profile.minimap.shape == "square"
  if isSquare then
    profile.minimap.shape = "circle"
    if Self.Minimap then Self.Minimap:Refresh() end
  else
    profile.minimap.enabled = true
    profile.minimap.shape = "square"
    if Self.Minimap then
      Self.Minimap:Enable()
      Self.Minimap:Refresh()
    end
  end
  local acr = LibStub and LibStub("AceConfigRegistry-3.0", true)
  if acr then acr:NotifyChange("SlackHacks") end
end

--- Returns whether Gear Stats overlays are currently showing (the Info Display, Char Sheet and Gear Stats are all on).
---@return boolean active
local function isGearStatsActive()
  local infoDisplay = Self.db and Self.db.profile.infoDisplay
  return (infoDisplay and infoDisplay.enabled and infoDisplay.charSheet.enabled and infoDisplay.charSheet.gearStats)
    and true or false
end

--- Minimap toggle for Gear Stats. Turning it on also turns on whatever it depends on (the Info Display master
--- switch and the Char Sheet module); turning it off only hides Gear Stats so the other Info Display features stay.
local function toggleGearStats()
  if not Self.db or not Self.CharSheet or not Self.InfoDisplay then return end
  local infoDisplay = Self.db.profile.infoDisplay
  if isGearStatsActive() then
    Self.CharSheet:SetGearStatsEnabled(false)
    return
  end
  -- Enable the Char Sheet first so the master switch's sub-module Enable() doesn't immediately abort it.
  if not infoDisplay.charSheet.enabled then Self.CharSheet:SetCharSheetEnabled(true) end
  if not infoDisplay.enabled then Self.InfoDisplay:SetEnabled(true) end
  Self.CharSheet:SetGearStatsEnabled(true)
end

local function isMouseRingActive()
  local profile = Self.db and Self.db.profile
  return profile and profile.mouseRing and profile.mouseRing.enabled
end

local function toggleMouseRing()
  local profile = Self.db and Self.db.profile
  if not profile then return end
  if not profile.mouseRing then profile.mouseRing = {} end
  local newState = not profile.mouseRing.enabled
  profile.mouseRing.enabled = newState
  if Self.MouseRing then Self.MouseRing:SetEnabled(newState) end
  local acr = LibStub and LibStub("AceConfigRegistry-3.0", true)
  if acr then acr:NotifyChange("SlackHacks") end
end

--- Returns whether the Delves weekly tracker is showing (the Info Display, Weeklies and Track Delves are all on).
---@return boolean active
local function isTrackDelvesActive()
  local infoDisplay = Self.db and Self.db.profile.infoDisplay
  return (infoDisplay and infoDisplay.enabled and infoDisplay.weeklies.enabled and infoDisplay.weeklies.trackDelves)
    and true or false
end

--- Minimap toggle for the Delves tracker. Turning it on also turns on the Info Display master switch and the
--- Weeklies module; turning it off disables Weeklies and Track Delves but leaves the rest of the Info Display alone.
local function toggleTrackDelves()
  if not Self.db or not Self.Weeklies or not Self.InfoDisplay then return end
  local newState = not isTrackDelvesActive()
  -- Save Weeklies' settings before the master switch enables sub-modules, so its Enable() isn't aborted.
  Self.Weeklies:SetTrackDelves(newState)
  Self.Weeklies:SetEnabled(newState)
  if newState and not Self.db.profile.infoDisplay.enabled then Self.InfoDisplay:SetEnabled(true) end
  local acr = LibStub and LibStub("AceConfigRegistry-3.0", true)
  if acr then acr:NotifyChange("SlackHacks") end
end

--- Returns a minimap checkbox's "is checked" callback for a Players Online list (Friends or Guildie List): checked
--- while both the Info Display master switch and the list are on.
---@param key string The list's `infoDisplay` settings key: "friendsList" or "guildieList".
---@return fun(): boolean isActive
local function listActiveChecker(key)
  return function()
    local infoDisplay = Self.db and Self.db.profile.infoDisplay
    return (infoDisplay and infoDisplay.enabled and infoDisplay[key].enabled) and true or false
  end
end

--- Returns a minimap checkbox's toggle callback for a Players Online list. Turning a list on also turns on the Info
--- Display master switch; turning it off only disables that list.
---@param key string The list's `infoDisplay` settings key: "friendsList" or "guildieList".
---@param moduleName string The list's AceModule name on Self: "FriendsList" or "GuildieList".
---@return fun() toggle
local function listToggler(key, moduleName)
  local isActive = listActiveChecker(key)
  return function()
    local listModule = Self[moduleName]
    if not Self.db or not listModule or not Self.InfoDisplay then return end
    local newState = not isActive()
    -- Saved before the master switch enables sub-modules, so the list's Enable() isn't aborted.
    listModule:SetEnabled(newState)
    if newState and not Self.db.profile.infoDisplay.enabled then Self.InfoDisplay:SetEnabled(true) end
  end
end

local isFriendsListActive, toggleFriendsList = listActiveChecker("friendsList"), listToggler("friendsList", "FriendsList")
local isGuildieListActive, toggleGuildieList = listActiveChecker("guildieList"), listToggler("guildieList", "GuildieList")
local isRaidStatusActive = listActiveChecker("raidStatus")

--- Returns whether the Raid Status report is available on this client.
---@return boolean active Whether the module and its master switch are enabled.
local function canReportRaidStatus()
  return isRetail() and Self.RaidStatus and Self.RaidStatus:IsEnabled()
    and isRaidStatusActive() and Self.RaidStatus:IsAvailable() or false
end

--- Runs the same Raid Status report as the keybinding.
local function reportRaidStatus()
  Self.RaidStatus:RequestReport()
end

--- Opens the Raid Status window without sending a report.
local function openRaidStatus()
  Self.RaidStatus:RequestWindow()
end

local function openMinimapContextMenu(anchor)
  if InCombatLockdown() then return end
  if GameTooltip then GameTooltip:Hide() end

  if MenuUtil and MenuUtil.CreateContextMenu then
    MenuUtil.CreateContextMenu(anchor, function(owner, rootDescription)
      rootDescription:CreateTitle(ADDON_DISPLAY_NAME)
      rootDescription:CreateButton("Options", function()
        openOptions()
      end)
      rootDescription:CreateButton("Report Bugs", function()
        reportBugs()
      end)
      if canReportRaidStatus() then
        rootDescription:CreateButton("Report Raid Status", reportRaidStatus)
        rootDescription:CreateButton("Open Raid Status Window", openRaidStatus)
      end
      rootDescription:CreateCheckbox("Listview Bag", isListviewBagActive, toggleListviewBag)
      rootDescription:CreateCheckbox("Square Minimap", isSquareMinimapActive, toggleSquareMinimap)
      rootDescription:CreateCheckbox("Display Gear Stats", isGearStatsActive, toggleGearStats)
      if isRetailOrForever() then
        rootDescription:CreateCheckbox("Friends List", isFriendsListActive, toggleFriendsList)
        rootDescription:CreateCheckbox("Guildies List", isGuildieListActive, toggleGuildieList)
      end
      rootDescription:CreateCheckbox("Mouse Ring", isMouseRingActive, toggleMouseRing)
      rootDescription:CreateCheckbox("All NPC Auto-Interacts", isAllDialogAutomationEnabled, toggleAllDialogAutomation)
      if isRetail and isRetail() then
        rootDescription:CreateCheckbox("Track Delve Weeklies", isTrackDelvesActive, toggleTrackDelves)
      end
    end)
    return
  end

  local menuList = {
    { text = ADDON_DISPLAY_NAME, isTitle = true, notCheckable = true },
    { text = "Options", func = function() openOptions() end, notCheckable = true },
    { text = "Report Bugs", func = function() reportBugs() end, notCheckable = true },
    { text = "Listview Bag", checked = isListviewBagActive, func = toggleListviewBag, isNotRadio = true, keepShownOnClick = true },
    { text = "Square Minimap", checked = isSquareMinimapActive, func = toggleSquareMinimap, isNotRadio = true, keepShownOnClick = true },
    { text = "Display Gear Stats", checked = isGearStatsActive, func = toggleGearStats, isNotRadio = true, keepShownOnClick = true },
    { text = "Mouse Ring", checked = isMouseRingActive, func = toggleMouseRing, isNotRadio = true, keepShownOnClick = true },
    { text = "All NPC Auto-Interacts", checked = isAllDialogAutomationEnabled, func = toggleAllDialogAutomation, isNotRadio = true, keepShownOnClick = true },
  }
  if canReportRaidStatus() then
    table.insert(menuList, 4, {
      text = "Report Raid Status",
      func = reportRaidStatus,
      notCheckable = true,
    })
    table.insert(menuList, 5, {
      text = "Open Raid Status Window",
      func = openRaidStatus,
      notCheckable = true,
    })
  end
  if isRetail and isRetail() then
    table.insert(menuList, {
      text = "Track Delve Weeklies",
      checked = isTrackDelvesActive,
      func = toggleTrackDelves,
      isNotRadio = true,
      keepShownOnClick = true,
    })
  end
  local menuFrame = CreateFrame("Frame", "SlackHacksMinimapContextMenu", UIParent, "UIDropDownMenuTemplate")
  EasyMenu(menuList, menuFrame, "cursor", 0, 0, "MENU")
end

local function ensureMinimapBadge(button)
  if button.errorBadge then return button.errorBadge end

  local badge = CreateFrame("Frame", nil, button)
  badge:SetFrameLevel(button:GetFrameLevel() + 5)
  badge:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)
  badge:SetSize(16, 16)

  local bg = badge:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints(badge)
  bg:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
  bg:SetVertexColor(0.85, 0.08, 0.08, 0.95)
  badge.bg = bg

  local countText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  countText:SetFontObject(NumberFontNormalSmall or GameFontHighlightSmall)
  countText:SetPoint("CENTER", badge, "CENTER", 0, 0)
  countText:SetTextColor(1, 1, 1, 1)
  badge.countText = countText

  button.errorBadge = badge
  return badge
end

--- Runs the shared minimap and compartment click action.
---@param button Frame - Anchor for the quick toggle menu.
---@param mouseButton string - Clicked mouse button.
local function onMinimapIconClick(button, mouseButton)
  if mouseButton == "RightButton" then
    openMinimapContextMenu(button)
  else
    local list = (Self.Debug and Self.Debug.GetErrorLog and Self.Debug:GetErrorLog())
      or (errorLogTable and errorLogTable()) or {}
    if #list > 0 and Self.Debug and Self.Debug.ShowWindow then
      Self.Debug:ShowWindow()
    else
      openOptions()
    end
  end
end

--- Populates the shared minimap and compartment tooltip.
---@param tooltip GameTooltip - Tooltip to populate.
local function populateMinimapIconTooltip(tooltip)
  local list = (Self.Debug and Self.Debug.GetErrorLog and Self.Debug:GetErrorLog())
    or (errorLogTable and errorLogTable()) or {}
  local count = #list
  tooltip:AddLine(ADDON_DISPLAY_NAME, 1, 0.82, 0)
  if count > 0 then
    tooltip:AddLine(" ")
    if count == 1 then
      tooltip:AddLine("You have 1 un-reported error in SlackHacks.", 1, 0.3, 0.3, true)
    else
      tooltip:AddLine(("You have %d un-reported errors in SlackHacks."):format(count), 1, 0.3, 0.3, true)
    end
    tooltip:AddLine("Left-click: Open error report window", 0.8, 0.8, 0.8)
  else
    tooltip:AddLine("Left-click: Open options", 0.8, 0.8, 0.8)
  end
  tooltip:AddLine("Right-click: Quick toggle menu", 0.8, 0.8, 0.8)
end

--- Shows the shared tooltip on a minimap or compartment button.
---@param button Frame - Hovered button.
local function onMinimapIconEnter(button)
  GameTooltip:SetOwner(button, "ANCHOR_BOTTOMLEFT")
  populateMinimapIconTooltip(GameTooltip)
  GameTooltip:Show()
end

--- Hides the shared minimap and compartment tooltip.
local function onMinimapIconLeave()
  GameTooltip:Hide()
end

--- Handles the global click callback named in the addon metadata.
---@param addonName string - Addon name supplied by Blizzard.
---@param mouseButton string - Clicked mouse button.
function _G.SlackHacks_OnAddonCompartmentClick(addonName, mouseButton)
  onMinimapIconClick(AddonCompartmentFrame, mouseButton)
end

--- Handles the global hover callback named in the addon metadata.
---@param addonName string - Addon name supplied by Blizzard.
---@param button Frame - Hovered compartment menu button.
function _G.SlackHacks_OnAddonCompartmentEnter(addonName, button)
  onMinimapIconEnter(button)
end

--- Handles the global leave callback named in the addon metadata.
---@param addonName string - Addon name supplied by Blizzard.
---@param button Frame - Compartment menu button being left.
function _G.SlackHacks_OnAddonCompartmentLeave(addonName, button)
  onMinimapIconLeave()
end

--- Registers the broker icon using the same actions as the native compartment entry.
local function initMinimapIcon()
  local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
  local ldbi = LibStub and LibStub("LibDBIcon-1.0", true)
  if not ldb or not ldbi then return end

  if not minimapLDBObj then
    minimapLDBObj = ldb:NewDataObject(MINIMAP_ICON_NAME, {
      type = "data source",
      text = ADDON_DISPLAY_NAME,
      icon = SLACKHACKS_ICON,
      OnClick = onMinimapIconClick,
      OnTooltipShow = populateMinimapIconTooltip,
      OnEnter = onMinimapIconEnter,
      OnLeave = onMinimapIconLeave,
    })
  end

  if not ldbi:IsRegistered(MINIMAP_ICON_NAME) then
    local iconDB = (db and db.profile and db.profile.minimapIcon)
      or (Self.db and Self.db.profile and Self.db.profile.minimapIcon)
      or { enabled = true, minimapPos = 220 }
    ldbi:Register(MINIMAP_ICON_NAME, minimapLDBObj, iconDB)
  end
end

function updateMinimapIcon()
  local ldbi = LibStub and LibStub("LibDBIcon-1.0", true)
  if not ldbi then return end

  if not ldbi:IsRegistered(MINIMAP_ICON_NAME) then
    initMinimapIcon()
  end

  local list = (Self.Debug and Self.Debug.GetErrorLog and Self.Debug:GetErrorLog())
    or (errorLogTable and errorLogTable()) or {}
  local count = #list
  local button = ldbi:GetMinimapButton(MINIMAP_ICON_NAME)

  local isIconEnabled = true
  if db and db.profile and db.profile.minimapIcon then
    if db.profile.minimapIcon.enabled ~= nil then
      isIconEnabled = db.profile.minimapIcon.enabled
    end
  elseif Self.db and Self.db.profile and Self.db.profile.minimapIcon then
    if Self.db.profile.minimapIcon.enabled ~= nil then
      isIconEnabled = Self.db.profile.minimapIcon.enabled
    end
  end

  local shouldShow = count > 0 or isIconEnabled

  if shouldShow then
    if button then
      if count > 0 then
        local badge = ensureMinimapBadge(button)
        if count > 99 then
          badge.countText:SetText("99+")
          badge:SetSize(22, 16)
        elseif count >= 10 then
          badge.countText:SetText(tostring(count))
          badge:SetSize(18, 16)
        else
          badge.countText:SetText(tostring(count))
          badge:SetSize(16, 16)
        end
        badge:Show()
      elseif button.errorBadge then
        button.errorBadge:Hide()
      end
    end
    ldbi:Show(MINIMAP_ICON_NAME)
  else
    if button and button.errorBadge then
      button.errorBadge:Hide()
    end
    ldbi:Hide(MINIMAP_ICON_NAME)
  end
end
Self.UpdateMinimapIcon = updateMinimapIcon

local function getWIPModuleNames()
  local names = {}
  for _, mod in ipairs(WIP_MODULES) do
    table.insert(names, mod.name)
  end
  return table.concat(names, ", ")
end

local function printSlashHelp()
  print(grey(icon(16)) .. " " .. color("FFD100")(ADDON_DISPLAY_NAME .. " Slash Commands:") .. "")
  print("  " .. color("FFFFFF")("/slack") .. " - Open the SlackHacks config window")
  print("  " .. color("FFFFFF")("/slack help") .. " - Show this list of slash commands")
  print("  " .. color("FFFFFF")("/slack debug") .. " - Toggle debug mode on/off")
  print("  " .. color("FFFFFF")("/slack bugs") .. " - View and report error logs")
  print("  " .. color("FFFFFF")("/slack reset") .. " - Reset profile and addon state to defaults")
  print("  " .. color("FFFFFF")("/slack wipoff") .. " - Disable work-in-progress modules (" .. getWIPModuleNames() .. ")")
  print("  " .. color("FFFFFF")("/slack bind") .. " - Apply configured static binding presets")
  print("  " .. color("FFFFFF")("/slack vend <mode>") .. " - Set Self Vendor's Automatic Trade Response (e.g. vantus, flask, buffs, off)")
end

function disableWIPModules()
  if not Self.db or not Self.db.profile then return end

  for _, mod in ipairs(WIP_MODULES) do
    if mod.disable then
      -- pcall'd so one module erroring out can't abort the loop and leave the remaining WIP
      -- modules (and the options UI refresh below) never touched.
      local ok, err = pcall(mod.disable)
      if not ok then
        geterrorhandler()(("SlackHacks: error disabling WIP module '%s': %s"):format(mod.name, tostring(err)))
      end
    end
  end

  local acr = LibStub("AceConfigRegistry-3.0", true)
  if acr then
    acr:NotifyChange("SlackHacks")
  end

  prn("disabled all WIP modules (" .. getWIPModuleNames() .. ").")
end

--- Handle slash commands.
---@param input string|nil - Command text following /slack or /slackhacks.
function handleSlashCommand(input)
  local command = strlower(strtrim(input or ""))
  -- "vendor" and "trade" are undocumented aliases of "vend"; everything after the word is the mode.
  local vendCommand, vendArguments = command:match("^(%S+)%s*(.*)$")
  if vendCommand == "vend" or vendCommand == "vendor" or vendCommand == "trade" then
    Self.SelfVendor:HandleSlash(vendArguments)
  elseif command == "" then
    openOptions()
    printSlashHelp()
  elseif command == "help" then
    printSlashHelp()
  elseif command == "debug" then
    toggleDebugging()
  elseif command == "bugs" or command == "bug" or command == "bugreport" or command == "error" or command == "errors" or command == "errorlog" then
    reportBugs()
  elseif command == "reset" then
    promptResetProfile()
  elseif command == "wipoff" then
    disableWIPModules()
  elseif command == "bind" then
    setBindings()
  elseif command == "induce-error" then
    Self.Debug:InduceError()
  else
    prn("unknown command '" .. command .. "'. Type " .. color("FFFFFF")("/slack help") .. " for available commands.")
  end
end

local selfVendorModeSorting = {
  Enum.SelfVendorMode.FLASK,
  Enum.SelfVendorMode.OIL,
  Enum.SelfVendorMode.AUGMENT_RUNES,
  Enum.SelfVendorMode.VANTUS_RUNE,
  Enum.SelfVendorMode.CONSUMABLES,
  Enum.SelfVendorMode.AUGMENTS,
}

--- Build a linked item label and an adjacent removal button using native AceGUI controls.
---@param item table Item name, link, icon, optional description, and label suffix.
---@param remove function Removal callback.
---@param description string Removal-button tooltip.
---@param order number Row order.
---@return table row AceConfig inline group.
local function removableItemRow(item, remove, description, order)
  local label = item.link or item.name
  if item.icon then label = ("|T%s:18:18|t %s"):format(item.icon, label) end
  if item.suffix then label = label .. " " .. item.suffix end
  return {
    type = "group",
    name = "",
    inline = true,
    order = order,
    args = {
      item = {
        type = "description",
        dialogControl = "InteractiveLabel",
        name = label,
        desc = item.desc,
        tooltipHyperlink = item.link,
        width = "relative",
        relWidth = 0.75,
        order = 1,
      },
      remove = {
        type = "execute",
        name = "Remove",
        desc = description,
        func = remove,
        width = 0.48,
        order = 2,
      },
    },
  }
end

--- Build the marked-item controls from the current character.
---@param itemsField string Saved Listview Bag field containing flagged items.
---@param flagName string User-facing flag name.
---@return table args AceConfig controls for clearing or removing marked items.
local function listviewFlagItemOptions(itemsField, flagName)
  local items = db.char.listviewBag[itemsField] or {}
  local listName = flagName .. " list"
  local args = {
    clear = {
      type = "execute",
      name = "Clear List",
      desc = "Remove all items from the " .. listName .. ".",
      confirm = true,
      confirmText = "Remove all items from the " .. listName .. "?",
      disabled = function() return not next(db.char.listviewBag[itemsField] or {}) end,
      func = function()
        local target = db.char.listviewBag[itemsField]
        if type(target) ~= "table" then
          target = {}
          db.char.listviewBag[itemsField] = target
        end
        wipe(target)
        if Self.ListviewBag then Self.ListviewBag:Refresh() end
      end,
      width = "full",
      order = 0,
    },
  }
  for key, item in pairs(items) do
    local entry = item
    local itemKey = key
    local link, itemIcon
    if type(entry) == "table" then
      link, itemIcon = entry.link, entry.icon
      -- A linkless legacy entry cannot identify a particular item variant.
      if not link and entry.name then
        args.legacyInfo = {
          type = "description",
          name = "Entries without item links show the base item.",
          width = "full",
          order = 0.5,
        }
        local _, baseLink, _, _, _, _, _, _, _, baseIcon = C_Item.GetItemInfo(entry.name)
        link, itemIcon = baseLink, baseIcon
      elseif link and not itemIcon then
        itemIcon = select(10, C_Item.GetItemInfo(link))
      end
    end
    -- Status keys contain control characters, which AceConfig forbids in option keys.
    local optionKey = "item:" .. tostring(itemKey):gsub(".", function(char) return ("%02x"):format(char:byte()) end)
    args[optionKey] = removableItemRow({
      name = (type(entry) == "table" and entry.name) or tostring(itemKey),
      link = link,
      icon = itemIcon,
      suffix = tostring(itemKey):find("\031soulbound", 1, true) and "(soulbound)"
        or tostring(itemKey):find("\031auction-ineligible", 1, true) and "(not auctionable)" or nil,
      desc = type(entry) == "table" and not entry.link
        and "The item link is unavailable; showing the base item." or nil,
    }, function()
      local target = db.char.listviewBag[itemsField]
      if type(target) == "table" then target[itemKey] = nil end
      if Self.ListviewBag then Self.ListviewBag:Refresh() end
    end, "Remove this item from the " .. flagName .. " list.", 1)
  end
  return args
end

--- Disable pin-dependent options unless rendering is enabled and available.
---@return boolean disabled
local function questPinsDisabled()
  return not db.profile.quests.enabled or not db.profile.quests.showAvailable
    or Self.Quests:GetUnavailableReason() ~= nil
end

--- Build the character's hidden quest list with the same native rows as bag flag lists.
---@return table args Hidden quest controls.
local function hiddenQuestOptions()
  local args = {
    clear = {
      type = "execute", name = "Unhide All", width = "full", order = 0,
      confirm = true, confirmText = "Unhide all quests for this character?",
      --- Disable clearing when pins are unavailable or the character list is empty.
      ---@return boolean disabled
      disabled = function() return questPinsDisabled() or not next(db.char.quests.hidden) end,
      --- Restore every manually hidden quest.
      func = function() Self.Quests:UnhideQuest() end,
    },
  }
  local quests = {}
  for id, name in pairs(db.char.quests.hidden) do quests[#quests + 1] = { id = id, name = name } end
  table.sort(quests,
    --- Sort hidden quests by their saved localized titles, then by ID.
    ---@param a table Hidden quest.
    ---@param b table Hidden quest.
    ---@return boolean before
    function(a, b) return a.name == b.name and a.id < b.id or a.name < b.name end)
  for order, quest in ipairs(quests) do
    local id = quest.id
    local row = removableItemRow({ name = quest.name, suffix = "(" .. id .. ")" },
      --- Restore the selected quest without changing the other hidden entries.
      function() Self.Quests:UnhideQuest(id) end, "Unhide this quest.", order)
    row.args.remove.name = "Unhide"
    args["quest:" .. id] = row
  end
  return args
end

--- Build the independent Forever quest module's sidebar options.
---@return table options AceConfig group.
local function questModuleOptions()
  local args = {
    enabled = {
      type = "toggle", name = "Enable Quests Module", width = "full", order = 0,
      --- Return the module's profile switch independently of Dialog automation.
      ---@return boolean enabled
      get = function() return db.profile.quests.enabled end,
      --- Apply the independent quest module's master switch.
      ---@param _ table Option path.
      ---@param value boolean New switch value.
      set = function(_, value) Self.Quests:SetEnabled(value) end,
    },
    showAvailable = {
      type = "toggle", name = "Show Available Quests on Map", width = "full", order = 1,
      desc = "Adds map pins for where you can pick up new quests.",
      descStyle = "inline",
      --- Disable pin rendering when the module, database, or addon compatibility prevents it.
      ---@return boolean disabled
      disabled = function() return not db.profile.quests.enabled or Self.Quests:GetUnavailableReason() ~= nil end,
      --- Return the saved pin-rendering preference.
      ---@return boolean enabled
      get = function() return db.profile.quests.showAvailable end,
      --- Apply pin rendering and its event subscriptions.
      ---@param _ table Option path.
      ---@param value boolean New preference.
      set = function(_, value) Self.Quests:SetOption("showAvailable", value) end,
    },
    questieDisclaimer = {
      type = "description", width = "full", order = 1.05,
      name = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:16:16|t |cffff8000Install the \"QuestieDB\" addon to enable this functionality. (Incompatible with \"Questie\" itself and \"Forever Quest Pins\".)|r",
    },
    status = {
      type = "description", width = "full", order = 1.1,
      --- Expose database incompatibility, build failures, or unavailable native objective data.
      ---@return string message
      name = function() return Self.Quests:GetUnavailableReason() or Self.Quests.nameplateStatus or "" end,
    },
    showNameplateObjectives = {
      type = "toggle", name = "Show Quest Objectives on Nameplates", width = "full", order = 2,
      desc = "Adds kill or loot icons to enemy nameplates for unfinished objectives of quests in your log. Works independently of map pins. Like Questie, icons are suppressed inside Forever instances.",
      descStyle = "inline",
      --- Require the module and compatible database, but not map pins.
      ---@return boolean disabled
      disabled = function() return not db.profile.quests.enabled or Self.Quests:GetUnavailableReason() ~= nil end,
      --- Read the default-enabled nameplate preference.
      ---@return boolean enabled
      get = function() return db.profile.quests.showNameplateObjectives end,
      --- Reconcile objective markers and their owned events.
      ---@param _ table Option path.
      ---@param value boolean New preference.
      set = function(_, value) Self.Quests:SetOption("showNameplateObjectives", value) end,
    },
    altClickHide = {
      type = "toggle", name = "Alt-Click Pins to Hide or Unhide Quests", width = "full", order = 3,
      disabled = questPinsDisabled,
      desc = "Alt-click a quest pin to hide or unhide it for this character. Shared pins let you choose a quest. Enable Show Hidden Quests to see hidden pins, or restore quests from the list below.",
      --- Read the visibility-toggle gesture preference.
      ---@return boolean enabled
      get = function() return db.profile.quests.altClickHide end,
      --- Enable or disable the visibility-toggle gesture.
      ---@param _ table Option path.
      ---@param value boolean New preference.
      set = function(_, value) Self.Quests:SetOption("altClickHide", value) end,
    },
    filters = {
      type = "group", name = "Filters", inline = true, order = 4,
      disabled = questPinsDisabled, args = {
        showHidden = {
          type = "toggle", name = "Show Hidden Quests", width = "full", order = #Self.Quests.filters + 1,
          desc = "Show manually hidden quests when they are still available and pass the map filters.",
          --- Read the visibility override without deleting saved hidden quests.
          ---@return boolean enabled
          get = function() return db.profile.quests.showHidden end,
          --- Apply the hidden-pin visibility override.
          ---@param _ table Option path.
          ---@param value boolean New preference.
          set = function(_, value) Self.Quests:SetOption("showHidden", value) end,
        },
      },
    },
    hiddenQuests = {
      type = "group", name = "Hidden Quests", inline = true, order = 5,
      disabled = questPinsDisabled, args = {},
    },
  }
  for order, filter in ipairs(Self.Quests.filters) do
    local key = filter.key
    args.filters.args[key] = {
      type = "toggle", name = filter.name, width = "full", order = order,
      --- Read the same profile preference used by the native map menu.
      ---@return boolean enabled
      get = function() return db.profile.quests[key] end,
      --- Apply the shared preference and refresh quest pins.
      ---@param _ table Option path.
      ---@param value boolean New preference.
      set = function(_, value) Self.Quests:SetOption(key, value) end,
    }
  end
  return {
    type = "group", name = "Quests", order = 9.6, args = args,
    --- Only expose this module on the Forever client.
    ---@return boolean hidden
    hidden = function() return not isForever() end,
  }
end

local essentialSearch = { query = "" }

--- Reset the temporary search when the active profile changes.
local function syncEssentialSearch()
  local profile = db.profile
  local bag = profile.listviewBag
  bag.essentialItems = bag.essentialItems or {}
  bag.customEssentialItems = bag.customEssentialItems or {}
  if essentialSearch.profile ~= profile or essentialSearch.bag ~= bag then
    essentialSearch.profile = profile
    essentialSearch.bag = bag
    essentialSearch.query = ""
    essentialSearch.selected = nil
  end
end

--- Search the current inventory without changing Blizzard's global bag search.
---@return table items Matches keyed by item ID.
---@return boolean incomplete Whether some item names have not loaded.
local function essentialSearchResults()
  syncEssentialSearch()
  return Self.ListviewBag:SearchInventoryItems(essentialSearch.query:match("^%s*(.-)%s*$"))
end

--- Register an AceGUI edit box that refreshes its AceConfig option as the user types.
local function registerEssentialSearchControl()
  local gui = LibStub("AceGUI-3.0")
  local controlType = "SlackHacksEssentialSearch"
  if gui:GetWidgetVersion(controlType) then return end
  gui:RegisterWidgetType(controlType, function()
    local widget = gui:Create("EditBox")
    local acquire, setCallback = widget.OnAcquire, widget.SetCallback
    widget.type = controlType
    widget.OnAcquire = function(self)
      acquire(self)
      self:DisableButton(true)
      essentialSearch.control = self
    end
    widget.SetCallback = function(self, event, callback)
      setCallback(self, event, callback)
      if event == "OnEnterPressed" then
        setCallback(self, "OnTextChanged", function(control, _, value)
          if not control.editbox:HasFocus() then return end
          local cursor = control.editbox:GetCursorPosition()
          local root = control:GetUserData("rootframe")
          essentialSearch.control = nil
          -- AceConfig rebuilds the panel on every commit, so restore the replacement edit box's focus.
          control:Fire("OnEnterPressed", value)
          local replacement = essentialSearch.control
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

--- Build the custom Essentials search and removable saved-item list.
---@return table args AceConfig controls for custom Essentials.
local function customEssentialItemOptions()
  syncEssentialSearch()
  local args = {
    empty = {
      type = "description",
      name = "|cff808080No custom essential items added.|r",
      --- Hide the empty message when a saved custom item is available on this client.
      ---@return boolean hidden Whether at least one custom item is visible.
      hidden = function()
        for id in pairs(db.profile.listviewBag.customEssentialItems) do
          if Self.ListviewBag:IsEssentialItemAvailable(id) then return true end
        end
        return false
      end,
      width = "full",
      order = 0,
    },
    divider = {
      type = "header",
      name = "",
      order = 0.5,
    },
    searchHint = {
      type = "description",
      name = "Enter part of an item name, then select a match.",
      width = "full",
      order = 1,
    },
    search = {
      type = "input",
      dialogControl = "SlackHacksEssentialSearch",
      name = "Search Inventory",
      desc = "Enter part of an item name to search your bags.",
      get = function() syncEssentialSearch(); return essentialSearch.query end,
      set = function(_, value)
        syncEssentialSearch()
        essentialSearch.query = value
        essentialSearch.selected = nil
        local items = essentialSearchResults()
        local only
        for id in pairs(items) do
          if only then only = nil; break end
          only = id
        end
        essentialSearch.selected = only
      end,
      width = "full",
      order = 2,
    },
    results = {
      type = "select",
      style = "radio",
      name = "Matching Items",
      desc = "Choose an item currently in your bags.",
      values = function()
        local values = {}
        for id, item in pairs(essentialSearchResults()) do
          local label = item.link or item.name
          values[id] = item.icon and ("|T%s:18:18|t %s"):format(item.icon, label) or label
        end
        return values
      end,
      sorting = function()
        local items = essentialSearchResults()
        local ids = {}
        for id in pairs(items) do ids[#ids + 1] = id end
        table.sort(ids, function(a, b)
          local left, right = items[a].name:lower(), items[b].name:lower()
          if left == right then return a < b end
          return left < right
        end)
        return ids
      end,
      get = function() syncEssentialSearch(); return essentialSearch.selected end,
      set = function(_, value) syncEssentialSearch(); essentialSearch.selected = value end,
      disabled = function()
        local items = essentialSearchResults()
        return not next(items)
      end,
      hidden = function()
        local items = essentialSearchResults()
        return not next(items)
      end,
      width = "full",
      order = 3,
    },
    add = {
      type = "execute",
      name = "Add Custom Item",
      desc = "Add the selected inventory item to the Essentials filter.",
      disabled = function()
        syncEssentialSearch()
        return not essentialSearch.selected
          or db.profile.listviewBag.customEssentialItems[essentialSearch.selected] ~= nil
      end,
      func = function()
        syncEssentialSearch()
        local id = essentialSearch.selected
        local items = essentialSearchResults()
        local item = id and items[id]
        if not item then
          prn("The selected item is no longer in your bags; search again.")
          essentialSearch.selected = nil
          return
        end
        if db.profile.listviewBag.customEssentialItems[id] then
          prn("That item is already in the custom Essentials list.")
          return
        end
        db.profile.listviewBag.customEssentialItems[id] = item
        essentialSearch.selected = nil
        if Self.ListviewBag then Self.ListviewBag:Refresh() end
      end,
      width = 1,
      order = 4,
    },
    searchStatus = {
      type = "description",
      name = function()
        local items, incomplete = essentialSearchResults()
        if incomplete then return "Some item names are still loading; edit your search to try again." end
        if essentialSearch.query:match("%S") and not next(items) then return "No matching items in your bags." end
        return ""
      end,
      width = "full",
      order = 5,
    },
  }
  for id, item in pairs(db.profile.listviewBag.customEssentialItems or {}) do
    local itemID = id
    if Self.ListviewBag:IsEssentialItemAvailable(itemID) then
      args["item:" .. tostring(itemID)] = removableItemRow({
        name = item.name or tostring(itemID),
        link = item.link,
        icon = item.icon,
      }, function()
        db.profile.listviewBag.customEssentialItems[itemID] = nil
        if Self.ListviewBag then Self.ListviewBag:Refresh() end
      end, "Remove this item from custom Essentials.", 0)
    end
  end
  return args
end

--- Build the built-in Essentials checkboxes and custom-item controls.
---@return table args AceConfig controls for the Essentials filter.
local function essentialItemOptions()
  syncEssentialSearch()
  local args = {
    description = {
      type = "description",
      name = "These items are common to all players but you usually don't interact with them directly.",
      width = "full",
      order = 0,
    },
  }
  local groups = {}
  for index, item in ipairs(Self.ListviewBag.ESSENTIAL_ITEMS) do
    local id, defaultName = item.id, item.name
    if item.group then
      local group = groups[item.group]
      if not group then
        group = { ids = {}, order = index }
        groups[item.group] = group
      end
      group.ids[#group.ids + 1] = id
    else
      args["item:" .. id] = {
        type = "toggle",
        name = function() return item.category and defaultName or C_Item.GetItemInfo(id) or defaultName end,
        --- Hide built-in items unavailable on this client.
        ---@return boolean hidden Whether the item is unavailable.
        hidden = function() return not Self.ListviewBag:IsEssentialItemAvailable(id) end,
        get = function() syncEssentialSearch(); return db.profile.listviewBag.essentialItems[id] ~= false end,
        set = function(_, value)
          syncEssentialSearch()
          db.profile.listviewBag.essentialItems[id] = value
          if Self.ListviewBag then Self.ListviewBag:Refresh() end
        end,
        width = 1.5,
        order = index,
      }
    end
  end
  for key, group in pairs(groups) do
    args[key] = {
      type = "toggle",
      tristate = true,
      name = key == "rods" and "Enchanting Rods (All)" or "Shaman Totems (All)",
      desc = "A mixed checkbox preserves previous individual choices until changed.",
      --- Hide groups with no items available on this client.
      ---@return boolean hidden Whether all group items are unavailable.
      hidden = function()
        for _, id in ipairs(group.ids) do
          if Self.ListviewBag:IsEssentialItemAvailable(id) then return false end
        end
        return true
      end,
      --- Reflect mixed legacy preferences without overwriting them.
      ---@return boolean|nil enabled Group state, or nil when selections differ.
      get = function()
        syncEssentialSearch()
        local enabled
        for _, id in ipairs(group.ids) do
          if Self.ListviewBag:IsEssentialItemAvailable(id) then
            local value = db.profile.listviewBag.essentialItems[id] ~= false
            if enabled ~= nil and enabled ~= value then return nil end
            enabled = value
          end
        end
        return enabled
      end,
      --- Set the available members together, preserving preferences for other clients.
      ---@param _ table AceConfig info.
      ---@param value boolean|nil Requested checkbox state.
      set = function(_, value)
        syncEssentialSearch()
        for _, id in ipairs(group.ids) do
          if Self.ListviewBag:IsEssentialItemAvailable(id) then
            db.profile.listviewBag.essentialItems[id] = value == true
          end
        end
        if Self.ListviewBag then Self.ListviewBag:Refresh() end
      end,
      width = 1.5,
      order = group.order,
    }
  end
  for index, choice in ipairs({ { key = "arrows", name = "Arrows (All)" }, { key = "soulShards", name = "Soul Shards" } }) do
    local key = choice.key
    args[key] = {
      type = "toggle",
      name = choice.name,
      --- Hide the retired inventory items on Retail.
      ---@return boolean hidden Whether this is Retail.
      hidden = function() return isRetail() end,
      get = function() syncEssentialSearch(); return db.profile.listviewBag.essentialItems[key] == true end,
      set = function(_, value)
        syncEssentialSearch()
        db.profile.listviewBag.essentialItems[key] = value
        if Self.ListviewBag then Self.ListviewBag:Refresh() end
      end,
      width = 1.5,
      order = #Self.ListviewBag.ESSENTIAL_ITEMS + index,
    }
  end
  args.customItems = {
    type = "group",
    name = "Custom Essential Items",
    inline = true,
    args = customEssentialItemOptions(),
    order = #Self.ListviewBag.ESSENTIAL_ITEMS + 3,
  }
  return args
end

--- Build recording preferences for each source or destination.
---@return table options Source checkboxes, separate from the ledger's action filters.
local function inventoryLogActionOptions()
  local actions = {}
  for index, source in ipairs(Self.InventoryLog.SOURCES) do
    local id = source.id
    actions[id] = {
      type = "toggle",
      name = id,
      width = "half",
      order = index,
      --- Read whether this action should be recorded.
      ---@return boolean enabled Recording preference.
      get = function() return Self.InventoryLog:GetSettings().sourcesToLog[id] ~= false end,
      --- Change recording, retaining correlation while any source remains enabled.
      ---@param _ table AceConfig option path.
      ---@param value boolean Recording preference.
      set = function(_, value) Self.InventoryLog:SetRecordingSource(id, value) end,
    }
  end
  return actions
end

local bindingKeyOption

--- Refresh dynamic inventory, quest, and mount controls whenever AceConfig requests the options table.
---@return table options The shared addon options table.
local function getOptions()
  options.args.quests.args.hiddenQuests.args = hiddenQuestOptions()
  options.args.mounts = Self.Mounts:GetOptions(bindingKeyOption)
  options.args.inventory.args.inventoryLog.args.actionsToLog.args = inventoryLogActionOptions()
  options.args.inventory.args.listviewBag.args.autoVendorItems.args =
    listviewFlagItemOptions("trashItems", "Junk")
  options.args.inventory.args.listviewBag.args.autoAuctionItems.args =
    listviewFlagItemOptions("auctionItems", "Auction")
  options.args.inventory.args.listviewBag.args.autoBankItems.args =
    listviewFlagItemOptions("bankItems", "Bank")
  options.args.inventory.args.listviewBag.args.essentials.args = essentialItemOptions()
  return options
end

--- Restore the Mouse Ring's scale, opacity, and color to their profile defaults.
local function resetMouseRingAppearance()
  local defaults = dbDefaults.profile.mouseRing
  local settings = db.profile.mouseRing
  settings.scale = defaults.scale
  settings.opacity = defaults.opacity
  settings.color = { r = defaults.color.r, g = defaults.color.g, b = defaults.color.b }
  Self.MouseRing:Refresh()
end

local function selfVendorModeOptions()
  local args = {}
  args.requestDescription = {
    type = "description",
    name = "|cffffd100Let players request buff items by saying phrases like 'crit oil rune' in group chat, /say, or a whisper to be auto-traded a crit flask, oil, and x runes from your inventory. Any combination of the below selected enabled options will work.|r",
    fontSize = "medium",
    width = "full",
    order = 0,
  }
  args.enabled = {
    name = "Enable Self Vendor Module",
    desc = "Accept Self Vendor requests in party, raid, instance, say, and whisper chat. Requests may also include 'and', 'give', 'need', or 'please'.",
    type = "toggle",
    descStyle = "inline",
    width = "full",
    get = function() return db.profile.selfVendor.enabled end,
    set = function(_, value) Self.SelfVendor:SetEnabled(value) end,
    order = 2,
  }
  args.source = {
    name = "Flask and Augments Source",
    desc = "Select Wowhead or Icy Veins for optimal flask selection and Augments recommendations.",
    descStyle = "inline",
    type = "select",
    values = { wowhead = "Wowhead", icyveins = "Icy Veins" },
    get = function() return db.profile.selfVendor.source end,
    set = function(_, value) Self.SelfVendor:SetSource(value) end,
    order = 5,
  }
  args.requirePrefix = {
    name = "Require Chat Prefix",
    desc = "Only process requests that begin with the configured prefix.",
    type = "toggle",
    descStyle = "inline",
    width = "full",
    get = function() return db.profile.selfVendor.requirePrefix end,
    set = function(_, value) db.profile.selfVendor.requirePrefix = value end,
    order = 3,
  }
  args.chatPrefix = {
    name = "Chat Prefix",
    desc = "The first character(s) (or word) required at the beginning of the chat message to trigger vendoring.",
    type = "input",
    get = function() return db.profile.selfVendor.chatPrefix end,
    set = function(_, value) db.profile.selfVendor.chatPrefix = value end,
    validate = function(_, value) return #value > 0 and not value:find("%s") end,
    disabled = function() return not db.profile.selfVendor.requirePrefix end,
    order = 4,
  }
  args.guildOnly = {
    name = "Only Vend to Fellow Guildies",
    desc = "Ignore requests from players who aren't in your guild, including group members.",
    type = "toggle",
    descStyle = "inline",
    width = "full",
    get = function() return db.profile.selfVendor.guildOnly end,
    set = function(_, value) db.profile.selfVendor.guildOnly = value end,
    order = 5.5,
  }
  for order, mode in ipairs(selfVendorModeSorting) do
    local configuredMode = mode
    local details = SELF_VENDOR_MODES[mode]
    args[details.key] = {
      type = "toggle",
      name = details.name,
      desc = details.description .. " Turning this off also removes these items from queued and unfinished chat requests. Automatic Trade Response is controlled separately.",
      descStyle = "inline",
      width = "full",
      get = function() return db.profile.selfVendor.modes[configuredMode].enabled end,
      set = function(_, value) Self.SelfVendor:SetModeEnabled(configuredMode, value) end,
      order = order + 5,
    }
    if mode == Enum.SelfVendorMode.AUGMENT_RUNES then
      args.runeQuantity = {
        name = "Augment Rune Stack Size",
        type = "input",
        width = 0.7,
        get = function() return tostring(db.profile.selfVendor.modes[configuredMode].runeQuantity) end,
        set = function(_, value) Self.SelfVendor:SetRuneQuantity(value) end,
        validate = function(_, value) return tonumber(value) and tonumber(value) >= 1 and tonumber(value) <= 100 end,
        order = order + 5.5,
      }
    end
  end
  local autoTradeSorting = { 0 }
  local autoTradeValues = { [0] = "Off" }
  for _, mode in ipairs(selfVendorModeSorting) do
    autoTradeSorting[#autoTradeSorting + 1] = mode
    autoTradeValues[mode] = SELF_VENDOR_MODES[mode].name
  end
  args.autoTradeMode = {
    name = "Automatic Trade Response",
    desc = "When someone opens a trade with you, automatically trade them the items for this mode, even if its checkbox below is off. They're moved to the front of the queue. Set with /slack vend <mode>.",
    descStyle = "inline",
    type = "select",
    values = autoTradeValues,
    sorting = autoTradeSorting,
    get = function() return db.profile.selfVendor.autoTradeMode or 0 end,
    set = function(_, value) Self.SelfVendor:SetAutoTradeMode(value) end,
    -- Between the source dropdown (5) and Only Vend to Fellow Guildies (5.5).
    order = 5.2,
  }
  args.autoTradeOffAfterGroup = {
    name = "Turn Off Automatic Trade Response After Leaving Group",
    desc = "Set Automatic Trade Response to Off whenever you leave a party or raid.",
    type = "toggle",
    descStyle = "inline",
    width = "full",
    get = function() return db.profile.selfVendor.autoTradeOffAfterGroup end,
    set = function(_, value) db.profile.selfVendor.autoTradeOffAfterGroup = value end,
    order = 5.3,
  }
  return args
end

local function goldModuleOverview(text)
  return {
    type = "description",
    name = "|cffffd100" .. text .. "|r",
    fontSize = "medium",
    width = "full",
    order = 0,
  }
end

--- Closes the Settings panel and opens Blizzard's Edit Mode. Does nothing in combat (Edit Mode is
--- protected) or on clients without Edit Mode.
local function openEditMode()
  if InCombatLockdown() then return end
  if SettingsPanel and SettingsPanel:IsShown() then
    HideUIPanel(SettingsPanel)
  end
  if EditModeManagerFrame then
    ShowUIPanel(EditModeManagerFrame)
  end
end

--- AceConfig `disabled` callback: Info Display options are greyed out while its master switch is off.
---@return boolean disabled
local function infoDisplayDisabled()
  return not db.profile.infoDisplay.enabled
end

--- Builds the checkboxes shared with the Raid Status window's ordered categories.
---@return table options AceConfig toggle options.
local function raidStatusChecks()
  local options = {}
  for index, category in ipairs(Self.RaidStatus.categories) do
    local key = category.key
    options[key] = {
      type = "toggle", name = category.name, order = index,
      --- Reads this category's saved check preference.
      ---@return boolean enabled Whether the category is checked.
      get = function() return db.profile.infoDisplay.raidStatus[key] end,
      --- Saves this category's report preference.
      ---@param _ table AceConfig option path.
      ---@param value boolean Whether to check the category.
      set = function(_, value)
        db.profile.infoDisplay.raidStatus[key] = value
      end,
    }
  end

  return options
end

--- Builds the raid-instance difficulty switches; parties and outdoor groups remain available.
---@return table args Difficulty checkbox options.
local function raidStatusDifficultyOptions()
  local args = {
    description = {
      type = "description", order = 0,
      name = "Enable the window, checks, and reports in these raid difficulties. Outside raid instances, only the leadership restriction applies.",
    },
  }
  for index, choice in ipairs({ { "lfr", "LFR" }, { "normal", "Normal" }, { "heroic", "Heroic" }, { "mythic", "Mythic" } }) do
    local key = choice[1]
    args[key] = {
      type = "toggle", name = choice[2], order = index,
      --- Reads this difficulty's preference.
      ---@return boolean enabled Whether the difficulty is enabled.
      get = function() return db.profile.infoDisplay.raidStatus.difficulties[key] end,
      --- Applies this difficulty's preference immediately.
      ---@param _ table Option path.
      ---@param value boolean Whether the difficulty is enabled.
      set = function(_, value)
        db.profile.infoDisplay.raidStatus.difficulties[key] = value
        Self.RaidStatus:Refresh()
      end,
    }
  end
  return args
end

local function infoDisplayCharSheetDisabled()
  return not db.profile.infoDisplay.enabled or not db.profile.infoDisplay.charSheet.enabled
end

--- AceConfig `disabled` callback: Reminders options are greyed out while its master switch is off.
---@return boolean disabled
local function remindersDisabled()
  return not db.profile.reminders.enabled
end

--- AceConfig `disabled` callback: Talent Loadouts' choices are greyed out while it or Reminders is off.
---@return boolean disabled
local function talentRemindersDisabled()
  return not db.profile.reminders.enabled or not db.profile.reminders.talents.enabled
end

-- Select keys for the empty choices in Talent Loadouts' dropdowns; loadouts use their config ID as a string.
local LOADOUT_OFF = "off"
local LOADOUT_DEFAULT = "default"

--- Returns the current character's specialization ID at a spec index, or nil when the class has fewer specs.
---@param index number Specialization index (1 to GetNumSpecializations()).
---@return number|nil specID
local function talentSpecID(index)
  if not (GetNumSpecializations and GetSpecializationInfo) or index > (GetNumSpecializations() or 0) then
    return nil
  end
  return (GetSpecializationInfo(index))
end

--- Builds AceConfig select `values` and `sorting` for a spec's talent loadouts, led by an empty choice.
---@param specID number|nil
---@param emptyKey string Key of the empty choice (LOADOUT_OFF or LOADOUT_DEFAULT).
---@param emptyLabel string Label of the empty choice.
---@return table values Key -> label.
---@return table sorting Keys in display order: the empty choice, then the loadouts in the talent UI's order.
local function loadoutChoices(specID, emptyKey, emptyLabel)
  local values, sorting = { [emptyKey] = emptyLabel }, { emptyKey }
  for _, loadout in ipairs(Self.Talents:GetLoadouts(specID)) do
    local key = tostring(loadout.configID)
    values[key] = loadout.name
    table.insert(sorting, key)
  end
  return values, sorting
end

--- Builds the options tab for one of the character's specializations: a loadout dropdown per content context, and
--- per-Mythic+ dungeon and raid boss loadouts. Hidden when the class doesn't have a spec at this index.
---@param index number Specialization index.
---@return table group AceConfig group.
local function talentSpecOptions(index)
  local contextArgs = {}
  for order, context in ipairs(Self.Talents.CONTEXTS) do
    contextArgs[context.key] = {
      name = context.name,
      desc = context.desc,
      type = "select",
      values = function() return (loadoutChoices(talentSpecID(index), LOADOUT_OFF, "Off")) end,
      sorting = function() return select(2, loadoutChoices(talentSpecID(index), LOADOUT_OFF, "Off")) end,
      get = function()
        local configID = Self.Talents:GetContextLoadout(talentSpecID(index), context.key)
        return configID and tostring(configID) or LOADOUT_OFF
      end,
      set = function(_, value) Self.Talents:SetContextLoadout(talentSpecID(index), context.key, tonumber(value)) end,
      order = order
    }
  end

  local mythicArgs = {
    perMythicEnabled = {
      name = "Enable Per-Mythic Loadouts",
      desc = "Choose a loadout for each of the current season's Mythic+ dungeons. Dungeons set to " ..
        "\"Use Default\" use the Dungeons loadout.",
      type = "toggle",
      descStyle = "inline",
      width = "full",
      get = function() return Self.Talents:IsPerMythicEnabled(talentSpecID(index)) end,
      set = function(_, value) Self.Talents:SetPerMythicEnabled(talentSpecID(index), value) end,
      order = 0
    },
    noMythics = {
      type = "description",
      name = "No current-season Mythic+ dungeons were found.",
      width = "full",
      hidden = function() return #Self.Talents:GetSeasonMythics() > 0 end,
      order = 0.5
    }
  }
  -- Fixed slots filled from the game's current-season dungeon list each time the options are drawn.
  for slot = 1, Self.Talents.MAX_SEASON_MYTHICS do
    --- Returns the season dungeon shown in this slot.
    ---@return table|nil mythic
    local function mythic() return Self.Talents:GetSeasonMythics()[slot] end
    mythicArgs["mythic" .. slot] = {
      name = function()
        local info = mythic()
        return info and info.name or ""
      end,
      type = "select",
      hidden = function() return mythic() == nil end,
      disabled = function()
        return talentRemindersDisabled() or not Self.Talents:IsPerMythicEnabled(talentSpecID(index))
      end,
      values = function() return (loadoutChoices(talentSpecID(index), LOADOUT_DEFAULT, "Use Default")) end,
      sorting = function() return select(2, loadoutChoices(talentSpecID(index), LOADOUT_DEFAULT, "Use Default")) end,
      get = function()
        local info = mythic()
        local configID = info and Self.Talents:GetMythicLoadout(talentSpecID(index), info.challengeMapID)
        return configID and tostring(configID) or LOADOUT_DEFAULT
      end,
      set = function(_, value)
        local info = mythic()
        if not info then return end
        Self.Talents:SetMythicLoadout(talentSpecID(index), info.challengeMapID, tonumber(value))
      end,
      order = slot
    }
  end

  local raidBossArgs = {
    enabled = {
      name = "Enable Per-Raid-Boss Loadouts",
      desc = "Prompt when entering a mapped boss room. Use Default falls back to the Raids loadout. " ..
        "Unmapped corridors do not prompt.",
      type = "toggle",
      descStyle = "inline",
      width = "full",
      --- Reads the specialization's boss-room reminder switch.
      ---@return boolean
      get = function() return Self.Talents:IsPerRaidBossEnabled(talentSpecID(index)) end,
      --- Updates the specialization's boss-room reminder switch.
      ---@param _ table AceConfig option info.
      ---@param value boolean
      set = function(_, value) Self.Talents:SetPerRaidBossEnabled(talentSpecID(index), value) end,
      order = 0
    }
  }
  local previousRaidID
  for order, boss in ipairs(Self.Talents.RAID_BOSSES) do
    if boss.instanceID ~= previousRaidID then
      local raid = Self.Talents.SEASON_RAIDS[boss.instanceID]
      raidBossArgs["raid" .. boss.instanceID] = {
        --- Returns this raid's localized name.
        ---@return string
        name = function() return C_Map.GetAreaInfo(raid.areaID) or raid.name end,
        type = "header",
        order = order - 0.5
      }
      previousRaidID = boss.instanceID
    end
    raidBossArgs["boss" .. boss.encounterID] = {
      --- Returns this encounter's localized name.
      ---@return string
      name = function() return Self.Talents:GetRaidBossName(boss) end,
      --- Identifies the subzone used for this encounter's reminder.
      ---@return string
      desc = function() return "Boss room: " .. (C_Map.GetAreaInfo(boss.areaID) or tostring(boss.areaID)) end,
      type = "select",
      --- Disables boss choices when their module or per-spec switch is off.
      ---@return boolean
      disabled = function()
        return talentRemindersDisabled() or not Self.Talents:IsPerRaidBossEnabled(talentSpecID(index))
      end,
      --- Returns saved loadout choices with Use Default first.
      ---@return table
      values = function() return (loadoutChoices(talentSpecID(index), LOADOUT_DEFAULT, "Use Default")) end,
      --- Returns the loadout dropdown's display order.
      ---@return table
      sorting = function() return select(2, loadoutChoices(talentSpecID(index), LOADOUT_DEFAULT, "Use Default")) end,
      --- Reads this boss's explicit choice, without substituting the Raids fallback in the options.
      ---@return string
      get = function()
        local configID = Self.Talents:GetRaidBossLoadout(talentSpecID(index), boss.encounterID)
        return configID and tostring(configID) or LOADOUT_DEFAULT
      end,
      --- Saves this boss's choice; Use Default clears its override.
      ---@param _ table AceConfig option info.
      ---@param value string
      set = function(_, value)
        Self.Talents:SetRaidBossLoadout(talentSpecID(index), boss.encounterID, tonumber(value))
      end,
      order = order
    }
  end

  return {
    type = "group",
    name = function()
      if not talentSpecID(index) then return "Specialization " .. index end
      local _, specName = GetSpecializationInfo(index)
      return specName or ("Specialization " .. index)
    end,
    order = index,
    hidden = function() return talentSpecID(index) == nil end,
    disabled = talentRemindersDisabled,
    args = {
      contexts = {
        type = "group",
        name = "Loadout by Content",
        inline = true,
        order = 1,
        args = contextArgs
      },
      mythics = {
        type = "group",
        name = "Mythics",
        inline = true,
        order = 2,
        args = mythicArgs
      },
      raidBosses = {
        type = "group",
        name = "Raid Bosses (" .. CURRENT_CONTENT_SEASON.name .. ")",
        inline = true,
        order = 3,
        args = raidBossArgs
      }
    }
  }
end

--- Builds the Talent Loadouts options group, with a tab for each of the character's specializations.
---@return table group AceConfig group.
local function talentReminderOptions()
  local args = {
    overview = goldModuleOverview("Get asked to switch talent loadouts when you enter or leave content, using the loadout you pick for each kind of content. Loadouts are saved per character."),
    enabled = {
      name = "Enable Talent Loadouts Module",
      desc = "Prompt to switch talent loadouts when entering or leaving Questing, Delves, Raids, Dungeons, and PvP content.",
      type = "toggle",
      descStyle = "inline",
      width = "full",
      get = function() return db.profile.reminders.talents.enabled end,
      set = function(_, value) Self.Talents:SetEnabled(value) end,
      order = 0.05
    }
  }
  for index = 1, Self.Talents.MAX_SPECS do
    args["spec" .. index] = talentSpecOptions(index)
  end
  return {
    type = "group",
    name = "Talent Loadouts",
    desc = "Prompts you to switch talent loadouts\nfor your current content.",
    order = 1,
    childGroups = "tab",
    disabled = remindersDisabled,
    args = args
  }
end

--- Builds one control for a saved game binding.
---@param action string Binding command.
---@param label string Action label.
---@param slot number Binding slot (1 or 2).
---@param order number Display order.
---@param unavailable function|nil Additional disabled predicate.
---@param detail string|nil Additional explanation for this action.
---@param hidden function|nil Predicate for hiding this control.
---@return table option AceConfig keybinding option.
bindingKeyOption = function(action, label, slot, order, unavailable, detail, hidden)
  return {
    name = label .. " - Key " .. slot,
    desc = (detail and detail .. " " or "") .. "Changes the game's saved binding. Press Escape while choosing a key to clear this slot. The game may reorder the remaining keys.",
    type = "keybinding",
    order = order,
    hidden = hidden,
    --- Prevent changes while bindings are protected or the action is unavailable.
    ---@return boolean
    disabled = function() return not not (InCombatLockdown() or (unavailable and unavailable())) end,
    --- Read the current game binding rather than storing an addon-profile copy.
    ---@return string|nil
    get = function() return getConfiguredBindingKey(action, slot) end,
    --- Reject conflicts in the command-line interface, which cannot show confirmations.
    ---@param info table AceConfig option info.
    ---@param key string|nil
    ---@return boolean|string
    validate = function(info, key) return validateConfiguredBindingKey(action, slot, key, info.uiType == "dialog") end,
    --- Confirm before replacing a different action's existing key.
    ---@param _ table AceConfig option info.
    ---@param key string|nil
    ---@return string|nil
    confirm = function(_, key) return confirmConfiguredBindingKey(action, key) end,
    --- Save the selected key to the active account or character binding set.
    ---@param _ table AceConfig option info.
    ---@param key string|nil
    set = function(_, key) setConfiguredBindingKey(action, slot, key) end
  }
end

--- Adds a titled section and its saved-binding controls to a shared options page.
---@param args table Options table to populate.
---@param prefix string Unique option-key prefix for this section.
---@param name string Section heading.
---@param order number Section display order.
---@param actions table List of { command, label, unavailable, detail, hidden } entries.
---@param description string|nil Explanation shown below the heading.
local function addBindingOptions(args, prefix, name, order, actions, description)
  args[prefix .. "Header"] = { type = "header", name = name, order = order }
  if description then
    args[prefix .. "Description"] = { type = "description", name = description, width = "full", order = order + 0.01 }
  end
  for index, entry in ipairs(actions) do
    for slot = 1, 2 do
      args[prefix .. "Binding" .. index .. "Key" .. slot] = bindingKeyOption(
        entry[1], entry[2], slot, order + index + slot / 10, entry[3], entry[4], entry.hidden
      )
    end
  end
end

--- Disables the Extra Action controls when the Dialog module is disabled.
---@return boolean
local function dialogBindingUnavailable()
  return not db.profile.dialog.enabled
end

--- Disable bag controls when the module is disabled.
---@return boolean disabled Whether the Listview Bag module is disabled.
local function listviewBagUnavailable()
  return not db.profile.listviewBag.enabled
end

--- Disables Raid Status keybinding controls while Info Display or Raid Status is off.
---@return boolean disabled Whether Raid Status is disabled.
local function raidStatusBindingUnavailable()
  return not (db.profile.infoDisplay.enabled and db.profile.infoDisplay.raidStatus.enabled)
end

--- Build related bag-opening toggles, preserving individual choices while All is enabled.
---@param group string Saved settings group.
---@param choices table Ordered keys and labels.
---@return table args AceConfig toggles.
local function bagOpeningOptions(group, choices)
  local args = {}
  for index, choice in ipairs(choices) do
    local key, label = choice[1], choice[2]
    args[key] = {
      type = "toggle", name = label, order = index, width = "full",
      desc = group == "interactions" and key == "all"
        and "Includes trade and all Blizzard interaction windows, including quest and other NPC dialogs." or nil,
      --- Read the saved opening preference.
      ---@return boolean enabled Whether this opening source is enabled.
      get = function() return db.profile.listviewBag[group][key] end,
      --- Save the opening preference.
      ---@param _ table Option path.
      ---@param value boolean Selected value.
      set = function(_, value) db.profile.listviewBag[group][key] = value end,
      --- Disable individual choices while All applies.
      ---@return boolean disabled Whether this choice is unavailable.
      disabled = function()
        return not db.profile.listviewBag.enabled or key ~= "all" and db.profile.listviewBag[group].all
      end,
    }
  end
  return args
end

local keybindingOptions = {}
local ASSIST_TANK_BINDING_DETAIL = "Runs the generated Assist Tank Macro once it is enabled."
addBindingOptions(keybindingOptions, "convenience", "Convenience", 1, {
  { "SLACKHACKS_RELOADUI", "Reload UI" },
  { "SLACKHACKS_RESTART_SOUND", "Restart Sound" },
  { "SLACKHACKS_SETBINDINGS", "Load Keybindings" },
  { "SLACKHACKS_OPTIONS", "Open Options" },
  { "SLACKHACKS_LISTVIEW_BAG", "Open Listview Bag" },
  { "SLACKHACKS_RAID_STATUS_REPORT", "Report Raid Status",
    --- Hide this Retail-only action on other clients.
    ---@return boolean hidden Whether the action is unavailable on this client.
    hidden = function() return not isRetail() end },
  { "SLACKHACKS_RAID_STATUS_WINDOW", "Toggle Raid Status Window",
    --- Hide this Retail-only action on other clients.
    ---@return boolean hidden Whether the action is unavailable on this client.
    hidden = function() return not isRetail() end },
  { "SLACKHACKS_QUICK_KEYBIND_MODE", "Open Quick Keybind Mode" },
  { "SLACKHACKS_CLICK_CASTING", "Open Click Casting" }
})
addBindingOptions(keybindingOptions, "specialization", "Switch Specialization", 50, {
  { "SLACKHACKS_SWITCH_SPEC_1", "Switch to Class Spec 1" },
  { "SLACKHACKS_SWITCH_SPEC_2", "Switch to Class Spec 2" },
  { "SLACKHACKS_SWITCH_SPEC_3", "Switch to Class Spec 3" },
  { "SLACKHACKS_SWITCH_SPEC_4", "Switch to Class Spec 4" }
})
addBindingOptions(keybindingOptions, "bestUseItems", "Best Use Items", 100, {
  { "SLACKHACKS_BEST_HEALING_POTION", "Use Best Healing Potion" },
  { "SLACKHACKS_BEST_MANA_POTION", "Use Best Mana Potion" },
  { "SLACKHACKS_BEST_BANDAGE", "Use Best Bandage" }
}, "Use the strongest matching item in your bags with these keys. Equal-strength items use the smallest stack first.")
addBindingOptions(keybindingOptions, "combat", "Combat", 150, {
  { "SLACKHACKS_ASSIST_TANK", "Assist Tank Macro", nil, ASSIST_TANK_BINDING_DETAIL }
})
addBindingOptions(keybindingOptions, "dialog", "Dialog", 200, {
  { "SLACKHACKS_TOGGLE_QUEST_ALL_AUTOMATION", "Toggle All NPC Auto-Interacts" },
  { "SLACKHACKS_TOGGLE_QUEST_AUTO_ACCEPT", "Toggle Auto-Accept Quests" },
  { "SLACKHACKS_TOGGLE_QUEST_AUTO_COMPLETE", "Toggle Auto-Complete Quests" },
  { "SLACKHACKS_TOGGLE_QUEST_AUTO_CLICK_FIRST_OPTION", "Toggle Auto-Click First Dialog Option" },
  { "EXTRAACTIONBUTTON1", "Extra Action", dialogBindingUnavailable, "Also changes the real Extra Action Button on Retail." }
})
local mountBindingEntries = {}
for _, action in ipairs(MOUNT_ACTIONS) do
  mountBindingEntries[#mountBindingEntries + 1] = {
    action.binding, action.name,
    --- Disables module-only controls while the character's Mounts module is off.
    ---@return boolean unavailable
    function() return not action.static and not db.char.mounts.enabled end,
  }
end
addBindingOptions(keybindingOptions, "mounts", "Mounts", 250, mountBindingEntries)
keybindingOptions.dialogKeybindingsHeader = { type = "header", name = "Dialog Keybindings", order = 300 }
keybindingOptions.numberKeys = {
  name = "Keybind NPC Dialog Options to Number Keys",
  desc = "Keybind NPC dialog options to the number keys and shows each shortcut before its text.",
  type = "toggle",
  descStyle = "inline",
  width = "full",
  disabled = function() return not db.profile.dialog.enabled end,
  get = function() return db.profile.dialog.numberKeys end,
  set = function(_, value) Self.Dialog:SetOption("numberKeys", value) end,
  order = 301
}
keybindingOptions.spacebar = {
  name = "Use Spacebar to Accept/Complete Quest",
  desc = "keybinds Spacebar to accept or complete the current quest. Disabled when choosing between quest rewards.",
  type = "toggle",
  descStyle = "inline",
  width = "full",
  --- Disables the control while its module is off.
  ---@return boolean
  disabled = function() return not db.profile.dialog.enabled end,
  --- Reads the profile's Spacebar shortcut setting.
  ---@return boolean
  get = function() return db.profile.dialog.spacebar end,
  --- Applies the Spacebar shortcut setting.
  ---@param _ table AceConfig option info.
  ---@param value boolean
  set = function(_, value) Self.Dialog:SetOption("spacebar", value) end,
  order = 302
}

--- Build a color option for one dungeon nameplate category.
---@param key string Saved color key.
---@param name string Display name.
---@param order number Option order.
---@return table option AceConfig color option.
local function nameplateColorOption(key, name, order)
  return {
    name = name,
    type = "color",
    order = order,
    --- Disable colors while dungeon highlights are inactive.
    ---@return boolean disabled
    disabled = function() return not db.profile.nameplates.enabled or not db.profile.nameplates.highlightEnemies end,
    --- Read this category's saved color.
    ---@return number r, number g, number b
    get = function()
      local c = db.profile.nameplates.colors[key]
      return c.r, c.g, c.b
    end,
    --- Save the color and repaint visible plates.
    ---@param _ table AceConfig option info.
    ---@param r number Red component.
    ---@param g number Green component.
    ---@param b number Blue component.
    set = function(_, r, g, b)
      local c = db.profile.nameplates.colors[key]
      c.r, c.g, c.b = r, g, b
      if Self.Nameplates:IsEnabled() then Self.Nameplates:Refresh() end
    end,
  }
end

options = {
  type = "group",
  name = ADDON_DISPLAY_NAME,
  icon = SLACKHACKS_ICON,
  args = {
    enable = {
      name = "Enable Addon",
      desc = "Fully enables/disables the entire addon",
      type = "toggle",
      width = "normal",
      get = function() return Self:IsEnabled() end,
      set = function() if Self:IsEnabled() then Self:Disable() else Self:Enable() end end,
      order = 0 -- first
    },
    minimapIcon = {
      name = "Minimap Icon",
      desc = "Show the SlackHacks minimap icon. (Always appears when un-reported errors occur)",
      type = "toggle",
      width = "normal",
      get = function()
        return db and db.profile and db.profile.minimapIcon and db.profile.minimapIcon.enabled ~= false
      end,
      set = function(_, value)
        if not db.profile.minimapIcon then db.profile.minimapIcon = { minimapPos = 220 } end
        db.profile.minimapIcon.enabled = value
        updateMinimapIcon()
      end,
      order = 0.5
    },
    reportBug = {
      name = "Report Bugs",
      desc = "View and report recorded errors, or open the bug report link on GitHub if no errors are logged.",
      type = "execute",
      width = "normal",
      func = function()
        reportBugs()
      end,
      order = 0.8
    },
    inventory = {
      type = "group",
      name = "Inventory",
      desc = "Small quality-of-life features.",
      order = 6,
      args = {
        overview = goldModuleOverview("Small quality-of-life features for managing your inventory."),
        hideBagsFrame = {
          name = "Hide Bags Frame",
          desc = "Hides the Blizzard Backpack and Bag icons/frame. " ..
            "(Useful if you only use keyboard shortcuts to open your bags.)",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.inventory.hideBagsFrame end,
          set = function(_, value)
            db.profile.inventory.hideBagsFrame = value
            applyHideBagsFrame()
          end,
          order = 1
        },
        autoSellGreyItems = {
          name = "Auto-Sell |cffff4040ALL|r Grey Items",
          desc = "Use Blizzard's grey-item sale when visiting a merchant. This sells all grey items, including protected items, unless Listview Bag's Auto-Sell Junk is enabled.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.inventory.autoSellGreyItems end,
          set = function(_, value) db.profile.inventory.autoSellGreyItems = value end,
          order = 3
        },
        autoRepairGroup = {
          type = "group",
          name = "Auto Repair",
          desc = "Automatically repair all items when visiting a merchant.",
          inline = true,
          order = 4,
          args = {
            autoRepair = {
              name = "Enable Auto Repair",
              desc = "Automatically repair all items when visiting a merchant.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.inventory.autoRepair end,
              set = function(_, value) db.profile.inventory.autoRepair = value end,
              order = 1
            },
            autoRepairMode = {
              name = "Funds",
              desc = "Choose which funds to use for automatic repairs.",
              type = "select",
              width = "full",
              values = {
                personal = "Personal Funds",
                guild = "Guild Funds",
                guildRaid = "Guild Funds (Only in Raids)"
              },
              sorting = { "personal", "guild", "guildRaid" },
              get = function() return db.profile.inventory.autoRepairMode end,
              set = function(_, value) db.profile.inventory.autoRepairMode = value end,
              disabled = function() return not db.profile.inventory.autoRepair end,
              order = 2
            },
            autoRepairModeDescription = {
              type = "description",
              name = "Choose which funds to use for automatic repairs.",
              width = "full",
              order = 3
            }
          },
        },
        inventoryLog = {
          type = "group",
          name = "Inventory Log",
          desc = "A searchable history of this character's item activity, including when using Blizzard's bags.",
          order = 4.75,
          args = {
            overview = goldModuleOverview("A searchable history of this character's item activity."),
            enabled = {
              name = "Enable Inventory Log Module",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              order = 1,
              --- Read the module preference.
              ---@return boolean enabled Whether the module is selected.
              get = function() return Self.InventoryLog:IsLoggingEnabled() end,
              --- Enable/disable the Ace3 module and offer to clear existing history.
              ---@param _ table AceConfig option path.
              ---@param value boolean Module preference.
              set = function(_, value) Self.InventoryLog:SetLoggingEnabled(value) end,
            },
            entriesToKeep = {
              name = "Log entries to keep: ",
              desc = "Keep the newest entries. Cleanup runs periodically; lowering this limit also cleans up immediately.",
              type = "input",
              width = "full",
              order = 2,
              --- Show the numeric retention limit.
              ---@return string count Retention input.
              get = function() return tostring(Self.InventoryLog:GetSettings().entriesToKeep) end,
              --- Apply a validated retention limit.
              ---@param _ table AceConfig option path.
              ---@param value string Retention input.
              set = function(_, value) Self.InventoryLog:SetEntriesToKeep(value) end,
              --- Reject nonpositive, fractional, and nonnumeric limits.
              ---@param _ table AceConfig option path.
              ---@param value string Retention input.
              ---@return boolean|string valid Validation result.
              validate = function(_, value) return Self.InventoryLog:ValidateEntriesToKeep(value) end,
              --- Follow the module's enabled state.
              ---@return boolean disabled Whether the input is disabled.
              disabled = function() return not Self.InventoryLog:IsLoggingEnabled() end,
            },
            actionsToLog = {
              type = "group",
              name = "Sources to Log",
              inline = true,
              order = 3,
              args = {},
              --- Follow the module's enabled state.
              ---@return boolean disabled Whether recording preferences are disabled.
              disabled = function() return not Self.InventoryLog:IsLoggingEnabled() end,
            },
            clearLog = {
              type = "execute",
              name = "Clear Log",
              order = 4,
              --- Confirm before clearing this character's history, including while disabled.
              func = function() Self.InventoryLog:RequestClearLog() end,
            },
          },
        },
        listviewBag = {
          type = "group",
          name = "Listview Bag",
          desc = "A sortable list-view alternative to the default grid bag window.",
          order = 5,
          args = {
            overview = goldModuleOverview("A sortable list-view alternative to the default grid bag window."),
            enabled = {
              name = "Enable Listview Bag Module",
              desc = "Enables Listview Bag features. The Blizzard backpack menu offers to enable the module when switching to it.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.listviewBag.enabled end,
              set = function(_, value)
                db.profile.listviewBag.enabled = value
                if value then
                  Self.ListviewBag:Enable()
                else
                  Self.ListviewBag:Disable()
                end
              end,
              order = 1
            },
            interactions = {
              type = "group", name = "Interactions", inline = true, order = 2,
              disabled = listviewBagUnavailable,
              args = bagOpeningOptions("interactions", {
                { "all", "Open on ALL interactions" },
                { "vendor", "Open on Vendor interaction" },
                { "bank", "Open on Bank interaction" },
                { "auction", "Open on Auction House interaction" },
                { "mail", "Open on Mail interaction" },
              }),
            },
            clicks = {
              type = "group", name = "Clicks", inline = true, order = 2.1,
              disabled = listviewBagUnavailable,
              args = bagOpeningOptions("clicks", {
                { "all", "Open on ALL bag clicks" },
                { "backpack", "Open on Backpack click" },
                { "reagent", "Open on Reagent Bag click" },
                { "specialty", "Open on Quiver/Ammo/Soul Shard Bag click" },
              }),
            },
            bagBindings = {
              type = "group", name = "Keybindings", inline = true, order = 2.2,
              disabled = listviewBagUnavailable,
              args = {
                backpack = {
                  type = "toggle", name = "Override Backpack Open", order = 1, width = "full",
                  --- Read the backpack shortcut preference.
                  ---@return boolean enabled Whether the shortcut is overridden.
                  get = function() return db.profile.listviewBag.bagBindings.backpack end,
                  --- Save and apply the backpack shortcut preference.
                  ---@param _ table Option path.
                  ---@param value boolean Selected value.
                  set = function(_, value)
                    db.profile.listviewBag.bagBindings.backpack = value
                    Self.ListviewBag:UpdateListViewBindings()
                  end,
                },
                allBags = {
                  type = "toggle", name = "Override All-Bags Open", order = 2, width = "full",
                  --- Read the all-bags shortcut preference.
                  ---@return boolean enabled Whether the shortcut is overridden.
                  get = function() return db.profile.listviewBag.bagBindings.allBags end,
                  --- Save and apply the all-bags shortcut preference.
                  ---@param _ table Option path.
                  ---@param value boolean Selected value.
                  set = function(_, value)
                    db.profile.listviewBag.bagBindings.allBags = value
                    Self.ListviewBag:UpdateListViewBindings()
                  end,
                },
                listviewKey1 = bindingKeyOption("SLACKHACKS_LISTVIEW_BAG", "Open Listview Bag", 1, 3,
                  listviewBagUnavailable),
                listviewKey2 = bindingKeyOption("SLACKHACKS_LISTVIEW_BAG", "Open Listview Bag", 2, 4,
                  listviewBagUnavailable),
              },
            },
            essentials = {
              type = "group",
              name = "\"Essentials\" Filter Items",
              inline = true,
              args = {},
              order = 8
            },
            autoDepositBankItems = {
              name = "Auto-Deposit Bank Flagged Items",
              desc = "Automatically deposit eligible items flagged for Bank when opening the bank. Items that cannot be deposited remain flagged.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.listviewBag.autoDepositBankItems end,
              set = function(_, value) Self.ListviewBag:SetAutoDepositBankItems(value) end,
              disabled = function() return not db.profile.listviewBag.enabled end,
              order = 2.75
            },
            autoSellMarkedItems = {
              name = "Auto-Sell Junk",
              desc = "Sell unprotected grey items and items marked as Junk when opening a vendor. This takes precedence over Auto-Sell ALL Grey Items.",
              descStyle = "inline",
              type = "toggle",
              get = function() return db.profile.listviewBag.autoSellMarkedItems end,
              set = function(_, value) Self.ListviewBag:SetAutoSellJunk(value) end,
              disabled = function() return not db.profile.listviewBag.enabled end,
              width = "full",
              order = 3
            },
            autoVendorItems = {
              name = "Junk Items",
              desc = "Items marked Always are remembered by exact variant.",
              type = "group",
              inline = true,
              args = {},
              order = 4
            },
            autoAuctionItems = {
              name = "Auction Items",
              desc = "Items marked Always are remembered for auctioning.",
              type = "group",
              inline = true,
              args = {},
              order = 5
            },
            autoBankItems = {
              name = "Bank Items",
              desc = "Items marked Always are remembered for depositing into the bank.",
              type = "group",
              inline = true,
              args = {},
              order = 6
            }
          }
        },
      }
    },
    controls = {
      type = "group",
      name = "Controls",
      desc = "Camera behavior and keybinding options.",
      order = 3,
      args = {
        overview = goldModuleOverview("Camera behavior and keybinding options."),
        keybindings = {
          type = "group",
          name = "Keybindings",
          order = 3,
          args = keybindingOptions
        },
        maximumCameraZoom = {
          name = "Maximum Camera Zoom",
          desc = "Allow the camera to zoom out to its maximum distance.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.controls.maximumCameraZoom end,
          set = function(_, value)
            db.profile.controls.maximumCameraZoom = value
            Self.Controls:ApplyAll()
          end,
          order = 1
        },
        enableDynamicCamera = {
          name = "Enable Dynamic Camera (Basic Mode)",
          desc = "Causes the camera to shift in view for more visibility. Try it out!",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.controls.enableDynamicCamera end,
          set = function(_, value)
            db.profile.controls.enableDynamicCamera = value
            Self.Controls:ApplyAll()
          end,
          order = 2
        }
      }
    },
    graphics = {
      type = "group",
      name = "Graphics",
      order = 4,
      args = {
        overview = {
          type = "description",
          name = "|cffffd100Adjust hidden client graphics settings. Values apply while the Graphics module is enabled and can be reset individually or all at once.|r",
          fontSize = "medium",
          width = "full",
          order = 0
        },
        enabled = {
          name = "Enable Graphics Module",
          desc = "Enable custom hidden graphical options. When disabled, standard game defaults are restored.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.graphics.enabled end,
          set = function(_, value) Self.Graphics:SetEnabled(value) end,
          order = 0.1
        },
        resetToDefaults = {
          name = "Reset All Graphics Options to Defaults",
          desc = "Resets every graphics option to its game default.",
          type = "execute",
          disabled = function() return not db.profile.graphics.enabled end,
          func = function() Self.Graphics:ResetToDefaults() end,
          order = 0.6
        },
        hdrOutputGroup = {
          type = "group",
          name = "HDR Output",
          hidden = function() return not Self.Graphics:IsOptionAvailable("hdrOutput") end,
          inline = true,
          order = 0.7,
          args = {
            hdrOutput = {
              name = "Enable HDR Output",
              desc = "Enable HDR output when supported by the monitor and render settings.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.hdrOutput end,
              set = function(_, value)
                db.profile.graphics.hdrOutput = value
                Self.Graphics:Apply("hdrOutput")
              end,
              order = 1
            },
            resetHDROutput = {
              name = "Reset to Default",
              desc = "Restore the game's default HDR output setting.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("hdrOutput") end,
              order = 1.1
            },
            hdrFactor = {
              name = "HDR Factor",
              desc = "Adjusts how far above SDR lighting HDR is allowed to push. The value is capped by the monitor's peak brightness.",
              type = "range",
              min = 1,
              max = 8,
              step = 0.1,
              width = "full",
              disabled = function()
                return not db.profile.graphics.enabled or not db.profile.graphics.hdrOutput
              end,
              get = function() return db.profile.graphics.hdrFactor end,
              set = function(_, value)
                db.profile.graphics.hdrFactor = value
                Self.Graphics:Apply("hdrFactor")
              end,
              order = 2
            },
            resetHDRFactor = {
              name = "Reset to Default",
              desc = "Restore the game's default HDR factor.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("hdrFactor") end,
              order = 2.1
            },
            enableHDRBrightness = {
              name = "Use Custom HDR Brightness",
              desc = "Use the custom brightness value below instead of the monitor-reported level.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disables this filter when node icons and nameplates are off.
              ---@return boolean disabled Whether this filter is disabled.
              disabled = function()
                return not db.profile.graphics.enabled or not db.profile.graphics.hdrOutput
              end,
              get = function() return db.profile.graphics.enableHDRBrightness end,
              set = function(_, value)
                db.profile.graphics.enableHDRBrightness = value
                Self.Graphics:Apply("hdrBrightness")
              end,
              order = 3
            },
            hdrBrightness = {
              name = "HDR Brightness (nits)",
              desc = "Set the brightness level for the interface and standard-range content, in nits.",
              type = "range",
              min = 80,
              max = 1000,
              step = 1,
              width = "full",
              disabled = function()
                return not db.profile.graphics.enabled or not db.profile.graphics.hdrOutput
                  or not db.profile.graphics.enableHDRBrightness
              end,
              get = function() return db.profile.graphics.hdrBrightness end,
              set = function(_, value)
                db.profile.graphics.hdrBrightness = value
                Self.Graphics:Apply("hdrBrightness")
              end,
              order = 4
            },
            resetHDRBrightness = {
              name = "Reset to Default",
              desc = "Restore the game's default HDR brightness value.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("hdrBrightness") end,
              order = 4.1
            },
            enableHDRPeakBrightness = {
              name = "Use Custom HDR Peak Brightness",
              desc = "Use the custom peak brightness value below instead of the monitor-reported level.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function()
                return not db.profile.graphics.enabled or not db.profile.graphics.hdrOutput
              end,
              get = function() return db.profile.graphics.enableHDRPeakBrightness end,
              set = function(_, value)
                db.profile.graphics.enableHDRPeakBrightness = value
                Self.Graphics:Apply("hdrPeakBrightness")
              end,
              order = 5
            },
            hdrPeakBrightness = {
              name = "HDR Peak Brightness (nits)",
              desc = "Set the brightest level the monitor can display in HDR, in nits.",
              type = "range",
              min = 200,
              max = 4000,
              step = 10,
              width = "full",
              disabled = function()
                return not db.profile.graphics.enabled or not db.profile.graphics.hdrOutput
                  or not db.profile.graphics.enableHDRPeakBrightness
              end,
              get = function() return db.profile.graphics.hdrPeakBrightness end,
              set = function(_, value)
                db.profile.graphics.hdrPeakBrightness = value
                Self.Graphics:Apply("hdrPeakBrightness")
              end,
              order = 6
            },
            resetHDRPeakBrightness = {
              name = "Reset to Default",
              desc = "Restore the game's default HDR peak brightness value.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("hdrPeakBrightness") end,
              order = 6.1
            },
            hdrDesc = {
              name = "|cff808080HDR output is a boolean CVar (0/1); factor is a floating-point multiplier (default: 2.0, range: 1.0-8.0). Brightness and peak brightness override values are in nits.|r",
              type = "description",
              width = "full",
              order = 7
            }
          }
        },
        weatherDensityGroup = {
          type = "group",
          name = "Weather Density",
          hidden = function() return not Self.Graphics:IsOptionAvailable("weatherDensity") end,
          inline = true,
          order = 0.8,
          args = {
            weatherDensity = {
              name = "Density",
              desc = "Controls the intensity and density of precipitation and weather effects such as rain, snow, and sandstorms (0: Off, 1: Light, 2: Medium, 3: Heavy / Maximum).",
              type = "range",
              min = 0,
              max = 3,
              step = 1,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.weatherDensity end,
              set = function(_, value)
                db.profile.graphics.weatherDensity = value
                Self.Graphics:Apply("weatherDensity")
              end,
              order = 1
            },
            resetWeatherDensity = {
              name = "Reset to Default",
              desc = "Restore the game's default weather density.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("weatherDensity") end,
              order = 1.1
            },
            weatherDensityDesc = {
              name = "|cff808080Controls the intensity of weather effects like rain, snow, and storms (0: Off, 1: Light, 2: Medium, 3: Heavy). (CVar: weatherDensity | Default: 2 | Max: 3)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        groundEffectDensityGroup = {
          type = "group",
          name = "Ground Effect Density",
          hidden = function() return not Self.Graphics:IsOptionAvailable("groundEffectDensity") end,
          inline = true,
          order = 1,
          args = {
            groundEffectDensity = {
              name = "Density",
              desc = "Controls the density of ground foliage and clutter, such as grass, flowers, ferns, and small rocks.",
              type = "range",
              min = 16,
              max = 256,
              step = 1,
              bigStep = 16,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.groundEffectDensity end,
              set = function(_, value)
                db.profile.graphics.groundEffectDensity = value
                Self.Graphics:Apply("groundEffectDensity")
              end,
              order = 1
            },
            resetGroundEffectDensity = {
              name = "Reset to Default",
              desc = "Restore the game's default ground effect density.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("groundEffectDensity") end,
              order = 1.1
            },
            groundEffectDensityDesc = {
              name = "|cff808080Controls density of ground clutter (grass, flowers, ferns, rocks). (CVar: groundEffectDensity | Default: 16 | Max: 256)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        groundEffectFadeGroup = {
          type = "group",
          name = "Ground Effect Fade Distance",
          hidden = function() return not Self.Graphics:IsOptionAvailable("groundEffectFade") end,
          inline = true,
          order = 2,
          args = {
            groundEffectFade = {
              name = "Fade Distance",
              desc = "Controls the distance from the player at which ground clutter begins to fade into the distance.",
              type = "range",
              min = 50,
              max = 370,
              step = 1,
              bigStep = 10,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.groundEffectFade end,
              set = function(_, value)
                db.profile.graphics.groundEffectFade = value
                Self.Graphics:Apply("groundEffectFade")
              end,
              order = 1
            },
            resetGroundEffectFade = {
              name = "Reset to Default",
              desc = "Restore the game's default ground effect fade distance.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("groundEffectFade") end,
              order = 1.1
            },
            groundEffectFadeDesc = {
              name = "|cff808080Controls the distance at which ground clutter begins fading into the background. (CVar: groundEffectFade | Default: 70 | Max: 370)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        groundEffectDistGroup = {
          type = "group",
          name = "Ground Effect Render Distance",
          hidden = function() return not Self.Graphics:IsOptionAvailable("groundEffectDist") end,
          inline = true,
          order = 3,
          args = {
            groundEffectDist = {
              name = "Render Distance",
              desc = "Controls the maximum draw distance at which ground clutter (grass, plants, rocks) is rendered.",
              type = "range",
              min = 40,
              max = 500,
              step = 1,
              bigStep = 10,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.groundEffectDist end,
              set = function(_, value)
                db.profile.graphics.groundEffectDist = value
                Self.Graphics:Apply("groundEffectDist")
              end,
              order = 1
            },
            resetGroundEffectDist = {
              name = "Reset to Default",
              desc = "Restore the game's default ground effect render distance.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("groundEffectDist") end,
              order = 1.1
            },
            groundEffectDistDesc = {
              name = "|cff808080Controls the maximum draw distance for ground clutter to minimize pop-in. (CVar: groundEffectDist | Default: 70 | Max: 500)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        lodObjectFadeScaleGroup = {
          type = "group",
          name = "LoD Object Fade Scale",
          hidden = function() return not Self.Graphics:IsOptionAvailable("lodObjectFadeScale") end,
          inline = true,
          order = 4,
          args = {
            lodObjectFadeScale = {
              name = "Fade Scale (%)",
              desc = "Scales the fade distance for level of detail (LoD) objects and doodads. Higher values keep distant structures and objects visible further away.",
              type = "range",
              min = 50,
              max = 200,
              step = 1,
              bigStep = 5,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.lodObjectFadeScale end,
              set = function(_, value)
                db.profile.graphics.lodObjectFadeScale = value
                Self.Graphics:Apply("lodObjectFadeScale")
              end,
              order = 1
            },
            resetLodObjectFadeScale = {
              name = "Reset to Default",
              desc = "Restore the game's default LoD object fade scale.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("lodObjectFadeScale") end,
              order = 1.1
            },
            lodObjectFadeScaleDesc = {
              name = "|cff808080Scales the distance over which level of detail (LoD) objects fade out (50% - 200%). (CVar: lodObjectFadeScale | Default: 100 | Max: 200)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        lodObjectCullSizeGroup = {
          type = "group",
          name = "LoD Object Cull Size",
          hidden = function() return not Self.Graphics:IsOptionAvailable("lodObjectCullSize") end,
          inline = true,
          order = 5,
          args = {
            lodObjectCullSize = {
              name = "Cull Pixel Size",
              desc = "Screen-space pixel size threshold below which small objects and doodads are culled (not drawn). Lower values force smaller and more distant objects to render.",
              type = "range",
              min = 1,
              max = 35,
              step = 1,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.lodObjectCullSize end,
              set = function(_, value)
                db.profile.graphics.lodObjectCullSize = value
                Self.Graphics:Apply("lodObjectCullSize")
              end,
              order = 1
            },
            resetLodObjectCullSize = {
              name = "Reset to Default",
              desc = "Restore the game's default LoD object cull size.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("lodObjectCullSize") end,
              order = 1.1
            },
            lodObjectCullSizeDesc = {
              name = "|cff808080Pixel size threshold below which small objects are culled. Lower values render smaller/distant doodads. (CVar: lodObjectCullSize | Default: 15 | Min: 1)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        terrainLodDistGroup = {
          type = "group",
          name = "Terrain LoD Distance",
          hidden = function() return not Self.Graphics:IsOptionAvailable("terrainLodDist") end,
          inline = true,
          order = 6,
          args = {
            terrainLodDist = {
              name = "Terrain LoD Distance",
              desc = "Controls the draw distance for high-detail terrain mesh geometry, reducing visible terrain morphing and popping in the distance.",
              type = "range",
              min = 200,
              max = 1000,
              step = 10,
              bigStep = 50,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.terrainLodDist end,
              set = function(_, value)
                db.profile.graphics.terrainLodDist = value
                Self.Graphics:Apply("terrainLodDist")
              end,
              order = 1
            },
            resetTerrainLodDist = {
              name = "Reset to Default",
              desc = "Restore the game's default terrain LoD distance.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("terrainLodDist") end,
              order = 1.1
            },
            terrainLodDistDesc = {
              name = "|cff808080Controls the draw distance for high-detail terrain meshes, preventing terrain geometry popping. (CVar: terrainLodDist | Default: 400 | Max: 1000)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        resampleAlwaysSharpenGroup = {
          type = "group",
          name = "Resample Sharpening",
          hidden = function() return not Self.Graphics:IsOptionAvailable("resampleAlwaysSharpen") end,
          inline = true,
          order = 7,
          args = {
            resampleAlwaysSharpen = {
              name = "Always Run Resample Sharpening",
              desc = "Runs the spatial sharpening filter pass (FSR / CAS) even when rendering at native resolution without upscaling, producing a sharper, clearer image. Uncheck to unset and restore default.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.resampleAlwaysSharpen end,
              set = function(_, value)
                db.profile.graphics.resampleAlwaysSharpen = value
                Self.Graphics:Apply("resampleAlwaysSharpen")
              end,
              order = 1
            },
            resetResampleAlwaysSharpen = {
              name = "Reset to Default",
              desc = "Restore the game's default ResampleAlwaysSharpen setting.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("resampleAlwaysSharpen") end,
              order = 1.1
            },
            resampleAlwaysSharpenDesc = {
              name = "|cff808080Runs sharpness pass even at native resolution. (CVar: ResampleAlwaysSharpen | Default: Off / 0 | Max: On / 1)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
        reflectionModeGroup = {
          type = "group",
          name = "Water Reflection Mode",
          hidden = function() return not Self.Graphics:IsOptionAvailable("reflectionMode") end,
          inline = true,
          order = 8,
          args = {
            reflectionMode = {
              name = "Mode",
              desc = "Controls water reflection detail (0: Disabled, 1: Terrain, 2: Terrain and objects, 3: Full reflections including player models, NPCs, and sky).",
              type = "range",
              min = 0,
              max = 3,
              step = 1,
              width = "full",
              disabled = function() return not db.profile.graphics.enabled end,
              get = function() return db.profile.graphics.reflectionMode end,
              set = function(_, value)
                db.profile.graphics.reflectionMode = value
                Self.Graphics:Apply("reflectionMode")
              end,
              order = 1
            },
            resetReflectionMode = {
              name = "Reset to Default",
              desc = "Restore the game's default water reflection mode.",
              type = "execute",
              disabled = function() return not db.profile.graphics.enabled end,
              func = function() Self.Graphics:ResetOption("reflectionMode") end,
              order = 1.1
            },
            reflectionModeDesc = {
              name = "|cff808080Controls water reflection detail (0: Off, 1: Terrain, 2: Objects, 3: Full with entities & sky). (CVar: reflectionMode | Default: 0 | Max: 3)|r",
              type = "description",
              width = "full",
              order = 2
            }
          }
        },
      }
    },
    mouseRing = {
      type = "group",
      name = "Mouse Ring",
      desc = "Shows a ring around your mouse cursor.",
      order = 8,
      args = {
        overview = goldModuleOverview("Shows a ring around your mouse cursor, with controls for when it appears and how it looks."),
        enabled = {
          name = "Enable Mouse Ring Module",
          desc = "Show a ring around your mouse cursor.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.mouseRing.enabled end,
          set = function(_, value) Self.MouseRing:SetEnabled(value) end,
          order = 0.1
        },
        showOutOfCombat = {
          name = "Show Out of Combat",
          desc = "Also show the ring while out of combat. When disabled, the ring only appears while you're " ..
            "in combat.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          disabled = function() return not db.profile.mouseRing.enabled end,
          get = function() return db.profile.mouseRing.showOutOfCombat end,
          set = function(_, value)
            db.profile.mouseRing.showOutOfCombat = value
            Self.MouseRing:Refresh()
          end,
          order = 1
        },
        scale = {
          name = "Scale",
          desc = "Size of the ring as a percentage of its default size.",
          type = "range",
          min = 25,
          max = 100,
          step = 5,
          disabled = function() return not db.profile.mouseRing.enabled end,
          get = function() return db.profile.mouseRing.scale end,
          set = function(_, value)
            db.profile.mouseRing.scale = value
            Self.MouseRing:Refresh()
          end,
          order = 2
        },
        opacity = {
          name = "Opacity",
          desc = "Opacity of the ring.",
          type = "range",
          min = 0,
          max = 100,
          step = 1,
          disabled = function() return not db.profile.mouseRing.enabled end,
          get = function() return db.profile.mouseRing.opacity end,
          set = function(_, value)
            db.profile.mouseRing.opacity = value
            Self.MouseRing:Refresh()
          end,
          order = 3
        },
        color = {
          name = "Color",
          desc = "Color of the ring.",
          type = "color",
          hasAlpha = false,
          disabled = function() return not db.profile.mouseRing.enabled end,
          get = function()
            local color = db.profile.mouseRing.color
            return color.r, color.g, color.b
          end,
          set = function(_, r, g, b)
            db.profile.mouseRing.color.r = r
            db.profile.mouseRing.color.g = g
            db.profile.mouseRing.color.b = b
            Self.MouseRing:Refresh()
          end,
          order = 4
        },
        resetAppearance = {
          name = "Reset Appearance",
          desc = "Restore Scale, Opacity, and Color to their defaults.",
          type = "execute",
          disabled = function() return not db.profile.mouseRing.enabled end,
          func = resetMouseRingAppearance,
          order = 5
        }
      }
    },
    debug = {
      type = "group",
      name = "Debug",
      desc = "Debugging, error logging, and reporting options.",
      order = 2,
      args = {
        overview = goldModuleOverview("Configure error capture, debug output, reporting, and automatic log cleanup."),
        errorReportingGroup = {
          type = "group",
          name = "Error Logging and Reporting",
          desc = "Captures and reports errors that occur within SlackHacks.",
          inline = true,
          order = 1,
          args = {
            logErrors = {
              name = "Log Errors",
              desc = "Captures errors that occur specifically within SlackHacks (not other addons), with timestamps, " ..
                "character names, and de-duplicated by message. Works independently of Debug Mode. " ..
                "BugSack and BugGrabber continue capturing all errors normally.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.global.logs and db.global.logs.errorLoggingEnabled end,
              set = function(_, value)
                Self.Debug:SetErrorLoggingEnabled(value)
              end,
              order = 1
            },
            showReportErrorLog = {
              name = "Report Errors",
              desc = "Opens a window displaying all errors formatted in GitHub-compatible Markdown, provides a " ..
                "direct issue link, and attempts to report pending logs directly to Slack.",
              type = "execute",
              func = function() reportBugs() end,
              order = 2
            },
            clearErrorLog = {
              name = "Clear Error Log",
              desc = "Clear the SlackHacks Error Log.",
              type = "execute",
              func = function()
                clearErrorLogs()
                if Self.Debug and Self.Debug.RefreshMarkdown then
                  Self.Debug:RefreshMarkdown()
                end
                prn("SlackHacks Error Log cleared")
              end,
              confirm = true,
              order = 3
            }
          }
        },
        debugModeGroup = {
          type = "group",
          name = "Debug Mode",
          desc = "Debug logging and verbose output options.",
          inline = true,
          order = 2,
          args = {
            debugLogging = {
              name = "Debug Logging",
              desc = "Prints debug information to the chat window and logs to DB for later analysis.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.global.logs and db.global.logs.isDebugging end,
              set = function()
                toggleDebugging()
              end,
              order = 1
            },
            clearDebugLogs = {
              name = "Clear Debug Logs",
              desc = "Clear all debug logs stored in SlackHacksDB.",
              type = "execute",
              func = function()
                clearDebugLogs()
                prn("debug logs cleared")
              end,
              confirm = true,
              order = 2
            }
          }
        },
        logPurgeGroup = {
          type = "group",
          name = "Log Purging",
          desc = "Automatically remove old debug logs and error logs so SlackHacksDB doesn't grow unbounded.",
          inline = true,
          order = 3,
          args = {
            logPurgeEnabled = {
              name = "Automatically Purge Old Logs",
              desc = "Once per login, remove logged entries older than the configured number of hours.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.global.logs and db.global.logs.logPurgeEnabled end,
              set = function(_, value)
                if not db.global.logs then db.global.logs = { debug = {}, error = {} } end
                db.global.logs.logPurgeEnabled = value
              end,
              order = 1
            },
            logPurgeHours = {
              name = "Keep Logs For (Hours)",
              desc = "Number of hours to keep a log entry before it is eligible for automatic purging.",
              type = "input",
              width = "full",
              get = function() return tostring(db.global.logs and db.global.logs.logPurgeHours or 48) end,
              set = function(_, value)
                if not db.global.logs then db.global.logs = { debug = {}, error = {} } end
                db.global.logs.logPurgeHours = tonumber(value)
              end,
              validate = function(_, value)
                local hours = tonumber(value)
                return hours and hours >= LOG_PURGE_MIN_HOURS and hours <= LOG_PURGE_MAX_HOURS
              end,
              disabled = function() return not (db.global.logs and db.global.logs.logPurgeEnabled) end,
              order = 2
            },
            purgeNow = {
              name = "Purge Old Logs Now",
              desc = "Immediately remove logged entries older than the configured number of hours.",
              type = "execute",
              func = function()
                purgeOldLogs()
                prn("old logs purged")
              end,
              order = 3
            }
          }
        }
      }
    },
    utilities = {
      type = "group",
      name = "Utilities",
      desc = "Small, optional convenience tools.",
      order = 2.5,
      args = {
        overview = goldModuleOverview("Small, optional tools that complement the native UI."),
        tomtomWayCommand = {
          name = "TomTom |cffffd100/way|r Command",
          desc = "Enables usage of TomTom's |cffffd100/way|r command that creates a native Blizzard waypoint instead.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          disabled = function() return not Self.Utilities:SupportsWaypoints() end,
          get = function() return db.profile.utilities.tomtomWayCommand end,
          set = function(_, value)
            db.profile.utilities.tomtomWayCommand = value
            Self.Utilities:ApplyAll()
          end,
          order = 2
        },
        showInGameNavigation = {
          name = "Show In-Game Navigation",
          desc = "Renders the Retail in-world diamond pointing where to go for objectives.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          --- Hides the toggle on clients without the navigation CVar.
          ---@return boolean hidden Whether the option should be hidden.
          hidden = function() return not Self.Utilities:SupportsInGameNavigation() end,
          --- Reads the client's in-world navigation CVar.
          ---@return boolean shown Whether in-world navigation is shown.
          get = function() return Self.Utilities:IsInGameNavigationShown() end,
          --- Toggles the client's in-world navigation CVar.
          ---@param _ table AceConfig option info.
          ---@param value boolean Whether to show in-world navigation.
          set = function(_, value) Self.Utilities:SetInGameNavigationShown(value) end,
          order = 2.5
        },
        addIconPickerSearch = {
          name = "Add Search to Icon Picker",
          desc = "Adds a Search box to the Macro and Equipment Set icon pickers.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          --- Read the active profile's icon picker search preference.
          ---@return boolean enabled Whether search injection is enabled.
          get = function() return db.profile.utilities.addIconPickerSearch end,
          --- Apply the icon picker search preference immediately.
          ---@param _ table AceConfig option info.
          ---@param value boolean Whether to inject icon search.
          set = function(_, value)
            db.profile.utilities.addIconPickerSearch = value
            Self.Utilities:ApplyAll()
          end,
          order = 2.6
        },
        autoOpenLootContainers = {
          name = "Auto-Open Loot Containers",
          type = "group",
          inline = true,
          order = 2.75,
          --- Reads the active profile's opt-in container preference.
          ---@param info table AceConfig option path.
          ---@return boolean enabled Whether this container is enabled.
          get = function(info) return db.profile.utilities.autoOpenLootContainers[info[#info]] end,
          --- Updates container tracking and opens enabled containers already in the bags.
          ---@param info table AceConfig option path.
          ---@param value boolean Whether to open carried containers.
          set = function(info, value) Self.Utilities:SetLootContainerEnabled(info[#info], value) end,
          args = {},
        },
        nodes = {
          name = "Loot Sparkles & Nameplates",
          type = "group",
          inline = true,
          --- Hides Forever-specific loot-effect and node-nameplate controls on other client types.
          ---@return boolean hidden Whether these options should be hidden.
          hidden = function() return not isForever() end,
          order = 3,
          args = {
            lootSparkles = {
              name = "Loot Sparkles",
              desc = "Enables Blizzard's native loot sparkles that appear for lootable corpses and certain interactable quest objects.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Reads the active profile's quest sparkle preference.
              ---@return boolean enabled Whether quest sparkles are enabled.
              get = function() return Self.Utilities:IsLootSparklesEnabled() end,
              --- Updates the quest sparkle CVar through its module.
              ---@param _ table AceConfig option info.
              ---@param value boolean Whether to enable quest sparkles.
              set = function(_, value) Self.Utilities:SetLootSparklesEnabled(value) end,
              order = 1
            },
            enabled = {
              name = "Node Icons & Nameplates",
              desc = "Blizzard's accessibility icon option for this is all-or-nothing, sorry.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Reads whether node icons and nameplates are enabled.
              ---@return boolean enabled Whether node icons and nameplates are enabled.
              get = function() return db.profile.utilities.nodes.nameplates.enabled end,
              --- Enables or disables interactable-node icons and nameplates.
              ---@param _ table AceConfig option info.
              ---@param value boolean Whether node icons and nameplates are enabled.
              set = function(_, value)
                Self.Utilities:SetNodeNameplateOption("enabled", value)
              end,
              order = 2
            },
            nodeFilterDescription = {
              name = "Show nameplate name for these nodes:",
              type = "description",
              width = "full",
              --- Disables the node category options when the master setting is off.
              ---@return boolean disabled Whether the description is disabled.
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              order = 3
            },
            quest = {
              name = "Quest Objects",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disables this category when node icons and nameplates are off.
              ---@return boolean disabled Whether this category is disabled.
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              --- Reads whether native soft targeting is enabled for quest objects.
              ---@return boolean enabled Whether quest-object soft targeting is enabled.
              get = function() return db.profile.utilities.nodes.nameplates.quest end,
              --- Updates the quest-object soft-target preference and target CVars.
              ---@param _ table AceConfig option info.
              ---@param value boolean Whether to enable quest-object soft targeting.
              set = function(_, value) Self.Utilities:SetNodeNameplateOption("quest", value) end,
              order = 4
            },
            herbs = {
              name = "Herbs",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disables this category when node icons and nameplates are off.
              ---@return boolean disabled Whether this category is disabled.
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              --- Reads whether native soft targeting is enabled for herbs.
              ---@return boolean enabled Whether herb soft targeting is enabled.
              get = function() return db.profile.utilities.nodes.nameplates.herbs end,
              --- Updates the herb soft-target preference and target CVars.
              ---@param _ table AceConfig option info.
              ---@param value boolean Whether to enable herb soft targeting.
              set = function(_, value) Self.Utilities:SetNodeNameplateOption("herbs", value) end,
              order = 5
            },
            ore = {
              name = "Ore Veins",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disables this category when node icons and nameplates are off.
              ---@return boolean disabled Whether this category is disabled.
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              --- Reads whether native soft targeting is enabled for ore.
              ---@return boolean enabled Whether ore soft targeting is enabled.
              get = function() return db.profile.utilities.nodes.nameplates.ore end,
              --- Updates the ore soft-target preference and target CVars.
              ---@param _ table AceConfig option info.
              ---@param value boolean Whether to enable ore soft targeting.
              set = function(_, value) Self.Utilities:SetNodeNameplateOption("ore", value) end,
              order = 6
            },
            onlyInteractable = {
              name = "Only Interactable Nameplates",
              desc = "Only show a nameplate name for nodes you can actually interact with.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              --- Reads whether unavailable nodes are excluded from nameplates.
              ---@return boolean enabled Whether only-interactable filtering is enabled.
              get = function()
                return db.profile.utilities.nodes.nameplates.onlyInteractable
              end,
              --- Updates whether unavailable nodes are excluded from nameplates.
              ---@param _ table AceConfig option info.
              ---@param value boolean Whether to show only interactable nodes.
              set = function(_, value)
                Self.Utilities:SetNodeNameplateOption("onlyInteractable", value)
              end,
              order = 7
            },
            textColor = {
              name = "Text Color",
              type = "color",
              hasAlpha = false,
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              --- Reads the configured node-nameplate text color.
              ---@return number red Red color component.
              ---@return number green Green color component.
              ---@return number blue Blue color component.
              get = function()
                local color = db.profile.utilities.nodes.nameplates.textColor
                return color.r, color.g, color.b
              end,
              --- Updates the configured node-nameplate text color.
              ---@param _ table AceConfig option info.
              ---@param red number Red color component.
              ---@param green number Green color component.
              ---@param blue number Blue color component.
              set = function(_, red, green, blue)
                Self.Utilities:SetNodeNameplateTextColor(red, green, blue)
              end,
              order = 8
            },
            resetTextColor = {
              name = "Reset Color",
              type = "execute",
              disabled = function()
                return not db.profile.utilities.nodes.nameplates.enabled
              end,
              --- Resets the node-nameplate text color to its default gold.
              func = function()
                Self.Utilities:ResetNodeNameplateTextColor()
              end,
              order = 9
            }
          }
        },
      }
    },
    combat = {
      type = "group",
      name = "Combat",
      desc = "Combat and group-assistance features.",
      order = 11,
      args = {
        overview = goldModuleOverview("Combat and group-assistance features."),
        assistTankMacro = {
          type = "group",
          name = "Assist Tank Macro",
          inline = true,
          order = 1,
          --- Read mode preferences or the current profile's editor values.
          ---@param info table AceConfig option path.
          ---@return boolean|string value
          get = function(info)
            local key = info[#info]
            if key == "macroName" or key == "macroCommands" then
              return Self.Combat:GetDraft(key)
            end
            return db.profile.combat.assistTankMacro[key]
          end,
          --- Validate text edits and apply valid changes and checkbox preferences immediately.
          ---@param info table AceConfig option path.
          ---@param value boolean|string Requested value.
          set = function(info, value)
            local key = info[#info]
            if key == "macroName" or key == "macroCommands" then
              Self.Combat:SetDraft(key, value)
            else
              Self.Combat:SetOption(key, value)
            end
          end,
          args = {
            description = {
              type = "description",
              name = "Automatically creates and updates a macro that will '/assist' the TANK by name. " ..
                "Without a tank, Hunters and Warlocks assist their living pet; other classes attack their current target.",
              order = 0
            },
            enabled = {
              type = "toggle",
              name = "Enable Assist Tank Macro",
              width = "full",
              order = 1
            },
            assistTankKey1 = bindingKeyOption("SLACKHACKS_ASSIST_TANK", "Assist Tank Macro", 1, 1.1, nil, ASSIST_TANK_BINDING_DETAIL),
            assistTankKey2 = bindingKeyOption("SLACKHACKS_ASSIST_TANK", "Assist Tank Macro", 2, 1.2, nil, ASSIST_TANK_BINDING_DETAIL),
            macroName = {
              type = "input",
              name = "Macro Name",
              desc = "Character-specific macro name (1 to 16 characters). Defaults to @TANK.",
              width = "full",
              order = 3
            },
            recreateMacroNow = {
              type = "execute",
              name = "Recreate Macro Now",
              desc = "Create the macro if missing, or update it with the current settings. Updates during combat wait until combat ends.",
              --- Require the feature to be enabled, independently of custom editing mode.
              ---@return boolean disabled
              disabled = function() return not db.profile.combat.assistTankMacro.enabled end,
              --- Validate the current settings and recreate or update the character macro.
              func = function() Self.Combat:SaveMacro() end,
              order = 3.5
            },
            addFocusAssist = {
              type = "toggle",
              name = "Add Focus Assist",
              desc = "If a focus is set, will '/assist' them instead of the tank.",
              descStyle = "inline",
              width = "full",
              --- Custom mode controls its own commands, so the focus preference cannot be edited.
              ---@return boolean disabled
              disabled = function() return db.profile.combat.assistTankMacro.useCustomMacro end,
              order = 2
            },
            assistCurrentTarget = {
              type = "toggle",
              name = "Assist Current Target Over Tank",
              desc = "If you have a current friendly target, assist them instead of the tank.",
              descStyle = "inline",
              width = "full",
              --- Custom mode controls its own assist commands.
              ---@return boolean disabled
              disabled = function() return db.profile.combat.assistTankMacro.useCustomMacro end,
              order = 2.2
            },
            tankMarkSkull = {
              type = "toggle",
              name = "As Tank, Mark |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:0|t Skull Instead",
              desc = "Marks current target as skull instead of assisting yourself (lol).",
              descStyle = "inline",
              width = "full",
              order = 2.5
            },
            customMacro = {
              type = "group",
              name = "Custom Macro",
              inline = true,
              order = 4,
              args = {
                useCustomMacro = {
                  type = "toggle",
                  name = "Use Custom Macro",
                  desc = "Write your own macro instead of using the generated one you see below.",
                  descStyle = "inline",
                  width = "full",
                  order = 1
                },
                macroCommands = {
                  type = "input",
                  name = "Macro Commands",
                  desc = "Must contain the word 'TANK' which is replaced with the current tank's name.",
                  multiline = 5,
                  width = "full",
                  --- Standard templates are displayed but cannot be edited.
                  ---@return boolean disabled
                  disabled = function() return not db.profile.combat.assistTankMacro.useCustomMacro end,
                  order = 2
                },
                resetCommands = {
                  type = "execute",
                  name = "Reset Commands",
                  desc = "Restore and apply the standard commands for the assist preferences.",
                  --- Only allow resetting commands while the custom editor is editable.
                  ---@return boolean disabled
                  disabled = function() return not db.profile.combat.assistTankMacro.useCustomMacro end,
                  --- Restore the editor's default template.
                  func = function() Self.Combat:ResetCommands() end,
                  order = 3
                },
                saveMacro = {
                  type = "execute",
                  name = "Save Macro",
                  desc = "Save the macro immediately.",
                  --- Only allow saving edits while the custom editor is editable.
                  ---@return boolean disabled
                  disabled = function() return not db.profile.combat.assistTankMacro.useCustomMacro end,
                  --- Validate and save the staged macro configuration.
                  func = function() Self.Combat:SaveMacro() end,
                  order = 4
                }
              }
            }
          }
        },
        paladin = {
          type = "group",
          name = "Paladin",
          desc = "Class-specific Paladin tracker.",
          --- Keep the Retail-only experiment visible solely to its tester.
          ---@return boolean hidden
          hidden = function() return not isSlackwise() or not isRetail() end,
          order = 2,
          args = {
            overview = goldModuleOverview("Track Holy Shock charges and position the tracker in Edit Mode."),
            trackHolyShockCharges = {
              name = "Track Holy Shock Charges",
              desc = "Show a circular charge tracker for Holy Shock. Can be repositioned anywhere in Edit Mode.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.combat.paladin.trackHolyShockCharges end,
              --- Apply the Holy Shock tracking setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean Enabled state.
              set = function(_, value)
                db.profile.combat.paladin.trackHolyShockCharges = value
                Self.ChargeTracking:Refresh()
              end,
              order = 1
            },
            onlyInCombat = {
              name = "Only Show in Combat",
              desc = "Only display the Holy Shock charge tracker while in combat.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.combat.paladin.onlyInCombat end,
              --- Apply the tracker's combat-only visibility setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean Combat-only state.
              set = function(_, value)
                db.profile.combat.paladin.onlyInCombat = value
                Self.ChargeTracking:Refresh()
              end,
              disabled = function() return not db.profile.combat.paladin.trackHolyShockCharges end,
              order = 2
            },
            openEditMode = {
              name = "Position Charge Tracker via Edit Mode",
              desc = "Open Blizzard's Edit Mode to position the Holy Shock charge tracker.",
              type = "execute",
              func = function()
                if InCombatLockdown() then return end
                if SettingsPanel and SettingsPanel:IsShown() then
                  HideUIPanel(SettingsPanel)
                end
                if EditModeManagerFrame then
                  ShowUIPanel(EditModeManagerFrame)
                end
              end,
              disabled = function() return not db.profile.combat.paladin.trackHolyShockCharges end,
              order = 3
            }
          }
        }
      }
    },
    nameplates = {
      type = "group",
      name = "Nameplates",
      desc = "Nameplate features.",
      order = 11.5,
      args = {
        overview = goldModuleOverview("Improve visibility of enemy nameplates."),
        enabled = {
          name = "Enable Nameplates Module",
          desc = "Enable the selected casting-nameplate and dungeon highlight features.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          --- Read the nameplate module's master switch.
          ---@return boolean enabled
          get = function() return db.profile.nameplates.enabled end,
          --- Toggle the nameplate module while preserving feature preferences.
          ---@param _ table AceConfig option info.
          ---@param value boolean Enabled state.
          set = function(_, value) Self.Nameplates:SetEnabled(value) end,
          order = 0.1
        },
        raiseCastingNameplates = {
          name = "Raise Casting Nameplates",
          desc = "Raise enemy nameplates while they are casting.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          --- Disable cast raising while the module is off.
          ---@return boolean disabled
          disabled = function() return not db.profile.nameplates.enabled end,
          --- Read the casting-nameplate preference.
          ---@return boolean enabled
          get = function() return db.profile.nameplates.raiseCastingNameplates end,
          --- Apply the casting-nameplate setting and clear old tracking state.
          ---@param _ table AceConfig option info.
          ---@param value boolean Enabled state.
          set = function(_, value)
            db.profile.nameplates.raiseCastingNameplates = value
            Self.Nameplates:Refresh()
          end,
          order = 1
        },
        highlightEnemies = {
          name = "Highlight Dungeon Casters and Mini-Bosses",
          desc = "Show colored outlines on caster and mini-boss nameplates in five-player dungeons.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          --- Disable highlighting preferences while the module is off.
          ---@return boolean disabled
          disabled = function() return not db.profile.nameplates.enabled end,
          --- Read the dungeon highlighting preference.
          ---@return boolean enabled
          get = function() return db.profile.nameplates.highlightEnemies end,
          --- Save and apply the highlighting preference.
          ---@param _ table AceConfig option info.
          ---@param value boolean Enabled state.
          set = function(_, value)
            db.profile.nameplates.highlightEnemies = value
            Self.Nameplates:Refresh()
          end,
          order = 2
        },
        casterColor = nameplateColorOption("caster", "Spell Casters", 3),
        minibossColor = nameplateColorOption("miniboss", "Mini-Bosses", 4),
        resetColors = {
          name = "Reset Colors",
          desc = "Restore both highlight colors to their defaults.",
          type = "execute",
          order = 5,
          --- Disable color resets while dungeon highlights are inactive.
          ---@return boolean disabled
          disabled = function() return not db.profile.nameplates.enabled or not db.profile.nameplates.highlightEnemies end,
          --- Restore the default colors and repaint visible highlights.
          func = function()
            for _, key in ipairs({ "caster", "miniboss" }) do
              local color, default = db.profile.nameplates.colors[key], dbDefaults.profile.nameplates.colors[key]
              color.r, color.g, color.b = default.r, default.g, default.b
            end
            if Self.Nameplates:IsEnabled() then Self.Nameplates:Refresh() end
          end,
        },
      }
    },
    minimap = {
      type = "group",
      name = "Minimap",
      desc = "Minimap shape, opacity, and button visibility.",
      order = 5,
      args = {
        overview = goldModuleOverview("Customize the minimap's shape, appearance, opacity, and visible buttons."),
        enabled = {
          name = "Enable Minimap Module",
          desc = "Enable minimap enhancements. When disabled, the minimap looks and behaves exactly like " ..
            "stock Blizzard UI.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.minimap.enabled end,
          set = function(_, value)
            db.profile.minimap.enabled = value
            if value then
              Self.Minimap:Enable()
            else
              Self.Minimap:Disable()
            end
            Self.Minimap:Refresh()
          end,
          order = 0.05
        },
        openEditMode = {
          name = "Open Edit Mode",
          desc = "Open Blizzard's Edit Mode and select the Minimap to configure its visual settings and " ..
            "position/size.",
          type = "execute",
          func = openEditMode,
          disabled = function() return not db.profile.minimap.enabled end,
          order = 0.1
        },
        showAllMinimapTracking = {
          name = "Show All Tracking Options",
          desc = "Show all minimap tracking options,\nincluding the option to turn off target tracking.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          disabled = function() return not db.profile.minimap.enabled end,
          get = function() return db.profile.minimap.showAllMinimapTracking end,
          set = function(_, value)
            db.profile.minimap.showAllMinimapTracking = value
            Self.Minimap:Refresh()
          end,
          order = 0.2
        },
        showAddonIconsOnHover = {
          name = "Show Addon Icons on Hover Only",
          desc = "Only show addon minimap icons and the Addon Compartment when hovering over the minimap.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          disabled = function() return not db.profile.minimap.enabled end,
          get = function() return db.profile.minimap.showAddonIconsOnHover end,
          set = function(_, value)
            db.profile.minimap.showAddonIconsOnHover = value
            Self.Minimap:Refresh()
          end,
          order = 1
        },
        addonsInCompartment = {
          name = "Move Addon Icons to Addon Compartment",
          desc = "Move third-party addon icons into the Addon Compartment menu instead of showing them on " ..
            "the minimap.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          disabled = function() return not db.profile.minimap.enabled end,
          get = function() return db.profile.minimap.addonsInCompartment end,
          set = function(_, value)
            db.profile.minimap.addonsInCompartment = value
            Self.Minimap:Refresh()
          end,
          order = 2
        },
        hideDiel = {
          name = "Hide Day/Night Icon",
          desc = [[Hide the big useless day/night (diel) icon (Classic/Forever).]],
          type = "toggle",
          descStyle = "inline",
          width = "full",
          disabled = function() return not db.profile.minimap.enabled end,
          get = function() return db.profile.minimap.hideDiel end,
          set = function(_, value)
            db.profile.minimap.hideDiel = value
            Self.Minimap:Refresh()
          end,
          hidden = function() return isRetail() end,
          order = 3
        },
        opacityGroup = {
          type = "group",
          name = "Opacity",
          inline = true,
          disabled = function() return not db.profile.minimap.enabled end,
          order = 5,
          args = {
            alpha = {
              name = "Opacity",
              desc = "Base opacity of the minimap.",
              type = "range",
              min = 0,
              max = 100,
              step = 1,
              get = function() return db.profile.minimap.alpha end,
              set = function(_, value)
                db.profile.minimap.alpha = value
                Self.Minimap:Refresh()
              end,
              order = 1
            },
            fadeEnabled = {
              name = "Fade Based on Combat / Movement",
              desc = "Temporarily use a different opacity while in combat or while moving.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.minimap.fadeEnabled end,
              set = function(_, value)
                db.profile.minimap.fadeEnabled = value
                Self.Minimap:Refresh()
              end,
              order = 2
            },
            combatAlpha = {
              name = "Combat Opacity",
              type = "range",
              min = 0,
              max = 100,
              step = 1,
              get = function() return db.profile.minimap.combatAlpha end,
              set = function(_, value)
                db.profile.minimap.combatAlpha = value
                Self.Minimap:Refresh()
              end,
              disabled = function() return not db.profile.minimap.fadeEnabled end,
              order = 3
            },
            movingAlpha = {
              name = "Moving Opacity",
              type = "range",
              min = 0,
              max = 100,
              step = 1,
              get = function() return db.profile.minimap.movingAlpha end,
              set = function(_, value)
                db.profile.minimap.movingAlpha = value
                Self.Minimap:Refresh()
              end,
              disabled = function() return not db.profile.minimap.fadeEnabled end,
              order = 4
            }
          }
        },
        squareGroup = {
          type = "group",
          name = "Square Minimap",
          inline = true,
          disabled = function() return not db.profile.minimap.enabled end,
          order = 6,
          args = {
            enableSquare = {
              name = "Enable",
              desc = "Enable square minimap shape with title bar.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.minimap.shape == "square" end,
              set = function(_, value)
                db.profile.minimap.shape = value and "square" or "circle"
                Self.Minimap:Refresh()
              end,
              order = 1
            },
            showIconsOnHover = {
              name = "Show Blizzard Icons On Hover",
              desc = "Only show standard minimap icons (Calendar, Tracking, etc.) when hovering over the minimap.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showIconsOnHover end,
              set = function(_, value)
                db.profile.minimap.showIconsOnHover = value
                Self.Minimap:Refresh()
              end,
              order = 2
            },
            showZoneText = {
              name = "Show Zone Text",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showZoneText end,
              set = function(_, value)
                db.profile.minimap.showZoneText = value
                Self.Minimap:Refresh()
              end,
              order = 3
            },
            showClock = {
              name = "Show Clock",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showClock end,
              set = function(_, value)
                db.profile.minimap.showClock = value
                Self.Minimap:Refresh()
              end,
              order = 4
            },
            showTracking = {
              name = "Show Tracking",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showTracking end,
              set = function(_, value)
                db.profile.minimap.showTracking = value
                Self.Minimap:Refresh()
              end,
              order = 5
            },
            showCalendar = {
              name = "Show Calendar",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showCalendar end,
              set = function(_, value)
                db.profile.minimap.showCalendar = value
                Self.Minimap:Refresh()
              end,
              order = 6
            },
            showInstanceDifficulty = {
              name = "Show Instance Difficulty",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showInstanceDifficulty end,
              set = function(_, value)
                db.profile.minimap.showInstanceDifficulty = value
                Self.Minimap:Refresh()
              end,
              order = 8
            },
            showExpansionLandingPage = {
              name = "Show Expansion Landing Page",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showExpansionLandingPage end,
              set = function(_, value)
                db.profile.minimap.showExpansionLandingPage = value
                Self.Minimap:Refresh()
              end,
              order = 9
            },
            showAddonCompartment = {
              name = "Show Addon Compartment",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.minimap.enabled or db.profile.minimap.shape ~= "square" end,
              get = function() return db.profile.minimap.showAddonCompartment end,
              set = function(_, value)
                db.profile.minimap.showAddonCompartment = value
                Self.Minimap:Refresh()
              end,
              order = 10
            }
          }
        }
      }
    },
    reminders = {
      type = "group",
      name = "Reminders",
      desc = "Reminders for consumable buffs and talent loadouts.",
      order = 7.5,
      args = {
        overview = goldModuleOverview("Get reminded about things that are easy to forget, like consumable buffs and switching to the right talent loadout for your content."),
        enabled = {
          name = "Enable Reminders Module",
          desc = "Enable all Reminders features: Consumable Buff Reminders and Talent Loadouts. " ..
            "Turning this off disables all of them.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.reminders.enabled end,
          set = function(_, value) Self.Reminders:SetEnabled(value) end,
          order = 0.05
        },
        buffs = {
          type = "group",
          name = "Consumable Buff Reminders",
          desc = "Reminds you to keep up raid/dungeon consumables\nwith clickable icons.",
                    order = 2,
          disabled = remindersDisabled,
          args = {
            overview = goldModuleOverview("Get clickable reminders for food, flask, oil, and augment rune buffs in Mythic dungeons and raids."),
            enabled = {
              name = "Enable Consumable Buff Reminders Module",
              desc = "Show consumable buff reminders.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.reminders.buffs.enabled end,
              set = function(_, value)
                db.profile.reminders.buffs.enabled = value
                Self.Buffs:Refresh()
              end,
              order = 0.05
            },
            openEditMode = {
              name = "Position Buff Icons via Edit Mode",
              desc = "Open Blizzard's Edit Mode to position the buff reminder icons.",
              type = "execute",
              func = function()
                if InCombatLockdown() then return end
                if SettingsPanel and SettingsPanel:IsShown() then
                  HideUIPanel(SettingsPanel)
                end
                if EditModeManagerFrame then
                  ShowUIPanel(EditModeManagerFrame)
                end
              end,
              order = 0.1
            },
            showGlow = {
              name = "Show Item Glow",
              desc = "Show the proc golden glow on the icons to catch your attention.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.reminders.buffs.showGlow end,
              set = function(_, value)
                db.profile.reminders.buffs.showGlow = value
                Self.Buffs:Refresh()
              end,
              order = 0.5
            },
            showIfExpiringGroup = {
              type = "group",
              name = "Buff Expiration",
              inline = true,
              order = 0.6,
              args = {
                showIfExpiring = {
                  name = "Show Buffs if They'll Expire Mid-Mythic / Raid Boss",
                  desc = "Show reminders when a timed buff will expire before the Mythic dungeon timer or " ..
                    "estimated raid boss fight ends.",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.showIfExpiring end,
                  set = function(_, value)
                    db.profile.reminders.buffs.showIfExpiring = value
                    Self.Buffs:Refresh()
                  end,
                  order = 1
                },
                durationPosition = {
                  name = "Duration Remaining Position",
                  desc = "Where to show the buff's remaining duration relative to its icon.",
                  type = "select",
                  width = "full",
                  values = {
                    above = "Above Icon",
                    below = "Below Icon"
                  },
                  sorting = { "above", "below" },
                  get = function() return db.profile.reminders.buffs.durationPosition end,
                  set = function(_, value)
                    db.profile.reminders.buffs.durationPosition = value
                    Self.Buffs:Refresh()
                  end,
                  disabled = function() return not db.profile.reminders.buffs.showIfExpiring end,
                  order = 2
                }
              }
            },
            contentGroup = {
              type = "group",
              name = "Where to Remind",
              inline = true,
              order = 1,
              args = {
                mythicDungeons = {
                  name = "In Mythic Dungeons",
                  desc = "Show buff reminders while in a Mythic (or Mythic Keystone)\ndungeon with a group.",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.contentTypes.mythicDungeons end,
                  set = function(_, value)
                    db.profile.reminders.buffs.contentTypes.mythicDungeons = value
                    Self.Buffs:Refresh()
                  end,
                  order = 1
                },
                nonLfrRaids = {
                  name = "In (Non-LFR) Raids",
                  desc = "Show buff reminders while in a Normal, Heroic, or Mythic raid\nwith a group.",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.contentTypes.nonLfrRaids end,
                  set = function(_, value)
                    db.profile.reminders.buffs.contentTypes.nonLfrRaids = value
                    Self.Buffs:Refresh()
                  end,
                  order = 2
                }
              }
            },
            categoriesGroup = {
              type = "group",
              name = "Buffs to Track",
              inline = true,
              order = 2,
              args = {
                food = {
                  name = "Food Buff",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.categories.food end,
                  set = function(_, value)
                    db.profile.reminders.buffs.categories.food = value
                    Self.Buffs:Refresh()
                  end,
                  order = 1
                },
                flask = {
                  name = "Flask Buff",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.categories.flask end,
                  set = function(_, value)
                    db.profile.reminders.buffs.categories.flask = value
                    Self.Buffs:Refresh()
                  end,
                  order = 2
                },
                oil = {
                  name = "Oil Buff",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.categories.oil end,
                  set = function(_, value)
                    db.profile.reminders.buffs.categories.oil = value
                    Self.Buffs:Refresh()
                  end,
                  order = 3
                },
                rune = {
                  name = "Augment Rune Buff",
                  type = "toggle",
                  descStyle = "inline",
                  width = "full",
                  get = function() return db.profile.reminders.buffs.categories.rune end,
                  set = function(_, value)
                    db.profile.reminders.buffs.categories.rune = value
                    Self.Buffs:Refresh()
                  end,
                  order = 4
                }
              }
            },
            iconSize = {
              name = "Icon Size",
              desc = "Size of the buff reminder icons as a percentage of the standard aura icon size.",
              type = "range",
              min = 50,
              max = 300,
              step = 5,
              get = function() return db.profile.reminders.buffs.iconSize end,
              set = function(_, value)
                db.profile.reminders.buffs.iconSize = value
                Self.Buffs:Refresh()
              end,
              order = 5
            },
            iconGap = {
              name = "Icon Gap",
              desc = "Space between the buff reminder icons.",
              type = "range",
              min = 0,
              max = 100,
              step = 1,
              get = function() return db.profile.reminders.buffs.iconGap end,
              set = function(_, value)
                db.profile.reminders.buffs.iconGap = value
                Self.Buffs:Refresh()
              end,
              order = 6
            }
          }
        },
        talents = talentReminderOptions(),
      }
    },
    infoDisplay = {
      type = "group",
      name = "Info Display",
      desc = "Displays equipment information overlays on your character sheet.",
      order = 7,
      args = {
        overview = goldModuleOverview("Display item levels, upgrade tracks, stats, enchants, and gems directly on equipment icons."),
        enabled = {
          name = "Enable Info Display Module",
          desc = "Enable all Info Display features: Char Sheet, Weeklies, Raid Status, and the Guildie and Friends lists. " ..
            "Turning this off disables all of them.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.infoDisplay.enabled end,
          set = function(_, value) Self.InfoDisplay:SetEnabled(value) end,
          order = 0.05
        },
        stackPlayerLists = {
          name = "Stacked Friends/Guildies List ('Players Online' Window)",
          desc = "Show the Friends and Guildie lists stacked in one collapsible \"Players Online\" window, " ..
            "like the Objective Tracker's sections, instead of in their own windows.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          hidden = function() return not isRetailOrForever() end,
          disabled = infoDisplayDisabled,
          get = function() return db.profile.infoDisplay.playersOnline.stacked end,
          set = function(_, value) Self.InfoDisplay:SetStackLists(value) end,
          order = 0.1
        },
        stackOrder = {
          name = "List Stack Order",
          desc = "Which list is shown on top in the Players Online window.",
          type = "select",
          values = { friends = "Friends, Guildies", guildies = "Guildies, Friends" },
          sorting = { "friends", "guildies" },
          hidden = function() return not isRetailOrForever() end,
          disabled = function() return infoDisplayDisabled() or not db.profile.infoDisplay.playersOnline.stacked end,
          get = function() return db.profile.infoDisplay.playersOnline.stackOrder end,
          set = function(_, value) Self.InfoDisplay:SetStackOrder(value) end,
          order = 0.2
        },
        raidStatus = {
          type = "group",
          name = "Raid Status",
          desc = "Check your group's consumables and raid buffs during ready checks.",
          order = 1.5,
          --- Restricts Raid Status to Retail.
          ---@return boolean hidden Whether the client is unsupported.
          hidden = function() return not isRetail() end,
          disabled = infoDisplayDisabled,
          args = {
            enabled = {
              name = "Enable Raid Status Module",
              desc = "Show the raid status window and report missing selected buffs on ready checks.",
              type = "toggle", width = "full", descStyle = "inline", order = 1,
              --- Reads the sub-module's enabled preference.
              ---@return boolean enabled Whether Raid Status is enabled.
              get = function() return db.profile.infoDisplay.raidStatus.enabled end,
              --- Applies the sub-module's enabled preference.
              ---@param _ table AceConfig option path.
              ---@param value boolean Whether to enable Raid Status.
              set = function(_, value) Self.RaidStatus:SetEnabled(value) end,
            },
            show = {
              name = "Show Raid Status",
              desc = "Open the window, or use /shraidstatus. Use /shraidstatus report to send a report.",
              type = "execute", order = 2,
              --- Disables the action while either switch is off.
              ---@return boolean disabled Whether the action is unavailable.
              disabled = function() return infoDisplayDisabled() or not db.profile.infoDisplay.raidStatus.enabled end,
              --- Opens the status window.
              func = function() Self.RaidStatus:RequestWindow() end,
            },
            onlyRaidLeader = {
              type = "toggle", name = "Only enable when Raid Leader", order = 2.6, width = "full",
              desc = "Only show the window and run checks or reports while you are the raid leader.",
              --- Reads the leadership restriction.
              ---@return boolean enabled Whether raid leadership is required.
              get = function() return db.profile.infoDisplay.raidStatus.onlyRaidLeader end,
              --- Applies the leadership restriction immediately.
              ---@param _ table Option path.
              ---@param value boolean Whether raid leadership is required.
              set = function(_, value)
                db.profile.infoDisplay.raidStatus.onlyRaidLeader = value
                Self.RaidStatus:Refresh()
              end,
            },
            difficulties = {
              type = "group", name = "Raid Difficulties", inline = true, order = 2.7,
              args = raidStatusDifficultyOptions(),
            },
            fitToContent = {
              type = "toggle", name = "Fit to Content", order = 2.25,
              desc = "Automatically size the window for the current group. Turn this off to show a resize handle and size the window manually.",
              --- Disables sizing while either switch is off.
              ---@return boolean disabled Whether this option is unavailable.
              disabled = function() return infoDisplayDisabled() or not db.profile.infoDisplay.raidStatus.enabled end,
              --- Reads the automatic sizing preference.
              ---@return boolean enabled Whether automatic sizing is enabled.
              get = function() return db.profile.infoDisplay.raidStatus.fitToContent end,
              --- Applies the automatic sizing preference.
              ---@param _ table AceConfig option path.
              ---@param value boolean Whether to fit to content.
              set = function(_, value) Self.RaidStatus:SetFitToContent(value) end,
            },
            reportDestination = {
              type = "select",
              name = "Report Destination",
              desc = "Choose where automatic and manual reports go. Group chat uses raid, party, or instance chat. " ..
                "In raids, selected low-quality food and flasks and players who cannot be checked are always " ..
                "reported to raid chat, even with No Message.",
              order = 2.5,
              values = { group = "Group Chat", ["local"] = "Local Chat Only", none = "No Message" },
              sorting = { "group", "local", "none" },
              --- Disables the destination while either switch is off.
              ---@return boolean disabled Whether this option is unavailable.
              disabled = function() return infoDisplayDisabled() or not db.profile.infoDisplay.raidStatus.enabled end,
              --- Reads the destination for all Raid Status reports.
              ---@return string destination Saved destination.
              get = function() return db.profile.infoDisplay.raidStatus.reportDestination end,
              --- Saves the destination for all Raid Status reports.
              ---@param _ table AceConfig option path.
              ---@param value string Selected destination.
              set = function(_, value) db.profile.infoDisplay.raidStatus.reportDestination = value end,
            },
            checks = {
              type = "group", name = "Report Checks", inline = true, order = 3,
              --- Disables the checks while either switch is off.
              ---@return boolean disabled Whether the checks are unavailable.
              disabled = function() return infoDisplayDisabled() or not db.profile.infoDisplay.raidStatus.enabled end,
              args = raidStatusChecks(),
            },
            keybindings = {
              type = "group", name = "Keybindings", inline = true, order = 4,
              args = {
                reportKey1 = bindingKeyOption("SLACKHACKS_RAID_STATUS_REPORT", "Report Raid Status", 1, 1,
                  raidStatusBindingUnavailable),
                reportKey2 = bindingKeyOption("SLACKHACKS_RAID_STATUS_REPORT", "Report Raid Status", 2, 2,
                  raidStatusBindingUnavailable),
                windowKey1 = bindingKeyOption("SLACKHACKS_RAID_STATUS_WINDOW", "Toggle Raid Status Window", 1, 3,
                  raidStatusBindingUnavailable),
                windowKey2 = bindingKeyOption("SLACKHACKS_RAID_STATUS_WINDOW", "Toggle Raid Status Window", 2, 4,
                  raidStatusBindingUnavailable),
              },
            },
          },
        },
        charSheet = {
          type = "group",
          name = "Char Sheet",
          desc = "Character Sheet equipment overlay options.",
          order = 1,
          disabled = infoDisplayDisabled,
          args = {
            overview = goldModuleOverview("Display Gear Stats on the character sheet with configurable item-level, upgrade, stat, enchant, and gem details."),
            enabled = {
              name = "Enable Char Sheet Module",
              desc = "Inject the Gear Stats checkbox into the character sheet and enable its overlays.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.infoDisplay.charSheet.enabled end,
              set = function(_, value) Self.CharSheet:SetCharSheetEnabled(value) end,
              order = 1
            },
            gearStats = {
              name = "Show Gear Stats",
              desc = "Show or hide equipment overlays on your character sheet. This stays in sync with the in-game Gear Stats checkbox.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.infoDisplay.charSheet.gearStats end,
              set = function(_, value) Self.CharSheet:SetGearStatsEnabled(value) end,
              disabled = infoDisplayCharSheetDisabled,
              order = 1.5
            },
            itemLevel = {
              name = "Item Level",
              desc = "Show item level on equipment icons.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.itemLevel end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.itemLevel = value
                Self.InfoDisplay:Refresh()
              end,
              order = 2
            },
            upgradeTrack = {
              name = "Upgrade Track",
              desc = "Show upgrade track progress (e.g. '6/6 C') below item level.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return not isRetail() end,
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.upgradeTrack end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.upgradeTrack = value
                Self.InfoDisplay:Refresh()
              end,
              order = 3
            },
            maxUpgradeStar = {
              name = "Star for Max Upgrade",
              desc = "Replace the upgrade track numbers (e.g. '6/6') with the chat star icon (|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:12:12|t) when an item is fully upgraded.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return not isRetail() end,
              disabled = function() return infoDisplayCharSheetDisabled() or not db.profile.infoDisplay.charSheet.upgradeTrack end,
              get = function() return db.profile.infoDisplay.charSheet.maxUpgradeStar end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.maxUpgradeStar = value
                Self.InfoDisplay:Refresh()
              end,
              order = 3.1
            },
            slotWatermark = {
              name = "Slot Watermark Item Level",
              desc = "Show the slot's high watermark item level at the top of the side stats.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return not isRetail() end,
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.slotWatermark ~= false end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.slotWatermark = value
                Self.InfoDisplay:Refresh()
              end,
              order = 3.5
            },
            highWatermarkColoring = {
              name = function() return isRetail() and "High Watermark Coloring" or "Item Quality Coloring" end,
              desc = function()
                return isRetail()
                  and "Color item level based on upgrade track watermark tiers (White, Green, Blue, Purple, Orange, Golden)."
                  or "Color item level matching the item's quality color (Common, Uncommon, Rare, Epic, Legendary)."
              end,
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.highWatermarkColoring end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.highWatermarkColoring = value
                Self.InfoDisplay:Refresh()
              end,
              order = 4
            },
            secondaryStats = {
              name = "Secondary Stats",
              desc = "Show secondary stat totals (Crit, Haste, Mastery, Vers) and percentages in the side summary.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return not isRetail() end,
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.secondaryStats end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.secondaryStats = value
                Self.InfoDisplay:Refresh()
              end,
              order = 5
            },
            tertiaryStats = {
              name = "Tertiary Stats",
              desc = "Show tertiary stat totals (Speed, Leech, Avoidance) and percentages in the side summary.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return true end,
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.tertiaryStats end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.tertiaryStats = value
                Self.InfoDisplay:Refresh()
              end,
              order = 6
            },
            itemStats = {
              name = "Item Stats",
              desc = "Show all item stats (Strength, Agility, Stamina, Intellect, Spirit, etc.) in the side summary.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return isRetail() end,
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.itemStats end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.itemStats = value
                Self.InfoDisplay:Refresh()
              end,
              order = 6.5
            },
            enchants = {
              name = "Enchants",
              desc = "Show enchant info in the breakdown and missing enchant alert icons.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.enchants end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.enchants = value
                Self.InfoDisplay:Refresh()
              end,
              order = 7
            },
            gemSockets = {
              name = "Gem Sockets",
              desc = "Show gem info in the breakdown and missing gem alert icons.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = function() return not isRetail() end,
              disabled = infoDisplayCharSheetDisabled,
              get = function() return db.profile.infoDisplay.charSheet.gemSockets end,
              set = function(_, value)
                db.profile.infoDisplay.charSheet.gemSockets = value
                Self.InfoDisplay:Refresh()
              end,
              order = 8
            }
          }
        },
        weeklies = {
          type = "group",
          name = "Weeklies",
          desc = "Track weekly quest completions and activities.",
          order = 2,
          disabled = infoDisplayDisabled,
          args = {
            overview = goldModuleOverview("Track weekly activities and show their progress in the Objective Tracker."),
            enabled = {
              name = "Enable Weeklies Module",
              desc = "Track weekly quest completions and activities.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.infoDisplay.weeklies.enabled end,
              set = function(_, value) Self.Weeklies:SetEnabled(value) end,
              order = 0.05
            },
            trackDelves = {
              name = "Track Delves",
              desc = "Show a Delves button on the Objective Tracker with the weekly Gilded Stash, Trovehunter's " ..
                "Bounty, Valeera's level, and Delve Renown.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.infoDisplay.weeklies.trackDelves end,
              set = function(_, value) Self.Weeklies:SetTrackDelves(value) end,
              disabled = function() return not db.profile.infoDisplay.weeklies.enabled end,
              order = 1
            }
          }
        },
        guildieList = {
          type = "group",
          name = "Guildie List",
          desc = "A collapsible window listing online guild members.",
          order = 3,
          disabled = infoDisplayDisabled,
          args = {
            overview = goldModuleOverview("Show a movable, resizable, collapsible window listing your online guild members and their zones. Click a member for Invite, Whisper, and View Houses (Retail)."),
            enabled = {
              name = "Enable Guildie List Module",
              desc = "Show the online guild member window.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.infoDisplay.guildieList.enabled end,
              set = function(_, value) Self.GuildieList:SetEnabled(value) end,
              order = 0.05
            },
            lockPosition = {
              name = "Lock Position",
              desc = "Prevent dragging the window. While stacked, this controls the whole Players Online window.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return Self.InfoDisplay:GetListWindowOption("guildieList", "lockPosition") end,
              set = function(_, value) Self.InfoDisplay:SetListWindowOption("guildieList", "lockPosition", value) end,
              order = 0.1
            },
            nonInteractive = {
              name = "Make Non-Interactive",
              desc = "Let clicks, mouse movement, and scrolling pass through to the world beneath the window. " ..
                "Only the settings cog stays interactive. While stacked, this controls the whole Players Online " ..
                "window and only its topmost cog stays interactive.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return Self.InfoDisplay:GetListWindowOption("guildieList", "nonInteractive") end,
              set = function(_, value) Self.InfoDisplay:SetListWindowOption("guildieList", "nonInteractive", value) end,
              order = 0.2
            },
            fitToContent = {
              name = "Fit Window to Content",
              desc = "Automatically size the window to fit its members and locations (up to a maximum height, after which the list scrolls). Turns off manual resizing while enabled. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.fitToContent end,
              set = function(_, value) Self.GuildieList:SetFitToContent(value) end,
              order = 0.5
            },
            opacity = {
              name = "Background Opacity",
              desc = "How opaque the window's background is. Also available from the window's cog menu.",
              type = "range",
              isPercent = true,
              min = 0,
              max = 1,
              step = 0.05,
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.opacity end,
              set = function(_, value) Self.GuildieList:SetOpacity(value) end,
              order = 1
            },
            sortBy = {
              name = "Sort By",
              desc = "Sort the list by member name or by location. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "select",
              values = { name = "Name", zone = "Location" },
              sorting = { "name", "zone" },
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.sortBy end,
              set = function(_, value) Self.GuildieList:SetSortBy(value) end,
              order = 2
            },
            showInstanceIcons = {
              name = "Show Instance Icons",
              desc = "Show a Dungeon, Raid, or Delve icon after the location of members inside one. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.showInstanceIcons end,
              set = function(_, value) Self.GuildieList:SetDisplaySetting("showInstanceIcons", value) end,
              order = 3
            },
            showRankIcons = {
              name = "Show Rank Icons",
              desc = "Show the guild roster's crown icon after the Guild Master's name and its assistant icon after officers' names. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.showRankIcons end,
              set = function(_, value) Self.GuildieList:SetDisplaySetting("showRankIcons", value) end,
              order = 3.5
            },
            showFactionIcons = {
              name = "Show Faction Icons",
              desc = "Show a Horde or Alliance icon after member names. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.showFactionIcons end,
              set = function(_, value) Self.GuildieList:SetDisplaySetting("showFactionIcons", value) end,
              order = 4
            },
            factionIconsOppositeOnly = {
              name = "Only Show Opposite Faction Icon",
              desc = "Only show the faction icon for members of the opposite faction to your current character. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function()
                local settings = db.profile.infoDisplay.guildieList
                return not settings.enabled or not settings.showFactionIcons
              end,
              get = function() return db.profile.infoDisplay.guildieList.factionIconsOppositeOnly end,
              set = function(_, value) Self.GuildieList:SetDisplaySetting("factionIconsOppositeOnly", value) end,
              order = 5
            },
            showGroupIcons = {
              name = "Show In-Group Indicator Icon",
              desc = "Show a group icon after the names of members who are in a group. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.guildieList.enabled end,
              get = function() return db.profile.infoDisplay.guildieList.showGroupIcons end,
              set = function(_, value) Self.GuildieList:SetDisplaySetting("showGroupIcons", value) end,
              order = 6
            }
          }
        },
        friendsList = {
          type = "group",
          name = "Friends List",
          desc = "A collapsible window listing online friends.",
          order = 4,
          disabled = infoDisplayDisabled,
          args = {
            overview = goldModuleOverview("Show a movable, resizable, collapsible window listing your online friends and their locations."),
            enabled = {
              name = "Enable Friends List Module",
              desc = "Show the online friends window.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.infoDisplay.friendsList.enabled end,
              set = function(_, value) Self.FriendsList:SetEnabled(value) end,
              order = 0.05
            },
            lockPosition = {
              name = "Lock Position",
              desc = "Prevent dragging the window. While stacked, this controls the whole Players Online window.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return Self.InfoDisplay:GetListWindowOption("friendsList", "lockPosition") end,
              set = function(_, value) Self.InfoDisplay:SetListWindowOption("friendsList", "lockPosition", value) end,
              order = 0.1
            },
            nonInteractive = {
              name = "Make Non-Interactive",
              desc = "Let clicks, mouse movement, and scrolling pass through to the world beneath the window. " ..
                "Only the settings cog stays interactive. While stacked, this controls the whole Players Online " ..
                "window and only its topmost cog stays interactive.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return Self.InfoDisplay:GetListWindowOption("friendsList", "nonInteractive") end,
              set = function(_, value) Self.InfoDisplay:SetListWindowOption("friendsList", "nonInteractive", value) end,
              order = 0.2
            },
            fitToContent = {
              name = "Fit Window to Content",
              desc = "Automatically size the window to fit its friends and locations (up to a maximum height, after which the list scrolls). Turns off manual resizing while enabled. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.fitToContent end,
              set = function(_, value) Self.FriendsList:SetFitToContent(value) end,
              order = 0.5
            },
            opacity = {
              name = "Background Opacity",
              desc = "How opaque the window's background is. Also available from the window's cog menu.",
              type = "range",
              isPercent = true,
              min = 0,
              max = 1,
              step = 0.05,
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.opacity end,
              set = function(_, value) Self.FriendsList:SetOpacity(value) end,
              order = 1
            },
            onlyFavorites = {
              name = "Only Favorite Friends",
              desc = "Only list Battle.net friends you've marked as favorites. Turn off to list all online friends, including character friends. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.onlyFavorites end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("onlyFavorites", value) end,
              order = 1.5
            },
            onlyWoW = {
              name = "Only Playing WoW",
              desc = "Only list friends currently playing World of Warcraft, hiding those in other Blizzard games or the Battle.net app. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.onlyWoW end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("onlyWoW", value) end,
              order = 1.6
            },
            onlySameWoWVersion = {
              name = "Only Same WoW Version",
              desc = "Only list friends playing the same version of WoW as you (e.g. hide Classic players while you're on Retail). Requires Only Playing WoW. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function()
                local settings = db.profile.infoDisplay.friendsList
                return not settings.enabled or not settings.onlyWoW
              end,
              get = function() return db.profile.infoDisplay.friendsList.onlySameWoWVersion end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("onlySameWoWVersion", value) end,
              order = 1.7
            },
            sortBy = {
              name = "Sort By",
              desc = "Sort the list by name (the Friends list's order) or by location. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "select",
              values = { name = "Name", zone = "Location" },
              sorting = { "name", "zone" },
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.sortBy end,
              set = function(_, value) Self.FriendsList:SetSortBy(value) end,
              order = 1.2
            },
            showInstanceIcons = {
              name = "Show Instance Icons",
              desc = "Show a Dungeon, Raid, or Delve icon after the location of friends inside one. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.showInstanceIcons end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("showInstanceIcons", value) end,
              order = 3
            },
            showGameIcons = {
              name = "Show Game Icons",
              desc = "Show the icon of the Blizzard game or app each friend is in after their name, like the Friends list. Only shown for friends not in the same game as you (other WoW versions still show it). Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.showGameIcons end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("showGameIcons", value) end,
              order = 3.5
            },
            showFactionIcons = {
              name = "Show Faction Icons",
              desc = "Show a Horde or Alliance icon after the names of friends playing WoW. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.showFactionIcons end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("showFactionIcons", value) end,
              order = 4
            },
            factionIconsOppositeOnly = {
              name = "Only Show Opposite Faction Icon",
              desc = "Only show the faction icon for friends on the opposite faction to your current character. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function()
                local settings = db.profile.infoDisplay.friendsList
                return not settings.enabled or not settings.showFactionIcons
              end,
              get = function() return db.profile.infoDisplay.friendsList.factionIconsOppositeOnly end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("factionIconsOppositeOnly", value) end,
              order = 5
            },
            showGroupIcons = {
              name = "Show In-Group Indicator Icon",
              desc = "Show a group icon after the names of friends who are in a group. Also available from the window's cog menu.",
              descStyle = "inline",
              type = "toggle",
              width = "full",
              disabled = function() return not db.profile.infoDisplay.friendsList.enabled end,
              get = function() return db.profile.infoDisplay.friendsList.showGroupIcons end,
              set = function(_, value) Self.FriendsList:SetDisplaySetting("showGroupIcons", value) end,
              order = 6
            }
          }
        }
      }
    },
    windows = {
      type = "group",
      name = "Windows",
      desc = "Reposition and resize Blizzard windows.",
      order = 9,
      args = {
        overview = goldModuleOverview("Make windows movable, scalable, and other related goodies."),
        enabled = {
          name = "Enable Windows Module",
          desc = "Turn on the Windows features below (Movable Windows and Scaling).",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.windows.enabled end,
          set = function(_, value) Self.Windows:SetEnabled(value) end,
          order = 0.01
        },
        movableToasts = {
          name = "Make Toasts Movable in Edit Mode",
          desc = "Toasts are the popup windows in the center bottom of your screen for achievements and " ..
            "notable items. This adds a blue box to Edit Mode so you can reposition where they'll popup.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.windows.movableToasts end,
          set = function(_, value) Self.Windows:SetMoveToastsEnabled(value) end,
          disabled = function() return not db.profile.windows.enabled end,
          order = 0.2
        },
        openEditMode = {
          name = "Open Edit Mode",
          desc = "Open Blizzard's Edit Mode to reposition the toasts.",
          type = "execute",
          func = openEditMode,
          disabled = function() return not (db.profile.windows.enabled and db.profile.windows.movableToasts) end,
          order = 0.25
        },
        scalingZoneMap = {
          name = "Enable Zone Map Scaling",
          desc = "Adds a 'Change Scale' slider to the Zone Map's tab menu " ..
            "(right-click the tab).",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.windows.scalingZoneMap end,
          set = function(_, value) Self.Windows:SetZoneMapScalingEnabled(value) end,
          disabled = function() return not db.profile.windows.enabled end,
          order = 0.3
        },
        movable = {
          type = "group",
          name = "Movable Windows",
          inline = true,
          order = 5,
          args = {
            enabled = {
              name = "Enable Movable Windows",
              desc = "Drag most Blizzard windows by their title bar to reposition them.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.windows.movable.enabled end,
              set = function(_, value) db.profile.windows.movable.enabled = value end,
              disabled = function() return not db.profile.windows.enabled end,
              order = 0.01
            },
            modifierKey = {
              name = "Move Modifier Key",
              desc = "Key that must be held while left-click-dragging a window's title bar to move it (dragging " ..
                "elsewhere on the window does nothing). Choose None to allow moving with a plain left-click-drag.",
              type = "select",
              width = "full",
              values = {
                NONE = "None",
                SHIFT = "Shift",
                CTRL = "Ctrl",
                ALT = "Alt"
              },
              sorting = { "NONE", "SHIFT", "CTRL", "ALT" },
              get = function() return db.profile.windows.movable.modifierKey end,
              set = function(_, value) db.profile.windows.movable.modifierKey = value end,
              disabled = function() return not (db.profile.windows.enabled and db.profile.windows.movable.enabled) end,
              order = 1
            },
            savePositionStrategy = {
              name = "Remember Positions",
              desc =
                "Do Not Remember: positions reset when you close and reopen a window\n\n" ..
                "In Session: positions are kept until you reload your UI\n\n" ..
                "Remember Permanently: positions are kept until reset or changed again",
              type = "select",
              width = 1.5,
              values = {
                off = "Do Not Remember",
                session = "In Session, Until Reload",
                permanent = "Remember Permanently"
              },
              sorting = { "off", "session", "permanent" },
              get = function() return db.profile.windows.movable.savePositionStrategy end,
              set = function(_, value) db.profile.windows.movable.savePositionStrategy = value end,
              disabled = function() return not (db.profile.windows.enabled and db.profile.windows.movable.enabled) end,
              order = 3
            },
            resetPositions = {
              name = "Reset Remembered Positions",
              desc = "Clear all permanently remembered window positions. Reloads your UI.",
              type = "execute",
              width = 1.5,
              func = function()
                Self.Windows:ResetPositions()
                ReloadUI()
              end,
              confirm = function() return "Are you sure you want to reset all remembered window positions? This will reload the UI." end,
              disabled = function() return not (db.profile.windows.enabled and db.profile.windows.movable.enabled) end,
              order = 5
            }
          }
        },
        scaling = {
          type = "group",
          name = "Window Scaling",
          inline = true,
          order = 10,
          args = {
            enabled = {
              name = "Enable Window Scaling",
              desc = "Scroll on the titlebar to scale the window.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              get = function() return db.profile.windows.scaling.enabled end,
              set = function(_, value) db.profile.windows.scaling.enabled = value end,
              disabled = function() return not db.profile.windows.enabled end,
              order = 1
            },
            modifierKey = {
              name = "Scale Modifier Key",
              desc = "Key that must be held while scrolling the mouse wheel over a window's title bar to resize " ..
                "it. Choose None to allow resizing with a plain mouse wheel scroll.",
              type = "select",
              width = "full",
              values = {
                NONE = "None",
                SHIFT = "Shift",
                CTRL = "Ctrl",
                ALT = "Alt"
              },
              sorting = { "NONE", "SHIFT", "CTRL", "ALT" },
              get = function() return db.profile.windows.scaling.modifierKey end,
              set = function(_, value) db.profile.windows.scaling.modifierKey = value end,
              disabled = function() return not (db.profile.windows.enabled and db.profile.windows.scaling.enabled) end,
              order = 2
            },
            saveStrategy = {
              name = "Remember Scales",
              desc =
                "Do Not Remember: scales reset when you close and reopen a window\n\n" ..
                "In Session: scales are kept until you reload your UI\n\n" ..
                "Remember Permanently: scales are kept until reset or changed again",
              type = "select",
              width = 1.5,
              values = {
                off = "Do Not Remember",
                session = "In Session, Until Reload",
                permanent = "Remember Permanently"
              },
              sorting = { "off", "session", "permanent" },
              get = function() return db.profile.windows.scaling.saveStrategy end,
              set = function(_, value) db.profile.windows.scaling.saveStrategy = value end,
              disabled = function() return not db.profile.windows.enabled end,
              order = 3
            },
            resetScales = {
              name = "Reset Remembered Scales",
              desc = "Clear all permanently remembered window scales. Reloads your UI.",
              type = "execute",
              width = 1.5,
              func = function()
                Self.Windows:ResetScales()
                ReloadUI()
              end,
              confirm = function() return "Are you sure you want to reset all remembered window scales? This will reload the UI." end,
              disabled = function() return not db.profile.windows.enabled end,
              order = 4
            }
          }
        }
      }
    },
    quests = questModuleOptions(),
    vendor = {
      type = "group",
      name = "Self Vendor",
      order = 10,
      args = selfVendorModeOptions()
    },
    dialog = {
      type = "group",
      name = "Dialog",
      desc = "Quest and NPC dialog automation, plus an Extra Action Button for quest items.",
      order = 9.5,
      args = {
        overview = goldModuleOverview("Automates quest and NPC dialogs, adds number-key shortcuts to dialog options, and shows an Extra Action Button for quest items."),
        enabled = {
          name = "Enable Dialog Module",
          desc = "Enable the Dialog features below.",
          type = "toggle",
          descStyle = "inline",
          width = "full",
          get = function() return db.profile.dialog.enabled end,
          set = function(_, value) Self.Dialog:SetEnabled(value) end,
          order = 0.1
        },
        toggleAllKey1 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_ALL_AUTOMATION", "Toggle All NPC Auto-Interacts", 1, 0.2),
        toggleAllKey2 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_ALL_AUTOMATION", "Toggle All NPC Auto-Interacts", 2, 0.21),
        autoClickGroup = {
          type = "group",
          name = "NPC Dialog Auto-Click",
          inline = true,
          order = 3,
          args = {
            autoClickFirstOption = {
              name = "Auto-Click First Dialog Option",
              desc = "Automatically clicks the first option in an NPC dialog only when it is the sole option and no quests are listed.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.dialog.enabled end,
              get = function() return db.profile.dialog.autoClickFirstOption end,
              set = function(_, value) Self.Dialog:SetOption("autoClickFirstOption", value) end,
              order = 3
            },
            autoClickKey1 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_AUTO_CLICK_FIRST_OPTION", "Toggle Auto-Click First Dialog Option", 1, 3.1),
            autoClickKey2 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_AUTO_CLICK_FIRST_OPTION", "Toggle Auto-Click First Dialog Option", 2, 3.2),
            autoClickFirstOptionMythicOnly = {
              name = "Only Auto-Click First Option During Mythic Run",
              desc = "Will only auto-click the first option in an NPC dialogue while you are running a mythic and the timer is going.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              hidden = isForever,
              --- Disable the restriction control when its parent automation is off.
              ---@return boolean
              disabled = function()
                return not db.profile.dialog.enabled or not db.profile.dialog.autoClickFirstOption
              end,
              --- Read the profile's Mythic-run restriction.
              ---@return boolean
              get = function() return db.profile.dialog.autoClickFirstOptionMythicOnly end,
              --- Apply the restriction without changing the parent automation setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean
              set = function(_, value) Self.Dialog:SetOption("autoClickFirstOptionMythicOnly", value) end,
              order = 3.5
            },
            autoClickFirstOptionServicesOnly = {
              name = "Only when interacting with Service NPC",
              desc = "Automatically accept-open vendors, the bank, flight paths, and other pointless dialogs automatically.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disables the restriction when its parent automation is off.
              ---@return boolean
              disabled = function()
                return not db.profile.dialog.enabled or not db.profile.dialog.autoClickFirstOption
              end,
              --- Reads the profile's service NPC restriction.
              ---@return boolean
              get = function() return db.profile.dialog.autoClickFirstOptionServicesOnly end,
              --- Applies the restriction without changing the parent automation setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean
              set = function(_, value) Self.Dialog:SetOption("autoClickFirstOptionServicesOnly", value) end,
              order = 3.6
            }
          }
        },
        dialogKeybindingsGroup = {
          type = "group",
          name = "Dialog Keybindings",
          inline = true,
          order = 4,
          args = {
            numberKeys = {
              name = "Keybind NPC Dialog Options to Number Keys",
              desc = "Keybind NPC dialog options to the number keys and shows each shortcut before its text.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              disabled = function() return not db.profile.dialog.enabled end,
              get = function() return db.profile.dialog.numberKeys end,
              set = function(_, value) Self.Dialog:SetOption("numberKeys", value) end,
              order = 4
            },
            spacebar = {
              name = "Use Spacebar to Accept/Complete Quest",
              desc = "keybinds Spacebar to accept or complete the current quest. Disabled when choosing between quest rewards.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disables the control while its module is off.
              ---@return boolean
              disabled = function() return not db.profile.dialog.enabled end,
              --- Reads the profile's Spacebar shortcut setting.
              ---@return boolean
              get = function() return db.profile.dialog.spacebar end,
              --- Applies the Spacebar shortcut setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean
              set = function(_, value) Self.Dialog:SetOption("spacebar", value) end,
              order = 4.5
            }
          }
        },
        extraActionGroup = {
          type = "group",
          name = "Extra Action Button",
          inline = true,
          order = 5,
          args = {
            questItemButton = {
              name = "Use 'Extra Action Button' for Quest Items",
              desc = "Shows the 'Extra Action Button' when there is a quest item to use.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Hide the quest item control on unsupported clients.
              ---@return boolean
              hidden = function() return not Self.Dialog:IsQuestItemButtonSupported() end,
              --- Disable the control while the Dialog module is off.
              ---@return boolean
              disabled = function() return not db.profile.dialog.enabled end,
              --- Read the quest item button setting.
              ---@return boolean
              get = function() return db.profile.dialog.questItemButton end,
              --- Apply the quest item button setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean
              set = function(_, value) Self.Dialog:SetOption("questItemButton", value) end,
              order = 1
            },
            extraActionKey1 = bindingKeyOption("EXTRAACTIONBUTTON1", "Extra Action", 1, 1.1, dialogBindingUnavailable, "Also changes the real Extra Action Button on Retail."),
            extraActionKey2 = bindingKeyOption("EXTRAACTIONBUTTON1", "Extra Action", 2, 1.2, dialogBindingUnavailable, "Also changes the real Extra Action Button on Retail.")
          }
        },
        autoAcceptGroup = {
          type = "group",
          name = "Auto-Accept Quests",
          inline = true,
          order = 6,
          args = {
            autoAccept = {
              name = "Auto-Accept Quests",
              desc = "Automatically accepts quests on interact.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disable the control while the Dialog module is off.
              ---@return boolean
              disabled = function() return not db.profile.dialog.enabled end,
              --- Read the auto-accept setting.
              ---@return boolean
              get = function() return db.profile.dialog.autoAccept end,
              --- Apply the auto-accept setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean
              set = function(_, value) Self.Dialog:SetOption("autoAccept", value) end,
              order = 1
            },
            autoAcceptKey1 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_AUTO_ACCEPT", "Toggle Auto-Accept Quests", 1, 1.1),
            autoAcceptKey2 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_AUTO_ACCEPT", "Toggle Auto-Accept Quests", 2, 1.2)
          }
        },
        autoCompleteGroup = {
          type = "group",
          name = "Auto-Complete Quests",
          inline = true,
          order = 7,
          args = {
            autoComplete = {
              name = "Auto-Complete Quests",
              desc = "Automatically completes quests that have no choices in reward.",
              type = "toggle",
              descStyle = "inline",
              width = "full",
              --- Disable the control while the Dialog module is off.
              ---@return boolean
              disabled = function() return not db.profile.dialog.enabled end,
              --- Read the auto-complete setting.
              ---@return boolean
              get = function() return db.profile.dialog.autoComplete end,
              --- Apply the auto-complete setting.
              ---@param _ table AceConfig option info.
              ---@param value boolean
              set = function(_, value) Self.Dialog:SetOption("autoComplete", value) end,
              order = 1
            },
            autoCompleteKey1 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_AUTO_COMPLETE", "Toggle Auto-Complete Quests", 1, 1.1),
            autoCompleteKey2 = bindingKeyOption("SLACKHACKS_TOGGLE_QUEST_AUTO_COMPLETE", "Toggle Auto-Complete Quests", 2, 1.2)
          }
        }
      }
    },
    bind = {
      type = "execute",
      name = "Set Bindings",
      desc = "Set binding presets for current character's class and spec.",
      func = function() setBindings() end,
    }
  },
  -- mount = {
  --   type = "group",
  --   name = "Mount",
  --   desc = "Mount binding configuration",
  --   func = function()
  --     -- mount()
  --     prn("mounting...")
  --   end,
  --   args = {
  --   }
  -- }
}

--- Merge static overrides into the current saved global and profile configuration.
---@param config table Config table with optional `global` and `profile` subtables.
function Self:ApplyConfig(config)
  assert(type(config) == "table", "config must be a table")
  assert(self.db and self.db.global and self.db.profile, "SlackHacks config is not initialized")
  for _, scope in ipairs({ "global", "profile" }) do
    local overrides = config[scope]
    if overrides ~= nil then
      assert(type(overrides) == "table", "config." .. scope .. " must be a table")
      recursiveMerge(self.db[scope], overrides)
    end
  end

  local registry = LibStub("AceConfigRegistry-3.0", true)
  if registry then registry:NotifyChange("SlackHacks") end
end

-- Registers the AceConfig options table above and the Blizzard options panel entry.
-- Called from OnInitialize, after all addon files/modules have loaded.
function registerOptions()
  registerEssentialSearchControl()
  Self.Mounts:RegisterSearchControl()
  Self.Mounts:RegisterSituationControls()
  options.args.mounts = Self.Mounts:GetOptions(bindingKeyOption)
  options.args.utilities.args.autoOpenLootContainers.args = Self.Utilities:GetLootContainerOptions()
  options.args.profiles = LibStub("AceDBOptions-3.0"):GetOptionsTable(Self.db)
  options.args.profiles.order = 1
  hookResetProfileOption()
  applyWIPOptionsDecoration()
  applyEllesmereUIConfirmations()
  hideNonRetailOptions()
  migrateConfig()
  if checkAddonVersionUpdate then
    checkAddonVersionUpdate()
  end
  config:RegisterOptionsTable("SlackHacks", getOptions)
  Self.configDialog, Self.configCategoryID = LibStub("AceConfigDialog-3.0"):AddToBlizOptions("SlackHacks", icon(16) .. " SlackHacks")
  updateMinimapIcon()
end
