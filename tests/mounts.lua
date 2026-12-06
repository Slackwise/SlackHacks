-- Run with Lua 5.1 from the addon root: lua tests/mounts.lua

local state = {
  enabled = false, combat = false, mounted = false, vehicle = false, flyable = false, swimming = false,
  instanceType = "none", difficulty = 0, grouped = false, raid = false, hour = 12,
  flagged = false, warmode = false, weather = 0, spec = 1, equipment = 10, outfit = 20,
  target = false, targetPlayer = true, auras = {}, units = {}, messages = {},
}
local module = {}
SlackHacks = setmetatable({ db = { char = { mounts = { enabled = false, defaults = {}, situations = {} } } } },
  { __index = _G })
SlackHacks.Self = SlackHacks

--- Returns the mocked AceAddon module.
---@param name string Module name.
---@return table module
function SlackHacks:NewModule(name) assert(name == "Mounts"); return module end
--- Enables the mocked module.
function module:Enable() state.enabled = true end
--- Disables the mocked module.
function module:Disable() state.enabled = false end
--- Reads the mocked module state.
---@return boolean enabled
function module:IsEnabled() return state.enabled end
--- Sets the initial mocked module state.
---@param enabled boolean Enabled state.
function module:SetEnabledState(enabled) state.enabled = enabled end
--- Records user-facing errors.
---@param message string Error message.
function SlackHacks.prn(message) state.messages[#state.messages + 1] = message end
RED_FONT_COLOR = {
  --- Wraps a warning in the mocked red chat color.
  ---@param _ table Color object.
  ---@param message string Warning text.
  ---@return string colored Colored warning.
  WrapTextInColorCode = function(_, message) return "|cffff0000" .. message .. "|r" end,
}
--- Reads the mocked flight availability.
---@return boolean flyable
function SlackHacks.isActuallyFlyableArea() return state.flyable end
--- Reads the mocked combat state.
---@return boolean combat
function InCombatLockdown() return state.combat end
--- Reads the mocked mounted state.
---@return boolean mounted
function IsMounted() return state.mounted end
--- Reads the mocked vehicle state.
---@return boolean vehicle
function UnitUsingVehicle() return state.vehicle end
--- Records dismounting.
function Dismount() state.dismounted = true end
--- Records leaving a vehicle.
function VehicleExit() state.exited = true end
--- Reads the mocked swimming state.
---@return boolean swimming
function IsSwimming() return state.swimming end
--- Reads the mocked instance.
---@return string, string, number name, type, difficulty
function GetInstanceInfo() return "Instance", state.instanceType, state.difficulty end
--- Reads the mocked server hour.
---@return number hour
function GetGameTime() return state.hour end
--- Reads the mocked group state.
---@return boolean grouped
function IsInGroup() return state.grouped end
--- Reads the mocked raid state.
---@return boolean raid
function IsInRaid() return state.raid end
--- Counts mocked group members.
---@return number count
function GetNumGroupMembers() return #state.units end
--- Counts mocked party members.
---@return number count
function GetNumSubgroupMembers() return state.groupCount or #state.units end
--- Looks up a mocked group member.
---@param unit string Unit token.
---@return table|nil member
local function groupMember(unit)
  local index = tonumber(unit:match("%d+"))
  return index and state.units[index]
end
--- Checks mocked unit existence.
---@param unit string Unit token.
---@return boolean exists
function UnitExists(unit) return unit == "target" and state.target or groupMember(unit) ~= nil end
--- Checks the mocked player's unit token.
---@param unit string Unit token.
---@return boolean same
function UnitIsUnit(unit) local member = groupMember(unit); return member and member.player or false end
--- Checks whether the target is a player.
---@return boolean player
function UnitIsPlayer() return state.targetPlayer end
--- Checks the mocked player's guild membership.
---@return boolean guild
function IsInGuild() return state.inGuild end
--- Checks a mocked group member's guild membership.
---@param unit string Unit token.
---@return boolean guild
function UnitIsInMyGuild(unit) local member = groupMember(unit); return member and member.guild or false end
--- Reads the mocked PvP flag.
---@return boolean flagged
function UnitIsPVP() return state.flagged end
--- Reads the mocked active specialization.
---@return number index
function GetSpecialization() return state.spec end
--- Counts mocked specializations.
---@return number count
function GetNumSpecializations() return 2 end
--- Returns a mocked specialization.
---@param index number Specialization index.
---@return number, string id, name
function GetSpecializationInfo(index) return index + 100, "Spec " .. index end
--- Marks a test sentinel as a restricted client value.
---@param value any Value to inspect.
---@return boolean secret
function issecretvalue(value) return value == "SECRET" end

local mounts = {
  [1] = { name = "Horse", spell = 101, usable = true, collected = true, favorite = true, mountType = 230 },
  [2] = { name = "Dragon", spell = 102, usable = true, collected = true, favorite = true, mountType = 424 },
  [280] = { name = "Mammoth", spell = 61425, usable = true, collected = true },
  [460] = { name = "Yak", spell = 103, usable = true, collected = true },
  [1039] = { name = "Brutosaur", spell = 104, usable = true, collected = true },
  [2237] = { name = "Packmaster", spell = 105, usable = true, collected = true },
  [2265] = { name = "Gilded Brutosaur", spell = 106, usable = true, collected = true },
  [2948] = { name = "Golden Cataclysm", spell = 107, usable = true, collected = true, mountType = 436 },
  [9999] = { name = "Uncollected", spell = 108, usable = true, collected = false, favorite = true, mountType = 248 },
}
C_MountJournal = {
  --- Lists mock mount journal IDs.
  ---@return table ids
  GetMountIDs = function() return { 1, 2, 280, 460, 1039, 2237, 2265, 2948, 9999 } end,
  --- Returns mock mount journal information.
  ---@param id number Mount ID.
  ---@return string|nil, number|nil, nil, boolean, boolean, nil, boolean|nil, nil, nil, boolean, boolean
  GetMountInfoByID = function(id)
    local mount = mounts[id]
    if not mount then return nil end
    return mount.name, mount.spell, nil, false, mount.usable, nil, mount.favorite, nil, nil, mount.hidden, mount.collected
  end,
  --- Returns the mocked mount's journal type.
  ---@param id number Mount ID.
  ---@return nil, nil, nil, nil, number|nil type
  GetMountInfoExtraByID = function(id) return nil, nil, nil, nil, mounts[id].mountType end,
  --- Checks mock location-specific mount usability.
  ---@param id number Mount ID.
  ---@param checkIndoors boolean Whether indoors is checked.
  ---@return boolean usable
  GetMountUsabilityByID = function(id, checkIndoors)
    assert(checkIndoors)
    return mounts[id].usable and not state.blocked
  end,
  --- Finds a mount for a mocked aura spell.
  ---@param spell number Spell ID.
  ---@return number|nil id
  GetMountFromSpell = function(spell)
    for id, mount in pairs(mounts) do if mount.spell == spell then return id end end
  end,
  --- Records a summon.
  ---@param id number Mount ID.
  SummonByID = function(id) state.summoned = id end,
}
C_UnitAuras = {
  --- Returns a mock target aura.
  ---@param _ string Target unit.
  ---@param index number Aura index.
  ---@return table|nil aura
  GetAuraDataByIndex = function(_, index) return state.auras[index] end,
}
C_Secrets = {
  --- Reports whether a mock aura index is inaccessible.
  ---@param _ string Target unit.
  ---@param index number Aura index.
  ---@return boolean secret
  ShouldUnitAuraIndexBeSecret = function(_, index) return state.secretIndex == index end,
}
C_PvP = {
  --- Reads the mocked active War Mode state.
  ---@return boolean active
  IsWarModeActive = function() return state.warmode end,
}
Enum = { WeatherType = { Clear = 0, Rain = 1, Snow = 2, Sandstorm = 3 } }
C_Weather = {
  --- Returns the mocked weather.
  ---@return table weather
  GetCurrentWeather = function() return { type = state.weather } end,
}
C_EquipmentSet = {
  --- Lists the mocked equipment sets.
  ---@return table ids
  GetEquipmentSetIDs = function() return { 10, 11 } end,
  --- Returns the mocked equipment set and equipped state.
  ---@param id number Set ID.
  ---@return string, nil, number, boolean name, icon, id, equipped
  GetEquipmentSetInfo = function(id)
    if id ~= 10 and id ~= 11 then return nil end
    return "Set " .. id, nil, id, state.equipment == id
  end,
}
C_TransmogOutfitInfo = {
  --- Returns the mocked active outfit.
  ---@return number id
  GetActiveOutfitID = function() return state.outfit end,
  --- Lists the mocked outfits.
  ---@return table outfits
  GetOutfitsInfo = function()
    return state.outfitDeleted and {} or { { outfitID = 20, name = "Outfit" } }
  end,
}
assert(loadfile("Mounts.lua"))()
local settings = SlackHacks.db.char.mounts
module:OnInitialize()
assert(not module:IsEnabled())
module:SetEnabled(true)
assert(settings.enabled and module:IsEnabled())

local search = module:GetMounts("repair", "a")
assert(search[280] and search[460] and search[2237] and search[1039] and search[2948])
assert(not search[1] and not search[2265] and not search[9999])
assert(module:GetMounts("mail", "GILDED")[2265])

local first = { name = "First", mountID = 1, conditions = { flight = { flyable = true } } }
local second = { name = "Second", mountID = 2, conditions = { swimming = true } }
settings.situations = { first, second }
settings.defaults.ground, settings.defaults.flying, settings.defaults.swimming = 1, 2, 460
settings.defaults.repair = 280
state.flyable, state.swimming = true, true
assert(module:FindGeneralMount() == 1)
mounts[1].usable = false
assert(module:FindGeneralMount() == 2)
state.swimming = false
assert(module:FindGeneralMount() == 2)
mounts[1].usable, state.swimming = true, true
state.target = false
module:Summon("target")
assert(state.summoned == 1)
for _, item in ipairs({ { "repair", 280 }, { "transmog", 460 }, { "mail", 2265 }, { "auction", 1039 } }) do
  settings.defaults[item[1]] = item[2]
  module:Summon(item[1])
  assert(state.summoned == item[2])
end
local randomService = math.random
--- Selects the last eligible service mount to make fallback checks deterministic.
---@param count number Number of candidates.
---@return number index
math.random = function(count) return count end
for _, item in ipairs({ { "repair", 2948 }, { "transmog", 2237 }, { "mail", 2948 }, { "auction", 2265 } }) do
  settings.defaults[item[1]] = nil
  module:Summon(item[1])
  assert(state.summoned == item[2])
end
settings.defaults.repair, mounts[280].usable = 280, false
module:Summon("repair")
assert(state.summoned == 2948)
settings.defaults.mail, mounts[2948].collected = 280, false
module:Summon("mail")
assert(state.summoned == 2265)
mounts[2265].hidden, state.summoned = true, nil
module:Summon("mail")
assert(not state.summoned and state.messages[#state.messages]:find("no usable mail mount", 1, true))
math.random = randomService
mounts[280].usable, mounts[2948].collected, mounts[2265].hidden = true, true, nil
settings.defaults.repair, settings.defaults.mail = 280, nil

local c = {
  flight = { flyable = true }, swimming = true, location = { dungeon = true },
  group = { party = true, allGuild = true },
  pvp = { warmode = true }, weather = { rain = true }, time = { morning = true },
  specializations = { [101] = true }, equipment = { [10] = true }, outfits = { [20] = true },
}
state.flyable, state.swimming, state.instanceType, state.difficulty = true, true, "party", 8
state.grouped, state.inGuild = true, true
state.units = { { guild = true } }
state.warmode, state.weather, state.hour = true, 1, 6
assert(module:MatchesSituation({ conditions = c }))
state.hour = 12; assert(not module:MatchesSituation({ conditions = c })); state.hour = 6
c.difficulty = { [8] = true }
state.difficulty = 23; assert(module:MatchesSituation({ conditions = c }))
state.difficulty = "SECRET"; assert(module:MatchesSituation({ conditions = c })); state.difficulty = 8
c.difficulty = nil
state.outfit = 21; assert(not module:MatchesSituation({ conditions = c })); state.outfit = 20
state.units[2] = { guild = false }
assert(not module:MatchesSituation({ conditions = c }))
c.group.allGuild = nil; assert(module:MatchesSituation({ conditions = c }))
c.group.allGuild = true
state.groupCount = 3
assert(not module:MatchesSituation({ conditions = c }))
state.groupCount = nil
state.units[2].guild = true
c.friendMode, c.friends = "selected", { ["wow:old-friend"] = true }
assert(module:MatchesSituation({ conditions = c }))
c.friendMode, c.friends = nil, nil
local guildOnly = { conditions = { group = { allGuild = true } } }
assert(module:MatchesSituation(guildOnly))
state.inGuild = false; assert(not module:MatchesSituation(guildOnly)); state.inGuild = true
state.grouped = false; assert(not module:MatchesSituation(guildOnly)); state.grouped = true
state.raid = true
state.units = { { player = true, guild = true }, { guild = true }, { guild = true } }
assert(module:MatchesSituation(guildOnly))
assert(module:MatchesSituation({ conditions = { group = { raid = true, allGuild = true } } }))
assert(not module:MatchesSituation({ conditions = { group = { party = true, allGuild = true } } }))
state.units[3].guild = false
assert(not module:MatchesSituation(guildOnly))
state.units[3].guild, state.units[2].player = true, "SECRET"
assert(not module:MatchesSituation(guildOnly))
state.raid, state.units = false, { { guild = true }, { guild = true } }
assert(module:MatchesSituation({ conditions = { location = { delve = true } } }) == false)
state.instanceType, state.difficulty = "scenario", 208
assert(module:MatchesSituation({ conditions = { location = { delve = true } } }))
state.difficulty = "SECRET"
assert(not module:MatchesSituation({ conditions = { location = { delve = true } } }))
for _, item in ipairs({
  { "raid", "raid" }, { "arena", "arena" }, { "pvp", "battleground" },
}) do
  state.instanceType = item[1]
  assert(module:MatchesSituation({ conditions = { location = { [item[2]] = true } } }))
  assert(not module:MatchesSituation({ conditions = { location = { dungeon = true } } }))
end
state.equipment = 11
assert(not module:MatchesSituation({ conditions = { equipment = { [10] = true } } }))
state.equipment = 10
local originalSituations = settings.situations
local missingSituation = { name = "Deleted gear", mountID = 1, conditions = { equipment = { [99] = true } } }
settings.situations = { missingSituation, { name = "Fallback", mountID = 2, conditions = {} } }
local messages = #state.messages
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages + 1)
assert(state.messages[#state.messages]:find("|cffff0000", 1, true)
  and state.messages[#state.messages]:find("Deleted gear", 1, true)
  and state.messages[#state.messages]:find("equipment set ID(s) 99", 1, true))
missingSituation.conditions.equipment[10] = true
messages = #state.messages
module:Summon("general")
assert(state.summoned == 1 and #state.messages == messages)
state.equipment = 11
missingSituation.conditions.equipment = { [10] = true }
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages)
state.equipment = 10
missingSituation.conditions = { outfits = { [20] = true } }
state.outfitDeleted, state.outfit = true, 20
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages + 1)
assert(state.messages[#state.messages]:find("transmog outfit ID(s) 20", 1, true))
messages = #state.messages
state.outfitDeleted = false
state.outfit = 21
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages)
missingSituation.conditions.outfits[99] = true
state.outfit = 20
module:Summon("general")
assert(state.summoned == 1 and #state.messages == messages)
missingSituation.conditions = { equipment = { [10] = true, [99] = true }, outfits = { [20] = true } }
state.outfitDeleted, state.outfit = true, 21
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages + 1)
assert(not state.messages[#state.messages]:find("equipment set", 1, true))
messages = #state.messages
missingSituation.conditions = { equipment = { [99] = true }, outfits = { [20] = true } }
state.outfitDeleted, state.outfit = true, 21
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages + 1)
assert(state.messages[#state.messages]:find("equipment set ID(s) 99 and transmog outfit ID(s) 20", 1, true))
messages = #state.messages
local outfitsAPI = C_TransmogOutfitInfo.GetOutfitsInfo
C_TransmogOutfitInfo.GetOutfitsInfo = nil
missingSituation.conditions.equipment = nil
module:Summon("general")
assert(state.summoned == 2 and #state.messages == messages)
C_TransmogOutfitInfo.GetOutfitsInfo = outfitsAPI
missingSituation.conditions = { equipment = { [99] = true } }
settings.situations = { missingSituation }
local swimmingDefault = settings.defaults.swimming
settings.defaults.swimming = nil
module:Summon("general")
assert(state.summoned == 0 and #state.messages == messages + 1)
settings.defaults.swimming = swimmingDefault
state.outfitDeleted, state.outfit = false, 20
settings.situations = originalSituations
state.spec = 2
assert(not module:MatchesSituation({ conditions = { specializations = { [101] = true } } }))
state.spec = 1
state.warmode, state.flagged = false, false
assert(not module:MatchesSituation({ conditions = { pvp = { flagged = true, warmode = true } } }))
state.flagged = true
assert(module:MatchesSituation({ conditions = { pvp = { flagged = true } } }))
state.flagged, state.warmode = false, true
for _, item in ipairs({ { 5, "night" }, { 6, "morning" }, { 12, "midday" }, { 18, "evening" }, { 21, "night" } }) do
  state.hour = item[1]
  assert(module:MatchesSituation({ conditions = { time = { [item[2]] = true } } }))
end
local weatherAPI = C_Weather
C_Weather = nil
assert(not module:MatchesSituation({ conditions = { weather = { clear = true } } }))
C_Weather = weatherAPI
state.weather = nil
assert(module:MatchesSituation({ conditions = { weather = { clear = true } } }))
state.weather = 1
state.flyable = "SECRET"
assert(not module:MatchesSituation({ conditions = { flight = { flyable = true } } }))
state.swimming = "SECRET"
assert(not module:MatchesSituation({ conditions = { swimming = true } }))
state.flyable, state.swimming = true, true

state.target, state.targetPlayer = true, true
state.auras = { { spellId = 999 }, { spellId = 102 } }
state.secretIndex = 1
assert(module:FindTargetMount() == 2)
state.secretIndex, state.targetPlayer = nil, false
assert(module:FindTargetMount() == nil)
state.targetPlayer = true
settings.situations = {}
state.swimming, state.flyable = false, false
assert(module:FindGeneralMount() == 1)
state.flyable = true
assert(module:FindGeneralMount() == 2)
state.swimming = true
assert(module:FindGeneralMount() == 460)
state.flyable = false
assert(module:FindGeneralMount() == 460)
state.flyable = true
mounts[460].usable = false
assert(module:FindGeneralMount() == nil)
module:Summon("general")
assert(state.summoned == 0)
mounts[460].usable = true
state.swimming = "SECRET"
assert(module:FindGeneralMount() == nil)
state.swimming, state.flyable = false, "SECRET"
assert(module:FindGeneralMount() == nil)
state.swimming, state.flyable = true, true
state.summoned = nil
module:Summon("target")
assert(state.summoned == 2)
state.target = false
module:Summon("general")
assert(state.summoned == 460)
module:Summon("target")
assert(state.summoned == 460)
settings.defaults.swimming = nil
module:Summon("general")
assert(state.summoned == 0)
module:Summon("target")
assert(state.summoned == 0)
state.blocked = true; state.summoned = nil
module:Summon("repair")
assert(not state.summoned and state.messages[#state.messages]:find("no usable repair mount", 1, true))
state.blocked = false
settings.situations = { { mountID = 1, conditions = {} } }
settings.defaults.flying = 2
state.flyable, state.swimming = false, true
module:Summon("overrideFlying")
assert(state.summoned == 2)
module:Summon("randomFavorite")
assert(state.summoned == 0)
mounts[2].usable = false; state.summoned = nil
module:Summon("overrideFlying")
assert(not state.summoned and state.messages[#state.messages]:find("configured flying mount", 1, true))
mounts[2].usable = true
settings.defaults.flying = nil
mounts[280].favorite, mounts[280].mountType, mounts[280].usable = true, 248, false
module:Summon("overrideFlying")
assert(state.summoned == 2)
mounts[2948].favorite = true
local random = math.random
--- Selects the second favorite while verifying the number of eligible mounts.
---@param count number Number of candidates.
---@return number index
math.random = function(count) assert(count == 2); return 2 end
module:Summon("overrideFlying")
assert(state.summoned == 2948)
math.random = random
mounts[2948].favorite, mounts[2].favorite = false, "SECRET"
state.summoned = nil
module:Summon("overrideFlying")
assert(not state.summoned and state.messages[#state.messages]:find("no usable favorite flying mount", 1, true))
local extraAPI = C_MountJournal.GetMountInfoExtraByID
C_MountJournal.GetMountInfoExtraByID = nil
module:Summon("overrideFlying")
assert(not state.summoned and state.messages[#state.messages]:find("cannot identify", 1, true))
C_MountJournal.GetMountInfoExtraByID = extraAPI
mounts[2].favorite, settings.situations = true, {}
mounts[280].favorite, mounts[280].mountType, mounts[280].usable = nil, nil, true
state.mounted = true; module:Summon("general"); assert(state.dismounted); state.mounted = false
state.vehicle = true; module:Summon("general"); assert(state.exited); state.vehicle = false
state.combat = true; state.summoned = nil; module:Summon("general"); assert(not state.summoned); state.combat = false
module:SetEnabled(false); module:Summon("general"); assert(not state.summoned)

-- Exercise static mounts when the Mounts module is disabled.
do
  local class, submerged, modifier = "MAGE", false, false
  --- Returns the mocked player's class token.
  ---@return string class
  function SlackHacks.getClassName() return class end
  --- Reports whether the player is submerged.
  ---@return boolean submerged
  function IsSubmerged() return submerged end
  --- Reports whether an alternative mount was requested.
  ---@return boolean pressed
  function IsModifierKeyDown() return modifier end

  assert(loadfile("Mount.lua"))()
  state.mounted, state.vehicle, state.flyable, state.grouped = false, false, false, false
  state.summoned = nil
  SlackHacks.summonMount("general")
  assert(state.summoned == 0, "No presets must summon a random favorite")
  SlackHacks.MOUNTS_BY_USAGE = {
    DEFAULT = {
      DEFAULT = 280,
      RULES = { { { IN_GROUP = "any" }, 460 } },
    },
    MAGE = {
      DEFAULT = 1,
      RULES = {
        { { TRANSMOG = "Outfit", FLYABLE = false }, 2 },
        { { IN_GROUP = "any" }, 460 },
        { { SUBMERGED = true, MODIFIER = true }, 280 },
      },
    },
  }
  state.outfit, state.outfitDeleted = 20, false
  SlackHacks.summonMount("general")
  assert(state.summoned == 2, "Named outfit and false flyability must match")
  state.outfitDeleted = true
  SlackHacks.summonMount("general")
  assert(state.summoned == 1, "Missing named outfits must not match")
  state.outfitDeleted = false
  state.grouped = true
  SlackHacks.summonMount("general")
  assert(state.summoned == 2, "First matching rule must win")
  mounts[2].usable = false
  SlackHacks.summonMount("general")
  assert(state.summoned == 460, "An unusable match must fall through to the next rule")
  mounts[2].usable = true
  state.flyable = true
  SlackHacks.summonMount("general")
  assert(state.summoned == 460, "A later matching class rule must be selected")
  state.grouped = false
  submerged, modifier = true, true
  SlackHacks.summonMount("general"); assert(state.summoned == 280)
  submerged, modifier = false, false
  SlackHacks.summonMount("general")
  assert(state.summoned == 1, "Class default must precede global rules")
  class = "HUNTER"
  state.grouped = true
  SlackHacks.summonMount("general"); assert(state.summoned == 460)
  state.grouped = false
  SlackHacks.summonMount("general"); assert(state.summoned == 280)
  SlackHacks.MOUNTS_BY_USAGE.MAGE.DEFAULT = nil
  class = "MAGE"
  SlackHacks.summonMount("general"); assert(state.summoned == 280)
  SlackHacks.MOUNTS_BY_USAGE.DEFAULT.DEFAULT = nil
  SlackHacks.summonMount("general"); assert(state.summoned == 0)

  SlackHacks.MOUNTS_BY_USAGE.MAGE = {
    RULES = { { { IN_GROUP = "raid", time = { morning = true } }, 1 } },
  }
  state.grouped, state.raid, state.hour = true, true, 6
  SlackHacks.summonMount("general"); assert(state.summoned == 1)
  state.raid = false
  SlackHacks.summonMount("general"); assert(state.summoned == 460)
  SlackHacks.MOUNTS_BY_USAGE.MAGE.RULES = { { { FLYABL = true }, 1 } }
  local ok, err = pcall(SlackHacks.summonMount, "general")
  assert(not ok and tostring(err):find("Unknown static mount condition", 1, true))
  SlackHacks.MOUNTS_BY_USAGE.MAGE.RULES = { [2] = { {}, 1 } }
  ok, err = pcall(SlackHacks.summonMount, "general")
  assert(not ok and tostring(err):find("cannot contain gaps", 1, true))
  SlackHacks.MOUNTS_BY_USAGE.MAGE.RULES = { { { TRANSMOG = "Missing", FLYABL = true }, 1 } }
  ok, err = pcall(SlackHacks.summonMount, "general")
  assert(not ok and tostring(err):find("Unknown static mount condition", 1, true))

  local specializationInfo, getSpecName = C_SpecializationInfo, SlackHacks.getSpecName
  C_SpecializationInfo = { GetSpecialization = GetSpecialization, GetSpecializationInfo = GetSpecializationInfo }
  local specName = "PROTECTION"
  --- Returns the mocked uppercase specialization name.
  ---@return string|nil name
  function SlackHacks.getSpecName() return specName end
  SlackHacks.MOUNTS_BY_USAGE.MAGE = {
    DEFAULT = 280,
    RULES = { { { SPEC = "PROTECTION", FLYABLE = false }, 1 }, { { SPEC = "HOLY" }, 2 } },
  }
  state.flyable = false
  SlackHacks.summonMount("general"); assert(state.summoned == 1, "Matching specialization and flight state must select the rule")
  state.flyable = true
  SlackHacks.summonMount("general"); assert(state.summoned == 280, "All conditions must match the specialization rule")
  specName = "HOLY"
  SlackHacks.summonMount("general"); assert(state.summoned == 2, "A different specialization must select a later rule")
  specName = nil
  SlackHacks.summonMount("general"); assert(state.summoned == 280, "An unavailable specialization must fall through")
  specName = "SECRET"
  SlackHacks.summonMount("general"); assert(state.summoned == 280, "A restricted specialization must fall through")
  C_SpecializationInfo = nil
  SlackHacks.summonMount("general"); assert(state.summoned == 280, "Clients without specialization APIs must fall through")
  C_SpecializationInfo, SlackHacks.getSpecName = specializationInfo, getSpecName
  SlackHacks.MOUNTS_BY_USAGE.MAGE.RULES = { { { SPEC = 1 }, 1 } }
  ok, err = pcall(SlackHacks.summonMount, "general")
  assert(not ok and tostring(err):find("Mount rule SPEC must be a specialization name", 1, true))
  SlackHacks.MOUNTS_BY_USAGE.MAGE.RULES = { { { SPEC = "" }, 1 } }
  ok, err = pcall(SlackHacks.summonMount, "general")
  assert(not ok and tostring(err):find("Mount rule SPEC must be a specialization name", 1, true))

  local getMountIDs, scans = C_MountJournal.GetMountIDs, 0
  --- Counts manual mount-journal scans.
  ---@return table ids Mount journal IDs.
  function C_MountJournal.GetMountIDs()
    scans = scans + 1
    return getMountIDs()
  end
  SlackHacks.MOUNT_IDS = { ["Known Mount"] = 1, Dragon = 9998 }
  SlackHacks.MOUNTS_BY_USAGE = {
    DEFAULT = { DEFAULT = 280 },
    MAGE = { DEFAULT = "Known Mount" },
  }
  SlackHacks.summonMount("general")
  assert(state.summoned == 1 and scans == 0, "Known names should use the built-in ID")
  SlackHacks.MOUNTS_BY_USAGE.MAGE.DEFAULT = 2
  SlackHacks.summonMount("general")
  assert(state.summoned == 2 and scans == 0, "Numeric IDs should not scan the journal")
  SlackHacks.MOUNTS_BY_USAGE.MAGE.DEFAULT = "Dragon"
  SlackHacks.summonMount("general")
  assert(state.summoned == 2 and scans == 1, "A stale ID should fall back to journal lookup")
  SlackHacks.summonMount("general")
  assert(state.summoned == 2 and scans == 1, "Resolved names should be cached")
  mounts[2].usable = false
  SlackHacks.summonMount("general")
  assert(state.summoned == 280 and scans == 2, "Cached mounts must be rechecked for usability")
  mounts[2].usable = true
  SlackHacks.MOUNTS_BY_USAGE.MAGE = {
    RULES = { { {}, "Missing Mount" }, { {}, "Yak" } },
  }
  local messageCount = #state.messages
  SlackHacks.summonMount("general")
  assert(state.summoned == 460 and scans == 3, "Unknown names should share one journal scan")
  assert(#state.messages == messageCount + 1 and state.messages[#state.messages]:find("Missing Mount", 1, true))
  SlackHacks.MOUNTS_BY_USAGE.MAGE = { DEFAULT = "Uncollected" }
  SlackHacks.summonMount("general")
  assert(state.summoned == 280, "Uncollected named mounts must fall through")
  C_MountJournal.GetMountIDs = getMountIDs

  SlackHacks.MOUNTS_BY_USAGE = {}
  SlackHacks.summonMount("general")
  assert(state.summoned == 0)
  state.mounted, state.dismounted = true, false
  SlackHacks.summonMount("general"); assert(state.dismounted); state.mounted = false
  state.vehicle, state.exited = true, false
  SlackHacks.summonMount("general"); assert(state.exited); state.vehicle = false

  SlackHacks.MOUNTS_BY_SERVICE = {
    auction = "Gilded Brutosaur", transmog = 2237, repair = "Golden Cataclysm", mail = 2948,
  }
  for _, item in ipairs({ { "auction", 2265 }, { "transmog", 2237 }, { "repair", 2948 }, { "mail", 2948 } }) do
    SlackHacks.summonMount(item[1])
    assert(state.summoned == item[2], "Static service mount must be selected by name or ID")
  end
  mounts[2948].usable, state.summoned = false, nil
  SlackHacks.summonMount("repair")
  assert(not state.summoned and state.messages[#state.messages]:find("no usable static repair mount", 1, true))
  mounts[2948].usable = true
  SlackHacks.MOUNTS_BY_SERVICE.mail = nil
  SlackHacks.summonMount("mail")
  assert(not state.summoned and state.messages[#state.messages]:find("no usable static mail mount", 1, true))
  SlackHacks.MOUNTS_BY_SERVICE.mail = false
  ok, err = pcall(SlackHacks.summonMount, "mail")
  assert(not ok and tostring(err):find("Static mount must be", 1, true))
  state.combat = true
  SlackHacks.summonMount("auction")
  assert(not state.summoned and state.messages[#state.messages]:find("during combat", 1, true))
  state.combat = false
  state.mounted, state.dismounted = true, false
  SlackHacks.summonMount("auction"); assert(state.dismounted); state.mounted = false
  state.vehicle, state.exited = true, false
  SlackHacks.summonMount("auction"); assert(state.exited); state.vehicle = false

  SlackHacks.MOUNTS_BY_USAGE = { MAGE = { DEFAULT = 2 } }
  SlackHacks.MOUNTS_BY_SERVICE.repair = 2948
  settings.defaults.ground, settings.defaults.repair = 1, 280
  settings.situations, state.flyable, state.swimming = {}, false, false
  module:SetEnabled(true)
  SlackHacks.summonMount("general")
  assert(state.summoned == 1, "Enabled Mounts module must override static general presets")
  SlackHacks.summonMount("repair")
  assert(state.summoned == 280, "Enabled Mounts module must override static service mounts")
  module:SetEnabled(false)
  SlackHacks.summonMount("general"); assert(state.summoned == 2)
  SlackHacks.summonMount("repair"); assert(state.summoned == 2948)
  SlackHacks.MOUNTS_BY_USAGE, SlackHacks.MOUNTS_BY_SERVICE = {}, {}
end

--- Provides a minimal keybinding control to validate the module's AceConfig options.
---@param action string Binding action.
---@param label string Binding label.
---@param slot number Key slot.
---@param order number Display order.
---@param unavailable function|nil Whether the binding is unavailable.
---@return table option
local function bindingOption(action, label, slot, order, unavailable)
  return { type = "keybinding", name = label .. slot, order = order, disabled = unavailable }
end
local options = module:GetOptions(bindingOption)
for _, key in ipairs({ "ground", "flying", "swimming", "repair", "transmog", "mail", "auction" }) do
  assert(options.args.defaults.args[key .. "Search"] and options.args.defaults.args[key .. "Results"])
end
assert(not options.args.defaults.args.generalSearch)
options.args.defaults.args.groundResults.set(nil, 280)
assert(settings.defaults.ground == 280)
options.args.defaults.args.groundClear.func()
assert(settings.defaults.ground == nil)
for _, action in ipairs(SlackHacks.MOUNT_ACTIONS) do
  assert(options.args.keybindings.args[action.key .. "1"])
  assert(options.args.keybindings.args[action.key .. "2"])
  local unavailable = options.args.keybindings.args[action.key .. "1"].disabled
  if action.static then assert(not unavailable) else assert(unavailable and unavailable()) end
end
local bindings = options.args.keybindings.args
assert(bindings.general2.order < bindings.overrideFlying1.order
  and bindings.overrideFlying2.order < bindings.repair1.order
  and bindings.randomFavorite2.order < bindings.target1.order)
local controls, registered, notifications = {}, {}, {}
local gui = {}
--- Provides an AceGUI widget sufficient to exercise the situation list.
---@param kind string Widget type.
---@return table widget
function gui:Create(kind)
  if controls[kind] then return controls[kind]() end
  local widget = { children = {}, events = {}, kind = kind }
  --- Accepts a layout or display property.
  local function noop() end
  widget.OnAcquire, widget.SetHeight, widget.SetLayout, widget.SetRelativeWidth = noop, noop, noop, noop
  widget.SetFullWidth, widget.SetAutoAdjustHeight, widget.SetStatusTable = noop, noop, noop
  widget.frame = { scripts = {} }
  --- Records whether the frame accepts mouse input.
  ---@param enabled boolean Mouse input enabled.
  function widget.frame:EnableMouse(enabled) self.mouseEnabled = enabled end
  --- Records a frame script.
  ---@param name string Script name.
  ---@param callback function|nil Script callback.
  function widget.frame:SetScript(name, callback) self.scripts[name] = callback end
  widget.backdrop = {}
  --- Records the backdrop color.
  ---@param ... number Color components.
  function widget.backdrop:SetBackdropColor(...) self.color = { ... } end
  --- Records the backdrop border color.
  ---@param ... number Color components.
  function widget.backdrop:SetBackdropBorderColor(...) self.borderColor = { ... } end
  widget.content = {}
  --- Returns the InlineGroup backdrop.
  ---@return table backdrop
  function widget.content:GetParent() return widget.backdrop end
  --- Captures child widgets.
  ---@param child table Child widget.
  function widget:AddChild(child) self.children[#self.children + 1] = child end
  --- Clears child widgets.
  function widget:ReleaseChildren() self.children = {} end
  --- Records display text.
  ---@param text string Text.
  function widget:SetText(text) self.text = text end
  --- Records the font object.
  ---@param font table Font object.
  function widget:SetFontObject(font) self.font = font end
  --- Records the text color.
  ---@param ... number Color components.
  function widget:SetColor(...) self.color = { ... } end
  --- Records disabled state.
  ---@param value boolean Disabled state.
  function widget:SetDisabled(value) self.disabled = value end
  --- Registers a callback.
  ---@param event string Event name.
  ---@param callback function Callback.
  function widget:SetCallback(event, callback) self.events[event] = callback end
  --- Fires a registered callback.
  ---@param event string Event name.
  ---@param ... any Event arguments.
  function widget:Fire(event, ...) if self.events[event] then self.events[event](self, event, ...) end end
  return widget
end
--- Looks up a registered test widget.
---@param kind string Widget type.
---@return number|nil version
function gui:GetWidgetVersion(kind) return controls[kind] and 1 end
--- Records a widget constructor.
---@param kind string Widget type.
---@param constructor function Widget constructor.
function gui:RegisterWidgetType(kind, constructor) controls[kind] = constructor end
local registry = {
  --- Registers the editor options factory.
  ---@param _ table Registry.
  ---@param name string Application name.
  ---@param factory function Options factory.
  RegisterOptionsTable = function(_, name, factory) registered[name] = factory end,
  --- Records an options refresh.
  ---@param _ table Registry.
  ---@param name string Application name.
  NotifyChange = function(_, name) notifications[#notifications + 1] = name end,
}
SAVE = "Save"
--- Creates a native button for the editor window.
---@param _ string Frame type.
---@param _ string|nil Frame name.
---@param parent table Parent frame.
---@param template string Blizzard button template.
---@return table button Mocked button.
function CreateFrame(_, _, parent, template)
  local button = { parent = parent, template = template, scripts = {} }
  --- Captures an anchor.
  ---@param ... any Anchor arguments.
  function button:SetPoint(...) self.point = { ... } end
  --- Captures the button size.
  ---@param width number Width.
  ---@param height number Height.
  function button:SetSize(width, height) self.width, self.height = width, height end
  --- Captures button text.
  ---@param text string Text.
  function button:SetText(text) self.text = text end
  --- Captures a script.
  ---@param name string Script name.
  ---@param callback function Callback.
  function button:SetScript(name, callback) self.scripts[name] = callback end
  --- Shows the button.
  function button:Show() self.shown = true end
  --- Hides the button.
  function button:Hide() self.shown = false end
  return button
end
local status = { points = {} }
--- Clears mocked footer anchors.
function status:ClearAllPoints() self.points = {} end
--- Captures a footer anchor.
---@param point string Anchor point.
---@param ... any Anchor arguments.
function status:SetPoint(point, ...) self.points[point] = { ... } end
local editorWindow = { frame = {}, events = {}, statustext = {} }
--- Returns the mocked footer status frame.
---@return table status Footer status frame.
function editorWindow.statustext:GetParent() return status end
--- Records a window callback.
---@param event string Event name.
---@param callback function Callback.
function editorWindow:SetCallback(event, callback) self.events[event] = callback end
--- Reports whether the editor is open.
---@return boolean shown
function editorWindow:IsShown() return self.shown end
--- Focuses the existing editor.
function editorWindow:Show() self.shown = true end
local dialog = { OpenFrames = {} }
--- Accepts the editor's default size.
function dialog:SetDefaultSize() end
--- Opens the mocked editor.
---@param name string Application name.
function dialog:Open(name)
  self.OpenFrames[name] = editorWindow
  editorWindow:Show()
end
--- Closes the mocked editor.
---@param name string Application name.
function dialog:Close(name)
  local window = self.OpenFrames[name]
  if window then
    window.shown = false
    window.events.OnRelease()
    self.OpenFrames[name] = nil
  end
end
--- Clicks the editor's fixed footer Save button.
local function saveEditor() editorWindow.frame.slackHacksSituationSave.scripts.OnClick() end
--- Clicks the editor's top-right close button.
local function closeEditor() editorWindow.frame.slackHacksSituationClose.scripts.OnClick() end
--- Supplies the mocked libraries.
---@param name string Library name.
---@return table library
function LibStub(name)
  return ({ ["AceGUI-3.0"] = gui, ["AceConfigRegistry-3.0"] = registry,
    ["AceConfigDialog-3.0"] = dialog })[name]
end
--- Copies the saved draft, including nested condition tables.
---@param source table Table to copy.
---@return table copy
function CopyTable(source)
  local copy = {}
  for key, value in pairs(source) do copy[key] = type(value) == "table" and CopyTable(value) or value end
  return copy
end
StaticPopupDialogs, YES, NO = {}, "Yes", "No"
GameFontNormal = {}
local confirmation
--- Captures a delete confirmation.
---@param id string Popup identifier.
---@param _ any Unused text argument.
---@param _ any Unused text argument.
---@param data table Selected situation.
---@return boolean shown
function StaticPopup_Show(id, _, _, data) confirmation = { id = id, data = data }; return true end
module:RegisterSituationControls()
local list = options.args.situations.args.list
assert(#list.values() == 0 and list.get() == nil)
local widget = gui:Create("SlackHacksSituationList")
widget:OnAcquire()
widget:SetList(list.values())
widget:SetValue(list.get())
widget:SetDisabled(false)
assert(#widget.children[1].children == 0 and #widget.children[2].children == 5)
assert(not widget.children[2].children[1].disabled and widget.children[2].children[2].disabled)
widget:SetDisabled(true)
assert(widget.children[2].children[1].disabled)
widget:SetDisabled(false)
widget.children[2].children[1]:Fire("OnClick")
assert(#settings.situations == 0)
local situation = registered.SlackHacksMountSituation().args
assert(situation.name.dialogControl == "SlackHacksMountSearch")
assert(not situation.save and not situation.cancel)
local closeButton, saveButton = editorWindow.frame.slackHacksSituationClose, editorWindow.frame.slackHacksSituationSave
assert(closeButton.template == "UIPanelCloseButton" and closeButton.shown and closeButton.point[1] == "TOPRIGHT")
assert(saveButton.template == "UIPanelButtonTemplate" and saveButton.shown
  and saveButton.text == "Save" and saveButton.point[1] == "BOTTOMRIGHT")
assert(status.points.BOTTOMRIGHT[1] == -242)
assert(not situation.difficulty)
assert(not situation.guildMode)
assert(situation.group.values[1] == "In Party" and situation.group.values[2] == "In Raid Group"
  and situation.group.values[3] == "All Guild Group")
situation.group.set(nil, 3, true)
assert(situation.group.get(nil, 3))
situation.group.set(nil, 1, true)
assert(situation.group.get(nil, 1))
situation.group.set(nil, 3, false)
assert(not situation.group.get(nil, 3) and situation.group.get(nil, 1))
situation.name.set(nil, "Swimming")
situation.mountSearch.set(nil, "dragon")
assert(situation.mountResults.values()[2] == "Dragon")
situation.mountResults.set(nil, 2)
situation.swimming.set(nil, true)
assert(#settings.situations == 0)
assert(not situation.friendMode and not situation.friendSearch and not situation.friends)
saveEditor()
assert(settings.situations[1].name == "Swimming" and settings.situations[1].mountID == 2)
assert(not closeButton.shown and not saveButton.shown and status.points.BOTTOMRIGHT[1] == -132)
saveEditor()
assert(#settings.situations == 1)
assert(settings.situations[1].conditions.group.party and not settings.situations[1].conditions.group.allGuild)
assert(list.get() == 1 and list.values()[1] == "Swimming")
module:OpenSituationEditor(settings.situations[1])
situation = registered.SlackHacksMountSituation().args
situation.name.set(nil, "Changed")
situation.group.set(nil, 1, false)
assert(settings.situations[1].name == "Swimming" and settings.situations[1].conditions.group.party)
closeEditor()
module:OpenSituationEditor(settings.situations[1])
situation = registered.SlackHacksMountSituation().args
situation.name.set(nil, "Edited")
saveEditor()
assert(settings.situations[1].name == "Edited" and settings.situations[1].conditions.group.party)
module:OpenSituationEditor()
situation = registered.SlackHacksMountSituation().args
situation.name.set(nil, "Second")
saveEditor()
assert(list.get() == 2)
module:MoveSituation(-1)
assert(list.get() == 1 and settings.situations[2].name == "Edited")
module:MoveSituation(-1)
assert(list.get() == 1)
module:MoveSituation(1)
assert(list.get() == 2)
widget:SetList(list.values())
widget:SetValue(list.get())
widget:SetDisabled(false)
assert(#widget.children[1].children == 2 and widget.children[2].children[4].disabled)
local firstBox = widget.children[1].children[1]
assert(firstBox.kind == "InlineGroup")
assert(firstBox.children[1].text == "Edited"
  and firstBox.children[1].font == GameFontNormal
  and firstBox.children[1].color[1] == 1 and firstBox.children[1].color[2] == 0.82)
assert(firstBox.children[2].text == "Dragon"
  and firstBox.children[2].color[1] == 0.53
  and firstBox.children[2].color[2] == 0.81 and firstBox.children[2].color[3] == 0.98)
assert(firstBox.children[3].text:find("Swimming", 1, true)
  and firstBox.children[3].text:find("In Party", 1, true))
local selectedBox = widget.children[1].children[2]
assert(selectedBox.backdrop.color[1] > 0.1 and selectedBox.backdrop.borderColor[1] > 0.4)
assert(selectedBox.children[2].text == "None" and selectedBox.children[3].text == "No conditions (always matches)")
selectedBox:Fire("OnRelease")
assert(selectedBox.backdrop.color[1] == 0.1 and selectedBox.backdrop.borderColor[1] == 0.4)
settings.situations[1].conditions = {
  flight = { flyable = true, nonflyable = true }, swimming = true,
  location = { dungeon = true, raid = true }, group = { party = true, raid = true, allGuild = true },
  pvp = { flagged = true, warmode = true }, weather = { rain = true }, time = { night = true },
  specializations = { [101] = true, [999] = true }, equipment = { [10] = true }, outfits = { [20] = true },
}
widget:SetDisabled(false)
local summary = widget.children[1].children[1].children[3].text
local conditionLines = {
  "Flight Area: Flyable Area or Non-Flyable Area", "Swimming", "Location: Dungeon or Raid",
  "In Party or In Raid Group", "All Guild Group", "PvP Flagged: Flagged or War Mode",
  "Weather: Rain", "Time of Day: Night", "Specializations: Spec 1 or Unavailable (999)",
  "Equipment Sets: Set 10", "Transmog Outfit: Outfit",
}
assert(summary == table.concat(conditionLines, "\n"))
settings.situations[1].mountID = 99999
widget:SetDisabled(false)
assert(widget.children[1].children[1].children[2].text == "Unavailable mount (99999)")
settings.situations[1].mountID = 2
local messagesBeforeList = #state.messages
settings.situations[1].conditions.equipment[99] = true
widget:SetDisabled(false)
firstBox = widget.children[1].children[1]
assert(firstBox.children[1].color[2] == 0.2 and firstBox.backdrop.color[2] == 0.06
  and firstBox.backdrop.color[4] == 0.6)
local equipmentInfoAPI = C_EquipmentSet.GetEquipmentSetInfo
C_EquipmentSet.GetEquipmentSetInfo = nil
widget:SetDisabled(false)
assert(widget.children[1].children[1].children[1].color[2] == 0.82)
C_EquipmentSet.GetEquipmentSetInfo = equipmentInfoAPI
widget:SetValue(1)
widget:SetDisabled(false)
firstBox = widget.children[1].children[1]
assert(firstBox.backdrop.color[4] == 0.8 and firstBox.backdrop.borderColor[1] == 1)
firstBox:Fire("OnRelease")
assert(firstBox.backdrop.color[1] == 0.1 and firstBox.backdrop.borderColor[1] == 0.4)
settings.situations[1].conditions.equipment[99] = nil
state.outfitDeleted = true
widget:SetValue(2)
widget:SetDisabled(false)
assert(widget.children[1].children[1].children[1].color[2] == 0.2)
local outfitListAPI = C_TransmogOutfitInfo.GetOutfitsInfo
C_TransmogOutfitInfo.GetOutfitsInfo = nil
widget:SetDisabled(false)
assert(widget.children[1].children[1].children[1].color[2] == 0.82)
C_TransmogOutfitInfo.GetOutfitsInfo = outfitListAPI
state.outfitDeleted = false
widget:SetDisabled(false)
assert(widget.children[1].children[1].children[1].color[2] == 0.82 and #state.messages == messagesBeforeList)
C_Weather = nil
widget:SetDisabled(false)
assert(widget.children[1].children[1].children[3].text:find("Weather: Rain", 1, true))
C_Weather = weatherAPI
-- Wire the mock select callback as AceConfig does.
widget:SetCallback("OnValueChanged", function(_, _, index) list.set(nil, index) end)
firstBox = widget.children[1].children[1]
assert(firstBox.frame.mouseEnabled and firstBox.frame.scripts.OnMouseDown)
firstBox.children[2]:Fire("OnClick")
assert(list.get() == 1)
firstBox:Fire("OnRelease")
assert(not firstBox.frame.mouseEnabled and not firstBox.frame.scripts.OnMouseDown)
assert(firstBox.backdrop.color[1] == 0.1 and firstBox.backdrop.borderColor[1] == 0.4)
module:ConfirmDeleteSituation()
assert(#settings.situations == 2)
list.set(nil, 2)
StaticPopupDialogs[confirmation.id].OnAccept(nil, confirmation.data)
assert(#settings.situations == 1 and settings.situations[1].name == "Second" and list.get() == 1)
assert(notifications[#notifications] == "SlackHacks")
module:OpenSituationEditor(settings.situations[1])
situation = registered.SlackHacksMountSituation().args
module:ConfirmDeleteSituation()
StaticPopupDialogs[confirmation.id].OnAccept(nil, confirmation.data)
saveEditor()
assert(#settings.situations == 0 and state.messages[#state.messages]:find("no longer exists", 1, true))
dialog:Close("SlackHacksMountSituation")
module:OpenSituationEditor()
situation = registered.SlackHacksMountSituation().args
closeEditor()
assert(#settings.situations == 0)
C_Weather = nil
module:OpenSituationEditor()
assert(not registered.SlackHacksMountSituation().args.weather)
closeEditor()
C_Weather = weatherAPI

-- Validate the actual generated option shape using the bundled AceConfig registry.
LibStub = nil
dofile("Libs/Ace3/LibStub/LibStub.lua")
dofile("Libs/Ace3/CallbackHandler-1.0/CallbackHandler-1.0.lua")
dofile("Libs/Ace3/AceConfig-3.0/AceConfigRegistry-3.0/AceConfigRegistry-3.0.lua")
LibStub("AceConfigRegistry-3.0"):ValidateOptionsTable(module:GetOptions(bindingOption), "Mounts")
LibStub("AceConfigRegistry-3.0"):ValidateOptionsTable(registered.SlackHacksMountSituation(), "Mounts editor")

-- Exercise the actual defaults through AceDB, including logout cleanup and profile changes.
--- Supplies the mocked addon version.
---@return string version
SlackHacks.getAddonVersion = function() return "test" end
SlackHacks.Talents = { MAX_SPECS = 0 }
SlackHacks.Enum = { SelfVendorMode = {
  FLASK = 1, OIL = 2, AUGMENT_RUNES = 3, VANTUS_RUNE = 4, CONSUMABLES = 5, AUGMENTS = 6,
} }
SlackHacks.SELF_VENDOR_MODES = {}
for index = 1, 6 do
  SlackHacks.SELF_VENDOR_MODES[index] = { key = "mode" .. index, name = "Mode", description = "Mode" }
end
SlackHacks.RaidStatus = { categories = {} }
SlackHacks.Quests = { filters = {} }
assert(loadfile("Options.lua"))()
assert(SlackHacks.options.args.dialog.order < options.order
  and options.order < SlackHacks.options.args.vendor.order)
local logout
--- Supplies AceDB's event frame.
---@return table frame
function CreateFrame()
  return {
    --- Accepts the logout event registration.
    RegisterEvent = function() end,
    --- Captures AceDB's logout handler.
    ---@param _ table Frame.
    ---@param _ string Script name.
    ---@param callback function Logout handler.
    SetScript = function(_, _, callback) logout = callback end,
  }
end
--- Supplies the test faction.
---@return string faction
function UnitFactionGroup() return "Alliance" end
--- Supplies the test locale.
---@return string locale
function GetLocale() return "enUS" end
--- Supplies the test class.
---@return string, string name, class
function UnitClass() return "Class", "CLASS" end
--- Supplies the test race.
---@return string, string name, race
function UnitRace() return "Race", "RACE" end
--- Supplies the test character's name.
---@return string name
function UnitNameUnmodified() return "Test" end
--- Supplies the test realm.
---@return string realm
function GetRealmName() return "Realm" end
--- Supplies the test region name.
---@return string region
function GetCurrentRegionName() return "US" end
--- Supplies the test region ID.
---@return number region
function GetCurrentRegion() return 1 end
strlenutf8 = string.len
dofile("Libs/Ace3/AceDB-3.0/AceDB-3.0.lua")
local saved = { char = {
  ["Test - Realm"] = { existingSetting = "keep" },
  ["Other - Realm"] = { mounts = { enabled = true, defaults = { ground = 280 }, situations = {} } },
} }
local db = LibStub("AceDB-3.0"):New(saved, SlackHacks.dbDefaults, true)
assert(not db.char.mounts.enabled and db.char.existingSetting == "keep")
db.char.mounts.enabled = true
db.char.mounts.defaults.flying = 2
db.char.mounts.situations[1] = { name = "Saved", mountID = 1, conditions = { swimming = true } }
db:SetProfile("Another")
assert(db.char.mounts.enabled and db.char.mounts.defaults.flying == 2)
logout(nil, "PLAYER_LOGOUT")
assert(saved.char["Other - Realm"].mounts.defaults.ground == 280)
db = LibStub("AceDB-3.0"):New(saved, SlackHacks.dbDefaults, true)
assert(db.char.mounts.enabled and db.char.mounts.defaults.flying == 2)
assert(db.char.mounts.situations[1].conditions.swimming and db.char.existingSetting == "keep")

-- A pre-existing Raid Status profile inherits the new destination without losing its other choices.
local savedRaid = { profiles = { Default = {
  infoDisplay = { enabled = true, raidStatus = { enabled = true, food = false, vantus = true } },
} } }
local raidDB = LibStub("AceDB-3.0"):New(savedRaid, SlackHacks.dbDefaults, true)
assert(raidDB.profile.infoDisplay.raidStatus.reportDestination == "group"
  and not raidDB.profile.infoDisplay.raidStatus.food and raidDB.profile.infoDisplay.raidStatus.vantus)
raidDB.profile.infoDisplay.raidStatus.reportDestination = "local"
raidDB:SetProfile("Another")
assert(raidDB.profile.infoDisplay.raidStatus.reportDestination == "group")
raidDB:SetProfile("Default")
logout(nil, "PLAYER_LOGOUT")
raidDB = LibStub("AceDB-3.0"):New(savedRaid, SlackHacks.dbDefaults, true)
assert(raidDB.profile.infoDisplay.raidStatus.reportDestination == "local"
  and not raidDB.profile.infoDisplay.raidStatus.food and raidDB.profile.infoDisplay.raidStatus.vantus,
  "Report destinations and existing checks must survive profile switches and logout")

-- Existing explicit Alt-click choices survive the new default and profile switches.
local savedQuests = { profiles = { Default = { quests = {
  altClickHide = false, showHidden = true, showNameplateObjectives = false,
} } } }
local questDB = LibStub("AceDB-3.0"):New(savedQuests, SlackHacks.dbDefaults, true)
assert(not questDB.profile.quests.altClickHide and questDB.profile.quests.showHidden
  and not questDB.profile.quests.showNameplateObjectives)
questDB:SetProfile("New")
assert(questDB.profile.quests.altClickHide and not questDB.profile.quests.enabled
  and not questDB.profile.quests.showAvailable and questDB.profile.quests.showNameplateObjectives,
  "Alt-click and objective markers default on without enabling the module or map pins")
questDB:SetProfile("Default")
logout(nil, "PLAYER_LOGOUT")
questDB = LibStub("AceDB-3.0"):New(savedQuests, SlackHacks.dbDefaults, true)
assert(not questDB.profile.quests.altClickHide and questDB.profile.quests.showHidden
  and not questDB.profile.quests.showNameplateObjectives,
  "Saved visibility choices must survive logout with the new Alt-click default")

print("Mounts tests passed.")
