-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Panel.lua
-- Clean OpenMap-style Quick Menu (Satellitenansicht, Gebiets-Grafik, Unentdeckte Gebiete,
-- core layer toggles + "Alle Einstellungen..." Sub-Menu button at the bottom!) and the full
-- tabbed Settings Sub-Menu (Map / Look / More with every checkbox & slider).
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Panel = {}
OM.Panel = Panel

Panel.isOpen = false
Panel.subOpen = false
Panel.activeTab = "map"
Panel.railExpanded = true
Panel.searchResults = {}

local kToggles = {
    map = {
        { key = "showZoneArt",         label = "OPT_ZONES" },
        { key = "showZoneLabels",      label = "OPT_ZONE_LABELS" },
        { key = "showContinentLabels", label = "OPT_CONT_LABELS" },
        { key = "showPOIs",            label = "OPT_POIS" },
        { key = "showDungeons",        label = "OPT_DUNGEONS" },
        { key = "showTaxis",           label = "OPT_TAXIS" },
        { key = "showTaxiRoutes",      label = "OPT_TAXI_ROUTES" },
        { key = "hideOtherFaction",    label = "OPT_HIDE_OPPOSITE_TAXI" },
        { key = "showTransports",      label = "OPT_TRANSPORTS" },
        { key = "showNemesis",         label = "OPT_NEMESIS" },
        { key = "foundOnly",           label = "OPT_FOUND_ONLY" },
        { key = "showQuests",          label = "OPT_QUESTS" },
        { key = "showCommsQuests",     label = "OPT_COMMS_QUESTS" },
        { key = "showLockedQuests",    label = "OPT_LOCKED_QUESTS" },
        { key = "showDatacubes",       label = "OPT_DATACUBES" },
        { key = "showWorldBosses",     label = "OPT_WORLDBOSS" },
        { key = "showChallenges",      label = "OPT_CHALLENGES" },
        { key = "showQuestHubs",       label = "OPT_QUEST_HUBS" },
        { key = "showPathNodes",       label = "OPT_PATH_NODES" },
        { key = "showVendorArmor",     label = "OPT_VEND_ARMOR" },
        { key = "showVendorWeapon",    label = "OPT_VEND_WEAPON" },
        { key = "showVendors",         label = "OPT_VENDORS" },
        { key = "showVendorTrade",     label = "OPT_VEND_TRADE" },
        { key = "showVendorMount",     label = "OPT_VEND_MOUNT" },
        { key = "showVendorHousing",   label = "OPT_VEND_HOUSE" },
        { key = "showVendorSpecial",   label = "OPT_VEND_SPEC" },
        { key = "showAmpReset",        label = "OPT_AMP_RESET" },
        { key = "showBank",            label = "OPT_BANK" },
        { key = "showAuction",         label = "OPT_AUCTION" },
        { key = "showMail",            label = "OPT_MAIL" },
        { key = "showCraftStations",   label = "OPT_CRAFT_ST" },
        { key = "showDyeCostume",      label = "OPT_DYE" },
        { key = "showBindPoints",      label = "OPT_BIND" },
        { key = "showCityServices",    label = "OPT_CITY_SVC" },
        { key = "showServices",        label = "OPT_SERVICES" },
        { key = "showGatherNodes",     label = "OPT_GATHER" },
        { key = "showRares",           label = "OPT_RARES" },
        { key = "showPins",            label = "OPT_PINS" },
        { key = "showGroup",           label = "OPT_GROUP" },
        { key = "showPlayerArrow",     label = "OPT_PLAYER_ARROW" },
        { key = "followPlayer",        label = "OPT_FOLLOW" },
        { key = "hoverHighlight",      label = "OPT_HOVER_HL" },
    },
    look = {
        { key = "showCoords",          label = "OPT_COORDS" },
        { key = "showGrid",            label = "OPT_GRID" },
        { key = "moveFade",            label = "OPT_MOVE_FADE" },
    },
    more = {
        { key = "interceptZoneMap",    label = "OPT_INTERCEPT_M" },
        { key = "releaseMouseLook",    label = "OPT_RELEASE_ML" },
        { key = "showFriends",         label = "OPT_FRIENDS" },
    },
}

local kLookSliders = {
    { key = "brightness",       label = "SL_BRIGHT",       min = 0.40, max = 1.40, step = 0.05, fmt = "%.0f%%", mult = 100 },
    { key = "zoneDetailAlpha",  label = "SL_ZONE_ALPHA",   min = 0.00, max = 1.00, step = 0.05, fmt = "%.0f%%", mult = 100 },
    { key = "continentAlpha",   label = "SL_CONT_ALPHA",   min = 0.00, max = 1.00, step = 0.05, fmt = "%.0f%%", mult = 100 },
    { key = "iconScale",        label = "SL_ICON_SCALE",   min = 0.60, max = 2.50, step = 0.05, fmt = "%.2fx",  mult = 1 },
    { key = "labelScale",       label = "SL_LABEL_SCALE",  min = 0.70, max = 1.60, step = 0.05, fmt = "%.2fx",  mult = 1 },
    { key = "iconsFrom",        label = "SL_ICONS_FROM",   min = 0.00, max = 2.00, step = 0.05, fmt = "%.2fx",  mult = 1 },
    { key = "playerArrowScale", label = "SL_ARROW_SCALE",  min = 0.60, max = 2.50, step = 0.05, fmt = "%.2fx",  mult = 1 },
    { key = "maxZoom",          label = "SL_MAX_ZOOM",     min = 2.00, max = 80.0, step = 1.00, fmt = "%.0fx",  mult = 1 },
    { key = "moveFadeAlpha",    label = "SL_MOVE_FADE",    min = 0.15, max = 0.95, step = 0.05, fmt = "%.0f%%", mult = 100 },
}

Panel.sliderMeta = {}
for _, s in ipairs(kLookSliders) do
    Panel.sliderMeta[s.key] = s
end

-- Toggle compact Quick Menu (matching the WoW OpenMap popup!)
function Panel.Toggle()
    Panel.isOpen = not Panel.isOpen
    local wnd = OM.Addon.wndMenu
    if not wnd then return end
    wnd:Show(Panel.isOpen)
    if Panel.isOpen then
        wnd:ToFront()
        if Panel.subOpen then
            Panel.BuildTab(Panel.activeTab)
        else
            Panel.BuildQuickMenu()
        end
    end
end

-- Open the full 2-column grouped Settings Sub-Menu (exact layout from WoW OpenMap screenshot!)
local kSubLeft = {
    { header = "Orte", headerEn = "Places", items = {
        { key = "showDungeons",     icon = "IconSprites:Icon_MapNode_Map_Portal",        de = "Dungeons und Raids",           en = "Dungeons and Raids" },
        { key = "showTransports",   icon = "IconSprites:Icon_MapNode_Map_RapidTransport",de = "Shuttles & Portale",           en = "Shuttles & Portals" },
        { key = "showTaxis",        icon = "IconSprites:Icon_MapNode_Map_Taxi",          de = "Flugmeister (Taxis)",          en = "Flight Masters (Taxis)" },
        { key = "hideOtherFaction", icon = "IconSprites:Icon_MapNode_Map_Taxi_Undiscovered", de = "Gegnerische Taxis ausblenden", en = "Hide Opposite-Faction Taxis" },
        { key = "foundOnly",        icon = "IconSprites:Icon_MapNode_Map_Gate",          de = "Nur entdeckte Orte",           en = "Only Learned Taxis" },
        { key = "showTaxiRoutes",   icon = "IconSprites:Icon_MapNode_Map_RapidTransport",de = "Flug- & Portalrouten",         en = "Flight & Portal Routes" },
        { key = "showPlayerArrow",  icon = "CRB_MinimapSprites:sprMM_PlayerMarker",      de = "Euer Pfeil",                   en = "Your Arrow" },
        { key = "showGroup",        icon = "IconSprites:Icon_MapNode_Map_GroupMember",   de = "Gruppen- & Raidmitglieder",    en = "Party & Raid Members" },
        { key = "showFriends",      icon = "IconSprites:Icon_Windows_UI_CRB_Friend",     de = "Freunde & Gilde auf der Karte",en = "Friends & Guild on Map" },
        { key = "showQuests",          icon = "IconSprites:Icon_MapNode_Map_Quest",         de = "Quests & Events",                       en = "Quests & Events" },
        { key = "showCommsQuests",     icon = "IconSprites:Icon_MapNode_Map_Quest",         de = "Comms-Quests (Kommunikator)",           en = "Comms Quests (Via Communicator)" },
        { key = "showLockedQuests",    icon = "IconSprites:Icon_MapNode_Map_Quest",         de = "Gesperrte Quests (Vorquest)",           en = "Locked Quests (Requires Prequest)" },
        { key = "hideCompletedQuests", icon = "CRB_MinimapSprites:sprMM_QuestCompleteUntracked", de = "Abgeschlossene Quests ausblenden", en = "Hide Completed Quests" },
        { key = "hideHighLevelQuests", icon = "CRB_MinimapSprites:sprMM_QuestHub",              de = "Hochstufige Quests ausblenden",    en = "Hide High-Level Quests (Auto-Show)" },
        { key = "showNemesis",      icon = "CRB_MinimapSprites:sprMM_ZoneHazard",        de = "Nemesis-Regionen",     en = "Nemesis Regions" },
    }},
    { header = "Dungeons", headerEn = "Dungeons", items = {
        { key = "autoInterior",     icon = "IconSprites:Icon_MapNode_Map_Portal",        de = "Dungeonkarten in Dungeons",    en = "Dungeon Maps in Dungeons" },
        { key = "showCaveOverlays", icon = "IconSprites:Icon_MapNode_Map_Gate",          de = "Höhlen-Karten-Displays (außen)", en = "Show Cave/Interior Map Displays" },
        { key = "mod_caves",        icon = "IconSprites:Icon_MapNode_Map_Gate",          de = "Höhlen-Eingangs-Icons",          en = "Show Cave Entrance Icons" },
        { key = "showZoneLabels",   icon = "CRB_MinimapSprites:sprMM_POI",               de = "Stufenbereiche & Zonennamen",  en = "Level Ranges & Zone Names" },
    }},
    { header = "Sammeln & Erkunden", headerEn = "Gathering & Discovery", items = {
        { key = "showDatacubes",          icon = "CRB_MinimapSprites:sprMM_EldanStone",        de = "Datacubes (Datenwürfel / Lore)", en = "Datacubes (Lore)" },
        { key = "showChallenges",   icon = "CRB_MinimapSprites:sprMM_TargetObjective",   de = "Herausforderungen (Challenges)", en = "Challenges" },
        { key = "showQuestHubs",    icon = "CRB_MinimapSprites:sprMM_QuestHub",          de = "Quest-Knotenpunkte",           en = "Quest Hubs" },
        { key = "showPathNodes",    icon = "IconSprites:Icon_MapNode_Map_Explorer",      de = "Pfad-Ziele (Entdecker/Siedler)",en = "Path Nodes (Explorer/Settler)" },
        { key = "showWorldBosses",  icon = "CRB_MinimapSprites:sprMM_TargetCreature",    de = "Weltbosse",                    en = "World Bosses" },
        { key = "showGatherNodes",  icon = "IconSprites:Icon_MapNode_Map_Node_Mining",   de = "Sammelpunkte (Cache)",         en = "Gathering Nodes (Cache)" },
    }},
}

local kSubRight = {
    { header = "Verkäufer & Dienste", headerEn = "Vendors & Services", items = {
        { key = "showVendorArmor",   icon = "IconSprites:Icon_MapNode_Map_Vendor_Armor",      de = "Rüstungsverkäufer",            en = "Armor Vendors" },
        { key = "showVendorWeapon",  icon = "IconSprites:Icon_MapNode_Map_Vendor_Weapon",     de = "Waffenverkäufer",              en = "Weapon Vendors" },
        { key = "showVendors",       icon = "IconSprites:Icon_MapNode_Map_Vendor",            de = "Allgemeine Händler & Reparatur",en = "General Vendors & Repair" },
        { key = "showVendorTrade",   icon = "IconSprites:Icon_MapNode_Map_Vendor_Tradeskill", de = "Handwerks- & Materialhändler", en = "Tradeskill Vendors" },
        { key = "showVendorMount",   icon = "IconSprites:Icon_MapNode_Map_Vendor_Mount",      de = "Reittier-Händler",             en = "Mount Vendors" },
        { key = "showVendorHousing", icon = "IconSprites:Icon_MapNode_Map_Vendor_Housing",    de = "Housing-Händler",              en = "Housing Vendors" },
        { key = "showVendorSpecial", icon = "IconSprites:Icon_MapNode_Map_Vendor_ElderGem",   de = "Elder-Gem / Ruhm / PvP-Händler",en = "Elder / Renown / PvP Vendors" },
        { key = "showAmpReset",      icon = "IconSprites:Icon_MapNode_Map_Trainer",           de = "AMP-Reset & Trainer",          en = "AMP Reset & Trainers" },
        { key = "showBank",          icon = "IconSprites:Icon_MapNode_Map_Bank",              de = "Bank & Gildenbank",            en = "Bank & Guild Bank" },
        { key = "showAuction",       icon = "IconSprites:Icon_MapNode_Map_AuctionHouse",      de = "Auktionshaus & Warenbörse (CX)",en = "Auction House & CX" },
        { key = "showMail",          icon = "IconSprites:Icon_MapNode_Map_Mailbox",           de = "Briefkästen",                  en = "Mailboxes" },
        { key = "showCraftStations", icon = "IconSprites:Icon_MapNode_Map_Tradeskill",        de = "Handwerks- & Runenstationen",  en = "Crafting & Rune Stations" },
        { key = "showDyeCostume",    icon = "IconSprites:Icon_MapNode_Map_DyeSpecialist",     de = "Farben & Kostüme (Wardrobe)",  en = "Dye & Costume Specialists" },
        { key = "showBindPoints",    icon = "IconSprites:Icon_MapNode_Map_Gate",              de = "Bindepunkte / Transmat",       en = "Bind Points / Transmat" },
        { key = "showCityServices",  icon = "IconSprites:Icon_MapNode_Map_Contracts",         de = "Verträge & Gildenregister",    en = "Contracts & Guild Registrar" },
        { key = "showServices",      icon = "IconSprites:Icon_MapNode_Map_CityDirections",    de = "Gecachte Services (Live-Scan)",en = "Cached Services (Live Scan)" },
        { key = "showRares",         icon = "CRB_MinimapSprites:sprMM_TargetCreature",        de = "Seltene Gegner (Cache)",       en = "Rare Enemies (Cache)" },
    }},
    { header = "Ansicht & Verhalten", headerEn = "View & Behavior", items = {
        { key = "fogOfWar",            icon = "CRB_MinimapSprites:sprMM_EldanGateInactive", de = "Gebiets-Nebel (nur Entdeckte)", en = "Zone Fog (Discovered Only)" },
        { key = "showZoneArt",         icon = "CRB_MinimapSprites:sprMM_POI",            de = "Gebiets-Grafik",               en = "Zone Art" },
        { key = "showContinentLabels", icon = "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Map", de = "Kontinentnamen",   en = "Continent Names" },
        { key = "showPOIs",            icon = "CRB_MinimapSprites:sprMM_POI",            de = "Sehenswürdigkeiten (POIs)",    en = "Points of Interest" },
        { key = "hoverHighlight",      icon = "CRB_MegamapSprites:sprMap_PlayerPulse",   de = "Zone bei Hover hervorheben",   en = "Hover Zone Highlight" },
        { key = "followPlayer",        icon = "CRB_MinimapSprites:sprMM_PlayerMarker",   de = "Spieler folgen (Auto-Pan)",    en = "Follow Player Mode" },
        { key = "showCoords",          icon = "IconSprites:Icon_MapNode_Map_NavPoint",   de = "Koordinaten-Anzeige",          en = "Coordinate Readout" },
        { key = "showGrid",            icon = "CRB_MinimapSprites:sprMM_EldanGateInactive", de = "Hologramm-Raster",          en = "Holographic Grid" },
        { key = "moveFade",            icon = "IconSprites:Icon_MapNode_Map_Gate",       de = "Beim Laufen ausblenden",       en = "Fade While Moving" },
        { key = "interceptZoneMap",    icon = "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Map", de = "Standard-Map ersetzen (M)", en = "Replace Default Map (M)" },
        { key = "releaseMouseLook",    icon = "IconSprites:Icon_MapNode_Map_NavPoint",   de = "Mouselook bei offener Karte lösen", en = "Release Mouselook" },
    }},
}

local function IsFav(key)
    local favs = OM.DB and OM.DB.favorites
    if not favs then return false end
    for i = 1, #favs do if favs[i] == key then return true end end
    return false
end

function Panel.ToggleFavorite(key)
    if not OM.DB then return end
    OM.DB.favorites = OM.DB.favorites or {}
    for i = #OM.DB.favorites, 1, -1 do
        if OM.DB.favorites[i] == key then
            table.remove(OM.DB.favorites, i)
            return false
        end
    end
    OM.DB.favorites[#OM.DB.favorites + 1] = key
    return true
end

local function PopulateSubColumn(colWnd, groups)
    if not colWnd then return end
    colWnd:DestroyChildren()
    local isDe = OM.IsGerman()
    for _, grp in ipairs(groups) do
        local hRow = Apollo.LoadForm(OM.Addon.xmlDoc, "SubGroupHeader", colWnd, OM.Addon)
        if hRow then
            local ht = hRow:FindChild("HeaderText")
            if ht then ht:SetText(isDe and grp.header or grp.headerEn) end
        end
        for _, item in ipairs(grp.items) do
            local r = Apollo.LoadForm(OM.Addon.xmlDoc, "SubIconCheckRow", colWnd, OM.Addon)
            if r then
                local cb = r:FindChild("CheckBtn")
                if cb then
                    if string.sub(item.key, 1, 4) == "mod_" and OM.Modules then
                        cb:SetCheck(OM.Modules.IsEnabled(string.sub(item.key, 5)))
                    else
                        cb:SetCheck((OM.DB and OM.DB[item.key]) and true or false)
                    end
                    cb:SetData(item.key)
                end
                local ic = r:FindChild("RowIcon")
                if ic then ic:SetSprite(item.icon) end
                local lb = r:FindChild("RowLabel")
                if lb then lb:SetText(isDe and item.de or item.en) end
            end
        end
    end
end

local kSubTabDefs = {
    { id = "nodes",    de = "Karten-Pins",   en = "Map Nodes" },
    { id = "vendors",  de = "Händler",       en = "Vendors" },
    { id = "settings", de = "Einstellungen", en = "Settings" },
    { id = "look",     de = "Optik",         en = "Appearance" },
    { id = "more",     de = "Extras",        en = "More" },
}

local kSubTabLabels = {
    nodes    = { de = "Karten-Pins",   en = "Map Nodes" },
    vendors  = { de = "Händler",       en = "Vendors" },
    settings = { de = "Einstellungen", en = "Settings" },
    look     = { de = "Optik",         en = "Appearance" },
    more     = { de = "Extras",        en = "More" },
}

Panel.subWinTab = "nodes"

local function PopulateSubActions(colWnd, headerDe, headerEn, actions)
    if not colWnd then return end
    local isDe = OM.IsGerman()
    local ah = Apollo.LoadForm(OM.Addon.xmlDoc, "SubGroupHeader", colWnd, OM.Addon)
    if ah then
        local ht = ah:FindChild("HeaderText")
        if ht then ht:SetText(isDe and headerDe or headerEn) end
    end
    for _, act in ipairs(actions) do
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuActionRow", colWnd, OM.Addon)
        if row then
            local btn = row:FindChild("ActionBtn")
            if btn then
                btn:SetText(act.text or OM.L(act.label))
                btn:SetData(act.id)
            end
        end
    end
end

local function PopulateSubSliders(colWnd, headerDe, headerEn, keys)
    if not colWnd then return end
    local isDe = OM.IsGerman()
    local sh = Apollo.LoadForm(OM.Addon.xmlDoc, "SubGroupHeader", colWnd, OM.Addon)
    if sh then
        local ht = sh:FindChild("HeaderText")
        if ht then ht:SetText(isDe and headerDe or headerEn) end
    end
    for _, key in ipairs(keys) do
        local s = Panel.sliderMeta[key]
        if s then
            local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuSliderRow", colWnd, OM.Addon)
            if row then
                local val = (OM.DB and OM.DB[s.key]) or s.min
                local lbl = row:FindChild("SliderLabel")
                if lbl then lbl:SetText(OM.L(s.label) .. ": " .. string.format(s.fmt, val * s.mult)) end
                local sb = row:FindChild("SliderBar")
                if sb then
                    sb:SetMinMax(s.min, s.max, s.step)
                    sb:SetValue(val)
                    sb:SetData({ key = s.key, labelWnd = lbl, meta = s })
                end
            end
        end
    end
end

local function FinalizeSubCol(colWnd)
    if not colWnd then return end
    colWnd:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    pcall(function() colWnd:RecalcContentExtents() end)
    pcall(function() colWnd:SetVScrollPos(0) end)
end

function Panel.OpenSubMenu(tab)
    local sub = OM.Addon.wndSettingsSub
    if sub then
        if not kSubTabLabels[tab or ""] then
            tab = Panel.subWinTab or "nodes"
        end
        Panel.subWinTab = tab
        local isDe = OM.IsGerman()

        local title = sub:FindChild("SubWinTitle")
        if title then title:SetText("WSMap — " .. (isDe and "Einstellungen" or "Settings")) end
        local hint = sub:FindChild("SubWinHint")
        if hint then hint:SetText(isDe and "Tabs oben wechseln • Mausrad zum Scrollen" or "Switch tabs above • Mouse wheel to scroll") end

        -- Update top tab labels + active gold underline
        for _, td in ipairs(kSubTabDefs) do
            local btn = sub:FindChild("SubTab_" .. td.id)
            local line = sub:FindChild("SubTabLine_" .. td.id)
            local active = (td.id == tab)
            if btn then
                btn:SetText(isDe and td.de or td.en)
                btn:SetTextColor(OM.ColorFromHex(active and "ffffe066" or "ff42d4ff"))
            end
            if line then line:Show(active) end
        end

        local colL = sub:FindChild("SubColLeft")
        local colR = sub:FindChild("SubColRight")
        if colL then colL:DestroyChildren() end
        if colR then colR:DestroyChildren() end

        if tab == "nodes" then
            PopulateSubColumn(colL, { kSubLeft[1], kSubLeft[2] })
            PopulateSubColumn(colR, { kSubLeft[3] })
            if colR and OM.Modules then
                local mods = OM.Modules.List()
                local extraMods = {}
                for _, mod in ipairs(mods) do
                    if mod.id ~= "caves" then extraMods[#extraMods + 1] = mod end
                end
                if #extraMods > 0 then
                    local mh = Apollo.LoadForm(OM.Addon.xmlDoc, "SubGroupHeader", colR, OM.Addon)
                    if mh then
                        local ht = mh:FindChild("HeaderText")
                        if ht then ht:SetText(isDe and "Submodule (Events & Quests)" or "Submodules (Events & Quests)") end
                    end
                    for _, mod in ipairs(extraMods) do
                        local r = Apollo.LoadForm(OM.Addon.xmlDoc, "SubIconCheckRow", colR, OM.Addon)
                        if r then
                            local cb = r:FindChild("CheckBtn")
                            if cb then
                                cb:SetCheck(OM.Modules.IsEnabled(mod.id))
                                cb:SetData("mod_" .. mod.id)
                            end
                            local ic = r:FindChild("RowIcon")
                            if ic then ic:SetSprite(mod.icon) end
                            local lb = r:FindChild("RowLabel")
                            if lb then lb:SetText(isDe and mod.nameDe or mod.nameEn) end
                        end
                    end
                end
            end
        elseif tab == "vendors" then
            local allV = kSubRight[1].items
            local leftItems, rightItems = {}, {}
            for i = 1, #allV do
                if i <= 8 then leftItems[#leftItems + 1] = allV[i] else rightItems[#rightItems + 1] = allV[i] end
            end
            PopulateSubColumn(colL, { { header = "Händler", headerEn = "Vendors", items = leftItems } })
            PopulateSubColumn(colR, { { header = "Dienste & Cache", headerEn = "Services & Cache", items = rightItems } })
        elseif tab == "settings" then
            PopulateSubColumn(colL, { kSubRight[2] })
            local reopenKey = "REOPEN_" .. ((OM.DB and OM.DB.reopenMode) or "remember")
            local unexpKey = "UNEXP_" .. ((OM.DB and OM.DB.unexplored) or "show")
            local langTxt = (OM.DB and OM.DB.lang) or "auto"
            PopulateSubActions(colR, "Darstellung & Modi", "Modes & Language", {
                { id = "art_terrain",  label = "OPT_ART_TERRAIN" },
                { id = "art_holo",     label = "OPT_ART_HOLO" },
                { id = "art_blend",    label = "OPT_ART_BLEND" },
                { id = "cycle_unexp",  text = OM.L("ACT_UNEXPLORED") .. OM.L(unexpKey) },
                { id = "cycle_reopen", text = OM.L("ACT_REOPEN") .. OM.L(reopenKey) },
            })
        elseif tab == "look" then
            PopulateSubSliders(colL, "Zoom & Skalierung", "Zoom & Scaling", {
                "maxZoom", "iconScale", "labelScale", "playerArrowScale", "iconsFrom",
            })
            PopulateSubSliders(colR, "Transparenz & Helligkeit", "Opacity & Brightness", {
                "brightness", "zoneDetailAlpha", "continentAlpha", "moveFadeAlpha",
            })
        elseif tab == "more" then
            PopulateSubActions(colL, "Werkzeuge & Daten", "Tools & Data", {
                { id = "pins_list",   label = "ACT_PINS_LIST" },
                { id = "clear_cache", label = "ACT_CLEAR_CACHE" },
                { id = "resetview",   label = "ACT_RESET_VIEW" },
                { id = "classic",     label = "ACT_CLASSIC" },
                { id = "clearwp",     label = "ACT_CLEAR_WP" },
                { id = "export",      label = "ACT_EXPORT_PINS" },
            })
            PopulateSubActions(colR, "Info & Addon", "Info & Addon", {
                { id = "report",     label = "ACT_REPORT" },
                { id = "news",       label = "ACT_NEWS" },
                { id = "about",      label = "ACT_ABOUT" },
                { id = "reset_opts", label = "ACT_RESET_OPTS" },
            })
        end

        FinalizeSubCol(colL)
        FinalizeSubCol(colR)

        -- Close quick popup and show the tabbed Settings window!
        if OM.Addon.wndMenu then OM.Addon.wndMenu:Show(false) end
        Panel.isOpen = false
        sub:Show(true)
        sub:ToFront()
        return
    end
    Panel.subOpen = true
    Panel.activeTab = tab or "map"
    local wnd = OM.Addon.wndMenu
    if not wnd then return end
    Panel.isOpen = true
    wnd:Show(true)
    wnd:ToFront()
    Panel.BuildTab(Panel.activeTab)
end

function Panel.BackToQuick()
    Panel.subOpen = false
    Panel.BuildQuickMenu()
end

function Panel.SetTab(tab)
    Panel.subOpen = true
    Panel.activeTab = tab or "map"
    Panel.BuildTab(Panel.activeTab)
end

-- Toggle collapse/expand of the right-edge vertical icon rail (like the screenshot!)
function Panel.ToggleRail()
    Panel.railExpanded = not Panel.railExpanded
    local rail = OM.Addon.wndMain and OM.Addon.wndMain:FindChild("EdgeRail")
    if not rail then return end
    local body = rail:FindChild("RailBody")
    if body then body:Show(Panel.railExpanded) end
    local btn = rail:FindChild("RailToggleBtn")
    if btn then
        if btn.ChangeArt then
            btn:ChangeArt(Panel.railExpanded and "BK3:btnHolo_ExpandCollapseSmall" or "BK3:btnHolo_ExpandCollapseSmallInverted")
        end
        btn:SetTooltip(Panel.railExpanded and "Collapse Rail" or "Expand Rail")
    end
    -- Resize rail cleanly when folded/expanded!
    if Panel.railExpanded then
        rail:SetAnchorOffsets(-54, 62, -6, 368)
    else
        rail:SetAnchorOffsets(-54, 62, -6, 138)
    end
    Panel.SyncRailStates()
end

function Panel.SyncRailStates()
    local rail = OM.Addon.wndMain and OM.Addon.wndMain:FindChild("EdgeRail")
    if not rail or not OM.DB then return end
    local body = rail:FindChild("RailBody")
    if not body then return end
    local checks = {
        RailBtnFog   = (OM.DB.fogOfWar == true),
        RailBtnCaves = (OM.DB.showCaveOverlays == true),
    }
    for name, state in pairs(checks) do
        local b = body:FindChild(name)
        if b and b.SetCheck then
            b:SetCheck(state and true or false)
        end
    end
end

-- Compact Quick Menu (exact structure requested from the screenshot!)
function Panel.BuildQuickMenu()
    local wnd = OM.Addon.wndMenu
    if not wnd then return end
    local list = wnd:FindChild("MenuList")
    if not list then return end
    list:DestroyChildren()

    -- Hide tab bar while in compact Quick Menu
    local tabs = wnd:FindChild("SubTabBar")
    if tabs then tabs:Show(false) end
    list:SetAnchorOffsets(10, 34, -10, -46)

    local hdr = wnd:FindChild("MenuHeader")
    if hdr then hdr:SetText("WSMap") end

    -- 1. Core visual toggles matching screenshot:
    --    Satellitenansicht | Gebiets-Grafik | Unentdeckte Gebiete (ALL with WildStar icons!)
    local function AddQuickIconCheck(key, labelTxt, iconSpr, checked)
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuIconCheckRow", list, OM.Addon)
        if not row then return end
        local btn = row:FindChild("CheckBtn")
        if btn then
            btn:SetCheck(checked and true or false)
            btn:SetData(key)
        end
        local ic = row:FindChild("RowIcon")
        if ic then ic:SetSprite(iconSpr) end
        local lb = row:FindChild("RowLabel")
        if lb then lb:SetText(labelTxt) end
    end

    AddQuickIconCheck("fogOfWar",    OM.L("OPT_FOG"),      "CRB_MinimapSprites:sprMM_EldanGateInactive", OM.DB and OM.DB.fogOfWar)
    AddQuickIconCheck("showZoneArt", OM.L("ACT_ZONE_ART"), "CRB_MinimapSprites:sprMM_POI",                 OM.DB and OM.DB.showZoneArt)

    local unexpKey = "UNEXP_" .. ((OM.DB and OM.DB.unexplored) or "show")
    local uxRow = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuActionRow", list, OM.Addon)
    if uxRow then
        local btn = uxRow:FindChild("ActionBtn")
        if btn then
            btn:SetText(OM.L("ACT_UNEXPLORED") .. OM.L(unexpKey))
            btn:SetData("cycle_unexp_quick")
        end
    end

    -- 2. ALL main & WildStar map layer toggles grouped cleanly with headers!
    local function AddQuickHeader(deTxt, enTxt)
        local h = Apollo.LoadForm(OM.Addon.xmlDoc, "SubGroupHeader", list, OM.Addon)
        if h then
            local ht = h:FindChild("HeaderText")
            if ht then ht:SetText(OM.IsGerman() and deTxt or enTxt) end
        end
    end
    local quickGroups = {
        { de = "Welt & Dungeons", en = "World & Dungeons", items = {
            { key = "showDungeons",      label = "OPT_DUNGEONS",    icon = "IconSprites:Icon_MapNode_Map_Portal" },
            { key = "showTaxis",         label = "OPT_TAXIS",       icon = "IconSprites:Icon_MapNode_Map_Taxi" },
            { key = "showTransports",    label = "OPT_TRANSPORTS",  icon = "IconSprites:Icon_MapNode_Map_RapidTransport" },
            { key = "showQuests",        label = "OPT_QUESTS",      icon = "IconSprites:Icon_MapNode_Map_Quest" },
            { key = "showPins",          label = "OPT_PINS",        icon = "IconSprites:Icon_MapNode_Map_NavPoint" },
            { key = "showGroup",         label = "OPT_GROUP",       icon = "IconSprites:Icon_MapNode_Map_GroupMember" },
        }},
        { de = "Sammeln & Erkunden", en = "Discovery & Bosses", items = {
            { key = "showDatacubes",          label = "OPT_DATACUBES",    icon = "CRB_MinimapSprites:sprMM_EldanStone" },
            { key = "showChallenges",         label = "OPT_CHALLENGES",   icon = "CRB_MinimapSprites:sprMM_TargetObjective" },
            { key = "showQuestHubs",          label = "OPT_QUEST_HUBS",   icon = "CRB_MinimapSprites:sprMM_QuestHub" },
            { key = "showPathNodes",          label = "OPT_PATH_NODES",   icon = "IconSprites:Icon_MapNode_Map_Explorer" },
            { key = "showWorldBosses",        label = "OPT_WORLDBOSS",    icon = "CRB_MinimapSprites:sprMM_TargetCreature" },
        }},
        { de = "Händler & Dienste", en = "Vendors & Services", items = {
            { key = "showVendorArmor",   label = "OPT_VEND_ARMOR",  icon = "IconSprites:Icon_MapNode_Map_Vendor_Armor" },
            { key = "showVendorWeapon",  label = "OPT_VEND_WEAPON", icon = "IconSprites:Icon_MapNode_Map_Vendor_Weapon" },
            { key = "showVendors",       label = "OPT_VENDORS",     icon = "IconSprites:Icon_MapNode_Map_Vendor" },
            { key = "showVendorTrade",   label = "OPT_VEND_TRADE",  icon = "IconSprites:Icon_MapNode_Map_Vendor_Tradeskill" },
            { key = "showVendorMount",   label = "OPT_VEND_MOUNT",  icon = "IconSprites:Icon_MapNode_Map_Vendor_Mount" },
            { key = "showVendorHousing", label = "OPT_VEND_HOUSE",  icon = "IconSprites:Icon_MapNode_Map_Vendor_Housing" },
            { key = "showVendorSpecial", label = "OPT_VEND_SPEC",   icon = "IconSprites:Icon_MapNode_Map_Vendor_ElderGem" },
            { key = "showAmpReset",      label = "OPT_AMP_RESET",   icon = "IconSprites:Icon_MapNode_Map_Trainer" },
            { key = "showBank",          label = "OPT_BANK",        icon = "IconSprites:Icon_MapNode_Map_Bank" },
            { key = "showAuction",       label = "OPT_AUCTION",     icon = "IconSprites:Icon_MapNode_Map_AuctionHouse" },
            { key = "showMail",          label = "OPT_MAIL",        icon = "IconSprites:Icon_MapNode_Map_Mailbox" },
            { key = "showCraftStations", label = "OPT_CRAFT_ST",    icon = "IconSprites:Icon_MapNode_Map_Tradeskill" },
            { key = "showDyeCostume",    label = "OPT_DYE",         icon = "IconSprites:Icon_MapNode_Map_DyeSpecialist" },
            { key = "showBindPoints",    label = "OPT_BIND",        icon = "IconSprites:Icon_MapNode_Map_Gate" },
            { key = "showCityServices",  label = "OPT_CITY_SVC",    icon = "IconSprites:Icon_MapNode_Map_Contracts" },
        }},
    }
    for _, grp in ipairs(quickGroups) do
        AddQuickHeader(grp.de, grp.en)
        for _, item in ipairs(grp.items) do
            AddQuickIconCheck(item.key, OM.L(item.label), item.icon, OM.DB and OM.DB[item.key])
        end
    end

    -- 3. Pluggable Submodules (Events, QuestGivers catalog, third-party modules)
    if OM.Modules then
        local mods = OM.Modules.List()
        if #mods > 0 then
            local mh = Apollo.LoadForm(OM.Addon.xmlDoc, "SubGroupHeader", list, OM.Addon)
            if mh then
                local ht = mh:FindChild("HeaderText")
                if ht then ht:SetText(OM.IsGerman() and "Submodule" or "Submodules") end
            end
            for _, mod in ipairs(mods) do
                AddQuickIconCheck("mod_" .. mod.id, OM.IsGerman() and mod.nameDe or mod.nameEn, mod.icon, OM.Modules.IsEnabled(mod.id))
            end
        end
    end

    list:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)

    -- Bottom footer button: "Alle Einstellungen..." Sub-Menu!
    local foot = wnd:FindChild("BtnSubMenuFooter")
    if foot then
        foot:SetText(OM.L("ACT_ALL_SETTINGS"))
        foot:SetData("open_sub")
    end
end

-- Full tabbed Settings Sub-Menu (opened via "Alle Einstellungen..." at bottom of Quick Menu)
function Panel.BuildTab(tab)
    local wnd = OM.Addon.wndMenu
    if not wnd then return end
    local list = wnd:FindChild("MenuList")
    if not list then return end
    list:DestroyChildren()

    local tabs = wnd:FindChild("SubTabBar")
    if tabs then tabs:Show(true) end
    list:SetAnchorOffsets(10, 68, -10, -46)

    local hdr = wnd:FindChild("MenuHeader")
    if hdr then hdr:SetText(OM.L("ACT_ALL_SETTINGS")) end

    local items = kToggles[tab] or kToggles.map
    for _, item in ipairs(items) do
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuCheckRow", list, OM.Addon)
        if row then
            local btn = row:FindChild("CheckBtn")
            if btn then
                btn:SetText(OM.L(item.label))
                btn:SetCheck((OM.DB and OM.DB[item.key]) and true or false)
                btn:SetData(item.key)
            end
        end
    end

    if tab == "look" then
        local artModes = {
            { id = "art_terrain", label = "OPT_ART_TERRAIN" },
            { id = "art_holo",    label = "OPT_ART_HOLO" },
            { id = "art_blend",   label = "OPT_ART_BLEND" },
        }
        for _, act in ipairs(artModes) do
            local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuActionRow", list, OM.Addon)
            if row then
                local btn = row:FindChild("ActionBtn")
                if btn then
                    local mode = string.sub(act.id, 5)
                    local prefix = (OM.DB and OM.DB.artMode == mode) and "[*] " or "    "
                    btn:SetText(prefix .. OM.L(act.label))
                    btn:SetData(act.id)
                end
            end
        end

        for _, s in ipairs(kLookSliders) do
            local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuSliderRow", list, OM.Addon)
            if row then
                local val = (OM.DB and OM.DB[s.key]) or s.min
                local lbl = row:FindChild("SliderLabel")
                if lbl then
                    lbl:SetText(OM.L(s.label) .. ": " .. string.format(s.fmt, val * s.mult))
                end
                local sb = row:FindChild("SliderBar")
                if sb then
                    sb:SetMinMax(s.min, s.max, s.step)
                    sb:SetValue(val)
                    sb:SetData({ key = s.key, labelWnd = lbl, meta = s })
                end
            end
        end
    elseif tab == "more" then
        local reopenKey = "REOPEN_" .. ((OM.DB and OM.DB.reopenMode) or "remember")
        local unexpKey = "UNEXP_" .. ((OM.DB and OM.DB.unexplored) or "show")
        local langTxt = (OM.DB and OM.DB.lang) or "auto"
        local actions = {
            { id = "cycle_reopen", text = OM.L("ACT_REOPEN") .. OM.L(reopenKey) },
            { id = "cycle_unexp",  text = OM.L("ACT_UNEXPLORED") .. OM.L(unexpKey) },
            { id = "cycle_lang",   text = OM.L("ACT_LANG") .. string.upper(langTxt) },
            { id = "pins_list",    label = "ACT_PINS_LIST" },
            { id = "clear_cache",  label = "ACT_CLEAR_CACHE" },
            { id = "resetview",    label = "ACT_RESET_VIEW" },
            { id = "classic",      label = "ACT_CLASSIC" },
            { id = "clearwp",      label = "ACT_CLEAR_WP" },
            { id = "export",       label = "ACT_EXPORT_PINS" },
            { id = "report",       label = "ACT_REPORT" },
            { id = "news",         label = "ACT_NEWS" },
            { id = "about",        label = "ACT_ABOUT" },
            { id = "reset_opts",   label = "ACT_RESET_OPTS" },
        }
        for _, act in ipairs(actions) do
            local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuActionRow", list, OM.Addon)
            if row then
                local btn = row:FindChild("ActionBtn")
                if btn then
                    btn:SetText(act.text or OM.L(act.label))
                    btn:SetData(act.id)
                end
            end
        end
    end
    list:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)

    local foot = wnd:FindChild("BtnSubMenuFooter")
    if foot then
        foot:SetText(OM.L("ACT_BACK_QUICK"))
        foot:SetData("back_quick")
    end
end

function Panel.UpdateSearch(query)
    local wnd = OM.Addon.wndSearchResults
    if not wnd then return end
    local list = wnd:FindChild("SearchList")
    if not list then return end
    list:DestroyChildren()

    if not query or #OM.Trim(query) < 2 then
        Panel.searchResults = {}
        wnd:Show(false)
        return
    end

    local results = OM.Nav.Search(query, 24)
    Panel.searchResults = results
    if #results == 0 then
        wnd:Show(false)
        return
    end

    for i, r in ipairs(results) do
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "SearchResultRow", list, OM.Addon)
        if row then
            local btn = row:FindChild("ResultBtn")
            if btn then
                btn:SetData(i)
                local txt = string.format("[%s] %s", r.kind, r.title)
                if r.sub and r.sub ~= "" then txt = txt .. "  (" .. r.sub .. ")" end
                btn:SetText(txt)
            end
        end
    end
    list:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    wnd:Show(true)
    wnd:ToFront()
end
