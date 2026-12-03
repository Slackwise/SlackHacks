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
  function module:RegisterEvent(event, handler) self.events[event] = handler or true end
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
    --- Report standalone visibility.
    ---@return boolean visible Whether the window is shown.
    function window:IsVisible() return self.shown end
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

do
  local timers, redraws = {}, 0
  C_Timer = {
    After = function(delay, callback) timers[#timers + 1] = { delay = delay, callback = callback } end,
  }
  local originalRefresh = info.RefreshPlayersOnline
  --- Count refreshes without rebuilding the standalone windows.
  function info:RefreshPlayersOnline() redraws = redraws + 1 end
  friendWindow.shown, guildWindow.shown = false, false
  friends.events.FRIENDLIST_UPDATE()
  friends.events.SOCIAL_QUEUE_UPDATE()
  guildies.events.GUILD_ROSTER_UPDATE()
  guildies.events.SOCIAL_QUEUE_UPDATE()
  assert(#timers == 2 and redraws == 0 and timers[1].delay == 0.2 and timers[2].delay == 0.2,
    "Friend and guild event bursts must each defer and coalesce their refresh")
  timers[1].callback()
  timers[2].callback()
  assert(redraws == 2, "Deferred events must refresh both lists, including when stacked")

  friends.events.FRIENDLIST_UPDATE()
  guildies.events.GUILD_ROSTER_UPDATE()
  local oldFriend, oldGuild = timers[3].callback, timers[4].callback
  friends:Disable()
  guildies:Disable()
  friends:Enable()
  guildies:Enable()
  friends.events.FRIENDLIST_UPDATE()
  guildies.events.GUILD_ROSTER_UPDATE()
  local before = redraws
  oldFriend()
  oldGuild()
  assert(redraws == before, "Callbacks from a disabled lifecycle must not run a new lifecycle's refresh early")
  friendWindow.shown, guildWindow.shown = false, false
  timers[5].callback()
  timers[6].callback()
  assert(redraws == before + 2, "New lifecycle callbacks must still refresh both lists")

  local _, refreshFriends = upvalue(friends.events.FRIENDLIST_UPDATE, "refresh")
  friends.events.FRIENDLIST_UPDATE()
  local oldRefresh = timers[#timers].callback
  refreshFriends()
  friends.events.FRIENDLIST_UPDATE()
  before = redraws
  oldRefresh()
  assert(redraws == before, "A superseded refresh timer must not run a newer event's refresh early")
  timers[#timers].callback()
  assert(redraws == before + 1, "The newer event must retain its own delayed refresh")

  local requests = 0
  IsInGuild = function() return true end
  C_GuildInfo = { GuildRoster = function() requests = requests + 1 end }
  guildies.events.PLAYER_ENTERING_WORLD()
  local oldRoster = timers[#timers].callback
  guildies:Disable()
  guildies:Enable()
  guildies.events.PLAYER_ENTERING_WORLD()
  local newRoster = timers[#timers].callback
  guildies.events.GUILD_ROSTER_UPDATE()
  oldRoster()
  newRoster()
  assert(requests == 1, "Only the active lifecycle may request a delayed guild roster")
  info.RefreshPlayersOnline = originalRefresh
end

print("Players Online lifecycle tests passed")
