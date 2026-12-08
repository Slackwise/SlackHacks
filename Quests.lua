setfenv(1, _G.SlackHacks)

local module = Self:NewModule("Quests", "AceEvent-3.0")
Self.Quests = module

local PIN_TEMPLATE = "SlackHacksQuestPinTemplate"
local SPAWN_TEMPLATE = "SlackHacksQuestSpawnPinTemplate"
local BUDGET_MS = 2
local SPAWN_DISTANCE, PINS_PER_QUEST_ZONE = 28, 30
local PROFESSION_RANK_CAPS = { 75, 150, 225, 300, 375, 450, 525, 600 }
local provider, library, zones, loading
local records, byMap, spawnCache
local starterNames = { Npc = {}, Object = {}, Item = {} }
local completed, accepted, removed = {}, {}, {}
local completedLookup
local pins = {}
local offered = {}
local objectiveDefinitions, objectiveDrops = {}, {}
local nameplateUnits, nameplateFrames, nameplatePool, nameplateObjectives = {}, {}, {}, {}
local holidayCache, holidayStamp
local queue = Scheduler:New()

module.filters = {
  { key = "showUnexplored", name = "Quests in Unexplored Areas" },
  { key = "showNormal", name = "Normal Quest Start" },
  { key = "showClass", name = "Class Quest" },
  { key = "showDungeon", name = "Dungeon / Raid Quest" },
  { key = "showPvP", name = "PvP Quest" },
  { key = "showProfession", name = "Profession Quest" },
  { key = "showItemStart", name = "Item Drop Quest" },
  { key = "showSeasonal", name = "Seasonal / Holiday Quest" },
  { key = "showRepeatable", name = "Repeatable Quest" },
  { key = "showBooks", name = "Collectible Book Quest" },
  { key = "enablePinTracking", name = "Click Pins to Track Quest Starts" },
}

-- QuestieDB's baked data has no book-category field or objective text. These are
-- Forever library pickup IDs, not the four library reward/turn-in quests.
local bookIDs = {
  78124, 78127, 78142, 78143, 78145, 78146, 78147, 78148, 78149,
  79091, 79092, 79093, 79094, 79095, 79096, 79097, 79535,
  79947, 79948, 79949, 79950, 79951, 79952, 79953,
  81947, 81949, 81951, 81952, 81953, 81954, 81955, 81956,
  84395, 84396, 84397, 84398, 84399, 84400, 84401, 84402,
}
local books = {}
for _, id in ipairs(bookIDs) do books[id] = true end

-- Donation IDs with generic sort keys must be excluded individually: broad
-- numeric ranges would also suppress unrelated holiday and dungeon quests.
local aqIDs = {
  8492, 8493, 8494, 8495, 8499, 8500, 8503, 8504, 8505, 8506, 8509, 8510, 8511, 8512,
  8513, 8514, 8515, 8516, 8517, 8518, 8520, 8521, 8522, 8523, 8524, 8525, 8526, 8527,
  8528, 8529, 8532, 8533, 8542, 8543, 8545, 8546, 8549, 8550, 8580, 8581, 8582, 8583,
  8588, 8589, 8590, 8591, 8600, 8601, 8604, 8605, 8607, 8608, 8609, 8610, 8611, 8612,
  8613, 8614, 8615, 8616, 8743, 8792, 8793, 8794, 8795, 8796, 8797, 8811, 8812, 8813,
  8814, 8815, 8816, 8817, 8818, 8819, 8820, 8821, 8822, 8823, 8824, 8825, 8826,
  8830, 8831, 8832, 8833, 8834, 8835, 8836, 8837, 8838, 8839, 8840, 8841, 8842,
  8843, 8844, 8845, 8846, 8847, 8848, 8849, 8850, 8851, 8852, 8853, 8854, 8855, 10500, 10501,
}
local aq = {}
for _, id in ipairs(aqIDs) do aq[id] = true end

-- Follow Questie's inactive Scourge Invasion policy on Forever. Exact event
-- membership avoids suppressing ordinary Naxxramas quests or nearby quest IDs.
local invasionQuests = {
  [9085] = true, [9094] = true, [9153] = true, [9154] = true,
  [9260] = true, [9261] = true, [9262] = true, [9263] = true, [9264] = true, [9265] = true,
  [9292] = true, [9295] = true, [9299] = true, [9300] = true, [9301] = true,
  [9302] = true, [9304] = true, [9310] = true, [9317] = true, [9318] = true,
  [9320] = true, [9321] = true, [9333] = true, [9334] = true, [9335] = true,
  [9336] = true, [9337] = true, [9341] = true, [9343] = true,
}

-- Questie identifies these Forever Children's Week quests explicitly because
-- some are filed under ordinary zones rather than a holiday sort.
local childrensWeekQuests = {
  [171] = true, [172] = true, [558] = true, [910] = true, [911] = true,
  [915] = true, [925] = true, [1468] = true, [1479] = true, [1558] = true,
  [1687] = true, [1800] = true, [4822] = true, [5502] = true,
}

-- Native calendar artwork identifies holidays independently of localized titles.
local holidayIcons = {
  [235439] = "BREWFEST", [235440] = "BREWFEST", [235441] = "BREWFEST", [235442] = "BREWFEST",
  [235443] = "CHILDRENS_WEEK", [235444] = "CHILDRENS_WEEK", [235445] = "CHILDRENS_WEEK",
  [235446] = "DARKMOON_FAIRE", [235447] = "DARKMOON_FAIRE", [235448] = "DARKMOON_FAIRE",
  [235449] = "DARKMOON_FAIRE", [235450] = "DARKMOON_FAIRE", [235451] = "DARKMOON_FAIRE",
  [235452] = "DARKMOON_FAIRE", [235453] = "DARKMOON_FAIRE", [235454] = "DARKMOON_FAIRE", [235455] = "DARKMOON_FAIRE",
  [235460] = "HALLOWS_END", [235461] = "HALLOWS_END", [235462] = "HALLOWS_END",
  [235463] = "HARVEST_FESTIVAL", [235464] = "HARVEST_FESTIVAL", [235465] = "HARVEST_FESTIVAL",
  [235466] = "LOVE_IS_IN_THE_AIR", [235467] = "LOVE_IS_IN_THE_AIR", [235468] = "LOVE_IS_IN_THE_AIR",
  [235469] = "LUNAR_FESTIVAL", [235470] = "LUNAR_FESTIVAL", [235471] = "LUNAR_FESTIVAL",
  [235472] = "MIDSUMMER", [235473] = "MIDSUMMER", [235474] = "MIDSUMMER",
  [235475] = "NOBLEGARDEN", [235476] = "NOBLEGARDEN", [235477] = "NOBLEGARDEN",
  [235482] = "WINTER_VEIL", [235483] = "WINTER_VEIL", [235484] = "WINTER_VEIL", [235485] = "WINTER_VEIL",
  [307364] = "DAY_OF_THE_DEAD", [307365] = "DAY_OF_THE_DEAD",
  [840588] = "DAY_OF_THE_DEAD", [840589] = "DAY_OF_THE_DEAD",
}

local fields = {
  "name", "startedBy", "requiredLevel", "questLevel", "requiredMaxLevel",
  "requiredRaces", "requiredClasses", "preQuestSingle", "preQuestGroup",
  "exclusiveTo", "parentQuest", "nextQuestInChain", "breadcrumbForQuestId",
  "breadcrumbs", "availableUntilCompleted", "availableStartingWith", "disabledByQuest",
  "requiredSkill", "requiredMinRep", "requiredMaxRep", "requiredSpell",
  "requiredSpecialization", "requiredRanks", "zoneOrSort", "questFlags", "specialFlags",
  "objectivesText", "reputationReward",
}

--- Return the current profile's pin preferences.
---@return table settings
local function settings()
  return db.profile.quests
end

--- Notify AceConfig after changing the character's hidden list or dependency status.
local function notifyOptions()
  LibStub("AceConfigRegistry-3.0"):NotifyChange("SlackHacks")
end

--- Drop event overrides when observation stops; quest changes can occur while disabled.
local function resetSession()
  wipe(completed)
  wipe(accepted)
  wipe(removed)
  wipe(offered)
  completedLookup = nil
end

--- Test a flag without truncating Forever's race masks to 32 bits.
---@param mask number Bitmask.
---@param flag number Single bit.
---@return boolean present
local function hasBit(mask, flag)
  return flag > 0 and math.floor(mask / flag) % 2 == 1
end

--- Visit one entry per step, optionally returning nested work before the next entry.
---@param values table Entries to visit; callers must not insert keys during a keyed pass.
---@param visit function Receives value and key; returns nested work or nil.
---@param ordered boolean|nil Use array order rather than table keys.
---@return function step Returns false to continue, a child step, or nil when finished.
local function eachStep(values, visit, ordered)
  local key = ordered and 0 or nil
  --- Advance before handing nested work to the scheduler so entries are never replayed.
  ---@return function|boolean|nil child Nested iterator, false to continue, or nil on completion.
  return function()
    local value
    if ordered then
      key = key + 1
      value = values[key]
      if value == nil then return end
    else
      key, value = next(values, key)
      if key == nil then return end
    end
    return visit(value, key) or false
  end
end

--- Run a fixed sequence of setup, nested iteration, and publication steps.
---@param actions table Ordered functions returning nested work or nil.
---@return function step Sequence iterator.
local function sequenceSteps(actions)
  return eachStep(actions,
    --- Invoke the next action without restarting it after its nested work finishes.
    ---@param action function Sequence action.
    ---@return function|nil child Nested iterator.
    function(action) return action() end, true)
end

--- Decode QuestieDB's public support tables, which may be serialized Lua tables.
---@param value table|string Support value.
---@return table decoded
local function supportTable(value)
  if type(value) == "table" then return value end
  assert(type(value) == "string", "QuestieDB is missing Forever zone mappings.")
  local chunk, message = loadstring(value)
  assert(chunk, message)
  local result = chunk()
  assert(type(result) == "table", "QuestieDB returned invalid Forever zone mappings.")
  return result
end

--- Compare server calendar times without local timezone conversions.
---@param value table Native CalendarTime.
---@return number stamp Monotonic calendar-minute key.
local function calendarStamp(value)
  return ((((value.year * 12 + value.month) * 32 + value.monthDay) * 24 + value.hour) * 60 + value.minute)
end

--- Read today's active holidays in slices without changing the calendar's viewed month.
---@param player table Eligibility snapshot receiving the active holiday set.
---@return function|nil step Holiday iterator, unless already cached.
local function activeHolidaySteps(player)
  local current = C_DateAndTime.GetCurrentCalendarTime()
  local stamp = calendarStamp(current)
  if holidayCache and holidayStamp == stamp then player.holidays = holidayCache; return end
  local active = {}
  local viewed = C_Calendar.GetMonthInfo(0)
  local offset = (current.year - viewed.year) * 12 + current.month - viewed.month
  local index, count = 0, C_Calendar.GetNumDayEvents(offset, current.monthDay)
  --- Inspect one calendar event, publishing only a complete active-holiday snapshot.
  ---@return boolean|nil remaining False to continue or nil on completion.
  return function()
    index = index + 1
    if index > count then
      holidayCache, holidayStamp = active, stamp
      player.holidays = active
      return
    end
    local event = C_Calendar.GetDayEvent(offset, current.monthDay, index)
    if event and event.calendarType == "HOLIDAY" then
      local holiday = C_Calendar.GetHolidayInfo(offset, current.monthDay, index)
      local sort = holiday and holidayIcons[holiday.texture]
      if sort and holiday.startTime and holiday.endTime
        and stamp >= calendarStamp(holiday.startTime) and stamp < calendarStamp(holiday.endTime) then
        active[library.Enum.sortKeys[sort]] = true
      end
    end
    return false
  end
end

--- Explain why quest pins cannot currently be used, including addon conflicts.
---@return string|nil reason Nil when supported.
function module:GetUnavailableReason()
  if not isForever() then return "Quest pins are only supported on WoW Forever." end
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or _G.IsAddOnLoaded
  if isLoaded and isLoaded("Questie") then
    return "Questie is loaded. Disable the Questie addon to use SlackHacks quest pins."
  end
  local lib = _G.LibQuestieDB
  if not lib then return "Install and enable the QuestieDB addon to display available quests on the map." end
  if not lib.RequireContract then return "Update QuestieDB: contract version 5 is required." end
  local ok, message = lib.RequireContract(5)
  if not ok then return message or "QuestieDB has an incompatible contract version." end
  if not lib.flavor or lib.flavor.name ~= "Forever" then return "Install QuestieDB's Forever version." end
  return self.error
end

--- Resolve a spawn's area to its display map, honoring explicit suppression overrides.
---@param area number Area ID.
---@return number|nil mapID
local function areaMap(area)
  if zones.resolved[area] ~= nil then return zones.resolved[area] or nil end
  local original = area
  local seen = {}
  while area and area > 0 and not seen[area] do
    seen[area] = true
    local mapID = zones.mapOverride[area]
    if mapID == nil then mapID = zones.maps[area] end
    if mapID ~= nil then
      zones.resolved[original] = mapID > 0 and mapID or false
      return zones.resolved[original] or nil
    end
    local parent = zones.parentOverride[area]
    if parent == nil then parent = zones.parents[area] end
    area = parent
  end
  zones.resolved[original] = false
end

--- Apply Questie's starter-spacing defaults, bounding native frames in dense drop areas.
---@param points table Already indexed points for this quest and zone.
---@param x number X percentage.
---@param y number Y percentage.
---@return boolean separated
local function separatedSpawn(points, x, y)
  if #points >= PINS_PER_QUEST_ZONE then return false end
  for _, point in ipairs(points) do
    -- Standard zone art is 3:2; compare percent coordinates in the same aspect.
    local dx, dy = (point.x * 100 - x) * 1.5, point.y * 100 - y
    if dx * dx + dy * dy < SPAWN_DISTANCE * SPAWN_DISTANCE then return false end
  end
  return true
end

--- Return a cached NPC/object spawn table; never poll live NPC positions.
---@param kind string "Npc" or "Object".
---@param id number Entity ID.
---@return table spawns
local function entitySpawns(kind, id)
  local cache = spawnCache[kind]
  if not cache[id] then cache[id] = library[kind].spawns(id) or {} end
  return cache[id]
end

--- Add valid, phase-appropriate points to the quest's per-zone index.
---@param record table Quest record.
---@param spawns table Area-keyed spawn lists.
---@param seen table Coordinate deduplication set.
---@return function step Spawn iterator, including dungeon entrances.
local function indexSpawns(record, spawns, seen)
  return eachStep(spawns,
    --- Prepare one area's metadata before visiting its coordinates.
    ---@param points table Spawn coordinates.
    ---@param area number Area ID.
    ---@return function step Coordinate iterator.
    function(points, area)
      local mapID = areaMap(area)
      if mapID and zones.mapInfo[mapID] == nil then zones.mapInfo[mapID] = C_Map.GetMapInfo(mapID) or false end
      local info = mapID and zones.mapInfo[mapID]
      local dungeon = zones.dungeonAreas[area]
      if dungeon then record.categories.showDungeon = true end
      return eachStep(points,
        --- Index a coordinate or expand an indoor starter's entrance positions.
        ---@param point table Coordinate tuple.
        ---@return function|nil child Entrance iterator.
        function(point)
          local x, y = point[1], point[2]
          -- QuestieDB marks some unphased spawns as UNKNOWN rather than omitting the phase.
          if not point[3] or point[3] == 0 or point[3] == 1 or point[3] == library.Enum.phases.UNKNOWN then
            -- Questie uses (-1,-1) to locate an indoor starter at its dungeon
            -- entrance when no floor position is known. Do not discard that start.
            if x == -1 and y == -1 and dungeon then
              return eachStep(dungeon[4],
                --- Project one entrance using the same validation and deduplication.
                ---@param entrance table Area and coordinates.
                ---@return function step Projected coordinate iterator.
                function(entrance)
                  return indexSpawns(record, { [entrance[1]] = { { entrance[2], entrance[3] } } }, seen)
                end, true)
            elseif info and info.mapType ~= Enum.UIMapType.World and info.mapType ~= Enum.UIMapType.Continent
              and info.mapType ~= Enum.UIMapType.Cosmic and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
              local key = ("%d:%.6f:%.6f"):format(mapID, x, y)
              if not seen[key] then
                seen[key] = true
                local entry = byMap[mapID]
                if not entry then entry = {}; byMap[mapID] = entry end
                local questPoints = entry[record.id]
                if not questPoints then
                  questPoints = { spawnPoints = {} }
                  entry[record.id] = questPoints
                end
                -- Share normalized coordinates across quests using the same starter,
                -- retaining the full hover cloud without duplicating every point table.
                local position = spawnCache.positions[key]
                if not position then
                  position = { x = x / 100, y = y / 100, key = key }
                  spawnCache.positions[key] = position
                end
                questPoints.spawnPoints[#questPoints.spawnPoints + 1] = position
                questPoints.spawnCount = (questPoints.spawnCount or 0) + 1
                if separatedSpawn(questPoints, x, y) then
                  questPoints[#questPoints + 1] = position
                end
              end
            end
          end
        end, true)
    end)
end

--- Read one quest and its starters once, using the database's composed Forever coordinates.
---@param id number Quest ID.
---@return function|nil step Starter iterator; nil for excluded quests.
local function indexQuest(id)
  local values = library.Quest.GetAll(id, fields)
  assert(values, "QuestieDB could not read quest " .. tostring(id))
  local record = { id = id }
  for index, field in ipairs(fields) do record[field] = values[index] end
  records[id] = record
  local sorts, flags = library.Enum.sortKeys, library.Enum.questFlags
  if record.zoneOrSort == sorts.AHN_QIRAJ_WAR or aq[id] or invasionQuests[id]
    or (flags.AUTO_REWARDED and hasBit(record.questFlags, flags.AUTO_REWARDED)) then
    record.excluded = true
    return
  end
  local starters, seen = record.startedBy, {}
  record.categories = {}
  local categories = record.categories
  categories.showBooks = books[id] or nil
  categories.showClass = record.requiredClasses > 0 or nil
  categories.showProfession = (record.requiredSkill and record.requiredSkill[1] > 0) or nil
  categories.showItemStart = starters[3] and #starters[3] > 0 or nil
  categories.showPvP = record.zoneOrSort == sorts.BATTLEGROUNDS or nil
  categories.showRepeatable = hasBit(record.specialFlags, library.Enum.specialFlags.REPEATABLE)
    or hasBit(record.questFlags, flags.DAILY) or hasBit(record.questFlags, flags.WEEKLY)
    or hasBit(record.questFlags, flags.MONTHLY) or nil
  categories.showDungeon = hasBit(record.questFlags, flags.RAID)
    or zones.dungeonAreas[record.zoneOrSort] ~= nil or nil
  local tag = C_QuestLog.GetQuestTagInfo(id)
  if tag then
    categories.showDungeon = categories.showDungeon or tag.tagID == 81 or tag.tagID == 62
      or tag.tagID == 85 or tag.tagID == 88 or tag.tagID == 89 or nil
    categories.showPvP = categories.showPvP or tag.tagID == 41 or nil
    categories.showClass = categories.showClass or tag.tagID == 21 or nil
  end
  for _, name in ipairs({ "WINTER_VEIL", "HARVEST_FESTIVAL", "CHILDRENS_WEEK", "LOVE_IS_IN_THE_AIR",
    "PILGRIMS_BOUNTY", "NOBLEGARDEN", "BREWFEST", "MIDSUMMER", "LUNAR_FESTIVAL",
    "DARKMOON_FAIRE", "DAY_OF_THE_DEAD", "SEASONAL", "HALLOWS_END" }) do
    if record.zoneOrSort == sorts[name] then record.holidaySort = sorts[name]; break end
  end
  if childrensWeekQuests[id] then record.holidaySort = sorts.CHILDRENS_WEEK end
  if record.holidaySort then categories.showSeasonal = true end
  if not next(categories) then categories.showNormal = true end
  return sequenceSteps({
    --- Visit direct NPC and object starters before item-drop sources.
    ---@return function step Starter-kind iterator.
    function()
      return eachStep({ "Npc", "Object" },
        --- Visit this quest's starters of one entity kind.
        ---@param kind string Entity kind.
        ---@param kindIndex number Starter-list index.
        ---@return function step Starter iterator.
        function(kind, kindIndex)
          return eachStep(starters[kindIndex] or {},
            --- Filter opposing-faction starters before indexing their coordinates.
            ---@param starterID number Entity ID.
            ---@return function|nil step Spawn iterator.
            function(starterID)
              local friendly = kind == "Npc" and library.Npc.friendlyToFaction(starterID)
              local faction = UnitFactionGroup("player")
              if not (friendly == "A" and faction == "Horde") and not (friendly == "H" and faction == "Alliance") then
                return indexSpawns(record, entitySpawns(kind, starterID), seen)
              end
            end, true)
        end, true)
    end,
    --- Resolve item-drop starters without processing a dense drop list in one slice.
    ---@return function step Item iterator.
    function()
      return eachStep(starters[3] or {},
        --- Index both NPC and object sources before applying item-start categories.
        ---@param itemID number Starting item ID.
        ---@return function step Source and category sequence.
        function(itemID)
          return sequenceSteps({
            --- Expand one source list at a time.
            ---@return function step Drop-kind iterator.
            function()
              return eachStep({ { "Npc", "npcDrops" }, { "Object", "objectDrops" } },
                --- Query one item's source entities.
                ---@param dropKind table Entity kind and getter.
                ---@return function step Source iterator.
                function(dropKind)
                  return eachStep(library.Item[dropKind[2]](itemID) or {},
                    --- Index one source's shared coordinates.
                    ---@param sourceID number Entity ID.
                    ---@return function step Spawn iterator.
                    function(sourceID) return indexSpawns(record, entitySpawns(dropKind[1], sourceID), seen) end,
                    true)
                end, true)
            end,
            --- Preserve the existing primary category precedence for item-start quests.
            function()
              -- Books are their own pickup category. The other primary filters follow the
              -- same precedence as Forever Quest Pins; repeatable/seasonal are extra gates.
              if categories.showBooks then
                record.categories = { showBooks = true }
              else
                local primary
                for _, key in ipairs({ "showDungeon", "showPvP", "showClass", "showProfession", "showItemStart" }) do
                  if categories[key] then primary = key; break end
                end
                if not primary and not categories.showRepeatable and not categories.showSeasonal then
                  primary = "showNormal"
                end
                record.categories = {}
                if primary then record.categories[primary] = true end
                if categories.showRepeatable then record.categories.showRepeatable = true end
                if categories.showSeasonal then record.categories.showSeasonal = true end
              end
            end,
          })
        end, true)
    end,
  })
end

--- Return completion with immediate event overrides for Forever's lagging quest APIs.
---@param id number Quest ID.
---@return boolean complete
local function isComplete(id)
  if completed[id] then return true end
  if not completedLookup then
    local ids = C_QuestLog.GetAllCompletedQuestIDs()
    if ids then
      local lookup = {}
      for _, questID in ipairs(ids) do
        lookup[questID] = true
      end
      -- Publish only a complete lookup; closing the map can cancel this pass.
      completedLookup = lookup
    end
  end
  if completedLookup then return completedLookup[id] == true end
  return C_QuestLog.IsQuestFlaggedCompleted(id)
end

--- Return current quest-log membership without resurrecting an abandoned quest.
---@param id number Quest ID.
---@return boolean active
local function isActive(id)
  if removed[id] then return false end
  return accepted[id] or C_QuestLog.IsOnQuest(id)
end

--- Test whether any referenced quest is active or completed.
---@param ids table|nil Quest IDs.
---@return boolean blocked
local function anyTaken(ids)
  for _, id in ipairs(ids or {}) do
    if isComplete(id) or isActive(id) then return true end
  end
  return false
end

--- Read a skill directly by ID without expanding headers or scanning unrelated skills.
---@param player table Per-pass player cache.
---@param id number Skill ID.
---@return table|nil info Native skill data.
local function playerSkill(player, id)
  if player.skills[id] == nil then player.skills[id] = C_SkillInfo.GetSkillLineInfoByID(id) or false end
  return player.skills[id] or nil
end

--- Verify alternative profession-rank gates from the native learned skill cap.
---@param ranks table Required profession/rank pairs.
---@param player table Per-pass player cache.
---@return boolean satisfied
local function rankRequirements(ranks, player)
  local positive, positiveSatisfied = false, false
  for _, requirement in ipairs(ranks) do
    local info = playerSkill(player, requirement[1])
    local rank = requirement[2]
    local cap = PROFESSION_RANK_CAPS[math.abs(rank)]
    assert(cap, "Unsupported quest profession rank: " .. tostring(rank))
    if rank < 0 then
      if info and info.maxRank == cap then return false end
    else
      positive = true
      if info and info.maxRank >= cap then positiveSatisfied = true end
    end
  end
  return not positive or positiveSatisfied
end

--- Verify specialization spells, including profession IDs meaning "not specialized yet".
---@param id number Profession or specialization ID.
---@param player table Per-pass player cache.
---@return boolean satisfied
local function specializationRequirement(id, player)
  local enums = library.Enum
  for name, professionID in pairs(enums.professionKeys) do
    if id == professionID then
      if not playerSkill(player, id) then return false end
      for specialization, spellID in pairs(enums.specializationKeys) do
        if specialization:sub(1, #name + 1) == name .. "_" and C_SpellBook.IsSpellKnown(spellID) then
          return false
        end
      end
      return true
    end
  end
  return C_SpellBook.IsSpellKnown(id)
end

--- Evaluate current eligibility using Questie's prerequisite semantics and native player APIs.
---@param record table Indexed quest.
---@param player table Snapshot of level, race/class masks, and skills.
---@return boolean available
local function eligible(record, player)
  local id = record.id
  if record.excluded or isComplete(id) or isActive(id) then return false end
  if record.categories and record.categories.showSeasonal then
    local holiday = record.holidaySort or record.zoneOrSort
    -- Gossip can establish availability for an unnamed seasonal event, but
    -- must not bypass the calendar window of a known holiday.
    if not player.holidays[holiday]
      and not (holiday == library.Enum.sortKeys.SEASONAL and offered[id]) then return false end
  end
  if player.level < record.requiredLevel or (record.requiredMaxLevel > 0
    and player.level > record.requiredMaxLevel) then return false end
  if record.requiredRaces > 0 and not hasBit(record.requiredRaces, player.race) then return false end
  if record.requiredClasses > 0 and not hasBit(record.requiredClasses, player.class) then return false end
  local single = record.preQuestSingle
  if single and #single > 0 then
    local satisfied = record.availableStartingWith > 0
      and (isActive(record.availableStartingWith) or isComplete(record.availableStartingWith))
    for _, prerequisite in ipairs(single) do
      if isComplete(prerequisite) then satisfied = true; break end
    end
    if not satisfied then return false end
  else
    for _, prerequisite in ipairs(record.preQuestGroup or {}) do
      local satisfied = isComplete(math.abs(prerequisite))
      -- Positive group prerequisites can be replaced by a completed exclusive alternative.
      if not satisfied and prerequisite > 0 then
        local alternatives = records[prerequisite] and records[prerequisite].exclusiveTo
        for _, alternative in ipairs(alternatives or {}) do
          if isComplete(alternative) then satisfied = true; break end
        end
      end
      if not satisfied then return false end
    end
  end
  if anyTaken(record.exclusiveTo) then return false end
  if record.parentQuest > 0 and not isActive(record.parentQuest) then return false end
  if record.nextQuestInChain > 0 and anyTaken({ record.nextQuestInChain }) then return false end
  if record.breadcrumbForQuestId > 0 and anyTaken({ record.breadcrumbForQuestId }) then return false end
  for _, breadcrumb in ipairs(record.breadcrumbs or {}) do
    if isActive(breadcrumb) then return false end
  end
  if record.disabledByQuest > 0 and isActive(record.disabledByQuest) then return false end
  if record.availableUntilCompleted > 0 and isComplete(record.availableUntilCompleted) then return false end
  if record.availableStartingWith > 0 and not anyTaken({ record.availableStartingWith }) then return false end
  local skill = record.requiredSkill
  if skill and skill[1] > 0 then
    local info = playerSkill(player, skill[1])
    if not info or info.rank < skill[2] then return false end
  end
  for _, requirement in ipairs({ { record.requiredMinRep, true }, { record.requiredMaxRep, false } }) do
    local rep = requirement[1]
    if rep and rep[1] > 0 then
      local faction = C_Reputation.GetFactionDataByID(rep[1])
      if not faction then return false end
      if requirement[2] and faction.currentStanding < rep[2] then return false end
      if not requirement[2] and faction.currentStanding >= rep[2] then return false end
    end
  end
  local spell = record.requiredSpell
  if spell ~= 0 then
    local known = C_SpellBook.IsSpellKnown(math.abs(spell))
    if (spell > 0 and not known) or (spell < 0 and known) then return false end
  end
  if record.requiredSpecialization > 0 and not specializationRequirement(record.requiredSpecialization, player) then
    return false
  end
  if record.requiredRanks and not rankRequirements(record.requiredRanks, player) then return false end
  return true
end

--- Check category and character-hidden filters without relaxing quest eligibility.
---@param record table Indexed quest.
---@return boolean visible
local function passesFilters(record)
  local s = settings()
  if db.char.quests.hidden[record.id] and not s.showHidden then return false end
  for key in pairs(record.categories) do
    if not s[key] then return false end
  end
  return true
end

--- Cancel a hover cloud and release only its native spawn-ring pins.
function module:ClearSpawnPins()
  local job = self.spawnJob
  self.spawnJob, self.spawnOwner, self.spawnGroup = nil, nil, nil
  if job then job:Cancel() end
  if provider and provider:GetMap() then provider:GetMap():RemoveAllPinsByTemplate(SPAWN_TEMPLATE) end
end

--- Remove only this provider's pins, leaving all native and other-addon pins intact.
function module:ClearPins()
  self:ClearSpawnPins()
  if provider and provider:GetMap() then provider:GetMap():RemoveAllPinsByTemplate(PIN_TEMPLATE) end
  wipe(pins)
  self.displayMapID = nil
end

--- Stop pending work, discarding an incomplete index but retaining a finished one.
function module:CancelWork()
  -- Map closure must not cancel independent nameplate-objective refreshes.
  if self.refreshJob then self.refreshJob:Cancel() end
  if self.indexJob then self.indexJob:Cancel() end
  self:ClearSpawnPins()
  self.indexJob, self.refreshJob, self.refreshStarted = nil, nil, nil
  self.indexProcessed, self.indexTotal = nil, nil
  if loading then loading:Hide() end
  if self.indexing then
    self.indexing = false
    records, byMap, spawnCache = nil, nil, nil
  end
end

--- Update a module-owned native spinner from existing work, without polling.
function module:UpdateLoading()
  local map = provider and provider:GetMap()
  -- Keep the first-load indicator through rendering, but avoid flashing it
  -- for ordinary cached updates that finish within a few frames.
  local busy = self.indexing or (self.refreshJob
    and ((loading and loading:IsShown()) or GetTime() - self.refreshStarted >= 0.2))
  if not busy or not map or not map:IsShown() then
    if loading then loading:Hide() end
    return
  end
  if not loading then
    local toggle = map.SidePanelToggle
    -- Share the footer's parent so the clipped map viewport cannot hide the indicator.
    loading = CreateFrame("Frame", nil, toggle:GetParent(), "LoadingSpinnerTemplate")
    loading:Hide()
    -- The spinner graphics are child frames; its parent-level text also needs to sit above the map.
    loading:SetFrameLevel(toggle:GetFrameLevel() + 1)
    loading:SetSize(24, 24)
    loading:SetPoint("RIGHT", toggle, "LEFT", -8, 0)
    loading.Text = loading:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    loading.Text:SetPoint("RIGHT", loading, "LEFT", -6, 0)
  end
  local text = "Updating Quest Starts..."
  if self.indexing then
    text = "Loading Quest Starts..."
    if self.indexTotal and self.indexTotal > 0 then
      text = ("Indexing Quest Starts: %d%%"):format(math.floor(100 * self.indexProcessed / self.indexTotal))
    end
  end
  loading.Text:SetText(text)
  loading:Show()
end

--- Run explicit continuations in budgeted Scheduler slices and expose errors explicitly.
---@param work function Setup action returning nested steps.
---@param done function Completion callback.
---@param afterCombat boolean|nil Defer native map-pin acquisition during combat.
---@return table job Cancellable work handle.
local function scheduleWork(work, done, afterCombat)
  -- Keep native calls on the timer's normal Lua stack. A coroutine boundary can
  -- turn a blocked operation into an opaque protected 'resume()' error in Forever.
  local stack = { sequenceSteps({ work }) }
  local job, run = {}, nil
  --- Cancel whichever queued slice or combat wait currently owns this logical job.
  function job:Cancel()
    self.cancelled = true
    if self.pending then self.pending:Cancel(); self.pending = nil end
  end
  --- Resume heavy work through the shared FIFO, never directly from a combat event.
  local function enqueue()
    if not job.cancelled then job.pending = queue:Enqueue(run, { initialDelay = 0.01 }) end
  end
  --- Wait independently so paused map rendering cannot block objective-nameplate updates.
  local function waitForCombat()
    job.pending = queue:After(enqueue, { afterCombat = true })
  end
  --- Execute one time slice without coroutines or replaying partially finished work.
  ---@return string|nil result Scheduler continuation or completion.
  run = function()
    local sliceStart = debugprofilestop()
    repeat
      if job.cancelled then return end
      -- MapCanvas acquisition configures protected mouse passthrough, even for hover rings.
      if afterCombat and InCombatLockdown() then waitForCombat(); return end
      local ok, child = pcall(stack[#stack])
      if not ok then
        module.error = "Quest data could not be processed: " .. tostring(child)
        module:ClearPins()
        module:CancelWork()
        prn(module.error)
        module:Refresh()
        notifyOptions()
        return
      end
      if type(child) == "function" then stack[#stack + 1] = child
      elseif child == nil then stack[#stack] = nil
      else assert(child == false, "Quest work returned an invalid continuation") end
      if #stack == 0 then break end
      -- Cheap work uses the full time budget rather than an item-count cap.
      if debugprofilestop() - sliceStart >= BUDGET_MS then
        module:UpdateLoading()
        return "continue"
      end
    until false
    job.pending = nil
    done()
    module:UpdateLoading()
  end
  -- The module coalesces requests itself. A keyed job would absorb a follow-up
  -- enqueued by done() before the Scheduler has released the finishing job's key.
  if afterCombat and InCombatLockdown() then waitForCombat() else enqueue() end
  return job
end

--- Detect protected values before inspecting quest or unit information.
---@param value any Native API value.
---@return boolean restricted
local function restricted(value)
  return issecretvalue and issecretvalue(value) or false
end

--- Cache objective definitions in Questie's native quest-log ordering.
---@param id number Quest ID.
---@return table|nil definitions Nil when the database lacks this quest.
local function questObjectiveDefinitions(id)
  if objectiveDefinitions[id] then return objectiveDefinitions[id] end
  local data = library.Quest.GetAll(id, { "objectives", "triggerEnd" })
  if not data then return end
  local raw, definitions, first = data[1], {}, library.ObjectiveFirst or {}
  assert(raw == nil or type(raw) == "table", "QuestieDB has invalid objective definitions for quest " .. id)
  raw = raw or {}
  --- Retain non-mob placeholders so native progress rows stay aligned.
  ---@param definition table Objective descriptor.
  ---@param hint string|nil Objective-first correction key.
  local function append(definition, hint)
    if hint and first[hint] and first[hint][id] then table.insert(definitions, 1, definition)
    else definitions[#definitions + 1] = definition end
  end
  for index, kind in ipairs({ "monster", "object", "item" }) do
    for _, objective in ipairs(raw[index] or {}) do
      local hint = kind == "object" and "objectObjectiveFirst" or (kind == "item" and "itemObjectiveFirst" or nil)
      append({ type = kind, id = objective[1], icon = objective[3] }, hint)
    end
  end
  if raw[4] then append({ type = "reputation" }) end
  for _, objective in ipairs(raw[5] or {}) do
    append({ type = "killcredit", ids = objective[1], icon = objective[4] }, "killCreditObjectiveFirst")
  end
  for _, objective in ipairs(raw[6] or {}) do append({ type = "spell" }, "spellObjectiveFirst") end
  if data[2] then append({ type = "event" }, "eventObjectiveFirst") end
  objectiveDefinitions[id] = definitions
  return definitions
end

--- Determine completion from native objective progress without guessing missing data.
---@param objective table Native quest-log objective.
---@return boolean|nil incomplete Nil when progress is not available.
local function objectiveIncomplete(objective)
  if not restricted(objective.finished) and objective.finished == true then return false end
  local count, required = objective.numFulfilled, objective.numRequired
  if not restricted(count) and not restricted(required)
    and type(count) == "number" and type(required) == "number" and required > 0 then
    return count < required
  end
  if not restricted(objective.finished) and type(objective.finished) == "boolean" then
    return not objective.finished
  end
end

--- Release an owned marker without relying on a removed unit's GUID.
---@param unit string Nameplate unit token.
local function releaseNameplate(unit)
  local frame = nameplateFrames[unit]
  if not frame then return end
  nameplateFrames[unit] = nil
  frame:Hide()
  frame:ClearAllPoints()
  frame.Icon:ClearAllPoints()
  frame:SetParent(nil)
  nameplatePool[#nameplatePool + 1] = frame
end

--- Update one visible enemy using only the cached NPC-objective lookup.
---@param unit string Nameplate unit token.
local function updateNameplate(unit)
  if IsInInstance() then releaseNameplate(unit); return end
  local guid = UnitGUID(unit)
  if restricted(guid) or type(guid) ~= "string" then releaseNameplate(unit); return end
  local kind, id = guid:match("^([^-]+)%-[^-]+%-[^-]+%-[^-]+%-[^-]+%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then releaseNameplate(unit); return end
  local attackable, enemy = UnitCanAttack("player", unit), UnitIsEnemy("player", unit)
  if restricted(attackable) or restricted(enemy) or not (attackable or enemy) then
    releaseNameplate(unit); return
  end
  local objective = nameplateObjectives[tonumber(id)]
  if not objective then releaseNameplate(unit); return end
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate or plate:IsForbidden() then releaseNameplate(unit); return end
  local host = plate.UnitFrame or plate
  if host:IsForbidden() then releaseNameplate(unit); return end
  local raidTarget = host.RaidTargetFrame
  if not raidTarget or raidTarget:IsForbidden() then releaseNameplate(unit); return end
  local classification = UnitClassification(unit)
  local elite = not restricted(classification)
    and (classification == "elite" or classification == "rareelite" or classification == "worldboss")
  local classificationFrame = elite and host.ClassificationFrame
  if classificationFrame and classificationFrame:IsForbidden() then classificationFrame = nil end
  local frame = nameplateFrames[unit] or table.remove(nameplatePool)
  if not frame then
    frame = CreateFrame("Frame")
    frame.Icon = frame:CreateTexture(nil, "OVERLAY")
  end
  nameplateFrames[unit] = frame
  frame:SetParent(host)
  frame:SetFrameLevel(math.max(0, raidTarget:GetFrameLevel() - 1))
  frame:ClearAllPoints()
  local offsetX, offsetY = objective == "loot" and 0 or -2, objective == "loot" and 2 or 0
  -- Keep the native marker's size, but leave the elite classification artwork unobscured.
  if classificationFrame then
    frame:SetSize(raidTarget:GetSize())
    frame:SetPoint("RIGHT", classificationFrame, "LEFT", offsetX, offsetY)
  else
    -- Follow native bounds without inheriting the raid marker's hidden state.
    frame:SetAllPoints(raidTarget)
    frame:SetPoint("TOPLEFT", raidTarget, "TOPLEFT", offsetX, offsetY)
    frame:SetPoint("BOTTOMRIGHT", raidTarget, "BOTTOMRIGHT", offsetX, offsetY)
  end
  frame.Icon:ClearAllPoints()
  frame.Icon:SetAllPoints(frame)
  if frame.kind ~= objective then
    frame.Icon:SetTexture(objective == "kill" and "Interface\\Cursor\\Attack"
      or "Interface\\GossipFrame\\VendorGossipIcon")
    frame.Icon:SetTexCoord(0, 1, 0, 1)
    frame.kind = objective
  end
  frame:Show()
end

--- Stop objective work and detach every module-owned nameplate marker.
function module:ClearNameplates()
  if self.nameplateJob then self.nameplateJob:Cancel() end
  self.nameplateJob, self.nameplateAgain, self.nameplatesActive, self.nameplateStatus = nil, false, false, nil
  for unit in pairs(nameplateFrames) do releaseNameplate(unit) end
  wipe(nameplateUnits)
  nameplateObjectives = {}
end

--- Coalesce active-quest updates and publish a budgeted NPC lookup independently of map pins.
function module:RequestNameplateRefresh()
  if not self.nameplatesActive then return end
  -- Questie also suppresses Forever instance markers, where unit/plate data can be restricted.
  if IsInInstance() then
    if self.nameplateJob then self.nameplateJob:Cancel(); self.nameplateJob = nil end
    for unit in pairs(nameplateFrames) do releaseNameplate(unit) end
    nameplateObjectives = {}
    return
  end
  if self.nameplateJob then self.nameplateAgain = true; return end
  self.nameplateAgain = false
  --- Index only unfinished objectives in the player's current quest log.
  ---@return function step Quest lookup and visible-marker update sequence.
  local function work()
    local lookup, pending = {}, nil
    local index, count = 0, C_QuestLog.GetNumQuestLogEntries()
    --- Read the next quest-log entry before resolving its objective definitions.
    ---@return function|boolean|nil child Quest iterator or continuation state.
    local function logStep()
      index = index + 1
      if index > count then return end
      local info = C_QuestLog.GetInfo(index)
      if not info or restricted(info.isHeader) or restricted(info.questID)
        or restricted(info.isComplete) or restricted(info.isFailed) then
        pending = pending or "Quest nameplates are waiting for accessible quest-log data."
      elseif not info.isHeader and type(info.questID) == "number" and info.questID > 0
        and not info.isFailed and info.isComplete ~= true and info.isComplete ~= 1
        and info.isComplete ~= -1 and not removed[info.questID]
        and not (completed[info.questID] and not accepted[info.questID]) then
        local id = info.questID
        local definitions, objectives
        return sequenceSteps({
          --- Fetch cached database definitions separately from native progress.
          function() definitions = questObjectiveDefinitions(id) end,
          --- Read the current native snapshot.
          function() objectives = C_QuestLog.GetQuestObjectives(id) end,
          --- Validate progress before visiting individual objectives.
          ---@return function|nil step Objective iterator.
          function()
            if not definitions then
              pending = pending or ("QuestieDB is missing objective data for quest " .. id .. ".")
              return
            elseif not objectives or (#objectives == 0 and #definitions > 0) then
              pending = pending or ("Quest nameplates are waiting for objective data for quest " .. id .. ".")
              return
            end
            return eachStep(objectives,
              --- Resolve only unfinished kill/loot sources, retaining native row order.
              ---@param objective table Native progress.
              ---@param objectiveIndex number Native row index.
              ---@return function|nil step Source iterator.
              function(objective, objectiveIndex)
                local definition = definitions[objectiveIndex]
                if not definition and not restricted(objective.type)
                  and (objective.type == "monster" or objective.type == "item") then
                  pending = pending or ("QuestieDB is missing objective definitions for quest " .. id .. ".")
                elseif definition and (definition.type == "monster" or definition.type == "killcredit"
                  or definition.type == "item") then
                  local expectedType = definition.type == "item" and "item" or "monster"
                  local incomplete = objectiveIncomplete(objective)
                  if restricted(objective.type) or objective.type ~= expectedType or incomplete == nil then
                    pending = pending or ("Quest nameplates cannot match objective data for quest " .. id .. ".")
                  elseif incomplete then
                    local marker = definition.type == "item" and "loot" or "kill"
                    -- QuestieDB's icon overrides use Questie's 1=kill and 2=loot.
                    -- Other overrides denote talk/interact/etc., not kill or loot targets.
                    if definition.icon and definition.icon ~= 0 then
                      marker = definition.icon == 1 and "kill" or (definition.icon == 2 and "loot" or nil)
                    end
                    if marker then
                      local ids
                      if definition.type == "item" then
                        if not objectiveDrops[definition.id] then
                          objectiveDrops[definition.id] = library.Item.npcDrops(definition.id) or {}
                        end
                        ids = objectiveDrops[definition.id]
                      else ids = definition.ids or { definition.id } end
                      return eachStep(ids,
                        --- Retain Questie's first applicable unfinished objective.
                        ---@param npcID number Creature ID.
                        function(npcID)
                          if not lookup[npcID] then lookup[npcID] = marker end
                        end, true)
                    end
                  end
                end
              end, true)
          end,
        })
      end
      return false
    end
    return sequenceSteps({
      --- Build the complete accepted-quest lookup before publishing it.
      ---@return function step Quest-log iterator.
      function() return logStep end,
      --- Publish the lookup and explain any unavailable native data.
      function()
        nameplateObjectives = lookup
        if pending ~= module.nameplateStatus then
          module.nameplateStatus = pending
          if pending then prn(pending) end
          notifyOptions()
        end
      end,
      --- Discover plates already visible when the feature was enabled.
      ---@return function step Native plate iterator.
      function()
        return eachStep(C_NamePlate.GetNamePlates(),
          --- Record accessible unit tokens without mutating native frames.
          ---@param plate Frame Native nameplate.
          function(plate)
            if not plate:IsForbidden() then
              local unit = plate.namePlateUnitToken
              if not restricted(unit) and type(unit) == "string" then nameplateUnits[unit] = true end
            end
          end, true)
      end,
      --- Snapshot event-owned tokens before a pass that can span frames.
      ---@return function step Cached marker update iterator.
      function()
        local units = {}
        for unit in pairs(nameplateUnits) do units[#units + 1] = unit end
        return eachStep(units, updateNameplate, true)
      end,
    })
  end
  --- Apply a single follow-up if quest state changed while the snapshot was being built.
  local function done()
    module.nameplateJob = nil
    if module.nameplateAgain then module:RequestNameplateRefresh() end
  end
  self.nameplateJob = scheduleWork(work, done)
end

--- Mark a newly visible nameplate without querying QuestieDB.
---@param _ string Event name.
---@param unit string Nameplate unit token.
function module:OnNameplateAdded(_, unit)
  if not self.nameplatesActive then return end
  nameplateUnits[unit] = true
  updateNameplate(unit)
end

--- Release a recycled nameplate even when its unit identity is no longer available.
---@param _ string Event name.
---@param unit string Removed nameplate unit token.
function module:OnNameplateRemoved(_, unit)
  nameplateUnits[unit] = nil
  releaseNameplate(unit)
end

--- Draw cached starter locations for a hovered pin in cancellable, budgeted slices.
---@param pin table Hovered quest pin.
function module:ShowSpawnPins(pin)
  if self.spawnOwner == pin and self.spawnGroup == pin.group then return end
  self:ClearSpawnPins()
  local map, group = pin:GetMap(), pin.group
  if not map or not group or not provider or map ~= provider:GetMap() or not map:IsShown()
    or not self:IsEnabled() or not settings().showAvailable or self:GetUnavailableReason() then return end
  local mapID = map:GetMapID()
  self.spawnOwner, self.spawnGroup = pin, group
  --- Deduplicate shared quests before drawing, and respect exploration filters.
  ---@return function step Coordinate collection and drawing sequence.
  local function work()
    local points, seen = {}, {}
    return sequenceSteps({
      --- Collect the visible union before allocating any rings.
      ---@return function step Hovered-quest iterator.
      function()
        return eachStep(group.quests,
          --- Use only the hovered quests' cached coordinates.
          ---@param quest table Quest record.
          ---@return function step Coordinate iterator.
          function(quest)
            local starts = byMap[mapID] and byMap[mapID][quest.id]
            return eachStep(starts and starts.spawnPoints or {},
              --- Filter and deduplicate one possible starter coordinate.
              ---@param point table Normalized coordinates.
              function(point)
                if not seen[point.key] then
                  seen[point.key] = true
                  local areas = not settings().showUnexplored
                    and C_MapExplorationInfo.GetExploredAreaIDsAtPosition(mapID, CreateVector2D(point.x, point.y))
                  if settings().showUnexplored or (areas and #areas > 0) then points[#points + 1] = point end
                end
              end, true)
          end, true)
      end,
      --- Draw the completed visible union in budgeted native pin operations.
      ---@return function|nil step Ring iterator, unless only one location exists.
      function()
        group.spawnCount = #points
        -- A ring on a single fixed starter adds no useful location information.
        if #points > 1 then
          return eachStep(points,
            --- Allocate one noninteractive native ring.
            ---@param point table Normalized coordinates.
            function(point) map:AcquirePin(SPAWN_TEMPLATE, point) end, true)
        end
      end,
    })
  end
  --- Refresh the count without restarting an unchanged hovered cloud.
  local function done()
    module.spawnJob = nil
    if module.spawnOwner == pin and module.spawnGroup == group and GameTooltip:IsOwned(pin) then
      pin:OnMouseEnter()
    end
  end
  --- Start budgeted drawing after a continuous hover, without holding the render FIFO.
  local function begin()
    module.spawnJob = scheduleWork(work, done, true)
  end
  self.spawnJob = queue:After(begin, { initialDelay = 0.2 })
end

--- Build the static per-zone index on first use, never on frequent quest-log updates.
function module:StartIndex()
  library = _G.LibQuestieDB
  self.indexing = true
  self.indexProcessed, self.indexTotal = 0, nil
  --- Decode each quest once, splitting dense spawn lists as well as the full quest pass.
  ---@return function step Metadata initialization and quest index sequence.
  local function build()
    local support = library.Support.Get("ZoneDB")
    assert(support and support.private, "QuestieDB is missing Forever zone data.")
    support = support.private
    zones = {
      maps = supportTable(support.areaIdToUiMapId),
      mapOverride = supportTable(support.areaIdToUiMapIdOverride),
      parents = supportTable(support.subZoneToParentZone),
      parentOverride = supportTable(support.subZoneToParentZoneOverride),
      dungeons = support.dungeons,
      resolved = {},
      mapInfo = {},
    }
    assert(type(zones.dungeons) == "table", "QuestieDB is missing dungeon data.")
    zones.dungeonAreas = {}
    return sequenceSteps({
      --- Cache dungeon aliases before resolving any starter coordinates.
      ---@return function step Dungeon iterator.
      function()
        return eachStep(zones.dungeons,
          --- Share one dungeon descriptor across its area aliases.
          ---@param dungeon table Dungeon metadata.
          ---@param area number Area ID.
          ---@return function step Alias iterator.
          function(dungeon, area)
            zones.dungeonAreas[area] = dungeon
            return eachStep(dungeon[2] or {},
              --- Resolve an alternate area to the same dungeon.
              ---@param alias number Area ID.
              function(alias) zones.dungeonAreas[alias] = dungeon end, true)
          end)
      end,
      --- Start a fresh per-zone index after metadata is ready.
      ---@return function step Quest iterator.
      function()
        records, byMap, spawnCache = {}, {}, { Npc = {}, Object = {}, positions = {} }
        starterNames = { Npc = {}, Object = {}, Item = {} }
        local xpSupport = library.Support.Get("QuestXP")
        module.baseXP = xpSupport and xpSupport.db
        local ids = library.Quest.GetAllIds()
        module.indexTotal = #ids
        return eachStep(ids,
          --- Finish one quest's spawn work before reporting indexing progress.
          ---@param id number Quest ID.
          ---@param position number Quest index.
          ---@return function step Quest and progress sequence.
          function(id, position)
            return sequenceSteps({
              --- Read and expand the quest's starters once.
              ---@return function|nil step Starter iterator.
              function() return indexQuest(id) end,
              --- Count only fully indexed quests.
              function() module.indexProcessed = position end,
            })
          end, true)
      end,
    })
  end
  --- Release temporary entity copies and draw the latest requested zone.
  local function done()
    module.indexing = false
    module.indexJob = nil
    spawnCache = nil
    module:RequestRefresh()
  end
  self.indexJob = scheduleWork(build, done)
  self:UpdateLoading()
end

--- Reconcile pins for the viewed zone; aggregate colocated quests into one native pin.
---@param map table Owning map.
---@param mapID number Displayed map.
---@return function step Completion, grouping, and native pin reconciliation sequence.
local function drawZone(map, mapID)
  local _, _, raceID = UnitRace("player")
  local _, _, classID = UnitClass("player")
  local raceMask = library.Enum.raceMaskById[raceID]
  assert(raceMask, "QuestieDB does not recognize this character's race.")
  local player = { level = UnitLevel("player"), race = raceMask, class = 2 ^ (classID - 1), skills = {} }
  local groups = {}
  return sequenceSteps({
    --- Prepare calendar gating before testing seasonal quests.
    ---@return function|nil step Calendar iterator, unless cached.
    function() return activeHolidaySteps(player) end,
    --- Build completion state in slices before eligibility reads it.
    ---@return function|nil step Completion lookup iterator.
    function()
      if completedLookup then return end
      local ids = C_QuestLog.GetAllCompletedQuestIDs()
      if not ids then return end
      local lookup = {}
      return sequenceSteps({
        --- Copy native completion IDs without publishing partial state.
        ---@return function step Completion ID iterator.
        function()
          return eachStep(ids,
            --- Record a completed quest.
            ---@param id number Quest ID.
            function(id) lookup[id] = true end, true)
        end,
        --- Publish only after all completion IDs are copied.
        function() completedLookup = lookup end,
      })
    end,
    --- Group visible starts while preserving current eligibility rules.
    ---@return function step Zone quest iterator.
    function()
      return eachStep(byMap[mapID] or {},
        --- Check one quest before visiting its spaced starter pins.
        ---@param points table Starter coordinates.
        ---@param id number Quest ID.
        ---@return function|nil step Visible coordinate iterator.
        function(points, id)
          local record = records[id]
          if passesFilters(record) and eligible(record, player) then
            return eachStep(points,
              --- Add an explored coordinate to its colocated quest group.
              ---@param point table Normalized starter.
              function(point)
                local exploredAreas = not settings().showUnexplored
                  and C_MapExplorationInfo.GetExploredAreaIDsAtPosition(mapID, CreateVector2D(point.x, point.y))
                local explored = settings().showUnexplored or (exploredAreas and #exploredAreas > 0)
                if explored then
                  local group = groups[point.key]
                  if not group then
                    group = { x = point.x, y = point.y, quests = {} }
                    groups[point.key] = group
                  end
                  group.quests[#group.quests + 1] = record
                end
              end, true)
          end
        end)
    end,
    -- Keep unchanged native frames across quest-log churn. Only changed groups
    -- touch the pin pool, which also keeps a hovered tooltip from flickering.
    --- Release only native frames that are no longer in the visible union.
    ---@return function step Existing pin iterator.
    function()
      return eachStep(pins,
        --- Remove one obsolete frame.
        ---@param pin Frame Owned pin.
        ---@param key string Coordinate key.
        function(pin, key)
          if not groups[key] then map:RemovePin(pin); pins[key] = nil end
        end)
    end,
    --- Reuse unchanged frames and acquire only new visible groups.
    ---@return function step Visible group iterator.
    function()
      return eachStep(groups,
        --- Reconcile one colocated quest pin.
        ---@param group table Visible quests and coordinates.
        ---@param key string Coordinate key.
        function(group, key)
          table.sort(group.quests,
            --- Keep shared-pin tooltips and hide menus ordered by localized quest name.
            ---@param a table Quest record.
            ---@param b table Quest record.
            ---@return boolean before
            function(a, b) return (a.name or tostring(a.id)) < (b.name or tostring(b.id)) end)
          local ids = {}
          group.spawnCount = byMap[mapID][group.quests[1].id].spawnCount
          for _, quest in ipairs(group.quests) do ids[#ids + 1] = tostring(quest.id) end
          group.signature = table.concat(ids, ":")
          local pin = pins[key]
          if not pin then pins[key] = map:AcquirePin(PIN_TEMPLATE, group)
          elseif pin.group.signature ~= group.signature then
            pin:OnAcquired(group)
            if GameTooltip:IsOwned(pin) then pin:OnMouseEnter() end
          end
        end)
    end,
  })
end

--- Coalesce updates, cancel obsolete zone work, and do nothing while the map is closed.
function module:RequestRefresh()
  if not self:IsEnabled() or not settings().showAvailable or self:GetUnavailableReason()
    or not provider or not provider:GetMap():IsShown() then return end
  local map = provider:GetMap()
  local mapID = map:GetMapID()
  local info = C_Map.GetMapInfo(mapID)
  if not info or info.mapType == Enum.UIMapType.World or info.mapType == Enum.UIMapType.Continent
    or info.mapType == Enum.UIMapType.Cosmic then
    self:CancelWork()
    self:ClearPins()
    return
  end
  if self.displayMapID ~= mapID then self:ClearPins(); self.displayMapID = mapID end
  if self.refreshJob and self.refreshMapID ~= mapID then
    self.refreshJob:Cancel()
    self.refreshJob = nil
    self:ClearPins()
  end
  if self.indexing then return end
  if not records then self:StartIndex(); return end
  -- An event arriving mid-pass requests one follow-up, rather than continually
  -- cancelling work and starving a busy quest log of a completed render.
  if self.refreshJob then self.refreshAgain = true; return end
  self.refreshMapID, self.refreshAgain = mapID, false
  --- Build and publish only the viewed zone.
  ---@return function step Zone reconciliation sequence.
  local function work() return drawZone(map, mapID) end
  --- Re-run once if quest state changed during the pass.
  local function done()
    module.refreshJob, module.refreshStarted = nil, nil
    if module.refreshAgain then module:RequestRefresh() end
  end
  self.refreshStarted = GetTime()
  self.refreshJob = scheduleWork(work, done, true)
  self:UpdateLoading()
end

--- Hide one quest for this character and immediately refresh Options and map pins.
---@param id number Quest ID.
---@param name string Quest title.
function module:HideQuest(id, name)
  if not self:IsEnabled() or not settings().altClickHide then return end
  db.char.quests.hidden[id] = name or ("Quest " .. id)
  self:ClearPins()
  notifyOptions()
  self:RequestRefresh()
end

--- Unhide one quest, or all quests, without changing other character/profile settings.
---@param id number|nil Quest ID; nil clears the list.
function module:UnhideQuest(id)
  if id then db.char.quests.hidden[id] = nil else wipe(db.char.quests.hidden) end
  notifyOptions()
  self:ClearPins()
  self:RequestRefresh()
end

--- Toggle a quest's hidden state only while the Alt-click gesture is enabled.
---@param id number Quest ID.
---@param name string|nil Quest title.
function module:ToggleQuestHidden(id, name)
  if not self:IsEnabled() or not settings().altClickHide then return end
  if db.char.quests.hidden[id] then self:UnhideQuest(id) else self:HideQuest(id, name) end
end

--- Compare native or Lua-created waypoints without relying on Lua-only vector mixins.
---@param left table|nil First waypoint.
---@param right table|nil Second waypoint.
---@return boolean equal Same map and coordinates.
local function sameWaypoint(left, right)
  if not left or not right or left.uiMapID ~= right.uiMapID then return false end
  local x, y = left.position:GetXY()
  local otherX, otherY = right.position:GetXY()
  -- Native vector round trips can round Lua coordinates to single precision.
  return math.abs(x - otherX) <= 1e-7 and math.abs(y - otherY) <= 1e-7
end

--- Track a quest starter using Blizzard's user waypoint, remembering what we replace.
---@param pin table Clicked pin.
function module:TrackPin(pin)
  local mapID = pin:GetMap():GetMapID()
  if not C_Map.CanSetUserWaypointOnMap(mapID) then
    prn("A quest-start waypoint cannot be placed on this map.")
    return
  end
  if self.waypoint then
    local current = C_Map.GetUserWaypoint()
    if not sameWaypoint(current, self.waypoint) or not C_SuperTrack.IsSuperTrackingUserWaypoint() then
      -- A new user destination becomes the rollback target for a later click.
      self.waypoint, self.previousWaypoint, self.previousTracking = nil, nil, nil
    end
  end
  if not self.waypoint then
    self.previousWaypoint = C_Map.GetUserWaypoint()
    local kind = C_SuperTrack.GetHighestPrioritySuperTrackingType()
    local types = Enum.SuperTrackingType
    self.previousTracking = { kind = kind }
    if kind == types.Quest then self.previousTracking.id = C_SuperTrack.GetSuperTrackedQuestID()
    elseif kind == types.MapPin then
      self.previousTracking.type, self.previousTracking.id = C_SuperTrack.GetSuperTrackedMapPin()
    elseif kind == types.Content then
      self.previousTracking.type, self.previousTracking.id = C_SuperTrack.GetSuperTrackedContent()
    elseif kind == types.Vignette then self.previousTracking.id = C_SuperTrack.GetSuperTrackedVignette()
    elseif kind ~= nil and kind ~= types.UserWaypoint and kind ~= types.Corpse then
      prn("Quest-start tracking cannot replace the current native tracking type.")
      self.previousTracking, self.previousWaypoint = nil, nil
      return
    end
  end
  self.waypoint = UiMapPoint.CreateFromCoordinates(mapID, pin.group.x, pin.group.y)
  C_Map.SetUserWaypoint(self.waypoint)
  C_SuperTrack.SetSuperTrackedUserWaypoint(true)
end

--- Restore a replaced waypoint only if the user has not since changed it.
function module:RestoreWaypoint()
  if not self.waypoint then return end
  local current = C_Map.GetUserWaypoint()
  if sameWaypoint(current, self.waypoint) then
    local wasTracking = C_SuperTrack.IsSuperTrackingUserWaypoint()
    if self.previousWaypoint then C_Map.SetUserWaypoint(self.previousWaypoint) else C_Map.ClearUserWaypoint() end
    if wasTracking then
      C_SuperTrack.SetSuperTrackedUserWaypoint(false)
      local previous, types = self.previousTracking, Enum.SuperTrackingType
      if previous.kind == types.UserWaypoint and self.previousWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
      elseif previous.kind == types.Quest then C_SuperTrack.SetSuperTrackedQuestID(previous.id)
      elseif previous.kind == types.MapPin then C_SuperTrack.SetSuperTrackedMapPin(previous.type, previous.id)
      elseif previous.kind == types.Content then C_SuperTrack.SetSuperTrackedContent(previous.type, previous.id)
      elseif previous.kind == types.Vignette then C_SuperTrack.SetSuperTrackedVignette(previous.id) end
    end
  end
  self.waypoint, self.previousWaypoint, self.previousTracking = nil, nil, nil
end

--- Format a quest with native localized data and difficulty colors when available.
---@param quest table Cached quest record.
---@return string text
---@return number r
---@return number g
---@return number b
local function tooltipQuestText(quest)
  local name = C_QuestLog.GetTitleForQuestID(quest.id) or quest.name or ("Quest " .. quest.id)
  local level = C_QuestLog.GetQuestDifficultyLevel and C_QuestLog.GetQuestDifficultyLevel(quest.id)
  if not level or level <= 0 then level = quest.questLevel end
  if level and level > 0 then
    local color = GetQuestDifficultyColor(level)
    return ("[%d] %s"):format(level, name), color.r, color.g, color.b
  end
  return name, 1, 0.82, 0
end

--- Format the quest row's right-hand reward and type column.
---@param quest table Cached quest record.
---@param expanded boolean Whether Shift details are requested.
---@return string text
local function tooltipQuestSummary(quest, expanded)
  local parts = {}
  if expanded then
    local xp = GetQuestLogRewardXP and GetQuestLogRewardXP(quest.id)
    if xp and xp > 0 then parts[#parts + 1] = ("%d XP"):format(xp)
    else
      local base = module.baseXP and module.baseXP[quest.id]
      -- Base XP excludes character-level scaling and temporary bonuses.
      if base and base[2] > 0 then parts[#parts + 1] = ("Base XP: %d"):format(base[2]) end
    end
    local money = GetQuestLogRewardMoney and GetQuestLogRewardMoney(quest.id)
    if money and money > 0 then parts[#parts + 1] = GetMoneyString(money, true) end
  end
  local tag = C_QuestLog.GetQuestTagInfo(quest.id)
  local category = tag and tag.tagName
  if not category and not quest.categories.showNormal then
    for _, filter in ipairs(module.filters) do
      if quest.categories[filter.key] then category = filter.name; break end
    end
  end
  if category then parts[#parts + 1] = "(" .. category .. ")" end
  return table.concat(parts, "  ")
end

--- Append indented quest metadata without scanning the database.
---@param quest table Cached quest record.
local function addQuestDetails(quest)
  --- Add a wrapped detail below its quest, with muted metadata colors by default.
  ---@param text string Detail text.
  ---@param r number|nil Red.
  ---@param g number|nil Green.
  ---@param b number|nil Blue.
  local function detail(text, r, g, b)
    GameTooltip:AddLine("    " .. text, r or 0.7, g or 0.7, b or 0.7, true)
  end
  local dungeon = zones.dungeonAreas[quest.zoneOrSort]
  if dungeon then detail("Instance: " .. dungeon[1]) end
  if quest.requiredLevel and quest.requiredLevel > 0 then
    detail("Minimum level: " .. quest.requiredLevel)
  end
  if quest.requiredMaxLevel and quest.requiredMaxLevel > 0 then
    detail("Maximum level: " .. quest.requiredMaxLevel)
  end
  local skill = quest.requiredSkill
  if skill and skill[1] > 0 then
    local info = C_SkillInfo.GetSkillLineInfoByID(skill[1])
    detail(("Requires %s (%d)"):format(info and info.name or ("Skill " .. skill[1]), skill[2]))
  end
  local ranks = {}
  for _, requirement in ipairs(quest.requiredRanks or {}) do
    local info = C_SkillInfo.GetSkillLineInfoByID(requirement[1])
    local cap = PROFESSION_RANK_CAPS[math.abs(requirement[2])]
    assert(cap, "Unsupported quest profession rank: " .. tostring(requirement[2]))
    local text = ("%s %s %d"):format(info and info.name or ("Skill " .. requirement[1]),
      requirement[2] > 0 and ">=" or "~=", cap)
    if requirement[2] > 0 then ranks[#ranks + 1] = text
    else detail("Requires profession cap: " .. text) end
  end
  if #ranks > 0 then
    detail("Requires profession cap: " .. table.concat(ranks, " or "))
  end
  if quest.requiredSpecialization and quest.requiredSpecialization > 0 then
    local id = quest.requiredSpecialization
    local profession = C_SkillInfo.GetSkillLineInfoByID(id)
    local spell = not profession and C_Spell.GetSpellInfo(id)
    local text = profession and ("Requires no specialization: " .. profession.name)
      or ("Requires specialization: " .. (spell and spell.name or ("Spell " .. id)))
    detail(text)
  end
  if quest.requiredSpell and quest.requiredSpell ~= 0 then
    local id = math.abs(quest.requiredSpell)
    local spell = C_Spell.GetSpellInfo(id)
    detail((quest.requiredSpell > 0 and "Requires spell: " or "Must not know: ")
      .. (spell and spell.name or ("Spell " .. id)))
  end
  for _, requirement in ipairs({ { quest.requiredMinRep, ">=" }, { quest.requiredMaxRep, "<" } }) do
    local rep = requirement[1]
    if rep and rep[1] > 0 then
      local faction = C_Reputation.GetFactionDataByID(rep[1])
      detail(("Requires reputation: %s %s %d"):format(
        faction and faction.name or ("Faction " .. rep[1]), requirement[2], rep[2]))
    end
  end
  for _, text in ipairs(quest.objectivesText or {}) do
    detail(text, 0.86, 0.86, 0.86)
  end
  for _, rep in ipairs(quest.reputationReward or {}) do
    local faction = C_Reputation.GetFactionDataByID(rep[1])
    -- Forever's database stores reputation points; bonuses remain character-dependent.
    detail(("Base reputation: %s %+.0f"):format(
      faction and faction.name or ("Faction " .. rep[1]), rep[2]), 0.4, 0.7, 1)
  end
  for _, chain in ipairs({
    { "Breadcrumbs", quest.breadcrumbs or {} },
    { "Leads to", quest.breadcrumbForQuestId > 0 and { quest.breadcrumbForQuestId } or {} },
    { "Next in chain", quest.nextQuestInChain and quest.nextQuestInChain > 0 and { quest.nextQuestInChain } or {} },
  }) do
    if #chain[2] > 0 then detail(chain[1] .. ":") end
    for _, id in ipairs(chain[2]) do
      local text, r, g, b = tooltipQuestText(records[id] or { id = id })
      detail("  " .. text, r, g, b)
    end
  end
end

--- Create the native pin mixin only after Blizzard's MapCanvas has loaded.
local function createPinMixin()
  local spawn = CreateFromMixins(MapCanvasPinMixin)
  _G.SlackHacksQuestSpawnPinMixin = spawn
  --- Keep native spawn rings non-interactive and scaled consistently with quest pins.
  function spawn:OnLoad()
    self:SetScalingLimits(1, 1, 1)
    self:UseFrameLevelType("PIN_FRAME_LEVEL_QUEST_OFFER")
  end
  --- Position a pooled ring using the database's normalized map coordinates.
  ---@param point table Spawn coordinates.
  function spawn:OnAcquired(point)
    self:SetPosition(point.x, point.y)
  end
  local pin = CreateFromMixins(MapCanvasPinMixin)
  _G.SlackHacksQuestPinMixin = pin
  --- Initialize native map scaling, frame levels, and hover event dispatch.
  function pin:OnLoad()
    self:SetScalingLimits(1, 1, 1)
    self:UseFrameLevelType("PIN_FRAME_LEVEL_QUEST_OFFER")
    self:SetScript("OnEvent", self.OnEvent)
  end
  --- Bind this pooled pin to the current group of quest starts.
  ---@param group table Coordinates and available quests.
  function pin:OnAcquired(group)
    if module.spawnOwner == self then module:ClearSpawnPins() end
    self.group = group
    local repeatable = group.quests[1].categories.showRepeatable
    self.Texture:SetAtlas(repeatable and "QuestDaily" or "QuestNormal")
    self:SetPosition(group.x, group.y)
  end
  --- Supply a localized display name to native map/gamepad navigation.
  ---@return string name
  function pin:GetDisplayName()
    local quest = self.group.quests[1]
    return quest.name or ("Quest " .. quest.id)
  end
  --- Drop references and native tags when a pin is recycled.
  function pin:OnReleased()
    if module.spawnOwner == self then module:ClearSpawnPins() end
    self:UnregisterEvent("MODIFIER_STATE_CHANGED")
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
    self.group = nil
    MapCanvasPinMixin.OnReleased(self)
  end
  --- Show difficulty-colored quests, starter details, and enabled click actions.
  function pin:OnMouseEnter()
    module:ShowSpawnPins(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    -- Observe modifier changes only while hovered, not throughout normal gameplay.
    self:RegisterEvent("MODIFIER_STATE_CHANGED")
    local quests, shown, breadcrumbs = self.group.quests, {}, 0
    local expanded = IsShiftKeyDown()
    local giver
    for index, kind in ipairs({ "Npc", "Object", "Item" }) do
      local starters = quests[1].startedBy[index]
      local id = starters and starters[1]
      if id then
        local cache = starterNames[kind]
        if cache[id] == nil then cache[id] = library[kind].name(id) or false end
        giver = cache[id] or nil
        break
      end
    end
    local heading = giver or "Available Quests"
    if expanded then GameTooltip:SetText(heading, 0.2, 1, 0.2)
    else GameTooltip:AddDoubleLine(heading, "(Hold Shift)", 0.2, 1, 0.2, 0.43, 0.43, 0.43) end
    for _, quest in ipairs(quests) do
      local name, r, g, b = tooltipQuestText(quest)
      if #quests > 1 and quest.categories.showRepeatable then name = name .. " (Repeatable)" end
      if not shown[name] then
        if expanded and next(shown) then GameTooltip:AddLine(" ") end
        GameTooltip:AddDoubleLine("  " .. name, tooltipQuestSummary(quest, expanded), r, g, b, 1, 1, 0)
        shown[name] = true
        if db.char.quests.hidden[quest.id] then GameTooltip:AddLine("    Hidden quest", 0.6, 0.6, 0.6) end
        if expanded then addQuestDetails(quest) end
      end
      if quest.breadcrumbForQuestId > 0 then breadcrumbs = breadcrumbs + 1 end
    end
    if breadcrumbs > 0 then
      GameTooltip:AddLine(breadcrumbs == #quests and "    Breadcrumb quest" or "    Includes a breadcrumb quest",
        0.62, 0.62, 0.62)
    end
    if self.group.spawnCount and self.group.spawnCount > 1 then
      GameTooltip:AddLine(("    %d possible spawn locations"):format(self.group.spawnCount), 0.8, 0.8, 0.8)
    end
    if settings().enablePinTracking or settings().altClickHide then GameTooltip:AddLine(" ") end
    if settings().enablePinTracking then GameTooltip:AddLine("Click to track this quest start.", 0.7, 0.7, 0.7) end
    if settings().altClickHide then
      local hint = #quests > 1 and "Alt-click to hide or unhide a quest."
        or (db.char.quests.hidden[quests[1].id] and "Alt-click to unhide a quest." or "Alt-click to hide a quest.")
      GameTooltip:AddLine(hint, 0.7, 0.7, 0.7)
    end
    GameTooltip:Show()
  end
  --- Hide this pin's tooltip and cancel its temporary spawn rings.
  function pin:OnMouseLeave()
    if module.spawnOwner == self then module:ClearSpawnPins() end
    self:UnregisterEvent("MODIFIER_STATE_CHANGED")
    if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
  end
  --- Update only this hovered tooltip when Shift is pressed or released.
  ---@param event string Native event name.
  ---@param key string Changed modifier.
  function pin:OnEvent(event, key)
    if event == "MODIFIER_STATE_CHANGED" and (key == "LSHIFT" or key == "RSHIFT")
      and GameTooltip:IsOwned(self) then self:OnMouseEnter() end
  end
  --- Toggle visibility before tracking; shared pins offer a native quest-selection menu.
  ---@param button string Mouse button.
  function pin:OnMouseClickAction(button)
    if button ~= "LeftButton" or not module:IsEnabled() then return end
    if IsAltKeyDown() and settings().altClickHide then
      local quests = self.group.quests
      if #quests == 1 then module:ToggleQuestHidden(quests[1].id, quests[1].name)
      else
        MenuUtil.CreateContextMenu(self,
          --- Offer the appropriate hide or unhide action for each quest at this starter.
          ---@param _ table Menu owner.
          ---@param root table Menu description.
          function(_, root)
            root:CreateTitle("Quest Visibility")
            for _, quest in ipairs(quests) do
              local id, name = quest.id, quest.name
              local action = db.char.quests.hidden[id] and "Unhide: " or "Hide: "
              root:CreateButton(action .. (name or tostring(id)),
                --- Toggle only the quest selected from the shared-pin menu.
                function() module:ToggleQuestHidden(id, name) end)
            end
          end)
      end
    elseif settings().enablePinTracking then module:TrackPin(self) end
  end
end

--- Attach a removable native map provider; no permanent frame hooks or OnUpdate.
function module:AttachMap()
  if provider or not WorldMapFrame then return end
  createPinMixin()
  provider = CreateFromMixins(MapCanvasDataProviderMixin)
  --- Ask the module to redraw on native map refreshes and map changes.
  function provider:RefreshAllData() module:RequestRefresh() end
  --- Refresh on open, when player state may have changed while hidden.
  function provider:OnShow()
    completedLookup, holidayCache = nil, nil
    C_Calendar.OpenCalendar()
    module:RequestRefresh()
  end
  --- Stop work and hide pins when the map closes.
  function provider:OnHide() module:CancelWork(); module:ClearPins(); wipe(offered) end
  --- Release only this provider's data.
  function provider:RemoveAllData() module:ClearPins() end
  WorldMapFrame:AddDataProvider(provider)
  if WorldMapFrame:IsShown() then provider:OnShow() end
end

--- Reconcile a newly loaded Questie conflict or attach the native map when it loads.
---@param _ string Event name.
---@param name string Loaded addon name.
function module:OnAddonLoaded(_, name)
  if name == "Questie" then
    self:Refresh()
    notifyOptions()
  elseif name == "Blizzard_WorldMap" then
    self:AttachMap()
  end
end

--- Build the map's native tracking menu only while this feature is enabled.
---@param _ table Menu owner.
---@param root table Menu description.
local function mapFilters(_, root)
  if not module:IsEnabled() or module:GetUnavailableReason() then return end
  root:CreateDivider()
  root:CreateTitle("SlackHacks Quests")
  root:CreateCheckbox("Quest Start",
    --- Return whether this profile requests available quest pins.
    ---@return boolean selected
    function() return settings().showAvailable end,
    --- Toggle rendering without disabling the independent Quests module.
    function() module:SetOption("showAvailable", not settings().showAvailable) end)
  for _, option in ipairs(module.filters) do
    local key = option.key
    local checkbox = root:CreateCheckbox(option.name,
      --- Return the active profile's filter value.
      ---@return boolean selected
      function() return settings()[key] end,
      --- Toggle a filter through the module's settings lifecycle.
      function() module:SetOption(key, not settings()[key]) end)
    checkbox:SetEnabled(settings().showAvailable)
  end
  root:CreateCheckbox("Show Hidden Quests",
    --- Read the visibility override also exposed in Options.
    ---@return boolean selected
    function() return settings().showHidden end,
    --- Toggle hidden-pin visibility without changing the saved hidden list.
    function() module:SetOption("showHidden", not settings().showHidden) end):SetEnabled(settings().showAvailable)
end

--- Apply saved module state after profile changes without modifying hidden character quests.
function module:SyncProfile()
  self:CancelWork()
  self:ClearPins()
  self:RestoreWaypoint()
  if isForever() and settings().enabled then
    if self:IsEnabled() then self:Refresh() else self:Enable() end
  else self:Disable() end
end

--- Persist and apply the module's master switch.
---@param enabled boolean New value.
function module:SetEnabled(enabled)
  if enabled then self.error = nil end
  settings().enabled = enabled
  self:SyncProfile()
end

--- Persist a quest preference and reconcile providers, markers, subscriptions, and owned waypoints.
---@param key string Preference key.
---@param value boolean New value.
function module:SetOption(key, value)
  settings()[key] = value
  if self:IsEnabled() then self:Refresh() end
  notifyOptions()
end

--- Reconcile independently enabled map pins and nameplate objectives with owned subscriptions.
function module:Refresh()
  self:UnregisterAllEvents()
  self:CancelWork()
  if not settings().enablePinTracking then self:RestoreWaypoint() end
  if not self.menuRegistered and not self:GetUnavailableReason() then
    self.menuRegistered = true
    Menu.ModifyMenu("MENU_WORLD_MAP_TRACKING", mapFilters)
  end
  local usable = not self:GetUnavailableReason()
  local mapEnabled = settings().showAvailable and usable
  local nameplatesEnabled = settings().showNameplateObjectives and usable
  if not nameplatesEnabled then self:ClearNameplates() end
  if not mapEnabled then
    self:ClearPins()
    self:RestoreWaypoint()
    if provider then WorldMapFrame:RemoveDataProvider(provider); provider = nil end
  end
  if not mapEnabled and not nameplatesEnabled then resetSession(); return end
  library = _G.LibQuestieDB
  for _, event in ipairs({ "QUEST_LOG_UPDATE", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN",
    "PLAYER_ENTERING_WORLD" }) do
    self:RegisterEvent(event, "OnQuestStateChanged")
  end
  self:RegisterEvent("ADDON_LOADED", "OnAddonLoaded")
  if nameplatesEnabled then
    self.nameplatesActive = true
    self:RegisterEvent("NAME_PLATE_UNIT_ADDED", "OnNameplateAdded")
    self:RegisterEvent("NAME_PLATE_UNIT_REMOVED", "OnNameplateRemoved")
    self:RequestNameplateRefresh()
  end
  if mapEnabled then
    for _, event in ipairs({ "PLAYER_LEVEL_UP", "UPDATE_FACTION", "SKILL_LINES_CHANGED",
      "LEARNED_SPELL_IN_SKILL_LINE", "CALENDAR_UPDATE_EVENT_LIST", "GOSSIP_SHOW" }) do
      self:RegisterEvent(event, "OnQuestStateChanged")
    end
    if WorldMapFrame then self:AttachMap() end
    self:RequestRefresh()
  end
end

--- Record immediate quest transitions before requesting a coalesced zone refresh.
---@param event string Event name.
---@param first number|nil Quest/log ID.
---@param second number|nil Accepted quest ID.
function module:OnQuestStateChanged(event, first, second)
  if event == "PLAYER_ENTERING_WORLD" then completedLookup = nil end
  if event == "CALENDAR_UPDATE_EVENT_LIST" then holidayCache = nil; wipe(offered) end
  if event == "GOSSIP_SHOW" then
    for _, quest in ipairs(C_GossipInfo.GetAvailableQuests()) do offered[quest.questID] = true end
  end
  if event == "QUEST_ACCEPTED" then
    local id = second or first
    accepted[id], removed[id] = true, nil
    offered[id] = nil
  elseif event == "QUEST_REMOVED" then
    accepted[first], removed[first] = nil, true
  elseif event == "QUEST_TURNED_IN" then
    completed[first], accepted[first] = true, nil
    offered[first] = nil
  end
  self:RequestRefresh()
  if event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED"
    or event == "QUEST_TURNED_IN" or event == "PLAYER_ENTERING_WORLD" then
    self:RequestNameplateRefresh()
  end
end

--- Keep this new feature opt-in and bind profile callbacks before AceAddon enables modules.
function module:OnInitialize()
  for _, event in ipairs({ "OnProfileChanged", "OnProfileCopied", "OnProfileReset", "OnDatabaseReset" }) do
    db.RegisterCallback(self, event, "SyncProfile")
  end
  self:SetEnabledState(isForever() and settings().enabled)
end

--- Begin observing and rendering only this enabled module's features.
function module:OnEnable()
  self:Refresh()
end

--- Roll back subscriptions, pending work, pins, nameplate markers, providers, and owned waypoints.
function module:OnDisable()
  self:UnregisterAllEvents()
  resetSession()
  self:CancelWork()
  self:ClearNameplates()
  self:ClearPins()
  self:RestoreWaypoint()
  if provider then WorldMapFrame:RemoveDataProvider(provider); provider = nil end
end
