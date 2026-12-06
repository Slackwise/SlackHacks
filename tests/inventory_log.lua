-- Run from the addon root with Lua 5.1: lua tests\inventory_log.lua

do
  local manifest = assert(io.open("embeds.xml", "r"))
  local xml = manifest:read("*a")
  manifest:close()
  local include = assert(xml:match('<Include file="(Libs\\Ace3\\AceTimer%-3%.0\\AceTimer%-3%.0%.xml)"'),
    "Inventory Log's AceTimer dependency must be included without relying on another addon")
  local libraryManifest = assert(io.open(include, "r"))
  local script = assert(libraryManifest:read("*a"):match('<Script file="([^"]+)"'))
  libraryManifest:close()
  assert(loadfile("Libs\\Ace3\\LibStub\\LibStub.lua"))()
  C_Timer = { After = function() end }
  assert(loadfile(include:match("^(.*\\)") .. script))()
  assert(LibStub("AceTimer-3.0", true), "The embedded AceTimer manifest must register the library")
  LibStub, C_Timer = nil, nil
end

do
  local file = assert(io.open("Init.lua", "r"))
  local source = file:read("*a")
  file:close()
  local first = assert(source:find("function Self:OnInitialize()", 1, true))
  local last = assert(source:find("  -- One-time nudge", first, true))
  local startup = assert(loadstring(source:sub(first, last - 1) .. "\nend"))
  local saved = { profiles = { Default = {} } }
  local globals = { SlackHacksDB = saved }
  local env = setmetatable({ Self = {}, _G = globals }, { __index = _G })
  setfenv(startup, env)
  startup()
  local ok, message = pcall(env.Self.OnInitialize, env.Self)
  assert(not ok and message:find("Inventory Log failed to load", 1, true) and globals.SlackHacksDB == saved,
    "A missing Inventory Log module must fail explicitly without resetting saved settings")
  env.Self.InventoryLog = { GetItemIdentity = function() end }
  ok, message = pcall(env.Self.OnInitialize, env.Self)
  assert(not ok and message:find("Listview Bag failed to load", 1, true) and globals.SlackHacksDB == saved,
    "A missing Listview Bag module must fail explicitly without resetting saved settings")
end

local now, bags, equipped, mail, offered, received, hooks = 100, {}, {}, {}, {}, {}, {}
local guildBank = {}
local inbox = {}
local lootUnits, guidTokens, zone, subzone = {}, {}, nil, nil
local cursor, lootItems, lootSources = nil, {}, {}
local frames, callbacks, modules = {}, {}, {}
local inCombat = false
local aceHook, nativeHookCount = nil, 0
local popup, notices = nil, {}
local tradePartner = "Trade Partner-Realm"
StaticPopupDialogs = {}
YES, NO = "Yes", "No"
--- Capture native confirmations without automatically accepting them.
---@param id string Popup identifier.
---@param _ nil Unused format argument.
---@param __ nil Unused format argument.
---@param captured table Confirmation context.
---@return table dialog Confirmation placeholder.
function StaticPopup_Show(id, _, __, captured)
  popup = { id = id, data = captured }
  return {}
end
--- Clear a ledger in place.
---@param values table Saved entries.
function wipe(values) for key in pairs(values) do values[key] = nil end end
local link = "|cffffffff|Hitem:101:0:0|h[Example Item]|h|r"
local variant = "|cff0070dd|Hitem:101:1:0|h[Example Item]|h|r"
local other = "|cffffffff|Hitem:102:0:0|h[Other Item]|h|r"
local merchantBundle = 5
local names = { [link] = "Example Item", [variant] = "Example Item", [other] = "Other Item" }
local arrows, shots, otherProjectile = "item:201", "item:202", "item:203"
local soulShard = "item:6265"
local projectileTypes = { [arrows] = 2, [shots] = 3, [otherProjectile] = 1 }
names[arrows], names[shots], names[otherProjectile] = "Arrows", "Shots", "Other projectile"
names[soulShard] = "Soul Shard"
local legacySelected = link
local data = { entries = {}, actions = {}, bindings = {}, categories = {} }
SlackHacks = setmetatable({ db = {
  char = { inventoryLog = data },
  profile = { inventory = { inventoryLogEnabled = false },
    listviewBag = { customEssentialItems = {}, flagFilters = {} } },
} }, { __index = _G })
SlackHacks.Self = SlackHacks
--- Report whether combat lockdown is active.
---@return boolean active Combat state.
function InCombatLockdown() return inCombat end
--- Reject shared callbacks that cannot be cancelled by the module lifecycle.
---@param callback function Deferred action.
function SlackHacks.runAfterCombat(callback)
  error("Inventory Log must own and cancel its combat retries")
end
--- Report addon-wide enable state independently of child module preferences.
---@return boolean enabled Addon preference.
function SlackHacks:IsEnabled() return self.rootEnabled ~= false end
--- Capture rejected settings and stale confirmations.
---@param message string User-facing notice.
function SlackHacks.prn(message) notices[#notices + 1] = message end
Enum = { ItemClass = {}, ItemQuality = { Common = 1 } }
MenuResponse = { Refresh = 1 }
UISpecialFrames = {}
NUM_BAG_SLOTS, NUM_REAGENTBAG_SLOTS, NUM_BANKBAGSLOTS, BANK_CONTAINER = 4, 1, 7, -1
ERR_TRADE_COMPLETE = "Trade complete."

--- Supply unused native frame methods.
local function noop() end
--- Model Blizzard's native colon-separated item-link splitter.
---@param separator string Native field separator.
---@param text string Item payload.
---@return string ... Item fields, including empty fields.
function strsplit(separator, text)
  assert(separator == ":")
  local fields = {}
  for field in (text .. separator):gmatch("(.-):") do fields[#fields + 1] = field end
  return unpack(fields)
end
--- Supply an inspectable native widget mock.
---@param frameType string|nil Widget type.
---@param name string|nil Global name.
---@param parent table|nil Parent frame.
---@return table widget Mock widget.
local function widget(frameType, name, parent)
  local object = { frameType = frameType, name = name, parent = parent, shown = true, scripts = {}, points = {}, events = {},
    hooks = {}, text = "", verticalScroll = 0 }
  --- Keep irrelevant native methods callable without inventing a legacy-dropdown field.
  setmetatable(object, { __index = function(_, key) if key ~= "legacy" then return noop end end })
  --- Record a widget's size.
  function object:SetSize(width, height) self.width, self.height = width, height end
  --- Record its height.
  function object:SetHeight(height) self.height = height end
  --- Record its width.
  function object:SetWidth(width) self.width = width end
  --- Resolve the scroll viewport from its actual top and bottom anchor offsets.
  ---@return number height Available viewport or explicit widget height.
  function object:GetHeight()
    if self.frameType == "ScrollFrame" then
      return self.parent.height + self.points.TOPLEFT[2] - self.points.BOTTOMRIGHT[2]
    end
    return self.height
  end
  --- Return its width.
  function object:GetWidth() return self.width end
  --- Estimate the full untruncated text width for narrow-quantity behavior.
  ---@return number width Natural text width.
  function object:GetStringWidth() return #self.text * (self.fontSize or 10) / 2 end
  --- Return its global name.
  function object:GetName() return self.name end
  --- Return the native font.
  function object:GetFont() return "mock-font", 10 end
  --- Record the chosen font without changing its inherited native color.
  ---@param font string Font file.
  ---@param size number Font size.
  function object:SetFont(font, size) self.font, self.fontSize = font, size end
  --- Capture explicit font colors on reusable rows.
  ---@param r number Red component.
  ---@param g number Green component.
  ---@param b number Blue component.
  ---@param a number|nil Alpha component.
  function object:SetTextColor(r, g, b, a) self.textColor = { r, g, b, a or 1 } end
  --- Supply the inherited mail color or the most recently assigned color.
  ---@return number r Red component.
  ---@return number g Green component.
  ---@return number b Blue component.
  ---@return number a Alpha component.
  function object:GetTextColor() return unpack(rawget(self, "textColor") or { 0.2, 0.2, 0.2, 1 }) end
  --- Record text.
  function object:SetText(text) self.text = text end
  --- Return text.
  function object:GetText() return self.text end
  --- Record a normal icon.
  function object:SetNormalTexture(texture) self.normalTexture = texture end
  --- Record a row icon.
  function object:SetTexture(texture) self.texture = texture end
  --- Capture a native gradient's orientation and endpoint colors.
  ---@param orientation string Gradient direction.
  ---@param first table Starting color.
  ---@param last table Ending color.
  function object:SetGradient(orientation, first, last) self.gradient = { orientation, first, last } end
  --- Record a native script.
  function object:SetScript(event, handler) self.scripts[event] = handler end
  --- Record a native event subscription.
  ---@param event string Event name.
  function object:RegisterEvent(event) self.events[event] = true end
  --- Remove native event subscriptions.
  function object:UnregisterAllEvents() self.events = {} end
  --- Record a script hook without replacing native behavior.
  function object:HookScript(event, handler) self.hooks[event] = handler end
  --- Record an anchor.
  function object:SetPoint(point, ...) self.points[point] = { ... } end
  --- Clear anchors.
  function object:ClearAllPoints() self.points = {} end
  --- Report visibility.
  function object:IsShown() return self.shown end
  --- Hide a widget.
  function object:Hide() self.shown = false end
  --- Show a widget and dispatch OnShow only on a transition.
  function object:Show()
    local wasShown = self.shown
    self.shown = true
    if not wasShown and self.scripts.OnShow then self.scripts.OnShow(self) end
  end
  --- Record conditional visibility.
  function object:SetShown(shown) self.shown = shown end
  --- Record a scroll child.
  function object:SetScrollChild(child) self.child = child end
  --- Return the viewport offset.
  function object:GetVerticalScroll() return self.verticalScroll end
  --- Change the viewport and dispatch native scrolling hooks.
  function object:SetVerticalScroll(offset)
    self.verticalScroll = offset
    if self.hooks.OnVerticalScroll then self.hooks.OnVerticalScroll(self, offset) end
  end
  --- Create a label.
  ---@param _ string|nil Unused region name.
  ---@param __ string|nil Unused draw layer.
  ---@param fontTemplate string|nil Native font template.
  ---@return table label Mock font string.
  function object:CreateFontString(_, __, fontTemplate)
    local label = widget("FontString", nil, self)
    label.fontTemplate = fontTemplate
    self.labels = rawget(self, "labels") or {}
    self.labels[#self.labels + 1] = label
    return label
  end
  --- Create an icon.
  function object:CreateTexture() return widget("Texture", nil, self) end
  --- Supply the hidden binding-tooltip scan.
  function object:NumLines() return 0 end
  --- Record a dropdown builder.
  function object:SetupMenu(builder) self.menuBuilder = builder end
  --- Record a dropdown label.
  function object:OverrideText(text) self.text = text end
  if name then frames[name] = object end
  return object
end

--- Create native controls and their template regions.
function CreateFrame(frameType, name, parent, template)
  local object = widget(frameType, name, parent)
  object.template = template
  if template == "SimplePanelTemplate" then
    object.Inset, object.Bg = widget(), widget()
  elseif template == "ButtonFrameTemplate" then
    object:SetSize(338, 424)
    object.Inset, object.Bg = widget(), widget()
    object.Inset:Show()
    object.TitleContainer = widget()
    object.TitleContainer.TitleText = widget()
    object.CloseButton = CreateFrame("Button", nil, object, "UIPanelCloseButtonDefaultAnchors")
    --- Set the native title bar's label.
    ---@param title string Window title.
    function object:SetTitle(title) self.TitleContainer.TitleText:SetText(title) end
    --- Set the native portrait asset.
    ---@param asset string Icon path.
    function object:SetPortraitToAsset(asset) self.portraitAsset = asset end
  elseif template == "SearchBoxTemplate" then
    object.Left, object.Middle, object.Right = widget(), widget(), widget()
  elseif template == "ScrollFrameTemplate" then
    object.ScrollBar = widget()
  elseif template == "UIPanelCloseButtonDefaultAnchors" then
    --- Simulate the native close template without altering module preferences.
    ---@param button table Native close button.
    object:SetScript("OnClick", function(button) button.parent:Hide() end)
  elseif template == "GameTooltipTemplate" then
    --- Restore the owner that native tooltip hiding releases.
    ---@param owner table Tooltip owner.
    function object:SetOwner(owner) self.owner = owner end
    --- Model native item processing showing the tooltip and retaining its data.
    ---@param bag number Bag identifier.
    ---@param slot number Slot identifier.
    function object:SetBagItem(bag, slot)
      assert(rawget(self, "owner"), "Each scan must restore the tooltip owner after hiding")
      self:Show()
      self.scanCount = (rawget(self, "scanCount") or 0) + 1
      self.trackedItem = { bag, slot }
      if rawget(self, "failScan") then error("Simulated tooltip failure") end
    end
    --- Release native tooltip data so subsequent updates cannot rebuild the scanned item.
    function object:Hide() self.shown, self.owner, self.trackedItem = false, nil, nil end
    --- Expose one bind-status line when the scenario supplies it.
    ---@return number count Tooltip lines.
    function object:NumLines() return rawget(self, "scanText") and 1 or 0 end
    _G[name .. "TextLeft1"] = {
      --- Read the captured tooltip text before native hiding clears its data.
      ---@return string|nil text Bind-status text.
      GetText = function() return rawget(object, "scanText") end,
    }
  end
  return object
end
--- Match the native no-footer inset anchors.
---@param frame table ButtonFrameTemplate window.
function ButtonFrameTemplate_HideButtonBar(frame)
  frame.buttonBarHidden = true
  frame.Inset:SetPoint("TOPLEFT", 4, -60)
  frame.Inset:SetPoint("BOTTOMRIGHT", -6, 4)
end
UIParent = widget(); UIParent:SetSize(1200, 1200)
MerchantFrame, BankFrame, GuildBankFrame, TradeFrame = widget(), widget(), widget(), widget()
GameFontHighlightSmall = widget()
MailTextFontNormal, ChatFontNormal = widget(), widget()
GREEN_FONT_COLOR = { r = 0, g = 1, b = 0 }
RED_FONT_COLOR = { r = 1, g = 0.1, b = 0.1 }
--- Supply native gradient colors without introducing a texture renderer.
---@param r number Red component.
---@param g number Green component.
---@param b number Blue component.
---@param a number Alpha component.
---@return table color RGBA components.
function CreateColor(r, g, b, a) return { r = r, g = g, b = b, a = a } end
GameTooltip = widget()
--- Capture tooltip links and reset supplemental lines between hovered items.
---@param itemLink string Saved item link.
function GameTooltip:SetHyperlink(itemLink) self.link, self.lines = itemLink, {} end
--- Capture the complete transfer destination/source in the item tooltip.
---@param text string Supplemental tooltip line.
function GameTooltip:AddLine(text)
  self.lines = rawget(self, "lines") or {}
  self.lines[#self.lines + 1] = text
end
GameTooltip_Hide = noop
HandleModifiedItemClick = noop
SearchBoxTemplate_OnTextChanged = noop
MenuUtil = { CreateContextMenu = noop }
--- Supply the current clock.
function GetTime() return now end
--- Supply deterministic saved timestamps.
function time() return 1700000000 + now end
date = os.date
--- Supply no optional configuration registry.
function LibStub() return nil end
--- Supply client branches used by the shared classifier.
function SlackHacks.isRetail() return true end
--- Supply the non-Forever client.
function SlackHacks.isForever() return false end
--- Include the reagent bag.
function SlackHacks.isRetailOrForever() return true end
--- Supply isolated Ace modules.
function SlackHacks:NewModule(name)
  local result = { events = {}, timers = {} }
  modules[name] = result
  --- Report the module lifecycle state.
  function result:IsEnabled() return self.enabled ~= false end
  --- Set a desired module state without activating it.
  ---@param enabled boolean Desired state.
  function result:SetEnabledState(enabled) self.enabled = enabled end
  --- Activate the module as AceAddon does, independently of its desired state.
  ---@return boolean changed Whether activation occurred.
  function result:Enable()
    self.enabled = true
    if self.active then return false end
    self.active = true
    if self.OnEnable then self:OnEnable() end
    return true
  end
  --- Stop the module while preserving its saved configuration.
  ---@return boolean changed Whether deactivation occurred.
  function result:Disable()
    self.enabled = false
    if not self.active then return false end
    self.active = false
    if self.OnDisable then self:OnDisable() end
    return true
  end
  --- Record event registration.
  function result:RegisterEvent(event, method)
    assert(type(self[method]) == "function", "AceEvent requires an existing handler: " .. method)
    self.events[event] = method
  end
  --- Record a coalesced timer.
  function result:ScheduleTimer(method, delay)
    local timer = { method = method, delay = delay }
    self.timers[#self.timers + 1] = timer
    return timer
  end
  --- Record periodic maintenance independently of debug preferences.
  function result:ScheduleRepeatingTimer(method, delay)
    self.repeating = { method = method, delay = delay }
  end
  --- Record timer cancellation.
  function result:CancelTimer(timer) timer.cancelled = true end
  --- Remove event registrations when disabled.
  function result:UnregisterAllEvents() self.events = {} end
  --- Remove temporary event handling once pending work completes.
  ---@param event string Native event.
  function result:UnregisterEvent(event) self.events[event] = nil end
  --- Cancel all module timers when disabled.
  function result:CancelAllTimers()
    for _, timer in ipairs(self.timers) do timer.cancelled = true end
    if self.repeating then self.repeating.cancelled = true end
  end
  if name == "InventoryLog" then aceHook:Embed(result) end
  return result
end
--- Record AceDB profile lifecycle callbacks.
function SlackHacks.db.RegisterCallback(receiver, event, method) callbacks[event] = method end
SlackHacks.db.UnregisterAllCallbacks = noop
--- Capture post-hooks without executing or replacing protected APIs.
function hooksecurefunc(target, name, callback)
  nativeHookCount = nativeHookCount + 1
  if type(target) == "string" then
    local previous = hooks[target]
    --- Dispatch Blizzard's permanent secure hook chain, including deactivated AceHook wrappers.
    ---@param ... any Native request arguments.
    hooks[target] = function(...)
      if previous then previous(...) end
      name(...)
    end
  else
    hooks[target] = hooks[target] or {}
    local previous = hooks[target][name]
    --- Dispatch native object-method hooks without replacing earlier wrappers.
    ---@param ... any Native request arguments.
    hooks[target][name] = function(...)
      if previous then previous(...) end
      callback(...)
    end
  end
end
--- Allow the real AceHook library to inspect the mocked native functions.
---@return boolean secure Whether the mocked function is protected.
function issecurevariable() return false end
C_Item = {}
local questTitles = { [277] = "An Example Quest", [98310] = "Gleaning Our Future", [98282] = "Alchemical Hazards" }
local questTitleLoads = {}
C_QuestLog = {
  --- Supply cached localized quest titles.
  ---@param questID number Quest ID.
  ---@return string|nil title Cached title.
  GetTitleForQuestID = function(questID) return questTitles[questID] end,
  --- Capture asynchronous requests for missing quest titles.
  ---@param questID number Quest ID.
  RequestLoadQuestByID = function(questID) questTitleLoads[#questTitleLoads + 1] = questID end,
}
--- Supply native item metadata to the real bag classifier.
function C_Item.GetItemInfo(itemLink)
  return names[itemLink], itemLink, itemLink == variant and 3 or 1, 10, 1, "", "", itemLink == other and 1 or 20, "",
    "item-icon", 1, projectileTypes[itemLink] and 6 or 0, projectileTypes[itemLink] or 0, 0, 0, nil, false
end
--- Supply instant item types even when the full item cache is unavailable.
---@param itemLink string Item link.
---@return number itemID Item identifier.
---@return string itemType Item type.
---@return string itemSubtype Item subtype.
---@return string equipLoc Equipment slot.
---@return string icon Item icon.
---@return number classID Item class.
---@return number subclassID Item subclass.
function C_Item.GetItemInfoInstant(itemLink)
  return 201, "", "", "", "icon", projectileTypes[itemLink] and 6 or 0, projectileTypes[itemLink] or 0
end
LOOT_ITEM_CREATED_SELF, LOOT_ITEM_CREATED_SELF_MULTIPLE = "You create: %s.", "You create: %sx%d."
C_Container = { UseContainerItem = noop }
--- Supply current bag capacity.
function C_Container.GetContainerNumSlots(bag) return #(bags[bag] or {}) end
--- Supply a current bag stack.
function C_Container.GetContainerItemInfo(bag, slot) return (bags[bag] or {})[slot] end
--- Supply accessible guild-bank tab count.
---@return number tabs Guild-bank tabs.
function GetNumGuildBankTabs() return #guildBank end
--- Supply an accessible guild-bank slot hyperlink.
---@param tab number Guild-bank tab.
---@param slot number Slot within the tab.
---@return string|nil link Item hyperlink.
function GetGuildBankItemLink(tab, slot)
  local item = guildBank[tab] and guildBank[tab][slot]
  return item and item.hyperlink
end
--- Supply the native guild-bank stack count.
---@param tab number Guild-bank tab.
---@param slot number Slot within the tab.
---@return nil icon Unused icon.
---@return number|nil count Stack count.
function GetGuildBankItemInfo(tab, slot)
  local item = guildBank[tab] and guildBank[tab][slot]
  return nil, item and item.stackCount
end
--- Supply equipped items, which must not be mistaken for losses.
function GetInventoryItemLink(unit, slot) return equipped[slot] end
--- Supply equipped item quantities.
function GetInventoryItemCount() return 1 end
--- Supply a staged mail link.
function GetSendMailItemLink(slot) return mail[slot] and mail[slot].link end
--- Supply native mail attachment counts (the fourth return value).
function GetSendMailItem(slot) return "name", 101, "icon", mail[slot].count end
--- Supply staged outgoing trade links.
function GetTradePlayerItemLink(slot) return offered[slot] and offered[slot].link end
--- Supply staged outgoing trade quantities.
function GetTradePlayerItemInfo(slot) return "name", "icon", offered[slot].count end
--- Supply the other player's trade links.
function GetTradeTargetItemLink(slot) return received[slot] and received[slot].link end
--- Supply the other player's trade quantities.
function GetTradeTargetItemInfo(slot) return "name", "icon", received[slot].count end
--- Supply the client-formatted partner name while the trade unit is available.
---@param unit string Native unit token.
---@return string|nil name Trade partner.
function SlackHacks.unitFullName(unit) assert(unit == "NPC"); return tradePartner end
--- Supply cursor ownership.
function GetCursorInfo() if cursor then return "item", 101, cursor end end
DeleteCursorItem, SendMail, PostAuction, BuyMerchantItem = noop, noop, noop, noop
TakeInboxItem, AutoLootMailItem = noop, noop
--- Supply the visible inbox message count.
---@return number count Messages in the mailbox.
function GetInboxNumItems() return #inbox end
--- Supply the sender from the native inbox header before pickup or reindexing.
---@param index number Message index.
---@return nil packageIcon Unused package icon.
---@return nil stationeryIcon Unused stationery icon.
---@return string|nil sender Sender name.
function GetInboxHeaderInfo(index) return nil, nil, inbox[index] and inbox[index].sender end
--- Supply exact attachment links before a native pickup request.
---@param index number Message index.
---@param slot number Attachment slot.
---@return string|nil link Attachment link.
function GetInboxItemLink(index, slot)
  local item = inbox[index] and inbox[index][slot]
  return item and item.link
end
--- Supply native inbox attachment quantities.
---@param index number Message index.
---@param slot number Attachment slot.
---@return string|nil name Attachment name.
---@return number|nil itemID Item identity.
---@return string|nil icon Item icon.
---@return number|nil count Attachment quantity.
function GetInboxItem(index, slot)
  local item = inbox[index] and inbox[index][slot]
  if item then return "Inbox item", 101, "icon", item.count end
end
--- Supply the catalog link after a native vendor purchase request.
---@param index number Merchant item index.
---@return string link Merchant item.
function GetMerchantItemLink(index) assert(index == 1); return link end
--- Supply legacy vendor bundle quantities.
---@param index number Merchant item index.
---@return string name Item name.
---@return string icon Item icon.
---@return number price Bundle price.
---@return number quantity Default bundle size.
function GetMerchantItemInfo(index) assert(index == 1); return "Merchant item", "icon", 1, merchantBundle end
--- Supply the native legacy sell-slot item identity without removing it from the bags.
function GetAuctionSellItemInfo()
  return "name", "icon", 5, 1, true, 1, 1, 20, 5, 101, "legacy-guid"
end
--- Resolve the exact selected legacy auction variant.
function C_Item.GetItemLinkByGUID() return legacySelected end
C_MerchantFrame = { SellAllJunkItems = noop }
--- Supply modern vendor bundle quantities.
---@param index number Merchant item index.
---@return table info Vendor catalog information.
function C_MerchantFrame.GetItemInfo(index) assert(index == 1); return { stackCount = merchantBundle } end
C_AuctionHouse = { PostItem = noop, PostCommodity = noop, ConfirmPostItem = noop, ConfirmPostCommodity = noop }
--- Supply current loot slots.
function GetNumLootItems() return #lootItems end
--- Supply loot links before they clear.
function GetLootSlotLink(slot) return lootItems[slot].link end
--- Supply loot quantities.
function GetLootSlotInfo(slot) return "icon", "name", lootItems[slot].count end
--- Supply corpse/node source GUID and quantity pairs.
---@param slot number Loot slot index.
---@return string|nil guid First source identity.
---@return number|nil count Quantity from the first source.
function GetLootSourceInfo(slot)
  if type(lootSources[slot]) == "table" then return unpack(lootSources[slot]) end
  return lootSources[slot], lootItems[slot].count
end
local secretLootValue, secretLootChecks = {}, 0
--- Emulate Blizzard's restricted values and record checks before their use.
---@param value any Native API value.
---@return boolean secret Whether this is the restricted test value.
function issecretvalue(value)
  if value == secretLootValue then secretLootChecks = secretLootChecks + 1; return true end
  return false
end
--- Resolve native unit GUIDs available while looting.
---@param unit string Unit token.
---@return string|nil guid Unit identity.
function UnitGUID(unit)
  assert(not issecretvalue or not issecretvalue(unit), "Secret unit tokens must not be passed to UnitGUID")
  return lootUnits[unit] and lootUnits[unit].guid
end
--- Resolve native names without substituting an unrelated target.
---@param unit string Unit token.
---@return string|nil name Unit name.
function UnitName(unit) return lootUnits[unit] and lootUnits[unit].name end
--- Supply modern GUID-to-token lookups when a source is still available.
---@param guid string Unit identity.
---@return string|nil unit Native unit token.
function UnitTokenFromGUID(guid) return guidTokens[guid] end
--- Supply the current native zone.
---@return string|nil zone Zone name.
function GetRealZoneText() return zone end
--- Supply the legacy zone fallback.
---@return string|nil zone Zone name.
function GetZoneText() return zone end
--- Supply the current native subzone.
---@return string|nil subzone Subzone name.
function GetSubZoneText() return subzone end
C_Spell = {}
--- Supply localized native gathering spell names.
function C_Spell.GetSpellName(spellID) return tostring(spellID) end

do
  local registry = LibStub
  LibStub = nil
  assert(loadfile("Libs\\Ace3\\LibStub\\LibStub.lua"))()
  assert(loadfile("Libs\\Ace3\\AceHook-3.0\\AceHook-3.0.lua"))()
  aceHook = LibStub("AceHook-3.0")
  LibStub = registry
end
-- The deferred scheduler owns cancellable native timers; keep them visible to lifecycle tests.
C_Timer = {
  NewTimer = function(delay, callback)
    local timer = { delay = delay, callback = callback }
    function timer:Cancel() self.cancelled = true end
    local log = modules.InventoryLog
    log.timers[#log.timers + 1] = timer
    return timer
  end,
}
local schedulerFrames, nativeCreateFrame = {}, CreateFrame
--- Capture frames created by deferred work.
---@param ... any Native frame arguments.
---@return table frame Mock frame.
function CreateFrame(...)
  local frame = nativeCreateFrame(...)
  schedulerFrames[#schedulerFrames + 1] = frame
  return frame
end
assert(loadfile("Scheduler.lua"))()
assert(loadfile("ListviewBag.lua"))()
assert(loadfile("InventoryLog.lua"))()
local log = SlackHacks.InventoryLog
log:OnInitialize()
assert(not log:IsEnabled() and not log.active, "The opt-in Ace3 module must start disabled")
assert(not next(log.events) and not next(log.timers) and nativeHookCount == 0,
  "A disabled module must not register native events, timers, or request hooks at startup")
log:Enable()
assert(not log.active and not log:IsObserving() and not next(log.events) and nativeHookCount == 0,
  "An Ace3 enable attempt with logging turned off must fully disable again without installing observers")
log:Open()
assert(not frames.SlackHacksInventoryLogFrame and not log:IsLoggingEnabled()
  and popup.id == "SLACKHACKS_ENABLE_INVENTORY_LOG",
  "Opening a disabled ledger must ask first without even creating its window")

--- Make one stack.
---@param itemLink string Link.
---@param count number Quantity.
---@return table item Container information.
local function stack(itemLink, count)
  return { hyperlink = itemLink, stackCount = count, quality = 1, isBound = false }
end
--- Start a scenario with a clean ledger and a stable inventory.
---@param count number Initial quantity.
local function reset(count)
  bags, equipped, mail, offered, received = { [0] = { stack(link, count) } }, {}, {}, {}, {}
  guildBank = {}
  inbox = {}
  inCombat = false
  lootUnits, guidTokens, zone, subzone = {}, {}, nil, nil
  if MailFrame then MailFrame:Hide() end
  cursor = nil
  tradePartner = "Trade Partner-Realm"
  data.entries, data.actions, data.bindings, data.categories = {}, {}, {}, {}
  MerchantFrame:Hide(); BankFrame:Hide(); GuildBankFrame:Hide(); TradeFrame:Hide()
  log:GetSettings().actionsToLog = {}
  log:GetSettings().sourcesToLog = {}
  log:GetSettings().entriesToKeep = 3000
  log:SetLoggingEnabled(true)
end
--- Check an exact committed action and quantity.
---@param index number Entry index.
---@param action string Expected action.
---@param quantity number Expected quantity.
---@param direction number Expected sign.
local function check(index, action, quantity, direction)
  local entry = data.entries[index]
  assert(entry and entry.action == action and entry.quantity == quantity and entry.direction == direction,
    "Incorrect committed action at entry " .. index)
end

reset(5)
log:Expect("Looted", link, 1, 1)
bags[0][1].stackCount = 6
local queuedReconcile, timerCount = log.timers[#log.timers], #log.timers
log:QueueReconcile()
assert(#log.timers == timerCount, "Reconciliation notifications must coalesce into one deferred timer")
queuedReconcile.callback()
check(1, "Looted", 1, 1)
log:QueueReconcile()
assert(#log.timers == timerCount + 1, "A completed reconciliation must allow a new timer")

reset(5)
do
  local scanner = frames.SlackHacksListviewBagScanTooltip
  assert(not scanner:IsShown() and not rawget(scanner, "trackedItem"),
    "Inventory baselines must release the scanner instead of leaving an invisible tooltip active")
  local oldAccountBound = ITEM_ACCOUNTBOUND
  ITEM_ACCOUNTBOUND, scanner.scanText = "Account Bound", "Account Bound"
  local item = SlackHacks.ListviewBag:GetInventoryLogMetadata(0, 1, bags[0][1])
  assert(item.binding == "warbound" and not scanner:IsShown() and not rawget(scanner, "trackedItem"),
    "Scanning must preserve bind text and then release native tooltip data")
  scanner.scanText, scanner.failScan = nil, true
  SlackHacks.ListviewBag:GetInventoryLogMetadata(0, 1, bags[0][1])
  assert(not scanner:IsShown() and not rawget(scanner, "trackedItem"),
    "Failed scans must also stop the tooltip's native background processing")
  scanner.failScan, ITEM_ACCOUNTBOUND = nil, oldAccountBound
  item = SlackHacks.ListviewBag:GetInventoryLogMetadata(0, 1, bags[0][1])
  assert(item.binding == "unbound" and not scanner:IsShown(),
    "The next scan must restore ownership and recover without stale binding text")
end
assert(#data.entries == 0, "Enabling must not log possessions as new gains")
log:Expect("Looted", link, 1, 1)
bags[0][1].stackCount = 6
log:Reconcile()
check(1, "Looted", 1, 1)
assert(data.entries[1].category == "consumables" and data.entries[1].binding == "unbound")
log:Reconcile()
assert(#data.entries == 1, "Repeated notifications must not duplicate entries")
bags[0][1].stackCount = 7
log:Reconcile()
assert(#data.entries == 1, "Unmatched inventory gains must not be recorded")
do
  local scanner = frames.SlackHacksListviewBagScanTooltip
  local scans = scanner.scanCount
  local previousItems, previousSources = lootItems, lootSources
  lootItems, lootSources = { { link = other, count = 1 } }, { "Creature-0-1-2-3-4-5" }
  log:OnLootOpened("LOOT_READY")
  log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
  bags[0][2] = stack(other, 1)
  log:Reconcile()
  check(2, "Looted", 1, 1)
  assert(scanner.scanCount > scans and not scanner:IsShown() and not rawget(scanner, "trackedItem"),
    "Looting an uncached item must scan it without leaving native tooltip processing active")
  lootItems, lootSources = previousItems, previousSources
end
do
  local scanner = frames.SlackHacksListviewBagScanTooltip
  local scans, nativeReads = scanner.scanCount, 0
  local previousAPI, oldAccountBound = C_TooltipInfo, ITEM_ACCOUNTBOUND
  ITEM_ACCOUNTBOUND = "Account Bound"
  C_TooltipInfo = {
    --- Return native text without invoking GameTooltip construction or its addon hooks.
    ---@param bag number Bag identifier.
    ---@param slot number Slot identifier.
    ---@return table data Native tooltip lines.
    GetBagItem = function(bag, slot)
      assert(bag == 0 and slot == 3)
      nativeReads = nativeReads + 1
      return { lines = { { leftText = "Example Item" }, {}, { leftText = ITEM_ACCOUNTBOUND } } }
    end,
  }
  local previousItems, previousSources = lootItems, lootSources
  lootItems, lootSources = { { link = variant, count = 1 } }, { "Creature-0-1-2-3-4-5" }
  log:OnLootOpened("LOOT_READY")
  log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
  bags[0][3] = stack(variant, 1)
  log:Reconcile()
  check(3, "Looted", 1, 1)
  assert(data.entries[3].binding == "warbound" and nativeReads == 1 and scanner.scanCount == scans,
    "Looting a new variant must read binding once without constructing any GameTooltip")
  log:Reconcile()
  assert(nativeReads == 1 and scanner.scanCount == scans,
    "Unchanged loot metadata must remain cached across subsequent bag notifications")
  --- Simulate item data that is not yet available from the native tooltip API.
  ---@return nil data Unavailable tooltip data.
  C_TooltipInfo.GetBagItem = function() return nil end
  SlackHacks.ListviewBag:GetInventoryLogMetadata(0, 3, bags[0][3])
  assert(scanner.scanCount == scans, "Unavailable native tooltip data must not invoke tooltip frame hooks")
  C_TooltipInfo, ITEM_ACCOUNTBOUND = previousAPI, oldAccountBound
  lootItems, lootSources = previousItems, previousSources
end
reset(5)
NUM_REAGENTBAG_SLOTS = nil
log:Expect("Looted", other, 2, 1)
bags[5] = { stack(other, 2) }
log:Reconcile()
check(1, "Looted", 2, 1)
assert(data.entries[1].link == other, "Reagent-bag logging must follow the supported client's bag enumeration")
NUM_REAGENTBAG_SLOTS = 1

reset(5)
log:Expect("Sold", link, 2, -1)
bags[0][1].stackCount = 2
log:Reconcile()
check(1, "Sold", 2, -1)
assert(#data.entries == 1, "Unmatched losses beyond a confirmed sale must be ignored")

for _, consumedLink in ipairs({ link, variant, other, arrows, shots, soulShard }) do
  reset(5)
  bags[0] = { stack(consumedLink, 5) }
  log:ResetTracking()
  log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "consume-item", 688)
  bags[0][1].stackCount = 4
  log:Reconcile()
  bags[0][1].stackCount = 2
  log:Reconcile()
  assert(#data.entries == 0, "Spell reagents, Soul Shards, ammo, and direct item consumption must not be logged")
  log:Expect("Purchased", consumedLink, 1, 1)
  bags[0][1].stackCount = 3
  log:Reconcile()
  check(1, "Purchased", 1, 1)
  MerchantFrame:Show()
  hooks[C_Container].UseContainerItem(0, 1)
  bags[0][1].stackCount = 1
  log:Reconcile()
  check(2, "Sold", 2, -1)
  assert(#data.entries == 2, "Ignored consumption must advance the baseline without hiding later confirmed transactions")
end
reset(5)
log:Record({ link = link }, "Unknown", 1, -1)
log:Record({ link = link }, "Used", 1, -1)
assert(#data.entries == 0, "Retired actions must not create entries even through direct recording callbacks")
local historical = { { link = link, name = "Old unknown item", action = "Unknown", quantity = 1 },
  { link = other, name = "Old used item", action = "Used", quantity = 1 } }
data.entries, data.actions.Unknown, data.actions.Used = historical, false, false
log:MigrateCharacterSettings(SlackHacks.db.char)
assert(data.entries == historical and #log:GetFilteredEntries("") == 2
  and historical[1].action == "Unknown" and historical[2].action == "Used",
  "Retired action filters must not hide or delete existing historical entries")

reset(5)
assert(not log.events.CHAT_MSG_LOOT, "Retired creation tracking must not subscribe to loot chat")
log:Record({ link = link }, "Created", 1, 1)
assert(#data.entries == 0, "Created items must not produce new entries")

for _, ammoLink in ipairs({ arrows, shots }) do
  reset(5)
  bags[0] = { stack(ammoLink, 5) }
  log:ResetTracking()
  log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "ammo-fired", 75)
  bags[0][1].stackCount = 3
  log:Reconcile()
  bags[0][1].stackCount = 2
  log:Reconcile()
  assert(#data.entries == 0, "Unattributed arrow and bullet consumption must not create log entries")
  bags[0][1].stackCount = 4
  log:Reconcile()
  assert(#data.entries == 0, "Unattributed ammo gains must also remain unlogged")
  log:Expect("Purchased", ammoLink, 2, 1)
  bags[0][1].stackCount = 6
  log:Reconcile()
  check(1, "Purchased", 2, 1)
  log:Expect("Sold", ammoLink, 1, -1)
  bags[0][1].stackCount = 3
  log:Reconcile()
  check(2, "Sold", 1, -1)
  assert(#data.entries == 2, "Matched ammo transactions must log while unmatched consumption stays suppressed")
  log:Expect("Destroyed", ammoLink, 3, -1)
  bags[0] = {}
  log:Reconcile()
  check(3, "Destroyed", 3, -1)
  assert(#data.entries == 3, "Explicitly destroying the final ammo stack must still be logged")
end
reset(5)
local cachedItemInfo = C_Item.GetItemInfo
--- Simulate ammo whose full item information has not yet loaded.
---@param itemLink string Item link.
---@return any ... Cached item information for other items.
function C_Item.GetItemInfo(itemLink)
  if itemLink ~= arrows then return cachedItemInfo(itemLink) end
end
bags[0] = { stack(arrows, 5) }
log:ResetTracking()
bags[0][1].stackCount = 4
log:Reconcile()
assert(#data.entries == 0, "Ammo consumption must stay suppressed before its full item metadata is cached")
C_Item.GetItemInfo = cachedItemInfo
reset(5)
bags[0] = { stack(otherProjectile, 5) }
log:ResetTracking()
bags[0][1].stackCount = 4
log:Reconcile()
assert(#data.entries == 0, "Unmatched losses of other projectile types must remain unlogged")

reset(5)
log:Expect("Auctioned", link, 5, -1)
log:Reconcile()
assert(#data.entries == 0, "A failed request must not log success")
now = now + 6
bags[0][1].stackCount = 4
log:Reconcile()
assert(#data.entries == 0, "Expired requests must not turn unrelated later losses into records")

reset(5)
MerchantFrame:Show()
hooks[C_Container].UseContainerItem(0, 1)
bags[0][1].stackCount = 3
log:Reconcile()
check(1, "Sold", 2, -1)
reset(5)
log:OnInteraction("MERCHANT_SHOW")
assert(not MerchantFrame:IsShown(), "Automatic-sale coverage must run before the merchant frame is shown")
hooks[C_Container].UseContainerItem(0, 1)
log:Reconcile()
assert(#data.entries == 0, "An automatic sale request without an inventory loss must not log success")
bags[0][1].stackCount = 3
log:Reconcile()
check(1, "Sold", 2, -1)
log:OnInteraction("MERCHANT_SHOW")
log:Reconcile()
assert(#data.entries == 1, "Repeated merchant-open notifications must not duplicate an automatic sale")
reset(5)
log:OnInteraction("MERCHANT_SHOW")
log:OnInteraction("MERCHANT_CLOSED")
hooks[C_Container].UseContainerItem(0, 1)
bags[0][1].stackCount = 4
log:Reconcile()
assert(#data.entries == 0, "Using an item after the merchant closes must not be recorded as Sold")

reset(5)
bags[0][1].quality = 0
log:ResetTracking()
log:OnInteraction("MERCHANT_SHOW")
hooks[C_MerchantFrame].SellAllJunkItems()
bags[0] = {}
log:Reconcile()
check(1, "Sold", 5, -1)

reset(5)
log:OnInteraction("MERCHANT_SHOW")
hooks[C_Container].UseContainerItem(0, 1, true)
bags[0][1].stackCount = 4
log:Reconcile()
assert(#data.entries == 0, "Explicit item use must not be recorded as an automatic sale")

reset(5)
bags[0][1].isBound = true
bags[0][2] = stack(link, 2)
log:ResetTracking()
MerchantFrame:Show()
SlackHacks.db.profile.listviewBag.customEssentialItems[101] = true
hooks[C_Container].UseContainerItem(0, 2)
bags[0][2] = nil
log:Reconcile()
assert(data.entries[1].binding == "unbound" and data.entries[1].category == "consumables",
  "Actions must retain source binding without inheriting Listview Bag's custom Essentials category")
assert(SlackHacks.ListviewBag:GetInventoryLogCategory({ itemID = 6948, classID = 15 }) == "other"
  and SlackHacks.ListviewBag:GetInventoryLogCategory({ itemID = 2901, classID = 2,
    equipLoc = "INVTYPE_WEAPONMAINHAND" }) == "equipment"
  and SlackHacks.ListviewBag:GetInventoryLogCategory({ itemID = 6265, classID = 7,
    isCraftingReagent = true }) == "reagents",
  "Built-in Essentials must retain their normal ledger categories")
SlackHacks.db.profile.listviewBag.customEssentialItems[101] = nil
reset(5)
MerchantFrame:Show()
bags[0][1].quality = 0
log:ResetTracking()
hooks[C_MerchantFrame].SellAllJunkItems()
bags[0] = {}
log:Reconcile()
check(1, "Sold", 5, -1)
reset(1)
equipped[1], bags[0] = link, {}
log:Reconcile()
assert(#data.entries == 0, "Equipping an item is neither a gain nor a loss")

reset(5)
mail[1], bags[0] = { link = link, count = 5 }, {}
log:Reconcile()
assert(#data.entries == 0, "Attaching items is not successful mail")
hooks.SendMail("Failed-Recipient")
mail, bags[0] = {}, { stack(link, 5) }
log:OnMailFailed()
log:Reconcile()
assert(#data.entries == 0, "Failed mail must not create gains or losses")
mail[1], bags[0] = { link = link, count = 5 }, {}
log:Reconcile()
hooks.SendMail("Mail Recipient-Realm")
mail = {}
now = now + 20
log:Reconcile()
assert(#data.entries == 0, "Submitted mail must remain in escrow until success or failure")
log:OnMailSuccess()
log:Reconcile()
check(1, "Sent", 5, -1)
assert(data.entries[1].category == "consumables", "Staging must preserve captured filtering metadata")
assert(data.entries[1].counterparty == "Mail Recipient-Realm",
  "Confirmed mail must retain the recipient submitted with its attachments, not the failed draft")

reset(5)
do
  local originalRead, scans = C_Container.GetContainerNumSlots, 0
  --- Count inventory scans while confirming outgoing and empty transfers.
  ---@param bag number Bag identifier.
  ---@return number slots Number of bag slots.
  function C_Container.GetContainerNumSlots(bag)
    if bag == 0 then scans = scans + 1 end
    return originalRead(bag)
  end
  log:ConfirmTransfers("Sent", {}, -1)
  log:ConfirmTransfers("Trade Received", {}, 1)
  log:ConfirmTransfers("Sent", { { link = link, count = 2 } }, -1, "Recipient")
  C_Container.GetContainerNumSlots = originalRead
  check(1, "Sent", 2, -1)
  assert(scans == 0, "Empty and outgoing confirmed transfers must not rescan the inventory")
end

-- Open All can start after inbox data arrived before Blizzard showed the mailbox frame.
reset(5)
MailFrame = widget()
MailFrame:Hide()
inbox = { { sender = "Other Character-Realm", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_INBOX_UPDATE")
MailFrame:Show()
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
log:Reconcile()
check(1, "Mail", 1, 1)
assert(data.entries[1].counterparty == "Other Character-Realm",
  "Open All must capture live attachments and their sender when the earlier inbox cache was empty")

reset(5)
MailFrame:Show()
inbox = { { sender = "Bulk Sender-Realm" } }
log:OnInboxUpdate("MAIL_SHOW")
inbox[1][1] = { link = link, count = 1 }
hooks.AutoLootMailItem(1)
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
check(1, "Mail", 1, 1)
assert(data.entries[1].counterparty == "Bulk Sender-Realm",
  "Bulk pickup must refresh a cached message whose attachment metadata was not yet available")

reset(5)
MailFrame:Show()
inbox = { { sender = "Bulk Sender-Realm", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
inbox[1][2] = { link = other, count = 2 }
hooks.AutoLootMailItem(1)
bags[0][1].stackCount, bags[0][2] = 6, stack(other, 2)
log:OnAcquiredBagUpdate()
local partial = {}
for _, entry in ipairs(data.entries) do partial[entry.link] = entry end
assert(#data.entries == 2 and partial[link] and partial[other] and partial[other].quantity == 2,
  "Bulk pickup must refresh missing attachments even when another attachment was already cached")

reset(5)
MailFrame:Show()
inbox = { { sender = "First Sender-Realm", { link = link, count = 1 } },
  { sender = "Second Sender-Realm", { link = other, count = 2 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
table.remove(inbox, 1)
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount, bags[0][2] = 6, stack(other, 2)
log:OnAcquiredBagUpdate()
local reindexed = {}
for _, entry in ipairs(data.entries) do reindexed[entry.link] = entry end
assert(#data.entries == 2 and reindexed[link] and reindexed[other]
  and reindexed[link].counterparty == "First Sender-Realm"
  and reindexed[other].counterparty == "Second Sender-Realm",
  "Open All must identify a reindexed message even before the inbox update event")

reset(5)
MailFrame:Show()
inbox = { { sender = "Same Sender-Realm", { link = link, count = 1 } },
  { sender = "Same Sender-Realm", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
table.remove(inbox, 1)
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount = 7
log:OnAcquiredBagUpdate()
assert(#data.entries == 2 and data.entries[1].quantity == 1 and data.entries[2].quantity == 1,
  "Reindexed identical messages from the same sender must have separate request tokens")

reset(5)
MailFrame:Show()
inbox = { { sender = "Original Sender-Realm", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
inbox[1][1] = nil
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
assert(#data.entries == 1 and data.entries[1].counterparty == "Original Sender-Realm",
  "A post-hook must retain cached attachment data if native pickup already hid the slot")

reset(5)
MailFrame:Show()
inbox = { { sender = "Money Sender-Realm" } }
log:OnInboxUpdate("MAIL_SHOW")
local beforeMoneyNotices = #notices
hooks.AutoLootMailItem(1)
log:Reconcile()
assert(#data.entries == 0 and #notices == beforeMoneyNotices,
  "Refreshing a money-only message must not invent an item receipt or report an attachment error")

-- FrameXML's receive limit is sixteen, even before its lazy-loaded constants become available.
reset(5)
MailFrame:Show()
inbox = { { sender = "Other Character-Realm", [16] = { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 16)
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
check(1, "Mail", 1, 1)
assert(data.entries[1].counterparty == "Other Character-Realm",
  "Native Open All must record receive slots beyond the twelve outgoing attachment slots")

-- A pickup-time refresh must preserve the request token for other pending attachments.
reset(5)
MailFrame:Show()
inbox = { { sender = "Bulk Sender-Realm", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
inbox[1][2] = { link = variant, count = 1 }
hooks.TakeInboxItem(1, 2)
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount, bags[0][2] = 6, stack(variant, 1)
log:OnAcquiredBagUpdate()
assert(#data.entries == 2, "Refreshing a missing slot must not duplicate already requested attachments")
bags[0][1].stackCount = 7
log:Reconcile()
assert(#data.entries == 2, "A refreshed request token must not attribute a later unrelated gain to mail")

reset(5)
MailFrame = widget()
MailFrame:SetHeight(424)
inbox = { { sender = "Mail Sender-Realm", { link = link, count = 5 } } }
log:OnInboxUpdate("MAIL_SHOW")
assert(#data.entries == 0, "Opening mail must not count unclaimed attachments as received")
hooks.TakeInboxItem(1)
log:OnInboxUpdate("MAIL_INBOX_UPDATE")
hooks.TakeInboxItem(1, 1)
assert(#data.entries == 0, "Repeated pickup requests must wait for an actual inventory gain")
inbox[1][1] = nil
inbox[1].sender = "Unrelated Sender-Realm"
log:OnInboxUpdate("MAIL_INBOX_UPDATE")
bags[0][1].stackCount = 10
log:OnAcquiredBagUpdate()
check(1, "Mail", 5, 1)
assert(data.entries[1].counterparty == "Mail Sender-Realm",
  "Received mail must retain the sender captured before pickup rather than a later header or outgoing recipient")
bags[0][1].stackCount = 15
log:Reconcile()
assert(#data.entries == 1, "Repeated pickup clicks must not leave duplicate mail correlations")

reset(5)
MailFrame:Show()
inbox = { { sender = "First Sender-Realm", { link = link, count = 5 } },
  { sender = "Second Sender-Realm", { link = link, count = 5 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.AutoLootMailItem(1)
table.remove(inbox, 1)
log:OnInboxUpdate("MAIL_INBOX_UPDATE")
hooks.AutoLootMailItem(1)
bags[0][1].stackCount = 15
log:OnAcquiredBagUpdate()
check(1, "Mail", 5, 1)
check(2, "Mail", 5, 1)
assert(#data.entries == 2, "Reindexed identical messages must retain separate pickup requests")
assert(data.entries[1].counterparty == "First Sender-Realm" and data.entries[2].counterparty == "Second Sender-Realm",
  "Reindexed identical attachments must keep the sender associated with each pickup")

reset(5)
MailFrame:Show()
inbox = { { sender = "Bulk Sender-Realm", { link = variant, count = 2 }, { link = other, count = 3 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.AutoLootMailItem(1)
inbox[1] = {}
log:OnInboxUpdate("MAIL_INBOX_UPDATE")
bags[0][2], bags[0][3] = stack(variant, 2), stack(other, 3)
log:OnAcquiredBagUpdate()
local claimed = {}
for _, entry in ipairs(data.entries) do claimed[entry.link] = entry end
assert(#data.entries == 2 and claimed[variant].action == "Mail" and claimed[variant].quantity == 2
  and claimed[other].action == "Mail" and claimed[other].quantity == 3
  and claimed[variant].counterparty == "Bulk Sender-Realm" and claimed[other].counterparty == "Bulk Sender-Realm",
  "Bulk mail pickup must attribute each exact attachment and its quantity")

reset(5)
MailFrame:Show()
inbox = { { { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
log:Reconcile()
assert(#data.entries == 0, "A failed pickup must not record received mail")
now = now + 6
bags[0][1].stackCount = 6
log:Reconcile()
assert(#data.entries == 0, "An expired pickup must not label a later unrelated gain as received mail")

reset(5)
MailFrame:Show()
inbox = { { { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
inbox = {}
log:OnInboxUpdate("MAIL_INBOX_UPDATE")
bags[0][1].stackCount = 6
log:Reconcile()
assert(#data.entries == 0, "Removing mail without requesting a pickup must not create a received entry")

reset(5)
MailFrame:Show()
inbox = { { { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
log:GetSettings().sourcesToLog.Mail = false
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "Disabling Mail recording must suppress received attachments")
log:Record({ link = link }, "Sent", 1, -1, "Still Enabled-Realm")
assert(#data.entries == 0, "Disabling Mail must suppress both received and sent items")

reset(5)
MailFrame:Show()
log:GetSettings().sourcesToLog.Mail = false
inbox = { { sender = "THE Auction House", { link = link, count = 2 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount = 7
log:OnAcquiredBagUpdate()
check(1, "Auction", 2, 1)
assert(#data.entries == 1 and data.entries[1].counterparty == "THE Auction House",
  "Auction-house mail must be classified once as Auction even when ordinary mail recording is disabled")
MerchantFrame:Show()
hooks[C_Container].UseContainerItem(0, 1)
bags[0] = {}
log:Reconcile()
check(2, "Sold", 7, -1)
assert(#data.entries == 2, "An immediate resale must not erase the auction receipt")

reset(5)
MailFrame:Show()
log:GetSettings().sourcesToLog["Auction House"] = false
inbox = { { sender = "Auction House", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "Disabling Auction House must not relabel an auction attachment as received mail")
log:Record({ link = link }, "Auctioned", 1, -1)
assert(#data.entries == 0, "Disabling Auction House must also suppress listings")

reset(5)
MailFrame:Show()
inbox = { { sender = "Auction House", { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
log:Reconcile()
assert(#data.entries == 0, "An unsuccessful auction-mail pickup must not create a record")
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
check(1, "Auction", 1, 1)
data.actions.Auction = false
assert(#log:GetFilteredEntries("") == 0, "Auction purchases must have a separate display filter")

reset(5)
MailFrame:Show()
inbox = { { { link = link, count = 1 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
log:OnInboxUpdate("MAIL_CLOSED")
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
check(1, "Mail", 1, 1)
MerchantFrame:Show()
hooks[C_Container].UseContainerItem(0, 1)
bags[0] = {}
log:Reconcile()
check(2, "Sold", 6, -1)
assert(#data.entries == 2, "Received mail must be captured before an immediate resale hides its gain")
MailFrame = nil

reset(5)
tradePartner = "Cancelled Partner-Realm"
log:OnInteraction("TRADE_SHOW")
offered[1], bags[0] = { link = link, count = 5 }, {}
received[1] = { link = other, count = 2 }
log:OnTradeUpdated()
log:Reconcile()
assert(#data.entries == 0, "Offering a trade is not a successful trade")
log:OnInteraction("TRADE_CLOSED")
offered, received = {}, {}
bags[0] = { stack(link, 5) }
log:Reconcile()
assert(#data.entries == 0, "Cancelled trades must not create activity")
tradePartner = "Confirmed Partner-Realm"
log:OnInteraction("TRADE_SHOW")
offered[1], received[1], bags[0] = { link = link, count = 5 }, { link = other, count = 2 }, {}
log:OnTradeUpdated()
log:Reconcile()
log:OnInteraction("TRADE_CLOSED")
tradePartner = nil
offered, received, bags[0] = {}, {}, { stack(other, 2) }
log:OnInfoMessage("UI_INFO_MESSAGE", 0, ERR_TRADE_COMPLETE)
log:Reconcile()
local traded = {}
for _, entry in ipairs(data.entries) do traded[entry.link] = entry end
assert(#data.entries == 2 and traded[link].action == "Traded" and traded[link].direction == -1
  and traded[other].action == "Trade Received" and traded[other].quantity == 2 and traded[other].direction == 1)
assert(traded[link].counterparty == "Confirmed Partner-Realm"
  and traded[other].counterparty == "Confirmed Partner-Realm",
  "Both confirmed trade directions must retain the partner after the window and NPC unit disappear")

reset(5)
tradePartner = nil
log:OnInteraction("TRADE_SHOW")
offered[1], received[1], bags[0] = { link = link, count = 5 }, { link = link, count = 5 }, {}
tradePartner = "Late Partner-Realm"
log:OnTradeUpdated()
log:Reconcile()
log:OnInteraction("TRADE_CLOSED")
offered, received, bags[0] = {}, {}, { stack(link, 5) }
log:OnTradeUpdated()
log:OnInfoMessage("UI_INFO_MESSAGE", 0, ERR_TRADE_COMPLETE)
log:Reconcile()
check(1, "Traded", 5, -1); check(2, "Trade Received", 5, 1)
assert(#data.entries == 2 and data.entries[1].counterparty == "Late Partner-Realm"
  and data.entries[2].counterparty == "Late Partner-Realm",
  "Trade updates must capture a late-available partner for both sides of a net-zero exchange")

reset(5)
do
  local first = "|Hitem:101:0:0:0:0:0:0:0:77:0|h[Example Item]|h"
  local second = "|Hitem:101:0:0:0:0:0:0:0:78:0|h[Example Item]|h"
  bags[-1] = { stack(first, 20), stack(second, 30) }
  local original, parses = string.gmatch, 0
  --- Count variant parsing while opening the bank.
  ---@param text string Link payload.
  ---@param pattern string Match pattern.
  ---@return function iterator Native iterator.
  function string.gmatch(text, pattern)
    if pattern == "(.-):" then parses = parses + 1 end
    return original(text, pattern)
  end
  log:OnInteraction("BANKFRAME_OPENED")
  assert(parses == 0, "Opening a bank must postpone processing captured item identities")
  bags[0][1].stackCount, bags[-1][1].stackCount = 4, 21
  log:OnInteraction("BANKFRAME_OPENED")
  log:Reconcile()
  string.gmatch = original
  assert(parses > 0, "Reconciliation must normalize the captured bank baseline")
  check(1, "Banked", 1, -1)
  assert(#data.entries == 1, "An immediate deposit and duplicate open event must preserve the opening baseline")
  log:OnInteraction("BANKFRAME_CLOSED")
end

reset(5)
guildBank = { { stack(link, 20) } }
log:OnInteraction("GUILDBANKFRAME_OPENED")
bags[0][1].stackCount, guildBank[1][1].stackCount = 4, 21
log:OnInteraction("GUILDBANKFRAME_CLOSED")
check(1, "Guild Banked", 1, -1)
assert(#data.entries == 1, "Closing a guild bank before the timer must still record its transfer")

reset(5)
bags[-1] = { stack(link, 100) }
local readBagSlots, readEquipped = C_Container.GetContainerNumSlots, GetInventoryItemLink
--- Reject rescanning player bags while capturing the bank's opening baseline.
---@param bag number Bag identifier.
---@return number slots Bank capacity.
C_Container.GetContainerNumSlots = function(bag)
  assert(bag < 0 or bag > NUM_BAG_SLOTS + NUM_REAGENTBAG_SLOTS,
    "Opening the bank must not synchronously rescan player bags")
  return readBagSlots(bag)
end
--- Reject rescanning equipment while capturing the bank's opening baseline.
GetInventoryItemLink = function() error("Opening the bank must not rescan equipped items") end
log:OnInteraction("BANKFRAME_OPENED")
C_Container.GetContainerNumSlots, GetInventoryItemLink = readBagSlots, readEquipped
bags[0][1].stackCount, bags[-1][1].stackCount = 3, 102
log:Reconcile()
check(1, "Banked", 2, -1)
bags[0][1].stackCount = 2
log:Reconcile()
assert(#data.entries == 1, "A merely open bank must not record unrelated losses as deposits")

reset(8)
guildBank = { { stack(link, 100), stack(variant, 5) } }
log:Reconcile()
local guildTimerCount = #log.timers
log:OnGuildBankUpdate()
assert(#log.timers == guildTimerCount, "Guild-bank updates must be ignored when the guild bank is closed")
log:OnInteraction("GUILDBANKFRAME_OPENED")
assert(log.events.GUILDBANKBAGSLOTS_CHANGED == "OnGuildBankUpdate",
  "Guild-bank slot updates must schedule correlation with inventory changes")
log:Reconcile()
guildTimerCount = #log.timers
bags[0][1].stackCount, guildBank[1][1].stackCount = 6, 102
log:OnGuildBankUpdate()
assert(#log.timers == guildTimerCount + 1, "An open guild-bank update must schedule reconciliation")
log:Reconcile()
check(1, "Guild Banked", 2, -1)
assert(#data.entries == 1, "Pre-existing guild-bank contents must not count as a deposit")
bags[0][1].stackCount, guildBank[1][2].stackCount = 5, 6
log:Reconcile()
assert(#data.entries == 1, "A different guild-bank item variant must not match the lost stack")
log:OnInteraction("GUILDBANKFRAME_CLOSED")

reset(8)
bags[-1], guildBank = { stack(link, 20) }, { { stack(link, 30) } }
log:OnInteraction("BANKFRAME_OPENED")
log:OnInteraction("GUILDBANKFRAME_OPENED")
bags[0][1].stackCount, bags[-1][1].stackCount, guildBank[1][1].stackCount = 3, 22, 33
log:Reconcile()
check(1, "Banked", 2, -1)
check(2, "Guild Banked", 3, -1)
log:OnInteraction("GUILDBANKFRAME_CLOSED")
bags[0][1].stackCount, bags[-1][1].stackCount = 2, 23
log:Reconcile()
check(3, "Banked", 1, -1)
assert(#data.entries == 3, "Closing one bank must preserve the other bank's baseline")
log:OnInteraction("BANKFRAME_CLOSED")

reset(5)
guildBank = { { stack(link, 1) } }
log:OnInteraction("GUILDBANKFRAME_OPENED")
log:GetSettings().sourcesToLog["Guild Bank"] = false
bags[0][1].stackCount, guildBank[1][1].stackCount = 4, 2
log:Reconcile()
assert(#data.entries == 0, "Guild-bank recording must be independently configurable")
log:GetSettings().sourcesToLog["Guild Bank"] = true
bags[0][1].stackCount, guildBank[1][1].stackCount = 3, 3
log:Reconcile()
check(1, "Guild Banked", 1, -1)
data.actions["Guild Banked"] = false
assert(#log:GetFilteredEntries("") == 0, "Guild-bank records must have an independent display filter")
log:OnInteraction("GUILDBANKFRAME_CLOSED")

reset(5)
bags[-1], guildBank = { stack(link, 20), stack(variant, 6) }, { { stack(link, 30) } }
log:OnInteraction("BANKFRAME_OPENED")
log:OnInteraction("GUILDBANKFRAME_OPENED")
bags[0][1].stackCount, bags[-1][1].stackCount, guildBank[1][1].stackCount = 9, 17, 27
log:Reconcile()
check(1, "Bank Withdrawn", 3, 1)
check(2, "Guild Bank Withdrawn", 1, 1)
assert(#data.entries == 2, "Withdrawals must not exceed the matching player inventory gain")
bags[0][1].stackCount, bags[-1][2].stackCount = 10, 5
log:Reconcile()
assert(#data.entries == 2, "An unrelated gain must not match a different banked item variant")
bags[0][1].stackCount = 11
log:Reconcile()
assert(#data.entries == 2, "A merely open bank must not record unrelated gains as withdrawals")
log:OnInteraction("GUILDBANKFRAME_CLOSED")
log:OnInteraction("BANKFRAME_CLOSED")

reset(5)
bags[-1], guildBank = { stack(link, 20) }, { { stack(link, 30) } }
log:OnInteraction("BANKFRAME_OPENED")
log:OnInteraction("GUILDBANKFRAME_OPENED")
log:GetSettings().sourcesToLog.Bank = false
bags[0][1].stackCount, bags[-1][1].stackCount = 6, 19
log:Reconcile()
log:Record({ link = link }, "Banked", 1, -1)
assert(#data.entries == 0, "Disabling Bank must suppress both withdrawals and deposits")
log:GetSettings().sourcesToLog.Bank = true
bags[0][1].stackCount, bags[-1][1].stackCount = 7, 18
log:Reconcile()
check(1, "Bank Withdrawn", 1, 1)
bags[0][1].stackCount, guildBank[1][1].stackCount = 8, 29
log:Reconcile()
check(2, "Guild Bank Withdrawn", 1, 1)
log:GetSettings().sourcesToLog["Guild Bank"] = false
bags[0][1].stackCount, guildBank[1][1].stackCount = 9, 28
log:Reconcile()
log:Record({ link = link }, "Guild Banked", 1, -1)
assert(#data.entries == 2, "Disabling Guild Bank must suppress both withdrawals and deposits")
data.actions["Bank Withdrawn"] = false
assert(#log:GetFilteredEntries("") == 1, "The personal-bank withdrawal display filter must be independent")
data.actions["Guild Bank Withdrawn"] = false
assert(#log:GetFilteredEntries("") == 0, "The guild-bank withdrawal display filter must be independent")
log:OnInteraction("GUILDBANKFRAME_CLOSED")
log:OnInteraction("BANKFRAME_CLOSED")

reset(5)
lootItems, lootSources = { { link = link, count = 2 } }, { "Creature-0-1-2-3-4-5" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 7
log:Reconcile()
check(1, "Looted", 2, 1)
for _, professionID in ipairs({ 2575, 2366 }) do
  reset(5)
  lootSources = { "GameObject-0-1-2-3-4-5" }
  zone, subzone = "Elwynn Forest", "Goldshire"
  log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", professionID)
  log:OnLootOpened("LOOT_READY")
  log:OnLootOpened("LOOT_OPENED")
  zone, subzone = "Another Zone", "Another Subzone"
  log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
  bags[0][1].stackCount = 7
  log:Reconcile()
  check(1, "Gathered", 2, 1)
  assert(not data.entries[1].lootSource and data.entries[1].lootLocation == "Goldshire, Elwynn Forest",
    "Mining and herbalism must capture the location at loot time without inventing a mob source")
end
reset(5)
lootItems = { { link = link, count = 2 }, { link = other, count = 1 } }
lootSources = { "GameObject-0-1-2-3-4-5", "GameObject-0-1-2-3-4-5" }
log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2575)
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 2)
bags[0] = { stack(link, 7), stack(other, 1) }
log:Reconcile()
assert(#data.entries == 2 and data.entries[1].action == "Gathered" and data.entries[2].action == "Gathered",
  "Every item in one resource node must share its gathering attribution")
reset(5)
lootItems, lootSources = { { link = link, count = 2 } }, { "GameObject-0-1-2-3-4-5" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 7
log:Reconcile()
assert(#data.entries == 0, "Unidentified object loot must not be labeled or recorded speculatively")

reset(5)
local corpseGUID = "Creature-0-1-2-3-4-5"
lootItems, lootSources = { { link = link, count = 2 } }, { corpseGUID }
lootUnits.target = { guid = corpseGUID, name = "Skinnable Forest Wolf" }
zone, subzone = "Elwynn Forest", "Goldshire"
log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "skin-cast", 8613)
log:OnLootOpened("LOOT_READY")
lootUnits.target, zone, subzone = nil, "Another Zone", "Another Subzone"
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 7
log:Reconcile()
check(1, "Gathered", 2, 1)
assert(data.entries[1].lootSource == "Skinnable Forest Wolf"
  and data.entries[1].lootLocation == "Goldshire, Elwynn Forest",
  "Skinning must keep Gathered as its action and preserve the corpse and location captured at loot time")

reset(5)
lootItems, lootSources = { { link = link, count = 2 } }, { corpseGUID }
lootUnits.target = { guid = corpseGUID, name = "Not a Skinned Mob" }
zone, subzone = "Elwynn Forest", "Goldshire"
local originalFishingLoot = IsFishingLoot
--- Supply an explicit fishing loot window, overriding any preceding gathering cast.
---@return boolean fishing Whether the loot is from fishing.
function IsFishingLoot() return true end
log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "recent-skin-cast", 8613)
log:OnLootOpened("LOOT_READY")
zone, subzone = "Another Zone", "Another Subzone"
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
IsFishingLoot = originalFishingLoot
bags[0][1].stackCount = 7
log:Reconcile()
check(1, "Gathered", 2, 1)
assert(not data.entries[1].lootSource and data.entries[1].lootLocation == "Goldshire, Elwynn Forest",
  "Fishing must capture its location without inheriting skinning details or guessing a pool name")
local fishingEntry = data.entries[1]

reset(5)
lootItems, lootSources = { { link = link, count = 2 } }, { "GameObject-0-1-2-3-4-5" }
zone, subzone = "Elwynn Forest", ""
log:OnSpellSucceeded("UNIT_SPELLCAST_SUCCEEDED", "player", "fishing-cast", 7620)
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 7
log:Reconcile()
check(1, "Gathered", 2, 1)
assert(data.entries[1].lootLocation == "Elwynn Forest" and not data.entries[1].lootSource,
  "Cast-confirmed fishing must also capture its location without requiring the native fishing-loot API")

reset(5)
lootItems, lootSources = { { link = link, count = 2 } }, { corpseGUID }
lootUnits.target = { guid = corpseGUID, name = "Forest Wolf" }
zone, subzone = "Elwynn Forest", "Goldshire"
log:OnLootOpened("LOOT_READY")
lootUnits.target = { guid = "Creature-0-9-9-9-9-9", name = "Unrelated Target" }
zone, subzone = "Another Zone", "Another Subzone"
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 7
log:Reconcile()
check(1, "Looted", 2, 1)
assert(data.entries[1].lootSource == "Forest Wolf" and data.entries[1].lootLocation == "Goldshire, Elwynn Forest",
  "Loot source and location must be captured before the corpse or current location changes")

reset(5)
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
lootUnits.target = { guid = "Creature-0-9-9-9-9-9", name = "Unrelated Target" }
zone, subzone = "Elwynn Forest", ""
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
assert(data.entries[1].lootSource == nil and data.entries[1].lootLocation == "Elwynn Forest",
  "An unrelated target must not become the loot source, and unavailable subzones must be omitted")

reset(5)
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
log:OnLootOpened("LOOT_READY")
lootUnits.mouseover = { guid = corpseGUID, name = "Late Available Wolf" }
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
assert(data.entries[1].lootSource == "Late Available Wolf",
  "A source that becomes available by slot clearing must be resolved using its captured GUID")

reset(5)
local secondCorpse = "Creature-0-1-2-3-6-7"
lootItems, lootSources = { { link = link, count = 3 } }, { { corpseGUID, 2, secondCorpse, 1 } }
guidTokens[corpseGUID], guidTokens[secondCorpse] = "nameplate1", "nameplate2"
lootUnits.nameplate1, lootUnits.nameplate2 = { guid = corpseGUID, name = "Forest Wolf" },
  { guid = secondCorpse, name = "Forest Boar" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 8
log:Reconcile()
assert(#data.entries == 1 and data.entries[1].quantity == 3
  and data.entries[1].lootSource == "Forest Wolf, Forest Boar" and not data.entries[1].lootLocation,
  "Area loot must retain its aggregate quantity while listing only verified source names")

reset(5)
lootItems, lootSources = { { link = link, count = 3 } }, { { corpseGUID, 2, secondCorpse, 1 } }
lootUnits.mouseover = { guid = corpseGUID, name = "Forest Wolf" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 8
log:Reconcile()
assert(data.entries[1].lootSource == nil,
  "Partially identified area loot must not falsely attribute the entire stack to one known mob")

reset(5)
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
guidTokens[corpseGUID] = secretLootValue
lootUnits.target = { guid = secretLootValue, name = "Restricted Target" }
lootUnits.mouseover = { guid = corpseGUID, name = "Accessible Wolf" }
secretLootChecks = 0
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
check(1, "Looted", 1, 1)
assert(secretLootChecks >= 2 and data.entries[1].lootSource == "Accessible Wolf",
  "Secret unit tokens and GUIDs must be skipped while accessible matching units can identify the source")

reset(5)
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
lootUnits.target = { guid = corpseGUID, name = secretLootValue }
secretLootChecks = 0
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
check(1, "Looted", 1, 1)
assert(secretLootChecks > 0 and data.entries[1].lootSource == nil,
  "A secret source name must be omitted without losing the loot entry")

reset(5)
lootItems, lootSources = { { link = link, count = 1 } }, { { secretLootValue, 1 } }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
assert(#data.entries == 0, "A secret loot source GUID must not be inspected or classified speculatively")

reset(5)
inCombat = true
lootItems, lootSources = { { link = link, count = 2 } }, { corpseGUID }
lootUnits.target = { guid = secretLootValue, name = "Restricted Target" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
assert(not log.events.PLAYER_REGEN_ENABLED,
  "Combat loot-source retries must use the deferred scheduler's event frame")
bags[0][1].stackCount = 6
log:Reconcile()
bags[0][1].stackCount = 7
log:Reconcile()
assert(#data.entries == 2 and not data.entries[1].lootSource and not data.entries[2].lootSource)
inCombat = false
lootUnits.target = { guid = corpseGUID, name = "Recovered Wolf" }
local resumed
for _, eventFrame in ipairs(schedulerFrames) do
  if eventFrame.events.PLAYER_REGEN_ENABLED and eventFrame.scripts.OnEvent then
    eventFrame.scripts.OnEvent(eventFrame, "PLAYER_REGEN_ENABLED")
    resumed = true
  end
end
assert(resumed, "Combat-end events must resume the deferred loot-source job")
local sourceTimer = log.timers[#log.timers]
assert(sourceTimer and not sourceTimer.cancelled)
sourceTimer.callback()
assert(not log.events.PLAYER_REGEN_ENABLED, "A completed combat retry must unregister its event")
assert(data.entries[1].lootSource == "Recovered Wolf" and data.entries[2].lootSource == "Recovered Wolf",
  "Post-combat identification must update every entry from the same loot slot")

reset(5)
inCombat = true
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
inCombat = false
lootUnits.mouseover = { guid = corpseGUID, name = "Early Recovery" }
log:OnCombatEnded()
bags[0][1].stackCount = 6
log:Reconcile()
check(1, "Looted", 1, 1)
assert(data.entries[1].lootSource == "Early Recovery",
  "A post-combat retry before inventory reconciliation must populate the later entry")

reset(5)
inCombat = true
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
inCombat = false
lootUnits.target = { guid = secondCorpse, name = "Unrelated Target" }
log:OnCombatEnded()
assert(#data.entries == 1 and not data.entries[1].lootSource,
  "A post-combat retry must leave the source blank if the corpse is no longer available")

reset(5)
inCombat = true
lootItems, lootSources = { { link = link, count = 2 } }, { { corpseGUID, 1, secondCorpse, 1 } }
lootUnits.target = { guid = corpseGUID, name = "Forest Wolf" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 7
log:Reconcile()
assert(not data.entries[1].lootSource and not log.events.PLAYER_REGEN_ENABLED)
inCombat = false
lootUnits.mouseover = { guid = secondCorpse, name = "Forest Boar" }
log:OnCombatEnded()
assert(data.entries[1].lootSource == "Forest Wolf, Forest Boar",
  "Post-combat area loot attribution must identify every corpse")

reset(5)
inCombat = true
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
lootUnits.target = { guid = corpseGUID, name = "Already Known" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
assert(not log.events.PLAYER_REGEN_ENABLED and data.entries[1].lootSource == "Already Known",
  "A resolved combat loot source must not queue a redundant retry")

reset(5)
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
assert(not log.events.PLAYER_REGEN_ENABLED and not data.entries[1].lootSource,
  "Unresolved loot outside combat must not queue a retry")

reset(5)
do
  inCombat = true
  lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
  log:OnLootOpened("LOOT_READY")
  log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
  bags[0][1].stackCount = 6
  log:Reconcile()
  local entry = data.entries[1]
  log:QueueReconcile()
  local timerCount = #log.timers
  log:Disable()
  assert(log:GetSettings().enabled and not log:IsObserving() and not next(log.events),
    "Disabling Ace3 must stop observation even when the saved logging preference remains enabled")
  assert(log.repeating.cancelled, "Disabling must cancel retention maintenance")
  for _, timer in ipairs(log.timers) do
    assert(timer.cancelled, "Disabling must cancel every pending reconciliation timer")
  end
  local getSettings = log.GetSettings
  --- Reject any settings reads or logging work from disabled callbacks.
  function log:GetSettings() error("Disabled observation must return before reading settings") end
  for target, hook in pairs(hooks) do
    if type(target) == "table" then
      for _, callback in pairs(hook) do callback() end
    else
      hook()
    end
  end
  for _, method in ipairs({ "OnCombatEnded", "OnLootOpened", "OnLootSlotCleared", "OnCursorChanged",
    "OnQuestDataLoaded", "OnQuestLootReceived", "OnSpellSucceeded", "OnTradeUpdated",
    "OnAuctionSellChanged", "OnInfoMessage", "OnMailSuccess", "OnMailFailed", "OnInboxUpdate",
    "OnInteraction", "OnGuildBankUpdate", "OnAcquiredBagUpdate", "ResetTracking", "QueueReconcile", "Reconcile", "Refresh",
    "Purge", "Expect", "Record", "ConfirmTransfers" }) do
    log[method](log)
  end
  log.GetSettings = getSettings
  assert(#data.entries == 1 and data.entries[1] == entry and #log.timers == timerCount,
    "Disabled callbacks must neither mutate history nor schedule more work")
  inCombat = false
  lootUnits.target = { guid = corpseGUID, name = "Available After Disable" }
  log:Enable()
  log:OnCombatEnded()
  assert(log:IsObserving() and not entry.lootSource and not log.events.PLAYER_REGEN_ENABLED,
    "Re-enabling must discard the previous session's combat retries without changing saved history")
  assert(not log.repeating.cancelled, "Re-enabling must restore maintenance")
  hooks.BuyMerchantItem(1, 1)
  bags[0][1].stackCount = 7
  log:Reconcile()
  check(2, "Purchased", 1, 1)
end

-- Disabling every source cancels pending scans; re-enabling starts from current inventory.
reset(5)
do
  local originalRead, scans = C_Container.GetContainerNumSlots, 0
  --- Count all bag and bank reads while source tracking is disabled.
  ---@param bag number Bag identifier.
  ---@return number slots Number of slots.
  function C_Container.GetContainerNumSlots(bag)
    scans = scans + 1
    return originalRead(bag)
  end
  log:Expect("Looted", link, 1, 1)
  local queued = log.timers[#log.timers]
  for _, source in ipairs(log.SOURCES) do log:SetRecordingSource(source.id, false) end
  assert(queued.cancelled and scans == 0, "Turning off the last source must cancel work without scanning")
  assert(not log.events.BAG_UPDATE and not log.events.BAG_UPDATE_DELAYED and not log.events.LOOT_READY
    and not log.events.UNIT_SPELLCAST_SUCCEEDED and not log.events.BANKFRAME_OPENED
    and not log.events.MAIL_INBOX_UPDATE and not log.events.GET_ITEM_INFO_RECEIVED
    and not log.events.QUEST_DATA_LOAD_RESULT, "Unused tracking and metadata listeners must be removed")
  bags[0][1].stackCount = 7
  log:SyncProfile()
  log:OnInteraction("BANKFRAME_OPENED")
  log:OnInteraction("GUILDBANKFRAME_OPENED")
  log:OnLootOpened("LOOT_READY")
  log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 277, link, 1)
  local noticeCount = #notices
  hooks.TakeInboxItem(1, 1)
  hooks.SendMail()
  hooks.BuyMerchantItem(1)
  log:OnAcquiredBagUpdate()
  log:QueueReconcile()
  log:Reconcile()
  log:ConfirmTransfers("Trade Received", { { link = link, count = 1 } }, 1)
  assert(scans == 0 and #data.entries == 0 and #notices == noticeCount,
    "With every source off, callbacks must not scan or report untracked actions")
  log:Disable()
  log:SetRecordingSource("Loot", true)
  log:SetRecordingSource("Loot", false)
  log:Enable()
  assert(scans == 0 and not log.events.BAG_UPDATE_DELAYED,
    "Re-enabling with every source off must not scan or register inventory listeners")
  log:SetRecordingSource("Loot", true)
  assert(scans > 0 and log.events.BAG_UPDATE_DELAYED and log.events.LOOT_READY,
    "Re-enabling a source must register tracking events and establish a fresh baseline")
  log:Reconcile()
  assert(#data.entries == 0, "Existing inventory and discarded candidates must not be recorded retroactively")
  log:Expect("Looted", link, 1, 1)
  bags[0][1].stackCount = 8
  log:Reconcile()
  check(1, "Looted", 1, 1)
  C_Container.GetContainerNumSlots = originalRead
end

reset(5)
issecretvalue = nil
lootItems, lootSources = { { link = link, count = 1 } }, { corpseGUID }
lootUnits.target = { guid = corpseGUID, name = "Legacy Wolf" }
log:OnLootOpened("LOOT_READY")
log:OnLootSlotCleared("LOOT_SLOT_CLEARED", 1)
bags[0][1].stackCount = 6
log:Reconcile()
check(1, "Looted", 1, 1)
assert(data.entries[1].lootSource == "Legacy Wolf",
  "Loot source matching must continue to work on clients without secret-value APIs")

-- Replay the authoritative award before QUEST_TURNED_IN, as observed on Forever.
for _, quantity in ipairs({ 1, 5, 10 }) do
  reset(5)
  assert(log.events.QUEST_LOOT_RECEIVED == "OnQuestLootReceived"
    and not log.events.QUEST_COMPLETE and not log.events.QUEST_TURNED_IN and not hooks.GetQuestReward,
    "Quest recording must use the actual award event without reward-dialog or post-hook dependencies")
  log[log.events.QUEST_LOOT_RECEIVED](log, "QUEST_LOOT_RECEIVED", 277, link, quantity)
  check(1, "Quest", quantity, 1)
  assert(data.entries[1].questID == 277 and data.entries[1].questName == "An Example Quest",
    "Native quest awards must retain their ID and localized title with the item record")
  bags[0][1].stackCount = 5 + quantity
  log:Reconcile()
  assert(#data.entries == 1, "The subsequent bag update must not duplicate an authoritative quest award")
end

-- Native rewards remain identifiable when bag notifications arrived before the award event.
reset(5)
bags[0][2] = stack(other, 1)
log:Reconcile()
assert(#data.entries == 0, "An unattributed gain must not be guessed to be a quest reward")
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 98310, other, 1)
check(1, "Quest", 1, 1)
assert(data.entries[1].link == other, "The native event must identify the awarded item without a selected choice")
log:Reconcile()
assert(#data.entries == 1, "A late quest award must be recorded once, without an additional delta record")

reset(5)
questTitleLoads = {}
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 881, link, 1)
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 881, other, 1)
assert(log.events.QUEST_DATA_LOAD_RESULT and #questTitleLoads == 1 and questTitleLoads[1] == 881 and data.entries[1].questID == 881
  and data.entries[1].questName == nil,
  "Uncached quest titles must be requested once without delaying or inventing reward records")
questTitles[881] = "A Newly Loaded Quest"
log:OnQuestDataLoaded("QUEST_DATA_LOAD_RESULT", 881, true)
assert(#data.entries == 2 and data.entries[1].questName == questTitles[881]
  and data.entries[2].questName == questTitles[881] and not log.events.QUEST_DATA_LOAD_RESULT,
  "Loaded quest metadata must fill every matching reward without creating extra records")

reset(5)
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 883, link, 1)
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 884, other, 1)
for _, source in ipairs(log.SOURCES) do log:SetRecordingSource(source.id, false) end
questTitles[883], questTitles[884] = "First Pending Quest", "Second Pending Quest"
log:OnQuestDataLoaded("QUEST_DATA_LOAD_RESULT", 883, true)
assert(log.events.QUEST_DATA_LOAD_RESULT and data.entries[1].questName == questTitles[883],
  "Pending quest titles must continue loading after recording stops")
log:OnQuestDataLoaded("QUEST_DATA_LOAD_RESULT", 884, true)
assert(not log.events.QUEST_DATA_LOAD_RESULT and data.entries[2].questName == questTitles[884],
  "The title listener must stop after the final pending request")

reset(5)
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 882, link, 1)
local beforeTitleFailure = #notices
log:OnQuestDataLoaded("QUEST_DATA_LOAD_RESULT", 882, false)
assert(#data.entries == 1 and data.entries[1].questName == nil and #notices == beforeTitleFailure + 1
  and notices[#notices]:find("Could not load the quest name", 1, true),
  "Failed title loads must preserve reward history and report the metadata failure")

reset(5)
log:GetSettings().sourcesToLog.Quest = false
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 277, link, 10)
bags[0][1].stackCount = 15
log:Reconcile()
assert(#data.entries == 0, "Quest recording preferences must suppress native awards without guessing another action")

reset(5)
local beforeMissingReward = #notices
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 277, link, 0)
assert(#data.entries == 0 and #notices == beforeMissingReward + 1
  and notices[#notices]:find("Could not identify a confirmed quest reward", 1, true),
  "Invalid native reward payloads must fail explicitly instead of recording a fabricated quantity")

--- Build a complete native reward link with configurable display context.
---@param level number Viewer level.
---@param specialization number Viewer specialization.
---@return string itemLink Native item hyperlink.
local function contextualRewardLink(level, specialization)
  return ("|cffffffff|Hitem:6453:0:0:0:0:0:0:0:%d:%d:0:0:1:100|h[Strong Anti-Venom]|h|r")
    :format(level, specialization)
end
local rewardLink, bagLink = contextualRewardLink(0, 0), contextualRewardLink(20, 71)
names[rewardLink], names[bagLink] = "Strong Anti-Venom", "Strong Anti-Venom"

reset(5)
bags[0] = { stack(rewardLink, 5) }
log:ResetTracking()
bags[0][1] = stack(bagLink, 10)
log:OnQuestLootReceived("QUEST_LOOT_RECEIVED", 98282, rewardLink, 5)
check(1, "Quest", 5, 1)
assert(data.entries[1].link == bagLink,
  "A viewer-context change must record only the real five-item gain and retain the bag's usable link")
log:Reconcile()
assert(#data.entries == 1, "A hyperlink context change must not duplicate quest reward records")

reset(5)
bags[0] = { stack(rewardLink, 5) }
log:ResetTracking()
log:Expect("Quest", rewardLink, 5, 1)
bags[0][1] = stack(bagLink, 5)
log:Reconcile()
assert(#data.entries == 0, "Changing only a link's display context must not look like an inventory gain")

-- The same identity matching must preserve the sender and immediate gain capture for incoming mail.
reset(5)
MailFrame = widget()
local mailLink = "|Hitem:6453::::::::0:0:::1:100:0:0|h[Anti-Venom]|h"
inbox = { { sender = "Other Character-Realm", { link = mailLink, count = 5 } } }
log:OnInboxUpdate("MAIL_SHOW")
hooks.TakeInboxItem(1, 1)
bags[0][2] = stack(bagLink, 5)
log:OnAcquiredBagUpdate()
check(1, "Mail", 5, 1)
assert(data.entries[1].link == bagLink and data.entries[1].counterparty == "Other Character-Realm",
  "Mail links with different display context, zero formatting, and presentation must match the bag variant and sender")
MailFrame = nil

-- Physical variants must never match merely because their item IDs and viewer contexts agree.
for _, field in ipairs({ 3, 4, 8, 9, 15 }) do
  reset(5)
  log:Expect("Looted", rewardLink, 5, 1)
  local fields = { strsplit(":", bagLink:match("|H([^|]+)|h")) }
  fields[field] = tostring(tonumber(fields[field]) + 1)
  local different = "|cffffffff|H" .. table.concat(fields, ":") .. "|h[Strong Anti-Venom]|h|r"
  bags[0][2] = stack(different, 5)
  log:Reconcile()
  assert(#data.entries == 0, "Enchants, gems, suffixes, random-property seeds, and bonus IDs must remain distinct")
end

reset(5)
cursor = link
bags[0] = {}
log:OnCursorChanged()
log:Reconcile()
assert(#data.entries == 0, "Picked-up stacks are not destroyed")
cursor = nil
hooks.DeleteCursorItem()
log:Reconcile()
check(1, "Destroyed", 5, -1)

reset(5)
local location = {
  --- Confirm the mocked native item is in a bag.
  IsBagAndSlot = function() return true end,
  --- Supply its slot.
  GetBagAndSlot = function() return 0, 1 end,
}
hooks[C_AuctionHouse].PostCommodity(location, 1, 2)
now = now + 6
log:Reconcile()
hooks[C_AuctionHouse].ConfirmPostCommodity(location, 1, 2)
bags[0][1].stackCount = 3
log:Reconcile()
check(1, "Auctioned", 2, -1)
bags[0][1].stackCount = 2
log:Reconcile()
assert(#data.entries == 1, "Unmatched losses after posting must not create extra auction or Unknown entries")
reset(5)
legacySelected = link
log:OnAuctionSellChanged()
hooks.PostAuction(1, 1, 1, 2, 1, false)
log:Reconcile()
assert(#data.entries == 0, "Selecting the legacy sell slot must not duplicate owned inventory")
now = now + 6
log:Reconcile()
hooks.PostAuction(1, 1, 1, 2, 1, true)
bags[0][1].stackCount = 3
log:Reconcile()
check(1, "Auctioned", 2, -1)
reset(5)
bags[0][2] = stack(variant, 1)
log:ResetTracking()
log:Expect("Sold", link, 1, -1)
bags[0][2] = nil
log:Reconcile()
assert(#data.entries == 0, "A transaction for one variant must not record an unmatched loss of another")

reset(5)
MerchantFrame:Show()
do
  local originalGmatch, parses = string.gmatch, 0
  --- Count variant-link parsing during repeated purchase checks.
  ---@param text string Link payload.
  ---@param pattern string Match pattern.
  ---@return function iterator Native iterator.
  function string.gmatch(text, pattern)
    if pattern == "(.-):" then parses = parses + 1 end
    return originalGmatch(text, pattern)
  end
  hooks.BuyMerchantItem(1, 1)
  log:OnAcquiredBagUpdate()
  string.gmatch = originalGmatch
  assert(parses == 0 and #data.entries == 0,
    "Repeated unconfirmed purchase checks must reuse cached variant identities")
end
reset(5)
MerchantFrame:Show()
do
  local bagModule = SlackHacks.ListviewBag
  local getMetadata, lookups = bagModule.GetInventoryLogMetadata, 0
  --- Count full-snapshot metadata lookups during unconfirmed purchase checks.
  ---@param ... any Native slot and item arguments.
  ---@return table item Inventory metadata.
  function bagModule:GetInventoryLogMetadata(...)
    lookups = lookups + 1
    return getMetadata(self, ...)
  end
  bags[0][2] = stack(other, 2)
  hooks.BuyMerchantItem(1, 1)
  log:OnAcquiredBagUpdate()
  assert(lookups == 0 and #data.entries == 0,
    "Unconfirmed purchases must not rebuild metadata for unrelated inventory changes")
  bags[0][1].stackCount = 6
  log:OnAcquiredBagUpdate()
  assert(lookups > 0, "A confirmed purchase must still reconcile the complete inventory")
  check(1, "Purchased", 1, 1)
  bagModule.GetInventoryLogMetadata = getMetadata
end
reset(5)
MerchantFrame:Show()
equipped[1] = link
log:ResetTracking()
hooks.BuyMerchantItem(1, 1)
equipped[1] = nil
bags[0][1].stackCount = 6
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "Moving an equipped item to bags must not confirm a purchase")
bags[0][1].stackCount = 7
log:OnAcquiredBagUpdate()
check(1, "Purchased", 1, 1)

reset(5)
MerchantFrame:Show()
mail[1], bags[0][1].stackCount = { link = link, count = 2 }, 3
log:ResetTracking()
hooks.SendMail("Recipient")
mail = {}
hooks.BuyMerchantItem(1, 1)
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "Submitted mail in escrow must not look like a purchased gain")
bags[0][1].stackCount = 4
log:OnAcquiredBagUpdate()
check(1, "Purchased", 1, 1)

reset(5)
MerchantFrame:Show()
bags[0] = {}
log:ResetTracking()
hooks.BuyMerchantItem(1)
assert(#data.entries == 0, "Requesting a purchase must not record an unconfirmed gain")
bags[0] = { stack(link, merchantBundle) }
local originalReadSlots, acquisitionScans = C_Container.GetContainerNumSlots, 0
--- Count player-bag scans during immediate acquisition reconciliation.
---@param bag number Bag identifier.
---@return number slots Number of bag slots.
function C_Container.GetContainerNumSlots(bag)
  if bag == 0 then acquisitionScans = acquisitionScans + 1 end
  return originalReadSlots(bag)
end
log:OnAcquiredBagUpdate()
C_Container.GetContainerNumSlots = originalReadSlots
assert(acquisitionScans == 1, "A confirmed acquisition must reuse its inventory snapshot")
check(1, "Purchased", merchantBundle, 1)
hooks[C_Container].UseContainerItem(0, 1)
bags[0] = {}
log:Reconcile()
check(2, "Sold", merchantBundle, -1)
assert(#data.entries == 2 and log.events.BAG_UPDATE == "OnAcquiredBagUpdate",
  "A quick purchase and resale must record both transactions rather than disappear as a net-zero delta")
reset(5)
hooks.BuyMerchantItem(1, 2)
bags[0][1].stackCount = 7
log:OnAcquiredBagUpdate()
check(1, "Purchased", 2, 1)
assert(data.entries[1].stackSize == 20, "Purchase records must capture native stackability")
reset(5)
bags[0][1].stackCount = 6
hooks.BuyMerchantItem(1, 1)
check(1, "Purchased", 1, 1)
assert(#data.entries == 1, "An already-visible purchase gain must be reconciled directly from its native hook")
reset(5)
local modernMerchantInfo = C_MerchantFrame.GetItemInfo
C_MerchantFrame.GetItemInfo = nil
hooks.BuyMerchantItem(1)
bags[0][1].stackCount = 10
log:Reconcile()
check(1, "Purchased", 5, 1)
C_MerchantFrame.GetItemInfo = modernMerchantInfo
reset(5)
hooks.BuyMerchantItem(1, 1)
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "Failed purchases must not create ledger entries")
now = now + 6
bags[0][1].stackCount = 6
log:Reconcile()
assert(#data.entries == 0, "An expired purchase request must not label a later unmatched gain")
reset(5)
hooks.BuyMerchantItem(1, 1)
bags[0][2] = stack(other, 2)
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "An unconfirmed purchase must not prematurely reconcile unrelated bag updates")
log:Expect("Looted", other, 2, 1)
log:Reconcile()
check(1, "Looted", 2, 1)
reset(5)
log:GetSettings().sourcesToLog.Vendor = false
hooks.BuyMerchantItem(1, 2)
bags[0][1].stackCount = 7
log:OnAcquiredBagUpdate()
assert(#data.entries == 0, "Disabled purchases must still consume their deltas, not become Unknown")

reset(5)
log:GetSettings().sourcesToLog.Vendor = false
MerchantFrame:Show()
hooks[C_Container].UseContainerItem(0, 1)
bags[0][1].stackCount = 3
log:Reconcile()
assert(#data.entries == 0, "Disabled Sold actions must not be relabeled Unknown")
reset(5)
log:GetSettings().sourcesToLog.Mail = false
mail[1], bags[0] = { link = link, count = 5 }, {}
log:Reconcile()
hooks.SendMail()
mail = {}
log:OnMailSuccess()
log:Reconcile()
assert(#data.entries == 0, "Disabled confirmed transfers must still reconcile their inventory changes")
log:Record({ link = link }, "Mail", 1, 1, "Still Enabled-Realm")
assert(#data.entries == 0, "Disabling Mail must suppress both directions")
reset(5)
log:GetSettings().actionsToLog.Unknown, log:GetSettings().actionsToLog.Used = true, true
bags[0][1].stackCount = 6
log:Reconcile()
assert(log:GetSettings().actionsToLog.Unknown == nil and log:GetSettings().actionsToLog.Used == nil,
  "Retired recording preferences must be removed from current-version development profiles")
log:Reconcile()
assert(#data.entries == 0, "Stale retired preferences must never re-enable unmatched or consumption records")

reset(5)
for _, action in ipairs(log.ACTIONS) do log:Record({ link = link }, action.id, 1, 1) end
assert(#data.entries == #log.ACTIONS, "Every action must be recorded by default")
for _, source in ipairs(log.SOURCES) do log:GetSettings().sourcesToLog[source.id] = false end
for _, action in ipairs(log.ACTIONS) do log:Record({ link = link }, action.id, 1, 1) end
assert(#data.entries == #log.ACTIONS, "Every action must respect its disabled source")
reset(5)
for index = 1, 5 do log:Record({ link = link }, "Sold", index, -1) end
for _, invalid in ipairs({ "", "abc", "0", "-1", "2.5", "inf", 0 / 0, math.huge, -math.huge }) do
  assert(log:ValidateEntriesToKeep(invalid) ~= true)
end
log:SetEntriesToKeep("2.5")
assert(log:GetSettings().entriesToKeep == 3000 and #data.entries == 5 and #notices > 0)
log:SetEntriesToKeep("2")
assert(#data.entries == 2 and data.entries[1].quantity == 4 and data.entries[2].quantity == 5)
log:Record({ link = link }, "Sold", 6, -1)
log:Record({ link = link }, "Sold", 7, -1)
assert(#data.entries == 4, "Changing retention must preserve temporary insertion overflow")
log:Purge()
assert(#data.entries == 2 and data.entries[1].quantity == 6 and data.entries[2].quantity == 7)
log:SetEntriesToKeep("10")
assert(#data.entries == 2 and data.entries[1].quantity == 6, "Raising retention must preserve existing history")

reset(5)
for index = 1, 3007 do
  log:Record({ link = link, name = "Example Item", binding = "unbound", category = "consumables" },
    index % 2 == 0 and "Sold" or "Looted", index, index % 2 == 0 and -1 or 1)
end
assert(#data.entries == 3007, "Insertion must allow overflow instead of pruning every time")
log:Purge()
assert(#data.entries == 3000 and data.entries[1].quantity == 8 and data.entries[3000].quantity == 3007)
local visible = log:GetFilteredEntries("EXAMPLE")
assert(#visible == 3000 and visible[1].quantity == 3007 and visible[3000].quantity == 8)
data.actions.Sold = false
visible = log:GetFilteredEntries("example")
assert(#visible == 1500 and visible[1].action == "Looted")
data.categories.consumables = false
assert(#log:GetFilteredEntries("") == 0)
data.categories.consumables, data.actions.Sold = true, true
data.bindings.unbound = false
assert(#log:GetFilteredEntries("") == 0)
data.bindings.unbound = true
assert(#log:GetFilteredEntries("[") == 0, "Search must use literal text rather than Lua patterns")

local titles, selections, filterButtons = {}, {}, {}
local filterButtonOrder = {}
local root = {
  --- Capture section titles.
  CreateTitle = function(_, title) titles[title] = true end,
  CreateDivider = noop,
  --- Capture shared menu selections.
  CreateCheckbox = function(_, title, checked, select) selections[title] = { checked = checked, select = select } end,
  --- Supply native refresh responses.
  ---@param _ table Menu root.
  ---@param title string Button label.
  ---@param select function Selection callback.
  ---@return table button Native button response stub.
  CreateButton = function(_, title, select)
    filterButtonOrder[#filterButtonOrder + 1] = title
    filterButtons[title] = select
    return { SetResponse = noop }
  end,
}
data.categories.special = false
SlackHacks.ListviewBag:OpenInventoryLogFilters({}, root, log)
local expectedActions = { "Looted", "Quest", "Gathered", "Sold", "Purchased", "Auctioned", "Auction",
  "Deposited", "Withdrawn", "Deposited (Guild)", "Withdrawn (Guild)", "Sent", "Received",
  "Destroyed", "Traded Away", "Trade Received" }
assert(#log.ACTIONS == #expectedActions, "The ledger must expose exactly the requested action filters")
for _, label in ipairs(expectedActions) do
  assert(selections[label], "Missing action filter: " .. label)
end
assert(titles.Actions and titles.Binding and titles.Categories and not titles.Flags
  and selections.Quest and selections["Traded Away"] and not selections.Unflagged and not selections.Essentials
  and not selections.Unknown and not selections.Used,
  "Retired actions and Listview Bag-only categories must not appear in ledger filters")
assert(selections.Received and selections.Sent and not selections.Mail,
  "Received and sent mail must have clearly named independent display filters")
selections.Received.select()
assert(data.actions.Mail == false and data.actions.Sent == nil and log:GetSettings().sourcesToLog.Mail ~= false,
  "Hiding Mail must not hide Sent or disable mail recording")
data.actions.Mail = nil
assert(filterButtonOrder[1] == "Show All" and filterButtonOrder[2] == "Uncheck All",
  "Uncheck All must appear immediately below Show All in the modern ledger filter menu")
local recordedSold = log:GetSettings().sourcesToLog.Vendor
local hiddenUnknown = data.actions.Unknown
data.actions.Unknown = true
filterButtons["Uncheck All"]()
for _, selection in pairs(selections) do
  assert(selection.checked() == false, "Uncheck All must deselect every visible ledger checkbox")
end
assert(#log:GetFilteredEntries("") == 0 and #data.entries == 3000
  and data.actions.Unknown == true and data.categories.special == false
  and log:GetSettings().sourcesToLog.Vendor == recordedSold
  and SlackHacks.db.profile.listviewBag.flagFilters.Sold == nil,
  "Uncheck All must only change visible character display filters, preserving history and recording preferences")
data.actions.Unknown = hiddenUnknown
filterButtons["Show All"]()
assert(data.categories.special == false and #log:GetFilteredEntries("") == 3000,
  "Show All must restore visible filters without restoring the retired, invisible Essentials filter")
selections.Sold.select()
assert(data.actions.Sold == false and SlackHacks.db.profile.listviewBag.flagFilters.Sold == nil
  and log:GetSettings().sourcesToLog.Vendor ~= false,
  "Display filters must not modify recording preferences or the bag's own filter state")
data.actions.Sold = true
log:Open()
local panel = frames.SlackHacksInventoryLogFrame
assert(log.events.GET_ITEM_INFO_RECEIVED, "Opening the ledger must enable metadata updates")
panel.scripts.OnHide()
assert(not log.events.GET_ITEM_INFO_RECEIVED, "Closing the ledger must stop metadata updates")
panel.scripts.OnShow()
assert(log.events.GET_ITEM_INFO_RECEIVED, "Reopening the ledger must restore metadata updates")
assert(panel.width == 410 and panel.height == 424 * 1.5 and panel.template == "ButtonFrameTemplate"
  and panel.TitleContainer.TitleText.text == "Inventory Log" and panel.buttonBarHidden and panel.Inset.shown,
  "The ledger must use MailFrame's native title bar and inset without the bottom button bar")
assert(panel.stationeryLeft.texture == "Interface\\Stationery\\stationerytest1"
  and panel.stationeryRight.texture == "Interface\\Stationery\\stationerytest2"
  and panel.stationeryRight.points.TOPLEFT[1] == panel.stationeryLeft,
  "The body must use both Send Mail stationery pieces, not the inbox texture")
assert(panel.search.Left.texture == "Interface\\Common\\Common-Input-Border"
  and panel.search.Middle.texture == panel.search.Left.texture
  and panel.search.Right.texture == panel.search.Left.texture
  and panel.search.parent == panel.header and panel.filters.parent == panel.header
  and panel.header.points.TOPLEFT[2] == -28 and panel.header.height == 26,
  "Search and Filters must occupy the native control header, with mail-style input borders")
assert(panel.scroll.template == "ScrollFrameTemplate"
  and panel.scroll.ScrollBar.points.TOPLEFT[3] == 10 and panel.scroll.ScrollBar.points.TOPLEFT[4] == -4
  and panel.scroll.ScrollBar.points.BOTTOMLEFT[4] == 3,
  "The ledger must use Send Mail's per-client native scrollbar and offsets")
assert(panel.rows[1].quantity.fontTemplate == "MailTextFontNormal" and panel.rows[1].quantity.fontSize == 9
  and panel.rows[1].action.fontTemplate == "MailTextFontNormal" and panel.rows[1].timestamp.fontSize == 7
  and panel.rows[1].height == 28 - 5
  and panel.rows[1].points.TOPLEFT[4] - panel.rows[2].points.TOPLEFT[4] == 28 - 5,
  "Ledger text must inherit mail's readable parchment color without enlarging the narrow columns")
local darkGradient, lightGradient = panel.rows[1].shade.gradient, panel.rows[2].shade.gradient
assert(darkGradient[1] == "HORIZONTAL" and lightGradient[1] == "HORIZONTAL"
  and darkGradient[2].r < 0.5 and lightGradient[2].r < 0.5
  and darkGradient[2].a > lightGradient[2].a and darkGradient[3].a > lightGradient[3].a
  and lightGradient[2].a > 0.16 and lightGradient[3].a > 0.04
  and darkGradient[2].a > darkGradient[3].a and lightGradient[2].a > lightGradient[3].a
  and panel.rows[3].shade.gradient[2] == darkGradient[2]
  and panel.rows[3].shade.gradient[3] == darkGradient[3],
  "Gradients must be darker than the old gray overlay and alternate dark, light, dark")
assert(panel.CloseButton.template == "UIPanelCloseButtonDefaultAnchors")
panel.CloseButton.scripts.OnClick(panel.CloseButton)
assert(not panel.shown and log.active and log:IsLoggingEnabled(), "Closing history must not disable logging")
log:Open()
assert(panel.search.template == "SearchBoxTemplate" and panel.filters.text == "Filters (None)")
assert(#panel.filtered == 3000 and #panel.rows <= math.ceil(panel.scroll:GetHeight() / 23) + 1)
panel.CloseButton.scripts.OnClick(panel.CloseButton)
UIParent:SetHeight(2000)
MailFrame = widget()
MailFrame:SetHeight(500)
log:Open()
assert(panel.height == MailFrame:GetHeight() * 1.5,
  "Reopening must size against the actual MailFrame once its addon loads")
panel.CloseButton.scripts.OnClick(panel.CloseButton)
UIParent:SetHeight(600)
log:Open()
assert(panel.height == 600 * 0.9, "The mail-sized window must still fit smaller screens")
panel.CloseButton.scripts.OnClick(panel.CloseButton)
UIParent:SetHeight(1200)
MailFrame = nil
log:Open()
assert(panel.columns.labels[1].text == "Qty." and panel.columns.labels[2].text == "Item"
  and panel.columns.labels[3].text == "Action" and panel.columns.labels[4].text == "Timestamp")
assert(panel.rows[1].quantity:GetWidth() <= 48 / 2
  and panel.rows[1].icon.points.LEFT[1] >= panel.rows[1].quantity:GetWidth() + 6
  and panel.rows[1].item.points.LEFT[1] == panel.columns.labels[2].points.BOTTOMLEFT[1],
  "The compact quantity column must leave a gap before the icon and keep the item heading aligned")
assert(panel.rows[1].quantity.text == "+3007" and panel.rows[1].item.text == link
  and panel.rows[1].action.text == "Looted", "Quantity must have its own column without item/action suffixes")
assert(panel.rows[2].quantity.text == "-3006" and panel.rows[2].action.text == "Sold",
  "Quantities that fit the expanded column must remain visible")
assert(panel.rows[1].timestamp.text:match("^%d%d/%d%d %d%d:%d%d[ap]m$")
  and panel.rows[1].points.TOPLEFT[4] == panel.rows[1].points.TOPRIGHT[4],
  "Timestamp shape and row anchors must fit the requested table layout")
local viewportWidth = panel.width + panel.scroll.points.BOTTOMRIGHT[1] - panel.scroll.points.TOPLEFT[1]
local timestampLeft = panel.columns.labels[4].points.BOTTOMLEFT[1]
assert(panel.scrollChild:GetWidth() <= viewportWidth - 24
  and panel.rows[1].points.TOPRIGHT[1] == panel.scrollChild and panel.rows[1].points.TOPRIGHT[3] == 0,
  "Rows must stop before the stationery's transparent right margin")
assert(timestampLeft + panel.rows[1].timestamp:GetWidth() == panel.scrollChild:GetWidth()
  and panel.rows[1].timestamp:GetWidth() == 54 + 5
  and panel.rows[1].action:GetWidth() == 74 - 5
  and panel.rows[1].counterparty:GetWidth() == panel.rows[1].action:GetWidth()
  and panel.rows[1].timestamp:GetStringWidth() <= panel.rows[1].timestamp:GetWidth()
  and panel.rows[1].action.points.LEFT[1] + panel.rows[1].action:GetWidth() < timestampLeft
  and panel.scrollChild:GetWidth() + panel.rows[1].item.points.RIGHT[1] == 202,
  "The yearless timestamp must fit inside the paper without overlapping Action or shrinking item-link space")
local timestampEntry = panel.rows[1].entry
local originalTimestamp = timestampEntry.timestamp
for hour, expected in pairs({ [11] = "11/28 11:58am", [23] = "11/28 11:58pm" }) do
  timestampEntry.timestamp = os.time({ year = 2026, month = 11, day = 28, hour = hour, min = 58, sec = 0 })
  log:Refresh()
  assert(panel.rows[1].timestamp.text == expected, "Timestamps must use compact slashes and lowercase am/pm")
end
timestampEntry.timestamp = originalTimestamp
log:Refresh()
panel.scroll:SetVerticalScroll(23)
assert(panel.rows[1].shade.gradient[2] == lightGradient[2]
  and panel.rows[2].shade.gradient[2] == darkGradient[2],
  "An odd-row scroll must preserve striping for the logical entries when widgets are reused")
panel.scroll:SetVerticalScroll(23 * 100)
assert(panel.rows[1].shade.gradient[2] == darkGradient[2],
  "An even-row scroll must restore the dark stripe")
assert(panel.rows[1].entry.quantity == 2907, "The viewport must render the scrolled entry, not the first one")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(GameTooltip.link == link, "Tooltips must use the saved link after the item leaves inventory")
assert(GameTooltip.lines[1] == "Quantity: +2907",
  "The full signed quantity must also remain readable in the tooltip")
panel.search:SetText("not present")
panel.search.scripts.OnTextChanged(panel.search)
assert(#panel.filtered == 0 and panel.empty.shown)
panel.search:SetText("")
panel.search.scripts.OnTextChanged(panel.search)
assert(#panel.filtered == 3000 and panel.rows[1].entry.quantity == 3007)
assert(log.repeating.method == "Purge" and log.repeating.delay == 300
  and callbacks.OnProfileChanged == "SyncProfile" and log.events.MAIL_SEND_SUCCESS == "OnMailSuccess")
log:SetLoggingEnabled(false)
assert(not log:IsEnabled() and not log.active and log.repeating.cancelled and not next(log.events)
  and popup.id == "SLACKHACKS_DISABLE_INVENTORY_LOG_CLEAR", "Disabling must stop the Ace3 module and offer log clearing")
bags[0][1].stackCount = 1
log:QueueReconcile()
log:Reconcile()
assert(#data.entries == 3000, "Dismissing the clear offer must preserve history and stop new entries")
local menu = {}
log:AddMenu(nil, menu)
assert(#menu == 1 and menu[1].text == "Open Inventory Log" and menu[1].notCheckable)
menu[1].func()
assert(not panel.shown and not log:IsLoggingEnabled() and popup.id == "SLACKHACKS_ENABLE_INVENTORY_LOG"
  and StaticPopupDialogs[popup.id].button2 == NO,
  "Opening disabled history must wait for confirmation without showing the window")
StaticPopupDialogs[popup.id].OnAccept(nil, popup.data)
assert(panel.shown and log:IsLoggingEnabled() and log.active and #data.entries == 3000,
  "Accepting must enable logging and open the preserved history")
local modernButtons = {}
--- Capture modern open actions.
function root:CreateButton(title, select) modernButtons[title] = select end
log:AddMenu(root)
assert(not selections["Inventory Log"] and modernButtons["Open Inventory Log"],
  "The shared modern menu must not include an Inventory Log checkbox")
popup = nil
panel:Hide()
modernButtons["Open Inventory Log"]()
assert(panel.shown and not popup, "Enabled logging must open directly without an enable offer")
log:SetLoggingEnabled(false)
popup = nil
log:Open()
assert(not panel.shown and not log:IsLoggingEnabled() and popup.id == "SLACKHACKS_ENABLE_INVENTORY_LOG",
  "Direct Inventory Log opens must wait for confirmation before showing the window")
modernButtons["Open Inventory Log"]()
assert(not panel.shown and not log:IsLoggingEnabled() and #data.entries == 3000
  and popup.id == "SLACKHACKS_ENABLE_INVENTORY_LOG",
  "Declining the modern menu's enable offer must preserve history, leave the window closed, and keep logging disabled")
local offeredProfile, enableOffer, noticeCount = SlackHacks.db.profile, popup.data, #notices
SlackHacks.db.profile = { listviewBag = {}, inventoryLog = { enabled = false } }
StaticPopupDialogs[popup.id].OnAccept(nil, enableOffer)
assert(not panel.shown and not log:IsLoggingEnabled() and #notices == noticeCount + 1,
  "A stale enable offer must not enable a different profile or open the window")
SlackHacks.db.profile = offeredProfile
local offeredSettings = log:GetSettings()
SlackHacks.db.profile.inventoryLog = { enabled = false }
noticeCount = #notices
StaticPopupDialogs[popup.id].OnAccept(nil, enableOffer)
assert(not panel.shown and not log:IsLoggingEnabled() and #notices == noticeCount + 1,
  "Resetting settings within the same profile must invalidate an older enable offer")
SlackHacks.db.profile.inventoryLog = offeredSettings
local showPopup = StaticPopup_Show
--- Simulate a native popup failing to open.
function StaticPopup_Show() return nil end
noticeCount = #notices
log:Open()
assert(not panel.shown and not log:IsLoggingEnabled() and #notices == noticeCount + 1,
  "A missing enable confirmation must report the failure without enabling logging or showing the window")
StaticPopup_Show = showPopup
local ledgerButton = CreateFrame("Button")
log:ConfigureButton(ledgerButton)
assert(ledgerButton.normalTexture == "Interface\\Icons\\INV_Scroll_03")
ledgerButton.scripts.OnEnter(ledgerButton)
assert(GameTooltip.text == "Inventory Log")
panel:Hide()
popup = nil
ledgerButton.scripts.OnClick()
assert(not panel.shown and not log:IsLoggingEnabled() and popup.id == "SLACKHACKS_ENABLE_INVENTORY_LOG",
  "The footer button must leave the window closed until enable confirmation is accepted")
StaticPopupDialogs[popup.id].OnAccept(nil, popup.data)
assert(panel.shown and log:IsLoggingEnabled(), "Accepting the footer's confirmation must enable and open the ledger")
popup = nil
panel:Hide()
ledgerButton.scripts.OnClick()
assert(panel.shown and log:IsLoggingEnabled() and not popup,
  "An enabled ledger must also open directly from its footer button")
local legacyFilters
--- Capture the shared legacy filter menu.
function EasyMenu(entries) legacyFilters = entries end
SlackHacks.ListviewBag:OpenInventoryLogFilters({}, nil, log)
assert(legacyFilters[1].text == "Show All" and legacyFilters[2].text == "Uncheck All"
  and legacyFilters[3].text == "Actions" and legacyFilters[4].text == "Looted"
  and log.filtersMenu ~= SlackHacks.ListviewBag.filtersMenu)
local legacyMailLabels = {}
for _, entry in ipairs(legacyFilters) do
  assert(entry.text ~= "Essentials" and entry.text ~= "Unknown" and entry.text ~= "Used",
    "The legacy ledger filter must not offer retired actions or Listview Bag Essentials")
  legacyMailLabels[entry.text] = true
end
assert(legacyMailLabels.Received and legacyMailLabels.Sent,
  "The legacy ledger filter must use the same mail labels")
legacyFilters[2].func()
for _, entry in ipairs(legacyFilters) do
  if entry.checked then
    assert(entry.checked() == false, "Legacy Uncheck All must deselect every visible ledger checkbox")
  end
end
assert(#log:GetFilteredEntries("") == 0 and panel.empty.shown,
  "Legacy Uncheck All must immediately refresh the ledger to show no matching entries")
legacyFilters[1].func()
assert(#log:GetFilteredEntries("") == 3000 and panel.filters.text == "Filters (None)",
  "Legacy Show All must restore the ledger after Uncheck All")
legacyFilters[5].func()
assert(data.actions.Quest == false and panel.filters.text == "Filters (1)")
assert(log:IsEnabled(), "A parent shutdown does not clear the module's desired enabled state")
log.active = false
log:OnDisable()
hooks.SendMail()
hooks.BuyMerchantItem(1, 1)
log:Expect("Sold", link, 1, -1)
bags[0][1].stackCount = 2
log:Reconcile()
assert(#data.entries == 3000, "Permanent secure hooks must not keep logging after addon shutdown")

SlackHacks.rootEnabled = false
log:SyncProfile()
assert(not log.active and log:IsEnabled(), "Profile callbacks must not activate children while the parent is disabled")
SlackHacks.rootEnabled = true
log:SyncProfile()
local originalProfile = SlackHacks.db.profile
local disabledProfile = { listviewBag = {}, inventoryLog = { enabled = false } }
SlackHacks.db.profile = disabledProfile
log:SyncProfile()
assert(not log.active and callbacks.OnProfileChanged == "SyncProfile" and #data.entries == 3000)
SlackHacks.db.profile = originalProfile
log:SyncProfile()
assert(log.active and #data.entries == 3000, "Profile changes must reactivate the module without deleting character history")
log:SetLoggingEnabled(false)
local stale = popup
log:SetLoggingEnabled(true)
StaticPopupDialogs[stale.id].OnAccept(nil, stale.data)
assert(#data.entries == 3000, "A stale disable offer must not clear a re-enabled module's history")
log:SetLoggingEnabled(false)
stale = popup
SlackHacks.db.profile = disabledProfile
log:SyncProfile()
StaticPopupDialogs[stale.id].OnAccept(nil, stale.data)
assert(#data.entries == 3000, "A stale disable offer must not clear history after switching profiles")
SlackHacks.db.profile = originalProfile
log:SyncProfile()
log:RequestClearLog(originalProfile)
StaticPopupDialogs[popup.id].OnAccept(nil, popup.data)
assert(#data.entries == 0 and not log.active, "Accepting the disable offer must clear history without enabling the module")
log:SetLoggingEnabled(true)
log:Record({ link = link }, "Sold", 4, -1)
data.actions.Quest = false
log:GetSettings().sourcesToLog.Gather = false
log:SetEntriesToKeep("7")
MerchantFrame:Show()
hooks[C_Container].UseContainerItem(0, 1)
log:RequestClearLog()
assert(#data.entries == 1 and popup.id == "SLACKHACKS_CLEAR_INVENTORY_LOG",
  "Explicit clearing must wait for confirmation")
StaticPopupDialogs[popup.id].OnAccept(nil, popup.data)
assert(#data.entries == 0 and log.active and data.actions.Quest == false
  and log:GetSettings().entriesToKeep == 7 and log:GetSettings().sourcesToLog.Gather == false
  and #panel.filtered == 0 and rawget(panel.rows[1], "entry") == nil,
  "Clearing must preserve module preferences and display filters")
bags[0] = {}
log:Reconcile()
assert(#data.entries == 1 and data.entries[1].action == "Sold" and data.entries[1].quantity == 2,
  "Clearing history must not invalidate an in-flight transaction")
log:Record({ link = link }, "Sent", 1, -1, "Long Mail Recipient-Realm")
log:Record({ link = link }, "Trade Received", 1, 1, "Trade Partner-Realm")
log:Open()
assert(panel.rows[1].action.text == "Trade Received" and panel.rows[1].counterparty.text == "Trade Partner-Realm"
  and panel.rows[2].action.text == "Sent" and panel.rows[2].counterparty.text == "Long Mail Recipient-Realm"
  and panel.rows[1].counterparty.fontSize < panel.rows[1].action.fontSize
  and panel.rows[1].counterparty.points.LEFT[2] < panel.rows[1].action.points.LEFT[2],
  "Transfer counterparties must appear beneath the action without changing its filter key")
assert(panel.rows[1].action.points.LEFT[2] + panel.rows[1].action:GetHeight() / 2
    <= panel.rows[1]:GetHeight() / 2
  and panel.rows[1].counterparty.points.LEFT[2] - panel.rows[1].counterparty:GetHeight() / 2
    >= -panel.rows[1]:GetHeight() / 2,
  "Both transfer text lines must fit within the reduced row spacing")
assert(panel.rows[1].quantity.text == "+1" and panel.rows[2].quantity.text == "-1",
  "Known transaction quantities must show plus for gains and minus for losses")
assert(panel.rows[1].quantity.textColor[1] == GREEN_FONT_COLOR.r
  and panel.rows[1].quantity.textColor[2] == GREEN_FONT_COLOR.g
  and panel.rows[1].quantity.textColor[3] == GREEN_FONT_COLOR.b
  and panel.rows[2].quantity.textColor[1] == RED_FONT_COLOR.r
  and panel.rows[2].quantity.textColor[2] == RED_FONT_COLOR.g
  and panel.rows[2].quantity.textColor[3] == RED_FONT_COLOR.b,
  "Gains must use Blizzard's green font color and losses its red font color")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(GameTooltip.lines[2] == "Traded from: Trade Partner-Realm")
panel.rows[2].scripts.OnEnter(panel.rows[2])
assert(GameTooltip.lines[2] == "Sent to: Long Mail Recipient-Realm")
panel.rows[3].scripts.OnEnter(panel.rows[3])
assert(#GameTooltip.lines == 1 and GameTooltip.lines[1] == "Quantity: -2",
  "Entries without counterparty metadata must show their quantity without stale transfer details")
log:Record({ link = link }, "Traded", 1, -1, "Trade Partner-Realm")
log:Refresh()
assert(panel.rows[1].quantity.textColor[1] == RED_FONT_COLOR.r
  and panel.rows[1].quantity.textColor[2] == RED_FONT_COLOR.g,
  "Reusing a formerly positive row for a loss must replace its green color")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(GameTooltip.lines[2] == "Traded to: Trade Partner-Realm")
log:Record({ link = link }, "Mail", 5, 1, "Mail Sender-Realm")
log:Refresh()
assert(panel.rows[1].action.text == "Received" and panel.rows[1].counterparty.text == "Mail Sender-Realm"
  and panel.rows[1].counterparty.shown
  and panel.rows[1].action:GetStringWidth() <= panel.rows[1].action:GetWidth()
  and panel.rows[1].counterparty.points.LEFT[2] < panel.rows[1].action.points.LEFT[2],
  "Incoming mail must show its sender beneath Mail")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(GameTooltip.lines[1] == "Quantity: +5" and GameTooltip.lines[2] == "Mail from: Mail Sender-Realm"
  and #GameTooltip.lines == 2, "Incoming mail tooltips must identify the sender")
log:Record({ link = link }, "Mail", 1, 1)
log:Refresh()
assert(panel.rows[1].action.text == "Received" and not panel.rows[1].counterparty.shown,
  "Older incoming mail without a sender must not invent one or retain a recycled row's name")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(GameTooltip.lines[2] == "Mail received (sender unavailable)",
  "Missing historical sender information must be explicit in the tooltip")
log:Record({ link = link }, "Guild Bank Withdrawn", 1, 1)
log:Refresh()
assert(panel.rows[1].action.text == "Withdrawn (Guild)"
  and panel.rows[1].action:GetStringWidth() <= panel.rows[1].action:GetWidth(),
  "Long action names must fit in the ledger's fixed-width action column")
local previousQuestFilter = data.actions.Quest
data.actions.Quest = true
local questName = "A Very Long Quest Name That Does Not Fit the Action Column"
log:Record({ link = link }, "Quest", 1, 1, nil, { questID = 98310, questName = questName })
log:Refresh()
local questRow = panel.rows[1]
assert(questRow.action.text == "Quest" and questRow.counterparty.text == questName
  and questRow.counterparty.shown and questRow.counterparty.fontSize < questRow.action.fontSize
  and questRow.counterparty.points.LEFT[2] < questRow.action.points.LEFT[2]
  and not questRow.lootLocation.shown,
  "Quest titles must use the existing smaller secondary line beneath the unchanged action label")
questRow.scripts.OnEnter(questRow)
assert(#GameTooltip.lines == 2 and GameTooltip.lines[2] == "Quest: " .. questName,
  "Hover must show the full quest title even when the narrow column truncates it")
log:Record({ link = link }, "Quest", 1, 1)
log:Refresh()
assert(not questRow.counterparty.shown and questRow.counterparty.text == "",
  "Older quest entries without captured IDs must not inherit a recycled row's quest title")
data.actions.Quest = previousQuestFilter
log:Record({ link = other }, "Looted", 1, 1)
log:Refresh()
assert(panel.rows[1].entry.stackSize == 1 and panel.rows[1].quantity.text == ""
  and not panel.rows[1].counterparty.shown and not panel.rows[1].lootLocation.shown,
  "Nonstackable singletons and older loot entries must not show redundant quantities or invented details")
local mobName, lootPlace = "A Very Long Forest Wolf Name", "Goldshire, Elwynn Forest"
log:Record({ link = link }, "Looted", 2, 1, nil, { lootSource = mobName, lootLocation = lootPlace })
log:Refresh()
local lootRow = panel.rows[1]
assert(lootRow.action.text == "Looted" and lootRow.counterparty.text == mobName
  and lootRow.lootLocation.text == lootPlace and lootRow.counterparty.shown and lootRow.lootLocation.shown
  and lootRow.action.fontSize < 9 and lootRow.counterparty.fontSize < 7 and lootRow.lootLocation.fontSize < 7
  and lootRow.action.points.LEFT[2] > lootRow.counterparty.points.LEFT[2]
  and lootRow.counterparty.points.LEFT[2] > lootRow.lootLocation.points.LEFT[2],
  "Looted must show a smaller action label, then the mob and location in very small text")
assert(lootRow.action.points.LEFT[2] + lootRow.action:GetHeight() / 2 <= lootRow:GetHeight() / 2
  and lootRow.action.points.LEFT[2] - lootRow.action:GetHeight() / 2
    >= lootRow.counterparty.points.LEFT[2] + lootRow.counterparty:GetHeight() / 2
  and lootRow.counterparty.points.LEFT[2] - lootRow.counterparty:GetHeight() / 2
    >= lootRow.lootLocation.points.LEFT[2] + lootRow.lootLocation:GetHeight() / 2
  and lootRow.lootLocation.points.LEFT[2] - lootRow.lootLocation:GetHeight() / 2 >= -lootRow:GetHeight() / 2,
  "All three loot-detail lines must fit without overlap inside the unchanged row height")
lootRow.scripts.OnEnter(lootRow)
assert(GameTooltip.lines[2] == "Looted from: " .. mobName and GameTooltip.lines[3] == "Location: " .. lootPlace,
  "Tooltips must retain full loot details when the narrow action column truncates them")
log:Record({ link = link }, "Looted", 1, 1, nil, { lootLocation = lootPlace })
log:Refresh()
assert(not lootRow.counterparty.shown and lootRow.lootLocation.shown,
  "A known location must not require an invented mob name")
local previousGatheredSetting = log:GetSettings().sourcesToLog.Gather
log:GetSettings().sourcesToLog.Gather = true
log:Record({ link = link }, "Gathered", 2, 1, nil, { lootSource = mobName, lootLocation = lootPlace })
log:Refresh()
assert(lootRow.action.text == "Gathered" and lootRow.action.fontSize < 9
  and lootRow.counterparty.text == mobName and lootRow.lootLocation.text == lootPlace
  and lootRow.counterparty.shown and lootRow.lootLocation.shown,
  "Skinning's Gathered rows must use the same compact mob and location layout as Looted")
lootRow.scripts.OnEnter(lootRow)
assert(GameTooltip.lines[2] == "Skinned from: " .. mobName and GameTooltip.lines[3] == "Location: " .. lootPlace,
  "Skinning tooltips must retain the full creature and location details")
log:Record({ link = link }, "Gathered", 1, 1, nil, { lootLocation = lootPlace })
log:Refresh()
assert(lootRow.action.text == "Gathered" and not lootRow.counterparty.shown
  and lootRow.lootLocation.shown and lootRow.lootLocation.text == lootPlace
  and lootRow.lootLocation.points.LEFT[2] < lootRow.action.points.LEFT[2]
  and lootRow.lootLocation.points.LEFT[2] > -8,
  "Mining and herb locations must appear directly beneath Gathered without an empty mob-name line")
lootRow.scripts.OnEnter(lootRow)
assert(#GameTooltip.lines == 2 and GameTooltip.lines[2] == "Location: " .. lootPlace,
  "Node gathering tooltips must show the full location without stale skinning attribution")
log:Record({ link = fishingEntry.link }, fishingEntry.action, fishingEntry.quantity,
  fishingEntry.direction, nil, fishingEntry)
log:Refresh()
assert(lootRow.action.text == "Gathered" and lootRow.action.fontSize < 9
  and not lootRow.counterparty.shown and lootRow.lootLocation.shown
  and lootRow.lootLocation.text == "Goldshire, Elwynn Forest",
  "Captured fishing locations must appear beneath the compact Gathered action without a guessed pool name")
lootRow.scripts.OnEnter(lootRow)
assert(#GameTooltip.lines == 2 and GameTooltip.lines[2] == "Location: Goldshire, Elwynn Forest",
  "Fishing tooltips must show the captured location without stale skinning attribution")
log:Record({ link = link }, "Gathered", 1, 1)
log:Refresh()
assert(lootRow.action.fontSize == 9 and not lootRow.counterparty.shown and not lootRow.lootLocation.shown,
  "Other gathering and older Gathered entries must keep their normal layout without stale skinning details")
log:GetSettings().sourcesToLog.Gather = previousGatheredSetting
log:Record({ link = link }, "Traded", 1, -1, "Trade Partner-Realm")
log:Refresh()
assert(lootRow.action.fontSize == 9 and lootRow.action:GetHeight() == 12
  and lootRow.counterparty.fontSize == 7 and lootRow.counterparty:GetHeight() == 10
  and lootRow.counterparty.text == "Trade Partner-Realm" and not lootRow.lootLocation.shown
  and lootRow.lootLocation.text == "",
  "Recycling a loot row for a transfer must restore its normal fonts and clear loot-only details")
log:Record({ link = link }, "Looted", 1, 1)
log:Refresh()
assert(lootRow.action.fontSize == 9 and not lootRow.counterparty.shown and not lootRow.lootLocation.shown,
  "Older loot entries without captured metadata must keep their normal single-line layout")
log:Record({ link = link, stackSize = 20 }, "Looted", 1, 1)
log:Refresh()
assert(panel.rows[1].quantity.text == "+1", "A single unit of a stackable item must retain its signed count")
local quantityLabel = panel.rows[1].quantity
local measureQuantity = quantityLabel.GetStringWidth
--- Simulate native glyph widths that exceed the former quantity-column sizes.
---@return number width Natural text width.
function quantityLabel:GetStringWidth()
  if self.text == "+5" then return 13 end
  if self.text == "+20" then return 21 end
  return measureQuantity(self)
end
log:Record({ link = link, stackSize = 20 }, "Purchased", 5, 1)
log:Refresh()
assert(panel.rows[1].quantity.text == "+5"
  and quantityLabel:GetStringWidth() <= quantityLabel:GetWidth(),
  "A five-unit vendor bundle must display +5 even with wider native font glyphs")
log:Record({ link = link, stackSize = 20 }, "Looted", 20, 1)
log:Refresh()
assert(panel.rows[1].quantity.text == "+20"
  and quantityLabel:GetStringWidth() <= quantityLabel:GetWidth(),
  "Signed two-digit quantities must remain visible after borrowing space from Item")
quantityLabel.GetStringWidth = measureQuantity
log:Record({ link = link }, "Looted", 1, 1)
data.entries[#data.entries].quantity = nil
log:Refresh()
assert(panel.rows[1].quantity.text == "", "Unknown quantities must be empty without placeholder ellipses")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(#GameTooltip.lines == 0, "Unknown quantities must not be invented in the tooltip")
log:Record({ link = link }, "Looted", 10000, 1)
log:Refresh()
assert(panel.rows[1].quantity.text == "")
panel.rows[1].scripts.OnEnter(panel.rows[1])
assert(GameTooltip.lines[1] == "Quantity: +10000", "Clipped signed quantities must remain available in tooltips")
log:Record({ link = other, stackSize = 1 }, "Looted", 2, 1)
log:Refresh()
assert(panel.rows[1].quantity.text == "+2", "Multiple nonstackable copies must still show their signed quantity")
local savedEntry, itemInfo = data.entries[#data.entries], C_Item.GetItemInfo
savedEntry.direction = nil
log:Refresh()
assert(panel.rows[1].quantity.text == "2", "Older entries without a direction must not invent a gain or loss sign")
local mailRed, mailGreen, mailBlue, mailAlpha = MailTextFontNormal:GetTextColor()
assert(panel.rows[1].quantity.textColor[1] == mailRed
  and panel.rows[1].quantity.textColor[2] == mailGreen
  and panel.rows[1].quantity.textColor[3] == mailBlue
  and panel.rows[1].quantity.textColor[4] == mailAlpha,
  "Unsigned historical quantities must reset recycled rows to the normal mail-text color")
savedEntry.direction = 1
savedEntry.stackSize, savedEntry.name, savedEntry.category = nil, "Saved item name", "equipment"
--- Simulate an unavailable item cache while refreshing older saved entries.
function C_Item.GetItemInfo() return nil end
log:Refresh()
assert(savedEntry.name == "Saved item name" and savedEntry.category == "equipment",
  "Loading missing stackability metadata must not discard existing saved names or categories")
C_Item.GetItemInfo = itemInfo
savedEntry.category, data.categories.special = "special", false
log:MigrateCharacterSettings(SlackHacks.db.char)
log:Refresh()
assert(savedEntry.category == "consumables" and data.categories.special == nil,
  "Older Essentials entries must resolve to their normal categories once item metadata is available")
print("Inventory log tracking, retention, filters, and UI tests passed")
