# SlackHacks: Essential Quality of Life Tweaks to Native Blizzard UIs

SlackHacks adds small, opt-in tweaks that make Blizzard's interface more useful without replacing it.

Every feature is a separate module, and every module is disabled by default. It is designed for Blizzard's native UI and may be incompatible with full UI redesigns.

## Modules and Features

### Utilities
- **Lootable Object Sparkles:** Restore Classic WoW-style sparkles for lootable objects on supported clients.
- **TomTom `/way` Commands:** Create native Blizzard waypoints with TomTom-style `/way` commands.
- **In-Game Navigation:** Toggle the objective diamond in supported clients.
- **Icon Picker Search:** Search Macro and Equipment Set icon names instead of scrolling through the icon list.

### Controls
- **Camera Distance:** Unlock the maximum camera zoom distance.
- **Dynamic Camera:** Enable ActionCam basic mode with dynamic pitch.
- **Keybindings:** Open SlackHacks' extra bindings directly from Blizzard's Key Bindings menu.
- **Class Specialization:** Bind specialization switching for each specialization position.
- **Consumables:** Bind best healing potion, mana potion, or bandage actions that consume smaller stacks first.
- **Dragonriding Overrides:** Bind context-sensitive Skyriding abilities.
- **System Shortcuts:** Reload the UI, restart sound, enter Quick Keybind Mode, or open Click Casting.

### Mounts
- **Mount Defaults:** Choose character-specific ground, flying, swimming, repair, transmog, mail, and auction mounts.
- **Situational Mounts:** Build prioritized mount groups based on location, flight area, group type, PvP, weather, time of day, specialization, equipment sets, and current transmog.
- **Mount Bindings:** Summon a general, target-matched, random-favorite, or flying mount, or choose a mount with repair, transmog, mail, or auction services.
- **Priority Management:** Edit each situational group in a separate window and review its conditions in a priority list.

### Graphics
- **Graphics Controls:** Adjust ground foliage, object and terrain detail, foliage fade and draw distance, sharpening, water reflections, and weather density.
- **Native Defaults:** Reset all SlackHacks graphics settings to Blizzard's defaults.

### Minimap
- **Button Auto-Hide:** Hide tracking, calendar, clock, and addon buttons until the minimap is hovered.
- **Addon Compartment:** Move addon minimap icons into Blizzard's Addon Compartment.
- **Minimap Appearance:** Configure idle, movement, and combat opacity or switch to a square minimap.

### Inventory
- **Auto-Sell Junk:** Sell protected or unprotected gray items at merchants with controls that work alongside Listview Bag.
- **Hide Bags Frame:** Hide Blizzard's bag bar and backpack icon.

#### Auto Repair
- Repair automatically using personal funds, guild funds, or guild funds while in raids.

#### Listview Bag
- Replace or toggle Blizzard's backpack with a searchable, sortable list-based bag view.
- Choose quantity, item name, item level, armor or weapon type, equipment slot, binding, and sell-related columns.
- Switch between General, Selling, and Gear views, with auction prices supplied by Blizzard or Auctionator.
- Quick Sell eligible Auction House items at the best supported live price, with safe vendor-value and currency safeguards.
- Compare equipped gear, stats, equipment types, slots, and downgrades, including supported Forever equipment.
- Open Listview Bag for selected merchants, bank, auction, mail, bag, or trade interactions.
- Filter by binding, category, flag, or configurable Essentials items.
- Protect items from conflicting automatic actions and clear, Always, and Once item flags.
- Deposit Bank-flagged items manually or automatically and split partial stack quantities when possible.
- Mark Junk, Auction, Bank, Mail, or protected items, with remembered Always flags and queued Mail quantities.
- Flags are per character. Existing shared flags and mail queues are cleared on upgrade; reflag protected items before automatic selling. Mail recipients stay profile-wide, with assignments separate per character and profile.
- Show bag capacity, low-space warnings, categories, currencies, and supported consumables in the footer.
- Configure saved mail recipients, nicknames, and queued item batches for efficient sending.

#### Inventory Log
- Record inventory gains and losses, sales, purchases, trades, mail, loot, gathering, quests, and crafting.
- Search entries and filter actions, bindings, categories, and visible item history.
- Save history per character and configure retained entry count, recording actions, and mail sender or recipient details.
- Work alongside Blizzard's bags and provide a native-styled, optionally cleaned-up transaction ledger.

### Info Display
- Enable the Guildie, Friends, and Players Online lists on supported Retail and WoW Forever clients.

#### Character Sheet
- Show gear stats, item levels, quality and upgrade-track colors, upgrade progress, watermarks, secondary stats, enchants, gems, and alerts.

#### Weeklies
- Track Delve Gilded Stash, Trovehunter's Bounty, Companion and Renown progress, Coffer Keys, shards, Undercoin, and mana crystals.
- Open detailed Delve progress from a native-style objective-tracker context menu.

#### Guildie List
- List online guild members, zones, ranks, factions, instances, and in-group status in a movable window.
- Use Blizzard-style tooltips and context actions for Invite, Whisper, and View Houses.
- Sort, resize, fit to content, collapse, lock, hide interaction, or toggle the window from the minimap.

#### Friends List
- List online friends, locations, or other Blizzard game activity with native-style tooltips and context actions.
- Filter favorites, WoW players, game versions, and character friends.
- Show game, faction, instance, and in-group icons, then sort and configure the window like the Guildie List.

#### Players Online
- Combine Friends and Guildie lists in a stacked, independently collapsible window.
- Arrange list sections, configure each list independently, and control its lock or click-through state.

### Reminders
Available on Retail with a master switch and per-feature settings.

#### Talent Loadouts
- Choose loadouts for questing, delves, raids, dungeons, PvP, and individual Mythic+ dungeons.
- Prompt before content transitions and wait for combat to end before switching.
- Configure Midnight Season 2 raid-boss loadouts and default raid behavior.

#### Consumable Buff Reminders
- Show clickable icons for missing food, flasks, weapon oils, and augment runes.
- Coalesce aura checks out of combat and follow actual buff applications; hide reminders and stop checks entirely during combat.
- Warn before relevant buffs expire during Mythic+ keys or raid encounters.
- Restrict reminders to Mythic content, position them in Edit Mode, and scale them in-place.

### Mouse Ring
- Add a ring around the cursor with adjustable scale, opacity, and color, optionally only in combat.

### Windows
- Move Blizzard achievement, loot, and mount popups in Edit Mode.
- Change Zone Map scale and toggle Movable or Scalable Windows by keybinding.

#### Movable and Scalable Windows
- Drag native Blizzard panels by their title bars and choose whether positions persist for a session or permanently.
- Scale windows by scrolling over the title bar, with optional modifiers and configurable scale memory.

### Dialog
- Automatically accept and complete quests or select a lone NPC dialog option.
- Restrict dialog automation to Mythic runs or recognized service NPCs.
- Bind numbered quest and dialog choices and use Spacebar for supported quest actions.
- Add an Extra Action Button for quest items and control dialog automation from the minimap or keybindings.

### Combat
- Generate an Assist Tank macro and keybinding that can assist the tank, a friendly target, or the Hunter or Warlock pet.
- Optionally mark your target with a skull when you are the assigned tank.

### Nameplates
- Raise enemy casting nameplates above overlapping nameplates so their cast bars remain visible.

### Self Vendor
- Listen for consumable requests in party, raid, instance, say, and whisper chat.
- Match flask and oil recommendations to the requester and optionally accept requests only from guild members.
- Queue and split trades safely, offering prioritized items to players who initiate a trade.
- Configure vending modes with `/slack vend <mode>` and control combat-safe behavior.

## Slash Commands

| Command | Action |
| :--- | :--- |
| `/slack` | Toggle the configuration panel. |
| `/slack help` | List available slash commands. |
| `/slack bugs` | Open the internal error log and report tool. |
| `/slack debug` | Toggle verbose debug logging. |
| `/slack reset` | Prompt to reset the active profile. |
| `/slack wipoff` | Disable all experimental modules. |
| `/slack vend <mode>` | Set Self Vendor's trade response mode. |

## Contact

Report bugs through the [GitHub issue tracker](https://github.com/Slackwise/SlackHacks/issues/new?labels=bug). Please do not report UI issues when using Ellesmere UI or another redesign that replaces Blizzard's native interface.

You can also reach `@Slackwise` on Discord.
