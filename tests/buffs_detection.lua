-- Run from the addon root with Lua 5.1: lua tests\buffs_detection.lua
local module = { enabled = true, events = {} }
local now, combat, secure = 100, false, false
local scans, layouts, bagQueries, glowUpdates = 0, 0, 0, 0
local frames, tickers, auras = {}, {}, {}
local secret = {}
local enchantMilliseconds
local settings = {
  enabled = true, categories = { food = true, flask = true, oil = true, rune = true },
  contentTypes = { mythicDungeons = true, nonLfrRaids = true },
  lastUsedItems = { rune = 259085 }, iconSize = 100, iconGap = 5, showGlow = true,
  showIfExpiring = false,
}
SlackHacks = setmetatable({
  Self = {}, db = { profile = { reminders = { enabled = true, buffs = settings } } },
  FOOD_ITEM_NAMES = {}, FLASK_ITEM_NAMES = { "Flask" }, OIL_ITEM_NAMES = {}, RUNE_ITEM_NAMES = {},
  RUNE_BUFF_IDS = { 1264426 }, ITEM_NAMES = {},
}, { __index = _G })

--- Accepts unused client calls.
local function noop() end
--- Returns the mocked addon module.
function SlackHacks.Self:NewModule() return module end
SlackHacks.db.RegisterCallback = noop
--- Reports the module's lifecycle state.
function module:IsEnabled() return self.enabled end
--- Records event subscriptions.
function module:RegisterEvent(event, handler) self.events[event] = handler or true end
--- Removes an event subscription.
function module:UnregisterEvent(event) self.events[event] = nil end
--- Removes all event subscriptions.
function module:UnregisterAllEvents() self.events = {} end
--- Reports simulated combat.
function InCombatLockdown() return combat end
--- Reports simulated time.
function GetTime() return now end
--- Reports enabled raid content.
function IsInInstance() return true, "raid" end
--- Reports normal raid difficulty.
function GetInstanceInfo() return "Raid", "raid", 14 end
--- Reports a group.
function IsInGroup() return true end
IsInRaid = IsInGroup
--- Disables debug content bypass.
function isDebugging() return false end
--- Identifies a restricted test value.
function issecretvalue(value) return value == secret end
--- Clears a table.
function wipe(value) for key in pairs(value) do value[key] = nil end end
log = noop
GameTooltip_Hide = noop
--- Reports the current weapon enchant.
function GetWeaponEnchantInfo() return enchantMilliseconds ~= nil, enchantMilliseconds end
--- Enables native duration labels.
function GetCVarBool() return true end
--- Formats duration labels deterministically.
function SecondsToTimeAbbrev(seconds) return string.format("%.1f", seconds) end
NORMAL_FONT_COLOR = {}
--- Returns a native font color.
function NORMAL_FONT_COLOR:GetRGB() return 1, 1, 1 end
HIGHLIGHT_FONT_COLOR = NORMAL_FONT_COLOR

--- Builds a cosmetic region used by the native icon/menu templates.
---@param parent table Owning frame.
---@return table region Mock region.
local function region(parent)
  local value = { parent = parent }
  for _, key in ipairs({ "ClearAllPoints", "SetPoint", "SetJustifyH", "SetTexCoord", "SetAtlas", "SetTextColor" }) do
    value[key] = noop
  end
  --- Shows a cosmetic region.
  function value:Show() self.shown = true end
  --- Hides a cosmetic region.
  function value:Hide() self.shown = false end
  --- Stores a texture.
  function value:SetTexture(texture) self.texture = texture end
  --- Stores a formatted duration label.
  function value:SetFormattedText(text) self.text = text end
  --- Returns the owning frame.
  function value:GetParent() return self.parent end
  return value
end

--- Creates a mock protected frame, rejecting insecure combat mutations.
---@param kind string Frame type.
---@param name string Global name.
---@param parent table|nil Owning frame.
---@param template string Templates.
---@return table frame Mock frame.
function CreateFrame(kind, name, parent, template)
  local frame = { name = name, parent = parent, attributes = {}, scripts = {}, drivers = {}, shown = true }
  frames[name] = frame
  frame.Icon, frame.TempEnchantBorder = region(frame), region(frame)
  for _, key in ipairs({ "SetMovable", "SetClampedToScreen", "SetDontSavePosition", "RegisterForClicks",
    "SetFrameStrata", "EnableMouse" }) do
    frame[key] = noop
  end
  --- Records a protected attribute.
  function frame:SetAttribute(key, value)
    assert(not combat or secure, "Protected attribute changed in combat")
    self.attributes[key] = value
  end
  --- Records a script.
  function frame:SetScript(key, callback) self.scripts[key] = callback end
  --- Creates a font region.
  function frame:CreateFontString() return region(self) end
  --- Creates a texture region.
  function frame:CreateTexture() return region(self) end
  --- Rejects protected geometry changes during combat.
  local function geometry() assert(not combat, "Protected geometry changed in combat") end
  frame.SetPoint, frame.ClearAllPoints, frame.SetScale = geometry, geometry, geometry
  --- Counts full reminder layouts.
  function frame:SetSize()
    geometry()
    if self.name == "SlackHacksBuffReminders" then layouts = layouts + 1 end
  end
  --- Shows a protected frame.
  function frame:Show() assert(not combat or secure, "Protected show in combat"); self.shown = true end
  --- Hides a protected frame.
  function frame:Hide() assert(not combat or secure, "Protected hide in combat"); self.shown = false end
  --- Reports effective visibility, including the secure parent.
  function frame:IsShown() return self.shown and (not self.parent or self.parent:IsShown()) end
  return frame
end

--- Applies the native visibility driver or secure hide-only menu snippet.
---@param frame table Driven frame.
local function applyDrivers(frame)
  secure = true
  if frame.drivers.visibility then
    if combat then frame:Hide() else frame:Show() end
  end
  if frame.drivers.combat then
    local callback = assert(loadstring(frame.attributes["_onstate-combat"]))
    setfenv(callback, { self = frame, newstate = combat and "combat" or "nocombat" })
    callback()
  end
  secure = false
end
--- Records native secure state rules.
function RegisterStateDriver(frame, state, rule)
  assert(not combat)
  frame.drivers[state] = rule
  applyDrivers(frame)
end
ActionButtonSpellAlertManager = {}
--- Records cosmetic glow updates.
function ActionButtonSpellAlertManager:ShowAlert(button) glowUpdates = glowUpdates + 1; button.glowing = true end
--- Records cosmetic glow removal.
function ActionButtonSpellAlertManager:HideAlert(button) glowUpdates = glowUpdates + 1; button.glowing = false end
C_Item = {
  GetItemIconByID = function(id) return id end,
  GetItemCount = function() bagQueries = bagQueries + 1; return 1 end,
}
C_Timer = {}
--- Captures the sole recurring aura/duration check.
function C_Timer.NewTicker(delay, callback)
  assert(delay == 0.5)
  local ticker = { callback = callback }
  --- Stops future checks.
  function ticker:Cancel() self.cancelled = true end
  tickers[#tickers + 1] = ticker
  return ticker
end
C_UnitAuras = {}
--- Counts scans and rejects any combat aura access.
function C_UnitAuras.GetAuraDataByIndex(unit, index)
  assert(not combat, "Combat must not scan auras")
  if index == 1 then scans = scans + 1 end
  return auras[index]
end
--- Rejects the old event-by-event aura lookup path.
function C_UnitAuras.GetAuraDataByAuraInstanceID() error("Aura events must not query individual auras") end
C_Spell = {}
--- Returns a localized Well Fed spell name.
function C_Spell.GetSpellName() return "Repas nourrissant" end

assert(loadfile("Reminders_Buffs.lua"))()
module:OnInitialize()
module:OnEnable()
assert(#tickers == 1 and module.events.UNIT_AURA and scans == 0)
local container, rune = frames.SlackHacksBuffReminders, frames.SlackHacksBuffReminderrune
assert(not rune:IsShown(), "Wait for a complete initial snapshot before declaring buffs missing")
assert(container.drivers.visibility == "[combat] hide; show")
assert(not rune.attributes.showInCombat and not rune.scripts.PostClick)

--- Advances one scheduled check.
local function tick()
  now = now + 0.5
  assert(not tickers[#tickers].cancelled)
  tickers[#tickers].callback()
end
auras = { secret }
tick()
assert(not rune:IsShown(), "An incomplete initial scan must not display false reminders")
auras = {}
tick()
assert(rune:IsShown(), "An incomplete scan must retry without another aura event")
rune.scripts.PreClick(rune, "LeftButton")
assert(rune:IsShown(), "A click must not claim successful consumption")
local initialScans, initialLayouts, initialGlow = scans, layouts, glowUpdates
for _ = 1, 1000 do module:UNIT_AURA("UNIT_AURA", "player", secret) end
assert(scans == initialScans)
tick()
assert(scans == initialScans + 1, "A burst must produce just one scan per check")
assert(layouts == initialLayouts and glowUpdates == initialGlow, "Unrelated changes must not rebuild layout or glow")
tick()
assert(scans == initialScans + 1, "Unchanged auras must not be rescanned")

auras = {
  { auraInstanceID = 1, name = "Localized flask", spellId = 1235057, expirationTime = now + 3600 },
  { auraInstanceID = 2, name = "Repas nourrissant", spellId = 1232324, expirationTime = now + 3600 },
  { auraInstanceID = 3, name = "Rune", spellId = 1264426, expirationTime = 0 },
}
module:UNIT_AURA("UNIT_AURA", "player")
tick()
assert(not frames.SlackHacksBuffReminderflask:IsShown() and not frames.SlackHacksBuffReminderfood:IsShown()
  and not rune:IsShown(), "Actual localized buff applications must clear the appropriate reminders")
auras = { { auraInstanceID = 9, name = secret, spellId = secret } }
module:UNIT_AURA("UNIT_AURA", "player")
tick()
assert(not rune:IsShown(), "Restricted scans must preserve the known state")
auras = {}
tick()
assert(rune:IsShown(), "Restricted scans must retry when data becomes readable")

for index = 1, 45 do auras[index] = { auraInstanceID = index, name = "Other", spellId = index } end
auras[46] = { auraInstanceID = 46, name = "Flask", spellId = 1235057, expirationTime = now + 1 }
module:UNIT_AURA("UNIT_AURA", "player")
tick()
local flask = frames.SlackHacksBuffReminderflask
assert(not flask:IsShown(), "Matching buffs after the former 40-aura limit must be detected")
tick()
assert(flask:IsShown() and flask.glowing, "Elapsed buffs must warn even when expiring warnings are disabled")
settings.showIfExpiring = true
auras[46].expirationTime = now + 901
module:UNIT_AURA("UNIT_AURA", "player")
tick()
assert(not flask:IsShown(), "Do not warn above the raid's 900-second threshold")
tick()
assert(flask:IsShown() and flask.duration.text == "900.0", "Warn at the exact threshold without another aura event")
initialLayouts = layouts
tick()
assert(layouts == initialLayouts and flask.duration.text == "899.5", "Duration updates must not rebuild layout")
settings.showIfExpiring = false
enchantMilliseconds = 3600000
tick()
assert(not frames.SlackHacksBuffReminderoil:IsShown(), "Oil application must be detected without an aura event")
enchantMilliseconds = nil
tick()
assert(frames.SlackHacksBuffReminderoil:IsShown() and bagQueries == 0)

--- Returns a named closure upvalue.
---@param fn function Closure.
---@param name string Upvalue name.
---@return any value Upvalue value.
local function upvalue(fn, name)
  for index = 1, math.huge do
    local key, value = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then return value end
  end
  error("Missing upvalue: " .. name)
end
local openMenu = upvalue(rune.scripts.PreClick, "openContextMenu")
upvalue(openMenu, "createContextMenu")()
local menu = frames.SlackHacksBuffContextMenu
menu:Show()
local oldTicker = tickers[#tickers]
initialScans = scans
-- Combat entry can fire before lockdown becomes true; stopping must not depend on that flag.
module:PLAYER_REGEN_DISABLED()
assert(oldTicker.cancelled and not module.events.UNIT_AURA)
combat = true
for _, frame in pairs(frames) do applyDrivers(frame) end
assert(not container:IsShown() and not menu:IsShown())
for _, key in ipairs({ "food", "flask", "oil", "rune" }) do
  assert(not frames["SlackHacksBuffReminder" .. key]:IsShown(), "Every category must be hidden in combat")
end
oldTicker.callback()
module:UNIT_AURA("UNIT_AURA", "player")
module:Refresh()
assert(scans == initialScans and #tickers == 1, "Combat must do no scans or restart the timer")
combat = false
for _, frame in pairs(frames) do applyDrivers(frame) end
module:PLAYER_REGEN_ENABLED()
assert(#tickers == 2 and not rune:IsShown(), "Resuming must await a fresh snapshot")
auras = {}
tick()
assert(rune:IsShown())
combat = true
for _, frame in pairs(frames) do applyDrivers(frame) end
module:PLAYER_REGEN_DISABLED()
assert(tickers[2].cancelled and not container:IsShown())
combat = false
for _, frame in pairs(frames) do applyDrivers(frame) end
module:PLAYER_REGEN_ENABLED()
settings.enabled = false
module:Refresh()
assert(tickers[3].cancelled and not module.events.UNIT_AURA and not rune:IsShown())
settings.enabled = true
module:Refresh()
assert(#tickers == 4)
local allCategories = settings.categories
settings.categories = { oil = true }
module:Refresh()
initialScans = scans
auras = { secret }
tick()
assert(scans == initialScans and frames.SlackHacksBuffReminderoil:IsShown(),
  "An oil-only setup must work without any aura enumeration")
settings.categories = {}
module:Refresh()
assert(tickers[4].cancelled and not module.events.UNIT_AURA, "No enabled categories must mean no periodic work")
settings.categories = { oil = true }
module:Refresh()
assert(frames.SlackHacksBuffReminderoil:IsShown(), "Oil-only reminders must not wait for an unnecessary aura snapshot")
settings.categories = allCategories
module:Refresh()
assert(#tickers == 5)
module.enabled = false
module:OnDisable()
assert(tickers[5].cancelled and not next(module.events) and not container:IsShown())
module.enabled = true
module:Refresh()
auras = {}
tick()
combat = true
for _, frame in pairs(frames) do applyDrivers(frame) end
module:PLAYER_REGEN_DISABLED()
module.enabled = false
module:OnDisable()
assert(tickers[6].cancelled and module.events.PLAYER_REGEN_ENABLED == "OnDisable")
combat = false
for _, frame in pairs(frames) do applyDrivers(frame) end
module:OnDisable()
assert(not next(module.events) and not container:IsShown(), "Combat disable must finish cleanup after lockdown")
print("Out-of-combat buff detection and combat pause tests passed")
