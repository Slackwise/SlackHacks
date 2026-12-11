-- Run from the addon root with Lua 5.1.
local module = { events = {}, enabled = false }
local callbacks, textures, units, plates, notices = {}, {}, {}, {}, {}
local instanceType = "none"
local secret = {}
local profile = {
  enabled = false,
  highlightEnemies = true,
  raiseCastingNameplates = false,
  colors = {
    enemy = { r = 1, g = 0, b = 0 },
    caster = { r = 2, g = 0, b = 0 },
    miniboss = { r = 3, g = 0, b = 0 },
    boss = { r = 4, g = 0, b = 0 },
    mini = { r = 5, g = 0, b = 0 },
    neutral = { r = 6, g = 0, b = 0 },
  },
}
SlackHacks = setmetatable({ db = { profile = { nameplates = profile } } }, { __index = _G })
SlackHacks.Self = SlackHacks
Enum = { PowerType = { Mana = 0 } }

--- Return the module created by the addon.
---@param name string Module name.
---@return table module
function SlackHacks:NewModule(name) assert(name == "Nameplates"); return module end
--- Save profile callbacks for lifecycle tests.
---@param owner table Module.
---@param event string Callback name.
---@param method string Callback method.
function SlackHacks.db.RegisterCallback(owner, event, method)
  callbacks[event] = function() owner[method](owner) end
end
--- Supply AceAddon's initial state.
---@param value boolean Enabled state.
function module:SetEnabledState(value) self.enabled = value end
--- Report AceAddon's state.
---@return boolean enabled
function module:IsEnabled() return self.enabled end
--- Enable the mock module.
function module:Enable() if not self.enabled then self.enabled = true; self:OnEnable() end end
--- Disable the mock module.
function module:Disable() if self.enabled then self.enabled = false; self:OnDisable() end end
--- Record one event subscription.
---@param event string Event name.
---@param method string Handler.
function module:RegisterEvent(event, method) self.events[event] = method end
--- Clear event subscriptions.
function module:UnregisterAllEvents() self.events = {} end
--- Record support errors.
---@param message string Error message.
function SlackHacks.prn(message) notices[#notices + 1] = message end
--- Ignore debug logging in the test.
---@param message string Debug message.
function SlackHacks.log(message) end
local ticker
C_Timer = {
  --- Capture the cast-lift ticker for lifecycle tests.
  ---@param interval number Tick interval.
  ---@param callback function Tick callback.
  ---@return table ticker
  NewTicker = function(interval, callback)
    ticker = { interval = interval, callback = callback }
    --- Record ticker cancellation.
    function ticker:Cancel() self.cancelled = true end
    return ticker
  end,
}
--- Identify a simulated restricted value.
---@param value any Client value.
---@return boolean secret
function issecretvalue(value) return value == secret end
--- Return the selected instance type.
---@return boolean, string inside, type
function IsInInstance() return instanceType ~= "none", instanceType end
--- Return mock attackability.
---@param _ string Player token.
---@param unit string Nameplate token.
---@return boolean attackable
function UnitCanAttack(_, unit) return units[unit].attackable end
--- Return mock player status.
---@param unit string Nameplate token.
---@return boolean player
function UnitIsPlayer(unit) return units[unit].player end
--- Return mock classification.
---@param unit string Nameplate token.
---@return string classification
function UnitClassification(unit) return units[unit].classification end
--- Return mock effective levels.
---@param unit string Unit token.
---@return number level
function UnitEffectiveLevel(unit) return unit == "player" and 80 or units[unit].level end
--- Return mock lieutenant status.
---@param unit string Nameplate token.
---@return boolean lieutenant
function UnitIsLieutenant(unit) return units[unit].lieutenant end
--- Return mock faction reaction.
---@param unit string Nameplate token.
---@return number reaction
function UnitReaction(unit) return units[unit].reaction end
--- Return mock hostility.
---@param unit string Nameplate token.
---@return boolean enemy
function UnitIsEnemy(unit) return units[unit].enemy end
--- Return mock mana availability.
---@param unit string Nameplate token.
---@return boolean mana
function UnitHasPowerType(unit) return units[unit].mana end
C_NamePlate = {
  --- Return a visible plate by token.
  ---@param unit string Nameplate token.
  ---@return table|nil plate
  GetNamePlateForUnit = function(unit) return plates[unit] end,
  --- Return all visible plates.
  ---@return table plates
  GetNamePlates = function()
    local result = {}
    for _, plate in pairs(plates) do result[#result + 1] = plate end
    return result
  end,
}
local object = {}
--- Report an accessible mock frame.
---@return boolean forbidden
function object:IsForbidden() return false end
--- Read the mock frame level.
---@return number level
function object:GetFrameLevel() return self.level or 5 end
--- Set the mock frame level.
---@param level number Frame level.
function object:SetFrameLevel(level) self.level = level end
--- Record frame parenting.
---@param parent table Parent.
function object:SetParent(parent) self.parent = parent end
--- Clear anchors.
function object:ClearAllPoints() self.points = {}; self.target = nil end
--- Record the health-bar anchor.
---@param target table Anchor.
function object:SetAllPoints(target) self.target = target end
--- Record one edge anchor for the expanded glow.
---@param point string Anchor point.
---@param target table Anchor target.
---@param relativePoint string Target point.
---@param x number Horizontal offset.
---@param y number Vertical offset.
function object:SetPoint(point, target, relativePoint, x, y)
  self.points[point] = { target = target, relativePoint = relativePoint, x = x, y = y }
end
--- Read the native selection artwork.
---@return string|nil atlas
function object:GetAtlas() return self.atlas end
--- Record the copied selection artwork.
---@param atlas string Atlas name.
function object:SetAtlas(atlas) self.atlas = atlas end
--- Record the glow's blending mode.
---@param mode string Blend mode.
function object:SetBlendMode(mode) self.blend = mode end
--- Record a category's chosen color.
---@param r number Red.
---@param g number Green.
---@param b number Blue.
---@param a number Alpha.
function object:SetVertexColor(r, g, b, a) self.r, self.g, self.b, self.a = r, g, b, a end
--- Show a mock overlay.
function object:Show() self.shown = true end
--- Hide a mock overlay.
function object:Hide() self.shown = false end
--- Create a mock texture on a health bar.
---@param _ string|nil Name.
---@param layer string Draw layer.
---@param _2 string|nil Template.
---@param sublevel number Draw sublevel.
---@return table texture
function object:CreateTexture(_, layer, _2, sublevel)
  local texture = setmetatable({ parent = self, layer = layer, sublevel = sublevel }, { __index = object })
  textures[#textures + 1] = texture
  return texture
end
--- Create an attackable enemy and a native health bar.
---@param token string Nameplate token.
---@param classification string Unit classification.
---@param level number Effective level.
---@param mana boolean Whether the unit uses mana.
local function addUnit(token, classification, level, mana)
  units[token] = { classification = classification, level = level, mana = mana,
    attackable = true, player = false, reaction = 3, enemy = true }
  local border = setmetatable({ atlas = "UI-HUD-Nameplates-Selected", shown = false }, { __index = object })
  local health = setmetatable({ selectedBorder = border }, { __index = object })
  local host = setmetatable({ HealthBarsContainer = { healthBar = health } }, { __index = object })
  plates[token] = setmetatable({ namePlateUnitToken = token, UnitFrame = host }, { __index = object })
end
--- Return the visible overlay anchored to a unit.
---@param token string Nameplate token.
---@param sublevel number|nil Layer to look up, defaulting to the outline.
---@return table|nil texture
local function overlay(token, sublevel)
  local health = plates[token].UnitFrame.HealthBarsContainer.healthBar
  for _, texture in ipairs(textures) do
    if texture.shown and texture.parent == health and texture.sublevel == (sublevel or -2) then return texture end
  end
end

assert(loadfile("Nameplates.lua"))()
assert(loadfile("Nameplates_Highlights.lua"))()
module:OnInitialize()
assert(not module:IsEnabled() and next(module.events) == nil)
addUnit("nameplate1", "elite", 80, true)
module:SetEnabled(true)
assert(module:IsEnabled() and module.events.PLAYER_ENTERING_WORLD)
assert(not module.events.NAME_PLATE_UNIT_ADDED and #textures == 0)
instanceType = "party"
module:Refresh()
local first = overlay("nameplate1")
local firstGlow = overlay("nameplate1", -1)
local border = plates.nameplate1.UnitFrame.HealthBarsContainer.healthBar.selectedBorder
assert(module.events.NAME_PLATE_UNIT_ADDED and first.r == 2)
assert(first.atlas == border.atlas and first.target == border and first.layer == "OVERLAY" and first.sublevel == -2)
assert(firstGlow.atlas == border.atlas and firstGlow.blend == "ADD" and firstGlow.r == first.r and firstGlow.a == 0.8)
assert(firstGlow.points.TOPLEFT.target == border and firstGlow.points.TOPLEFT.x == -2
  and firstGlow.points.TOPLEFT.y == 2 and firstGlow.points.BOTTOMRIGHT.x == 2
  and firstGlow.points.BOTTOMRIGHT.y == -2)
assert(not border.shown and border.r == nil)

addUnit("nameplate2", "elite", 81, false)
module:OnPlateAdded("NAME_PLATE_UNIT_ADDED", "nameplate2")
assert(overlay("nameplate2").r == 3)
units.nameplate2.level, units.nameplate2.mana = 82, true
module:OnFactionChanged("UNIT_FACTION", "nameplate2")
assert(not overlay("nameplate2"))
units.nameplate2.lieutenant = true
module:OnFactionChanged("UNIT_FACTION", "nameplate2")
assert(overlay("nameplate2").r == 3)
units.nameplate2.level = -1
module:OnFactionChanged("UNIT_FACTION", "nameplate2")
assert(not overlay("nameplate2"))

addUnit("nameplate3", "normal", 80, true)
module:OnPlateAdded("NAME_PLATE_UNIT_ADDED", "nameplate3")
assert(not overlay("nameplate3"))
units.nameplate3.reaction, units.nameplate3.enemy = 4, false
module:OnFactionChanged("UNIT_FACTION", "nameplate3")
assert(not overlay("nameplate3"))
units.nameplate3.classification = secret
module:OnFactionChanged("UNIT_FACTION", "nameplate3")
assert(not overlay("nameplate3"))
units.nameplate3.classification, units.nameplate3.reaction, units.nameplate3.enemy = "elite", 3, true
units.nameplate3.mana = false
module:OnFactionChanged("UNIT_FACTION", "nameplate3")
assert(not overlay("nameplate3"))
units.nameplate3.level, units.nameplate3.mana = secret, true
module:OnFactionChanged("UNIT_FACTION", "nameplate3")
assert(overlay("nameplate3").r == 2)
units.nameplate3.level, units.nameplate3.mana = 80, true
profile.colors.caster.r = 0.25
module:Refresh()
assert(overlay("nameplate3").r == 0.25)
assert(overlay("nameplate3", -1).r == 0.25)
assert(profile.colors.enemy.r == 1 and profile.colors.boss.r == 4)

local removed = overlay("nameplate3")
local removedGlow = overlay("nameplate3", -1)
module:OnPlateRemoved("NAME_PLATE_UNIT_REMOVED", "nameplate3")
assert(not removed.shown and not removedGlow.shown)
addUnit("nameplate4", "elite", 80, true)
module:OnPlateAdded("NAME_PLATE_UNIT_ADDED", "nameplate4")
assert(overlay("nameplate4") == removed)
assert(overlay("nameplate4", -1) == removedGlow)
addUnit("nameplate6", "elite", 80, true)
local border6 = plates.nameplate6.UnitFrame.HealthBarsContainer.healthBar.selectedBorder
border6.atlas = "other-client-selection"
module:OnPlateAdded("NAME_PLATE_UNIT_ADDED", "nameplate6")
assert(overlay("nameplate6").atlas == "other-client-selection")
NamePlateConstants = { SELECTED_BORDER_ATLAS = "default-selection" }
border6.atlas = secret
module:OnFactionChanged("UNIT_FACTION", "nameplate6")
assert(overlay("nameplate6").atlas == "default-selection")
addUnit("nameplate5", "elite", 80, true)
plates.nameplate5.UnitFrame.HealthBarsContainer.healthBar.selectedBorder = nil
module:OnPlateAdded("NAME_PLATE_UNIT_ADDED", "nameplate5")
module:OnFactionChanged("UNIT_FACTION", "nameplate5")
assert(not overlay("nameplate5") and #notices == 1)
plates.nameplate5 = nil
profile.highlightEnemies = false
module:Refresh()
assert(next(module.events) == nil and not removed.shown and not removedGlow.shown)
assert(not profile.raiseCastingNameplates)
profile.highlightEnemies = true
module:Refresh()
profile.enabled = false
callbacks.OnProfileChanged()
assert(not module:IsEnabled() and next(module.events) == nil and not removed.shown and not removedGlow.shown)
assert(not profile.raiseCastingNameplates)

-- Cast raising shares plate events with highlights, but is gated by the module.
profile.raiseCastingNameplates, profile.highlightEnemies = true, false
module:Refresh()
assert(next(module.events) == nil)
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
assert(not ticker)
profile.enabled = true
callbacks.OnProfileChanged()
assert(module:IsEnabled() and module.events.UNIT_SPELLCAST_START == "OnCastStart"
  and module.events.NAME_PLATE_UNIT_ADDED == "OnPlateAdded" and not module.events.UNIT_FACTION)
local frame = plates.nameplate1.UnitFrame
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
assert(frame:GetFrameLevel() > 5 and ticker.interval == 0.2)
local firstTicker = ticker
profile.highlightEnemies = true
module:Refresh()
assert(module.events.UNIT_SPELLCAST_START and module.events.UNIT_FACTION)
assert(not firstTicker.cancelled and frame:GetFrameLevel() > 5)
module:OnCastStop("UNIT_SPELLCAST_STOP", "nameplate1")
assert(firstTicker.cancelled and frame:GetFrameLevel() == 5)

module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
local secondTicker = ticker
frame:SetFrameLevel(12)
secondTicker.callback()
assert(frame:GetFrameLevel() > 12)
profile.raiseCastingNameplates = false
module:Refresh()
assert(secondTicker.cancelled and frame:GetFrameLevel() == 12)
assert(not module.events.UNIT_SPELLCAST_START and module.events.UNIT_FACTION)

profile.raiseCastingNameplates = true
module:Refresh()
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
local thirdTicker = ticker
module:SetEnabled(false)
assert(thirdTicker.cancelled and frame:GetFrameLevel() == 12 and next(module.events) == nil)
assert(profile.raiseCastingNameplates)
module:SetEnabled(true)
assert(module.events.UNIT_SPELLCAST_START)
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
local fourthTicker = ticker
frame:SetFrameLevel(19)
module:SetEnabled(false)
assert(fourthTicker.cancelled and frame:GetFrameLevel() == 19)

module:SetEnabled(true)
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
local profileTicker = ticker
callbacks.OnProfileChanged()
assert(profileTicker.cancelled and frame:GetFrameLevel() == 19 and module.events.UNIT_SPELLCAST_START)

-- A single plate can arrive under both a target token and a nameplate token.
units.target, plates.target = units.nameplate1, plates.nameplate1
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
module:OnCastStart("UNIT_SPELLCAST_START", "target")
local aliasTicker = ticker
module:OnCastStop("UNIT_SPELLCAST_STOP", "nameplate1")
assert(not aliasTicker.cancelled and frame:GetFrameLevel() > 19)
module:OnCastStop("UNIT_SPELLCAST_STOP", "target")
assert(aliasTicker.cancelled and frame:GetFrameLevel() == 19)
units.target, plates.target = nil, nil

-- Missing highlight APIs must not disable the independent casting feature.
local hasPower = UnitHasPowerType
UnitHasPowerType = nil
module:Refresh()
assert(module:IsEnabled() and module.events.UNIT_SPELLCAST_START and not module.events.UNIT_FACTION)
module:OnCastStart("UNIT_SPELLCAST_START", "nameplate1")
assert(frame:GetFrameLevel() > 19)
module:SetEnabled(false)
assert(frame:GetFrameLevel() == 19)
UnitHasPowerType = hasPower

print("Nameplate highlight tests passed")
