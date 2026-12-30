-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Data/Changelog.lua
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS

OM.Changelog = {
    {
        version = "1.3.2-beta",
        date = "2026-12-30",
        title = "Waypoint Removal Fix & Journal Card Artwork",
        notes = {
            "Added contextual Clear Waypoint button (shown only while a waypoint is active) above Raids/Dungeons.",
            "Right-clicking the green waypoint crosshair or its offscreen edge arrow now directly clears the waypoint.",
            "Toggle support for clicking an already active pin/Progress entry again, plus guarded GameLib.SetNavPoint to the current continent and protected distance calculation against missing continent data.",
            "Embedded 12 direct OM_Card_* artwork sprites into OpenMapSprites.xml so all Dungeon, Raid, and World Boss cards render reliably instead of showing black placeholders.",
        },
    },
    {
        version = "1.3.1-beta",
        date = "2026-12-30",
        title = "Unified Journals, Normal/Veteran/Prime Loot, Quest Areas & All 4 Paths",
        notes = {
            "Raids & Dungeons Journal (1080x610): all 7 Dungeons, 4 Raids & 7 World Bosses with real artwork, 3D boss models (Target auto-fit), live item tooltips, search bar, and 1,827 verified drops.",
            "Authentic difficulty & group size split: Dungeons (5-man) split into All / Normal / Veteran / Prime with separate kill tracking; Raids (20-man) adapt per instance (GA/DS Base vs High Tier; Y-83/RMT Normal vs Hardmode).",
            "Expanded Normal-mode Dungeon pools (strict per-instance itemSourceId matching, raised pool cap to 350) and full Redmoon Terror i135/i140 class sets.",
            "Zone Progress & Collectibles Journal (1080x610): stretched zone rows with 10 clickable feature icon columns (Quests, Datacubes, Journals, Tales, Challenges, Flight Masters, Path Missions, World Bosses, Events, Instances) + live search.",
            "All 4 Player Paths added (925 PathMission entries: Soldier, Settler, Scientist, Explorer) with live completion sync.",
            "Active waypoint stays highlighted in green inside Progress without closing the window on click.",
            "Prequests & Attunements upgraded to the full 1080x610 tabbed Journal with Boss Loot jump links and Open Only filter.",
            "Quest Objective area outlines (real reg.tRegions polygons + clustered circles/convex hulls) and fixed 12 Hz overlay flickering.",
            "Topmost PlayerLayer strictly above markers: clearer white arrow (no static circle), thin compact Find Me radar ping, and offscreen YOU edge arrow.",
            "Fixed Datacubes/Tales/Journals auto-hide across all DatacubeLib APIs, Comms blue exclamation marks, Prerequisite.csv locked chains, and ZoneTotals duplicate keys.",
        },
    },
    {
        version = "1.2.0",
        date = "2026-12-27",
        title = "World Markers, Submodules, Fog of War & Custom Maps",
        notes = {
            "Non-overlapping Planet Nexus continent layout (4680x2480) + 1,672 zero-black-box hex-strip zoom masks.",
            "3,233 real WildStar world markers (Datacubes, Armor/Weapon/Mount/Housing/Special Vendors, AMP Reset, Bank, AH/CX, Mail, Craft/Rune Stations, Dye, Bind Points, Challenges, Quest Hubs, World Bosses).",
            "Live DatacubeLib collected-state tracking (auto-checkmark or hide collected Datacubes).",
            "Zone Fog of War toggle (shows only discovered zones when enabled).",
            "Pluggable Submodule system + OpenMapAPI.RegisterModule & built-in Events (116) and Quest Givers (1,064) submodules.",
            "Custom Map API (RegisterContinent/Zone/Instance/CustomMap) + automatic client discovery + CustomMapTemplate example.",
            "Universal search across ALL 5,400+ markers/events/quest givers + /openmap nearest <type> command.",
        },
    },
    {
        version = "1.1.0",
        date = "2026-12-27",
        title = "Full Feature Parity Update (Phases 1-4)",
        notes = {
            "Dedicated OverlayLayer for zero-cost waypoint pulse, edge arrow, hover highlight & player arrow.",
            "Pixel-aligned Original Holo Continent Art via silhouette correlation for seamless Blend transitions.",
            "Expanded instance database: 30 Dungeons, Raids, Adventures, Shiphands & Battlegrounds with floor picker side panel.",
            "Intercontinental Shuttle & Portal routes (Routes.lua) with animated dotted lines and click-to-jump.",
            "Live Townsfolk scanner & cache (Townsfolk.lua): vendors, bank/AH/mail, bind points, gathering nodes & rares.",
            "46 Nemesis Region overlays from MapZoneNemesisRegion.csv.",
            "Fog of War / Unexplored zone mode (Show / Dim / Hide) tracking visited zones per character.",
            "Pin List Manager panel, direct Right-Click pin deletion, Quill nib sizes, and iconsFrom/labelScale sliders.",
            "Enhanced Friends & Guild zone badges + /openmap bench performance benchmark.",
        },
    },
    {
        version = "1.0.0",
        date = "2026-12-27",
        title = "Initial Release — Seamless Planet Nexus",
        notes = {
            "One continuous, seamless world map stitching Olyssia, Isigrol, Alizar, Arcterra, Halon Ring, Farside, and Eternity Islands.",
            "Smooth cursor-centered wheel zooming from whole-planet overview down to full native 2048x2048 zone detail.",
            "Built-in Ingame / Original / Blend art modes, authentic WildStar BK3 UI & native map symbols.",
            "Mouselook release while OpenMap is open, M-key & ZoneMap override, automatic dungeon/interior priority.",
        },
    },
}
