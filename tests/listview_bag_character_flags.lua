-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_character_flags.lua

local profiles = {
  First = { enabled = true, mailRecipients = { [1] = { character = "First-Realm" } } },
  Second = { enabled = true, mailRecipients = { [1] = { character = "Second-Realm" } } },
}
local characters = { One = { listviewBag = {} }, Two = { listviewBag = {} } }
local db = { profile = { listviewBag = profiles.First }, char = characters.One, sv = { char = characters } }
local activeProfile = "First"
--- Return the selected profile.
---@return string profileName Profile name.
function db:GetCurrentProfile() return activeProfile end
SlackHacks = setmetatable({ db = db }, { __index = _G })
SlackHacks.Self = SlackHacks
--- Supply the enabled bag module.
---@return table module Module fixture.
function SlackHacks:NewModule() return { IsEnabled = function() return true end } end
Enum = { ItemClass = {}, ItemQuality = { Common = 1 } }
UIParent = {}
--- Supply the tooltip created during module loading.
---@return table frame Tooltip fixture.
function CreateFrame() return { SetOwner = function() end, SetAllPoints = function() end, Hide = function() end } end
assert(loadfile("ListviewBag.lua"))()

--- Read or replace a closure upvalue.
---@param fn function Function to inspect.
---@param name string Upvalue name.
---@param replacement any|nil Replacement value.
---@return any value Existing value.
local function upvalue(fn, name, replacement)
  for index = 1, math.huge do
    local key, value = debug.getupvalue(fn, index)
    if not key then break end
    if key == name then
      if replacement ~= nil then debug.setupvalue(fn, index, replacement) end
      return value
    end
  end
  error("Missing upvalue: " .. name)
end

local module = SlackHacks.ListviewBag
local settings = upvalue(module.OnBagUpdateDelayed, "settings")
local fields = {
  "protectedItems", "trashItems", "trashItemsOnce", "auctionItems", "auctionItemsOnce",
  "auctionIneligibleOverrides", "bankItems", "bankItemsOnce", "mailItems",
}
local first = settings()
for _, field in ipairs(fields) do first[field].item = field end
first.mailAssignments.item = 1
first.mailQueues.item = { { recipient = 1, remaining = 2 } }
assert(first == settings(), "Asynchronous actions require stable contexts")

db.char = characters.Two
local secondCharacter = settings()
for _, field in ipairs(fields) do
  assert(secondCharacter[field].item == nil, field .. " must be independent across characters")
end
assert(not secondCharacter.mailAssignments.item and not secondCharacter.mailQueues.item)
secondCharacter.protectedItems.other = true
secondCharacter.mailAssignments.other = 1
secondCharacter.mailQueues.other = { { recipient = 1, remaining = 3 } }

db.char, db.profile.listviewBag, activeProfile = characters.One, profiles.Second, "Second"
local secondProfile = settings()
for _, field in ipairs(fields) do
  assert(secondProfile[field].item == field, field .. " must survive a profile switch")
end
assert(not secondProfile.mailAssignments.item and not secondProfile.mailQueues.item,
  "Mail assignments must not resolve against another profile's recipients")
secondProfile.mailAssignments.item = 1
assert(secondProfile.mailRecipients[1].character == "Second-Realm")
db.profile.listviewBag, activeProfile = profiles.First, "First"
local restored = settings()
assert(restored.mailAssignments.item == 1 and restored.mailQueues.item[1].remaining == 2
  and restored.mailRecipients[1].character == "First-Realm")

local openPicker = upvalue(module.OnMailAddonLoaded, "openMailRecipientPicker")
local deleteRecipient = upvalue(openPicker, "deleteMailRecipient")
upvalue(deleteRecipient, "refreshMailSendButton", function() end)
deleteRecipient(restored, 1)
assert(not restored.mailAssignments.item and not restored.mailQueues.item
  and not characters.Two.listviewBag.mailByProfile.First.mailAssignments.other
  and not characters.Two.listviewBag.mailByProfile.First.mailQueues.other,
  "Deleting a shared recipient must remove its assignments for every character")
assert(characters.One.listviewBag.mailByProfile.Second.mailAssignments.item == 1,
  "Deleting a recipient must not touch other profiles")

module:OnRecipientProfileReset("OnProfileCopied", db, "Second")
assert(not characters.One.listviewBag.mailByProfile.First
  and characters.One.listviewBag.mailByProfile.Second.mailAssignments.item == 1,
  "Replacing a recipient list must invalidate only the destination profile's assignments")
module:OnRecipientProfileReset("OnProfileDeleted", db, "Second")
assert(not characters.One.listviewBag.mailByProfile.Second,
  "Deleting a profile must discard its assignments before its name can be reused")
assert(characters.One.listviewBag.protectedItems.item == "protectedItems"
  and characters.Two.listviewBag.protectedItems.other,
  "Recipient changes must not clear character flags")
print("Listview bag character flag tests passed")
