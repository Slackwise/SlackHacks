-- Run with Lua 5.1 from the addon root: lua tests/players_online_lifecycle.lua
SlackHacks = setmetatable({}, { __index = _G })
SlackHacks.Self = SlackHacks
SlackHacks.db = { profile = { infoDisplay = {
  enabled = false,
  friendsList = { enabled = false },
  guildieList = { enabled = false },
  playersOnline = { stacked = false, stackOrder = "friends", collapsed = {}, fitToContent = false },
} } }
Enum = { ClubRoleIdentifier = { Owner = 1, Leader = 2, Moderator = 3 } }
ScrollBoxConstants = { RetainScrollPosition = 1 }

--- Supply inline atlas markup.
---@param atlas string Atlas name.
---@return string markup
function CreateAtlasMarkup(atlas) return atlas end
--- Supply inline texture markup.
---@return string markup
function CreateTextureMarkup() return "" end
--- Supply the ScrollBox data provider.
---@param elements table Section entries.
---@return table provider
function CreateDataProvider(elements) return elements end
--- Report a supported client.
---@return boolean supported
function SlackHacks.isRetailOrForever() return true end
--- Ignore window interaction settings in the UI stub.
function SlackHacks.applyListWindowInteraction() end

--- Create a module with AceAddon's separate desired and active states.
---@return table module
function SlackHacks:NewModule()
  local module = { enabledState = false, active = false }
  --- Report the desired state.
  ---@return boolean enabled
  function module:IsEnabled() return self.enabledState end
  --- Set the desired state without changing the active state.
  ---@param enabled boolean Desired state.
  function module:SetEnabledState(enabled) self.enabledState = enabled end
  --- Activate once, as AceAddon does before calling OnEnable.
  function module:Enable()
    self.enabledState = true
    if self.active then return end
    self.active = true
    if self.OnEnable then self:OnEnable() end
  end
  --- Deactivate before calling OnDisable, as AceAddon does.
  function module:Disable()
    self.enabledState = false
    if not self.active then return end
    self.active = false
    if self.OnDisable then self:OnDisable() end
  end
  --- Record an event subscription.
  ---@param event string Event name.
  function module:RegisterEvent(event) self.events[event] = true end
  --- Clear event subscriptions.
  function module:UnregisterAllEvents() self.events = {} end
  module.events = {}
  return module
end

--- Find a named closure upvalue.
---@param fn function Function holding the upvalue.
---@param name string Upvalue name.
---@return number index
---@return any value
local function upvalue(fn, name)
  for i = 1, math.huge do
    local key, value = debug.getupvalue(fn, i)
    if not key then break end
    if key == name then return i, value end
  end
  error("Missing upvalue: " .. name)
end

--- Replace a named closure upvalue.
---@param fn function Function holding the upvalue.
---@param name string Upvalue name.
---@param value any Replacement value.
local function replaceUpvalue(fn, name, value)
  local index = upvalue(fn, name)
  debug.setupvalue(fn, index, value)
end

--- Replace layout operations not relevant to the lifecycle.
local function noop() end

assert(loadfile("InfoDisplay.lua"))()
assert(loadfile("FriendsList.lua"))()
assert(loadfile("GuildieList.lua"))()
local info, friends, guildies = SlackHacks.InfoDisplay, SlackHacks.FriendsList, SlackHacks.GuildieList
local profile = SlackHacks.db.profile.infoDisplay

--- Provide a standalone window that records visibility.
---@return table window
local function standaloneWindow()
  local window = { shown = false }
  --- Update the visible state.
  ---@param shown boolean Whether the window is shown.
  function window:SetShown(shown) self.shown = shown end
  --- Hide the window.
  function window:Hide() self.shown = false end
  return window
end

local friendWindow, guildWindow = standaloneWindow(), standaloneWindow()
for _, item in ipairs({ { friends, friendWindow }, { guildies, guildWindow } }) do
  local list, window = item[1], item[2]
  replaceUpvalue(list.UpdateWindowShown, "window", window)
  for _, name in ipairs({ "applyLayout", "setMinimized", "setOpacity", "setFitToContent" }) do
    replaceUpvalue(list.OnEnable, name, noop)
  end
  --- Supply an empty online list while retaining the real section-building logic.
  ---@return table entries
  function list:GetEntries() return {} end
end

local _, populate = upvalue(info.RefreshPlayersOnline, "populate")
local stackedWindow = { shown = false, Title = {}, ScrollBox = {} }
--- Capture the title.
---@param text string Title text.
function stackedWindow.Title:SetText(text) self.text = text end
--- Capture the visible sections.
---@param sections table ScrollBox data.
function stackedWindow.ScrollBox:SetDataProvider(sections) self.sections = sections end
--- Report the visibility of the combined window.
---@return boolean shown
function stackedWindow:IsShown() return self.shown end
--- Show and populate the combined window like its OnShow handler.
function stackedWindow:Show() self.shown = true; populate() end
--- Hide the combined window.
function stackedWindow:Hide() self.shown = false end
replaceUpvalue(info.RefreshPlayersOnline, "window", stackedWindow)

-- A reset re-enables all modules even though the saved defaults still disable the lists.
friends:Enable()
guildies:Enable()
assert(not friends.active and not guildies.active, "Rejected activation must clear AceAddon's active state")

info:SetEnabled(true)
info:SetStackLists(true)
assert(not stackedWindow.shown, "Stacking without enabled lists must not show a window")
guildies:SetEnabled(true)
assert(guildies.active and guildies.events.GUILD_ROSTER_UPDATE and stackedWindow.shown
  and not guildWindow.shown and #stackedWindow.ScrollBox.sections == 1
  and stackedWindow.ScrollBox.sections[1].key == "guildies",
  "Enabling guildies after reset must initialize and show the stacked section")
friends:SetEnabled(true)
assert(friends.active and friends.events.FRIENDLIST_UPDATE and not friendWindow.shown
  and #stackedWindow.ScrollBox.sections == 2 and stackedWindow.ScrollBox.sections[1].key == "friends"
  and stackedWindow.ScrollBox.sections[2].key == "guildies",
  "Enabling friends must add the second section without toggling stacking")

info:SetEnabled(false)
assert(not stackedWindow.shown and profile.playersOnline.stacked, "Master disable must preserve stacking")
info:SetEnabled(true)
assert(stackedWindow.shown and #stackedWindow.ScrollBox.sections == 2, "Master enable must restore both sections")
guildies:SetEnabled(false)
assert(stackedWindow.shown and #stackedWindow.ScrollBox.sections == 1
  and stackedWindow.ScrollBox.sections[1].key == "friends", "Disabling one list must retain the other section")
friends:SetEnabled(false)
assert(not stackedWindow.shown and not profile.playersOnline.stacked, "Disabling both lists must turn stacking off")

-- Also exercise the reverse enable order and the standalone window path.
friends:SetEnabled(true)
assert(friendWindow.shown and not stackedWindow.shown, "An unstacked enabled list must show its own window")
info:SetStackLists(true)
assert(stackedWindow.shown and not friendWindow.shown, "Stacking must swap to the combined window")
guildies:SetEnabled(true)
assert(guildies.active and #stackedWindow.ScrollBox.sections == 2 and not guildWindow.shown,
  "Enabling guildies second must add its stacked section")
info:SetStackLists(false)
assert(not stackedWindow.shown and friendWindow.shown and guildWindow.shown,
  "Unstacking must restore both standalone windows")

print("Players Online lifecycle tests passed")
