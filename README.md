# ShikiUI

**A complete interface suite for WoW 1.12 (Turtle WoW / OctoWoW), built from scratch** — with its Codex and quest tools, in a single folder.

English · [Français](README.fr.md)

ShikiUI is **one addon in one folder**. Since version 1.4.0 it also contains the data behind the **Codex** (dungeon loot, sets, reputations, quests, monsters)
and the **quest tools** (map pins, minimap pins, direction arrow): nothing else to install.
Native French and English (works with a French or an English client), themed styles, Simple/Expert menu, raid mode.
Quality of life: quest guide for your level and zone (`/sui guide`), loot source on item tooltips, flight timer, profession memory across characters.

> Personal project by Shikiwa (speedy8182), developed with AI assistance.

## What is Shiki?

**ShikiUI** is the interface: one addon that replaces a whole pile of separate ones. Unit frames, action bars, nameplates, bags, chat,
minimap, tooltips, damage meter, boss alerts, auction house, mail… each one is a module you can switch on or off, move and restyle from a single
menu (`/sui`). Everything is written for the 1.12 client, in French and English.

**ShikiCodex** is the game encyclopedia built into ShikiUI — a window (the **Codex** button on the minimap, or `/sui codex`) plus the data behind it.
You look something up, and the Codex shows it *and* puts it on your map:

- *"Where does this item drop?"* — dungeon and raid loot, sets, reputation rewards.
- *"Where do I go for this quest?"* — your quest log with a direction arrow, "!" and "?" pins on the world map and the minimap.
- *"Where do I find this monster?"* — search by name, see its levels and pin its spawn points.
- *"Where is the nearest vendor, mailbox or flight master?"* — place pins for vendors, mailboxes, flight masters, herbs, ore and trainers.

That data is big, so it is stored in `ShikiUI\Codex` as plain text and only built when you open the Codex or a map.

## What is in the folder

| Folder | What it is | Licence |
|---|---|---|
| `ShikiUI` | The interface: menu, modules, quest tracker, Codex window | MIT |
| `ShikiUI/Codex/Data` | Dungeon and raid loot, set pages, reputations, attunements, professions, item names | GPL v2 (derived from Atlas-CFM) |
| `ShikiUI/Codex/Quests` | Quest titles, levels, NPCs, map and minimap pin coordinates | GPL v2 (derived from Atlas-CFM) + MIT (pfQuest) |
| `ShikiUI/Codex/Places` | Useful places: vendors, mailboxes, flight masters, herbs, ore, trainers… | MIT (pfQuest) |
| `ShikiUI/Codex/Mobs` | Monsters: names, levels, map points, who drops what | MIT (pfQuest) |

The files in `ShikiUI/Codex` are **generated data**, never edited by hand. Sources and credits: Atlas-CFM, pfQuest and pfQuest-octo-plus —
see each folder's `NOTICE.txt`.

## Install

**OctoLauncher** — add `https://github.com/ShikawaLePaladin/ShikiUI`. That is all: the Codex is included, and the launcher offers updates.

**Manual** — download [the zip of the `launcher` branch](https://github.com/ShikawaLePaladin/ShikiUI/archive/refs/heads/launcher.zip), extract it, rename the
`ShikiUI-launcher` folder to `ShikiUI` and put it in `Interface\AddOns\`.

Either way, **restart the game completely** after installing or moving to 1.4.0.

**Coming from 1.3 or older?** The `ShikiCodexData`, `ShikiCodexData_Quests`, `ShikiCodexData_Places` and `ShikiCodexData_Mobs` folders are no longer used:
you can delete them. Your settings are kept.

Main command: **`/sui`** (menu, first-run wizard included). Codex: the **Codex** button on the minimap, or `/sui codex`.

## What the Codex gives you

- **Codex window** — search an item, a quest or a monster; browse dungeon and raid loot, sets and reputation rewards.
- **Quest tracker** — your quest log on screen with a small arrow button per quest; the **direction arrow** follows the nearest objective
  (or the quest you pick) and turns into an icon when you are close: sword to fight, "?" to turn in, "!" to pick up, bag to collect.
- **Pins on the world map and the minimap** — objectives, "!" quest givers, "?" turn-ins (gold and pulsing when the quest is complete, white
  while it is still in progress), vendors, mailboxes, flight masters, herbs, ore.
- **Quest-mob markers** — a "!" on nameplates and on the target frame for monsters you need to kill, and a green line in their tooltip.
- **Monster search** — find a monster by name (French or English), see its levels and pin where it lives.

## Screenshots

### The interface

| | |
|---|---|
| ![Menu home](screenshots/ui-menu-home.png) | ![Module list](screenshots/ui-menu-modules.png) |
| *The /sui menu: pick a task, a role and a style* | *Every module on one page: on/off, cost, settings* |
| ![Bags](screenshots/ui-bags.png) | ![Character window](screenshots/ui-character.png) |
| *Bags sorted by category, with search* | *Character window with stats and a role view* |

![Full in-game interface](screenshots/ui-global.png)

### The Codex

| | |
|---|---|
| ![Codex home](screenshots/codex-home.png) | ![Codex monster and quest search](screenshots/codex-search-monsters.png) |
| *The Codex: loot, sets, reputations, quests, monsters* | *Search finds quests and monsters; a click pins them on the map* |
| ![Quest tracker, direction arrow and minimap](screenshots/quest-tracker-arrow-minimap.png) | ![World map with monster and quest pins](screenshots/world-map-monster-pins.png) |
| *Quest tracker, direction arrow and minimap pins* | *World map: monster spawn points, "!" and "?" pins* |

## Main modules (ShikiUI)

| Category | Modules |
|---|---|
| **Units** | Player/target frames, party, 40-man raid, raid marks (quick targeting), nameplates |
| **Combat** | Damage meter, threat, TankTools, cast bar, PowerAuras, click-healing, totems |
| **Utilities** | Bags, auction house (4 tabs), mail, auto-vendor, loot, macros, group finder |
| **Raid** | **Boss alerts (BossMods)** — bars and announcements for vanilla MC / BWL / ZG / AQ / Naxx |
| **Social** | WIM-style whispers, chat (keywords, tabs), PvP, bulletin |
| **Tracking** | Instance lockouts, session gold, automatic specs per profile |
| **World** | Codex, quest tracker, map and minimap pins, minimap button drawer |

Every module can be switched on or off, has its own settings (Simple mode by default, Expert for everything), conditional visibility
(always / combat / group / raid / spec…) and free positioning (`/sui move`).

## Standalone addons (without ShikiUI)

**ShikiPallyPower** (paladin blessings) and **ShikiFinder** (group finder) also exist as separate addons in `standalone/`, for players who do not
use ShikiUI. See [standalone/README.md](standalone/README.md).

## Commands

```
/sui                     main menu
/sui codex               Codex window
/sui quests arrow        test target for the direction arrow
/sui bossmods            raid alerts
/sui marks               raid marks
/sui pp                  raid blessings (paladin)
/sui lfg                 group finder
/sui move                move the interface
/sui help                full help
```

## Development

Tests run offline under Node (Lua 5.0 emulated with fengari): structure, Lua 5.0 lint, translations, styles and the module suites.

```bash
sh tests/run_tests.sh                     # everything
node tools/build_codex_data.js --check    # Codex data up to date with the sources (needs the game's AddOns folder)
node tools/build_mobs.js --check          # same for the monster data
```

- **Core** (`Core`, `Config`, `Theme`, `Mover`, `Visibility`, `Layouts`…): shared services, never touched by modules.
- **Modules** (`Mod_<Name>.lua` + `Locale_<Name>.lua`): isolated, contract-based — see `MODULES.md`.
- **Conventions**: strict Lua 5.0, no hard-coded colours or textures (style tokens), nothing created in combat, positions through the
  layout service, FR/EN translations checked.

`SPEC.md` describes the architecture, `PARITY.md` the parity with reference addons, `MODULES.md` the module contract and the state of each module.

## Licence

The code (`ShikiUI/`, `standalone/`) is MIT — see `LICENSE`. Each data folder in `ShikiUI/Codex/` carries its own `NOTICE.txt` (and `LICENSE` where GPL v2
applies); that data is a separate work and does not change the licence of the UI code.
