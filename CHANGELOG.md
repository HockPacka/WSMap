# Changelog

## v1.3.0 (2026-12-28)
- **Quest Chains & Smart Filtering**: Added `preq_quest0..02`, `questIdExclusionPreq0..2`, `[Daily]` / `[Group]` tags, and per-quest titles to `QuestGivers.lua`; tooltips now list only remaining open quests.
- **Accepted / Achieved / Completed Quest Hiding**: Hides completed, accepted, and achieved quests from the `!` catalog (`Completed` persisted per character in `CharDB`), plus automatic level-up reveal (`preq_level`).
- **Live Quest Objectives & CSV Fallback**: Fixed Lua 5.1 multi-return truncation bug in `Quests.lua`, added `Data/QuestObjectives.lua` (**3,481** quests), pulsing rings, numbered badges, and enlarged objective icons.
- **Live Path Missions & Lore Sync**: Added live Path missions (`Explorer`/`Settler`/`Scientist`/`Soldier`), **Journals** & **Tales (Chronicles)** ID-sync, **Achievement Points (AP)**, and **`Show All` / `Open Only`** filter inside the Progress drawer.
- **Exact Flat-Top Hex Alignment**: Unified `iwx0..iwz1` formula across all **477** zones (`0.0–3.2 px` max DXT rounding on `2048×2048`).
- **Exact Portal Matching**: Snapped **166 / 257** cave entrances to exact doors/teleporters/exits and **11** major Dungeon/Raid/Shiphand portals 1:1 to server portal entities (fixing up to `4.25 km` error); added internal `MapZonePOI` markers inside `InteriorOverlay`.
- **Cave Map Display Control**: Added right-edge `RailBtnCaves` toggle (`showCaveOverlays`); caves auto-show when standing inside and stay hidden outdoors unless toggled on.
- **ID-Based Collectible Sync**: Added `OM.Sync` for Datacubes (`657/877` by `nDatacubeId`) and Challenges (`407/407` by `Challenge.ID`); collected Datacubes auto-hide on the map while remaining checked off (`✓`) in Progress.
- **Performance**: Memoized `OM.HexAlpha`, precomputed zone/POI canvas coords, lowered `FULL2048` threshold to `zoom >= 1.15`, added 256 px spatial buckets for `QuestGivers`, fast zoomed-out boss-only path, stripped sub-3px strips below `zoom < 0.85`, cached marker data tables, and throttled wheel-zoom button relayout (`0.30 ms` static / `0.00 ms` overlay bench).
- **QoL & Cleanup**: Added mouse-wheel scrolling to Progress drawer, `/wsmap share` & `/wsmap wp <contId> <x> <z>`, and removed unused `Sketch.lua`.

## v1.2.0 (2026-12-27)
- Renamed addon to **WSMap** with custom `WSMapIcon.tga` / `WSMap.png`.
- Zero-asset cave silhouette masking (**257/257** caves, **4,681** `OM_C_*` strips merged into single `OpenMapSprites.xml`).
- 5-tab native WildStar Settings window with working mouse-wheel scrolling and removed Quill / Favorites.
- Fixed Windowed/Max restore guard, `BACK` button text, English-only UI, and Find Me follow mode.
- Enhanced `/wsmap debug` readout (`MiniMap` vs `WSMap` vs `ZoneUV`/`CaveUV`).
- Added MIT license, `NOTICE.md`, `THIRD_PARTY_NOTICES.txt`, and in-game Credits/Licenses menu.
