-- Run with Lua 5.1 from the addon root: lua tests/listview_bag_reagents.lua

local retail = true
local forever = false
local profile = {
  showReagentBagContents = false, protectedItems = {}, trashItems = {},
  interactions = { all = false, vendor = false, bank = false, auction = false, mail = false },
  clicks = { all = true, backpack = true, reagent = true, specialty = true },
  bagBindings = { backpack = true, allBags = true },
}
local frames = {}
local refreshes = 0
SlackHacks = setmetatable({ db = { profile = { listviewBag = profile } } }, { __index = _G })
-- Keep the existing fixture's profile and character data aliased for workflow tests.
profile.mailByProfile = { Default = profile }
SlackHacks.db.char = { listviewBag = profile }
SlackHacks.db.sv = { char = { Test = SlackHacks.db.char } }
--- Return the fixture's active profile.
---@return string profileName Profile name.
function SlackHacks.db:GetCurrentProfile() return "Default" end
--- Ignore profile callback registration in this fixture.
function SlackHacks.db.RegisterCallback() end
SlackHacks.Self = SlackHacks
local notices = {}
--- Record user-facing warnings.
---@param message string Warning message.
function SlackHacks.prn(message) notices[#notices + 1] = message end
Enum = { ItemClass = {}, ItemQuality = { Common = 1 }, BagIndex = { Backpack = 0 } }
UIParent = {}
--- Run unrelated interaction deferrals immediately in the existing UI fixture.
C_Timer = { After = function(_, callback) callback() end }
C_AddOns = { LoadAddOn = function() end }

--- Supply the addon module required to load the bag implementation.
---@return table module
function SlackHacks:NewModule() return { IsEnabled = function() return true end } end
assert(loadfile("InventoryLog.lua"))()

--- Select the mocked client type.
---@return boolean retailClient
function SlackHacks.isRetail() return retail end

--- Select the mocked Forever client.
---@return boolean foreverClient
function SlackHacks.isForever() return forever end

--- Select clients with the modern bag container.
---@return boolean modernClient
function SlackHacks.isRetailOrForever() return retail or forever end

--- Build a UI mock that records visibility, checked state, anchors, labels, and scripts.
---@param frameType string Widget type.
---@param name string|nil Widget name.
---@param parent table|nil Parent container.
---@param template string|nil Frame template.
---@return table frame Mocked widget.
function CreateFrame(frameType, name, parent, template)
  local widget = { name = name, parent = parent, template = template, frameType = frameType,
    scripts = {}, shown = true, frameLevel = 0 }
  widget.Text = {}
  widget.text = widget.Text
  --- Record UI mutations and accept irrelevant template setup.
  ---@param self table Widget or label.
  ---@param ... any Method arguments.
  local function record(self, ...)
    self.value = select(1, ...)
  end
  setmetatable(widget.Text, { __index = function() return record end })
  --- Keep the label separate from subsequent font and anchor setup.
  ---@param text string Label text.
  function widget.Text:SetText(text) self.label = text end
  --- Supply the frame methods used during footer construction.
  ---@param self table Widget.
  ---@param ... any Method arguments.
  local function noop(self, ...) end
  setmetatable(widget, { __index = function(_, key) if key ~= "legacy" then return noop end end })
  --- Store an event handler.
  ---@param event string Script name.
  ---@param handler function Callback.
  function widget:SetScript(event, handler) self.scripts[event] = handler end
  --- Record button text.
  ---@param text string Button label.
  function widget:SetText(text) self.label = text end
  --- Record a modern dropdown's fixed label.
  ---@param text string Dropdown label.
  function widget:OverrideText(text) self.label = text end
  --- Store the native dropdown's menu generator.
  ---@param generator function Menu generator.
  function widget:SetupMenu(generator) self.menuGenerator = generator end
  --- Record visibility.
  ---@param shown boolean Whether the widget should be visible.
  function widget:SetShown(shown) self.shown = shown end
  --- Return whether the widget is visible.
  ---@return boolean shown Whether the widget is visible.
  function widget:IsShown() return self.shown end
  --- Record whether a control can be clicked.
  ---@param enabled boolean Whether the control is enabled.
  function widget:SetEnabled(enabled) self.enabled = enabled end
  --- Record widget dimensions.
  ---@param width number Width.
  ---@param height number Height.
  function widget:SetSize(width, height) self.width, self.height = width, height end
  --- Record a button's normal icon.
  ---@param texture string Icon texture path.
  function widget:SetNormalTexture(texture) self.normalTexture = texture end
  --- Return a mock disabled texture for icon buttons.
  ---@return table texture Disabled texture.
  function widget:GetDisabledTexture()
    local texture = rawget(self, "disabledTexture")
    if not texture then texture = CreateFrame("Texture"); self.disabledTexture = texture end
    return texture
  end
  --- Record the widget's drawing level.
  ---@param level number Drawing level.
  function widget:SetFrameLevel(level) self.frameLevel = level end
  --- Return the widget's drawing level.
  ---@return number level
  function widget:GetFrameLevel() return self.frameLevel end
  --- Record checked state.
  ---@param checked boolean Whether the checkbox is checked.
  function widget:SetChecked(checked) self.checked = checked end
  --- Return checked state.
  ---@return boolean checked
  function widget:GetChecked() return self.checked end
  --- Return the widget name.
  ---@return string|nil name
  function widget:GetName() return self.name end
  --- Record the widget anchor.
  ---@param ... any Anchor arguments.
  function widget:SetPoint(...) self.anchor = { ... } end
  --- Create a mocked texture.
  ---@return table texture
  function widget:CreateTexture() return CreateFrame("Texture") end
  --- Create a mocked font string.
  ---@return table fontString
  function widget:CreateFontString() return CreateFrame("FontString") end
  --- Supply the inherited font used by the footer.
  ---@return string path Font path.
  ---@return number size Font size.
  ---@return string flags Font flags.
  function widget:GetFont() return "mock-font", 10, "" end
  if name then frames[name] = widget end
  if template == "UIDropDownMenuTemplate" and name then
    _G[name .. "Button"] = CreateFrame("Button", nil, widget)
  end
  return widget
end

--- Set the width of a legacy dropdown.
---@param dropdown table Dropdown frame.
---@param width number Dropdown width.
function UIDropDownMenu_SetWidth(dropdown, width) dropdown.width = width end
--- Set the label of a legacy dropdown.
---@param dropdown table Dropdown frame.
---@param text string Dropdown label.
function UIDropDownMenu_SetText(dropdown, text) dropdown.label = text end

--- Accept money-frame configuration.
---@param ... any Money-frame arguments.
function MoneyFrame_SetMaxDisplayWidth(...) end

assert(loadfile("ListviewBagGear.lua"))()
assert(loadfile("ListviewBag.lua"))()

--- Read or replace a closure's named upvalue.
---@param fn function Closure to inspect.
---@param name string Upvalue name.
---@param replacement any|nil Optional replacement.
---@return any value Original upvalue value.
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

local buildFrame = upvalue(SlackHacks.ListviewBag.OnEnable, "buildFrame")
--- Isolate this legacy UI fixture from interaction timer and footer setup.
upvalue(SlackHacks.ListviewBag.OnEnable, "bagOpening").deferRendering = function() end
local createFooter = upvalue(buildFrame, "createFooter")
local openFiltersMenu = upvalue(createFooter, "openFiltersMenu")
local renderRows = upvalue(openFiltersMenu, "renderRows", function() refreshes = refreshes + 1 end)
local buildDisplayRows = upvalue(renderRows, "buildDisplayRows")
local collectGroups = upvalue(buildDisplayRows, "collectGroups")
local bagIDs = upvalue(collectGroups, "bagIDs")
local content = CreateFrame("Frame")
content.openBagsButton = {}
content:SetFrameLevel(600)
upvalue(createFooter, "content", content)
MenuUtil = { CreateContextMenu = function() end }

assert(#bagIDs() == 6 and bagIDs()[6] == 5, "Retail must include reagent bag without a ReagentBag enum")
createFooter()
local filtersButton = frames.SlackHacksListviewBagFiltersButton
assert(filtersButton.shown and filtersButton.label == "Filters (None)")
assert(filtersButton.frameType == "DropdownButton" and filtersButton.template == "WowStyle1DropdownTemplate")
assert(filtersButton.parent == content and filtersButton.frameLevel > content.frameLevel)
assert(filtersButton.anchor[2] == content.openBagsButton and filtersButton.anchor[3] == "LEFT")

local menuEntries
MenuResponse = { Refresh = "refresh" }
--- Generate a modern dropdown menu as Blizzard does when it opens.
---@param dropdown table Filters dropdown.
local function openModernFilters(dropdown)
  menuEntries = {}
  local section = ""
  local root = {
    CreateButton = function(_, text, select)
      local entry = { text = text, select = select, kind = "button" }
      function entry:SetResponse(response) self.response = response end
      function entry:CreateCheckbox(label, checked, select)
        menuEntries[#menuEntries + 1] = { text = label, section = text, checked = checked, select = select }
      end
      menuEntries[#menuEntries + 1] = entry
      return entry
    end,
    CreateDivider = function() end,
    CreateTitle = function(_, title) section = title end,
    CreateCheckbox = function(_, text, checked, select)
      menuEntries[#menuEntries + 1] = { text = text, section = section, checked = checked, select = select }
    end,
    CreateRadio = function(_, text, checked, select)
      local radio = { text = text, checked = checked, select = select }
      --- Record whether a mock menu radio can be selected.
      ---@param enabled boolean Whether the menu choice is enabled.
      function radio:SetEnabled(enabled) self.enabled = enabled end
      menuEntries[#menuEntries + 1] = radio
      return radio
    end,
  }
  dropdown.menuGenerator(dropdown, root)
end
--- Find a menu entry by label and optional section.
---@param text string Entry label.
---@param section string|nil Section label.
---@return table|nil entry Matching entry.
local function entry(text, section)
  for _, value in ipairs(menuEntries) do
    if value.text == text and (not section or value.section == section) then return value end
  end
end
openModernFilters(filtersButton)
assert(menuEntries[1].text == "Show All" and menuEntries[1].response == MenuResponse.Refresh)
assert(menuEntries[2].text == "Uncheck All" and menuEntries[2].response == MenuResponse.Refresh,
  "Bag Uncheck All must appear directly below Show All and refresh the native menu")
assert(not entry("Reagent Bag") and entry("Unflagged", "Flags").checked())
assert(entry("Junk", "Flags").checked() and entry("Junk", "Categories").checked())
assert(entry("Unbound", "Binding").checked() and entry("Soulbound", "Binding").checked()
  and entry("Warbound", "Binding").checked(), "Retail must expose all binding filters")
local bindingIndex, categoriesIndex
for index, value in ipairs(menuEntries) do
  if value.text == "Unbound" and value.section == "Binding" then bindingIndex = index end
  if value.text == "Equipment" and value.section == "Categories" then categoriesIndex = index end
end
assert(bindingIndex and categoriesIndex and bindingIndex < categoriesIndex,
  "Binding filters must follow Flags and precede Categories")
profile.categoryFilters.special = false
assert(not entry("Essentials", "Categories").checked(), "Renaming must retain the saved Special filter")
profile.categoryFilters.special = true
local expectedCategories = "Equipment,Consumables,Profession Goods,Junk,Quest Items,Reagents,Essentials,Other"
local categoryLabels = {}
for _, value in ipairs(menuEntries) do
  if value.section == "Categories" then categoryLabels[#categoryLabels + 1] = value.text end
end
assert(table.concat(categoryLabels, ",") == expectedCategories, "Modern menu must use the requested category order")
entry("Auction", "Flags").select()
entry("Equipment", "Categories").select()
assert(profile.flagFilters.auction == false and profile.categoryFilters.equipment == false and filtersButton.label == "Filters (2)")
entry("Show All").select()
assert(entry("Auction", "Flags").checked() and entry("Equipment", "Categories").checked()
  and profile.showReagentBagContents == false and refreshes == 3 and filtersButton.label == "Filters (None)")
for _, value in ipairs(menuEntries) do
  if value.checked then value.select() end
end
assert(filtersButton.label == "Filters (17)", "Count every visible unchecked filter")
entry("Show All").select()
assert(filtersButton.label == "Filters (None)", "Show All must clear the filter count")
local beforeUncheckAll = refreshes
entry("Uncheck All").select()
for _, value in ipairs(menuEntries) do
  if value.checked then assert(not value.checked(), "Bag Uncheck All must deselect every visible checkbox") end
end
assert(filtersButton.label == "Filters (17)" and refreshes == beforeUncheckAll + 1
  and profile.showReagentBagContents == false and not next(profile.protectedItems) and not next(profile.trashItems),
  "Bulk deselection must refresh the bag without changing item flags or unrelated settings")
entry("Show All").select()
assert(filtersButton.label == "Filters (None)" and entry("Unflagged", "Flags").checked(),
  "Show All must restore bag filters after bulk deselection")
local updateFiltersLabel = upvalue(createFooter, "updateFiltersLabel")
local originalProfile = SlackHacks.db.profile.listviewBag
SlackHacks.db.profile.listviewBag = { flagFilters = { mail = false }, categoryFilters = {}, showReagentBagContents = false }
updateFiltersLabel()
assert(filtersButton.label == "Filters (1)", "The label must reflect a changed profile")
SlackHacks.db.profile.listviewBag = originalProfile
updateFiltersLabel()
assert(filtersButton.label == "Filters (None)")

local viewsButton = frames.SlackHacksListviewBagViewsButton
local gearButton = frames.SlackHacksListviewBagGearFiltersButton
assert(viewsButton.anchor[2] == filtersButton and gearButton.anchor[2] == viewsButton)
assert(viewsButton.label == "General View" and not gearButton.shown)
openModernFilters(viewsButton)
assert(entry("General View").checked() and entry("Selling View") and entry("Gear View"))
local activeColumns = upvalue(upvalue(renderRows, "layoutHeaders"), "computeLayout")
activeColumns = upvalue(activeColumns, "activeColumns")
profile.columnOrder = { "quantity", "name", "ilvl", "armorType", "armorSlot", "bind" }
entry("Selling View").select()
assert(viewsButton.label == "Selling View")
assert(table.concat(activeColumns(), ",") == "quantity,name,vendor,auction,armorType,armorSlot,bind")
assert(table.concat(profile.columnOrder, ",") == "quantity,name,ilvl,armorType,armorSlot,bind",
  "view changes must preserve the user's default column order")
openModernFilters(viewsButton)
entry("Gear View").select()
assert(profile.view == "gear" and gearButton.shown and viewsButton.label == "Gear View")
assert(table.concat(activeColumns(), ",") == "quantity,name,upgrade,ilvl,armorType,armorSlot,bind")
C_Item = { GetItemSubClassInfo = function(class, subclass)
  if class == 4 and subclass == 1 then return "Cloth" end
end }
ITEM_MOD_AGILITY_SHORT = "Agility"
INVTYPE_HEAD = "Head"
openModernFilters(gearButton)
assert(menuEntries[1].text == "Show All" and menuEntries[2].text == "Uncheck All"
  and menuEntries[2].response == MenuResponse.Refresh
  and entry("Downgrade Only") and entry("Cloth", "Armor and Weapons")
  and entry("Head", "Equipment Slots") and entry("Agility", "Stats"))
local matchesGearFilters = upvalue(buildDisplayRows, "matchesGearFilters")
local gearItem = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_HEAD",
  itemStats = { ITEM_MOD_AGILITY_SHORT = 2 },
  comparisons = { SlackHacks.ListviewBagGear.CompareStats({ ITEM_MOD_AGILITY_SHORT = 2 },
    { ITEM_MOD_AGILITY_SHORT = 3 }, 1) } }
assert(matchesGearFilters(gearItem), "gear is initially shown")
entry("Cloth", "Armor and Weapons").select()
assert(not matchesGearFilters(gearItem), "unchecked armor types are hidden")
entry("Cloth", "Armor and Weapons").select()
entry("Agility", "Stats").select()
assert(not matchesGearFilters(gearItem), "unchecked stats are hidden")
entry("Cloth", "Armor and Weapons").select()
entry("Downgrade Only").select()
assert(profile.gearFilters.types["4:1"] == false and profile.gearFilters.stats.ITEM_MOD_AGILITY_SHORT == false
  and profile.gearFilters.downgradeOnly)
entry("Show All").select()
assert(not next(profile.gearFilters.types) and not next(profile.gearFilters.stats)
  and not profile.gearFilters.downgradeOnly)
entry("Downgrade Only").select()
local loss = gearItem.comparisons[1]
gearItem.comparisons[2] = SlackHacks.ListviewBagGear.CompareStats({ ITEM_MOD_AGILITY_SHORT = 2 },
  { ITEM_MOD_AGILITY_SHORT = 1 }, 2)
assert(not matchesGearFilters(gearItem), "A gain in any comparison must exclude an item from Downgrade Only")
gearItem.comparisons[2] = nil
assert(matchesGearFilters(gearItem) and loss.hasLoss, "Pure stat losses must remain visible")
entry("Uncheck All").select()
assert(not entry("Downgrade Only").checked() and not entry("Cloth", "Armor and Weapons").checked()
  and not entry("Head", "Equipment Slots").checked() and not entry("Agility", "Stats").checked()
  and not matchesGearFilters(gearItem), "Uncheck All must disable every gear filter")
entry("Cloth", "Armor and Weapons").select()
entry("Head", "Equipment Slots").select()
entry("Agility", "Stats").select()
assert(matchesGearFilters(gearItem), "Individual filters must be selectable after Uncheck All")
entry("Show All").select()
assert(entry("Cloth", "Armor and Weapons").checked() and entry("Head", "Equipment Slots").checked()
  and entry("Agility", "Stats").checked(), "Show All must restore the unchecked filters")
do
  local oldSubclass = C_Item.GetItemSubClassInfo
  --- Return representative client subclass labels, including obsolete and duplicate labels.
  ---@param class number Item class.
  ---@param subclass number Item subclass.
  ---@return string|nil label Mock label.
  C_Item.GetItemSubClassInfo = function(class, subclass)
    if class == 4 and subclass == 1 then return "Cloth" end
    if class == 4 and subclass == 0 or class == 2 and subclass == 14 then return "Miscellaneous" end
    if class == 2 and subclass == 9 then return "Warglaives" end
    if class == 2 and subclass == 11 then return "Bear Claws" end
    if class == 2 and subclass == 12 then return "CatClaws" end
    if class == 2 and subclass == 16 then return "Thrown" end
    if class == 2 and subclass == 17 then return "Spears" end
    if class == 4 and subclass == 7 then return "Librams" end
    if class == 4 and subclass == 8 then return "Idols" end
    if class == 4 and subclass == 9 then return "Totems" end
  end
  INVTYPE_CHEST, INVTYPE_ROBE = "Chest", "Chest"
  INVTYPE_RELIC = "Relic"
  openModernFilters(gearButton)
  local count = 0
  for _, value in ipairs(menuEntries) do
    if value.section == "Armor and Weapons" and value.text == "Miscellaneous" then count = count + 1 end
  end
  assert(count == 1 and entry("Warglaives", "Armor and Weapons")
    and not entry("Bear Claws", "Armor and Weapons") and not entry("CatClaws", "Armor and Weapons")
    and not entry("Thrown", "Armor and Weapons") and not entry("Librams", "Armor and Weapons"),
    "Retail must expose supported gear subclasses only")
  count = 0
  for _, value in ipairs(menuEntries) do
    if value.section == "Equipment Slots" and value.text == "Chest" then count = count + 1 end
  end
  assert(count == 1 and not entry("Relic", "Equipment Slots"), "Duplicate equipment-slot labels must be merged")
  profile.gearFilters.types["4:0"] = false
  assert(not entry("Miscellaneous", "Armor and Weapons").checked(),
    "A previously unchecked subclass must keep its combined filter unchecked")
  gearItem.classID, gearItem.subclassID = 2, 14
  assert(not matchesGearFilters(gearItem), "A combined type filter must control every matching subclass")
  entry("Miscellaneous", "Armor and Weapons").select()
  assert(not profile.gearFilters.types["4:0"] and matchesGearFilters(gearItem))
  profile.gearFilters.slots.INVTYPE_ROBE = false
  gearItem.equipLoc = "INVTYPE_CHEST"
  assert(not entry("Chest", "Equipment Slots").checked() and not matchesGearFilters(gearItem),
    "A previously unchecked duplicate slot must control the combined filter")
  entry("Chest", "Equipment Slots").select()
  assert(matchesGearFilters(gearItem))
  local legacyGear
  --- Capture the generated legacy filter menu.
  ---@param menu table Menu entries.
  EasyMenu = function(menu) legacyGear = menu end
  upvalue(createFooter, "openGearFiltersMenu")(gearButton)
  local miscellaneous
  for _, choice in ipairs(legacyGear[4].menuList) do
    if choice.text == "Miscellaneous" then
      assert(not miscellaneous, "The legacy menu must not duplicate grouped types")
      miscellaneous = choice
    end
  end
  miscellaneous.func()
  assert(profile.gearFilters.types["4:0"] == false and profile.gearFilters.types["2:14"] == false,
    "The legacy menu must toggle all grouped type keys")
  miscellaneous.func()
  gearItem.classID, gearItem.subclassID, gearItem.equipLoc = 4, 1, "INVTYPE_HEAD"

  local equipmentSlots = upvalue(matchesGearFilters, "EQUIPMENT_SLOTS")
  --- Leave only one stat category enabled.
  ---@param label string Stat category to enable.
  local function onlyStat(label)
    local choices = SlackHacks.ListviewBagGear.FilterChoices(equipmentSlots)[3].entries
    profile.gearFilters.stats = {}
    for _, choice in ipairs(choices) do
      for _, key in ipairs(choice.keys) do profile.gearFilters.stats[key] = false end
      if choice.name == label then
        for _, key in ipairs(choice.keys) do profile.gearFilters.stats[key] = nil end
      end
    end
  end
  assert(entry("Mastery", "Stats") and entry("Versatility", "Stats") and entry("Indestructible", "Stats")
    and not entry("Spirit", "Stats") and not entry("Spell Damage", "Stats"),
    "Retail must offer only its combat stats")
  onlyStat("Critical Strike")
  gearItem.itemStats = { ITEM_MOD_CRIT_RATING_SHORT = 2, ITEM_MOD_CRAFTING_SPEED_SHORT = 10 }
  assert(matchesGearFilters(gearItem))
  gearItem.itemStats = { ITEM_MOD_CRAFTING_SPEED_SHORT = 10 }
  assert(not matchesGearFilters(gearItem), "Profession stats must not bypass combat stat filters")
  onlyStat("Indestructible")
  gearItem.entries = { { bagID = 0, slot = 1 } }
  ITEM_MOD_CR_STURDINESS_SHORT = "Indestructible"
  --- Return an item tooltip containing the Indestructible property.
  ---@return table lines Tooltip lines.
  local function indestructibleLines() return { "Indestructible" } end
  local oldScan = upvalue(matchesGearFilters, "scanBagItemLines", indestructibleLines)
  assert(matchesGearFilters(gearItem), "Indestructible must match even when it is only in the tooltip")
  upvalue(matchesGearFilters, "scanBagItemLines", oldScan)
  ITEM_MOD_CR_STURDINESS_SHORT = nil
  gearItem.entries = nil

  retail, forever = false, true
  openModernFilters(gearButton)
  assert(entry("Thrown", "Armor and Weapons") and entry("Librams", "Armor and Weapons")
    and entry("Idols", "Armor and Weapons") and entry("Totems", "Armor and Weapons")
    and entry("Relic", "Equipment Slots") and not entry("Warglaives", "Armor and Weapons")
    and not entry("Spears", "Armor and Weapons"), "Forever must show its actual weapon and relic types")
  assert(entry("Spirit", "Stats") and entry("Spell Damage", "Stats") and entry("Healing", "Stats")
    and entry("Magic Resistances", "Stats") and not entry("Mastery", "Stats")
    and not entry("Indestructible", "Stats"), "Forever must offer its own combat stats")
  onlyStat("Attack Power")
  gearItem.itemStats = { ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 12 }
  assert(matchesGearFilters(gearItem), "Ranged Attack Power must also match Attack Power")
  onlyStat("Spell Damage")
  gearItem.itemStats = { ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = 1 }
  assert(matchesGearFilters(gearItem), "School-specific damage must match Spell Damage")
  gearItem.itemStats = { ITEM_MOD_SPELL_HEALING_DONE_SHORT = 23, ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 8 }
  assert(matchesGearFilters(gearItem), "Combined damage and healing must match Spell Damage")
  onlyStat("Healing")
  assert(matchesGearFilters(gearItem), "Combined damage and healing must also match Healing")
  gearItem.itemStats = { ITEM_MOD_SPELL_POWER_SHORT = 8 }
  assert(matchesGearFilters(gearItem), "Spell Power also directly improves healing")
  gearItem.itemStats = { ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 8 }
  assert(not matchesGearFilters(gearItem), "Damage-only stats must not match Healing")
  onlyStat("Magic Resistances")
  gearItem.itemStats = { RESISTANCE4_NAME = 10 }
  assert(matchesGearFilters(gearItem), "School resistance keys must match the combined resistance filter")
  gearItem.itemStats = { RESISTANCE0_NAME = 10, RESISTANCE1_NAME = 10 }
  assert(not matchesGearFilters(gearItem), "Armor and Holy resistance are not the requested magic resistances")
  profile.gearFilters.stats = { ITEM_MOD_FIRE_DAMAGE_DONE_SHORT = false }
  openModernFilters(gearButton)
  assert(not entry("Spell Damage", "Stats").checked(), "Older unchecked school stats must survive grouping")
  entry("Show All").select()
  retail, forever = true, false
  C_Item.GetItemSubClassInfo = oldSubclass
  INVTYPE_CHEST, INVTYPE_ROBE, INVTYPE_RELIC = nil, nil, nil
  gearItem.itemStats = { ITEM_MOD_AGILITY_SHORT = 2 }
  openModernFilters(gearButton)
end
do
  local legacyGear
  EasyMenu = function(menu) legacyGear = menu end
  local openGearFiltersMenu = upvalue(createFooter, "openGearFiltersMenu")
  openGearFiltersMenu(gearButton)
  assert(legacyGear[1].text == "Show All" and legacyGear[2].text == "Uncheck All"
    and legacyGear[2].keepShownOnClick)
  legacyGear[2].func()
  assert(not legacyGear[3].checked() and not legacyGear[4].menuList[1].checked()
    and not legacyGear[5].menuList[1].checked() and not legacyGear[6].menuList[1].checked(),
    "The legacy menu must uncheck the same gear filters")
  legacyGear[1].func()
  assert(legacyGear[4].menuList[1].checked() and legacyGear[5].menuList[1].checked()
    and legacyGear[6].menuList[1].checked())
end
openModernFilters(viewsButton)
entry("General View").select()
assert(not gearButton.shown and viewsButton.label == "General View")
profile.view = nil
ITEM_MOD_AGILITY_SHORT = nil
INVTYPE_HEAD = nil

-- Auction interactions select Selling temporarily and only query after an explicit refresh.
local auctionRefresh = frames.SlackHacksListviewBagAuctionRefresh
local quickSell = frames.SlackHacksListviewBagQuickSell
assert(auctionRefresh.width == 14 and auctionRefresh.height == 14,
  "The auction refresh button must use the reduced icon size")
assert(quickSell.normalTexture == "Interface\\Minimap\\Tracking\\Auctioneer"
  and quickSell.template == nil and not quickSell.enabled,
  "Quick Sell must use the Auction flag icon and start disabled")
assert(quickSell.scripts.OnEnter and quickSell.scripts.OnClick,
  "Quick Sell must provide an action and explanatory tooltip")
local selectView = upvalue(upvalue(createFooter, "openViewsMenu"), "selectView")
local startAuction = upvalue(createFooter, "updateAuctionView")
local bagWindow = CreateFrame("Frame")
local previousFrame = upvalue(startAuction, "frame", bagWindow)
local previousGroups = upvalue(startAuction, "collectGroups", function()
  return { { hyperlink = "item:42", entries = { { bagID = 0, slot = 1 } } } }
end)
local scans, scannedItems, auctionator, cancellations, quickSells = 0, nil, false, 0, 0
SlackHacks.ListviewBagAuction = {
  Cancel = function() cancellations = cancellations + 1 end,
  QuickSell = function(items) quickSells = quickSells + 1; scannedItems = items end,
  HasAuctionator = function() return auctionator end,
  Start = function(items) scans = scans + 1; scannedItems = items end,
}
C_AuctionHouse = {
  IsSellItemValid = function(location, displayError)
    assert(displayError == false)
    return location.slot ~= 2
  end,
}
ItemLocation = {
  CreateFromBagAndSlot = function(_, bag, slot)
    return { bag = bag, slot = slot, IsValid = function() return slot ~= 3 end }
  end,
}
local originalNativeBagOpen = SlackHacks.ListviewBag.OnNativeBagOpen
SlackHacks.ListviewBag.OnNativeBagOpen = function() end
profile.enabled = true
selectView("gear")
assert(not auctionRefresh.shown and not quickSell.shown and not quickSell.enabled)
SlackHacks.ListviewBag:OnBagInteractionOpen("AUCTION_HOUSE_SHOW")
assert(profile.view == "gear" and viewsButton.label == "Selling View" and scans == 0
  and auctionRefresh.shown and auctionRefresh.enabled and quickSell.shown and quickSell.enabled,
  "Opening the auction house must lock Selling View without starting a scan")
openModernFilters(viewsButton)
assert(entry("General View").enabled == false and entry("Gear View").enabled == false
  and entry("Selling View").enabled == true, "Other views must be disabled while the auction house is open")
entry("Gear View").select()
entry("Selling View").select()
assert(viewsButton.label == "Selling View" and profile.view == "gear",
  "The view-selection guard must keep Selling View active without saving it over the prior view")
auctionRefresh.scripts.OnClick()
assert(scans == 1 and #scannedItems == 1, "The refresh button must explicitly start the scan")
assert(quickSell.anchor[2] == auctionRefresh and quickSell.width == 16,
  "Quick Sell must be positioned beside the refresh control")
auctionator = true
local previousCancellations = cancellations
SlackHacks.ListviewBag:OnMailAddonLoaded("ADDON_LOADED", "Auctionator")
assert(not auctionRefresh.shown and quickSell.shown and quickSell.enabled and quickSell.anchor[2] == viewsButton
  and cancellations == previousCancellations + 1,
  "Loading Auctionator must stop scanning while keeping Quick Sell available")
SlackHacks.ListviewBag:OnBagInteractionClosed("AUCTION_HOUSE_CLOSED")
assert(profile.view == "gear" and viewsButton.label == "Gear View" and not auctionRefresh.shown
  and not auctionRefresh.enabled and not quickSell.shown and not quickSell.enabled,
  "Closing the auction house must restore the saved view and disable Quick Sell")
selectView("selling")
assert(not auctionRefresh.shown and quickSell.shown and not quickSell.enabled and scans == 1,
  "Auctionator must hide refresh while Quick Sell stays disabled outside the auction house")
auctionator = false
selectView("selling")
assert(auctionRefresh.shown and not auctionRefresh.enabled and quickSell.shown
  and not quickSell.enabled and scans == 1, "Both auction actions must be disabled outside the auction house")
local auctionApi = C_AuctionHouse
C_AuctionHouse = nil
selectView("selling")
SlackHacks.ListviewBag:OnBagInteractionOpen("AUCTION_HOUSE_SHOW")
assert(quickSell.enabled and notices[#notices]:find("eligibility is unavailable", 1, true),
  "Quick Sell state must follow the Auction House while unavailable filtering is reported")
SlackHacks.ListviewBag:OnBagInteractionClosed("AUCTION_HOUSE_CLOSED")
C_AuctionHouse = auctionApi
selectView("default")
SlackHacks.ListviewBag:OnBagInteractionOpen("AUCTION_HOUSE_SHOW")
selectView("gear")
SlackHacks.ListviewBag:OnBagInteractionOpen("AUCTION_HOUSE_SHOW")
assert(viewsButton.label == "Selling View", "The view lock must reject selection changes during the visit")
SlackHacks.ListviewBag:OnBagInteractionClosed("AUCTION_HOUSE_CLOSED")
assert(profile.view == "default" and viewsButton.label == "General View",
  "A manually selected view must remain saved after the auction house closes")

C_AuctionHouse = nil
SlackHacks.ListviewBag:OnBagInteractionOpen("AUCTION_HOUSE_SHOW")
SlackHacks.ListviewBag:OnBagInteractionClosed("AUCTION_HOUSE_CLOSED")
local scanGroups = upvalue(startAuction, "collectGroups", function()
  return { { itemID = 301, quality = 1, classID = 15, statusKey = "301", sellPrice = 5,
    entries = { { bagID = 0, slot = 1, count = 1 } } } }
end)
assert(#buildDisplayRows() == 1, "An unavailable eligibility API must not filter or crash")
upvalue(startAuction, "collectGroups", scanGroups)
C_AuctionHouse = auctionApi

-- Auction House eligibility filtering activates only during an Auction House visit.
selectView("selling")
local auctionGroups = {
  { itemID = 301, quality = 1, classID = 15, statusKey = "301", sellPrice = 5, count = 6,
    entries = { { bagID = 0, slot = 1, count = 2 }, { bagID = 0, slot = 2, count = 4 } } },
  { itemID = 302, quality = 1, classID = 15, statusKey = "302", sellPrice = 5, isBound = true,
    entries = { { bagID = 0, slot = 1, count = 1 } } },
  { itemID = 303, quality = 1, classID = 15, statusKey = "303", sellPrice = 5, accountBound = true,
    entries = { { bagID = 0, slot = 1, count = 1 } } },
  { itemID = 304, quality = 1, classID = 15, statusKey = "304", sellPrice = 0,
    entries = { { bagID = 0, slot = 1, count = 1 } } },
  { itemID = 305, quality = 1, classID = 15, statusKey = "305", sellPrice = 5,
    entries = { { bagID = 0, slot = 3, count = 1 } } },
  { itemID = 306, quality = 1, classID = 15, statusKey = "306",
    entries = { { bagID = 0, slot = 1, count = 1 } } },
  { itemID = 307, quality = 1, classID = 15, statusKey = "307", sellPrice = 5,
    entries = { { bagID = 0, slot = 1, count = 1 } } },
}
profile.protectedItems["307"] = {}
upvalue(startAuction, "collectGroups", function() return auctionGroups end)
local vendorRows = buildDisplayRows()
assert(#vendorRows == 5 and vendorRows[2].isBound and vendorRows[3].accountBound
  and vendorRows[4].itemID == 305 and vendorRows[5].itemID == 307,
  "Selling View outside the Auction House must retain vendor-sellable bound, auction-ineligible, and protected items")
upvalue(buildDisplayRows, "auctionOpen", true)
local eligibleRows = buildDisplayRows()
assert(#eligibleRows == 1 and eligibleRows[1].itemID == 301 and eligibleRows[1].count == 2
  and #eligibleRows[1].entries == 1, "Selling View must exclude bound, unpriced, and invalid items while the Auction House is open")
assert(profile.bindingFilters.unbound ~= false and profile.bindingFilters.soulbound ~= false
  and profile.bindingFilters.warbound ~= false, "Auction filtering must not change saved binding filters")
profile.auctionItems["301"] = {}
local quickSellCallback = quickSell.scripts.OnClick
upvalue(quickSellCallback, "collectGroups", function() return auctionGroups end)
quickSellCallback()
assert(quickSells == 1 and #scannedItems == 1 and scannedItems[1].bagID == 0
  and scannedItems[1].slot == 1 and scannedItems[1].count == 2,
  "Quick Sell must include only Auction-flagged stacks that pass live eligibility checks")
profile.auctionItems["301"] = nil
upvalue(buildDisplayRows, "auctionOpen", false)
selectView("default")
assert(#buildDisplayRows() == 7, "Selling eligibility must not filter other views")
upvalue(startAuction, "collectGroups", previousGroups)
upvalue(startAuction, "frame", previousFrame or false)
SlackHacks.ListviewBagAuction = nil
SlackHacks.ListviewBag.OnNativeBagOpen = originalNativeBagOpen
profile.protectedItems["307"] = nil
profile.view, profile.enabled = nil, nil

local visited = {}
C_Container = {
  GetContainerNumSlots = function(bagID) visited[#visited + 1] = bagID; return 0 end,
}
collectGroups()
assert(#visited == 6 and visited[6] == 5, "A previously unchecked reagent-bag filter must be ignored")
visited = {}
profile.showReagentBagContents = true
collectGroups()
assert(#visited == 6 and visited[6] == 5, "A previously checked reagent-bag filter must also be ignored")

retail = false
forever = true
profile.showReagentBagContents = false
assert(#bagIDs() == 6 and bagIDs()[6] == 5, "Forever must include the reagent bag")
visited = {}
collectGroups()
assert(#visited == 6 and visited[6] == 5, "Forever must scan the reagent bag")
createFooter()
filtersButton = frames.SlackHacksListviewBagFiltersButton
assert(filtersButton.label == "Filters (None)", "A saved reagent-bag filter must not be counted")
openModernFilters(filtersButton)
assert(not entry("Reagent Bag") and entry("Unbound", "Binding") and entry("Soulbound", "Binding")
  and not entry("Warbound", "Binding"), "Forever must offer binding filters without Warbound")

forever = false
assert(#bagIDs() == 5, "Classic must not include reagent bag")
visited = {}
collectGroups()
assert(#visited == 5 and visited[5] == 4, "Classic must scan only its available bags")
createFooter()
filtersButton = frames.SlackHacksListviewBagFiltersButton
assert(filtersButton.label == "Filters (None)", "Unavailable reagent-bag filters must not be counted")
openModernFilters(filtersButton)
assert(not entry("Reagent Bag") and entry("Other", "Categories"), "Classic must show filters without a reagent-bag option")

-- The legacy dropdown provides the same flag and category filters.
MenuUtil = nil
forever = true
local legacy
--- Capture the legacy dropdown entries.
---@param menu table Menu entries.
function EasyMenu(menu) legacy = menu end
createFooter()
filtersButton = frames.SlackHacksListviewBagFiltersButton
assert(filtersButton.template == "UIDropDownMenuTemplate" and filtersButton.label == "Filters (None)")
local legacyButton = _G[filtersButton:GetName() .. "Button"]
legacyButton.scripts.OnClick(legacyButton)
assert(legacy[1].text == "Show All" and legacy[2].text == "Uncheck All"
  and legacy[2].notCheckable and legacy[2].keepShownOnClick,
  "Legacy bag filters must offer Uncheck All directly below Show All")
categoryLabels = {}
local inCategories = false
for _, value in ipairs(legacy) do
  assert(value.text ~= "Reagent Bag", "Legacy menus must not offer a reagent-bag filter")
  if inCategories then categoryLabels[#categoryLabels + 1] = value.text end
  if value.isTitle and value.text == "Categories" then inCategories = true end
  if value.text == "Unflagged" then
    assert(value.checked())
    value.func()
    assert(not value.checked() and filtersButton.label == "Filters (1)")
  end
  if value.text == "Unbound" then
    assert(value.checked())
    value.func()
    assert(not value.checked() and filtersButton.label == "Filters (2)")
  end
  assert(value.text ~= "Warbound", "Forever's legacy menu must not offer Warbound")
end
assert(table.concat(categoryLabels, ",") == expectedCategories, "Legacy menu must use the requested category order")
legacy[1].func()
assert(profile.flagFilters.unflagged and filtersButton.label == "Filters (None)")
local unavailableWarbound = profile.bindingFilters.warbound
legacy[2].func()
for _, value in ipairs(legacy) do
  if value.checked then assert(not value.checked(), "Legacy Uncheck All must deselect every visible checkbox") end
end
assert(filtersButton.label == "Filters (16)" and profile.bindingFilters.warbound == unavailableWarbound,
  "Legacy bulk deselection must update the filter count without modifying unavailable bindings")
legacy[1].func()
assert(profile.flagFilters.unflagged and filtersButton.label == "Filters (None)",
  "Legacy Show All must restore the bag after Uncheck All")
forever = false

-- Each item matches one checked category and its checked flag.
local matchesFilters = upvalue(buildDisplayRows, "matchesFilters")
--- Build a collected item with the metadata relevant to the filters.
---@param id number Item ID and status key.
---@param classID number Item class.
---@param equipLoc string Equipment slot.
---@param quality number Item quality.
---@param isReagent boolean|nil Crafting reagent status.
---@param bindType number|nil Item bind type.
---@return table item Collected item.
local function makeItem(id, classID, equipLoc, quality, isReagent, bindType)
  return { itemID = id, classID = classID, equipLoc = equipLoc, quality = quality,
    isCraftingReagent = isReagent, bindType = bindType, sellPrice = 1, statusKey = tostring(id),
    entries = { { bagID = 0, slot = 1 } } }
end
retail = true
local unbound, soulbound, warbound = makeItem(90, 15, "", 1), makeItem(91, 15, "", 1), makeItem(92, 15, "", 1)
soulbound.isBound = true
warbound.accountBound = true
profile.bindingFilters.unbound = false
assert(not matchesFilters(unbound) and matchesFilters(soulbound) and matchesFilters(warbound),
  "Binding filters must distinguish unbound, soulbound, and warbound items")
profile.bindingFilters.unbound, profile.bindingFilters.soulbound = true, false
assert(matchesFilters(unbound) and not matchesFilters(soulbound) and matchesFilters(warbound))
profile.bindingFilters.soulbound, profile.bindingFilters.warbound = true, false
assert(matchesFilters(unbound) and matchesFilters(soulbound) and not matchesFilters(warbound))
profile.bindingFilters.warbound = true
retail = false
local cases = {
  { "equipment", makeItem(1, 4, "INVTYPE_HEAD", 1) },
  { "consumables", makeItem(2, 0, "", 1) },
  { "reagents", makeItem(3, 7, "", 1, true) },
  { "professionGoods", makeItem(4, 7, "", 1) },
  { "junk", makeItem(5, 15, "", 0) },
  { "quest", makeItem(6, 12, "", 1) },
  { "quest", makeItem(7, 15, "", 1, false, 4) },
  { "other", makeItem(8, 15, "", 1) },
  { "special", makeItem(6948, 15, "", 1) },
  { "special", makeItem(211527, 15, "", 1) },
  { "special", makeItem(2901, 2, "INVTYPE_WEAPONMAINHAND", 1) },
  { "special", makeItem(7005, 2, "INVTYPE_WEAPON", 1) },
  { "special", makeItem(5956, 2, "INVTYPE_WEAPONMAINHAND", 1) },
  { "special", makeItem(4471, 7, "", 1) },
  { "special", makeItem(6218, 15, "", 1) },
  { "special", makeItem(16207, 15, "", 1) },
  { "special", makeItem(7005, 12, "INVTYPE_WEAPON", 0, true, 4) },
  { "quest", makeItem(31, 7, "INVTYPE_HEAD", 0, true, 4) },
  { "junk", makeItem(32, 7, "INVTYPE_HEAD", 0, true) },
  { "reagents", makeItem(33, 0, "INVTYPE_HEAD", 1, true) },
  { "equipment", makeItem(34, 0, "INVTYPE_HEAD", 1) },
}
local categoryNames = { "equipment", "consumables", "special", "reagents", "professionGoods", "junk", "quest", "other" }
local classify = upvalue(matchesFilters, "itemCategory")
local tinder = makeItem(4471, 7, "", 1)
assert(classify(tinder) == "special"
  and SlackHacks.ListviewBag:GetInventoryLogCategory(tinder) == "professionGoods",
  "Flint and Tinder must be an Essential by default without changing its Inventory Log category")
profile.essentialItems[4471] = false
assert(classify(tinder) == "professionGoods",
  "A saved opt-out for Flint and Tinder must retain its normal category")
profile.essentialItems[4471] = true
assert(classify(tinder) == "special", "A saved opt-in for Flint and Tinder must remain enabled")
profile.essentialItems[4471] = nil
for _, item in ipairs(SlackHacks.ListviewBag.ESSENTIAL_ITEMS) do
  if SlackHacks.ListviewBag:IsEssentialItemAvailable(item.id) then
    assert(classify(makeItem(item.id, 15, "", 1)) == "special",
      item.name .. " must remain an Essential by default")
  end
end
profile.essentialItems[2901] = false
assert(classify(makeItem(2901, 2, "INVTYPE_WEAPONMAINHAND", 1)) == "equipment",
  "Unchecking a built-in Essential must restore its normal category")
profile.essentialItems[2901] = nil
local shard = makeItem(6265, 7, "", 1, true)
assert(classify(shard) == "reagents", "Soul Shards must not be Essentials by default")
profile.essentialItems.soulShards = true
assert(classify(shard) == "special", "Opted-in Soul Shards must be Essentials")
assert(SlackHacks.ListviewBag:GetInventoryLogCategory(shard) == "reagents",
  "Opted-in Soul Shards must still use their normal Inventory Log category")
profile.essentialItems.soulShards = false
local arrow = makeItem(39, 6, "", 1)
arrow.subclassID = 2
forever, profile.essentialItems.arrows = true, true
assert(classify(arrow) == "special" and SlackHacks.ListviewBag:GetInventoryLogCategory(arrow) == "consumables",
  "Opted-in Forever arrows must remain consumables in Inventory Log while remaining Essentials in the bag")
forever, profile.essentialItems.arrows = false, false
for _, case in ipairs(cases) do
  for _, selected in ipairs(categoryNames) do
    for _, name in ipairs(categoryNames) do
      profile.categoryFilters[name] = name == selected
    end
    assert(matchesFilters(case[2]) == (selected == case[1]),
      case[1] .. " item must only match its own category, not " .. selected)
  end
end
for _, name in ipairs(categoryNames) do profile.categoryFilters[name] = false end
local reagent = makeItem(20, 7, "", 1, true)
assert(not matchesFilters(reagent), "No checked categories must hide every item")
profile.categoryFilters.reagents = true
profile.categoryFilters.equipment = true
assert(matchesFilters(reagent) and matchesFilters(makeItem(23, 4, "INVTYPE_HEAD", 1)),
  "Multiple checked categories must each include matching items")
profile.flagFilters.unflagged = false
assert(not matchesFilters(reagent), "Flag and category groups must both match")
profile.auctionItems = { ["20"] = true }
assert(matchesFilters(reagent), "A checked flag and category must include the item")
local vendorReagent = makeItem(21, 7, "", 1, true)
profile.trashItems["21"] = {}
assert(matchesFilters(vendorReagent), "Multiple checked flags must each include matching items")
profile.flagFilters.vendor = false
assert(not matchesFilters(vendorReagent) and matchesFilters(reagent), "Each flag must be filtered independently")
profile.flagFilters.auction = false
assert(not matchesFilters(reagent) and not matchesFilters(vendorReagent),
  "No matching checked flags must hide items even when their category is checked")
profile.flagFilters.vendor = true
profile.flagFilters.auction = true
upvalue(buildDisplayRows, "collectGroups", function() return { reagent, makeItem(22, 15, "", 1) } end)
assert(#buildDisplayRows() == 1, "Display rows must apply category and flag filters")
upvalue(buildDisplayRows, "collectGroups", collectGroups)

-- Real group collection must merge stacks across bags and apply categories to reagent-bag items.
retail = true
profile.flagFilters.unflagged = true
profile.categoryFilters.professionGoods = true
C_Container = {
  --- Return the number of mocked slots in each bag.
  ---@param bagID number Bag identifier.
  ---@return number count Slot count.
  GetContainerNumSlots = function(bagID) return bagID == 5 and 2 or bagID == 0 and 1 or 0 end,
  --- Return a shared reagent or reagent-bag-only profession good.
  ---@param bagID number Bag identifier.
  ---@param slot number Slot identifier.
  ---@return table info Item information.
  GetContainerItemInfo = function(bagID, slot)
    if bagID == 5 and slot == 2 then
      return { itemID = 35, itemName = "Goods", hyperlink = "goods-link", quality = 1, stackCount = 1 }
    end
    return { itemID = 30, itemName = "Material", hyperlink = "material-link", quality = 1, stackCount = 1,
      hasNoValue = bagID == 5 }
  end,
}
C_Item = {
  --- Return metadata used to classify the mocked items.
  ---@param link string Item hyperlink.
  ---@return string name Item name.
  ---@return any ... Remaining item metadata.
  GetItemInfo = function(link)
    return link == "material-link" and "Material" or "Goods", link, 1, 10, nil, nil, nil, nil, "", nil,
      1, 7, nil, 0, nil, nil, link == "material-link"
  end,
  GetDetailedItemLevelInfo = function() return 10 end,
}
do
  local bindInfo = upvalue(collectGroups, "getBindInfo")
  ITEM_ACCOUNTBOUND_UNTIL_EQUIP = "Warbound until equipped"
  local originalScan = upvalue(bindInfo, "scanBagItemLines", function() return { ITEM_ACCOUNTBOUND_UNTIL_EQUIP } end)
  local label, _, accountBound = bindInfo(0, 1, "material-link")
  assert(label == "Warbound" and accountBound, "Warbound-until-equipped tooltip text must count as Warbound")
  upvalue(bindInfo, "scanBagItemLines", originalScan)
  ITEM_ACCOUNTBOUND_UNTIL_EQUIP = nil
end
upvalue(collectGroups, "getBindInfo", function() return "", 0, false, false end)
upvalue(collectGroups, "getUpgradeTrack", function() return nil end)
local rows = buildDisplayRows()
assert(#rows == 2)
local material = rows[1].itemName == "Material" and rows[1] or rows[2]
assert(material.itemName == "Material" and material.count == 2 and #material.entries == 2)
selectView("selling")
rows = buildDisplayRows()
material = rows[1].itemName == "Material" and rows[1] or rows[2]
assert(#rows == 2 and material.count == 1 and #material.entries == 1 and material.entries[1].bagID == 0,
  "Selling View must exclude unsellable stacks even when another copy of the item can be sold")
local originalContainerInfo = C_Container.GetContainerItemInfo
C_Container.GetContainerItemInfo = function(bagID, slot)
  local info = originalContainerInfo(bagID, slot)
  info.stackCount = info.itemID == 35 and 2 or bagID == 5 and 10 or 1
  return info
end
upvalue(collectGroups, "sortColumn", "quantity")
rows = buildDisplayRows()
assert(rows[1].itemName == "Material" and rows[1].count == 1 and rows[2].itemName == "Goods",
  "Quantity sorting must use sellable stack counts")
selectView("selling")
C_Container.GetContainerItemInfo = function(bagID, slot)
  local info = originalContainerInfo(bagID, slot)
  if info.itemID == 30 then info.hasNoValue = true end
  return info
end
rows = buildDisplayRows()
assert(#rows == 1 and rows[1].itemName == "Goods",
  "Selling View must hide a group when no stack is sellable despite a vendor price")
C_Container.GetContainerItemInfo = originalContainerInfo
local originalItemInfo = C_Item.GetItemInfo
for _, price in ipairs({ 0, -1 }) do
  C_Item.GetItemInfo = function(link)
    return "Material", link, 1, 10, nil, nil, nil, nil, "", nil, price, 7, nil, 0, nil, nil, true
  end
  assert(#buildDisplayRows() == 0, "Selling View must exclude zero or negative vendor prices")
end
C_Item.GetItemInfo = function(link)
  return "Material", link, 1, 10, nil, nil, nil, nil, "", nil, nil, 7, nil, 0, nil, nil, true
end
assert(#buildDisplayRows() == 0, "Selling View must exclude items while vendor prices are unavailable")
C_Item.GetItemInfo = originalItemInfo
selectView("default")
rows = buildDisplayRows()
material = rows[1].itemName == "Material" and rows[1] or rows[2]
assert(#rows == 2 and material.count == 2, "Other views must continue showing unsellable stacks")
do
  local originalContainer = C_Container
  local originalBind = upvalue(collectGroups, "getBindInfo", function(_, slot)
    if slot == 2 then return "Soulbound", 0, false, true end
    if slot == 3 then return "Warbound", 0, true, true end
    return "", 0, false, false
  end)
  C_Container = {
    GetContainerNumSlots = function(bagID) return bagID == 0 and 3 or 0 end,
    GetContainerItemInfo = function(_, slot)
      return { itemID = 30, itemName = "Material", hyperlink = "material-link", quality = 1,
        stackCount = 1, isBound = slot > 1 }
    end,
  }
  local differentBindings = collectGroups()
  assert(#differentBindings == 3, "Copies of the same item with different bindings must not merge")
  local base = differentBindings[1].statusBaseKey
  profile.mailItems[base] = { name = "Material", quality = 1 }
  differentBindings = collectGroups()
  for _, copy in ipairs(differentBindings) do
    assert((copy.statusKey ~= base) == copy.soulbound,
      "A shared Mail flag must not appear on the soulbound copy")
  end
  profile.mailItems[base] = nil
  profile.bindingFilters.soulbound = false
  local visible = buildDisplayRows()
  assert(#visible == 2, "Binding filters must only hide the matching copies of a shared item")
  profile.bindingFilters.soulbound = true
  C_Container = originalContainer
  upvalue(collectGroups, "getBindInfo", originalBind)
end
do
  local originalContainer = C_Container
  C_Container = {
    GetContainerNumSlots = function(bagID) return bagID == 0 and 2 or 0 end,
    GetContainerItemInfo = function(_, slot)
      return { itemID = 30, itemName = "Material", hyperlink = "material-link", quality = 1, stackCount = 1 }
    end,
  }
  local copies = collectGroups()
  assert(#copies == 2 and copies[1].auctionEligible ~= copies[2].auctionEligible,
    "Identical links with different auction eligibility must have separate rows")
  local base = copies[1].statusBaseKey
  local variant = base .. "\031auction-ineligible"
  profile.auctionItems[base] = { name = "Material", quality = 1 }
  profile.auctionIneligibleOverrides[variant] = true
  profile.protectedItems[variant] = { name = "Material", quality = 1 }
  copies = collectGroups()
  for _, copy in ipairs(copies) do
    assert(copy.statusKey == (copy.auctionEligible and base or variant)
      and copy.statusContext.bag == upvalue(collectGroups, "settings")() and #copy.statusContext.entries == 1,
      "Each copy must carry its own effective flag and live location")
  end
  profile.auctionItems[base], profile.protectedItems[variant], profile.auctionIneligibleOverrides[variant] = nil, nil, nil
  C_Container = originalContainer
end
profile.showReagentBagContents = true
rows = buildDisplayRows()
assert(#rows == 2, "Old reagent-bag settings must not affect displayed items")
profile.categoryFilters.reagents = false
rows = buildDisplayRows()
assert(#rows == 1 and rows[1].itemName == "Goods" and rows[1].entries[1].bagID == 5,
  "Hiding Reagents must not hide Profession Goods from the reagent bag")
profile.categoryFilters.reagents = true
profile.categoryFilters.professionGoods = false
rows = buildDisplayRows()
assert(#rows == 1 and rows[1].itemName == "Material" and rows[1].count == 2,
  "Hiding Profession Goods must not hide Reagents from the reagent bag")
profile.flagFilters.unflagged = false
assert(#buildDisplayRows() == 0, "Flag filters must also apply to reagent-bag items")
profile.flagFilters.unflagged = true

-- Exercise real item-info collection as well as overlapping categories and other clients.
retail, forever = false, true
profile.categoryFilters.consumables = true
C_Container = {
  --- Return a single backpack slot.
  ---@param bagID number Bag identifier.
  ---@return number count Slot count.
  GetContainerNumSlots = function(bagID) return bagID == 0 and 1 or 0 end,
  --- Return an arrow stack.
  ---@return table info Item information.
  GetContainerItemInfo = function()
    return { itemID = 2512, itemName = "Rough Arrow", hyperlink = "arrow-link", quality = 1, stackCount = 200 }
  end,
}
--- Return metadata for the arrow stack.
---@param link string Item hyperlink.
---@return string name Item name.
---@return any ... Remaining item metadata.
C_Item.GetItemInfo = function(link)
  return "Rough Arrow", link, 1, 5, nil, nil, nil, nil, "INVTYPE_AMMO", nil, 0, 6, 2, 0, nil, nil, false
end
rows = buildDisplayRows()
assert(#rows == 1 and rows[1].itemID == 2512, "Forever arrows must appear as Consumables")
local arrowKey = rows[1].statusKey
profile.mailRecipients = { [1] = { nickname = "Alt" } }
profile.mailAssignments = { [arrowKey] = 1 }
profile.mailItems[arrowKey] = {}
local collectRecipientMailItems = upvalue(SlackHacks.ListviewBag.OnMailSendSuccess, "collectRecipientMailItems")
upvalue(collectRecipientMailItems, "getUpgradeTrack", function() return nil end)
local mailItems = collectRecipientMailItems(profile)
assert(mailItems[1] and mailItems[1][1].category == "consumables",
  "Mail summaries must classify Forever arrows as Consumables")
profile.mailRecipients, profile.mailAssignments, profile.mailItems = {}, {}, {}
profile.categoryFilters.consumables = false
profile.categoryFilters.other = true
assert(#buildDisplayRows() == 0, "Forever arrows must not appear under Other")
local itemCategory = upvalue(matchesFilters, "itemCategory")
local relic = makeItem(205218, 4, "INVTYPE_RELIC", 1)
assert(itemCategory(relic) == "equipment", "Forever relics must be classified as equipment")
local arrow = makeItem(2512, 6, "INVTYPE_AMMO", 0, true, 4)
arrow.subclassID = 2
assert(itemCategory(arrow) == "consumables", "All Forever arrows must be consumables even with overlapping properties")
profile.essentialItems.arrows = true
assert(itemCategory(arrow) == "special", "Opted-in arrows must be classified as Essentials")
profile.categoryFilters.special, profile.categoryFilters.consumables = false, true
assert(not matchesFilters(arrow), "Essentials must override Consumables for opted-in arrows")
profile.categoryFilters.special = true
assert(matchesFilters(arrow), "The Essentials filter must control opted-in arrows")
profile.essentialItems.arrows = false
arrow.subclassID = 3
assert(itemCategory(arrow) == "quest", "Other projectile subtypes must retain normal classification")
arrow.quality, arrow.isCraftingReagent, arrow.bindType = 1, false, 0
assert(itemCategory(arrow) == "other", "Bullets must remain in Other")
arrow.subclassID = 2
retail, forever = true, false
assert(itemCategory(arrow) == "other", "Retail must retain its existing arrow classification")
retail, forever = false, false
assert(itemCategory(arrow) == "other", "Classic must retain its existing arrow classification")

retail, forever = false, true
for _, id in ipairs({ 6291, 21071, 13755, 6522, 13893 }) do
  local fish = makeItem(id, 7, "", 1, true)
  assert(itemCategory(fish) == "consumables", "Edible raw fish must take priority over Reagents")
end
local inedibleFish = makeItem(6358, 7, "", 1, true)
assert(itemCategory(inedibleFish) == "reagents", "Inedible fish must remain Reagents")
local fish = makeItem(6291, 7, "", 1, true)
profile.customEssentialItems[6291] = { name = "Raw Brilliant Smallfish" }
profile.categoryFilters.special, profile.categoryFilters.consumables, profile.categoryFilters.reagents = false, true, true
assert(itemCategory(fish) == "special" and not matchesFilters(fish),
  "Custom Essentials must override the raw-fish Consumables/Reagents overlap")
profile.customEssentialItems[6291] = nil
retail, forever = true, false
assert(itemCategory(fish) == "reagents", "Retail fish classification must be unchanged")
retail, forever = false, false
assert(itemCategory(fish) == "reagents", "Classic fish classification must be unchanged")

retail, forever = false, true
--- Return an edible fish stack.
---@return table info Item information.
C_Container.GetContainerItemInfo = function()
  return { itemID = 6291, itemName = "Raw Brilliant Smallfish", hyperlink = "fish-link", quality = 1, stackCount = 20 }
end
--- Return fish metadata, including its crafting-reagent status.
---@param link string Item hyperlink.
---@return string name Item name.
---@return any ... Remaining item metadata.
C_Item.GetItemInfo = function(link)
  return "Raw Brilliant Smallfish", link, 1, 5, nil, nil, nil, nil, "", nil, 1, 7, 8, 0, nil, nil, true
end
profile.categoryFilters.consumables = true
profile.categoryFilters.reagents = false
rows = buildDisplayRows()
assert(#rows == 1 and rows[1].itemID == 6291, "Edible fish must appear when Consumables is selected")
local fishKey = rows[1].statusKey
profile.mailRecipients = { [1] = { nickname = "Alt" } }
profile.mailAssignments = { [fishKey] = 1 }
profile.mailItems[fishKey] = {}
mailItems = collectRecipientMailItems(profile)
assert(mailItems[1] and mailItems[1][1].category == "consumables",
  "Mail summaries must classify edible fish as Consumables")
profile.mailRecipients, profile.mailAssignments, profile.mailItems = {}, {}, {}
profile.categoryFilters.consumables = false
profile.categoryFilters.reagents = true
assert(#buildDisplayRows() == 1, "Edible fish must also appear when Reagents is selected")
profile.categoryFilters.reagents = false
assert(#buildDisplayRows() == 0, "Edible fish must be hidden when both of their categories are disabled")
profile.categoryFilters.reagents = true
profile.flagFilters.unflagged = false
assert(#buildDisplayRows() == 0, "Flag filters must still apply to edible fish")
profile.flagFilters.unflagged = true
forever = false
retail = true
print("Listview bag filter tests passed")

local module = SlackHacks.ListviewBag
do
  local hide = upvalue(module.ToggleListviewBag, "hideDefaultBags")
  local show = upvalue(module.OnNativeBagOpen, "showDefaultBags")
  local parents = { {}, {} }
  local native = {}
  for index = 1, 2 do
    local nativeFrame = { parent = parents[index], changes = 0 }
    --- Return the native frame's current parent.
    ---@return table parent Current parent.
    function nativeFrame:GetParent() return self.parent end
    --- Record native frame reparenting.
    ---@param parent table New parent.
    function nativeFrame:SetParent(parent) self.parent, self.changes = parent, self.changes + 1 end
    native[index] = nativeFrame
  end
  local scans = 0
  --- Count native frame discoveries during suppression.
  ---@param callback function Receives each mocked native frame.
  local original = upvalue(hide, "forEachDefaultBagFrame", function(callback)
    scans = scans + 1
    for _, nativeFrame in ipairs(native) do callback(nativeFrame) end
  end)
  show()
  show()
  assert(scans == 0, "Restoring unmodified native bags must not scan global variables")
  hide()
  hide()
  assert(scans == 2 and native[1].parent ~= parents[1] and native[1].changes == 1,
    "Suppression must find native frames without overwriting their original parents")
  local wasEnabled = profile.enabled
  profile.enabled = true
  module:OnNativeBagOpen()
  module:OnNativeBagOpen()
  show()
  profile.enabled = wasEnabled
  assert(scans == 2 and native[1].parent == parents[1] and native[2].parent == parents[2]
    and native[1].changes == 2 and native[2].changes == 2,
    "Repeated native-open events must restore suppressed frames once without global scans")
  upvalue(hide, "forEachDefaultBagFrame", original)
end
local bagFrame = { shown = true }
--- Report whether the mocked bag is open.
---@return boolean shown
function bagFrame:IsShown() return self.shown end
--- Open the mocked bag.
function bagFrame:Show() self.shown = true end
--- Close the mocked bag.
function bagFrame:Hide() self.shown = false end
upvalue(module.ToggleListviewBag, "frame", bagFrame)
local suppressed = false
upvalue(module.ToggleListviewBag, "hideDefaultBags", function() suppressed = true end)
upvalue(module.OnNativeBagOpen, "showDefaultBags", function() suppressed = false end)
profile.enabled = true
profile.interactions = { all = false, vendor = false, bank = false, auction = false, mail = false }
profile.clicks = { all = false, backpack = true, reagent = true, specialty = true }
profile.bagBindings = { backpack = true, allBags = false }
local bagOpening = upvalue(module.OnInitialize, "bagOpening")
local openForInteraction = bagOpening.openForInteraction
for _, choice in ipairs({
  { "MERCHANT_SHOW", "vendor" }, { "BANKFRAME_OPENED", "bank" },
  { "GUILDBANKFRAME_OPENED", "bank" }, { "AUCTION_HOUSE_SHOW", "auction" }, { "MAIL_SHOW", "mail" },
}) do
  bagFrame.shown = false
  openForInteraction(choice[1])
  assert(not bagFrame.shown, choice[1] .. " must respect the disabled choice")
  profile.interactions[choice[2]] = true
  openForInteraction(choice[1])
  assert(bagFrame.shown and suppressed, choice[1] .. " must open when selected")
  profile.interactions[choice[2]] = false
end
profile.interactions.all = true
bagFrame.shown = false
openForInteraction("MAIL_SHOW")
assert(bagFrame.shown, "All interactions must override the individual choices")
bagFrame.shown = false
module:OnOtherBagInteractionOpen("TRADE_SHOW")
assert(bagFrame.shown, "All interactions must include trade")
bagFrame.shown = false
module:OnOtherBagInteractionOpen("PLAYER_INTERACTION_MANAGER_FRAME_SHOW")
assert(bagFrame.shown, "All interactions must include other Blizzard interaction windows")
profile.interactions.all = false
bagFrame.shown = false
module:OnOtherBagInteractionOpen("TRADE_SHOW")
assert(not bagFrame.shown, "Trade must stay native when All interactions is disabled")
local nativeOpen
OpenAllBags = function() end
function hooksecurefunc(name, callback)
  assert(name == "OpenAllBags")
  nativeOpen = callback
end
bagOpening.hookInteractionBagOpen()
bagFrame.shown = false
nativeOpen({})
assert(not bagFrame.shown, "Unselected interactions must keep their native bags")
profile.interactions.all = true
nativeOpen({})
assert(bagFrame.shown, "All interactions must include other interaction-owned bag opens")
bagFrame.shown = false
nativeOpen(nil)
assert(not bagFrame.shown, "An ordinary all-bags keybinding must not count as an interaction")
profile.interactions.all = false
MerchantFrame = {}
profile.interactions.vendor = true
bagFrame.shown = false
nativeOpen(MerchantFrame)
assert(bagFrame.shown, "An individually selected interaction must suppress its native bags")
profile.interactions.vendor = false
MerchantFrame = nil

local nativeBagToggles = {}
--- Stand in for Blizzard's all-bags toggle.
ToggleAllBags = function() end
--- Stand in for Blizzard's backpack toggle.
ToggleBackpack = function() end
--- Capture the native toggles' secure post-hooks.
---@param name string Hooked function name.
---@param callback function Post-hook.
function hooksecurefunc(name, callback)
  assert(name == "ToggleAllBags" or name == "ToggleBackpack")
  assert(not nativeBagToggles[name], "Native toggle hooks must only be installed once")
  nativeBagToggles[name] = callback
end
bagOpening.hookNativeBagToggles()
bagOpening.hookNativeBagToggles()
for _, toggle in pairs(nativeBagToggles) do
  bagFrame.shown, suppressed = true, true
  toggle()
  assert(bagFrame.shown and not suppressed,
    "An unoverridden bag toggle must restore native bags without closing the list")
  profile.enabled, suppressed = false, true
  toggle()
  assert(suppressed, "Native toggles must not alter bag visibility when the module is disabled")
  profile.enabled = true
end

local cursor, modified, quickMode
function GetCursorInfo() return cursor end
function IsModifiedClick() return modified end
function KeybindFrames_InQuickKeybindMode() return quickMode end
local families = { [0] = 0, [1] = 0, [2] = 1, [3] = 4, [5] = 0 }
C_Container.GetContainerNumFreeSlots = function(id) return 1, families[id] end
--- Supply a native bag button with observable hooks.
---@param id number Bag identifier.
---@return table button Mocked button.
local function nativeButton(id)
  local button = { hooks = {} }
  function button:HookScript(script, callback) self.hooks[script] = callback end
  function button:GetBagID() return id end
  return button
end
MainMenuBarBackpackButton = nativeButton(0)
CharacterReagentBag0Slot = nativeButton(5)
CharacterBag0Slot, CharacterBag1Slot, CharacterBag2Slot = nativeButton(1), nativeButton(2), nativeButton(3)
bagOpening.hookBagButtons()
--- Simulate a physical left click on a native bag button.
---@param button table Native button.
local function click(button)
  button.hooks.OnMouseDown(button, "LeftButton")
  if button == MainMenuBarBackpackButton then nativeBagToggles.ToggleBackpack() end
  button.hooks.OnClick(button, "LeftButton")
end
for _, button in ipairs({ MainMenuBarBackpackButton, CharacterReagentBag0Slot, CharacterBag1Slot, CharacterBag2Slot }) do
  bagFrame.shown = false
  click(button)
  assert(bagFrame.shown and suppressed, "Selected bag clicks must open the list")
  click(button)
  assert(not bagFrame.shown, "Selected bag clicks must toggle the list closed")
end
for _, choice in ipairs({
  { "backpack", MainMenuBarBackpackButton }, { "reagent", CharacterReagentBag0Slot },
  { "specialty", CharacterBag1Slot }, { "specialty", CharacterBag2Slot },
}) do
  profile.clicks[choice[1]] = false
  bagFrame.shown, suppressed = false, true
  click(choice[2])
  assert(not bagFrame.shown and not suppressed, choice[1] .. " must respect its disabled choice")
  profile.clicks[choice[1]] = true
end
bagFrame.shown, suppressed = false, true
click(CharacterBag0Slot)
assert(not bagFrame.shown and not suppressed, "Ordinary bags must remain native when All is disabled")
profile.clicks.all = true
click(CharacterBag0Slot)
assert(bagFrame.shown, "All bag clicks must include ordinary bags")
for _, condition in ipairs({ "cursor", "modified", "quickMode" }) do
  cursor, modified, quickMode = condition == "cursor" and "item" or nil, condition == "modified", condition == "quickMode"
  bagFrame.shown = false
  click(MainMenuBarBackpackButton)
  assert(not bagFrame.shown, condition .. " must not trigger the list")
end
cursor, modified, quickMode = nil, false, false

local updateBindings = upvalue(module.UpdateListViewBindings, "updateListViewBindings")
local bindingButton = { GetName = function() return "BagBinding" end }
upvalue(updateBindings, "bagKeyBindingButton", bindingButton)
local overrides, clears, combat = {}, 0, false
function InCombatLockdown() return combat end
function GetBindingKey(action)
  if action == "TOGGLEBACKPACK" then return "B", "SHIFT-B" end
  if action == "OPENALLBAGS" then return "F12" end
end
function ClearOverrideBindings() overrides, clears = {}, clears + 1 end
function SetOverrideBindingClick(_, _, key) overrides[key] = true end
module:UpdateListViewBindings()
assert(overrides.B and overrides["SHIFT-B"] and not overrides.F12)
module:UpdateListViewBindings()
assert(clears == 1, "Unchanged bindings must not cause an UPDATE_BINDINGS loop")
profile.bagBindings.backpack, profile.bagBindings.allBags = false, true
combat = true
module:UpdateListViewBindings()
assert(overrides.B and not overrides.F12, "Binding updates must wait for combat to end")
combat = false
module:UpdateListViewBindings()
assert(not overrides.B and overrides.F12, "Overrides must update independently after combat")
local active = true
function module:IsEnabled() return active end
active, combat = false, true
module:UpdateListViewBindings()
assert(overrides.F12, "Disabling in combat must defer protected cleanup")
combat = false
module:UpdateListViewBindings()
assert(not overrides.F12, "The combat-end update must clear disabled-module overrides")
print("Listview bag interaction visibility tests passed")
