# SlackHacks Changelog

## v57

### Minimap
- Fixed addon icons not dragging smoothly around the square minimap border.

## v56

### Reminders
- Reduced consumable aura scanning and improved buff application/expiration detection. Reminders and their checks now stop entirely during combat.

### Nameplates
- Added new module
- Moved "Raise Casting Nameplates" here
- Added glowing outline nameplate highlights for Caster and "Mini-Boss" mobs.

## v55

### Quests
- Added elite mob marker offset.

## v54

### Quests
- Finalized appearance of nameplate markers; quest icons sit left of the native elite marker for elites, rare elites, and bosses.
- Fixed several in-combat errors

## v53

### Quests
- Switched icons for loot/kill
- Added icon padding/offset

## v52

### Info Display

#### Raid Status
- Added an optional raid-leader restriction and selectable raid difficulties; LFR is excluded by default.

### Quests
- Added a lightweight module that shows pins for available quests. Depends on **QuestieDB** to function.
- Added default-enabled enemy nameplate transparent sword and vendor-bag icons for unfinished kill/loot objectives, sized to the health bar with a left gap and independently of map pins.

## v51

### Quests
- Added optional QuestieDB-powered quest starts on WoW Forever zone maps, with shared Options/map filters, default-enabled Alt-click hiding/unhiding, and a character-specific hidden quest list. Questie itself must be disabled.
- Hold Shift over quest pins for requirements, rewards, objective text, and quest-chain details.
- Hover quest pins to highlight possible starter spawn locations on the map.
- Reduced initial pin-loading delays and added a native spinner with indexing progress.

### Info Display

#### Raid Status
- Added a window that displays all raid buffs for the raid so you can check who is missing them, and an option to report to chat.

### Utilities
- Auto-opening loot containers now retries for one minute and avoids timeout warnings when there is nothing to open.

## v50

### Inventory

#### InventoryLog
- Fixed some mail attachments being missed when messages shift during Open All.
- Reduced processing when opening banks while preserving immediate transfers.

#### ListviewBag
- Essentials now groups fishing poles, enchanting rods, and Shaman totems under shared options.

### Info Display
- Coalesced guild roster updates to reduce repeated Friends and Guildie list refreshes.

## v49

### Changes
- Bumped to game retail version 12.1.7

### Minimap
- Fixed the native zone background appearing over the square minimap.

## v48

### Changes
- Further performance improvements, in this case for bag scans when vendoring.

## v47

### Inventory

#### InventoryLog
- Reduced purchase and transfer tracking work; disabled recording sources no longer scan when all are off.
- Paused inventory tracking listeners when all recording sources are disabled.

#### ListviewBag
- Avoided merchant-button inventory scans when no items are marked as junk.

### Keybindings
- Reduced inventory-update work and unnecessary binding changes for best-item keybindings; bag updates are ignored when none are bound.

### Utilities
- Disabled loot-container categories and the disabled Utilities module no longer trigger loot-container scans.
- Disabled loot-container and node-nameplate features no longer keep their event listeners active.

## v46

### Inventory

#### ListviewBag
- Reduced addon work when opening Blizzard's bags.

### Utilities
- Newly acquired clams and other enabled loot containers now wait until combat ends or you resurrect, with deferred bag scans instead of repeated scans while waiting.
- Auto-Open Clams now includes Brooding Darkwater Clams.

## v45

### Inventory

#### ListviewBag
- Item flags are now per character. Existing flags and mail queues are cleared; reflag items, including protected items, before automatic selling.
- Fixed the native backpack and all-bags shortcuts opening invisible bags after a Listview Bag click.
- Reduced loot-time work by skipping unnecessary flag scans and reading native tooltip data without building tooltips.
- Deferred bag updates and automatic merchant actions briefly so interaction and loot windows can open first.

#### InventoryLog
- Inventory Log recording options are grouped by source, with separate filters for deposits, withdrawals, mail, and trades. Auction House mail attachments are recorded as Auction; created items are no longer logged.
- Fixed the item tooltip scanner remaining active in the background after inventory scans, including looting.
- Disabling Inventory Log now deactivates its request hooks and cancels pending loot-source retries as well as events and timers.

## v44

### Mounts
- Added mount name to situation list.

## v43

### InventoryLog
- Fix-fixed the looting-in-combat source access issue caused by secret values for mob names

## v42

### InventoryLog
- Fixed Platynator thrown error, hopefully

## v41

### Mounts
- New feature module that allows you to directly keybind various mounts including repair, auction house, etc.
- Also handles basic conditions like flyable area vs grount only and swimming.
- And if that's not enough, it also has **situational mounting** which takes into consideration your current location, spec, time of day, etc, but most notably **current transmog** so now you can match your mount to your transmog!

## v40

### Inventory

#### ListviewBag
- Shaman elemental totems are included in Essentials by default.

### Info Display
- Fixed the Friends and Guildie lists not appearing when enabled after a profile reset.

## v39

#### General
- Fixed a startup error when another addon had not loaded AceTimer.

### Inventory

#### ListviewBag
- Choose which interactions, bag clicks, and native bag keybindings open Listview Bag, or assign it a separate keybinding.
- Essentials options and filtering now exclude items unavailable on the current client.
- Bank Once and Auction Once now let you choose quantities for stackable items. Automated deposits and Quick Sell split partial stacks and retain unfulfilled quantities.
- Item flags distinguish crafting qualities and other item variants. Existing flags, including protection, and mail queues are cleared, so items must be flagged again.

## v38

### Friends List
- Hide unavailable realm information in WoW Forever friend tooltips.

### Inventory

#### InventoryLog
- Added an Inventory Log!
- Records all trades, sales, auctions, mailing, looting, quest rewards.
- Fixed a startup error when another addon had not loaded AceTimer.

#### ListviewBag
- Quick Sell matches the lowest live Auction House price, undercuts equipment by one copper, and reports each confirmed posting's quantity, item, and price in chat. Final posting prices at or below vendor value plus one copper are skipped with a red price comparison; items without a matching buyout also remain in your bags.
- Right-click toggles Junk (Once) on or off without changing remembered Junk or other flags.
- Renamed "Default View" to "General View" and expanded the width to fit the text.
- Listview Bag and Inventory Log filters include Uncheck All beneath Show All to deselect all visible filters without changing item flags or recording preferences.

## v37

### ListviewBag
- Refactored the Mail flag workflow to match the other flags.
- Redesigned the Mail Queue Quantity window.

## v36

### ListviewBag
- Removed needless "One-Time Junk Items" Options list.

## v35

### Inventory
- Mail now offers Once or Always: queue an item or quantity at the front of the Mail Queue, or choose a default recipient.
- Junk, Auction, and Bank flags can be set Once or Always; one-time flags clear when the item leaves your bags, and remembered Auction and Bank items get their own Options lists.
- Junk flags now distinguish item variants such as item level, quality, upgrade track, and enchants.
- Added a Deposit Bank Flagged Items button to the bank and an optional Auto-Deposit Bank Flagged Items setting.
- Opening the Auction House now locks the Selling View and hides items that can't be auctioned, replacing AH Mode.
- Added Quick Sell to post Auction-flagged items at the Auction House's default price, one click per item.

### Minimap
- Avoid duplicate Addon Compartment entries and restore minimap icons when the option is disabled.
- Fixed SlackHacks' native Addon Compartment entry not responding to clicks and throwing errors on hover.
- Keep addon icons on the square border through redraws and dragging, without losing legacy icons or their native drag behavior.

### Mouse Ring
- Added a Reset Appearance button for the scale, opacity, and color controls.

## v34

### Utilities
- Optionally add icon-name search to the Macro and Equipment Set icon pickers.

### Mimimap
- Fixed bug when switching off square mode.

### Inventory
- Added Selling and Gear views with auction prices, equipment comparisons, and client-specific filters.
- Expanded item flags to include Auction, Bank, and Mail, with safeguards against conflicting actions.
- Added saved mail recipients and queued quantities, with automatic preparation of mail batches.
- Added item, binding, and category filters, including configurable Essentials.
- Improved junk-selling controls and the marked-item list.
- Redesigned the bag footer and inventory summary with capacity, currencies, and client-specific supplies.

## v33

### Utilities
- Auto-Open Loot Containers: Removed profession knowledge as it cannot be auto-opened without creating a manual button which isn't much better than just clicking it yourself.

## v32

### Utilities

- Added Auto-Open Loot Containers with opt-in categories for Clams, Fishing, and Holiday Rewards.
- Reduced Forever node-nameplate polling to every 0.5 seconds and paused it in rested areas and combat; event-driven updates remain active.

## v31

### Combat

- Fixed Assist Tank Macro incorrectly reporting full character macro slots on clients with more than 18 slots.
- Dialog automation now works while holding Shift, including when using a Shift-modified interact key. Shift no longer bypasses automation.
- Added an option to assist your current friendly target before the tank or focus.
- Assist Tank Macro now refreshes when group members' names become available and when leaving a group, including during combat.

## v30

### Dialog
- Renamed the vendor-only auto-click restriction to Service NPC.
- Service NPC auto-clicking also recognizes the "I need a ride.", "I would like to check my deposit box.", and "Train me." dialogs.
- Fixed Auto-Click First Dialog Option clicking every NPC on Retail while Service NPC mode was on. The option is now available on all clients; with the Mythic restriction on, a running Mythic still allows any dialog.

### Combat
- Added "As Tank, Mark Skull Instead" (on by default): when you are the group's assigned tank, the Assist Tank Macro marks your target with a skull instead of assisting nobody.
- Added an Assist Tank Macro keybinding,
- The default Assist Tank Macro name is now `@TANK`.

### Utilities
- Added Show In-Game Navigation, which toggles the Retail in-world objective diamond (`showInGameNavigation` CVar).

## v29

### Combat
- Tank Assist: fixed macro
- Assist Tank: no longer explicitly injects Auto Shot.

## v28

### Combat
- Added an automatic "Assist Tank" macro that will `/assist` the current tank by name, otherwise your Hunter/Warlock pet.

## v27

### Dialog
- Renamed the Quest / NPC module and its settings to Dialog, preserving existing profile settings.
- Added "Only when Interacting with Vendor" below the Mythic restriction on non-Retail clients. Auto-clicks only the sole "I want to browse your goods." option when no quests are listed.
- Hid the Mythic restriction on WoW Forever and the vendor restriction on Retail; hidden restrictions do not block auto-clicking.
- Fixed vendor-only auto-clicking being blocked by forced service gossip. The exact vendor match still requires a sole option with no quests.

## v26

### Utilities
- Removed custom animated approach sparkles and corpse soft-target logic; retained Blizzard's native loot sparkles and node icons.
- Added a master option for node icons and nameplates, with per-category controls for quest objects, herbs, and ore.
- Added an option to show names for nodes that cannot currently be interacted with.
- Added customizable node-name text color with a reset-to-default button.

## v25

### Utilities
- Loot Sparkles: only enabled/visible for #WF

### Graphics
- Gated visibility of options based on if the current game client supports them.

## v24

### Utilities
- Made the loot sparkles only sparkle for interactable objects.
- Loot Sparkles: added more options.

### ListviewBag
- Bag should stay open when opening mail, merchant, AH
- Added Reagent Bag contents.

## v23

### Graphics
- Added HDR options.

## v22

### Quest
- Added always-visible Extra Action keybinding controls for the quest item button on WoW Forever and Retail.
- Added keybinding controls next to the NPC auto-interact settings.

### Controls and Utilities
- Added convenience and best-use-item keybinding controls directly in their options sections.

### Windows
- Fixed "Click Casting" window breaking due to movable windows trying to reposition it.

## v21

### Utilities
- Renamed interactive object sparkles to "lootable" because that's more accurate.

## v20

### Utilities
- Added "Lootable Object Sparkles" for WoW Forever to toggle Classic-style sparkles on lootable world objects.

## v19

### Utilities
- TomTom Way Command: New feature that handles `/way` commands from TomTom but creates a native Blizzard waypoint instead like `/mappin`.

## v18

### Utilities
- Added opt-in TomTom-style `/way` commands for native map pins, without overriding TomTom.

### SelfVendor
- Fixed an error message that might pop up mid combat.

## v17

### Reminders
- Talents: added per-raid-boss reminders.
- Talents: added first version

### Bindings
- Renamed Class Spec keybindings
- Added Class Spec keybindings

### Controls
- Added some description text for the Open Keybindings button.

### EllesmereUI
- Added detection/confirmation.

### WIP
- Added a confirmation popup for WIP modules

### Quest
- I groupbox'd the Options
- Added an auto-click first option for only mythic runs

### SelfVendor
- Fixed distance check bug and disabled checkbox bug.
- Disabled in combat.
- Fixed error in combat.

## v16

### Friends and Guildie Lists
- Added "Lock Position" to settings and window cog menus to prevent dragging.
- Added "Make Non-Interactive" to let mouse input pass through to the world, leaving only the settings cog interactive.
- When stacked, these settings control the entire Players Online window. Only its topmost cog offers these options and remains interactive in non-interactive mode; standalone windows retain their own settings.

## v15

### Friends List
- Disabled "Show Only Favorite Friends" by default

### Self Vendor
- Requests are now also accepted from `/say` and whispers, not just party, raid, and instance chat.
- Added an "Only Vend to Fellow Guildies" option (just above the mode checkboxes) to ignore requests from anyone outside your guild.
- The queue window now opens as soon as any request starts being handled, even with nobody else waiting, and shows who is currently being vended to above the waiting list.
- Every queue window row, including the player currently being vended to, now has a remove button and a vend button. The vend button vends to a waiting player immediately (the interrupted player goes back to the front of the queue) or retries the player currently being vended to.
- Closing the queue window now clears the entire queue, including the player currently being vended to.
- Saying a stat flask followed by "flask" (e.g. "crit flask", "mastery flask") now requests just that one flask instead of also adding a second, generic flask.
- Added an "Automatic Trade Response" dropdown. Set it to any Self Vendor mode and anyone who opens a trade with you is automatically traded those items, whether or not that mode's checkbox is enabled, and even while chat requests are turned off. The Flask mode picks the partner's flask from the selected Wowhead/Icy Veins source. They jump to the front of the queue; whoever was being vended to is put back at #1. Trades you open yourself are left alone, and Only Vend to Fellow Guildies still applies.
- Added "Turn Off Automatic Trade Response After Leaving Group" to set Automatic Trade Response back to Off when you leave a party or raid.
- Added `/slack vend <mode>` to set Automatic Trade Response from chat, e.g. `/slack vend vantus`, `/slack vend flask`, or `/slack vend off`.
- If a requester opens the trade with you before their items are ready, their items are now added to that trade window once prepared instead of failing.

## v14

### Players Online
- Replaced "Split Friend/Guildie Lists" with a "Stack Friend/Guildie List" checkbox, grouped directly above the Friends List/Guildies List visibility toggles in the window's cog menu. Uncheck it to split the lists into standalone windows.
- The standalone Friends and Guildie list cogs now use the same stacking checkbox and label.

### Self Vendor
- Requests are now also accepted from `/say` and whispers, not just party, raid, and instance chat.
- Added an "Only Serve to Fellow Guildies" option (below the Flask and Augments Source dropdown) to ignore requests from anyone outside your guild.
- The queue window now opens as soon as any request starts being handled, even with nobody else waiting, and shows who is currently being served above the waiting list.
- Saying a stat flask followed by "flask" (e.g. "crit flask", "mastery flask") now requests just that one flask instead of also adding a second, generic flask.

### Listview Bag
- The "Sell Trash" button is now only enabled while a merchant is open and you have marked trash a merchant will actually buy, and it disables itself once everything has been sold.

## v13

### Info Display
- "Enable Info Display Module" is now a master switch that turns all Info Display features on or off: Char Sheet, Weeklies, the Guildie and Friends lists, and Players Online. It's on by default.
- Gear Stats has its own setting now. Profiles that had the Info Display off keep Gear Stats hidden.

### Guildie List
- Renamed from "Guild Member List" (existing settings are migrated)
- Window title is now "Guildies (N)"
- Added a left/right-click context menu with Invite, Whisper, and View Houses (View Houses is Retail only)
- Names now use all of the window's width when it's resized, and windows can be resized up to full screen height
- Now available in WoW Forever as well as Retail

### Friends List
- New Info Display window listing online friends, titled "Friends (N)", with Only Favorite Friends, Only Playing WoW, and Only Same WoW Version filters
- Left/right-click context menu with Invite, Whisper, and View Houses
- Available in Retail and WoW Forever, as are the Guildie List and Players Online
- The Friends and Guildie lists can be turned on/off from the minimap button's menu ("Friends List" and "Guildies List" under "Display Gear Stats")
- Friends and guildies who are already in a group get Quick Join's group icon after their name ("Show In-Group Indicator Icon" option, on by default)

### Players Online
- New "Stack Friends and Guildie Lists" Info Display option that stacks both lists in one "Players Online (N)" window, with Objective Tracker-style collapsible section headers, a "List Stack Order" choice, and a Fit to Content cog option
- Players Online's cog also has "Change Opacity", "Split Friend/Guildie Lists", and Friends List/Guildies List checkboxes to turn each list on or off (turning both off also turns stacking off); each section header has a cog with its list's sort, filter, and icon options
- The Friends and Guildie list cogs offer "Stack Friend/Guildie Lists" when both lists are enabled

## v12

### Quest
- Added keybind number labels
- Added spacebar keybinding option

### Config
- Fixed defaults for movable windows

## v11

### GuildMemberList
- Added
- Includes collapsing and opacity controls

### Controls
- Fixed max camera zoom (turns out Retail doesn't let you set it to 4.0)

## v10

Mostly just reorganization and polish.

### Windows
- Renamed the Movable Windows module to "Windows" as it will have more Window features.
- Reorganized Options so they're more logically organized.
- Rewrote Options descriptions.
- Added checkbox to enable Zone Map scaling.
- Removed keybind as it doesn't seem useful.

### Minimap
- Pixel-perfect positioned the WoW Retail titlebar icons
- Renamed "Open Visual Settings" button to "Open Edit Mode".

## v9

Bug fixes and working around WoW Forever's latest UI changes:

### Quest
- Fixed accidental regression

### Minimap
- Fixed #WF zone text appearance for square map
- Pixel-perfected the height/position of the addon compartment for #WF

## v8

Just bug fixes:

### CharSheet
- Fixed enchant values

### MovableWindows
- Fixed Character window titlebar handle

### SelfVendor
- Fixed name-server parsing bug

## v7

Added a new Quest module:

### Quest / NPC
* **Auto-Accept Quests:** Automatically accepts quests on interact.
* **Auto-Complete Quests:** Automatically completes quests that have no choices in reward.
* **Auto-Click First Dialog Option:** Automatically clicks an interact option in an NPC dialog if it's the only option.
* **Number Key Dialog Options:** Maps NPC dialog options to the number keys (1–9, 0) while the dialog is open, using temporary override bindings that are cleared when the dialog closes or combat starts.
* **Quest Item Extra Action Button:** Shows an Extra Action Button for a quest item while you're inside that quest's area, bound to your Extra Action Button key. Items that must be used on a target are left out.
* **Toggles:** Keybindings to toggle each auto option or all of them at once (with a chat message and on-screen notice), plus an "All NPC Auto-Interacts" checkbox in the minimap icon menu.
* Hold `Shift` while interacting to skip all automation.

## v6

### Minimap
- Pixel-perfected the anchoring to the blue box in Edit Mode
- Pixel-perfected the positions of the icons in the square map header for #WR
- Pixel-perfected the clock and zone text on #WR

### Options
- Put the version number into a few places for quick reference
- `/slack` now also prints slash command help alongside opening Options

## v5

### Weeklies
- Delves: fixed gilded stash display/caching in all instance types

### SelfVendor
- Fixed a regression that broke triggering

### ListviewBag
- Fixed mailbox/merchant window opening closing the bag

## v4

### Error Log
- Filtering out more addon errors
- Added unfixable error fingerprinting to ignore
- Changed error report information and formatting

## v3

### Error Log
- Filtering out other addon errors

## v2

### Listview Bag
- Resized gold display width
- Added current season crest tracking
- Moved "Sell Trash" to header with "Open Bags"
- Search now functions same as default Backpack

### Minimap Icon
- Added optional minimap icon

### Error Log
- Enabled Error Logging (exception intercept) by default
- Updated Error Log window
- Added minimap notification for errors
