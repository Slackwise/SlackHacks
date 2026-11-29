-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_auction.lua
SlackHacks = setmetatable({ db = { global = {} } }, { __index = _G })
SlackHacks.Self = SlackHacks
SlackHacks.addonName = "SlackHacks"
local forever = false
function SlackHacks.isForever() return forever end
local warnings, frames, ticker = {}, {}, nil
local now, profileTime, resultCost, resultReads = 100, 0, 0, 0
local timers = {}
function SlackHacks.prn(text) warnings[#warnings + 1] = text end
function GetNormalizedRealmName() return "TestRealm" end
function UnitFactionGroup() return "Alliance" end
function GetCurrentRegion() return 1 end
function GetTime() return now end
function debugprofilestop() return profileTime end
function time() return 123456 end
UIParent = {}
--- Create a mock UI object that records progress and layout settings.
---@return table object Mock UI object.
local function widget()
  local object = { scripts = {}, points = {}, shown = false }
  setmetatable(object, { __index = function() return function() end end })
  function object:SetScript(name, callback) self.scripts[name] = callback end
  function object:SetPoint(point, ...) self.points[point] = { ... } end
  function object:ClearAllPoints() self.points = {} end
  function object:SetSize(width, height) self.width, self.height = width, height end
  function object:SetHeight(height) self.height = height end
  function object:GetWidth() return self.width end
  function object:GetHeight() return self.height end
  function object:SetText(text) self.text = text end
  function object:SetTexture(texture) self.texture = texture end
  function object:SetAtlas(atlas) self.atlas = atlas end
  function object:SetStatusBarTexture(texture) self.statusTexture = texture end
  function object:SetMinMaxValues(minimum, maximum) self.minimum, self.maximum = minimum, maximum end
  function object:SetValue(value) self.value = value end
  function object:CreateFontString(_, _, font)
    local text = widget()
    text.font = font
    return text
  end
  function object:CreateTexture() return widget() end
  function object:Show() self.shown = true end
  function object:Enable() self.enabled = true end
  function object:Disable() self.enabled = false end
  function object:Hide()
    local wasShown = self.shown
    self.shown = false
    if wasShown and self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  return object
end
--- Create a minimal frame for the scanner and progress window.
---@param frameType string Widget type.
---@param name string|nil Frame name.
---@param parent table|nil Parent frame.
---@param template string|nil UI template.
---@return table frame Mock frame.
function CreateFrame(frameType, name, parent, template)
  local frame = widget()
  frame.shown = true
  frame.frameType, frame.name, frame.parent, frame.template = frameType, name, parent, template
  if template == "SimplePanelTemplate" then frame.Inset, frame.Bg = widget(), widget() end
  if template == "ObjectiveTrackerProgressBarTemplate" then
    frame:SetPoint("CENTER")
    frame.Bar = widget()
    frame.Bar:SetSize(180, 15)
    frame.Bar:SetPoint("RIGHT", 15, 0)
    frame.Bar.BorderLeft, frame.Bar.BorderRight = widget(), widget()
    frame.Bar.BorderLeft:SetSize(9, 22)
    frame.Bar.BorderRight:SetSize(9, 22)
  end
  frames[#frames + 1] = frame
  return frame
end
ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
C_Container = { GetContainerItemInfo = function() return { hyperlink = "item:42", isBound = false } end }
C_Timer = {
  NewTicker = function(_, callback)
    ticker = { callback = callback, cancelled = false }
    function ticker:Cancel() self.cancelled = true end
    return ticker
  end,
  After = function(delay, callback) timers[#timers + 1] = { delay = delay, callback = callback } end,
}
local hooks = {}
function hooksecurefunc(object, name, callback) hooks[name] = callback end
local key = { itemID = 42, itemLevel = 1, itemSuffix = 0, battlePetSpeciesID = 0 }
local full, searches, more, refreshes = false, 0, 0, 0
local results = { { unitPrice = 10, quantity = 2 }, { unitPrice = 20, quantity = 8 } }
C_AuctionHouse = {
  GetItemKeyFromItem = function() return key end,
  IsThrottledMessageSystemReady = function() return true end,
  SendSearchQuery = function()
    searches = searches + 1
    hooks.SendSearchQuery()
  end,
  SendSellSearchQuery = function() end,
  RequestMoreCommoditySearchResults = function()
    more = more + 1
    hooks.RequestMoreCommoditySearchResults()
  end,
  RequestMoreItemSearchResults = function() end,
  HasFullCommoditySearchResults = function() return full end,
  HasFullItemSearchResults = function() return full end,
  GetNumCommoditySearchResults = function() return #results end,
  GetCommoditySearchResultInfo = function(_, index)
    profileTime, resultReads = profileTime + resultCost, resultReads + 1
    return results[index]
  end,
  GetNumItemSearchResults = function() return #results end,
  GetItemSearchResultInfo = function(_, index) return results[index] end,
}
assert(loadfile("ListviewBagAuction.lua"))()
local auction = SlackHacks.ListviewBagAuction
local low, average = auction.Summarize(key, true)
assert(low == 10 and average == 18, "commodity average must be quantity-weighted")
results = { { buyoutAmount = 20, quantity = 2 }, { buyoutAmount = 160, quantity = 8 } }
low, average = auction.Summarize(key, false)
assert(low == 10 and average == 18, "stack buyouts must be converted to per-item prices")
results = { { unitPrice = 10, quantity = 2 }, { unitPrice = 20, quantity = 8 } }
local items = { { link = "item:42", bagID = 0, slot = 1 } }
auction.Start(items, function() refreshes = refreshes + 1 end)
assert(ticker and not ticker.cancelled)
local listener = frames[1]
local window = frames[2]
assert(window.template == "SimplePanelTemplate" and window.title.text == "Checking Auction Prices"
  and window.headline.texture == "Interface\\QuestFrame\\UI-QuestLogTitleHighlight"
  and window.cancel.template == "SharedButtonSmallTemplate" and window.addonLabel.text == "SlackHacks"
  and window.CloseButton.template == "UIPanelCloseButtonDefaultAnchors",
  "The scan window must use the reminder panel styling")
assert(window.barFrame.template == "ObjectiveTrackerProgressBarTemplate" and window.barFrame.shown
  and window.bar == window.barFrame.Bar
  and window.bar.minimum == 0 and window.bar.maximum == 1 and window.bar.value == 0
  and window.text.text == "0 / 1 items", "Retail progress must begin at zero")
assert(window.bar.width == window.width * 0.8 and window.bar.height == 15 * 1.5
  and window.bar.BorderLeft.height == 22 * 1.5 and window.bar.BorderRight.height == 22 * 1.5
  and window.bar.points.CENTER and not window.bar.points.RIGHT
  and window.barFrame.points.TOP and not window.barFrame.points.CENTER,
  "The tracker bar and border must resize and center within the window")
ticker.callback()
assert(searches == 1, "the initial query must be sent")
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
ticker.callback()
assert(more == 1, "incomplete results must request another page")
full = true
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_ADDED", 42)
local quote = auction.GetQuote("item:42")
assert(quote.minimum == 10 and quote.average == 18 and quote.timestamp == 123456)
assert(ticker.cancelled and refreshes > 0, "completion must stop the ticker and refresh")
assert(window.bar.value == 1 and window.text.text == "1 / 1 items" and not window.shown,
  "Completion must update the progress before hiding the window")
local twoItems = { items[1], items[1] }
auction.Start(twoItems, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(window.bar.value == 1 and window.bar.maximum == 2 and window.text.text == "1 / 2 items",
  "The progress bar must advance for a partial scan")
window.cancel.scripts.OnClick()
assert(ticker.cancelled and not window.shown, "Cancel must stop and hide the active scan")
auction.Start(items, function() end)
assert(window.bar.value == 0 and window.bar.maximum == 1 and window.text.text == "0 / 1 items",
  "Restarting must reset the progress")
window.CloseButton.scripts.OnClick()
assert(ticker.cancelled and not window.shown, "Closing the window must cancel the scan")
auction.Start(items, function() end)
window:Hide()
assert(ticker.cancelled, "Hiding the window must cancel the scan")

local batchedRefreshes = 0
local threeItems = { items[1], items[1], items[1] }
auction.Start(threeItems, function() batchedRefreshes = batchedRefreshes + 1 end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(batchedRefreshes == 0, "Individual quotes must not rebuild the bag immediately")
now = now + 1
ticker.callback()
assert(batchedRefreshes == 1, "Pending quotes must refresh periodically")
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(batchedRefreshes == 2 and ticker.cancelled, "Completion must flush pending quotes only once")

batchedRefreshes = 0
auction.Start(twoItems, function() batchedRefreshes = batchedRefreshes + 1 end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
window.cancel.scripts.OnClick()
assert(batchedRefreshes == 1 and ticker.cancelled, "Cancellation must display previously completed quotes")

results = {}
for index = 1, 250 do results[index] = { unitPrice = index, quantity = 1 } end
resultReads = 0
auction.Start(items, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(resultReads == 100 and listener.scripts.OnUpdate and window.bar.value == 0,
  "Large summaries must yield after a bounded number of results")
local searchesDuringSummary = searches
now = now + 31
ticker.callback()
assert(searches == searchesDuringSummary and not ticker.cancelled,
  "A pending summary must not send another query or time out while processing")
listener.scripts.OnUpdate()
assert(resultReads == 200 and not ticker.cancelled, "A summary must resume on the next frame")
listener.scripts.OnUpdate()
quote = auction.GetQuote("item:42")
assert(resultReads == 250 and quote.minimum == 1 and quote.average == 126 and ticker.cancelled
  and not listener.scripts.OnUpdate, "The completed summary must publish the exact weighted prices")

resultReads, resultCost, profileTime = 0, 0.21, 0
auction.Start(items, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(resultReads == 10 and listener.scripts.OnUpdate, "Slow result reads must yield at the time budget")
window.cancel.scripts.OnClick()
assert(ticker.cancelled and not listener.scripts.OnUpdate and auction.GetQuote("item:42") == quote,
  "Cancellation must discard unfinished summaries and stop frame updates")

resultReads, resultCost = 0, 0
auction.Start(items, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
results = {}
for index = 1, 150 do results[index] = { unitPrice = 20, quantity = 1 } end
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(resultReads == 200 and listener.scripts.OnUpdate, "New results must restart a pending summary")
listener.scripts.OnUpdate()
quote = auction.GetQuote("item:42")
assert(quote.minimum == 20 and quote.average == 20 and ticker.cancelled,
  "A restarted summary must not mix old and new results")

results = {}
for index = 1, 150 do results[index] = { unitPrice = 30, quantity = 1 } end
auction.Start(items, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
full = false
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(not listener.scripts.OnUpdate, "Incomplete replacement results must discard the pending summary")
local moreBeforeReplacement = more
ticker.callback()
assert(more == moreBeforeReplacement + 1, "Incomplete replacement results must request another page")
full = true
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_ADDED", 42)
listener.scripts.OnUpdate()
quote = auction.GetQuote("item:42")
assert(quote.minimum == 30 and quote.average == 30 and ticker.cancelled,
  "The completed replacement page must produce the new quote")

results = {}
for index = 1, 120 do results[index] = { buyoutAmount = index * 2, quantity = 2 } end
auction.Start(items, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "ITEM_SEARCH_RESULTS_UPDATED", key)
assert(listener.scripts.OnUpdate, "Item listings must also be processed incrementally")
listener.scripts.OnUpdate()
quote = auction.GetQuote("item:42")
assert(quote.minimum == 1 and quote.average == 61 and ticker.cancelled,
  "Incremental item listings must retain per-item weighted prices")

local getResult = C_AuctionHouse.GetCommoditySearchResultInfo
C_AuctionHouse.GetCommoditySearchResultInfo = function() error("result read failed") end
auction.Start(items, function() end)
ticker.callback()
local ok, failure = pcall(listener.scripts.OnEvent, listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(not ok and failure:find("result read failed", 1, true) and ticker.cancelled
  and not listener.scripts.OnUpdate and warnings[#warnings]:find("result processing failed", 1, true),
  "Summary errors must stop the scan and remain visible")
C_AuctionHouse.GetCommoditySearchResultInfo = getResult

results = { { unitPrice = 10, quantity = 2 }, { unitPrice = 20, quantity = 8 } }
Auctionator = { API = { v1 = {
  GetAuctionPriceByItemLink = function() return 77 end,
  GetAuctionAgeByItemLink = function() return 2 end,
} } }
C_AddOns = { IsAddOnLoaded = function(name) return name == "Auctionator_PriceHistoryTrends" end }
AUCTIONATOR_PRICE_HISTORY_TRENDS_CONFIG = { enabled = true, historyDays = 7, minPoints = 2, thresholdPercent = 5 }
Auctionator.Utilities = { DBKeyFromLink = function(_, callback) callback({ "42" }) end }
Auctionator.Database = {
  GetPrice = function() return 77 end,
  GetPriceHistory = function() return {
    { rawDay = 1, minSeen = 100, available = 4 }, { rawDay = 2, minSeen = 50, available = 8 },
  } end,
}
quote = auction.GetQuote("item:42")
assert(quote.minimum == 77 and quote.ageDays == 2 and quote.average == nil)
assert(quote.trend.percent == -23 and quote.trend.days == 1 and quote.trend.direction == "down",
  "trend must use the same scan-day baseline and current price as the companion tooltip")
local searchesBeforeAuctionator = searches
auction.Start(items, function() end)
assert(searches == searchesBeforeAuctionator, "Auctionator must suppress direct auction queries")
Auctionator = nil
auction.Start(items, function() end)
hooks.SendSearchQuery()
assert(ticker.cancelled and #warnings > 0, "another search must cancel the scan")
results = {}
auction.Start(items, function() end)
ticker.callback()
listener.scripts.OnEvent(listener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
quote = auction.GetQuote("item:42")
assert(quote and quote.minimum == nil and quote.timestamp == 123456 and ticker.cancelled,
  "an empty completed search must replace the old cached price")
auction.Start(items, function() end)
ticker.callback()
now = now + 31
ticker.callback()
assert(ticker.cancelled and warnings[#warnings]:find("could not be completed", 1, true),
  "timed-out searches must finish and report failure")
auction.Start(items, function() end)
C_Container.GetContainerItemInfo = function() return { hyperlink = "item:99", isBound = false } end
ticker.callback()
assert(ticker.cancelled and warnings[#warnings]:find("could not be completed", 1, true),
  "moved items must not be queried under the wrong link")
GetCurrentRegion = function() return 2 end
assert(auction.GetQuote("item:42") == nil, "cached prices must not leak between markets")
forever = true
assert(loadfile("ListviewBagAuction.lua"))()
local foreverAuction = SlackHacks.ListviewBagAuction
local firstFrame = #frames
foreverAuction.Start(twoItems, function() end)
local foreverListener, foreverWindow = frames[firstFrame + 1], frames[firstFrame + 2]
assert(foreverWindow.barFrame.template == "ObjectiveTrackerProgressBarTemplate" and foreverWindow.barFrame.shown
  and foreverWindow.bar.value == 0 and foreverWindow.bar.maximum == 2 and foreverWindow.text.text == "0 / 2 items",
  "Forever must use its native objective tracker bar at zero progress")
assert(foreverWindow.bar.width == foreverWindow.width * 0.8 and foreverWindow.bar.height == 15 * 1.5
  and foreverWindow.bar.BorderLeft.height == 22 * 1.5 and foreverWindow.bar.BorderRight.height == 22 * 1.5,
  "Forever's tracker bar and border must resize together")
C_Container.GetContainerItemInfo = function() return { hyperlink = "item:42", isBound = false } end
ticker.callback()
foreverListener.scripts.OnEvent(foreverListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(foreverWindow.bar.value == 1 and foreverWindow.bar.maximum == 2 and foreverWindow.text.text == "1 / 2 items",
  "Forever's tracker bar must reflect partial progress")
ticker.callback()
foreverListener.scripts.OnEvent(foreverListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 42)
assert(foreverWindow.bar.value == 2 and foreverWindow.text.text == "2 / 2 items"
  and ticker.cancelled and not foreverWindow.shown,
  "Forever's progress must reach full before completing the scan")
foreverAuction.Start(items, function() end)
assert(foreverWindow.bar.value == 0 and foreverWindow.bar.maximum == 1 and foreverWindow.text.text == "0 / 1 items",
  "A new Forever scan must reset the native bar")
foreverWindow.CloseButton.scripts.OnClick()
assert(ticker.cancelled and not foreverWindow.shown)

-- Quick Sell waits for live native pricing, rejects vendor-priced listings, and posts only from clicks.
local inventory = {
  [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false },
  [2] = { itemID = 200, hyperlink = "item:200", stackCount = 3, isBound = false },
}
local commodityPosts, itemPosts, confirmations, deposits = {}, {}, 0, 0
local throttleReady = false
local marketPrice, vendorValue, bestEntry = 50000, 1000, { buyoutAmount = 230000, quantity = 4 }
local lowerCommodityPrice, equipment, copperSupported = nil, true, true
COPPER_PER_SILVER = 100
local priceFull, saleQueries, salePages, nativeSelections = false, {}, 0, 0
C_Container = {
  GetContainerNumSlots = function(bagID) return bagID == 0 and 2 or 0 end,
  GetContainerItemInfo = function(bagID, slot) return bagID == 0 and inventory[slot] or nil end,
}
ItemLocation = {
  CreateFromBagAndSlot = function(_, bagID, slot)
    return { bag = bagID, slot = slot, IsValid = function() return true end }
  end,
}
C_Item = {
  --- Supply vendor metadata, including an explicitly unavailable value.
  ---@param link string Item link.
  GetItemInfo = function(link)
    local vendorPrice = 100
    if link == "item:100" then vendorPrice = vendorValue end
    return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, vendorPrice
  end,
  --- Supply metadata used by the native equipment-price selector.
  ---@return number level Current equipment level.
  GetCurrentItemLevel = function() return 25 end,
  --- Supply the native equipment quality.
  ---@return number quality Item quality.
  GetItemQuality = function() return 3 end,
}
Enum = { ItemCommodityStatus = { Item = 1, Commodity = 2 } }
AuctionHouseSearchContext = { SellCommodities = 1, SellItems = 2 }
AuctionHouseFrame = {
  --- Supply the same sorting configuration used by the native sell view.
  ---@param _ table Auction House frame.
  ---@param context number Native search context.
  ---@return table sorts Sort configuration.
  GetSortsForContext = function(_, context) return { { sortOrder = context, reverseSort = false } } end,
}
AuctionHouseUtil = {
  --- Model native equipment sell keys, which include comparable item levels in one search.
  ---@param itemKey table Exact bag item's key.
  ---@return table itemKey Native sell item key.
  ConvertItemSellItemKey = function(itemKey)
    if equipment then itemKey.itemLevel, itemKey.itemSuffix = 0, 0 end
    return itemKey
  end,
}
AuctionHouseItemSellFrameMixin = {
  --- Supply Blizzard's selected listing without reimplementing its variant-selection algorithm.
  ---@param self table Native selection context.
  ---@return table|nil entry Selected native listing.
  GetBestEntry = function(self)
    assert(self.itemLocation.slot == 2 and self.listDisplayedItemKey.itemID == 200
      and self.listDisplayedItemKey.itemLevel == (equipment and 0 or 25)
      and self.listDisplayedItemKey.itemSuffix == (equipment and 0 or 7),
      "Item pricing must use the native selector with the exact bag location and native sell key")
    nativeSelections = nativeSelections + 1
    return bestEntry
  end,
}
--- Format the selected price in the progress window.
---@param amount number Copper amount.
---@return string text Price.
function GetMoneyString(amount) return tostring(amount) end
RED_FONT_COLOR = {
  --- Model native red chat formatting.
  ---@param _ table Native color object.
  ---@param text string Text to color.
  ---@return string text Red-formatted text.
  WrapTextInColorCode = function(_, text) return "|cffff0000" .. text .. "|r" end,
}
GetCVar = function(name) assert(name == "auctionHouseDurationDropdown"); return "2" end
GetMoney = function() return 100000 end
C_AuctionHouse = {
  --- Report whether this client accepts copper-priced auctions.
  ---@return boolean supported Whether copper values are supported.
  SupportsCopperValues = function() return copperSupported end,
  IsThrottledMessageSystemReady = function() return throttleReady end,
  IsSellItemValid = function() return true end,
  GetItemCommodityStatus = function(location) return location.slot == 1 and 2 or 1 end,
  GetAvailablePostCount = function(location) return inventory[location.slot].stackCount end,
  CalculateCommodityDeposit = function(_, _, quantity) deposits = deposits + 1; return quantity end,
  CalculateItemDeposit = function(_, _, quantity) deposits = deposits + 1; return quantity end,
  ShouldAutoPopulatePrice = function() return true end,
  --- Supply an exact item key before native equipment-key conversion.
  ---@param location table Bag location.
  ---@return table itemKey Exact auction item key.
  GetItemKeyFromItem = function(location)
    return { itemID = inventory[location.slot].itemID, itemLevel = 25, itemSuffix = 7, battlePetSpeciesID = 0 }
  end,
  --- Supply native item type information.
  ---@param itemKey table Auction item key.
  ---@return table info Native item type information.
  GetItemKeyInfo = function(itemKey) return { isEquipment = itemKey.itemID == 200 and equipment } end,
  --- Record a fresh commodity price query and exercise the secure-search guard.
  ---@param itemKey table Auction item key.
  ---@param sorts table Native sort configuration.
  ---@param separate boolean Whether to separate owned auctions.
  SendSearchQuery = function(itemKey, sorts, separate)
    assert((itemKey.itemID == 100 and sorts[1].sortOrder == AuctionHouseSearchContext.SellCommodities
      or itemKey.itemID == 200 and not equipment and sorts[1].sortOrder == AuctionHouseSearchContext.SellItems)
      and separate == false)
    saleQueries[#saleQueries + 1] = itemKey.itemID
    hooks.SendSearchQuery()
  end,
  --- Record a native equipment search across comparable item levels.
  ---@param itemKey table Native sell item key.
  ---@param sorts table Native sort configuration.
  ---@param separate boolean Whether to separate owned auctions.
  SendSellSearchQuery = function(itemKey, sorts, separate)
    assert(itemKey.itemID == 200 and itemKey.itemLevel == 0 and itemKey.itemSuffix == 0
      and sorts[1].sortOrder == AuctionHouseSearchContext.SellItems and separate == false)
    saleQueries[#saleQueries + 1] = itemKey.itemID
    hooks.SendSellSearchQuery()
  end,
  --- Report whether every commodity page has arrived.
  ---@return boolean full Whether commodity results are complete.
  HasFullCommoditySearchResults = function() return priceFull end,
  --- Report whether every equipment page has arrived.
  ---@return boolean full Whether equipment results are complete.
  HasFullItemSearchResults = function() return priceFull end,
  --- Supply the loaded commodity count, including an optional cheaper later result.
  ---@return number count Loaded commodity listings.
  GetNumCommoditySearchResults = function()
    return lowerCommodityPrice and 2 or marketPrice and 1 or 0
  end,
  --- Supply live listings, including a cheaper price outside the first result.
  ---@param itemID number Commodity item ID.
  ---@param index number Listing index.
  ---@return table|nil result Live commodity listing.
  GetCommoditySearchResultInfo = function(itemID, index)
    assert(itemID == 100 and (index == 1 or index == 2))
    local price = index == 2 and lowerCommodityPrice or marketPrice
    return price and { unitPrice = price, quantity = 20 } or nil
  end,
  --- Supply the item-list APIs required by the native selection implementation.
  ---@return number count Loaded item listings.
  GetNumItemSearchResults = function() return bestEntry and 1 or 0 end,
  --- Supply the native item listing.
  ---@return table|nil result Live item listing.
  GetItemSearchResultInfo = function() return bestEntry end,
  --- Request an additional commodity page without treating partial data as an empty market.
  RequestMoreCommoditySearchResults = function()
    salePages = salePages + 1
    hooks.RequestMoreCommoditySearchResults()
  end,
  --- Request another equipment page.
  RequestMoreItemSearchResults = function() salePages = salePages + 1 end,
  PostCommodity = function(location, duration, quantity, price)
    commodityPosts[#commodityPosts + 1] = { location = location, duration = duration, quantity = quantity, price = price }
    inventory[location.slot] = nil
    return false
  end,
  ConfirmPostCommodity = function() error("Unexpected commodity confirmation") end,
  PostItem = function(location, duration, quantity, bid, price)
    itemPosts[#itemPosts + 1] = { location = location, duration = duration, quantity = quantity, bid = bid, price = price }
    return true
  end,
  ConfirmPostItem = function(location)
    confirmations = confirmations + 1
    inventory[location.slot] = nil
  end,
}
local quickSellRefreshes = 0
local quickSellItems = {
  { itemID = 100, link = "item:100", bagID = 0, slot = 1, count = 5 },
  { itemID = 200, link = "item:200", bagID = 0, slot = 2, count = 3 },
}
local firstPostFrame = #frames
foreverAuction.QuickSell(quickSellItems, function() quickSellRefreshes = quickSellRefreshes + 1 end)
local postListener = frames[firstPostFrame + 1]
local postWindow
for _, frame in ipairs(frames) do
  if frame.name == "SlackHacksAuctionPostProgress" then postWindow = frame end
end
assert(postWindow and postWindow.template == "SimplePanelTemplate"
  and postWindow.title.text == "Posting Auction Items"
  and postWindow.barFrame.template == "ObjectiveTrackerProgressBarTemplate"
  and not postWindow.cancel.shown
  and postWindow.post.template == "SharedButtonSmallTemplate" and postWindow.post.text == "Post Next"
  and postWindow.text.text == "0 / 2 items",
  "Quick Sell must show Post Next without a separate Cancel button")
assert(#commodityPosts == 0 and #itemPosts == 0 and timers[1] and timers[1].delay == 0.1
  and not postWindow.post.enabled,
  "Quick Sell must wait progressively while Blizzard's auction throttle is not ready")
throttleReady = true
--- Run the next queued asynchronous Quick Sell check.
---@return table timer Executed timer entry.
local function runNextTimer()
  local timer = table.remove(timers, 1)
  assert(timer, "Expected a scheduled Quick Sell check")
  now = now + timer.delay
  timer.callback()
end
runNextTimer()
assert(#commodityPosts == 0 and #saleQueries == 1 and not postWindow.post.enabled,
  "The first click must query live prices, not immediately post a vendor-based fallback")
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 999)
assert(not postWindow.post.enabled, "Unrelated result events must not enable a post")
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
hooks.RequestMoreCommoditySearchResults(100)
assert(postWindow.shown, "Native pagination for this same commodity must not cancel Quick Sell")
runNextTimer()
assert(salePages == 1 and not postWindow.post.enabled,
  "Partial results must request more pages without posting or skipping the item")
priceFull = true
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
assert(#commodityPosts == 0 and postWindow.post.enabled and postWindow.note.text:find("50000", 1, true),
  "Completed live pricing must display the chosen price and wait for another hardware click")
local beforePostMessages = #warnings
postWindow.post.scripts.OnClick()
assert(#commodityPosts == 1 and commodityPosts[1].quantity == 5
  and commodityPosts[1].price == 50000 and commodityPosts[1].duration == 2 and not postWindow.post.enabled,
  "Commodity auctions must use the live native per-item price, not the much lower vendor multiplier")
assert(#warnings == beforePostMessages, "A submitted post must not print success before confirmation")
postWindow.post.scripts.OnClick()
assert(#commodityPosts == 1 and #itemPosts == 0, "Post Next must be ignored while a post is being verified")
runNextTimer()
runNextTimer()
assert(postWindow.bar.value == 1 and postWindow.text.text == "1 / 2 items",
  "Quick Sell progress must advance after inventory confirms a post")
assert(warnings[#warnings] == "Quick Sell posted 5 x item:100 for 50000 each (250000 total).",
  "Each confirmed commodity post must report its quantity, item link, unit price, and total")
assert(not postWindow.post.enabled and #itemPosts == 0 and saleQueries[2] == 200,
  "The next item must receive its own live price before a posting click")
local sellKey = { itemID = 200, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }
postListener.scripts.OnEvent(postListener, "ITEM_SEARCH_RESULTS_UPDATED", sellKey)
assert(postWindow.post.enabled and nativeSelections == 1, "Equipment pricing must use Blizzard's native selector")
foreverAuction.QuickSell(quickSellItems, function() quickSellRefreshes = quickSellRefreshes + 1 end)
assert(#itemPosts == 1 and itemPosts[1].quantity == 3 and itemPosts[1].bid == nil
  and itemPosts[1].price == 229999 and confirmations == 1,
  "Equipment auctions must undercut the native selected buyout by one copper, without dividing by quantity")
runNextTimer()
runNextTimer()
assert(postWindow.bar.value == 2 and postWindow.text.text == "2 / 2 items"
  and not postWindow.shown and quickSellRefreshes == 1
  and warnings[#warnings]:find("posted 2 item stacks", 1, true),
  "Quick Sell must close and refresh after every post is verified")
assert(warnings[#warnings - 1] == "Quick Sell posted 3 x item:200 for 229999 each (689997 total).",
  "Item auctions must report the submitted per-item price and the correct multi-item total")

-- Cancelling stops the remaining queue but reports that an already-sent request may complete.
inventory = {
  [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false },
  [2] = { itemID = 200, hyperlink = "item:200", stackCount = 3, isBound = false },
}
local postCountBeforeCancel = #commodityPosts + #itemPosts
foreverAuction.QuickSell(quickSellItems, function() quickSellRefreshes = quickSellRefreshes + 1 end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
postWindow.post.scripts.OnClick()
postWindow.CloseButton.scripts.OnClick()
local postedBeforeLateTimer = #commodityPosts + #itemPosts
assert(not postWindow.shown and postedBeforeLateTimer == postCountBeforeCancel + 1
  and warnings[#warnings]:find("active auction request may still complete", 1, true),
  "Quick Sell must post only from the prepared-price click, and closing must stop the remaining queue")
while #timers > 0 do runNextTimer() end
assert(#commodityPosts + #itemPosts == postedBeforeLateTimer and #timers == 0,
  "A cancelled Quick Sell must ignore pending timer callbacks")

-- A post must not be reported as successful unless inventory confirms its removal.
inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
local originalPostCommodity = C_AuctionHouse.PostCommodity
C_AuctionHouse.PostCommodity = function(location, duration, quantity, price)
  commodityPosts[#commodityPosts + 1] = { location = location, duration = duration, quantity = quantity, price = price }
  return false
end
local failureStartedAt = now
local beforeFailureMessages = #warnings
foreverAuction.QuickSell({ quickSellItems[1] }, function() quickSellRefreshes = quickSellRefreshes + 1 end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
postWindow.post.scripts.OnClick()
local verificationChecks = 0
while #timers > 0 and verificationChecks < 20 do
  runNextTimer()
  verificationChecks = verificationChecks + 1
end
assert(not postWindow.shown and quickSellRefreshes == 3
  and warnings[#warnings]:find("did not remove the posted item", 1, true)
  and now - failureStartedAt >= 3 and now - failureStartedAt <= 3.1,
  "Quick Sell must stop and report failure after a bounded progressive inventory check")
for index = beforeFailureMessages + 1, #warnings do
  assert(not warnings[index]:match("^Quick Sell posted %d+ x "),
    "Failed post requests must not print a per-item success message")
end
C_AuctionHouse.PostCommodity = originalPostCommodity

-- Prices one copper above vendor or lower, and empty markets, must leave inventory untouched.
for _, price in ipairs({ 1001, 1000, 999, 0 }) do
  inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
  marketPrice = price ~= 0 and price or nil
  local before = #commodityPosts + #itemPosts
  foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
  postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  postWindow.post.scripts.OnClick()
  assert(#commodityPosts + #itemPosts == before and inventory[1] and not postWindow.shown
    and warnings[#warnings]:find("skipped 1", 1, true),
    "Prices at or below vendor plus one copper, and empty markets, must be skipped without consuming the item")
  local message = warnings[#warnings - 1]
  if price ~= 0 then
    assert(message == "|cffff0000Quick Sell skipped 5 x |ritem:100|cffff0000: posting price "
      .. price .. " each does not exceed vendor value 1000 each by more than 1 copper.|r",
      "Vendor-value skips must show quantity, item, and both prices with red text around the item link")
  else
    assert(message == "Quick Sell skipped 5 x item:100: no matching buyout listing.",
      "An empty market must not be incorrectly described as a vendor-price skip")
  end
  while #timers > 0 do runNextTimer() end
end

-- A final price two copper above vendor value is eligible.
inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
marketPrice = 1002
local beforeAboveVendor = #commodityPosts
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
postWindow.post.scripts.OnClick()
while #timers > 0 do runNextTimer() end
assert(#commodityPosts == beforeAboveVendor + 1 and commodityPosts[#commodityPosts].price == 1002,
  "A final price two copper above vendor value must remain eligible")

-- Skipping a low-value stack must still allow the next eligible item to be posted.
inventory = {
  [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false },
  [2] = { itemID = 200, hyperlink = "item:200", stackCount = 3, isBound = false },
}
marketPrice = 1000
foreverAuction.QuickSell(quickSellItems, function() end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
postListener.scripts.OnEvent(postListener, "ITEM_SEARCH_RESULTS_UPDATED", sellKey)
local beforeNext = #itemPosts
postWindow.post.scripts.OnClick()
while #timers > 0 do runNextTimer() end
assert(#itemPosts == beforeNext + 1 and inventory[1] and not inventory[2]
  and warnings[#warnings]:find("skipped 1", 1, true),
  "Skipped items must remain in bags while later items use their own live above-vendor price")

-- Bid-only listings or no native matching variant must never trigger a fallback.
for _, selected in ipairs({ { buyoutAmount = 102 }, { buyoutAmount = 101 }, { buyoutAmount = 100 },
  { buyoutAmount = 99 }, { bidAmount = 100000 }, false }) do
  inventory = { [2] = { itemID = 200, hyperlink = "item:200", stackCount = 3, isBound = false } }
  bestEntry = selected or nil
  local before = #itemPosts
  foreverAuction.QuickSell({ quickSellItems[2] }, function() end)
  postListener.scripts.OnEvent(postListener, "ITEM_SEARCH_RESULTS_UPDATED", sellKey)
  assert(#itemPosts == before and inventory[2] and not postWindow.shown,
    "Items without a native matching buyout above vendor value must not be posted at a fallback price")
  if selected and selected.buyoutAmount and selected.buyoutAmount >= 101 then
    assert(warnings[#warnings - 1]
      == "|cffff0000Quick Sell skipped 3 x |ritem:200|cffff0000: posting price "
        .. (selected.buyoutAmount - 1)
        .. " each does not exceed vendor value 100 each by more than 1 copper.|r",
      "Equipment must compare the final undercut price, not the market buyout, against vendor value")
  end
  while #timers > 0 do runNextTimer() end
end

-- An equipment undercut two copper above vendor remains eligible; non-gear matches without undercutting.
for _, isEquipment in ipairs({ true, false }) do
  equipment = isEquipment
  inventory = { [2] = { itemID = 200, hyperlink = "item:200", stackCount = 3, isBound = false } }
  bestEntry = { buyoutAmount = equipment and 103 or 102, quantity = 4 }
  local before = #itemPosts
  foreverAuction.QuickSell({ quickSellItems[2] }, function() end)
  local key = equipment and sellKey
    or { itemID = 200, itemLevel = 25, itemSuffix = 7, battlePetSpeciesID = 0 }
  postListener.scripts.OnEvent(postListener, "ITEM_SEARCH_RESULTS_UPDATED", key)
  postWindow.post.scripts.OnClick()
  while #timers > 0 do runNextTimer() end
  assert(#itemPosts == before + 1 and itemPosts[#itemPosts].price == 102,
    "Only equipment must be undercut, and a final price two copper above vendor must be posted")
end
equipment = true

-- Do not round a one-copper undercut to a different amount when the client rejects copper values.
copperSupported = false
inventory = { [2] = { itemID = 200, hyperlink = "item:200", stackCount = 3, isBound = false } }
bestEntry = { buyoutAmount = 200 }
local beforeUnsupported = #itemPosts
foreverAuction.QuickSell({ quickSellItems[2] }, function() end)
postListener.scripts.OnEvent(postListener, "ITEM_SEARCH_RESULTS_UPDATED", sellKey)
assert(#itemPosts == beforeUnsupported and inventory[2] and not postWindow.shown
  and warnings[#warnings - 1]:find("cannot post the exact one-copper equipment undercut", 1, true),
  "Unsupported copper prices must be reported and skipped, not rounded or submitted")
while #timers > 0 do runNextTimer() end
copperSupported = true

-- Check the margin against the lowest commodity listing, not a more expensive first result.
for _, lowest in ipairs({ 1001, 1002 }) do
  inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
  marketPrice, lowerCommodityPrice = 50000, lowest
  local beforeLowest = #commodityPosts
  foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
  postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  postWindow.post.scripts.OnClick()
  while #timers > 0 do runNextTimer() end
  if lowest == 1001 then
    assert(#commodityPosts == beforeLowest and inventory[1],
      "A near-vendor minimum must be skipped rather than posting at a more expensive listing")
  else
    assert(#commodityPosts == beforeLowest + 1 and commodityPosts[#commodityPosts].price == lowest,
      "Commodity posting must match an eligible minimum without an equipment undercut")
  end
end

-- A malformed later price must not be hidden by a valid earlier listing or rounded into a valid price.
inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
lowerCommodityPrice = 1001.5
local beforeInvalid = #commodityPosts
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
assert(#commodityPosts == beforeInvalid and inventory[1] and not postWindow.shown
  and warnings[#warnings]:find("invalid listing price", 1, true),
  "Malformed live listing prices must stop explicitly without posting or rounding")
while #timers > 0 do runNextTimer() end
lowerCommodityPrice = nil
bestEntry, marketPrice = { buyoutAmount = 230000, quantity = 4 }, 50000

-- Missing vendor metadata and a changed vendor threshold must both fail closed.
inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
vendorValue = nil
local beforeUnsafe = #commodityPosts
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
assert(#commodityPosts == beforeUnsafe and not postWindow.shown
  and warnings[#warnings]:find("vendor value is unavailable", 1, true))
while #timers > 0 do runNextTimer() end
for _, margin in ipairs({ 0, 1 }) do
  vendorValue = 1000
  foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
  postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  vendorValue = marketPrice - margin
  postWindow.post.scripts.OnClick()
  assert(#commodityPosts == beforeUnsafe and inventory[1] and not postWindow.shown,
    "A final price at or below vendor plus one copper at the posting click must not be posted")
  assert(warnings[#warnings - 1]:match("^|cffff0000Quick Sell skipped")
    and warnings[#warnings - 1]:find("vendor value " .. vendorValue .. " each", 1, true),
    "A near-vendor skip detected at the posting click must also explain the reason in red")
  while #timers > 0 do runNextTimer() end
end
vendorValue = 1000

-- An already-completed final page may not emit a further result event.
priceFull = false
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
priceFull = true
runNextTimer()
assert(postWindow.post.enabled and #commodityPosts == beforeUnsafe,
  "A completed final page must prepare the live price without posting from a timer")
postWindow.CloseButton.scripts.OnClick()
while #timers > 0 do runNextTimer() end

-- Stale cached results without a fresh response must time out, never become a fallback sale.
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
while #timers > 0 do runNextTimer() end
assert(#commodityPosts == beforeUnsafe and not postWindow.shown
  and warnings[#warnings]:find("live auction pricing could not be completed", 1, true))

-- Competing searches must invalidate even a ready quote.
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
hooks.SendSearchQuery()
postWindow.post.scripts.OnClick()
assert(#commodityPosts == beforeUnsafe and not postWindow.shown
  and warnings[#warnings]:find("another auction search", 1, true))
while #timers > 0 do runNextTimer() end

local shouldAutoPopulate = C_AuctionHouse.ShouldAutoPopulatePrice
C_AuctionHouse.ShouldAutoPopulatePrice = function() return false end
local postCountBeforeNoDefault = #commodityPosts + #itemPosts
foreverAuction.QuickSell({ quickSellItems[1] }, function() end)
assert(#commodityPosts + #itemPosts == postCountBeforeNoDefault
  and warnings[#warnings]:find("automatic default pricing", 1, true),
  "Quick Sell must not invent a price when native auto-pricing is disabled")
C_AuctionHouse.ShouldAutoPopulatePrice = shouldAutoPopulate

do
  local confirmed = 0
  local originalStatus = C_AuctionHouse.GetItemCommodityStatus
  C_AuctionHouse.GetItemCommodityStatus = function(location)
    return inventory[location.slot].itemID == 100 and 2 or 1
  end
  SlackHacks.ListviewBag = {
    --- Stage an exact partial stack before pricing.
    ---@param item table Requested stack.
    ---@param valid function Current job check.
    ---@param done function Staging completion.
    StageFlaggedStack = function(_, item, valid, done)
      assert(valid() and item.quantity == 3 and item.count == 5)
      inventory[1].stackCount = 2
      inventory[2] = { itemID = 100, hyperlink = item.link, stackCount = 3, isBound = false }
      done(0, 2)
    end,
  }
  inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
  local item = { itemID = 100, link = "item:100", bagID = 0, slot = 1, count = 5, quantity = 3,
    canPost = function() return true end, onPosted = function(quantity) confirmed = confirmed + quantity end }
  foreverAuction.QuickSell({ item }, function() end)
  postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  postWindow.post.scripts.OnClick()
  assert(confirmed == 0 and commodityPosts[#commodityPosts].quantity == 3 and inventory[1].stackCount == 2,
    "Quick Sell must post only the staged partial stack without consuming its quantity before confirmation")
  postWindow.CloseButton.scripts.OnClick()
  assert(foreverAuction.IsQuickSellBusy(), "An outstanding cancelled post must keep Quick Sell busy")
  foreverAuction.QuickSell({ item }, function() end)
  assert(not postWindow.shown and warnings[#warnings]:find("waiting for an earlier Auction Once", 1, true),
    "A cancelled in-flight post must settle before another Quick Sell can start")
  while #timers > 0 do runNextTimer() end
  assert(confirmed == 3, "A confirmed in-flight post must settle its quantity even after cancellation")
  assert(not foreverAuction.IsQuickSellBusy(), "Confirmed cancelled posts must release the Quick Sell lock")
  inventory = { [1] = { itemID = 100, hyperlink = "item:100", stackCount = 5, isBound = false } }
  item.bagID, item.slot, item.count = 0, 1, 5
  local uncertain = 0
  item.onUnconfirmed = function() uncertain = uncertain + 1 end
  local post = C_AuctionHouse.PostCommodity
  C_AuctionHouse.PostCommodity = function() return false end
  foreverAuction.QuickSell({ item }, function() end)
  postListener.scripts.OnEvent(postListener, "COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  postWindow.post.scripts.OnClick()
  while #timers > 0 do runNextTimer() end
  assert(confirmed == 3 and uncertain == 1, "An unconfirmed post must not consume its one-time quantity")
  C_AuctionHouse.PostCommodity = post
  C_AuctionHouse.GetItemCommodityStatus = originalStatus
  SlackHacks.ListviewBag = nil
end

print("Listview Bag auction tests passed")
