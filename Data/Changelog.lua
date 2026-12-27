-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Data/Changelog.lua
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS

OM.Changelog = {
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
