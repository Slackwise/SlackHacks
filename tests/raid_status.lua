-- Run with Lua 5.1 from the addon root.
SlackHacks = setmetatable({}, { __index = _G })
SlackHacks.Self = SlackHacks
SlackHacks.RUNE_BUFF_IDS = { 1264426 }
SlackHacks.db = { profile = { infoDisplay = { enabled = true, raidStatus = {
  enabled = true, reportDestination = "group", fitToContent = true, width = 655, height = 420,
  onlyRaidLeader = false, difficulties = { lfr = false, normal = true, heroic = true, mythic = true },
  point = "CENTER", relativePoint = "CENTER", x = 0, y = 0,
  food = true, flask = true, rune = false, vantus = false,
  intellect = true, attackPower = false, stamina = false, versatility = false, mastery = false, movement = false,
} } } }

local state = {
  grouped = true, restricted = false, scans = 0, messages = {}, prints = {},
  units = {
    player = { name = "Mage-Realm", class = "MAGE", visible = true, auras = {
      { spellId = 1459, icon = 135932, auraInstanceID = 1 },
      { spellId = 1284617, icon = 136000, auraInstanceID = 2, points = { [9] = 57 } },
      { spellId = 1235108, icon = 967549, auraInstanceID = 3, points = { 165 } },
    } },
    party1 = { name = "Other-Realm", class = "WARRIOR", visible = true, auras = {
      { spellId = 1284617, icon = 136000, auraInstanceID = 4, points = { [9] = 57 } },
    } },
  },
}
local secret = {}
local secretTable = {}

--- Supplies the current instance for eligibility tests.
---@return string name Instance name.
---@return string instanceType Instance type.
---@return number difficulty Difficulty ID.
function GetInstanceInfo() return "Instance", state.instanceType or "none", state.difficulty or 0 end
--- Supplies the current player's leadership status.
---@return boolean leader Whether the player leads the group.
function UnitIsGroupLeader() return state.leader or false end

--- Identifies the simulated restricted value.
---@param value any Value to inspect.
---@return boolean secret Whether it is restricted.
function issecretvalue(value) return value == secret end
--- Identifies simulated inaccessible tables.
---@param value any Value to inspect.
---@return boolean secret Whether the table is inaccessible.
function issecrettable(value) return value == secretTable end
--- Supplies Retail client detection.
---@return boolean retail Whether the client is Retail.
function SlackHacks.isRetail() return true end
--- Identifies the trailing report summary so other assertions can count only per-check lines.
---@param text string Message.
---@return boolean summary Whether the message is the report summary.
local function isSummary(text)
  return text == "Raid Status: All buffs present!"
    or text:find("^Raid Status: %d+/%d+ players have all buffs%.$") ~= nil
end
state.summaries = {}
--- Records user-facing errors, diverting report summaries.
---@param text string Message.
function SlackHacks:Print(text)
  if isSummary(text) then
    state.summaries[#state.summaries + 1] = { text = text, channel = "local" }
    return
  end
  state.prints[#state.prints + 1] = text
end
--- Records sent chat, diverting report summaries.
---@param text string Message.
---@param channel string Chat channel.
local function recordMessage(text, channel)
  if isSummary(text) then
    state.summaries[#state.summaries + 1] = { text = text, channel = channel }
    return
  end
  state.messages[#state.messages + 1] = { text = text, channel = channel }
end
--- Creates a test AceAddon module.
---@return table module Module stub.
function SlackHacks:NewModule()
  local module = { events = {}, active = false }
  --- Activates the module.
  function module:Enable() self.active = true; self:OnEnable() end
  --- Deactivates the module.
  function module:Disable() self.active = false; self:OnDisable() end
  --- Registers a listener.
  ---@param event string Event name.
  function module:RegisterEvent(event) self.events[event] = true end
  --- Removes a listener.
  ---@param event string Event name.
  function module:UnregisterEvent(event) self.events[event] = nil end
  --- Removes all listeners.
  function module:UnregisterAllEvents() self.events = {} end
  --- Registers the slash command.
  function module:RegisterChatCommand() self.command = true end
  --- Removes the slash command.
  function module:UnregisterChatCommand() self.command = false end
  return module
end

LE_PARTY_CATEGORY_INSTANCE = 2
Enum = {}
TextureKitConstants = { UseAtlasSize = true }
ScrollBoxConstants = { RetainScrollPosition = 1 }
C_Secrets = { ShouldAurasBeSecret = function() return state.restricted end }
C_Spell = { GetSpellName = function(id)
  if id == 104280 then return "Well Fed" end
  if id == 237825 then return "Vantus Rune: Boss" end
end, GetSpellTexture = function(id) return id + 10000000 end }
C_UnitAuras = {
  GetAuraDataByIndex = function(unit, index)
    state.scans = state.scans + 1
    return state.units[unit].auras[index]
  end,
  GetAuraDataByAuraInstanceID = function(unit, id)
    for _, aura in ipairs(state.units[unit].auras) do
      if aura.auraInstanceID == id then return aura end
    end
  end,
}
C_ChatInfo = { SendChatMessage = recordMessage }
function IsInRaid() return false end
function InCombatLockdown() return state.combat or false end
function IsInGroup(category)
  if category then return state.instance end
  return state.grouped
end
function GetNumGroupMembers() return state.grouped and 2 or 0 end
function GetUnitName(unit) return state.units[unit].name end
function UnitClass(unit) return "", state.units[unit].class end
function UnitRace(unit) return "", state.units[unit].race or "Human" end
function UnitIsConnected(unit) return state.units[unit].connected ~= false end
function UnitIsVisible(unit) return state.units[unit].visible end
function UnitIsUnit(a, b) return a == b end
function GetReadyCheckStatus(unit) return state.units[unit].ready or "ready" end

local frameMethods = {}
--- Saves a frame script.
---@param key string Script name.
---@param handler function Handler.
function frameMethods:SetScript(key, handler) self.scripts[key] = handler end
--- Marks a frame visible.
function frameMethods:Show() self.shown = true end
--- Marks a frame hidden and runs its hide script.
function frameMethods:Hide()
  self.shown = false
  if self.scripts.OnHide then self.scripts.OnHide(self) end
end
--- Returns frame visibility.
---@return boolean shown Whether visible.
function frameMethods:IsShown() return self.shown end
--- Changes the visibility of a frame.
---@param shown boolean Whether the frame is shown.
function frameMethods:SetShown(shown)
  if shown then self:Show() else self:Hide() end
end
--- Stores frame dimensions.
---@param width number Width.
---@param height number Height.
function frameMethods:SetSize(width, height) self.width, self.height = width, height end
--- Returns the current width.
---@return number width Frame width.
function frameMethods:GetWidth() return self.width end
--- Returns the current height.
---@return number height Frame height.
function frameMethods:GetHeight() return self.height end
--- Returns the frame's simulated left edge.
---@return number|nil left Screen position.
function frameMethods:GetLeft() return self.left end
--- Returns the frame's simulated top edge.
---@return number|nil top Screen position.
function frameMethods:GetTop() return self.top end
--- Records a fitted position.
---@param ... any Anchor arguments.
function frameMethods:SetPoint(...) self.point = { ... } end
--- Returns the recorded anchor.
---@return any anchor Anchor arguments.
function frameMethods:GetPoint() return unpack(self.point or {}) end
--- Sets whether a frame can move.
---@param movable boolean Whether movement is allowed.
function frameMethods:SetMovable(movable) self.movable = movable end
--- Returns whether a frame can move.
---@return boolean movable Whether movement is allowed.
function frameMethods:IsMovable() return self.movable end
--- Records that frame dragging started.
function frameMethods:StartMoving() self.moving = true end
--- Records the bottom hit inset.
---@param _ number Left inset.
---@param _ number Right inset.
---@param _ number Top inset.
---@param bottom number Bottom inset.
function frameMethods:SetHitRectInsets(_, _, _, bottom) self.bottomInset = bottom end
--- Stores an atlas name.
---@param atlas string Atlas name.
function frameMethods:SetAtlas(atlas) self.atlas = atlas end
--- Stores a texture's asset.
---@param texture string|number|nil Asset.
function frameMethods:SetTexture(texture) self.texture = texture end
--- Stores the normal button atlas.
---@param atlas string Atlas name.
function frameMethods:SetNormalAtlas(atlas) self.normal = self.normal or CreateFrame(); self.normal:SetAtlas(atlas) end
--- Stores the pushed button atlas.
---@param atlas string Atlas name.
function frameMethods:SetPushedAtlas(atlas) self.pushed = self.pushed or CreateFrame(); self.pushed:SetAtlas(atlas) end
--- Returns the normal button texture.
---@return table texture Texture stub.
function frameMethods:GetNormalTexture() return self.normal end
--- Returns the pushed button texture.
---@return table texture Texture stub.
function frameMethods:GetPushedTexture() return self.pushed end
--- Returns the highlight button texture.
---@return table texture Texture stub.
function frameMethods:GetHighlightTexture()
  self.highlight = self.highlight or CreateFrame()
  return self.highlight
end
--- Records the resize bounds.
---@param minWidth number Minimum width.
---@param minHeight number Minimum height.
---@param maxWidth number|nil Maximum width.
---@param maxHeight number|nil Maximum height.
function frameMethods:SetResizeBounds(minWidth, minHeight, maxWidth, maxHeight)
  self.bounds = { minWidth, minHeight, maxWidth, maxHeight }
end
--- Records that resizing started.
---@param anchor string Resizing anchor.
function frameMethods:StartSizing(anchor) self.sizing = anchor end
--- Records that moving or resizing stopped.
function frameMethods:StopMovingOrSizing() self.sizing, self.moving = nil, nil end
--- Records a button's state.
---@param buttonState string Button state.
function frameMethods:SetButtonState(buttonState) self.buttonState = buttonState end
--- Creates a texture stub.
---@return table texture Texture stub.
function frameMethods:CreateTexture() return CreateFrame() end
--- Creates a fade group stub.
---@return table group Animation group.
function frameMethods:CreateAnimationGroup()
  return {
    SetToFinalAlpha = function() end,
    CreateAnimation = function() return {
      SetFromAlpha = function() end, SetToAlpha = function() end, SetDuration = function() end,
    } end,
    Play = function() end,
  }
end
--- Reports that the pointer is outside the frame.
---@return boolean hovered Whether the mouse is over the frame.
function frameMethods:IsMouseOver() return false end
--- Saves a font string's text.
---@param value string Text.
function frameMethods:SetText(value) self.text = value end
--- Measures text using a fixed simulated glyph width.
---@return number width Text width.
function frameMethods:GetUnboundedStringWidth() return #(self.text or "") * 6 end
--- Creates a font string stub.
---@return table text Font string.
function frameMethods:CreateFontString() return CreateFrame() end
--- Records a font string color.
---@param r number Red.
---@param g number Green.
---@param b number Blue.
function frameMethods:SetTextColor(r, g, b) self.color = { r, g, b } end
--- Runs the callback for visible rows.
---@param callback function Row callback.
function frameMethods:ForEachFrame(callback)
  for _, row in ipairs(self.rows or {}) do callback(row) end
end
--- Populates the simulated ScrollBox using its initializer.
---@param data table Roster entries.
function frameMethods:SetDataProvider(data)
  self.rows = self.rows or {}
  for i, entry in ipairs(data) do
    local row = self.rows[i] or CreateFrame()
    self.initializer(row, entry)
    self.rows[i] = row
  end
  for i = #self.rows, #data + 1, -1 do self.rows[i] = nil end
end
for _, key in ipairs({ "ClearAllPoints", "SetTexCoord", "SetFrameStrata", "EnableMouse",
  "RegisterForDrag", "SetWidth", "SetJustifyH", "SetWordWrap", "SetClampedToScreen", "SetResizable",
  "SetHeight", "SetAllPoints", "SetUsingParentLevel", "SetAlpha", "SetHighlightAtlas" }) do
  frameMethods[key] = function() end
end
local frameMeta = { __index = frameMethods }
--- Creates a generic UI stub.
---@return table frame UI frame.
function CreateFrame(_, name)
  local frame = setmetatable({ scripts = {}, shown = true }, frameMeta)
  frame.TitleText = setmetatable({ scripts = {} }, frameMeta)
  if name == "SlackHacksRaidStatus" then state.window = frame end
  return frame
end
UIParent = { GetWidth = function() return 1920 end, GetHeight = function() return 1080 end }
--- Captures the cog's menu generator.
---@param parent table Parent window.
---@param generator function Menu generator.
---@return table cog Cog stub.
function SlackHacks.createSettingsCog(parent, generator)
  local cog = CreateFrame()
  cog.generator = generator
  return cog
end
--- Supplies a managed ScrollBox anchor.
---@return table anchor Anchor arguments.
function CreateAnchor(...) return { ... } end
--- Creates a list view stub.
---@return table view List view.
function CreateScrollBoxListLinearView()
  return {
    SetElementExtent = function() end,
    SetElementInitializer = function(self, _, initializer) self.initializer = initializer end,
  }
end
ScrollUtil = {
  InitScrollBoxListWithScrollBar = function(box, _, view) box.initializer = view.initializer end,
  AddManagedScrollBarVisibilityBehavior = function() end,
}
function CreateDataProvider(data) return data end

assert(loadfile("RaidStatus.lua"))()
local module = SlackHacks.RaidStatus
module:Enable()
assert(module.events.READY_CHECK and module.command and not module.events.UNIT_AURA)
assert(type(module.RequestWindow) == "function" and type(module.ToggleWindow) == "function",
  "Window shortcuts must be available before the first report")
module:RequestWindow()
assert(state.window:IsShown() and #state.messages == 0, "Opening the window must not send a report")
module:ToggleWindow()
assert(not state.window:IsShown(), "The window toggle must close a manually opened window")
module:READY_CHECK()
assert(module.events.UNIT_AURA, "A visible window must receive aura events")
assert(#state.messages == 2 and state.messages[1].text == "Raid Status - Flask: Other-Realm"
  and state.messages[2].text == "Raid Status - Arcane Intellect: Other-Realm"
  and state.summaries[#state.summaries].text == "Raid Status: 1/2 players have all buffs."
  and state.summaries[#state.summaries].channel == "PARTY"
  and state.messages[1].channel == "PARTY", "Ready checks should report missing selected buffs and a summary")
local window = state.window
local options = SlackHacks.db.profile.infoDisplay.raidStatus
local headings = { "Food", "Flask", "Rune", "Vantus", "Int", "AP" }
for i, heading in ipairs(headings) do
  assert(window.Headings[i].text == heading, "Available status headings must be visible in order")
end
assert(window.Headings[7].text == "" and not window.ScrollBox.rows[1].Columns[7].Icon:IsShown(),
  "Class buffs without a group provider must not have a column")
assert(not window.ScrollBox.rows[1].Columns[3].Icon:IsShown()
  and window.ScrollBox.rows[1].Columns[3].Text.text == ""
  and window.ScrollBox.rows[1].Columns[5].Icon.texture == 135932
  and window.ScrollBox.rows[1].Columns[5].Icon:IsShown(),
  "Missing buffs must be empty and present buffs must use their aura icons")
local flask = state.units.player.auras[3]
flask.points = { 152 }
state.messages = {}
module:Report()
assert(state.messages[1].text == "Raid Status - Flask: Mage-Realm, Other-Realm",
  "Lower-rank and missing flasks must both be reported distinctly")
assert(window.ScrollBox.rows[1].Columns[2].Icon:IsShown()
  and window.ScrollBox.rows[1].FlaskQuality:IsShown()
  and window.ScrollBox.rows[1].FlaskQuality.atlas == "Professions-Icon-Quality-12-Tier1-Inv",
  "A lower-rank flask must display its native quality icon")
assert(window.ScrollBox.rows[1].Columns[2].Amount.text == 152
  and window.ScrollBox.rows[1].Columns[2].Amount.color[1] == 1
  and window.ScrollBox.rows[1].Columns[1].Amount.text == 57
  and window.ScrollBox.rows[1].Columns[1].Amount.color[2] == 1
  and window.ScrollBox.rows[1].Columns[5].Amount.text == "",
  "Food and flask icons must show their stat amount colored by rank, and other buffs none")
options.flask = false
state.messages = {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Arcane Intellect: Other-Realm",
  "An unchecked flask must not be reported even when its rank is low")
options.flask = true
for _, example in ipairs({
  { {}, "flask strength is unavailable" },
  { secret, "flask quality data is restricted" },
  { secretTable, "flask quality data is restricted" },
  { { secret }, "flask strength is restricted" },
  { { 164 }, "unrecognized flask strength 164" },
}) do
  flask.points = example[1]
  state.messages, state.prints = {}, {}
  module:Report()
  assert(#state.messages == 2 and state.messages[1].text == "Raid Status - Flask: Other-Realm"
    and #state.prints == 1 and state.prints[1]:find("Mage-Realm: could not check Flask", 1, true)
    and state.prints[1]:find(example[2], 1, true)
    and window.ScrollBox.rows[1].Columns[2].Icon:IsShown()
    and not window.ScrollBox.rows[1].FlaskQuality:IsShown()
    and window.ScrollBox.rows[1].Columns[2].Amount.text == ""
    and window.ScrollBox.rows[1].Columns[2].Text.text == "|cffffff00?|r",
    "Unknown flask quality must be explained locally without a group warning")
end
flask.points = nil
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 1
  and state.prints[1]:find("flask quality data is unavailable", 1, true),
  "Missing flask strength must not be interpreted as a known rank")
options.rune = true
state.units.player.auras[#state.units.player.auras + 1] = { spellId = secret, auraInstanceID = 9 }
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 3 and #state.prints == 1
  and state.prints[1]:find("Flask (flask quality data is unavailable)", 1, true)
  and state.prints[1]:find("Augment Rune (some aura details are restricted)", 1, true),
  "Different unknown reasons must be tied to their affected checks in one local message")
table.remove(state.units.player.auras)
options.rune = false
options.flask = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Arcane Intellect: Other-Realm"
  and #state.prints == 0,
  "Unknown flask quality must not affect reports when the flask check is unchecked")
options.flask = true
for _, spellID in ipairs({ 1235057, 1235111, 1235110, 1235108 }) do
  flask.spellId, flask.points = spellID, { 152 }
  state.messages = {}
  module:Report()
  assert(state.messages[1].text == "Raid Status - Flask: Mage-Realm, Other-Realm",
    "Each Midnight combat flask must report a known lower rank")
  flask.points = { 165 }
  state.messages = {}
  module:Report()
  assert(state.messages[1].text == "Raid Status - Flask: Other-Realm",
    "Each Midnight combat flask must accept the maximum rank")
end
flask.points = { 165 }
flask.spellId = 1236763
state.messages = {}
module:Report()
assert(state.messages[1].text == "Raid Status - Flask: Mage-Realm, Other-Realm",
  "Profession phials must not count as raid flasks")
assert(not window.ScrollBox.rows[1].Columns[2].Icon:IsShown() and not window.ScrollBox.rows[1].FlaskQuality:IsShown(),
  "Replacing a combat flask with a profession phial must clear the flask icon and quality")
flask.spellId = 1235108
state.messages = {}
module:Report()
assert(state.messages[1].text == "Raid Status - Flask: Other-Realm"
  and window.ScrollBox.rows[1].Columns[2].Icon:IsShown()
  and window.ScrollBox.rows[1].FlaskQuality:IsShown()
  and window.ScrollBox.rows[1].FlaskQuality.atlas == "Professions-Icon-Quality-12-Tier2-Inv"
  and window.ScrollBox.rows[1].Columns[2].Text.text == "",
  "Maximum-rank flasks must be accepted and displayed without a warning")
flask.points = { 152 }
module:UNIT_AURA("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 3 } })
assert(window.ScrollBox.rows[1].FlaskQuality.atlas == "Professions-Icon-Quality-12-Tier1-Inv",
  "An updated aura must refresh its displayed flask quality")
flask.points = { 165 }
module:UNIT_AURA("UNIT_AURA", "player", { updatedAuraInstanceIDs = { 3 } })
assert(window.ScrollBox.rows[1].FlaskQuality.atlas == "Professions-Icon-Quality-12-Tier2-Inv",
  "An upgraded flask must refresh its displayed quality")
local food = state.units.player.auras[2]
for _, example in ipairs({
  { 1232324, 11, 50 }, { 1284617, 9, 57 }, { 1232313, 9, 22 },
  { 1232585, 11, 50 }, { 1232086, 9, 64 },
}) do
  food.spellId, food.points = example[1], { [example[2]] = example[3] - 1 }
  state.messages, state.prints = {}, {}
  module:Report()
  assert(state.messages[1].text == "Raid Status - Food: Mage-Realm (low rank)" and #state.prints == 0,
    "Food below its stat family's maximum must be reported")
  food.points[example[2]] = example[3]
  state.messages, state.prints = {}, {}
  module:Report()
  assert(#state.messages == 2 and #state.prints == 0,
    "Each food family's maximum must be accepted")
end
food.spellId, food.points = 1284617, { [9] = 114 }
state.units.player.race = "Pandaren"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 0, "Pandaren food bonuses must be normalized")
food.points[9] = 112
state.messages = {}
module:Report()
assert(state.messages[1].text == "Raid Status - Food: Mage-Realm (low rank)",
  "Lower-rank Pandaren food must be reported after normalization")
state.units.player.race = secret
food.points[9] = 57
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 1
  and state.prints[1]:find("player race is unavailable", 1, true),
  "An unreadable race must not cause a potentially doubled food bonus to be misclassified")
food.points = secret
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 1
  and state.prints[1]:find("food strength data is restricted", 1, true)
  and window.ScrollBox.rows[1].Columns[1].Icon:IsShown(),
  "Unreadable food quality must stay unknown and preserve the food icon")
food.spellId, food.points = 99999, { [9] = 57 }
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 1 and state.prints[1]:find("food type is not recognized", 1, true),
  "Unrecognized food must not be reported as low quality")
food.spellId, food.points, state.units.player.race = 1284617, { [9] = 57 }, nil
options.flask, options.intellect = false, false
state.units.player.race = "EarthenDwarf"
table.remove(state.units.player.auras, 2)
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and state.summaries[#state.summaries].text == "Raid Status: All buffs present!"
  and #state.prints == 0 and not window.ScrollBox.rows[1].Columns[1].Icon:IsShown()
  and window.ScrollBox.rows[1].Columns[1].Text.text == "|cffaaaaaaN/A|r",
  "Earthen without food must be exempt in reports and visibly marked N/A")
table.insert(state.units.player.auras, 2, food)
food.points = { [9] = 1 }
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and state.summaries[#state.summaries].text == "Raid Status: All buffs present!"
  and #state.prints == 0 and window.ScrollBox.rows[1].Columns[1].Text.text == "|cffaaaaaaN/A|r",
  "Earthen must remain exempt even if an aura is classified as low-quality food")
table.remove(state.units.player.auras, 2)
state.units.player.race = secret
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 1
  and state.prints[1]:find("player race is unavailable for food exemption", 1, true),
  "A player whose race is unreadable must not be falsely reported as missing food")
state.units.player.race = "Human"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Food: Mage-Realm",
  "Non-Earthen players must still be reported when food is missing")
food.points = { [9] = 57 }
table.insert(state.units.player.auras, 2, food)
state.units.player.race, options.flask, options.intellect = nil, true, true
assert(window.width == 475 and window.height == 150 and not window.ResizeButton:IsShown(),
  "The window must fit its columns and rows by default without a resize handle")
window.scripts.OnDragStart(window)
assert(window.moving and window.isMoving, "Dragging must start moving the window")
window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 210, 740)
window.scripts.OnDragStop(window)
assert(not window.moving and not window.isMoving and options.point == "TOPLEFT"
  and options.relativePoint == "BOTTOMLEFT" and options.x == 210 and options.y == 740,
  "Stopping a drag must save the window's anchor")
window.left, window.top = 1800, 30
module:Refresh()
assert(window.point[1] == "TOPLEFT" and window.point[4] == 1445 and window.point[5] == 150,
  "Fitting must keep the window on screen without moving its top-left unnecessarily")
assert(options.x == 1445 and options.y == 150, "Fitting must save the clamped window position")
window.left, window.top = nil, nil
local otherSettings = {}
for key, value in pairs(options) do otherSettings[key] = value end
otherSettings.point, otherSettings.relativePoint, otherSettings.x, otherSettings.y = "CENTER", "CENTER", 50, 60
SlackHacks.db.profile.infoDisplay.raidStatus = otherSettings
module:Refresh()
assert(window.point[1] == "CENTER" and window.point[4] == 50 and window.point[5] == 60
  and options.x == 1445 and options.y == 150,
  "Switching profiles must restore their own positions without overwriting the previous profile")
SlackHacks.db.profile.infoDisplay.raidStatus = options
module:Refresh()
assert(window.point[1] == "TOPLEFT" and window.point[4] == 1445 and window.point[5] == 150,
  "Switching back must restore the previous profile's position")
window.scripts.OnDragStart(window)
window:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300, 700)
window:Hide()
assert(not window.isMoving and not window.moving and options.x == 300 and options.y == 700,
  "Closing while dragging must stop movement and save the position")
module:Show()
state.units.party1.name = string.rep("x", 40)
module:GROUP_ROSTER_UPDATE()
assert(window.width == 577 and window.ScrollBox.rows[2].nameColumnWidth == 262,
  "Fitting must grow the name column for long character names")
state.units.party1.name = "Other-Realm"
module:GROUP_ROSTER_UPDATE()
assert(window.width == 475 and window.ScrollBox.rows[2].nameColumnWidth == 160,
  "Fitting must shrink the name column when the roster changes")
state.units.player.auras[1].icon = secret
module:Refresh()
assert(window.ScrollBox.rows[1].Columns[5].Icon.texture == 10001459,
  "A restricted aura icon must use the readable spell texture")
state.units.player.auras[1].icon = 135932
module:Refresh()
options.food, options.flask, options.rune = false, false, true
module:Refresh()
for i, heading in ipairs(headings) do
  assert(window.Headings[i].text == heading, "Report selections must not change window headings")
end
assert(window.ScrollBox.rows[1].Columns[1].Icon.texture == 136000
  and window.ScrollBox.rows[1].Columns[1].Icon:IsShown()
  and not window.ScrollBox.rows[1].Columns[3].Icon:IsShown(),
  "Report selections must not change displayed statuses")
state.messages = {}
module:Report()
assert(#state.messages == 2 and state.messages[1].text == "Raid Status - Augment Rune: Mage-Realm, Other-Realm"
  and state.messages[2].text == "Raid Status - Arcane Intellect: Other-Realm",
  "Reports must include only selected checks, even when unchecked columns are visible")
options.food, options.flask, options.rune = true, true, false
module:Refresh()
options.attackPower, options.stamina = true, true
state.units.player.auras[#state.units.player.auras + 1] = { spellId = 6673, icon = 132333, auraInstanceID = 8 }
module:Refresh()
assert(window.ScrollBox.rows[1].Columns[6].Icon:IsShown(), "A supplied class buff must show its icon")
state.units.party1.class = "PRIEST"
module:GROUP_ROSTER_UPDATE()
assert(window.Headings[6].text == "Stam" and window.Headings[7].text == ""
  and not window.ScrollBox.rows[1].Columns[6].Icon:IsShown()
  and window.ScrollBox.rows[1].Columns[6].Text.text == ""
  and not window.ScrollBox.rows[1].Columns[7].Icon:IsShown(),
  "Roster changes must replace unavailable columns and clear recycled rows")
table.remove(state.units.player.auras, 4)
state.messages = {}
module:Report()
assert(#state.messages == 3 and state.messages[1].text == "Raid Status - Flask: Other-Realm"
  and state.messages[2].text == "Raid Status - Arcane Intellect: Other-Realm"
  and state.messages[3].text == "Raid Status - Power Word: Fortitude: Mage-Realm, Other-Realm",
  "Reports must include selected available class buffs but not buffs without a provider")
for _, example in ipairs({ { "DRUID", "Vers" }, { "SHAMAN", "Mast" }, { "EVOKER", "Move" } }) do
  state.units.party1.class = example[1]
  module:GROUP_ROSTER_UPDATE()
  assert(window.Headings[6].text == example[2] and window.Headings[7].text == "",
    "Each supported provider must show its own class buff column")
end
state.units.party1.class = secret
module:GROUP_ROSTER_UPDATE()
assert(window.Headings[6].text == "" and not window.ScrollBox.rows[1].Columns[6].Icon:IsShown()
  and #window.ScrollBox.rows == 2 and window.width == 430,
  "An unknown class must not add a provider or remove an otherwise readable member")
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 1
  and state.prints[1]:find("Battle Shout, Power Word: Fortitude", 1, true)
  and state.prints[1]:find("class unavailable for Other-Realm", 1, true),
  "Unknown provider classes must identify affected checks locally, not in group chat")
options.flask, options.intellect, options.attackPower, options.stamina = false, false, false, false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and state.summaries[#state.summaries].text == "Raid Status: All buffs present!" and #state.prints == 0,
  "An unknown provider must not affect reports that only select consumables")
options.flask, options.intellect = true, true
state.units.party1.class = "WARRIOR"
state.units.party1.name = secret
module:GROUP_ROSTER_UPDATE()
assert(window.Headings[6].text == "AP", "A known class must count as a provider even if its name is restricted")
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 1
  and state.prints[1]:find("Could not identify group members: party1", 1, true),
  "Unreadable member names must be identified locally by unit token")
state.units.party1.name = "Other-Realm"
options.attackPower, options.stamina = false, false
module:GROUP_ROSTER_UPDATE()
assert(window.Header.atlas == "ui-damagemeters-header-bar" and window.Background.atlas == "damagemeters-background",
  "Raid Status should use the Damage Meter header and background")
assert(window.ResizeButton:GetNormalTexture().atlas == "damagemeters-scalehandle"
  and window.MinimizeButton:GetNormalTexture().atlas == "ui-questtrackerbutton-collapse-all",
  "Raid Status should use the native resize and collapse controls")
window.scripts.OnEnter()
assert(window.scripts.OnUpdate, "Hovering should emphasize the window controls")
window.scripts.OnUpdate(window)
assert(not window.scripts.OnUpdate, "Hover polling must stop when the pointer leaves")
window.MinimizeButton.scripts.OnClick()
assert(not window.MinimizeContainer:IsShown() and window.bottomInset == window:GetHeight() - 32
  and module.events.UNIT_AURA, "Minimizing should hide the body without stopping live updates or blocking clicks")
window.MinimizeButton.scripts.OnClick()
assert(window.MinimizeContainer:IsShown() and window.bottomInset == 0,
  "Expanding should restore the body and its hit area")
window.ResizeButton.scripts.OnMouseDown(window.ResizeButton, "LeftButton")
assert(not window.sizing and not window.isResizing and options.fitToContent,
  "The resize handle must not resize a fitted window")
module:SetFitToContent(false)
assert(window.ResizeButton:IsShown(), "Disabling fit must show the resize handle")
module:SetFitToContent(true)
assert(not window.ResizeButton:IsShown(), "Enabling fit must hide the resize handle")
module:SetFitToContent(false)
window.ResizeButton.scripts.OnMouseDown(window.ResizeButton, "LeftButton")
assert(window.sizing == "BOTTOMRIGHT" and window.bounds[1] == 475 and window.isResizing
  and not options.fitToContent, "Manual sizing must retain room for visible columns")
window:SetSize(520, 260)
window.ResizeButton.scripts.OnMouseUp(window.ResizeButton, "LeftButton")
assert(not window.sizing and not window.isResizing and options.width == 520 and options.height == 260,
  "Releasing the resize handle must save the manual size")
module:SetFitToContent(true)
assert(window.width == 475 and window.height == 150, "Re-enabling fit must resize the window")
module:SetFitToContent(false)
assert(window.width == 520 and window.height == 260, "Disabling fit must restore the manual size")
state.units.party1.class = "PRIEST"
module:GROUP_ROSTER_UPDATE()
assert(window.width == 520 and window.height == 260, "Roster changes must preserve manual sizing")
state.units.party1.class = "WARRIOR"
module:GROUP_ROSTER_UPDATE()
module:SetFitToContent(true)
window.MinimizeButton.scripts.OnClick()
module:READY_CHECK()
assert(window.MinimizeContainer:IsShown(), "A new ready check should reveal the status window")
local menu = { buttons = {} }
--- Captures the native menu tag.
---@param tag string Menu tag.
function menu:SetTag(tag) self.tag = tag end
--- Captures an action in the cog menu.
---@param label string Button label.
---@param callback function Button action.
function menu:CreateButton(label, callback) self.buttons[label] = callback end
--- Captures a checkbox in the cog menu.
---@param label string Checkbox label.
---@param getter function Current value.
---@param callback function Toggle.
function menu:CreateCheckbox(label, getter, callback) self.buttons[label] = callback end
window.SettingsDropdown.generator(window.SettingsDropdown, menu)
assert(menu.buttons.Report and menu.buttons.Close and menu.buttons["Fit to Content"],
  "The cog must offer fitting, report and close actions")
menu.buttons["Fit to Content"]()
window.ResizeButton.scripts.OnMouseDown(window.ResizeButton, "LeftButton")
window:SetSize(500, 210)
menu.buttons.Close()
assert(not window:IsShown() and not module.events.UNIT_AURA and not window.sizing and not window.isResizing
  and options.width == 500 and options.height == 210,
  "Closing must stop live updates and save any active resize")
module:Show()
assert(window:IsShown() and module.events.UNIT_AURA, "Reopening must restore live aura updates")

local scans = state.scans
module:UNIT_AURA("UNIT_AURA", "party1", { addedAuras = { { spellId = 999, auraInstanceID = 5 } } })
assert(state.scans == scans, "Unrelated aura changes must not rescan the group")
state.units.party1.auras[#state.units.party1.auras + 1] = { spellId = 1459, auraInstanceID = 6 }
module:UNIT_AURA("UNIT_AURA", "party1", { addedAuras = { { spellId = 1459, auraInstanceID = 6 } } })
assert(state.scans > scans, "A relevant aura change must refresh its member")
local rows = state.window.ScrollBox.rows
assert(rows[2].Columns[5].Icon:IsShown() and rows[2].Columns[5].Icon.texture == 10001459,
  "Live changes must show the aura's spell icon when its aura icon is unavailable")
state.units.party1.auras[#state.units.party1.auras + 1] = { spellId = 6673, auraInstanceID = 7 }
module:UNIT_AURA("UNIT_AURA", "party1", { addedAuras = { { spellId = 6673, auraInstanceID = 7 } } })
assert(rows[2].Columns[6].Icon:IsShown() and rows[2].Columns[6].Icon.texture == 10006673,
  "An unchecked report category must still update live in the window")
table.remove(state.units.party1.auras, 3)
module:UNIT_AURA("UNIT_AURA", "party1", { removedAuraInstanceIDs = { 7 } })
assert(not rows[2].Columns[6].Icon:IsShown() and rows[2].Columns[6].Text.text == "",
  "Removing an unchecked aura must empty its column")
state.units.party1.ready = "notready"
module:READY_CHECK_CONFIRM("READY_CHECK_CONFIRM", "party1")
assert(rows[2].Name.text == "Other-Realm"
  and rows[2].ReadyIcon.texture == "Interface\\RaidFrame\\ReadyCheck-NotReady",
  "Ready responses must update the native ready-check icon")
state.units.party1.ready = secret
module:READY_CHECK_CONFIRM("READY_CHECK_CONFIRM", "party1")
assert(not rows[2].ReadyIcon:IsShown() and rows[2].ReadyUnknown.text == "|cffffff00?|r",
  "Restricted ready-check states must remain visibly unknown")
state.units.party1.ready = "notready"
module:READY_CHECK_CONFIRM("READY_CHECK_CONFIRM", "party1")
table.remove(state.units.party1.auras, 2)
module:UNIT_AURA("UNIT_AURA", "party1", { removedAuraInstanceIDs = { 6 } })
assert(not rows[2].Columns[5].Icon:IsShown() and rows[2].Columns[5].Text.text == "",
  "Removing a tracked aura must empty the visible cell")
state.units.party1.auras[#state.units.party1.auras + 1] = { spellId = 1459, auraInstanceID = 6 }
module:UNIT_AURA("UNIT_AURA", "party1", { addedAuras = { { spellId = 1459, auraInstanceID = 6 } } })
state.messages = {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Flask: Other-Realm")

state.units.party1.visible = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 1
  and state.prints[1]:find("Other-Realm: could not check Food, Flask, Arcane Intellect", 1, true)
  and state.prints[1]:find("out of visibility range", 1, true),
  "An inaccessible member and affected checks must be explained only locally")
assert(not window.ScrollBox.rows[2].Columns[1].Icon:IsShown()
  and window.ScrollBox.rows[2].Columns[1].Text.text == "|cffffff00?|r",
  "Unknown cells must remain distinct from missing cells")
state.units.party1.visible = true
state.restricted = true
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 2
  and state.prints[1]:find("Mage-Realm", 1, true)
  and state.prints[2]:find("Other-Realm", 1, true)
  and state.prints[1]:find("aura data is restricted by the client", 1, true),
  "Restricted auras must be explained locally for each affected member")
options.reportDestination = "local"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 2
  and state.prints[1]:find("aura data is restricted", 1, true),
  "Local reports must also include diagnostic details without group chat")
options.reportDestination = "none"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 0, "No Message must suppress diagnostics too")
options.reportDestination = "group"
state.restricted = false

state.messages, state.prints = {}, {}
C_ChatInfo.SendChatMessage = function() return false end
module:Report()
assert(#state.prints == 1 and state.prints[1]:find("could not send", 1, true),
  "Rejected chat messages must be reported to the user")
C_ChatInfo.SendChatMessage = recordMessage
state.messages, state.prints = {}, {}
options.reportDestination = "local"
C_ChatInfo.InChatMessagingLockdown = function() return true end
module:RequestReport()
assert(#state.messages == 0 and #state.prints == 1
  and state.prints[1] == "Raid Status - Flask: Other-Realm",
  "Local reports must print even when group chat is locked down")
local bindingsFile = assert(io.open("Bindings.xml", "r"))
local bindingsXML = bindingsFile:read("*a")
bindingsFile:close()
local bindingAction = bindingsXML:match('<Binding name="SLACKHACKS_RAID_STATUS_REPORT"[^>]*>%s*(.-)%s*</Binding>')
assert(bindingAction, "The Raid Status report must have a Blizzard keybinding")
local toggleAction = bindingsXML:match('<Binding name="SLACKHACKS_RAID_STATUS_WINDOW"[^>]*>%s*(.-)%s*</Binding>')
assert(toggleAction, "The Raid Status window must have a separate Blizzard keybinding")
assert(loadfile("Bindings.lua"))()
assert(BINDING_NAME_SLACKHACKS_RAID_STATUS_REPORT == "Report Raid Status")
assert(BINDING_NAME_SLACKHACKS_RAID_STATUS_WINDOW == "Toggle Raid Status Window")
local messagesBeforeToggle = #state.messages
assert(loadstring(toggleAction))()
assert(not window:IsShown() and not module.events.UNIT_AURA, "The window binding must close the window")
assert(loadstring(toggleAction))()
assert(window:IsShown() and module.events.UNIT_AURA and #state.messages == messagesBeforeToggle,
  "The window binding must reopen the window without reporting")
state.messages, state.prints = {}, {}
assert(loadstring(bindingAction))()
assert(#state.messages == 0 and #state.prints == 1
  and state.prints[1] == "Raid Status - Flask: Other-Realm",
  "The keybinding must immediately run the selected report")
state.messages, state.prints = {}, {}
module:READY_CHECK()
assert(#state.messages == 0 and #state.prints == 1
  and state.prints[1] == "Raid Status - Flask: Other-Realm",
  "Ready checks must use the same local destination")
options.reportDestination = "none"
state.messages, state.prints = {}, {}
local scansBeforeReport = state.scans
module:RequestReport()
assert(#state.messages == 0 and #state.prints == 0 and state.scans == scansBeforeReport,
  "No Message must suppress manual output and avoid its scan")
module:READY_CHECK()
assert(#state.messages == 0 and #state.prints == 0,
  "No Message must suppress automatic output while still opening the window")
options.reportDestination = "invalid"
module:RequestReport()
assert(#state.messages == 0 and state.prints[1]:find("Invalid report destination", 1, true),
  "Invalid destinations must be reported instead of silently sending")
options.reportDestination = "group"
state.messages, state.prints = {}, {}
module:RequestReport()
assert(#state.messages == 0 and state.prints[1]:find("currently unavailable", 1, true),
  "Group reports must surface chat lockdown")
C_ChatInfo.InChatMessagingLockdown = nil
state.instance, state.messages = true, {}
module:RequestReport()
assert(#state.messages == 1 and state.messages[1].channel == "INSTANCE_CHAT",
  "Group reports must retain instance-chat routing")
state.instance = false
options.food, options.flask, options.intellect = false, false, false
state.messages, state.prints = {}, {}
module:Refresh()
for i, heading in ipairs(headings) do
  assert(window.Headings[i].text == heading,
    "An empty report selection must not hide window columns")
end
module:Report()
assert(#state.messages == 0 and state.prints[1]:find("Select at least one", 1, true),
  "An empty selection must not produce a success-shaped group report")
options.food, options.flask, options.intellect = true, true, true

state.units.raid1 = { name = "Low-Realm", class = "MAGE", visible = true, auras = {
  { spellId = 1284617, icon = 136000, auraInstanceID = 101, points = { [9] = 56 } },
  { spellId = 1235108, icon = 967549, auraInstanceID = 102, points = { 152 } },
} }
state.units.raid2 = { name = "Missing-Realm", class = "WARRIOR", visible = true, auras = {} }
IsInRaid = function() return true end
GetNumGroupMembers = function() return 2 end
options.intellect, options.reportDestination = false, "local"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and state.messages[1].channel == "RAID" and state.messages[2].channel == "RAID"
  and state.messages[1].text == "Raid Status - Food: Low-Realm (low rank)"
  and state.messages[2].text == "Raid Status - Flask: Low-Realm"
  and #state.prints == 2 and state.prints[1] == "Raid Status - Food: Missing-Realm"
  and state.prints[2] == "Raid Status - Flask: Missing-Realm",
  "Only confirmed low-quality consumables must override the local destination")
options.reportDestination = "none"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and #state.prints == 0 and state.messages[1].channel == "RAID"
  and state.messages[2].channel == "RAID", "Low-quality consumables must override No Message in a raid")
state.units.raid1.auras[1].points = secret
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Flask: Low-Realm"
  and #state.prints == 0, "Unknown food must never be reported as low or print diagnostics with No Message")
state.units.raid1.auras[1].points = { [9] = 56 }
options.food = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Flask: Low-Realm",
  "Unchecked consumables must not be sent to raid chat")
options.food, options.reportDestination, state.instance = true, "group", true
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 4 and state.messages[1].channel == "INSTANCE_CHAT"
  and state.messages[2].channel == "RAID" and state.messages[3].channel == "INSTANCE_CHAT"
  and state.messages[4].channel == "RAID",
  "Low-quality reports must use raid chat while other reports retain instance routing")
state.instance = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 2 and state.messages[2].channel == "RAID"
  and state.messages[2].text == "Raid Status - Flask: Low-Realm, Missing-Realm",
  "Lower-rank flasks must be listed as missing in one raid line")
assert(state.summaries[#state.summaries].text == "Raid Status: 0/2 players have all buffs."
  and state.summaries[#state.summaries].channel == "RAID",
  "Players with low-rank consumables must not count as fully buffed")
state.units.raid1.auras[1].points = { [9] = 57 }
state.units.raid1.auras[2].points = { 165 }
state.messages, state.summaries = {}, {}
module:Report()
assert(state.summaries[1].text == "Raid Status: 1/2 players have all buffs.",
  "The summary must count fully buffed players out of the raid size")
state.units.raid1.auras[1].points = { [9] = 56 }
state.units.raid1.auras[2].points = { 152 }
options.reportDestination = "none"
state.summaries = {}
module:Report()
assert(#state.summaries == 0, "No Message must suppress the summary")
options.reportDestination = "group"
state.instance = true
options.reportDestination = "local"
state.units.raid2.visible = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 3 and state.messages[3].channel == "RAID"
  and state.messages[3].text == "Raid Status - Could not check players: Missing-Realm"
  and #state.prints == 1 and state.prints[1]:find("out of visibility range", 1, true),
  "An inaccessible player must be reported to raid chat while details remain local")
state.units.raid2.visible, state.units.raid2.connected = true, false
options.reportDestination = "none"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 3 and state.messages[3].text == "Raid Status - Could not check players: Missing-Realm"
  and #state.prints == 0, "Offline players must be reported in raid even with No Message")
state.units.raid2.race = "EarthenDwarf"
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 3 and state.messages[3].text == "Raid Status - Could not check players: Missing-Realm",
  "An Earthen food exemption must not mask unavailable flask checks")
options.flask = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Food: Low-Realm (low rank)",
  "An Earthen with no applicable selected checks must not be called uncheckable")
options.flask, state.units.raid2.race = true, nil
state.units.raid2.connected, state.units.raid2.name = true, secret
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 3 and state.messages[3].text == "Raid Status - Could not check players: raid2",
  "Players with restricted names must be identified by their unit token")
state.units.raid2.name, state.units.raid2.visible = "Missing-Realm", false
options.food, options.flask, options.intellect = false, false, true
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Could not check players: Missing-Realm",
  "Uncheckable players must be reported when only a class buff is selected")
state.messages, state.prints = {}, {}
module:READY_CHECK()
assert(#state.messages == 1 and state.messages[1].text == "Raid Status - Could not check players: Missing-Realm",
  "Ready-check reports must use the freshly scanned roster for uncheckable players")
options.reportDestination = "local"
C_ChatInfo.InChatMessagingLockdown = function() return true end
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints >= 2
  and table.concat(state.prints, "\n"):find("Raid chat messaging is currently unavailable", 1, true)
  and table.concat(state.prints, "\n"):find("out of visibility range", 1, true),
  "A failed raid warning must be reported locally without suppressing diagnostic details")
C_ChatInfo.InChatMessagingLockdown = nil
state.units.raid2.visible = true
options.food, options.flask, options.reportDestination = true, true, "group"
options.intellect, state.instance = true, false

for i = 1, 40 do
  state.units["raid" .. i] = {
    name = ("Player%02d-LongRealm"):format(i), class = i == 1 and "MAGE" or "WARRIOR",
    visible = true, auras = {},
  }
end
IsInRaid = function() return true end
GetNumGroupMembers = function() return 40 end
module:SetFitToContent(true)
state.messages = {}
module:Report()
assert(window.height == 400 and window.width == 475, "Large raids must cap fitted height and scroll")
for _, category in ipairs({ "Food", "Flask", "Arcane Intellect" }) do
  local combined = ""
  for _, message in ipairs(state.messages) do
    assert(#message.text <= 255 and message.channel == "RAID", "Raid messages must fit the chat limit")
    if message.text:find("Raid Status - " .. category .. ": ", 1, true) then
      combined = combined .. message.text
    end
  end
  for i = 1, 40 do
    local name = ("Player%02d-LongRealm"):format(i)
    local start = combined:find(name, 1, true)
    assert(start and not combined:find(name, start + #name, true),
      category .. " must report each missing raid member exactly once")
  end
end
for i = 1, 40 do
  state.units["raid" .. i].auras = {
    { spellId = 1284617, auraInstanceID = i, icon = 136000, points = { [9] = 56 } },
  }
end
options.reportDestination = "none"
state.messages, state.prints = {}, {}
module:Report()
local combined = ""
for _, message in ipairs(state.messages) do
  assert(message.channel == "RAID" and #message.text <= 255, "Low-quality reports must fit raid chat limits")
  combined = combined .. message.text
end
for i = 1, 40 do
  local name = ("Player%02d-LongRealm"):format(i)
  local start = combined:find(name, 1, true)
  assert(start and not combined:find(name, start + #name, true),
    "Split low-quality reports must include each affected player exactly once")
end
assert(#state.messages > 1 and #state.prints == 0, "Large low-quality reports must split without local diagnostics")
state.restricted = true
options.food, options.flask = false, false
state.messages, state.prints = {}, {}
module:Report()
combined = ""
for _, message in ipairs(state.messages) do
  assert(message.channel == "RAID" and #message.text <= 255, "Uncheckable-player warnings must fit raid chat limits")
  combined = combined .. message.text
end
for i = 1, 40 do
  local name = ("Player%02d-LongRealm"):format(i)
  local start = combined:find(name, 1, true)
  assert(start and not combined:find(name, start + #name, true),
    "Split uncheckable-player warnings must include each player exactly once")
end
assert(#state.messages > 1 and #state.prints == 0, "Restricted raid-wide checks must not print local diagnostics with No Message")
state.restricted = false
options.food, options.flask = true, true
options.reportDestination = "group"
IsInRaid = function() return false end
GetNumGroupMembers = function() return state.grouped and 2 or 0 end

state.combat = true
local scansBeforeCombat = state.scans
module:PLAYER_REGEN_DISABLED()
assert(not window:IsShown() and not module.events.UNIT_AURA, "Entering combat must hide the window and unsubscribe")
module:PLAYER_REGEN_DISABLED()
state.messages, state.prints = {}, {}
module:Refresh()
module:UNIT_AURA("UNIT_AURA", "player", nil)
module:RequestWindow()
module:RequestReport()
module:Report()
module:READY_CHECK()
assert(state.scans == scansBeforeCombat and not window:IsShown() and #state.messages == 0
  and state.prints[1]:find("unavailable during combat", 1, true),
  "Combat must block all window and report scans and explain manual requests")
state.combat = false
module:PLAYER_REGEN_ENABLED()
assert(window:IsShown() and module.events.UNIT_AURA and state.scans > scansBeforeCombat,
  "A window open before combat must reopen and refresh afterwards")
window:Hide()
state.combat = true
module:PLAYER_REGEN_DISABLED()
state.combat = false
module:PLAYER_REGEN_ENABLED()
assert(not window:IsShown() and not module.events.UNIT_AURA, "A previously closed window must remain closed")
module:Show()
state.combat = true
module:PLAYER_REGEN_DISABLED()
module:Disable()
state.combat = false
module:PLAYER_REGEN_ENABLED()
assert(not window:IsShown(), "Disabling the module in combat must cancel the pending restore")
module:Enable()

local previousIsInRaid = IsInRaid
IsInRaid = function() return true end
state.instanceType = "raid"
for _, example in ipairs({ { 17, false }, { 14, true }, { 15, true }, { 16, true } }) do
  state.difficulty = example[1]
  assert(module:IsAvailable() == example[2], "Raid difficulty defaults must gate the module")
end
state.difficulty = 17
state.messages, state.summaries = {}, {}
local scansBeforeRestriction = state.scans
module:READY_CHECK()
assert(#state.messages == 0 and #state.summaries == 0 and state.scans == scansBeforeRestriction,
  "Excluded difficulties must not scan or report, including raid-chat overrides")
module:Refresh()
assert(not window:IsShown() and not module.events.UNIT_AURA,
  "Entering an excluded difficulty must hide the window and stop aura events")
options.difficulties.lfr = true
module:Show()
assert(window:IsShown(), "Enabling LFR must allow the window")
options.difficulties.lfr = false
state.instanceType = "none"
assert(module:IsAvailable(), "Outside raid instances the difficulty filter must not apply")
options.onlyRaidLeader = true
state.leader = false
module:GROUP_ROSTER_UPDATE()
assert(not window:IsShown() and not module:IsAvailable(),
  "Losing raid leadership must hide and gate the window")
state.leader = true
assert(module:IsAvailable(), "Raid leaders must be eligible outside raid instances")
IsInRaid = function() return false end
assert(not module:IsAvailable(), "Party leaders must not qualify as raid leaders")
IsInRaid = function() return true end
module:Show()
assert(window:IsShown(), "Gaining leadership must allow the window without re-enabling the module")
state.instanceType, state.difficulty = "raid", 16
options.difficulties.mythic = false
module:Refresh()
assert(not window:IsShown() and not module:IsAvailable(),
  "Difficulty restrictions also apply to the raid leader")
state.prints = {}
module:RequestWindow()
assert(state.prints[1]:find("not enabled for this raid difficulty", 1, true),
  "Restricted manual actions must explain why they cannot run")
options.difficulties.mythic = true
options.onlyRaidLeader, state.instanceType = false, "none"
IsInRaid = previousIsInRaid

state.grouped = false
state.messages, state.prints = {}, {}
module:Report()
assert(#state.messages == 0 and #state.prints == 1, "Solo reports must not send group chat")
options.reportDestination = "local"
state.messages, state.prints, state.summaries = {}, {}, {}
module:RequestReport()
assert(#state.messages == 0 and (#state.prints > 0 or state.summaries[1].channel == "local"),
  "Local reports must work while solo")
options.reportDestination = "group"
module:Disable()
assert(not module.events.READY_CHECK and not module.events.UNIT_AURA and not module.command,
  "Disabling must remove all subscriptions and commands")
SlackHacks.db.profile.infoDisplay.enabled = false
module:Enable()
assert(not module.active and not module.events.READY_CHECK,
  "The Info Display master switch must prevent activation without changing preferences")
assert(options.enabled, "Master disable must preserve the Raid Status preference")
state.prints = {}
module:RequestReport()
assert(#state.prints == 1 and state.prints[1]:find("Enable Info Display", 1, true),
  "A disabled module must explain why a manual shortcut cannot report")
state.prints = {}
module:ToggleWindow()
assert(#state.prints == 1 and state.prints[1]:find("Enable Info Display", 1, true),
  "A disabled module must explain why its window shortcut cannot open")
SlackHacks.db.profile.infoDisplay.enabled = true
assert(loadfile("RaidStatus.lua"))()
local reloadedModule = SlackHacks.RaidStatus
reloadedModule:Enable()
reloadedModule:Show()
local restored = state.window.point
assert(restored[1] == options.point and restored[2] == UIParent and restored[3] == options.relativePoint
  and restored[4] == options.x and restored[5] == options.y,
  "A recreated window must restore its saved position")
reloadedModule:Disable()
print("raid_status: ok")
