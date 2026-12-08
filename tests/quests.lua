-- Run from the addon root with Lua 5.1.
local resume = coroutine.resume
--- Reproduce the client's blocked coroutine boundary throughout map and nameplate tests.
function coroutine.resume() error("ADDON_ACTION_BLOCKED: protected function 'resume()'") end

local forever, alt, now, scriptMS = true, false, 0, 0
local shift = false
local timers, callbacks, notices = {}, {}, {}
local combat, combatFrames = false, {}
--- Report native combat lockdown independently of instance state.
---@return boolean locked
function InCombatLockdown() return combat end
--- Dispatch combat transitions to Scheduler's temporary event subscribers.
---@param active boolean Whether combat is active.
local function setCombat(active)
  combat = active
  local event = active and "PLAYER_REGEN_DISABLED" or "PLAYER_REGEN_ENABLED"
  for frame in pairs(combatFrames) do
    if frame.events[event] then frame.scripts.OnEvent(frame, event) end
  end
end
local reads, spawnReads, acquisitions, releases, completionReads = 0, 0, 0, 0, 0
local ringAcquisitions = 0
local questReadCost, activeQueryCost = 0.25, 0
local loadedAddons = { QuestieDB = true }
C_AddOns = {
  --- Report actual addon loading independently of QuestieDB's public library.
  ---@param name string Addon name.
  ---@return boolean loaded
  IsAddOnLoaded = function(name) return loadedAddons[name] == true end,
}
local module = { events = {}, enabled = false }
local profile = {
  enabled = false, showAvailable = false, showHidden = false, altClickHide = true,
  showNameplateObjectives = false,
  showUnexplored = true, showNormal = true, showClass = true, showDungeon = true,
  showPvP = true, showProfession = true, showItemStart = true, showSeasonal = true,
  showRepeatable = true, showBooks = true, enablePinTracking = false,
}
SlackHacks = setmetatable({ db = { profile = { quests = profile, dialog = { enabled = false } },
  char = { quests = { hidden = {} } } } }, { __index = _G })
SlackHacks.Self = SlackHacks

--- Provide the independent module.
---@param name string Module name.
---@return table module
function SlackHacks:NewModule(name) assert(name == "Quests"); return module end
--- Report the test client.
---@return boolean forever
function SlackHacks.isForever() return forever end
--- Capture user-visible failures.
---@param message string Failure message.
function SlackHacks.prn(message) notices[#notices + 1] = message end
--- Capture persistent profile callbacks.
---@param owner table Module.
---@param event string Callback name.
---@param method string Method name.
function SlackHacks.db.RegisterCallback(owner, event, method)
  callbacks[event] = function() owner[method](owner) end
end
--- Set AceAddon's initial enabled state.
---@param enabled boolean State.
function module:SetEnabledState(enabled) self.enabled = enabled end
--- Report module state.
---@return boolean enabled
function module:IsEnabled() return self.enabled end
--- Enable only on a state transition.
function module:Enable()
  if not self.enabled then self.enabled = true; self:OnEnable() end
end
--- Disable only on a state transition.
function module:Disable()
  if self.enabled then self.enabled = false; self:OnDisable() end
end
--- Capture subscriptions, rejecting the retired spell event as Forever does.
---@param event string Event name.
---@param method string Method name.
function module:RegisterEvent(event, method)
  assert(event ~= "LEARNED_SPELL_IN_TAB", 'Attempt to register unknown event "' .. event .. '"')
  self.events[event] = method
end
--- Remove an event subscription.
---@param event string Event name.
function module:UnregisterEvent(event) self.events[event] = nil end
--- Release all event subscriptions.
function module:UnregisterAllEvents() self.events = {} end
--- Supply native time.
---@return number time
function GetTime() return now end
--- Supply measured script cost.
---@return number milliseconds
function debugprofilestop() return scriptMS end
--- Clear a table in place.
---@param value table Target.
function wipe(value) for key in pairs(value) do value[key] = nil end end
--- Supply AceConfig's notification API.
---@return table registry
function LibStub() return { NotifyChange = function() end } end
C_Timer = {
  --- Record a cancellable Scheduler timer.
  ---@param delay number Delay.
  ---@param callback function Work.
  ---@return table timer
  NewTimer = function(delay, callback)
    local timer = { due = now + delay, callback = callback }
    --- Cancel this timer.
    function timer:Cancel() self.cancelled = true end
    timers[#timers + 1] = timer
    return timer
  end,
}
--- Run one active timer and enforce the slice budget with one-operation allowance.
---@param deadline number|nil Do not run callbacks beyond this time.
---@return boolean ran
local function tick(deadline)
  while #timers > 0 do
    local nextIndex = 1
    for index = 2, #timers do
      if timers[index].due < timers[nextIndex].due then nextIndex = index end
    end
    local timer = timers[nextIndex]
    if not timer.cancelled and deadline and math.max(now + 1 / 60, timer.due) > deadline then return false end
    table.remove(timers, nextIndex)
    if not timer.cancelled then
      -- A zero-delay continuation runs on a later frame, not at frozen mock time.
      now = math.max(now + 1 / 60, timer.due)
      local before = scriptMS
      timer.callback()
      assert(scriptMS - before <= 2.5, "A quest slice exceeded its 2ms budget plus one operation")
      return true
    end
  end
  return false
end
--- Finish all bounded work and fail if it becomes permanent polling.
---@return number frames Number of work frames.
local function drain()
  for frames = 0, 9999 do if not tick() then return frames end end
  error("Quest work did not become idle")
end
Enum = { UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4 } }
Enum.SuperTrackingType = { Quest = 0, UserWaypoint = 1, Corpse = 2, MapPin = 3, Vignette = 4, Content = 5 }
local mapTypes = { [10] = 3, [20] = 3, [30] = 2, [40] = 1, [50] = 4 }
local waypoint, trackedQuest, trackedWaypoint, otherTracking
local waypointRoundoff = 0
C_Map = {
  --- Return native map metadata.
  ---@param id number Map ID.
  ---@return table info
  GetMapInfo = function(id) return { mapType = mapTypes[id] } end,
  --- Allow waypoints on zone maps.
  ---@return boolean allowed
  CanSetUserWaypointOnMap = function() return true end,
  --- Return the current user waypoint.
  ---@return table|nil point
  GetUserWaypoint = function()
    if not waypoint then return end
    local x, y = waypoint.position:GetXY()
    x, y = x + waypointRoundoff, y + waypointRoundoff
    return { uiMapID = waypoint.uiMapID, position = {
      --- Native API vectors expose coordinates, not Lua Vector2DMixin methods.
      ---@return number, number x, y
      GetXY = function() return x, y end,
    } }
  end,
  --- Replace the user waypoint.
  ---@param value table Point.
  SetUserWaypoint = function(value) waypoint = value end,
  --- Clear the user waypoint.
  ClearUserWaypoint = function() waypoint = nil end,
}
--- Construct a native vector.
---@param x number X coordinate.
---@param y number Y coordinate.
---@return table vector
function CreateVector2D(x, y)
  local vector = { x = x, y = y }
  --- Expose the coordinate getter shared by native and Lua-created vectors.
  ---@return number, number x, y
  function vector:GetXY() return self.x, self.y end
  --- Compare native positions.
  ---@param other table Vector.
  ---@return boolean equal
  function vector:IsEqualTo(other) return self.x == other.x and self.y == other.y end
  return vector
end
UiMapPoint = {
  --- Construct a native waypoint.
  ---@param id number Map.
  ---@param x number X.
  ---@param y number Y.
  ---@return table point
  CreateFromCoordinates = function(id, x, y) return { uiMapID = id, position = CreateVector2D(x, y) } end,
}
C_SuperTrack = {
  --- Report the current native tracking discriminator.
  ---@return number|nil kind
  GetHighestPrioritySuperTrackingType = function()
    if trackedWaypoint then return Enum.SuperTrackingType.UserWaypoint end
    if otherTracking then return otherTracking.kind end
    if trackedQuest and trackedQuest > 0 then return Enum.SuperTrackingType.Quest end
  end,
  --- Return the previous tracked quest.
  ---@return number id
  GetSuperTrackedQuestID = function() return trackedQuest or 0 end,
  --- Report user-waypoint tracking.
  ---@return boolean tracked
  IsSuperTrackingUserWaypoint = function() return trackedWaypoint == true end,
  --- Track the user waypoint.
  ---@param value boolean Enabled.
  SetSuperTrackedUserWaypoint = function(value)
    trackedWaypoint = value
    if value then trackedQuest, otherTracking = 0, nil end
  end,
  --- Restore quest tracking.
  ---@param value number Quest ID.
  SetSuperTrackedQuestID = function(value) trackedQuest = value; trackedWaypoint = false; otherTracking = nil end,
  --- Return native map-pin tracking data.
  ---@return number, number type, ID
  GetSuperTrackedMapPin = function() return otherTracking.type, otherTracking.id end,
  --- Return native content tracking data.
  ---@return number, number type, ID
  GetSuperTrackedContent = function() return otherTracking.type, otherTracking.id end,
  --- Return native vignette tracking data.
  ---@return string ID
  GetSuperTrackedVignette = function() return otherTracking.id end,
  --- Restore native map-pin tracking.
  ---@param kind number Map-pin type.
  ---@param id number Map-pin ID.
  SetSuperTrackedMapPin = function(kind, id)
    otherTracking = { kind = Enum.SuperTrackingType.MapPin, type = kind, id = id }
  end,
  --- Restore native content tracking.
  ---@param kind number Content type.
  ---@param id number Content ID.
  SetSuperTrackedContent = function(kind, id)
    otherTracking = { kind = Enum.SuperTrackingType.Content, type = kind, id = id }
  end,
  --- Restore native vignette tracking.
  ---@param id string Vignette GUID.
  SetSuperTrackedVignette = function(id) otherTracking = { kind = Enum.SuperTrackingType.Vignette, id = id } end,
}
local completedAPI, activeAPI, explored = {}, {}, true
local activeLog, nativeObjectives, itemDrops, plates, plateUnits, markerFrames = {}, {}, {}, {}, {}, {}
local insideInstance, dropReads = false, 0
local secretValue = {}
--- Model secret-value detection without allowing callers to inspect the protected payload.
---@param value any Native value.
---@return boolean restricted
function issecretvalue(value) return value == secretValue end
--- Supply Questie's Forever instance restriction.
---@return boolean inside
function IsInInstance() return insideInstance end
--- Supply a visible unit's identity and simulate inexpensive native lookup cost.
---@param unit string Unit token.
---@return string|nil guid
function UnitGUID(unit)
  scriptMS = scriptMS + 0.02
  return plateUnits[unit] and plateUnits[unit].guid
end
--- Supply attackability separately from enemy status, including dead enemies.
---@param _ string Player token.
---@param unit string Unit token.
---@return boolean attackable
function UnitCanAttack(_, unit) return plateUnits[unit] and plateUnits[unit].attackable end
--- Supply enemy status.
---@param _ string Player token.
---@param unit string Unit token.
---@return boolean enemy
function UnitIsEnemy(_, unit) return plateUnits[unit] and plateUnits[unit].enemy end
--- Read native rarity independently of the creature's quest objectives.
---@param unit string Unit token.
---@return string|table classification Native classification or restricted test value.
function UnitClassification(unit) return plateUnits[unit] and plateUnits[unit].classification or "normal" end
C_NamePlate = {
  --- Return current native plates.
  ---@return table visible
  GetNamePlates = function()
    local visible = {}
    for _, plate in pairs(plates) do visible[#visible + 1] = plate end
    return visible
  end,
  --- Resolve a unit without querying any quest database.
  ---@param unit string Unit token.
  ---@return table|nil plate
  GetNamePlateForUnit = function(unit)
    scriptMS = scriptMS + 0.02
    return plates[unit]
  end,
}
local questTitles, questLevels, npcNameReads = {}, {}, 0
local xpRewards, moneyRewards = {}, {}
local baseXP = { [90003] = { 10, 200 } }
--- Supply native XP rewards when available.
---@param id number Quest ID.
---@return number xp
function GetQuestLogRewardXP(id) return xpRewards[id] or 0 end
--- Supply native money rewards when available.
---@param id number Quest ID.
---@return number copper
function GetQuestLogRewardMoney(id) return moneyRewards[id] or 0 end
--- Supply the native coin formatter.
---@param copper number Money.
---@param breakUp boolean Native denomination layout option.
---@return string text
function GetMoneyString(copper, breakUp)
  assert(breakUp == true)
  return "coins:" .. copper
end
C_Spell = {
  --- Supply native specialization/spell names.
  ---@param id number Spell ID.
  ---@return table info
  GetSpellInfo = function(id) return { name = "Spell " .. id } end,
}
--- Supply native quest difficulty colors.
---@param level number Suggested quest level.
---@return table color
function GetQuestDifficultyColor(level)
  if level == 12 then return { r = 1, g = 0.5, b = 0 } end
  return { r = 0.5, g = 0.5, b = 0.5 }
end
C_QuestLog = {
  --- Return native quest-log size, including headers.
  ---@return number count
  GetNumQuestLogEntries = function() return #activeLog end,
  --- Return one current quest-log row.
  ---@param index number Log index.
  ---@return table|nil info
  GetInfo = function(index) scriptMS = scriptMS + 0.1; return activeLog[index] end,
  --- Return current native objective progress.
  ---@param id number Quest ID.
  ---@return table|nil objectives
  GetQuestObjectives = function(id) scriptMS = scriptMS + 0.25; return nativeObjectives[id] end,
  --- Supply localized titles when native quest data is available.
  ---@param id number Quest ID.
  ---@return string|nil title
  GetTitleForQuestID = function(id) return questTitles[id] end,
  --- Supply suggested levels rather than minimum acceptance levels.
  ---@param id number Quest ID.
  ---@return number|nil level
  GetQuestDifficultyLevel = function(id) return questLevels[id] end,
  --- Return the completed-ID array once per open/login.
  ---@return table ids
  GetAllCompletedQuestIDs = function()
    completionReads = completionReads + 1
    local ids = {}
    for id in pairs(completedAPI) do ids[#ids + 1] = id end
    return ids
  end,
  --- Report native completion.
  ---@param id number Quest ID.
  ---@return boolean complete
  IsQuestFlaggedCompleted = function(id) return completedAPI[id] == true end,
  --- Report native log membership.
  ---@param id number Quest ID.
  ---@return boolean active
  IsOnQuest = function(id)
    scriptMS = scriptMS + activeQueryCost
    return activeAPI[id] == true
  end,
  --- Return no optional quest tag.
  GetQuestTagInfo = function() end,
}
C_MapExplorationInfo = {
  --- Return explored-area membership.
  ---@return table areas
  GetExploredAreaIDsAtPosition = function() return explored and { 1 } or {} end,
}
C_DateAndTime = {
  --- Supply server calendar time.
  ---@return table time
  GetCurrentCalendarTime = function() return { year = 2026, month = 12, monthDay = 5, hour = 12, minute = 0 } end,
}
local calendarEvents = {}
local gossipQuests = {}
C_GossipInfo = {
  --- Supply quests currently offered through gossip.
  ---@return table quests
  GetAvailableQuests = function() return gossipQuests end,
}
C_Calendar = {
  --- Supply the calendar's viewed month without modifying it.
  ---@return table month
  GetMonthInfo = function() return { year = 2026, month = 9 } end,
  --- Supply today's native holiday entries using an offset from the viewed month.
  ---@param offset number Month offset.
  ---@return number count
  GetNumDayEvents = function(offset) assert(offset == 3); return #calendarEvents end,
  --- Return a native holiday calendar entry.
  ---@param _ number Month offset.
  ---@param _day number Day.
  ---@param index number Event index.
  ---@return table event
  GetDayEvent = function(_, _day, index) return { calendarType = "HOLIDAY" } end,
  --- Return locale-independent holiday texture and server-time boundaries.
  ---@param _ number Month offset.
  ---@param _day number Day.
  ---@param index number Event index.
  ---@return table holiday
  GetHolidayInfo = function(_, _day, index) return calendarEvents[index] end,
  --- Supply the native calendar query, not a visible CalendarFrame.
  OpenCalendar = function() end,
}
local skillData, knownSpells, reputation = {}, {}, {}
C_SkillInfo = {
  --- Query a skill without expanding headers.
  ---@param id number Skill ID.
  ---@return table|nil skill
  GetSkillLineInfoByID = function(id) return skillData[id] end,
}
C_Reputation = {
  --- Query a faction without expanding headers.
  ---@param id number Faction ID.
  ---@return table|nil faction
  GetFactionDataByID = function(id) return reputation[id] end,
}
C_SpellBook = {
  --- Report learned spell requirements.
  ---@param id number Spell.
  ---@return boolean known
  IsSpellKnown = function(id) return knownSpells[id] == true end,
}
--- Supply a Forever race with a mask beyond 32 bits.
---@return string, string, number race
function UnitRace() return "Test", "Test", 95 end
--- Supply Warrior class identity.
---@return string, string, number class
function UnitClass() return "Warrior", "WARRIOR", 1 end
--- Supply character level.
---@return number level
function UnitLevel() return 20 end
--- Supply the player's faction for starter filtering.
---@return string faction
function UnitFactionGroup() return "Alliance" end
--- Supply Alt gesture state.
---@return boolean alt
function IsAltKeyDown() return alt end
--- Supply the tooltip expansion gesture.
---@return boolean pressed
function IsShiftKeyDown() return shift end

local quests = {
  [1] = { name = "Alpha", startedBy = { { 1 } } },
  [2] = { name = "Beta", startedBy = { { 1 } } },
  [3] = { name = "Drop quest", startedBy = { nil, nil, { 1 } } },
  [4] = { name = "Unfinished chain", startedBy = { { 1 } }, preQuestSingle = { 999 } },
  [5] = { name = "Other zone", startedBy = { { 2 } } },
  [6] = { name = "Wrong race", startedBy = { { 1 } }, requiredRaces = 1 },
  [7] = { name = "Holiday start", startedBy = { { 1 } }, zoneOrSort = -404 },
  [8] = { name = "Other faction's starter", startedBy = { { 4 } } },
  [9] = { name = "Dungeon start", startedBy = { { 5 } } },
  [90010] = { name = "Many spawn positions", startedBy = { { 6 } } },
  [78124] = { name = "A library book", startedBy = { nil, { 1 } } },
  [8492] = { name = "AQ donation", startedBy = { { 1 } } },
  [8496] = { name = "Not an AQ donation", startedBy = { { 1 } } },
  [9260] = { name = "Investigate the Scourge of Stormwind", startedBy = { { 1 } }, zoneOrSort = 100 },
  [9265] = { name = "Investigate the Scourge of the Undercity", startedBy = { { 1 } }, zoneOrSort = 100 },
  [9085] = { name = "Shadows of Doom", startedBy = { nil, nil, { 1 } } },
  [9121] = { name = "Ordinary Naxxramas quest", startedBy = { { 1 } } },
  [9266] = { name = "Non-event adjacent quest", startedBy = { { 1 } } },
}
for id = 100, 1099 do quests[id] = { name = "Dense quest " .. id, startedBy = { { 3 } } } end
quests[14] = { name = "Unnamed seasonal event", startedBy = { { 1 } }, zoneOrSort = -22 }
quests[172] = { name = "Children's Week", startedBy = { { 1 } }, zoneOrSort = 100 }
quests[1468] = { name = "Children's Week (Horde)", startedBy = { { 1 } }, zoneOrSort = 100 }
quests[910] = { name = "Down at the Docks", startedBy = { { 1 } }, zoneOrSort = 100 }
local ids = {}
for id in pairs(quests) do ids[#ids + 1] = id end
table.sort(ids)
local arrayFields = {
  preQuestSingle = true, preQuestGroup = true, exclusiveTo = true, breadcrumbs = true,
  requiredSkill = true, requiredMinRep = true, requiredMaxRep = true, requiredRanks = true,
  objectivesText = true, reputationReward = true,
  objectives = true, triggerEnd = true,
}
local npcSpawns = {
  [1] = { [100] = { { 25, 50 }, { 25, 50 }, { -1, -1 }, { 101, 20 }, { 90, 90, 169 } } },
  [2] = { [200] = { { 10, 20 } } },
  [3] = { [200] = { { 11, 21 } } },
  [5] = { [501] = { { -1, -1 } } },
  [6] = { [100] = {} },
}
for index = 1, 128 do
  npcSpawns[6][100][index] = { 10 + index / 100, 10 + index / 200 }
end
npcSpawns[6][100][129] = npcSpawns[6][100][1]
npcSpawns[6][100][130] = { 200, 50 }
npcSpawns[6][100][131] = { 10, 20, 2 }
local lib = {
  flavor = { name = "Forever" },
  --- Accept the supported public contract.
  ---@return boolean ok
  RequireContract = function() return true end,
  Enum = {
    raceMaskById = { [95] = 4294967296 },
    sortKeys = { AHN_QIRAJ_WAR = -365, BATTLEGROUNDS = -25, SEASONAL = -22, WINTER_VEIL = -404,
      CHILDRENS_WEEK = -378 },
    questFlags = { RAID = 64, DAILY = 4096, WEEKLY = 32768, MONTHLY = 65536 },
    specialFlags = { REPEATABLE = 1 },
    phases = { UNKNOWN = 169 },
    professionKeys = { BLACKSMITHING = 164 },
    specializationKeys = { BLACKSMITHING_ARMOR = 9788 },
  },
  Quest = {
    --- Enumerate quests for indexing, never for a zone refresh.
    ---@return table ids
    GetAllIds = function() return ids end,
    --- Return the API's normalized packed shape and simulate query cost.
    ---@param id number Quest ID.
    ---@param fields table Field names.
    ---@return table values
    GetAll = function(id, fields)
      assert(not coroutine.running(), "Quest database reads must run on the normal scheduler stack")
      reads = reads + 1
      scriptMS = scriptMS + questReadCost
      if not quests[id] then return end
      local values = { n = #fields }
      for index, field in ipairs(fields) do
        local value = quests[id][field]
        if value == nil and not arrayFields[field] then
          value = field == "questLevel" and 10 or 0
        end
        values[index] = value
      end
      return values
    end,
  },
  Npc = {
    --- Supply a localized starter name and count database reads.
    ---@param id number NPC ID.
    ---@return string|nil name
    name = function(id)
      npcNameReads = npcNameReads + 1
      if id == 1 then return "Quest giver" end
    end,
    --- Supply neutral starters.
    ---@param id number Starter ID.
    ---@return string|nil faction
    friendlyToFaction = function(id) if id == 4 then return "H" end end,
    --- Read shared starters only once.
    ---@param id number NPC ID.
    ---@return table spawns
    spawns = function(id) spawnReads = spawnReads + 1; return npcSpawns[id] end,
  },
  Object = {
    --- Supply a localized object starter.
    ---@return string name
    name = function() return "Library book" end,
    --- Return collectible-book coordinates.
    ---@return table spawns
    spawns = function() return { [100] = { { 75, 50 } } } end,
  },
  Item = {
    --- Supply the quest-start item's name.
    ---@return string name
    name = function() return "Quest-start item" end,
    --- Return NPC sources for quest-start or objective items.
    ---@param id number Item ID.
    ---@return table ids
    npcDrops = function(id)
      dropReads = dropReads + 1
      return itemDrops[id] or { 1 }
    end,
    --- Return no object drops.
    objectDrops = function() end,
  },
  Support = {
    --- Return public zone mappings or base XP support.
    ---@param name string Support module name.
    ---@return table support
    Get = function(name)
      if name == "QuestXP" then return { db = baseXP } end
      return { private = { areaIdToUiMapId = "return {[100]=10,[200]=20}",
        areaIdToUiMapIdOverride = "return {}", subZoneToParentZone = "return {}",
        subZoneToParentZoneOverride = "return {}",
        dungeons = { [500] = { "Test dungeon", { 501 }, 100, { { 100, 5, 90 } } } } } }
    end,
  },
}
LibQuestieDB = lib

--- Merge native mixins without changing their source tables.
---@param ... table Mixins.
---@return table mixed
function CreateFromMixins(...)
  local result = {}
  for _, mixin in ipairs({ ... }) do for key, value in pairs(mixin) do result[key] = value end end
  return result
end
MapCanvasDataProviderMixin = {
  --- Return provider's native owner.
  ---@return table map
  GetMap = function(self) return self.owningMap end,
}
MapCanvasPinMixin = {
  --- Capture native pin event handlers.
  ---@param self table Pin.
  ---@param event string Script name.
  ---@param callback function Handler.
  SetScript = function(self, event, callback)
    self.scripts = self.scripts or {}
    self.scripts[event] = callback
  end,
  --- Observe modifiers only during a hover.
  ---@param self table Pin.
  ---@param event string Native event name.
  RegisterEvent = function(self, event)
    assert(event == "MODIFIER_STATE_CHANGED")
    self.modifierEvent = true
  end,
  --- Release the hover subscription.
  ---@param self table Pin.
  ---@param event string Native event name.
  UnregisterEvent = function(self, event)
    assert(event == "MODIFIER_STATE_CHANGED")
    self.modifierEvent = nil
  end,
  --- Supply native scaling setup.
  SetScalingLimits = function() end,
  --- Supply native frame levels.
  UseFrameLevelType = function() end,
  --- Supply native pooled tag cleanup.
  OnReleased = function() end,
  --- Set native pin position.
  ---@param x number X.
  ---@param y number Y.
  SetPosition = function(self, x, y) self.x, self.y = x, y end,
  --- Return owning map.
  ---@return table map
  GetMap = function(self) return self.map end,
}
GameTooltip = {
  --- Check tooltip ownership.
  ---@param self table Tooltip.
  ---@param owner table Pin.
  ---@return boolean owned
  IsOwned = function(self, owner) return self.owner == owner end,
  --- Begin a fresh tooltip for this pin.
  ---@param self table Tooltip.
  ---@param owner table Pin.
  ---@param anchor string Anchor type.
  SetOwner = function(self, owner, anchor)
    self.owner, self.anchor, self.lines = owner, anchor, {}
  end,
  --- Capture the title and its difficulty color.
  ---@param self table Tooltip.
  ---@param text string Title.
  ---@param r number Red.
  ---@param g number Green.
  ---@param b number Blue.
  SetText = function(self, text, r, g, b)
    self.lines = { { text = text, r = r, g = g, b = b, title = true } }
  end,
  --- Capture native left/right alignment and independent column colors.
  ---@param self table Tooltip.
  ---@param text string Left text.
  ---@param right string Right text.
  ---@param r number Left red.
  ---@param g number Left green.
  ---@param b number Left blue.
  ---@param rightR number Right red.
  ---@param rightG number Right green.
  ---@param rightB number Right blue.
  AddDoubleLine = function(self, text, right, r, g, b, rightR, rightG, rightB)
    self.lines[#self.lines + 1] = { text = text, right = right, r = r, g = g, b = b,
      rightR = rightR, rightG = rightG, rightB = rightB, title = #self.lines == 0 }
  end,
  --- Capture a body row and its color.
  ---@param self table Tooltip.
  ---@param text string Row text.
  ---@param r number Red.
  ---@param g number Green.
  ---@param b number Blue.
  ---@param wrap boolean|nil Whether native text wrapping is enabled.
  AddLine = function(self, text, r, g, b, wrap)
    self.lines[#self.lines + 1] = { text = text, r = r, g = g, b = b, wrap = wrap }
  end,
  --- Display the completed tooltip.
  ---@param self table Tooltip.
  Show = function(self) self.shown = true end,
  --- Release tooltip ownership.
  ---@param self table Tooltip.
  Hide = function(self) self.owner, self.shown = nil, false end,
}
local map = { shown = false, id = 10, pins = {} }
local footer, loading = {}, nil
map.SidePanelToggle = {}
WorldMapFrame = map
--- Model the map parent's base rendering level.
---@return number level
function footer:GetFrameLevel() return 10 end
--- Supply the native footer parent for the loading overlay.
---@return table footer
function map.SidePanelToggle:GetParent() return footer end
--- Model the native overlay frame above its map parent.
---@return number level
function map.SidePanelToggle:GetFrameLevel() return footer:GetFrameLevel() + 1 end
--- Model the native spinner's visibility and label without animation timers.
---@param kind string Frame type.
---@param name string|nil Frame name.
---@param parent table Parent frame.
---@param template string Native template.
---@return table frame
function CreateFrame(kind, name, parent, template)
  if not template then
    assert(kind == "Frame" and not name and not parent)
    scriptMS = scriptMS + 0.15
    local frame = { points = {}, scripts = {}, events = {} }
    --- Record Scheduler's combat subscriptions.
    ---@param event string Native event.
    function frame:RegisterEvent(event)
      assert(event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED")
      self.events[event], combatFrames[self] = true, true
    end
    --- Release combat subscriptions when the last waiting job finishes or is cancelled.
    function frame:UnregisterAllEvents() self.events = {}; combatFrames[self] = nil end
    --- Record native widget callbacks without adding timers or game events.
    ---@param event string Widget callback.
    ---@param callback function Handler.
    function frame:SetScript(event, callback) self.scripts[event] = callback end
    --- Detach/reparent only the owned marker.
    ---@param value table|nil Parent.
    function frame:SetParent(value) self.parent = value end
    --- Set the marker's rendering level.
    ---@param value number Level.
    function frame:SetFrameLevel(value) self.level = value end
    --- Record native health-bar anchoring.
    ---@param point string Point.
    ---@param relative table Anchor frame.
    ---@param relativePoint string Relative point.
    ---@param x number Horizontal offset.
    ---@param y number Vertical offset.
    function frame:SetPoint(point, relative, relativePoint, x, y)
      self.point, self.relative, self.relativePoint, self.x, self.y = point, relative, relativePoint, x, y
      self.points[point] = { relative = relative, relativePoint = relativePoint, x = x, y = y }
      if self.points.TOPRIGHT and self.points.BOTTOMRIGHT then
        self:SetSize(self.width, relative.height)
      end
    end
    --- Bind the marker to the native raid-marker rectangle without offsets.
    ---@param relative table Native raid-marker frame.
    function frame:SetAllPoints(relative)
      self.relative, self.allPoints = relative, relative
      self:SetSize(relative.width, relative.height)
    end
    --- Clear the old plate anchor.
    function frame:ClearAllPoints() self.relative, self.allPoints = nil, nil; self.points = {} end
    --- Record marker dimensions.
    ---@param width number Width.
    ---@param height number Height.
    function frame:SetSize(width, height)
      local changed = self.width ~= width or self.height ~= height
      self.width, self.height = width, height
      if self.Icon and self.Icon.allPoints == self then self.Icon:SetSize(width, height) end
      if changed and self.scripts.OnSizeChanged then self.scripts.OnSizeChanged(self, width, height) end
    end
    --- Apply the callback's width adjustment with native size-change semantics.
    ---@param width number New width.
    function frame:SetWidth(width) self:SetSize(width, self.height) end
    --- Return the native marker dimensions when its objective type changes.
    ---@return number, number width, height
    function frame:GetSize() return self.width, self.height end
    --- Show the marker.
    function frame:Show() self.shown = true end
    --- Hide the marker.
    function frame:Hide() self.shown = false end
    --- Create the owned native icon texture.
    ---@return table texture
    function frame:CreateTexture()
      local texture = {}
      --- Record the artwork's independent native raid-marker anchor.
      ---@param point string Texture anchor.
      ---@param owner table Native raid-marker frame.
      ---@param relativePoint string Relative anchor.
      ---@param x number Horizontal offset.
      ---@param y number Vertical offset.
      function texture:SetPoint(point, owner, relativePoint, x, y)
        self.point, self.owner, self.relativePoint, self.x, self.y = point, owner, relativePoint, x, y
      end
      --- Fill the owned marker using native texture anchors.
      ---@param owner table Owned marker.
      function texture:SetAllPoints(owner)
        self.owner, self.allPoints = owner, owner
        self:SetSize(owner.width, owner.height)
      end
      --- Release native nameplate references on recycling.
      function texture:ClearAllPoints() self.point, self.owner, self.allPoints = nil, nil, nil end
      --- Record the rendered artwork dimensions independently of the marker frame.
      ---@param width number Width.
      ---@param height number Height.
      function texture:SetSize(width, height) self.width, self.height = width, height end
      --- Record the native icon.
      ---@param value string Texture.
      function texture:SetTexture(value) self.texture = value end
      --- Reset full-texture coordinates.
      function texture:SetTexCoord() end
      return texture
    end
    markerFrames[#markerFrames + 1] = frame
    return frame
  end
  assert(kind == "Frame" and name == nil and parent == footer and template == "LoadingSpinnerTemplate")
  local frame = { shown = false, level = parent:GetFrameLevel() + 1 }
  --- Capture the label's rendering level.
  ---@param level number Frame level.
  function frame:SetFrameLevel(level) self.level = level end
  --- Capture native frame/font-string anchors.
  ---@param point string Anchor.
  ---@param relative table Relative frame.
  ---@param relativePoint string Relative anchor.
  ---@param x number Horizontal offset.
  ---@param y number Vertical offset.
  function frame:SetPoint(point, relative, relativePoint, x, y)
    self.point, self.relative, self.relativePoint, self.x, self.y = point, relative, relativePoint, x, y
  end
  --- Accept the compact footer size.
  ---@param width number Width.
  ---@param height number Height.
  function frame:SetSize(width, height) end
  --- Report explicit spinner visibility.
  ---@return boolean shown
  function frame:IsShown() return self.shown end
  --- Display the native spinner.
  function frame:Show() self.shown = true end
  --- Stop displaying the native spinner.
  function frame:Hide() self.shown = false end
  --- Capture the progress label.
  ---@param _ string|nil Font-string name.
  ---@param _layer string Draw layer.
  ---@param _font string Native font.
  ---@return table text
  function frame:CreateFontString(_, _layer, _font)
    local text = { SetPoint = self.SetPoint }
    --- Capture work-state text.
    ---@param value string Status.
    function text:SetText(value) self.text = value end
    return text
  end
  loading = frame
  return frame
end
--- Report map visibility.
---@return boolean shown
function map:IsShown() return self.shown end
--- Report displayed map ID.
---@return number id
function map:GetMapID() return self.id end
--- Attach a native data provider.
---@param value table Provider.
function map:AddDataProvider(value) self.provider = value; value.owningMap = self end
--- Detach and release a native data provider.
---@param value table Provider.
function map:RemoveDataProvider(value) value:RemoveAllData(); value.owningMap = nil; self.provider = nil end
--- Acquire a native pin with the addon template.
---@param template string Template.
---@param group table Group.
---@return table pin
function map:AcquirePin(template, group)
  assert(not combat, "ADDON_ACTION_BLOCKED: protected Frame:SetPassThroughButtons() during pin acquisition")
  local isRing = template == "SlackHacksQuestSpawnPinTemplate"
  assert(isRing or template == "SlackHacksQuestPinTemplate")
  if isRing then
    ringAcquisitions = ringAcquisitions + 1
    scriptMS = scriptMS + 0.1
  else acquisitions = acquisitions + 1 end
  local pin = CreateFromMixins(isRing and SlackHacksQuestSpawnPinMixin or SlackHacksQuestPinMixin)
  pin.template = template
  pin.map = self
  pin.Texture = { SetAtlas = function() end }
  pin:OnLoad()
  pin:OnAcquired(group)
  self.pins[pin] = true
  return pin
end
--- Release a selected native pin.
---@param pin table Pin.
function map:RemovePin(pin)
  if pin.template == "SlackHacksQuestPinTemplate" then releases = releases + 1 end
  self.pins[pin] = nil
  pin:OnReleased()
end
--- Remove this provider's template without touching unrelated map data.
---@param template string Template.
function map:RemoveAllPinsByTemplate(template)
  assert(template == "SlackHacksQuestPinTemplate" or template == "SlackHacksQuestSpawnPinTemplate")
  for pin in pairs(self.pins) do if pin.template == template then self:RemovePin(pin) end end
end
local menuCallback, hideMenu
Menu = {
  --- Capture the native map-filter extension.
  ---@param tag string Menu tag.
  ---@param callback function Extension.
  ModifyMenu = function(tag, callback) assert(tag == "MENU_WORLD_MAP_TRACKING"); menuCallback = callback end,
}
MenuUtil = {
  --- Capture the native shared-pin hide menu.
  ---@param _ table Owner.
  ---@param callback function Builder.
  CreateContextMenu = function(_, callback)
    hideMenu = {}
    callback(nil, {
      CreateTitle = function() end,
      CreateButton = function(_, name, action) hideMenu[name] = action end,
    })
  end,
}

assert(loadfile("Scheduler.lua"))()
assert(loadfile("Quests.lua"))()
module:OnInitialize()
assert(not module:IsEnabled() and not next(module.events) and not next(timers))
module:SetEnabled(true)
assert(not next(module.events) and not map.provider and not next(timers), "Master switch alone must not scan")
module:SetOption("showAvailable", true)
assert(map.provider and module.events.QUEST_LOG_UPDATE and not next(timers), "Closed map must not scan")
assert(not loading, "Closed maps must not allocate a loading overlay")
map.shown = true
map.provider:OnShow()
assert(loading.shown, "Initial indexing must show a native loading indicator")
assert(loading.level > map.SidePanelToggle:GetFrameLevel(),
  "Loading text must render above the map overlay rather than beneath the spinner's child frames")
assert(loading.point == "RIGHT" and loading.relative == map.SidePanelToggle
  and loading.relativePoint == "LEFT" and loading.x < 0 and loading.y == 0,
  "The spinner must anchor immediately left of the native side-panel toggle")
assert(loading.Text.point == "RIGHT" and loading.Text.relative == loading
  and loading.Text.relativePoint == "LEFT" and loading.Text.x < 0 and loading.Text.y == 0,
  "Progress text must stay beside the spinner rather than below the map footer")
assert(tick())
assert(tick())
local progress = tonumber(loading.Text.text:match("(%d+)%%"))
assert(progress and progress > 0 and progress < 100, "Budgeted indexing must report real quest progress")
map.shown = false
map.provider:OnHide()
assert(not loading.shown, "Closing the map must hide the indicator")
local cancelledReads = reads
drain()
assert(reads == cancelledReads and not next(map.pins), "Closing the map must cancel an incomplete index")
reads, spawnReads = 0, 0
map.shown = true
map.provider:OnShow()
questReadCost = 0.005
local indexFrames = drain()
questReadCost = 0.25
assert(indexFrames <= 6,
  ("Cheap database work took %d frames (%.2fs at 60 FPS) before pins appeared"):format(indexFrames, indexFrames / 60))
assert(not loading.shown and next(map.pins), "The indicator must disappear once initial pins are ready")
print(("quests: first-load regression completed in %d frames at simulated 60 FPS"):format(indexFrames))
assert(not module.error, module.error)
assert(reads == #ids and spawnReads == 5, "Index must read each quest once and share NPC spawns")

--- Return the visible quest-ID set.
---@return table ids
local function visibleIDs()
  local result = {}
  for pin in pairs(map.pins) do
    if pin.group then
      for _, quest in ipairs(pin.group.quests) do result[quest.id] = true end
    end
  end
  return result
end
local visible = visibleIDs()
assert(visible[1] and visible[2] and visible[3] and visible[78124] and visible[8496])
assert(not visible[4] and not visible[5] and not visible[6] and not visible[7] and not visible[8] and not visible[8492])
assert(not visible[172] and not visible[1468] and not visible[910],
  "Children's Week quests with ordinary zone metadata must remain hidden outside the holiday")
assert(not visible[9260] and not visible[9265] and not visible[9085],
  "Inactive Scourge Invasion quests must not appear, including ordinary-zone and item-start records")
assert(visible[9121] and visible[9266], "Invasion exclusions must not hide ordinary Naxxramas or adjacent quests")
assert(visible[9], "Dungeon starter sentinels must resolve to their entrance")
local unknownPhasePin
for pin in pairs(map.pins) do if pin.x == 0.9 and pin.y == 0.9 then unknownPhasePin = pin end end
assert(unknownPhasePin, "UNKNOWN marks an unphased starter, not an invisible one")
assert(unknownPhasePin.group.spawnCount == 2, "Spawn counts must exclude duplicate and invalid coordinates")

local tooltipPin = CreateFromMixins(SlackHacksQuestPinMixin)
tooltipPin:OnLoad()
local primary = { id = 90001, name = "Cached title", questLevel = 10, requiredLevel = 1,
  categories = {}, breadcrumbForQuestId = 0, startedBy = { { 1 } } }
questTitles[90001], questLevels[90001] = "Localized title", 12
tooltipPin.group = { quests = { primary }, spawnCount = 7 }
profile.enablePinTracking, profile.altClickHide = true, true
tooltipPin:OnMouseEnter()
local lines = GameTooltip.lines
assert(GameTooltip.shown and GameTooltip.owner == tooltipPin and GameTooltip.anchor == "ANCHOR_RIGHT")
assert(lines[1].title and lines[1].text == "Quest giver")
assert(lines[1].r == 0.2 and lines[1].g == 1 and lines[1].b == 0.2)
assert(lines[1].right == "(Hold Shift)" and lines[1].rightR == 0.43)
assert(lines[2].text == "  [12] Localized title" and lines[2].right == "")
assert(lines[2].r == 1 and lines[2].g == 0.5 and lines[2].b == 0,
  "Use the native suggested level and difficulty color, not the minimum level")
assert(lines[3].text == "    7 possible spawn locations")
assert(lines[4].text == " " and lines[5].text == "Click to track this quest start.")
assert(lines[5].r == 0.7 and lines[6].text == "Alt-click to hide a quest." and lines[6].r == 0.7 and #lines == 6)
local nameReads = npcNameReads
tooltipPin:OnMouseEnter()
assert(npcNameReads == nameReads, "Repeated hovers must reuse cached starter names")

primary.zoneOrSort, primary.requiredLevel = 501, 5
primary.requiredSkill = { 164, 100 }
primary.requiredRanks, primary.requiredSpecialization, primary.requiredSpell = { { 164, 2 }, { 164, -3 } }, 9788, -123
primary.categories.showDungeon = true
primary.requiredMinRep, primary.requiredMaxRep = { 1, 3000 }, { 1, 9000 }
primary.objectivesText, primary.reputationReward = { "Gather the supplies." }, { { 1, 250 } }
primary.breadcrumbs, primary.nextQuestInChain = { 5 }, 9
skillData[164] = { name = "Blacksmithing", rank = 100, maxRank = 150 }
reputation[1] = { name = "Test faction", currentStanding = 3000 }
xpRewards[90001], moneyRewards[90001] = 1200, 12345
local beforeDetailsReads = reads
shift = true
tooltipPin.scripts.OnEvent(tooltipPin, "MODIFIER_STATE_CHANGED", "LSHIFT")
local details = {}
for _, line in ipairs(GameTooltip.lines) do details[line.text:match("^%s*(.-)%s*$")] = line end
assert(details["Minimum level: 5"] and details["Requires Blacksmithing (100)"])
assert(details["Instance: Test dungeon"])
assert(details["Requires profession cap: Blacksmithing >= 150"] and details["Requires profession cap: Blacksmithing ~= 225"])
assert(details["Requires specialization: Spell 9788"] and details["Must not know: Spell 123"])
assert(details["Requires reputation: Test faction >= 3000"] and details["Requires reputation: Test faction < 9000"])
assert(details["Gather the supplies."].text == "    Gather the supplies." and details["Gather the supplies."].wrap)
assert(details["Minimum level: 5"].r == 0.7 and details["Gather the supplies."].r == 0.86)
assert(GameTooltip.lines[1].text == "Quest giver" and not GameTooltip.lines[1].right)
assert(GameTooltip.lines[2].right == "1200 XP  coins:12345  (Dungeon / Raid Quest)",
  "XP, native coin textures, and quest type must align beside the quest title")
assert(details["Base reputation: Test faction +250"])
assert(details["Breadcrumbs:"] and details["[10] Other zone"].text == "      [10] Other zone")
assert(details["Next in chain:"] and details["[10] Dungeon start"].text == "      [10] Dungeon start")
assert(GameTooltip.lines[#GameTooltip.lines].text == "Alt-click to hide a quest.")
assert(GameTooltip.lines[#GameTooltip.lines].r == 0.7)
assert(reads == beforeDetailsReads and npcNameReads == nameReads, "Expanded tooltips must use indexed metadata")
local expandedLines = GameTooltip.lines
tooltipPin.scripts.OnEvent(tooltipPin, "MODIFIER_STATE_CHANGED", "LCTRL")
assert(GameTooltip.lines == expandedLines, "Unrelated modifiers must not rebuild the tooltip")
shift = false
tooltipPin.scripts.OnEvent(tooltipPin, "MODIFIER_STATE_CHANGED", "RSHIFT")
assert(#GameTooltip.lines == 6, "Releasing Shift must restore the compact tooltip")

local duplicate = { id = 90002, name = "Another cached title", questLevel = 10,
  categories = {}, breadcrumbForQuestId = 0, startedBy = { { 1 } } }
questTitles[90002], questLevels[90002] = "Localized title", 12
local repeatable = { id = 90003, name = "Repeatable start", questLevel = 10,
  categories = { showRepeatable = true }, breadcrumbForQuestId = 90004, startedBy = {} }
tooltipPin.group.quests = { primary, duplicate, repeatable }
profile.enablePinTracking, profile.altClickHide = false, false
SlackHacks.db.char.quests.hidden[90003] = repeatable.name
tooltipPin:OnMouseEnter()
lines = GameTooltip.lines
assert(lines[2].text == "  [12] Localized title" and lines[3].text == "  [10] Repeatable start (Repeatable)")
assert(lines[3].r == 0.5 and lines[4].text == "    Hidden quest")
assert(lines[5].text == "    Includes a breadcrumb quest")
assert(lines[1].text == "Quest giver" and lines[6].text == "    7 possible spawn locations" and #lines == 6,
  "Deduplicate identical quest rows and omit disabled click actions")
shift = true
tooltipPin.scripts.OnEvent(tooltipPin, "MODIFIER_STATE_CHANGED", "LSHIFT")
local spacers = 0
for _, line in ipairs(GameTooltip.lines) do
  if line.text == " " then spacers = spacers + 1 end
end
assert(spacers == 1, "Expanded shared pins must separate distinct quest blocks, not duplicate titles")
shift = false
tooltipPin.group = { quests = { repeatable }, spawnCount = 1 }
tooltipPin:OnMouseEnter()
lines = GameTooltip.lines
assert(lines[1].text == "Available Quests" and lines[2].text == "  [10] Repeatable start"
  and lines[4].text == "    Breadcrumb quest" and #lines == 4,
  "Single item starts need neither a repeatable suffix nor a fictitious NPC or extra spawn row")
SlackHacks.db.char.quests.hidden[90003] = nil
shift = true
tooltipPin.scripts.OnEvent(tooltipPin, "MODIFIER_STATE_CHANGED", "LSHIFT")
assert(GameTooltip.lines[2].right == "Base XP: 200  (Repeatable Quest)",
  "Database XP must be labelled as base XP, not a character-scaled reward")
shift = false
tooltipPin:OnMouseLeave()
assert(not GameTooltip.shown and not GameTooltip.owner and not tooltipPin.modifierEvent)
local objectQuest = { id = 90004, name = "Book start", questLevel = 0,
  categories = { showBooks = true }, breadcrumbForQuestId = 0, startedBy = { nil, { 1 } } }
tooltipPin.group = { quests = { objectQuest }, spawnCount = 1 }
tooltipPin:OnMouseEnter()
assert(GameTooltip.lines[2].text == "  Book start" and GameTooltip.lines[2].g == 0.82)
assert(GameTooltip.lines[1].text == "Library book", "Object starts must show the object's name")
objectQuest.startedBy = { nil, nil, { 1 } }
tooltipPin:OnMouseEnter()
assert(GameTooltip.lines[1].text == "Quest-start item", "Item starts must not invent a quest-giver NPC")
tooltipPin:OnReleased()
assert(not tooltipPin.modifierEvent and not GameTooltip.owner and not tooltipPin.group)

--- Locate a real displayed quest pin, ignoring temporary spawn rings.
---@param id number Quest ID.
---@return table pin
local function questPin(id)
  for pin in pairs(map.pins) do
    for _, quest in ipairs(pin.group and pin.group.quests or {}) do
      if quest.id == id then return pin end
    end
  end
  error("Missing quest pin: " .. id)
end

--- Return the currently visible native hover rings.
---@return table rings
local function spawnRings()
  local result = {}
  for pin in pairs(map.pins) do
    if pin.template == "SlackHacksQuestSpawnPinTemplate" then result[#result + 1] = pin end
  end
  return result
end

local hoverReads, hoverSpawnReads = reads, spawnReads
local densePin = questPin(90010)
local hoverStarted, beforeBriefHover = now, ringAcquisitions
densePin:OnMouseEnter()
assert(GameTooltip:IsOwned(densePin) and GameTooltip.shown, "Hover delay must not delay the tooltip")
module:OnQuestStateChanged("QUEST_LOG_UPDATE")
while tick(hoverStarted + 0.199) do end
assert(not module.refreshJob, "A pending hover delay must not block ordinary map refreshes")
assert(not next(spawnRings()) and ringAcquisitions == beforeBriefHover,
  "No rings may be allocated or displayed before the 0.2-second hover threshold")
now = hoverStarted + 0.199
densePin:OnMouseLeave()
drain()
assert(not module.spawnJob and ringAcquisitions == beforeBriefHover,
  "Leaving before the hover threshold must cancel the delayed cloud")
densePin:OnMouseEnter()
hoverStarted = now
now = hoverStarted + 0.1
shift = true
densePin:OnEvent("MODIFIER_STATE_CHANGED", "LSHIFT")
shift = false
densePin:OnEvent("MODIFIER_STATE_CHANGED", "LSHIFT")
while tick(hoverStarted + 0.23) do end
assert(now >= hoverStarted + 0.2 and #spawnRings() > 0,
  "Continuous hover must start rings after 0.2 seconds without restarting the delay for Shift")
assert(#spawnRings() > 0 and #spawnRings() < 128, "Dense hover clouds must yield before drawing every ring")
densePin:OnMouseLeave()
local cancelledRings = ringAcquisitions
assert(not next(spawnRings()) and not module.spawnJob, "Leaving a pin must immediately remove its partial cloud")
drain()
assert(ringAcquisitions == cancelledRings, "Cancelled hover work must not create late rings")
densePin:OnMouseEnter()
assert(drain() > 1, "Dense ring creation must span budgeted work frames")
assert(#spawnRings() == 128, "Hover must expose all valid positions, not just the spaced quest-pin anchors")
local coordinates = {}
for _, ring in ipairs(spawnRings()) do
  local key = ("%.6f:%.6f"):format(ring.x, ring.y)
  assert(not coordinates[key], "Spawn rings must not duplicate coordinates")
  coordinates[key] = true
end
for index = 1, 128 do
  local point = npcSpawns[6][100][index]
  assert(coordinates[("%.6f:%.6f"):format(point[1] / 100, point[2] / 100)],
    "Native hover rings must use normalized QuestieDB coordinates")
end
assert(densePin.group.spawnCount == 128, "The tooltip count must agree with the actual hover cloud")
densePin:OnMouseLeave()
setCombat(true)
local beforeCombatRings = ringAcquisitions
densePin:OnMouseEnter()
drain()
assert(module.spawnJob and ringAcquisitions == beforeCombatRings and next(combatFrames),
  "Hovering in combat must wait without acquiring native pins or polling")
densePin:OnMouseLeave()
assert(not next(combatFrames), "Leaving a combat-deferred hover must release combat subscriptions")
setCombat(false); drain()
assert(not next(spawnRings()) and ringAcquisitions == beforeCombatRings,
  "A cancelled hover must not draw stale rings after combat")
densePin:OnMouseEnter()
assert(tick() and tick() and #spawnRings() > 0 and #spawnRings() < 128)
local partialRings = #spawnRings()
setCombat(true); drain()
assert(module.spawnJob and #spawnRings() == partialRings,
  "Entering combat between hover slices must pause further native acquisitions")
setCombat(false); drain()
assert(#spawnRings() == 128 and not next(combatFrames),
  "Hover drawing must resume its existing continuation without duplicates or leaked subscriptions")
local beforeShiftRings = ringAcquisitions
shift = true
densePin:OnEvent("MODIFIER_STATE_CHANGED", "LSHIFT")
assert(not module.spawnJob and ringAcquisitions == beforeShiftRings and #spawnRings() == 128,
  "Expanding a tooltip must not restart or flicker its spawn cloud")
shift = false
local sharedSpawnPin = questPin(1)
sharedSpawnPin:OnMouseEnter()
assert(not next(spawnRings()), "Hovering another pin must remove the previous cloud before drawing its replacement")
drain()
assert(#spawnRings() == 2 and sharedSpawnPin.group.spawnCount == 2,
  "Shared quests must deduplicate starter coordinates and omit invalid phases and coordinates")
map.id = 20
map.provider:RefreshAllData()
assert(not next(spawnRings()) and not module.spawnJob, "Changing zones must remove the old hover cloud")
drain()
map.id = 10
map.provider:RefreshAllData()
drain()
local fixedPin = questPin(78124)
fixedPin:OnMouseEnter()
drain()
assert(not next(spawnRings()), "A single fixed starter does not need a redundant hover ring")
fixedPin:OnMouseLeave()
setCombat(true)
local beforeCombatPins = acquisitions
map.id = 20
map.provider:RefreshAllData(); drain()
assert(module.refreshJob and acquisitions == beforeCombatPins and not next(map.pins),
  "Changing zones in combat must defer native quest-pin creation")
map.id = 10
map.provider:RefreshAllData(); drain()
setCombat(false); drain()
assert(visibleIDs()[1] and not visibleIDs()[5] and not next(combatFrames),
  "Combat exit must render only the latest requested zone")
for _, cleanup in ipairs({ "map-close", "module-disable" }) do
  setCombat(true)
  map.id = 20
  map.provider:RefreshAllData(); drain()
  beforeCombatPins = acquisitions
  assert(module.refreshJob and next(combatFrames))
  if cleanup == "map-close" then map.shown = false; map.provider:OnHide()
  else module:SetEnabled(false) end
  assert(not module.refreshJob and not next(combatFrames),
    "Map closure or module disable must cancel combat-deferred map work")
  setCombat(false); drain()
  assert(acquisitions == beforeCombatPins and not next(map.pins),
    "Cancelled combat work must not publish stale pins")
  map.shown, map.id = true, 10
  if cleanup == "map-close" then map.provider:OnShow() else module:SetEnabled(true) end
  drain()
end
local exploredAreaQuery = C_MapExplorationInfo.GetExploredAreaIDsAtPosition
--- Reveal only the first half of the dense starter's positions.
---@param _ number Map ID.
---@param point table Native position vector.
---@return table areas
C_MapExplorationInfo.GetExploredAreaIDsAtPosition = function(_, point)
  return point.x < 0.10645 and { 1 } or {}
end
module:SetOption("showUnexplored", false)
drain()
questPin(90010):OnMouseEnter()
drain()
assert(#spawnRings() == 64 and questPin(90010).group.spawnCount == 64,
  "Hover clouds must not reveal positions excluded by the exploration filter")
C_MapExplorationInfo.GetExploredAreaIDsAtPosition = exploredAreaQuery
module:SetOption("showUnexplored", true)
drain()
questPin(90010):OnMouseEnter()
drain()
module:OnQuestStateChanged("QUEST_ACCEPTED", 12, 90010)
drain()
assert(not visibleIDs()[90010] and not next(spawnRings()) and not module.spawnOwner,
  "Accepting a hovered quest must recycle its pin and remove its spawn cloud")
module:OnQuestStateChanged("QUEST_REMOVED", 90010)
drain()
for _, cleanup in ipairs({ "map-close", "module-disable" }) do
  questPin(90010):OnMouseEnter()
  assert(tick() and tick() and #spawnRings() > 0)
  if cleanup == "map-close" then map.shown = false; map.provider:OnHide()
  else module:SetEnabled(false) end
  assert(not next(spawnRings()) and not module.spawnJob, "Map/module shutdown must remove partial hover clouds")
  local stoppedRings = ringAcquisitions
  drain()
  assert(ringAcquisitions == stoppedRings, "Shutdown must cancel pending hover-ring callbacks")
  if cleanup == "map-close" then map.shown = true; map.provider:OnShow()
  else module:SetEnabled(true) end
  drain()
end
assert(reads == hoverReads and spawnReads == hoverSpawnReads, "Hover clouds must use cached coordinates without rescanning")

local initialReads, initialAcquisitions, initialReleases = reads, acquisitions, releases
local initialCompletionReads = completionReads
for _ = 1, 100 do module:OnQuestStateChanged("QUEST_LOG_UPDATE") end
drain()
assert(reads == initialReads and acquisitions == initialAcquisitions and releases == initialReleases,
  "Quest-log bursts must not rescan the database or recycle unchanged pins")
assert(completionReads == initialCompletionReads, "Quest-log churn must not rebuild the historical completion set")

gossipQuests = { { questID = 172 }, { questID = 14 } }
module:OnQuestStateChanged("GOSSIP_SHOW")
drain()
assert(not visibleIDs()[172] and visibleIDs()[14],
  "Gossip may establish generic seasonal availability, but cannot bypass a known holiday's calendar")
gossipQuests = {}
calendarEvents[1] = { texture = 235443,
  startTime = { year = 2026, month = 12, monthDay = 5, hour = 12, minute = 0 },
  endTime = { year = 2026, month = 12, monthDay = 10, hour = 10, minute = 0 } }
module:OnQuestStateChanged("CALENDAR_UPDATE_EVENT_LIST")
drain()
assert(visibleIDs()[172] and visibleIDs()[1468] and visibleIDs()[910],
  "Calendar-backed Children's Week overrides must include both starters and their chain quests")
module:SetOption("showSeasonal", false)
module:SetOption("showHidden", true)
drain()
assert(not visibleIDs()[172] and not visibleIDs()[1468] and not visibleIDs()[910],
  "Children's Week overrides must obey the seasonal filter even with Show Hidden enabled")
module:SetOption("showSeasonal", true)
module:SetOption("showHidden", false)
calendarEvents[1].endTime = { year = 2026, month = 12, monthDay = 5, hour = 12, minute = 0 }
module:OnQuestStateChanged("CALENDAR_UPDATE_EVENT_LIST")
drain()
assert(not visibleIDs()[172] and not visibleIDs()[1468] and not visibleIDs()[910],
  "Children's Week pins must disappear at the holiday's end time")
assert(reads == initialReads, "Holiday updates must not rescan quest records")

calendarEvents[1] = { texture = 235485,
  startTime = { year = 2026, month = 12, monthDay = 5, hour = 13, minute = 0 },
  endTime = { year = 2026, month = 12, monthDay = 10, hour = 10, minute = 0 } }
module:OnQuestStateChanged("CALENDAR_UPDATE_EVENT_LIST")
drain()
assert(not visibleIDs()[7], "A holiday on today's calendar must not show before its start time")
calendarEvents[1].startTime.hour = 12
module:OnQuestStateChanged("CALENDAR_UPDATE_EVENT_LIST")
drain()
assert(visibleIDs()[7], "An active calendar holiday must expose its eligible quest starts")
module:SetOption("showSeasonal", false)
drain()
assert(not visibleIDs()[7])
module:SetOption("showSeasonal", true)
drain()
calendarEvents = {}
module:OnQuestStateChanged("CALENDAR_UPDATE_EVENT_LIST")
drain()

module:SetOption("altClickHide", true)
drain()
alt = true
local sharedPin
for pin in pairs(map.pins) do if #pin.group.quests > 1 then sharedPin = pin end end
assert(sharedPin)
sharedPin:OnMouseClickAction("LeftButton")
assert(hideMenu["Hide: Alpha"] and hideMenu["Hide: Beta"])
hideMenu["Hide: Alpha"]()
drain()
assert(SlackHacks.db.char.quests.hidden[1] == "Alpha" and not visibleIDs()[1] and visibleIDs()[2])
module:SetOption("showHidden", true)
drain()
assert(visibleIDs()[1] and not visibleIDs()[4], "Hidden override must not bypass prerequisites")
assert(not visibleIDs()[9260], "Show Hidden must not bypass inactive event exclusions")
for pin in pairs(map.pins) do if #pin.group.quests > 1 then sharedPin = pin end end
sharedPin:OnMouseEnter()
assert(GameTooltip.lines[#GameTooltip.lines].text == "Alt-click to hide or unhide a quest.")
sharedPin:OnMouseClickAction("LeftButton")
assert(hideMenu["Unhide: Alpha"] and hideMenu["Hide: Beta"], "Shared pins must expose each quest's current action")
hideMenu["Unhide: Alpha"]()
drain()
assert(not SlackHacks.db.char.quests.hidden[1] and visibleIDs()[1])
module:HideQuest(1, "Alpha")
drain()
module:SetOption("altClickHide", false)
module:ToggleQuestHidden(1, "Alpha")
assert(SlackHacks.db.char.quests.hidden[1], "Disabling Alt-click must also block unhiding from stale menus")
module:SetOption("altClickHide", true)
local bookPin
for pin in pairs(map.pins) do
  if #pin.group.quests == 1 and pin.group.quests[1].id == 78124 then bookPin = pin end
end
assert(bookPin)
bookPin:OnMouseClickAction("LeftButton")
drain()
assert(SlackHacks.db.char.quests.hidden[78124] and visibleIDs()[78124])
for pin in pairs(map.pins) do
  if #pin.group.quests == 1 and pin.group.quests[1].id == 78124 then bookPin = pin end
end
bookPin:OnMouseEnter()
local hint = GameTooltip.lines[#GameTooltip.lines]
assert(hint.text == "Alt-click to unhide a quest." and hint.r == 0.7)
bookPin:OnMouseClickAction("LeftButton")
drain()
assert(not SlackHacks.db.char.quests.hidden[78124] and visibleIDs()[78124],
  "Alt-clicking a single hidden quest must restore it without affecting other hidden quests")
assert(SlackHacks.db.char.quests.hidden[1])
module:SetOption("showItemStart", false)
drain()
assert(not visibleIDs()[3] and visibleIDs()[2])
module:SetOption("showBooks", false)
drain()
assert(not visibleIDs()[78124])
module:SetOption("showUnexplored", false)
explored = false
module:OnQuestStateChanged("QUEST_LOG_UPDATE")
drain()
assert(not next(map.pins), "Unexplored points must obey the filter")
explored = true
module:SetOption("showUnexplored", true)
drain()

module:OnQuestStateChanged("QUEST_ACCEPTED", 12, 2)
drain()
assert(not visibleIDs()[2], "Accepted quest must disappear before native log APIs catch up")
module:OnQuestStateChanged("QUEST_REMOVED", 2)
drain()
assert(visibleIDs()[2], "Abandoned quest must become available")
module:OnQuestStateChanged("QUEST_TURNED_IN", 2)
drain()
assert(not visibleIDs()[2], "Turned-in quest must disappear before native completion catches up")
completedAPI[2] = true

-- Cached work should not flash the spinner unless it actually takes time.
map.id = 20
activeQueryCost = 0.25
map.provider:RefreshAllData()
assert(not loading.shown, "Cached updates must not immediately flash a loading indicator")
for _ = 1, 14 do assert(tick()) end
assert(loading.shown and loading.Text.text:find("Updating"), "Slow zone work must show its loading state")
map.id = 30
map.provider:RefreshAllData()
assert(not next(map.pins) and not loading.shown, "Unsupported maps must cancel and hide active loading")
drain()
activeQueryCost = 0
map.id = 40
map.provider:RefreshAllData()
drain()
assert(not next(map.pins) and reads == initialReads)
map.id = 20
map.provider:RefreshAllData()
drain()
assert(visibleIDs()[5] and visibleIDs()[100] and not visibleIDs()[1])
module:OnQuestStateChanged("QUEST_LOG_UPDATE")
assert(tick())
module:OnQuestStateChanged("QUEST_ACCEPTED", 12, 5)
drain()
assert(not visibleIDs()[5], "A state change during a pass must be applied by the coalesced follow-up")
module:OnQuestStateChanged("QUEST_REMOVED", 5)
drain()
map.shown = false
map.provider:OnHide()
module:OnQuestStateChanged("UPDATE_FACTION")
drain()
assert(not next(map.pins) and reads == initialReads)

map.shown = true
map.id = 10
map.provider:OnShow()
drain()
module:SetOption("enablePinTracking", true)
drain()
local pin = next(map.pins)
alt = false
local oldPoint = UiMapPoint.CreateFromCoordinates(20, 0.2, 0.3)
waypoint, trackedQuest, trackedWaypoint = oldPoint, 123, false
pin:OnMouseClickAction("LeftButton")
assert(waypoint.uiMapID == 10 and trackedWaypoint)
assert(not C_Map.GetUserWaypoint().position.IsEqualTo,
  "Native waypoint fixtures must not accidentally provide the Lua-only equality method")
waypointRoundoff = 3e-8
pin:OnMouseClickAction("LeftButton")
assert(waypoint.uiMapID == 10 and trackedWaypoint,
  "Repeated pin clicks must accept native vectors and tolerate single-precision coordinate rounding")
module:SetOption("enablePinTracking", false)
waypointRoundoff = 0
local restoredX, restoredY = waypoint.position:GetXY()
assert(waypoint.uiMapID == oldPoint.uiMapID and restoredX == 0.2 and restoredY == 0.3
  and trackedQuest == 123 and not trackedWaypoint,
  "Stopping quest tracking must restore the original native waypoint and tracked quest")
drain()
module:SetOption("enablePinTracking", true)
drain()
pin = next(map.pins)
for _, kind in ipairs({ Enum.SuperTrackingType.MapPin, Enum.SuperTrackingType.Content, Enum.SuperTrackingType.Vignette }) do
  otherTracking, trackedQuest, trackedWaypoint = { kind = kind, type = 7, id = 456 }, 0, false
  pin:OnMouseClickAction("LeftButton")
  module:SetOption("enablePinTracking", false)
  assert(otherTracking and otherTracking.kind == kind and otherTracking.id == 456,
    "Native non-quest tracking must be restored")
  drain()
  module:SetOption("enablePinTracking", true)
  drain()
  pin = next(map.pins)
end
otherTracking = nil
setCombat(true)
map.provider:RefreshAllData(); drain()
assert(module.refreshJob, "Map rendering must be waiting for combat in the waypoint regression")
pin:OnMouseClickAction("LeftButton")
local combatX, combatY = waypoint.position:GetXY()
assert(waypoint.uiMapID == map.id and combatX == pin.group.x and combatY == pin.group.y and trackedWaypoint,
  "Clicking an existing pin must set and track its waypoint immediately, even while rendering waits for combat")
local newPoint = UiMapPoint.CreateFromCoordinates(10, 0.8, 0.9)
C_Map.SetUserWaypoint(newPoint)
assert(waypoint == newPoint, "Native waypoint setting outside the module must remain unrestricted during combat")
module:SetEnabled(false)
assert(waypoint == newPoint, "Disabling during combat must preserve a waypoint set elsewhere")
setCombat(false)
drain()
assert(waypoint == newPoint, "Disable must not overwrite a waypoint the user changed")
assert(not next(module.events) and not map.provider and not next(map.pins))
assert(SlackHacks.db.char.quests.hidden[1] == "Alpha", "Disable must retain hidden quests")

local previousProfile = profile
profile = {}
for key, value in pairs(previousProfile) do profile[key] = value end
profile.enabled, profile.showAvailable = true, true
SlackHacks.db.profile = { quests = profile, dialog = { enabled = false } }
callbacks.OnProfileChanged()
drain()
assert(module:IsEnabled() and visibleIDs()[1])
profile.enabled = false
callbacks.OnProfileReset()
drain()
assert(not module:IsEnabled() and not map.provider and SlackHacks.db.char.quests.hidden[1])
module:UnhideQuest(1)
assert(not next(SlackHacks.db.char.quests.hidden))

LibQuestieDB = nil
module:SetEnabled(true)
assert(module:GetUnavailableReason():find("Install") and not next(module.events) and not map.provider)
LibQuestieDB = lib
forever = false
callbacks.OnProfileChanged()
assert(not module:IsEnabled() and module:GetUnavailableReason():find("Forever"))
forever = true

--- Retrieve a private helper for focused eligibility edge cases.
---@param fn function Closure.
---@param name string Upvalue name.
---@return any value
local function upvalue(fn, name)
  for index = 1, math.huge do
    local key, value = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then return value end
  end
  error("Missing upvalue: " .. name)
end
local eligible = upvalue(upvalue(module.RequestRefresh, "drawZone"), "eligible")
--- Construct normalized database records for eligibility tests.
---@param changes table Field overrides.
---@return table quest
local function record(changes)
  local value = { id = 90000 }
  for _, field in ipairs(upvalue(upvalue(module.StartIndex, "indexQuest"), "fields")) do
    if not arrayFields[field] then value[field] = 0 end
  end
  for key, item in pairs(changes) do value[key] = item end
  return value
end
--- Evaluate a record with fresh player requirement caches.
---@param changes table Field overrides.
---@return boolean available
local function available(changes)
  return eligible(record(changes), { level = 20, race = 4294967296, class = 1, skills = {} })
end
assert(available({ requiredRaces = 4294967296 }) and not available({ requiredRaces = 1 }))
assert(not available({ requiredLevel = 21 }) and not available({ requiredMaxLevel = 19 }))
assert(not available({ preQuestGroup = { -2, 999 } }) and available({ preQuestSingle = { 2, 999 } }))
assert(not available({ exclusiveTo = { 2 } }) and not available({ breadcrumbForQuestId = 2 }))
assert(not available({ parentQuest = 999 }))
activeAPI[999] = true
assert(available({ parentQuest = 999 }) and not available({ disabledByQuest = 999 }))
assert(not available({ breadcrumbs = { 999 } }))
skillData[164] = { rank = 100, maxRank = 150 }
assert(available({ requiredSkill = { 164, 100 } }) and not available({ requiredSkill = { 164, 101 } }))
assert(available({ requiredRanks = { { 164, 2 } } }) and not available({ requiredRanks = { { 164, 3 } } }))
assert(not available({ requiredRanks = { { 164, -2 } } }))
assert(available({ requiredSpecialization = 164 }))
knownSpells[9788] = true
assert(not available({ requiredSpecialization = 164 }) and available({ requiredSpecialization = 9788 }))
assert(available({ requiredSpell = 9788 }) and not available({ requiredSpell = -9788 }))
reputation[1] = { currentStanding = 3000 }
assert(available({ requiredMinRep = { 1, 3000 } }) and not available({ requiredMaxRep = { 1, 3000 } }))

-- Test the actual dynamic Options helpers without starting unrelated modules.
local optionsSource = assert(io.open("Options.lua", "r")):read("*a")
local rows = assert(optionsSource:match("(local function removableItemRow.-)\n%-%-%- Build the marked%-item"))
local controls = assert(optionsSource:match("(local function questPinsDisabled.-)\nlocal essentialSearch"))
local chunk = assert(loadstring(rows .. "\n" .. controls .. "\nreturn questModuleOptions(), hiddenQuestOptions"))
setfenv(chunk, SlackHacks)
local options, hiddenQuestOptions = chunk()
assert(options.args.showAvailable.disabled() == false)
assert(options.args.showAvailable.desc == "Adds map pins for where you can pick up new quests."
  and options.args.showAvailable.descStyle == "inline", "The pin option must explain its behavior inline")
local disclaimer = options.args.questieDisclaimer
assert(disclaimer.type == "description" and disclaimer.order > options.args.showAvailable.order
  and disclaimer.order < options.args.status.order
  and disclaimer.name == "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:16:16|t |cffff8000Install the \"QuestieDB\" addon to enable this functionality. (Incompatible with \"Questie\" itself and \"Forever Quest Pins\".)|r",
  "The exact dependency disclaimer must appear in orange with a leading native warning icon beneath the pin option")
loadedAddons.Questie = true
assert(options.args.showAvailable.disabled() and module:GetUnavailableReason():find("Questie"),
  "Loaded Questie must disable the option even when QuestieDB is usable")
loadedAddons.Questie = nil
assert(not options.args.showAvailable.disabled(), "QuestieDB alone must not block quest pins")
local filterOptions = options.args.filters
assert(filterOptions.type == "group" and filterOptions.inline, "Filters must render as an Options groupbox")
local hiddenFilter = assert(filterOptions.args.showHidden, "Show Hidden Quests must be inside Filters")
assert(not options.args.showHidden, "Show Hidden Quests must not remain outside Filters")
for _, filter in ipairs(module.filters) do
  local control = assert(filterOptions.args[filter.key], "Missing filter option: " .. filter.key)
  assert(control.order < hiddenFilter.order, "Show Hidden Quests must follow the other filters, as on the map")
  local original = profile[filter.key]
  control.set(nil, not original)
  assert(profile[filter.key] == not original and control.get() == not original,
    "Each filter must update its own shared map preference")
  control.set(nil, original)
end
local enabled = profile.enabled
profile.enabled = false
assert(filterOptions.disabled())
profile.enabled = enabled
assert(not filterOptions.disabled())
LibQuestieDB = nil
assert(options.args.showAvailable.disabled())
LibQuestieDB = lib
local savedEnabled, savedAvailable = profile.enabled, profile.showAvailable
SlackHacks.db.char.quests.hidden[90000] = "Dependency test quest"
for _, case in ipairs({
  { enabled = true, available = true, database = lib, disabled = false, toggleDisabled = false },
  { enabled = true, available = false, database = lib, disabled = true, toggleDisabled = false },
  { enabled = false, available = true, database = lib, disabled = true, toggleDisabled = true },
  { enabled = true, available = true, disabled = true, toggleDisabled = true },
  { enabled = true, available = true, database = lib, questie = true, disabled = true, toggleDisabled = true },
}) do
  profile.enabled, profile.showAvailable = case.enabled, case.available
  LibQuestieDB, loadedAddons.Questie = case.database, case.questie
  for _, control in ipairs({ options.args.altClickHide, filterOptions, options.args.hiddenQuests }) do
    assert(control.disabled() == case.disabled, "Every dependent control must respect pin availability")
  end
  assert(hiddenQuestOptions().clear.disabled() == case.disabled,
    "Unhide All must not override the Hidden Quests group's disabled state")
  assert(options.args.showAvailable.disabled() == case.toggleDisabled,
    "The pin toggle must remain usable when only its saved value is off")
end
profile.enabled, profile.showAvailable = savedEnabled, savedAvailable
LibQuestieDB, loadedAddons.Questie = lib, nil
SlackHacks.db.char.quests.hidden[90000] = nil
module:HideQuest(1, "Alpha") -- Disabled module must ignore stale menu actions.
assert(not next(SlackHacks.db.char.quests.hidden))
SlackHacks.db.char.quests.hidden[1] = "Alpha"
SlackHacks.db.char.quests.hidden[2] = "Beta"
module:ToggleQuestHidden(2, "Beta")
assert(SlackHacks.db.char.quests.hidden[2], "Disabled modules must ignore stale unhide gestures")
local rows = hiddenQuestOptions()
assert(rows["quest:1"].args.remove.name == "Unhide" and rows.clear.name == "Unhide All")
rows["quest:1"].args.remove.func()
assert(not SlackHacks.db.char.quests.hidden[1] and SlackHacks.db.char.quests.hidden[2] == "Beta")
rows.clear.func()
assert(not next(SlackHacks.db.char.quests.hidden))

-- Validate the rendered options with the same AceConfig validator used in game.
LibStub = nil
for _, path in ipairs({
  "Libs\\Ace3\\LibStub\\LibStub.lua",
  "Libs\\Ace3\\CallbackHandler-1.0\\CallbackHandler-1.0.lua",
  "Libs\\Ace3\\AceConfig-3.0\\AceConfigRegistry-3.0\\AceConfigRegistry-3.0.lua",
}) do assert(loadfile(path:gsub("\\", package.config:sub(1, 1))))() end
options.args.hiddenQuests.args = rows
LibStub("AceConfigRegistry-3.0"):ValidateOptionsTable(options, "Quests")

-- Stops observing while off, so stale accepts cannot hide abandoned quests on re-enable.
module:SetEnabled(true)
drain()
local menuFilters = {}
menuCallback(nil, {
  --- Accept the map menu divider.
  CreateDivider = function() end,
  --- Accept the quest filter section title.
  ---@param _ table Menu description.
  ---@param name string Section title.
  CreateTitle = function(_, name) end,
  --- Capture native filter bindings.
  ---@param _ table Menu description.
  ---@param name string Checkbox label.
  ---@param get function Selection getter.
  ---@param set function Toggle action.
  ---@return table checkbox
  CreateCheckbox = function(_, name, get, set)
    local checkbox = { get = get, set = set }
    --- Capture whether the native checkbox is enabled.
    ---@param value boolean Enabled state.
    function checkbox:SetEnabled(value) self.enabled = value end
    menuFilters[name] = checkbox
    return checkbox
  end,
})
filterOptions.args.showNormal.set(nil, false)
assert(not menuFilters["Normal Quest Start"].get(), "Options changes must appear in the map menu")
menuFilters["Normal Quest Start"].set()
assert(filterOptions.args.showNormal.get(), "Map-menu changes must appear in Options")
hiddenFilter.set(nil, false)
assert(not menuFilters["Show Hidden Quests"].get())
menuFilters["Show Hidden Quests"].set()
assert(hiddenFilter.get(), "The map's hidden-pin override must share the Options preference")
drain()
module:OnQuestStateChanged("QUEST_ACCEPTED", 12, 1)
drain()
assert(not visibleIDs()[1])
module:SetOption("showAvailable", false)
activeAPI[1] = nil
module:SetOption("showAvailable", true)
drain()
assert(visibleIDs()[1])
module:SetEnabled(false)

-- A malformed provider must fail visibly, detach, and cancel all work.
local indexQuest = upvalue(module.StartIndex, "indexQuest")
for index = 1, math.huge do
  local name = debug.getupvalue(indexQuest, index)
  if not name then break end
  if name == "records" then debug.setupvalue(indexQuest, index, nil); break end
end
local getAll = lib.Quest.GetAll
--- Simulate a database read failure.
lib.Quest.GetAll = function() return nil end
module:SetEnabled(true)
assert(loading.shown)
drain()
assert(module.error and #notices > 0 and not map.provider and not next(module.events)
  and not next(map.pins) and not loading.shown, "Database failures must also hide the loading indicator")
lib.Quest.GetAll = getAll
module:SetEnabled(true)
assert(loading.shown)
module:SetEnabled(false)
assert(not loading.shown, "Disabling during indexing must hide the loading indicator")
drain()
module:SetEnabled(true)
drain()
assert(not module.error and map.provider and visibleIDs()[1], "Re-enabling must recover after the provider is fixed")
local savedAvailable, conflictReads = profile.showAvailable, reads
module:OnQuestStateChanged("QUEST_LOG_UPDATE")
assert(module.events.ADDON_LOADED == "OnAddonLoaded" and next(timers))
loadedAddons.Questie = true
module:OnAddonLoaded("ADDON_LOADED", "Questie")
drain()
assert(options.args.showAvailable.disabled() and not map.provider and not next(map.pins)
  and not next(module.events) and not loading.shown and reads == conflictReads,
  "Loading Questie must cancel pending work and remove existing quest pins")
assert(profile.showAvailable == savedAvailable, "Addon conflicts must preserve the saved pin preference")
module:SetEnabled(false)
module:SetEnabled(true)
drain()
assert(not map.provider and not next(timers) and not next(module.events),
  "Saved-enabled pins must remain blocked when the module starts with Questie loaded")
loadedAddons.Questie = nil
module:Refresh()
drain()
assert(map.provider and visibleIDs()[1] and not options.args.showAvailable.disabled(),
  "Pins must become usable again without resetting settings once Questie is absent")
module:SetEnabled(false)
WorldMapFrame = nil
module:SetEnabled(true)
assert(module.events.ADDON_LOADED == "OnAddonLoaded" and not map.provider)
WorldMapFrame = map
module:OnAddonLoaded("ADDON_LOADED", "Blizzard_WorldMap")
drain()
assert(map.provider and visibleIDs()[1] and module.events.ADDON_LOADED == "OnAddonLoaded",
  "Late map loading must attach pins without dropping the Questie conflict subscription")
module:SetEnabled(false)

-- Nameplates use only accepted quests, native progress, and cached database definitions.
--- Construct native progress independently of the database objective tuple's icon override.
---@param kind string Native objective type.
---@return table objective
local function objective(kind)
  return { type = kind, finished = false, numFulfilled = 0, numRequired = 3 }
end
--- Construct a public native enemy plate without touching Blizzard-owned properties during rendering.
---@param unit string Unit token.
---@param id number NPC ID.
---@param kind string|nil GUID type.
---@return table plate
local function addPlate(unit, id, kind)
  local plate = { namePlateUnitToken = unit }
  local host, bar = {}, { height = 10 }
  plate.UnitFrame, host.healthBar = host, bar
  host.RaidTargetFrame = { shown = false, width = 22, height = 22 }
  host.ClassificationFrame = { width = 20, height = 20 }
  --- Report native classification-marker restrictions.
  ---@return boolean forbidden
  function host.ClassificationFrame:IsForbidden() return self.forbidden == true end
  --- Report native raid-marker restrictions.
  ---@return boolean forbidden
  function host.RaidTargetFrame:IsForbidden() return self.forbidden == true end
  --- Place raid markers above the health bar's rendering level.
  ---@return number level
  function host.RaidTargetFrame:GetFrameLevel() return 6 end
  --- Supply the native raid-marker dimensions for elite-marker placement.
  ---@return number, number width, height
  function host.RaidTargetFrame:GetSize() return self.width, self.height end
  --- Report native root restrictions.
  ---@return boolean forbidden
  function plate:IsForbidden() return self.forbidden == true end
  --- Report native unit-frame restrictions.
  ---@return boolean forbidden
  function host:IsForbidden() return self.forbidden == true end
  --- Report independently restricted health bars.
  ---@return boolean forbidden
  function bar:IsForbidden() return self.forbidden == true end
  --- Supply native health-bar layering.
  ---@return number level
  function bar:GetFrameLevel() return 3 end
  plates[unit] = plate
  plateUnits[unit] = { guid = (kind or "Creature") .. "-0-1-2-3-" .. id .. "-00000001",
    attackable = true, enemy = true }
  return plate
end
--- Find only the module-owned icon currently attached to this unit's health bar.
---@param unit string Unit token.
---@return table|nil frame
local function marker(unit)
  for _, frame in ipairs(markerFrames) do
    if frame.shown and plates[unit] and frame.parent == plates[unit].UnitFrame then return frame end
  end
end
quests[120001] = { objectives = {
  [1] = { { 101, nil, 1 }, { 105, nil, 3 } }, [2] = { { 901 } }, [3] = { { 501 } },
  [4] = { 100, 5 }, [5] = { { { 103, 104 }, 990, nil, 1 } }, [6] = { { 202 } },
}, triggerEnd = { "Event", {} } }
quests[120002] = { objectives = { [1] = { { 106 } }, [2] = { { 902 } }, [3] = { { 502 } } } }
quests[120003] = { objectives = { [1] = { { 108 } }, [2] = { { 903 } }, [3] = { { 503 } },
  [5] = { { { 110 }, 991 } }, [6] = { { 203 } } }, triggerEnd = { "Event", {} } }
lib.ObjectiveFirst = {
  itemObjectiveFirst = { [120002] = true }, objectObjectiveFirst = { [120003] = true },
  killCreditObjectiveFirst = { [120003] = true }, spellObjectiveFirst = { [120003] = true },
  eventObjectiveFirst = { [120003] = true },
}
nativeObjectives[120001] = { objective("monster"), objective("monster"), objective("object"),
  objective("item"), objective("reputation"), objective("monster"), objective("spell"), objective("event") }
nativeObjectives[120002] = { objective("item"), objective("monster"), objective("object") }
nativeObjectives[120003] = { objective("event"), objective("spell"), objective("monster"),
  objective("object"), objective("monster"), objective("item") }
itemDrops[501], itemDrops[502], itemDrops[503] = { 102, 101 }, { 107 }, { 109 }
activeLog = { { isHeader = true }, { questID = 120001 }, { questID = 120002 }, { questID = 120003 } }
for id = 101, 110 do addPlate("nameplate" .. id, id) end
addPlate("nameplateRootCredit", 990)
addPlate("nameplatePlayer", 101, "Player")
addPlate("nameplatePet", 101, "Pet")
addPlate("nameplateFriendly", 101)
plateUnits.nameplateFriendly.attackable, plateUnits.nameplateFriendly.enemy = false, false
addPlate("nameplateForbidden", 101).forbidden = true
addPlate("nameplateForbiddenHost", 101).UnitFrame.forbidden = true
addPlate("nameplateForbiddenRaid", 101).UnitFrame.RaidTargetFrame.forbidden = true
addPlate("nameplateSecret", 101)
plateUnits.nameplateSecret.guid = secretValue
addPlate("nameplateSecretEnemy", 101)
plateUnits.nameplateSecretEnemy.attackable = secretValue
module:SetOption("showAvailable", false)
module:SetOption("showNameplateObjectives", true)
WorldMapFrame = nil
local beforeReads, beforeDrops, beforeSpawns = reads, dropReads, spawnReads
module:SetEnabled(true)
assert(module.events.NAME_PLATE_UNIT_ADDED and module.events.QUEST_LOG_UPDATE
  and not module.events.UPDATE_FACTION and not map.provider)
assert(not options.args.showNameplateObjectives.disabled()
  and options.args.showNameplateObjectives.order < options.args.altClickHide.order)
drain()
assert(reads - beforeReads == 3 and dropReads - beforeDrops == 3 and spawnReads == beforeSpawns,
  "Nameplates must query only logged quest definitions and shared item sources, not map spawns or all IDs")
for _, id in ipairs({ 101, 103, 104, 106, 108, 110 }) do
  assert(marker("nameplate" .. id).kind == "kill", "Kill and kill-credit objectives must align with native rows")
end
for _, id in ipairs({ 102, 107, 109 }) do assert(marker("nameplate" .. id).kind == "loot") end
for _, unit in ipairs({ "nameplate105", "nameplateRootCredit", "nameplatePlayer", "nameplatePet",
  "nameplateFriendly", "nameplateForbidden", "nameplateForbiddenHost", "nameplateForbiddenRaid", "nameplateSecret",
  "nameplateSecretEnemy" }) do assert(not marker(unit), "Unrelated/restricted units must not get markers") end
assert(marker("nameplate101").relative == plates.nameplate101.UnitFrame.RaidTargetFrame
  and marker("nameplate101").level < plates.nameplate101.UnitFrame.RaidTargetFrame:GetFrameLevel(),
  "Quest artwork must render below the native raid marker")
local sizedMarker = marker("nameplate101")
local raidAnchor = plates.nameplate101.UnitFrame.RaidTargetFrame
assert(sizedMarker.allPoints == raidAnchor and sizedMarker.Icon.allPoints == sizedMarker
  and sizedMarker.parent == plates.nameplate101.UnitFrame and sizedMarker.shown and not raidAnchor.shown,
  "Quest icons must overlay the native raid-marker spot even when Blizzard's raid marker is hidden")
assert(sizedMarker.Icon.width == 22 and sizedMarker.Icon.height == 22
  and sizedMarker.points.TOPLEFT.x == -2 and sizedMarker.points.BOTTOMRIGHT.x == -2
  and sizedMarker.points.TOPLEFT.y == 0 and sizedMarker.points.BOTTOMRIGHT.y == 0,
  "Kill artwork must retain native raid-marker size while shifting 2 pixels left")
raidAnchor.width, raidAnchor.height = 30, 26
sizedMarker:SetSize(raidAnchor.width, raidAnchor.height)
assert(sizedMarker.Icon.width == 30 and sizedMarker.Icon.height == 26,
  "Native anchors must follow raid-marker size changes exactly, without scaling or a resize callback")
for _, classification in ipairs({ "elite", "rareelite", "worldboss" }) do
  for _, unit in ipairs({ "nameplate103", "nameplate102" }) do
    plateUnits[unit].classification = classification
    module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", unit)
    local icon, host = marker(unit), plates[unit].UnitFrame
    local loot = icon.kind == "loot"
    assert(icon.points.RIGHT.relative == host.ClassificationFrame
      and icon.points.RIGHT.relativePoint == "LEFT"
      and icon.points.RIGHT.x == (loot and 0 or -2) and icon.points.RIGHT.y == (loot and 2 or 0)
      and icon.Icon.width == host.RaidTargetFrame.width and icon.Icon.height == host.RaidTargetFrame.height,
      "Elite, rare-elite, and boss quest icons must sit left of the native classification marker at raid-marker size")
    assert(icon.parent == host and icon.level < host.RaidTargetFrame:GetFrameLevel(),
      "Elite quest icons must not inherit the classification marker's visibility or cover raid markers")
  end
end
local eliteHost = plates.nameplate103.UnitFrame
eliteHost.ClassificationFrame.forbidden = true
module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", "nameplate103")
assert(marker("nameplate103").allPoints == eliteHost.RaidTargetFrame,
  "An inaccessible classification frame must fall back without inspecting or anchoring to it")
eliteHost.ClassificationFrame.forbidden = nil
for _, classification in ipairs({ "normal", "rare", secretValue }) do
  for _, unit in ipairs({ "nameplate103", "nameplate102" }) do
    plateUnits[unit].classification = classification
    module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", unit)
    assert(marker(unit).allPoints == plates[unit].UnitFrame.RaidTargetFrame
      and not marker(unit).points.RIGHT,
      "Non-elite or restricted classifications must restore raid-marker placement without stale elite anchors")
  end
end
plateUnits.nameplate103.classification, plateUnits.nameplate102.classification = nil, nil
beforeReads, beforeDrops = reads, dropReads
addPlate("nameplateVehicle", 101, "Vehicle")
module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", "nameplateVehicle")
assert(marker("nameplateVehicle").kind == "kill" and reads == beforeReads and dropReads == beforeDrops)
local switchedMarker = marker("nameplate101")
assert(switchedMarker.Icon.texture == "Interface\\Cursor\\Attack")
assert(switchedMarker.Icon.width == raidAnchor.width and switchedMarker.Icon.height == raidAnchor.height,
  "Kill artwork must match the native raid-marker size")
nativeObjectives[120001][1].numFulfilled = 3
module:OnQuestStateChanged("QUEST_LOG_UPDATE")
local objectiveJob = module.nameplateJob
for index = 1, 20 do module:OnQuestStateChanged("QUEST_LOG_UPDATE") end
assert(module.nameplateJob == objectiveJob, "Quest-log bursts must coalesce rather than enqueue per event")
drain()
assert(marker("nameplate101").kind == "loot" and marker("nameplateVehicle").kind == "loot",
  "Completed kills must give way to unfinished loot objectives even before the finished flag catches up")
assert(marker("nameplate101") == switchedMarker
  and switchedMarker.Icon.texture == "Interface\\GossipFrame\\VendorGossipIcon",
  "An existing kill marker must switch to the native vendor bag when only loot remains")
assert(switchedMarker.Icon.width == raidAnchor.width and switchedMarker.Icon.height == raidAnchor.height
  and switchedMarker.allPoints == raidAnchor and switchedMarker.Icon.allPoints == switchedMarker
  and switchedMarker.points.TOPLEFT.relative == raidAnchor
  and switchedMarker.points.BOTTOMRIGHT.relative == raidAnchor
  and switchedMarker.points.TOPLEFT.x == 0 and switchedMarker.points.BOTTOMRIGHT.x == 0
  and switchedMarker.points.TOPLEFT.y == 2 and switchedMarker.points.BOTTOMRIGHT.y == 2,
  "Switching from kill to loot must raise the bag 2 pixels without changing its native raid-marker size")
assert(switchedMarker.level < raidAnchor:GetFrameLevel(),
  "Loot artwork must remain below the native raid marker after changing objective type")
raidAnchor.width, raidAnchor.height = 24, 24
switchedMarker:SetSize(raidAnchor.width, raidAnchor.height)
assert(switchedMarker.Icon.width == 24 and switchedMarker.Icon.height == 24,
  "Loot artwork must follow native raid-marker resizing")
assert(reads == beforeReads and dropReads == beforeDrops, "Progress updates must reuse definitions/drop sources")
nativeObjectives[120001][6].finished = true
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(not marker("nameplate103") and not marker("nameplate104"),
  "A native completed flag must suppress markers even if numerical counters are stale")
nativeObjectives[120001][6].finished = false
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
plateUnits.nameplate102.attackable = false
module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", "nameplate102")
assert(marker("nameplate102").kind == "loot", "Loot markers must remain on dead enemies")
nativeObjectives[120001][4].numFulfilled = 3
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(not marker("nameplate101") and not marker("nameplate102") and not marker("nameplateVehicle"))
local recycled, allocations = marker("nameplate107"), #markerFrames
plateUnits.nameplate107.guid = nil
module:OnNameplateRemoved("NAME_PLATE_UNIT_REMOVED", "nameplate107")
assert(not recycled.shown and not recycled.parent and not recycled.relative and not recycled.Icon.owner)
addPlate("nameplate107", 106, "Vehicle").UnitFrame.healthBar.height = 14
plates.nameplate107.UnitFrame.RaidTargetFrame.width = 20
plates.nameplate107.UnitFrame.RaidTargetFrame.height = 20
module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", "nameplate107")
assert(marker("nameplate107").kind == "kill" and #markerFrames == allocations,
  "Recycled units must reuse detached frames without stale icons or GUID assumptions")
assert(marker("nameplate107").Icon.width == 20 and marker("nameplate107").Icon.height == 20,
  "Recycled artwork must match the new raid marker, independently of health-bar size")
assert(marker("nameplate107").level < plates.nameplate107.UnitFrame.RaidTargetFrame:GetFrameLevel(),
  "Recycled kill artwork must remain below the new native raid marker")
assert(marker("nameplate107").allPoints == plates.nameplate107.UnitFrame.RaidTargetFrame
  and marker("nameplate107").Icon.allPoints == marker("nameplate107")
  and marker("nameplate107").points.TOPLEFT.x == -2 and marker("nameplate107").points.BOTTOMRIGHT.x == -2
  and marker("nameplate107").points.TOPLEFT.y == 0 and marker("nameplate107").points.BOTTOMRIGHT.y == 0,
  "Recycled kill artwork must use its left offset without retaining the loot bag's upward offset")
module:OnQuestStateChanged("QUEST_REMOVED", 120002); drain()
assert(not marker("nameplate106") and not marker("nameplate107"), "Removed quests must override stale log rows")
module:OnQuestStateChanged("QUEST_ACCEPTED", 1, 120002); drain()
assert(marker("nameplate106"))
module:OnQuestStateChanged("QUEST_TURNED_IN", 120002); drain()
assert(not marker("nameplate106"))
module:OnQuestStateChanged("QUEST_ACCEPTED", 1, 120002); drain()
assert(marker("nameplate106"), "Reaccepted quests must not inherit a previous turn-in's completion override")
local savedObjectives = nativeObjectives[120002]
nativeObjectives[120002] = nil
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(module.nameplateStatus and not module.error and not marker("nameplate106") and marker("nameplate103"),
  "Transitional native data must hide uncertain markers and expose a status without disabling valid quests")
nativeObjectives[120002] = savedObjectives
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(not module.nameplateStatus and marker("nameplate106"))
quests[120004] = { name = "Speak to Someone" }
nativeObjectives[120004] = { objective("log") }
activeLog[#activeLog + 1] = { questID = 120004 }
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(not module.error and not module.nameplateStatus and marker("nameplate103"),
  "Legitimate quests without database objectives must not fail or create kill/loot markers")
nativeObjectives[120004] = { objective("monster") }
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(module.nameplateStatus and not module.error, "Missing relevant definitions must be surfaced explicitly")
activeLog[#activeLog] = nil
activeLog[4].isComplete = true
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(not marker("nameplate108") and not marker("nameplate109") and not marker("nameplate110"),
  "Completed quests must not retain markers for stale unfinished native rows")
activeLog[4].isComplete = false
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
insideInstance = true
module:OnQuestStateChanged("PLAYER_ENTERING_WORLD"); drain()
for _, frame in ipairs(markerFrames) do assert(not frame.shown and not frame.parent) end
insideInstance = false
module:OnQuestStateChanged("PLAYER_ENTERING_WORLD"); drain()
assert(marker("nameplate103"), "Outdoor markers must resume without polling or toggling the module")
WorldMapFrame, map.shown = map, true
for index = 1, 160 do addPlate("nameplateDense" .. index, 103) end
module:SetOption("showAvailable", true)
objectiveJob = module.nameplateJob
assert(objectiveJob and tick() and module.nameplateJob == objectiveJob)
addPlate("nameplateChurn", 103)
module:OnNameplateAdded("NAME_PLATE_UNIT_ADDED", "nameplateChurn")
assert(marker("nameplateChurn"), "Units added between drawing slices must immediately use the published lookup")
map.shown = false
map.provider:OnHide()
assert(module.nameplateJob == objectiveJob, "Closing the map must not cancel shared-queue objective work")
assert(drain() > 1 and marker("nameplateDense160"), "Dense plate creation must yield and complete after map closure")
module:SetOption("showAvailable", false)
assert(marker("nameplate103"), "Changing map preferences must not detach independent nameplate icons")
drain()
map.shown, map.id = true, 10
setCombat(true)
module:SetOption("showAvailable", true); drain()
assert(module.refreshJob and not module.nameplateJob,
  "Combat-deferred map rendering must not hold the shared work queue")
nativeObjectives[120001][6].finished = true
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(not marker("nameplate103") and module.refreshJob and not module.nameplateJob,
  "Objective completion must still update nameplates while map rendering waits for combat")
nativeObjectives[120001][6].finished = false
module:OnQuestStateChanged("QUEST_LOG_UPDATE"); drain()
assert(marker("nameplate103") and module.refreshJob and not module.nameplateJob)
module:SetOption("showAvailable", false)
assert(not next(combatFrames), "Turning off map pins must release their combat wait")
setCombat(false)
map.shown = false
drain()
module:SetOption("showNameplateObjectives", false)
assert(not module.events.NAME_PLATE_UNIT_ADDED and not next(module.events))
for _, frame in ipairs(markerFrames) do assert(not frame.shown and not frame.parent) end
module:SetOption("showNameplateObjectives", true); drain()
module:OnQuestStateChanged("QUEST_LOG_UPDATE")
loadedAddons.Questie = true
module:OnAddonLoaded("ADDON_LOADED", "Questie"); drain()
assert(not module.nameplateJob and not next(module.events) and options.args.showNameplateObjectives.disabled()
  and profile.showNameplateObjectives, "Questie conflicts must roll back markers/work without changing preferences")
for _, frame in ipairs(markerFrames) do assert(not frame.shown and not frame.parent) end
loadedAddons.Questie = nil
module:Refresh(); drain()
assert(marker("nameplate103"))
SlackHacks.db.profile.quests = { enabled = false, showAvailable = false, showNameplateObjectives = false }
callbacks.OnProfileChanged()
assert(not module:IsEnabled() and not next(module.events))
for _, frame in ipairs(markerFrames) do assert(not frame.shown and not frame.parent) end
SlackHacks.db.profile.quests = profile
callbacks.OnProfileChanged(); drain()
assert(marker("nameplate103"))
module:SetEnabled(false); drain()
for _, frame in ipairs(markerFrames) do assert(not frame.shown and not frame.parent) end

coroutine.resume = resume
print("quests: map/hover behavior, objective nameplates, cached/budgeted updates, settings, and rollback passed without coroutine resumes")
