-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Core.lua
-- Shared namespace, defaults, event bus, safe helpers, math, colors, and localization.
-----------------------------------------------------------------------------------------------

require "Window"
require "Apollo"
require "GameLib"
require "Unit"

OpenMapNS = OpenMapNS or {}
local OM = OpenMapNS

OM.Name = "WSMap"
OM.Version = "1.3.0-beta"
OM.SaveVersion = 2

-- Shared addon prototype; all modules attach methods/tables to OM or OM.Addon.
OM.Addon = OM.Addon or {}
OM.Addon.__index = OM.Addon

-- Palette (matches WildStar's sci-fi Eldan/Nexus holographic aesthetic + OpenMap clarity)
OM.Colors = {
    OceanBg      = "ff040c16",
    PanelBg      = "ee081624",
    PanelBorder  = "ff226a8c",
    Accent       = "ff3be0ff",
    AccentSoft   = "883be0ff",
    Gold         = "ffffd166",
    Text         = "ffeaf6ff",
    TextDim      = "ff8eb0c6",
    Good         = "ff52ff9b",
    Warn         = "ffffc857",
    Bad          = "ffff5c6c",
    Exile        = "ff38d6ff",
    Dominion     = "ffff5f45",
    Contested    = "ffc792ff",
    Dungeon      = "ff4fe3a5",
    Raid         = "ffff9f43",
    Adventure    = "ff74b9ff",
}

-- Default account-wide settings
OM.DefaultSettings = {
    -- Map display (mirrors original OpenMap settings adapted for WildStar)
    showZoneArt        = true,
    showZoneLabels     = true,
    showContinentLabels= true,
    showPOIs           = true,
    showDungeons       = true,
    showTaxis          = true,
    showTaxiRoutes     = true,
    hideOtherFaction   = false,       -- hide opposite-faction taxi nodes
    showTransports     = true,        -- intercontinental shuttles, arkships & portals
    showNemesis        = false,       -- Nemesis regions overlay (46 regions)
    foundOnly          = false,       -- only show learned flight masters
    showQuests         = true,
    hideCompletedQuests= true,        -- hide quests completed on this character
    hideHighLevelQuests= true,        -- hide quests above player level (auto-show when eligible)
    showLockedQuests   = true,        -- show prequest-locked quests with lock icon & required quest title
    showCommsQuests    = true,        -- show quests delivered via Communicator (Comms) with comm icon
    showVendors        = false,       -- cached/world general & repair vendors
    showVendorArmor    = true,        -- armor vendors
    showVendorWeapon   = true,        -- weapon vendors
    showVendorTrade    = false,       -- tradeskill & crafting material vendors
    showVendorMount    = true,        -- mount & hoverboard vendors
    showVendorHousing  = false,       -- housing & decor vendors
    showVendorSpecial  = false,       -- elder gem, renown, PvP & Lopp vendors
    showAmpReset       = true,        -- AMP / ability reset & trainers
    showBank           = true,        -- banks & guild banks
    showAuction        = true,        -- auction house & commodities exchange
    showMail           = false,       -- mailboxes
    showCraftStations  = false,       -- crafting & rune engraving stations
    showDyeCostume     = false,       -- dye & costume specialists
    showBindPoints     = false,       -- bind points & transmat terminals
    showCityServices   = false,       -- contract boards, guild registrars & city guides
    showDatacubes      = true,        -- Eldan datacubes (lore)
    showChallenges     = false,       -- zone challenges
    showQuestHubs      = false,       -- quest hubs
    showPathNodes      = false,       -- explorer & settler path nodes
    showWorldBosses    = true,        -- world bosses
    showServices       = false,       -- cached bank, AH, mail, trainers, bind points
    showGatherNodes    = false,       -- cached mining, relic, tree, plant nodes
    showRares          = false,       -- cached rare mobs
    autoInterior       = true,        -- prioritize dungeon/interior maps inside instances
    showCaveOverlays   = false,       -- toggle inline cave/interior map displays outside caves
    showPins           = true,
    showGroup          = true,
    showSketch         = false,
    showPlayerArrow    = true,
    playerArrowOnTop   = true,
    followPlayer       = false,       -- auto-center view on player while moving
    hoverHighlight     = true,        -- subtle glow/highlight on hovered zone
    fogOfWar           = false,       -- true = show ONLY discovered/visited zones
    unexplored         = "show",      -- "show", "dim", "hide"
    showCoords         = true,
    showGrid           = true,
    showFriends        = false,
    -- Look & feel
    artMode            = "terrain",   -- "terrain" (Ingame), "holo" (Original Map Art), "blend" (both)
    brightness         = 1.0,         -- 0.4 .. 1.4
    zoneDetailAlpha    = 1.0,
    continentAlpha     = 1.0,
    labelScale         = 1.0,         -- 0.7 .. 1.6
    iconsFrom          = 0.0,         -- 0.0 = auto, or min zoom threshold for POI/taxi icons
    iconScale          = 1.20,        -- 0.6 .. 2.5
    playerArrowScale   = 1.10,        -- 0.6 .. 2.5
    maxZoom            = 56.0,        -- 2.0 .. 80.0 (2x deeper zoom!)
    moveFade           = true,
    moveFadeAlpha      = 0.45,
    -- Persistent data
    townsfolk          = {},
    -- Behavior
    reopenMode         = "remember",  -- "remember", "player", "world"
    interceptZoneMap   = true,        -- override Carbine's M / ZoneMap by default
    releaseMouseLook   = true,        -- release WildStar Action Combat mouselook while OpenMap is open
    lang               = "auto",      -- "auto", "en", "de"
    -- Window geometry (nil = auto centered)
    winLeft            = nil,
    winTop             = nil,
    winWidth           = 1180,
    winHeight          = 760,
    maximized          = false,
    -- View memory
    lastCx             = 2340.0,
    lastCy             = 1240.0,
    lastZoom           = 0.30,
    -- Last seen news version
    lastNewsVersion    = "",
    -- Persistent data
    pins               = {},
    sketch             = {},
    modules            = { events = true, questgivers = false, caves = true },
    favorites          = { "findme", "pin", "dungeons", "taxis", "quests", "fullscreen" },
}

-- Default per-character settings
OM.DefaultCharSettings = {
    learnedTaxis     = {},
    visitedZones     = {},
    flightTimes      = {},
    completedQuests  = {},
    collectedDcSpots = {},
    defeatedBosses   = {},
    waypoint         = nil,
}

-- Lightweight internal event bus
OM._listeners = OM._listeners or {}

function OM.On(event, fn)
    local list = OM._listeners[event]
    if not list then
        list = {}
        OM._listeners[event] = list
    end
    list[#list + 1] = fn
end

function OM.Fire(event, ...)
    local list = OM._listeners[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok and OM.Addon and OM.Addon.Print then
            OM.Addon:Print("Event error [" .. tostring(event) .. "]: " .. tostring(err))
        end
    end
end

-- Math & formatting helpers
function OM.Clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function OM.Lerp(a, b, t)
    return a + (b - a) * t
end

function OM.Smoothstep(edge0, edge1, x)
    if edge1 == edge0 then return x >= edge1 and 1 or 0 end
    local t = OM.Clamp((x - edge0) / (edge1 - edge0), 0, 1)
    return t * t * (3 - 2 * t)
end

function OM.Round(n)
    return math.floor((n or 0) + 0.5)
end

function OM.CopyTable(src)
    if type(src) ~= "table" then return src end
    local out = {}
    for k, v in pairs(src) do
        out[k] = OM.CopyTable(v)
    end
    return out
end

function OM.MergeDefaults(target, defaults)
    if type(target) ~= "table" then target = {} end
    for k, v in pairs(defaults) do
        if target[k] == nil then
            target[k] = OM.CopyTable(v)
        end
    end
    return target
end

local _hexAlphaCache = {}
function OM.HexAlpha(hexRgb, alpha01)
    local a = math.floor(OM.Clamp(alpha01 or 1, 0, 1) * 255 + 0.5)
    local rgb = hexRgb
    if #rgb == 8 then rgb = string.sub(rgb, 3, 8) end
    local key = rgb .. ":" .. a
    local hit = _hexAlphaCache[key]
    if hit then return hit end
    local out = string.format("%02x%s", a, rgb)
    _hexAlphaCache[key] = out
    return out
end

function OM.MakeColor(r, g, b, a)
    return CColor.new(r or 1, g or 1, b or 1, a == nil and 1 or a)
end

function OM.ColorFromHex(hex)
    if not hex or #hex < 6 then return CColor.new(1, 1, 1, 1) end
    if #hex == 6 then hex = "ff" .. hex end
    local a = (tonumber(string.sub(hex, 1, 2), 16) or 255) / 255
    local r = (tonumber(string.sub(hex, 3, 4), 16) or 255) / 255
    local g = (tonumber(string.sub(hex, 5, 6), 16) or 255) / 255
    local b = (tonumber(string.sub(hex, 7, 8), 16) or 255) / 255
    return CColor.new(r, g, b, a)
end

function OM.FormatCopper(copper)
    copper = math.floor(tonumber(copper) or 0)
    local p = math.floor(copper / 1000000)
    local g = math.floor((copper % 1000000) / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if p > 0 then parts[#parts + 1] = p .. "p" end
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

-- Simple string trim
function OM.Trim(s)
    if not s then return "" end
    return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

-- Localization (English only)
OM._lang = "en"

function OM.DetectLang()
    OM._lang = "en"
    return OM._lang
end

function OM.IsGerman()
    return false
end

function OM.LocName(entry)
    if not entry then return "" end
    return entry.en or entry.nameEn or entry.folder or entry.key or entry.de or entry.nameDe or ""
end

local L_TABLE = {
    en = {
        TITLE = "WSMap — Planet Nexus",
        MENU = "Menu",
        PROGRESS = "Progress",
        SEARCH = "Search zones, dungeons, taxis...",
        FIND_ME = "Find Me",
        DROP_PIN = "Pin",
        QUILL = "Quill",
        FULLSCREEN = "Max",
        RESTORE = "Win",
        BACK_WORLD = "< BACK",
        TAB_MAP = "Map",
        TAB_LOOK = "Look",
        TAB_MORE = "More",
        OPT_ZONES = "Seamless Zone Art",
        OPT_ZONE_LABELS = "Zone Names & Levels",
        OPT_CONT_LABELS = "Continent Names",
        OPT_POIS = "Points of Interest",
        OPT_DUNGEONS = "Dungeons & Raids",
        OPT_TAXIS = "Flight Masters (Taxis)",
        OPT_TAXI_ROUTES = "Taxi Route Lines",
        OPT_QUESTS = "Active Quests & Missions",
        OPT_COMMS_QUESTS = "Comms Quests (Via Communicator)",
        OPT_LOCKED_QUESTS = "Locked Quests (Requires Prequest)",
        OPT_PINS = "Map Pins (Ctrl-Click)",
        OPT_GROUP = "Party & Raid Members",
        OPT_SKETCH = "Quill Drawings",
        OPT_COORDS = "Coordinate Readout",
        OPT_GRID = "Holographic Grid",
        OPT_MOVE_FADE = "Fade While Moving",
        OPT_INTERCEPT_M = "Replace Default ZoneMap",
        OPT_RELEASE_ML = "Release Mouselook While Open",
        OPT_FOUND_ONLY = "Only Learned Taxis",
        OPT_HIDE_OPPOSITE_TAXI = "Hide Opposite-Faction Taxis",
        OPT_AUTO_INTERIOR = "Open dungeon maps in dungeons",
        OPT_TRANSPORTS = "Shuttle & Portal Routes",
        OPT_NEMESIS = "Nemesis Regions",
        OPT_VENDORS = "Vendors & Repair",
        OPT_SERVICES = "Bank, AH, Mail & Bindpoints",
        OPT_GATHER = "Gathering Nodes (Cache)",
        OPT_RARES = "Rare Enemies (Cache)",
        OPT_DATACUBES = "Datacubes (Lore)",
        OPT_VEND_ARMOR = "Armor Vendors",
        OPT_VEND_WEAPON = "Weapon Vendors",
        OPT_VEND_TRADE = "Tradeskill Vendors",
        OPT_VEND_MOUNT = "Mount Vendors",
        OPT_VEND_HOUSE = "Housing Vendors",
        OPT_VEND_SPEC = "Elder / Renown / PvP Vendors",
        OPT_AMP_RESET = "AMP Reset & Trainers",
        OPT_BANK = "Bank & Guild Bank",
        OPT_AUCTION = "Auction House & CX",
        OPT_MAIL = "Mailboxes",
        OPT_CRAFT_ST = "Crafting & Rune Stations",
        OPT_DYE = "Dye & Costume Specialists",
        OPT_BIND = "Bind Points / Transmat",
        OPT_CITY_SVC = "Contracts & Guild Registrar",
        OPT_CHALLENGES = "Challenges",
        OPT_QUEST_HUBS = "Quest Hubs",
        OPT_PATH_NODES = "Path Nodes (Explorer/Settler)",
        OPT_WORLDBOSS = "World Bosses",
        OPT_PLAYER_ARROW = "Show Player Arrow",
        OPT_ARROW_TOP = "Player Arrow on Top",
        OPT_FOLLOW = "Follow Player Mode",
        OPT_HOVER_HL = "Hover Zone Highlight",
        SL_BRIGHT = "Map Brightness",
        SL_ZONE_ALPHA = "Zone Detail Opacity",
        SL_CONT_ALPHA = "Continent Opacity",
        SL_ICON_SCALE = "Icon Scale",
        SL_LABEL_SCALE = "Label Scale",
        SL_ICONS_FROM = "Icons Min Zoom",
        SL_ARROW_SCALE = "Player Arrow Scale",
        SL_MAX_ZOOM = "Max Zoom",
        SL_MOVE_FADE = "Move Fade Opacity",
        ACT_CLASSIC = "Open Classic ZoneMap",
        ACT_ALL_SETTINGS = "All Settings...",
        ACT_SAT_VIEW = "Satellite View",
        OPT_FOG = "Zone Fog (Discovered Only)",
        FOG_ON = "Zone Fog: ON (discovered zones only)",
        FOG_OFF = "Zone Fog: OFF",
        ACT_ZONE_ART = "Zone Art",
        ACT_BACK_QUICK = "< Quick Menu",
        RAIL_COLLAPSE = "Fold Rail",
        ACT_PINS_LIST = "Manage Map Pins",
        ACT_CLEAR_CACHE = "Clear Service/Node Cache",
        ACT_UNEXPLORED = "Unexplored Zones: ",
        UNEXP_show = "Show",
        UNEXP_dim = "Dim",
        UNEXP_hide = "Hide",
        ACT_REOPEN = "Reopen View: ",
        ACT_LANG = "Language: ",
        ACT_RESET_OPTS = "Reset Settings",
        REOPEN_remember = "Remember",
        REOPEN_player = "Player",
        REOPEN_world = "Whole World",
        OPT_FRIENDS = "Share Loc w/ Friends",
        ART_TERRAIN = "Ingame",
        ART_HOLO = "Original",
        ART_BLEND = "Blend",
        OPT_ART_TERRAIN = "Use Ingame Terrain Art",
        OPT_ART_HOLO = "Use Original Holo Art",
        OPT_ART_BLEND = "Blend Original -> Terrain",
        ACT_REPORT = "Report Code",
        ACT_NEWS = "What's New",
        ACT_ABOUT = "About / Credits & Licenses",
        ACT_CLEAR_WP = "Clear Waypoint",
        ACT_CLEAR_SKETCH = "Clear Drawings",
        ACT_UNDO_SKETCH = "Undo Stroke",
        ACT_EXPORT_PINS = "Export Pins",
        ACT_RESET_VIEW = "Whole World",
        PIN_TITLE = "Map Pin",
        PIN_SAVE = "Save",
        PIN_DELETE = "Delete",
        PIN_FOLLOW = "Waypoint",
        PIN_SHARE = "Share",
        LVL = "Lvl",
        PLAYER = "Player",
        CURSOR = "Cursor",
        HINT = "Wheel: Zoom | Drag: Pan | Ctrl+Click: Pin | Mid-Click: Find Me | Right-Click: Zoom Out",
        TAXI_PICK = "Click a 2nd taxi node for route & cost.",
        TAXI_NO_ROUTE = "No connected taxi route found.",
        TAXI_ROUTE_FMT = "Route: %d stops | %s | ~%ds",
        QUILL_ACTIVE = "Quill ON — Drag on map to draw. Click Quill again to finish.",
        INTERIOR_HINT = "Interior Map — Right-Click or press Back to return to Planet Nexus.",
    },
    -- Also support dedicated localized group headers
    de = {
        TITLE = "WSMap — Planet Nexus",
        MENU = "Menü",
        PROGRESS = "Fortschritt",
        SEARCH = "Suche Zonen, Dungeons, Taxis...",
        FIND_ME = "Finde mich",
        DROP_PIN = "Pin",
        QUILL = "Stift",
        FULLSCREEN = "Voll",
        RESTORE = "Fenster",
        BACK_WORLD = "< BACK",
        TAB_MAP = "Karte",
        TAB_LOOK = "Optik",
        TAB_MORE = "Mehr",
        OPT_ZONES = "Nahtlose Zonenkarten",
        OPT_ZONE_LABELS = "Zonennamen & Level",
        OPT_CONT_LABELS = "Kontinentnamen",
        OPT_POIS = "Sehenswürdigkeiten (POIs)",
        OPT_DUNGEONS = "Dungeons & Raids",
        OPT_TAXIS = "Flugmeister (Taxis)",
        OPT_TAXI_ROUTES = "Taxirouten-Linien",
        OPT_QUESTS = "Aktive Quests & Missionen",
        OPT_COMMS_QUESTS = "Comms-Quests (Kommunikator)",
        OPT_LOCKED_QUESTS = "Gesperrte Quests (Vorquest)",
        OPT_PINS = "Karten-Pins (Strg+Klick)",
        OPT_GROUP = "Gruppen- & Raidmitglieder",
        OPT_SKETCH = "Zeichnungen (Stift)",
        OPT_COORDS = "Koordinaten-Anzeige",
        OPT_GRID = "Hologramm-Raster",
        OPT_MOVE_FADE = "Beim Laufen ausblenden",
        OPT_INTERCEPT_M = "Standard-Zonenkarte ersetzen",
        OPT_RELEASE_ML = "Mouselook bei offener Karte lösen",
        OPT_FOUND_ONLY = "Nur entdeckte Taxis",
        OPT_HIDE_OPPOSITE_TAXI = "Gegnerische Taxis ausblenden",
        OPT_AUTO_INTERIOR = "Dungeonkarten in Dungeons öffnen",
        OPT_TRANSPORTS = "Shuttle- & Portalrouten",
        OPT_NEMESIS = "Nemesis-Regionen",
        OPT_VENDORS = "Allgemeine Händler & Reparatur",
        OPT_SERVICES = "Bank, AH, Post & Bindpunkte",
        OPT_GATHER = "Sammelpunkte (Cache)",
        OPT_RARES = "Seltene Gegner (Cache)",
        OPT_DATACUBES = "Datacubes (Datenwürfel)",
        OPT_VEND_ARMOR = "Rüstungsverkäufer",
        OPT_VEND_WEAPON = "Waffenverkäufer",
        OPT_VEND_TRADE = "Handwerks- & Materialhändler",
        OPT_VEND_MOUNT = "Reittier-Händler",
        OPT_VEND_HOUSE = "Housing-Händler",
        OPT_VEND_SPEC = "Elder-Gem / Ruhm / PvP-Händler",
        OPT_AMP_RESET = "AMP-Reset & Trainer",
        OPT_BANK = "Bank & Gildenbank",
        OPT_AUCTION = "Auktionshaus & Warenbörse (CX)",
        OPT_MAIL = "Briefkästen",
        OPT_CRAFT_ST = "Handwerks- & Runenstationen",
        OPT_DYE = "Farben & Kostüme (Wardrobe)",
        OPT_BIND = "Bindepunkte / Transmat",
        OPT_CITY_SVC = "Verträge & Gildenregister",
        OPT_CHALLENGES = "Herausforderungen (Challenges)",
        OPT_QUEST_HUBS = "Quest-Knotenpunkte",
        OPT_PATH_NODES = "Pfad-Ziele (Entdecker/Siedler)",
        OPT_WORLDBOSS = "Weltbosse",
        OPT_PLAYER_ARROW = "Spielerpfeil anzeigen",
        OPT_ARROW_TOP = "Spielerpfeil immer oben",
        OPT_FOLLOW = "Spieler folgen (Auto-Pan)",
        OPT_HOVER_HL = "Zone bei Hover hervorheben",
        SL_BRIGHT = "Karten-Helligkeit",
        SL_ZONE_ALPHA = "Zonen-Deckkraft",
        SL_CONT_ALPHA = "Kontinent-Deckkraft",
        SL_ICON_SCALE = "Symbol-Größe",
        SL_LABEL_SCALE = "Beschriftungs-Größe",
        SL_ICONS_FROM = "Icons ab Zoom",
        SL_ARROW_SCALE = "Spielerpfeil-Größe",
        SL_MAX_ZOOM = "Maximaler Zoom",
        SL_MOVE_FADE = "Transparenz beim Laufen",
        ACT_CLASSIC = "Klassische ZoneMap öffnen",
        ACT_ALL_SETTINGS = "Alle Einstellungen...",
        ACT_SAT_VIEW = "Satellitenansicht",
        OPT_FOG = "Gebiets-Nebel (nur Entdeckte)",
        FOG_ON = "Gebiets-Nebel: AN (nur entdeckte Gebiete)",
        FOG_OFF = "Gebiets-Nebel: AUS",
        ACT_ZONE_ART = "Gebiets-Grafik",
        ACT_BACK_QUICK = "< Schnellmenü",
        RAIL_COLLAPSE = "Leiste einklappen",
        ACT_PINS_LIST = "Karten-Pins verwalten",
        ACT_CLEAR_CACHE = "Service-/Node-Cache leeren",
        ACT_UNEXPLORED = "Unerkundete Zonen: ",
        UNEXP_show = "Zeigen",
        UNEXP_dim = "Abdunkeln",
        UNEXP_hide = "Ausblenden",
        ACT_REOPEN = "Beim Öffnen: ",
        ACT_LANG = "Sprache: ",
        ACT_RESET_OPTS = "Einstellungen zurücksetzen",
        REOPEN_remember = "Letzte Ansicht",
        REOPEN_player = "Auf Spieler",
        REOPEN_world = "Ganze Welt",
        OPT_FRIENDS = "Position mit Freunden teilen",
        ART_TERRAIN = "Ingame",
        ART_HOLO = "Original",
        ART_BLEND = "Blend",
        OPT_ART_TERRAIN = "Ingame-Geländegrafik (2048px)",
        OPT_ART_HOLO = "Originale Holo-Kartenkunst",
        OPT_ART_BLEND = "Original -> Ingame überblenden",
        ACT_REPORT = "Report-Code",
        ACT_NEWS = "Was ist neu",
        ACT_ABOUT = "Über / Credits & Lizenzen",
        ACT_CLEAR_WP = "Wegpunkt löschen",
        ACT_CLEAR_SKETCH = "Zeichnungen löschen",
        ACT_UNDO_SKETCH = "Rückgängig",
        ACT_EXPORT_PINS = "Pins exportieren",
        ACT_RESET_VIEW = "Ganze Welt",
        PIN_TITLE = "Karten-Pin",
        PIN_SAVE = "Speichern",
        PIN_DELETE = "Löschen",
        PIN_FOLLOW = "Wegpunkt",
        PIN_SHARE = "Teilen",
        LVL = "St.",
        PLAYER = "Spieler",
        CURSOR = "Cursor",
        HINT = "Rad: Zoom | Ziehen: Verschieben | Strg+Klick: Pin | Mittelklick: Finde mich | Rechtsklick: Rauszoomen",
        TAXI_PICK = "2. Taxiknoten anklicken für Route & Kosten.",
        TAXI_NO_ROUTE = "Keine verbundene Taxiroute gefunden.",
        TAXI_ROUTE_FMT = "Route: %d Stopps | %s | ~%ds",
        QUILL_ACTIVE = "Stift AN — Auf Karte ziehen zum Zeichnen. Nochmal klicken zum Beenden.",
        INTERIOR_HINT = "Innenkarte — Rechtsklick oder Zurück für Planet Nexus.",
    },
}

function OM.L(key)
    local t = L_TABLE[OM._lang] or L_TABLE.en
    return t[key] or L_TABLE.en[key] or key
end

-- Level color (WoW/OpenMap style relative to player level)
function OM.LevelColor(minL, maxL)
    if not minL or minL <= 0 then return OM.Colors.TextDim end
    local pl = 1
    local p = GameLib.GetPlayerUnit()
    if p then pl = p:GetLevel() or 1 end
    local ref = maxL and maxL > 0 and maxL or minL
    local diff = minL - pl
    if diff >= 5 then return "ffff4d4d" end       -- red
    if diff >= 3 then return "ffff944d" end       -- orange
    if diff >= -2 or (pl >= minL and pl <= ref) then return "ffffdf4d" end -- yellow / current
    if (pl - ref) <= 6 then return "ff5cff7a" end -- green
    return "ff94a8b8"                             -- gray
end

-- Shared live ID-based sync cache (Datacubes, Tales, Journals/Books, Challenges, Quests) — zero redundant polling!
OM.Sync = {
    _dcIds = nil,
    _dcTitles = nil,
    _dcProg = nil,
    _dcTs = -999,
    _clgIds = nil,
    _clgTs = -999,
}

local function NormLoreTitle(s)
    if not s or s == "" then return nil end
    local t = string.lower(tostring(s))
    t = string.gsub(t, "^tales:%s*", "")
    t = string.gsub(t, "^datacube entry:%s*", "")
    t = string.gsub(t, "^journal:%s*", "")
    t = string.gsub(t, "^geschichten:%s*", "")
    t = string.gsub(t, "^geschichte:%s*", "")
    t = string.gsub(t, "^datenw..rfel%-eintrag:%s*", "")
    t = string.gsub(t, "^%s+", "")
    t = string.gsub(t, "%s+$", "")
    if t == "" then return nil end
    return t
end
OM.Sync.NormLoreTitle = NormLoreTitle

function OM.Sync.DcSpotKey(cont, x, z)
    return string.format("%d|%d|%d", cont or 0, math.floor((x or 0) + 0.5), math.floor((z or 0) + 0.5))
end

function OM.Sync.RecordNearbyDatacubeSpot()
    if not OM.CharDB or not OM.Data or not OM.Data.WorldMarkers then return end
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if not pl and OM.Nav and OM.Nav.UpdatePlayer then
        pcall(function() pl = OM.Nav.UpdatePlayer() end)
    end
    if not pl or not pl.cont or not pl.x or not pl.y then return end
    local pCont, px, pz = pl.cont.id, pl.x, pl.y
    local bestDist, bestM = 35 * 35, nil
    for i = 1, #OM.Data.WorldMarkers do
        local m = OM.Data.WorldMarkers[i]
        if m[1] == "datacube" and m[2] == pCont then
            local dx, dz = m[3] - px, m[4] - pz
            local d2 = dx * dx + dz * dz
            if d2 < bestDist then
                bestDist = d2
                bestM = m
            end
        end
    end
    if bestM then
        OM.CharDB.collectedDcSpots = OM.CharDB.collectedDcSpots or {}
        OM.CharDB.collectedDcSpots[OM.Sync.DcSpotKey(bestM[2], bestM[3], bestM[4])] = true
    end
end

function OM.Sync.Invalidate()
    OM.Sync._dcTs = -999
    OM.Sync._clgTs = -999
    OM.Sync._pmTs = -999
    if OM.QuestCatalog and OM.QuestCatalog.Invalidate then
        OM.QuestCatalog.Invalidate()
    end
end

function OM.Sync.GetDatacubes()
    local now = os.clock() or 0
    if OM.Sync._dcIds and (now - OM.Sync._dcTs) < 12.0 then
        return OM.Sync._dcIds, OM.Sync._dcTitles, OM.Sync._dcProg
    end
    OM.Sync._dcTs = now
    local byId, byTitle, prog = {}, {}, {}

    local function RecordDone(dc)
        if not dc then return end
        local id = dc.nDatacubeId or dc.id
        local done = (dc.bIsComplete == true)
        if id and id > 0 and dc.nNumTotal and dc.nNumTotal > 1 then
            prog[id] = { done = dc.nNumCompleted or 0, total = dc.nNumTotal }
            if (dc.nNumCompleted or 0) >= dc.nNumTotal then
                done = true
            end
        end
        if done then
            if dc.nDatacubeId and dc.nDatacubeId > 0 then byId[dc.nDatacubeId] = true end
            if dc.id and dc.id > 0 then byId[dc.id] = true end
            local nt = NormLoreTitle(dc.strTitle)
            if nt then byTitle[nt] = true end
        end
    end

    pcall(function()
        if not DatacubeLib then return end
        -- 1. Standalone Datacubes
        if DatacubeLib.GetZonesWithDatacubes and DatacubeLib.GetDatacubesForZone then
            for _, zi in pairs(DatacubeLib.GetZonesWithDatacubes() or {}) do
                local zid = zi and (zi.nZoneId or zi.id)
                if zid then
                    for _, dc in pairs(DatacubeLib.GetDatacubesForZone(zid) or {}) do
                        RecordDone(dc)
                    end
                end
            end
        end
        -- 2. Tales / Chronicles (multi-part collections like "TALES: Rise of the Vigilant Star")
        if DatacubeLib.GetZonesWithTales and DatacubeLib.GetTalesForZone then
            for _, zi in pairs(DatacubeLib.GetZonesWithTales() or {}) do
                local zid = zi and (zi.nZoneId or zi.id)
                if zid then
                    for _, dc in pairs(DatacubeLib.GetTalesForZone(zid) or {}) do
                        RecordDone(dc)
                    end
                end
            end
        end
        -- 3. Journals / Books + individual pages inside each volume
        if DatacubeLib.GetZonesWithJournals and DatacubeLib.GetJournalsForZone then
            for _, zi in pairs(DatacubeLib.GetZonesWithJournals() or {}) do
                local zid = zi and (zi.nZoneId or zi.id)
                if zid then
                    for _, vol in pairs(DatacubeLib.GetJournalsForZone(zid) or {}) do
                        RecordDone(vol)
                        local vid = vol and (vol.nDatacubeId or vol.id)
                        if vid and vid > 0 and DatacubeLib.GetDatacubesForVolume then
                            for _, page in pairs(DatacubeLib.GetDatacubesForVolume(vid) or {}) do
                                RecordDone(page)
                            end
                        end
                    end
                end
            end
        end
    end)

    OM.Sync._dcIds = byId
    OM.Sync._dcTitles = byTitle
    OM.Sync._dcProg = prog
    return byId, byTitle, prog
end

function OM.Sync.IsDatacubeDone(refId, titleEn, titleDe)
    local byId, byTitle = OM.Sync.GetDatacubes()
    if refId and refId > 0 and byId[refId] then
        return true
    end
    local ne = NormLoreTitle(titleEn)
    if ne and byTitle[ne] then return true end
    local nd = NormLoreTitle(titleDe)
    if nd and byTitle[nd] then return true end
    return false
end

function OM.Sync.GetChallenges()
    local now = os.clock() or 0
    if OM.Sync._clgIds and (now - OM.Sync._clgTs) < 10.0 then
        return OM.Sync._clgIds
    end
    OM.Sync._clgTs = now
    local done = {}
    pcall(function()
        if not ChallengesLib or not ChallengesLib.GetActiveChallengeList then return end
        for _, clg in pairs(ChallengesLib.GetActiveChallengeList() or {}) do
            local cid = clg and clg.GetId and clg:GetId()
            local cnt = clg and clg.GetCompletionCount and clg:GetCompletionCount() or 0
            local tier = clg and clg.GetDisplayTier and clg:GetDisplayTier() or 0
            if cid and cid > 0 and (cnt > 0 or tier > 0) then
                done[cid] = { count = cnt, tier = tier }
            end
        end
    end)
    OM.Sync._clgIds = done
    return done
end

function OM.Sync.IsChallengeDone(refId)
    if not refId or refId <= 0 then return false end
    local done = OM.Sync.GetChallenges()
    return done[refId] ~= nil
end

function OM.Sync.GetPathMissions()
    local now = os.clock() or 0
    if OM.Sync._pmIds and (now - (OM.Sync._pmTs or -999)) < 10.0 then
        return OM.Sync._pmIds
    end
    OM.Sync._pmTs = now
    local done = {}
    local stDone = PathMission and PathMission.PathMissionState_Complete
    pcall(function()
        if not PlayerPathLib then return end
        local eps = {}
        if PlayerPathLib.GetEpisodes then
            for _, ep in pairs(PlayerPathLib.GetEpisodes() or {}) do
                eps[#eps + 1] = ep
            end
        end
        if PlayerPathLib.GetCurrentEpisode then
            local cur = PlayerPathLib.GetCurrentEpisode()
            if cur then eps[#eps + 1] = cur end
        end
        for _, ep in ipairs(eps) do
            if ep and ep.GetMissions then
                for _, pm in pairs(ep:GetMissions() or {}) do
                    local mid = pm and pm.GetId and pm:GetId()
                    local st = pm and pm.GetMissionState and pm:GetMissionState()
                    local isDone = (stDone ~= nil and st == stDone)
                    if not isDone and pm and pm.IsComplete then
                        isDone = (pm:IsComplete() == true)
                    end
                    if mid and mid > 0 and isDone then
                        done[mid] = true
                    end
                end
            end
        end
    end)
    OM.Sync._pmIds = done
    return done
end

function OM.Sync.IsPathMissionDone(refId)
    if not refId or refId <= 0 then return false end
    local done = OM.Sync.GetPathMissions()
    return done[refId] == true
end

-- Live Journals & Tales (Chronicles) counts & ID-synced completion via DatacubeLib
-- Matches zones by nZoneId OR normalized strName (handles MapZone.id vs WorldZone.id!)
function OM.Sync.GetLoreForZone(zoneId, zoneName)
    local jDone, jTotal, jList = 0, 0, {}
    local tDone, tTotal, tList = 0, 0, {}
    local normTarget = (zoneName and zoneName ~= "") and string.lower(zoneName) or nil
    pcall(function()
        if not DatacubeLib then return end
        local function Collect(fnZones, fnForZone, outList)
            local done, total = 0, 0
            local zids = {}
            local seenZ = {}
            if zoneId and zoneId > 0 then
                zids[#zids + 1] = zoneId
                seenZ[zoneId] = true
            end
            if fnZones then
                for _, zi in pairs(fnZones() or {}) do
                    local z = zi and (zi.nZoneId or zi.id)
                    local zn = zi and zi.strName and string.lower(zi.strName)
                    local want = (not zoneId or zoneId <= 0)
                        or (z and z == zoneId)
                        or (normTarget and zn and zn == normTarget)
                    if want and z and z > 0 and not seenZ[z] then
                        zids[#zids + 1] = z
                        seenZ[z] = true
                    end
                end
            end
            if fnForZone then
                for _, zid in ipairs(zids) do
                    for _, e in pairs(fnForZone(zid) or {}) do
                        total = total + 1
                        local ok = (e and e.bIsComplete == true)
                        if ok then done = done + 1 end
                        if #outList < 60 then
                            local nc = (e and tonumber(e.nNumCompleted)) or 0
                            local nt = (e and tonumber(e.nNumTotal)) or 0
                            outList[#outList + 1] = {
                                id = e and (e.nDatacubeId or e.id) or 0,
                                title = (e and e.strTitle) or "Lore Entry",
                                done = ok,
                                zoneId = zid,
                                numDone = nc,
                                numTotal = nt,
                            }
                        end
                    end
                end
            end
            return done, total
        end
        jDone, jTotal = Collect(DatacubeLib.GetZonesWithJournals, DatacubeLib.GetJournalsForZone, jList)
        tDone, tTotal = Collect(DatacubeLib.GetZonesWithTales, DatacubeLib.GetTalesForZone, tList)
    end)
    return {
        jDone = jDone, jTotal = jTotal, jList = jList,
        tDone = tDone, tTotal = tTotal, tList = tList,
    }
end

function OM.Sync.GetAchievementPoints()
    local pts = 0
    pcall(function()
        if AchievementsLib and AchievementsLib.GetAchievementPoints then
            pts = AchievementsLib.GetAchievementPoints() or 0
        end
    end)
    return pts
end

-- Addon print helper
function OM.Addon:Print(msg)
    local text = "[WSMap] " .. tostring(msg)
    if ChatSystemLib and ChatSystemLib.PostOnChannel then
        ChatSystemLib.PostOnChannel(ChatSystemLib.ChatChannel_System, text, "WSMap")
    elseif Print then
        Print(text)
    end
end
