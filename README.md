<p align="center">
  <img src="WSMap.png" alt="WSMap Icon" width="128" height="128" />
</p>

<h1 align="center">WSMap</h1>

<p align="center">
  A zero-asset, seamless <strong>Planet Nexus</strong> world map addon for <strong>WildStar</strong> (<code>APIVersion 16</code>), inspired by OpenMap.
</p>

<p align="center">
  <a href="https://github.com/HockPacka/WSMap/releases"><img alt="Version" src="https://img.shields.io/badge/version-1.3.0-00c8ff" /></a>
  <a href="LICENSE"><img alt="License" src="https://img.shields.io/badge/license-MIT-52ff9b" /></a>
  <img alt="WildStar API" src="https://img.shields.io/badge/WildStar%20API-16-ffd166" />
  <img alt="Assets" src="https://img.shields.io/badge/NCSoft%20assets-0%20bytes-ff6b81" />
</p>

---

## Features

- **Seamless Planet Nexus World Map**: Olyssia, Isigrol, Alizar, Arcterra, Halon Ring, Farside, and the Eternity Islands stitched onto a single continuous canvas (`4680 × 2480`) with smooth cursor-centered zoom (up to `56×` / `80×` max) and drag panning.
- **Zero-Asset Architecture**: Contains **0 bytes of extracted NCSoft / Carbine textures**. All `2048×2048` zone maps, `477+` interior/instance maps, and native `BK3:` / `IconSprites:` / `CRB_*` UI widgets load straight from the player's own WildStar client at runtime.
- **Exact Flat-Top Hex Alignment**: Verified across all 18 major outdoor zones (`0.0–3.2 px` max DXT rounding on `2048×2048`) and interior POI maps so roads, POIs, quests, caves, and the player arrow align 1:1 with the MiniMap.
- **Zero-Black-Box Strip Masking**:
  - **1,672** outdoor zone hex strips (`Data/HexStrips.lua`) for seamless fade-in over continent cards.
  - **4,681** cave silhouette strips (`Data/CaveStrips.lua`) covering all **257** Planet Nexus caves (merged into a single `OpenMapSprites.xml`).
  - Automatic **`FULL2048`** single-draw switching when zoomed inside a zone (eliminates strip seams & UV drift).
- **Caves, Interiors & Exact Portal Matching**:
  - Inline cave map displays auto-appear when walking inside a cave, or can be toggled on/off outside from the right-edge **Caves & Interiors** rail button.
  - **166 / 257** cave entrances snapped to exact doors/teleporters/exits (`PathExplorerDoorEntrance`, `WorldZone`, server portal entities).
  - **11** major Dungeon/Raid/Shiphand portals snapped 1:1 to real world portal entities (fixing up to `4.25 km` error), plus internal `MapZonePOI` markers inside `InteriorOverlay`.
- **Smart Quest & Objective Tracking**:
  - Live **Quest Objectives** with pulsing cyan/gold halos, quest tracker numbering (`(1)`, `(2)`), green `?` turn-ins, and a **3,481-quest CSV coordinate fallback** (`Data/QuestObjectives.lua`).
  - Live **Player Path Missions** (Explorer / Settler / Scientist / Soldier) and **Public / Live Events (116)**.
  - **Quest Giver Catalog (1,064 NPCs)** with per-character filtering: hides **Completed**, **Accepted**, and **Achieved** quests (persisted in `CharDB`), checks **`preq_quest`** chains & exclusions, hides **high-level quests** (auto-shows on level-up!), and lists only remaining quests with `[Daily]` / `[Group]` tags.
- **Live ID-Synced Collectibles & Progress Drawer**:
  - Bottom-right expandable **Progress** panel with **Datacubes** (`657/877` by `nDatacubeId`), **Journals**, **Tales (Chronicles)**, **Challenges** (`407/407` by `Challenge.ID`), **Flight Masters**, **Path Nodes**, **World Bosses**, **Events**, **Dungeons/Raids**, **Explored Zones**, and **Achievement Points (AP)**.
  - Includes **`Show All` / `Open Only`** filter, `Cur. Zone` / `All Zones` scope, and mouse-wheel scrolling.
  - Collected Datacubes auto-hide on the map while remaining checked off (`✓`) inside Progress.
- **Fog of War, Search & Tabbed Settings**:
  - Toggleable Zone Fog (dims/covers unvisited zones with dark tiles while keeping continent backdrop visible).
  - Native 5-tab settings window (`Map Nodes`, `Vendors`, `Settings`, `Appearance`, `More`), mouselook auto-release, ZoneMap (`M`) override, **Find Me & Follow Player** mode, and working Windowed/Max geometry restore.
- **Custom Map & Submodule API**: Extensible via `OpenMapAPI` (`RegisterContinent`, `RegisterZone`, `RegisterInstance`, `RegisterModule`).
- **Performance**: `0.30 ms` static render / `0.00 ms` overlay render (10× bench inside a zone, `45` pixies), 256 px spatial bucket indexes for both World Markers (`3,233`) and Quest Givers (`1,064`), memoized hex colors, precomputed POI/zone coords, and throttled zoom-out relayout.

---

## Installation

1. Download the latest `WSMap_v1.3.0.zip` from [Releases](https://github.com/HockPacka/WSMap/releases) (or clone this repo).
2. Extract the **`WSMap`** folder into:
   ```text
   %APPDATA%\NCSOFT\WildStar\Addons\WSMap
   ```
3. In WildStar, run `/reloadui` (or restart the client).

---

## Slash Commands

| Command | Description |
|---|---|
| `/wsmap` or `/wsm` | Toggle the WSMap window *(also `/openmap` / `/om` aliases)* |
| `/wsmap find` | Center & follow the player |
| `/wsmap world` | Reset view to all of Planet Nexus |
| `/wsmap fog` | Toggle Fog of War (discovered zones only) |
| `/wsmap progress` | Toggle the bottom-right Progress & Nodes drawer |
| `/wsmap nearest <type>` | Waypoint to nearest `amp`, `bank`, `ah`, `armor`, `weapon`, `vendor`, `mail`, `craft`, `dye`, `bind`, `mount`, `datacube`, `boss`, `taxi`, or `dungeon` |
| `/wsmap share` | Copy your current position as a shareable waypoint command |
| `/wsmap wp <contId> <x> <z>` | Jump to & set GPS waypoint at shared coordinates |
| `/wsmap debug` / `/wsmap qdebug` | Toggle Engine/MiniMap vs WSMap debug overlay / quest filter diagnostics |
| `/wsmap bench` | Run 10× render & overlay micro-benchmark |
| `/wsmap about` / `/wsmap news` | Open About, Credits & Licenses / Changelog |

---

## Repository Structure

- `Core.lua` — Namespace, defaults, color cache, `OM.Sync` live ID-sync layer
- `Stitch.lua` — Seamless canvas engine, hex strips, `FULL2048` mode, cave displays, pulsing quest overlay
- `WorldMap.lua` — Viewport, zoom/pan, spatial marker pool, live cave detection
- `Quests.lua` — Live quests, `GetMapRegions()` + CSV fallback, Path missions, Public Events
- `Dungeons.lua` — `2048×2048` interior viewer with floors/wings, live player arrow & internal POIs
- `Progress.lua` — Bottom-right collectibles, Lore (Journals/Tales), Challenges, AP & node locator
- `Panel.lua` / `OpenMap.xml` — Quick menu, 5-tab settings window, right-edge Icon-Rail, Progress UI
- `Modules/` — `Caves.lua`, `Events.lua`, `QuestCatalog.lua`
- `Data/` — Pure numeric coordinates, strip masks & short localized metadata (**0 bytes textures**)
- `Media/` — Only author-created procedural helper TGAs and `WSMapIcon.tga`
- `Examples/CustomMapTemplate/` — Example template for custom maps via `OpenMapAPI`

---

## Licenses & Credits

- **WSMap**: MIT License — `Copyright (c) 2026 AgeofHockA` — see [LICENSE](LICENSE).
- **OpenMap (Design & Feature Inspiration)**: MIT License — `Copyright (c) 2026 OpenMap contributors` — full license text in [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt) and in-game under `/wsmap about`.
- **WildStar Notice**: Contains **no** extracted NCSoft / Carbine Studios textures — see [NOTICE.md](NOTICE.md).
