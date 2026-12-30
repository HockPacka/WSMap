-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — WorldMap.lua
-- Hosts the seamless stitched map canvas inside the main window: smooth cursor-centered zoom,
-- click-and-drag pan, double-click zoom, right-click zoom out, middle-click Find Me,
-- Ctrl+Click drop pin, glide animation, clickable marker pool, hover tooltip & coords.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local WM = {}
OM.WorldMap = WM

WM.view = {
    cx = 2340.0,
    cy = 1240.0,
    zoom = 0.30,
    vw = 1140,
    vh = 650,
}

WM.MIN_ZOOM = 0.16
WM.MAX_ZOOM = 56.0

WM.dirty = true
WM.overlayDirty = true
WM.dragging = false
WM.dragMoved = false
WM.dragStartX = 0
WM.dragStartY = 0
WM.dragStartCx = 0
WM.dragStartCy = 0
WM.glide = nil
WM.lastCursorWorld = nil
WM.markerPool = {}
WM.activeMarkers = 0

function WM.UpdateViewportSize()
    local c = OM.Addon.wndCanvas
    if not c then return end
    local l, t, r, b = c:GetAnchorOffsets()
    local w = c:GetWidth()
    local h = c:GetHeight()
    if w and h and w > 10 and h > 10 then
        WM.view.vw = w
        WM.view.vh = h
    else
        WM.view.vw = math.max(100, (r - l))
        WM.view.vh = math.max(100, (b - t))
    end
end

function WM.ClampView()
    local W = OM.Data and OM.Data.WORLD_W or 4680.0
    local H = OM.Data and OM.Data.WORLD_H or 2480.0
    local maxZ = OM.Clamp((OM.DB and OM.DB.maxZoom) or WM.MAX_ZOOM, 2.0, 80.0)
    WM.view.zoom = OM.Clamp(WM.view.zoom, WM.MIN_ZOOM, maxZ)
    WM.view.cx = OM.Clamp(WM.view.cx, -300, W + 300)
    WM.view.cy = OM.Clamp(WM.view.cy, -300, H + 300)
end

function WM.SetView(cx, cy, zoom)
    WM.glide = nil
    WM.view.cx = cx
    WM.view.cy = cy
    if zoom then WM.view.zoom = zoom end
    WM.ClampView()
    if OM.DB then
        OM.DB.lastCx = WM.view.cx
        OM.DB.lastCy = WM.view.cy
        OM.DB.lastZoom = WM.view.zoom
    end
    WM.RequestRender()
    WM._lastZoomTs = os.clock() or 0
    OM.Fire("VIEW_CHANGED", WM.view.cx, WM.view.cy, WM.view.zoom)
end

function WM.GlideTo(cx, cy, zoom)
    WM.glide = {
        sx = WM.view.cx,
        sy = WM.view.cy,
        sz = WM.view.zoom,
        tx = cx,
        ty = cy,
        tz = OM.Clamp(zoom or WM.view.zoom, WM.MIN_ZOOM, OM.Clamp((OM.DB and OM.DB.maxZoom) or WM.MAX_ZOOM, 2.0, 80.0)),
        t = 0.0,
        dur = 0.34,
    }
end

function WM.RequestRender()
    WM.dirty = true
    WM.overlayDirty = true
end

-- Detect if the player is currently inside a seamless Planet Nexus cave (NOT a separate instance)
function WM.GetCurrentCaveZone()
    local zmap = nil
    pcall(function() zmap = GameLib.GetCurrentZoneMap() end)
    if not zmap then return nil end
    local z = (zmap.id and OM.Stitch.zoneById[zmap.id])
           or (zmap.strFolder and OM.Stitch.zoneByFolder[string.lower(zmap.strFolder)])
    if not z or not z.cont or z.cont <= 0 or not z.parent or z.parent == 0 or (z.spr and z.spr ~= "") then
        return nil
    end
    if not (OM.Stitch and OM.Stitch.contById and OM.Stitch.contById[z.cont]) then
        return nil
    end
    local wid = nil
    pcall(function() wid = GameLib.GetCurrentWorldId() end)
    -- Only treat as seamless Planet Nexus cave if on its continent world (not a separate instance copy!)
    if wid and OM.Stitch.contByWorldId and OM.Stitch.contByWorldId[wid] then
        if OM.Stitch.contByWorldId[wid].id ~= z.cont then
            return nil
        end
    else
        return nil
    end
    return z
end

-- Automatically reveal, mark discovered, and zoom right onto the cave on Planet Nexus when inside it!
function WM.FocusCaveIfInside(bInstant)
    local cz = WM.GetCurrentCaveZone()
    if not cz then
        WM.activeCaveId = nil
        return false
    end
    WM.activeCaveId = cz.id
    if OM.Stitch and OM.Stitch.MarkZoneVisited then
        OM.Stitch.MarkZoneVisited(cz.id)
    end
    local rx0, ry0, rx1, ry1 = OM.Stitch.ZoneRectOnCanvas(cz)
    if not rx0 then return false end
    WM.UpdateViewportSize()
    local cw = math.max(1, rx1 - rx0)
    local ch = math.max(1, ry1 - ry0)
    local maxZ = OM.Clamp((OM.DB and OM.DB.maxZoom) or WM.MAX_ZOOM, 2.0, 80.0)
    local fitZ = OM.Clamp(math.min(WM.view.vw / (cw * 1.15), WM.view.vh / (ch * 1.15)), 2.5, maxZ)
    -- Center on cave bounds (or live player position when inside!)
    local pl = OM.Nav and OM.Nav.UpdatePlayer and OM.Nav.UpdatePlayer()
    local tcx = (pl and pl.cx) or ((rx0 + rx1) * 0.5)
    local tcy = (pl and pl.cy) or ((ry0 + ry1) * 0.5)
    if bInstant then
        WM.SetView(tcx, tcy, fitZ)
    else
        WM.GlideTo(tcx, tcy, fitZ)
    end
    WM.RequestRender()
    WM.RequestOverlay()
    return true
end

function WM.RequestOverlay()
    WM.overlayDirty = true
end

-- Smooth cursor-centered zoom (exact OpenMap feel!)
function WM.ZoomAtScreenPoint(sx, sy, factor)
    WM.glide = nil
    local oldZoom = WM.view.zoom
    local maxZ = OM.Clamp((OM.DB and OM.DB.maxZoom) or WM.MAX_ZOOM, 2.0, 80.0)
    local newZoom = OM.Clamp(oldZoom * factor, WM.MIN_ZOOM, maxZ)
    if math.abs(newZoom - oldZoom) < 0.0001 then return end

    local cxBefore, cyBefore = OM.Stitch.ScreenToCanvas(sx, sy, WM.view)
    WM.view.zoom = newZoom
    local cxAfter, cyAfter = OM.Stitch.ScreenToCanvas(sx, sy, WM.view)
    WM.view.cx = WM.view.cx + (cxBefore - cxAfter)
    WM.view.cy = WM.view.cy + (cyBefore - cyAfter)
    WM.ClampView()
    if OM.DB then
        OM.DB.lastCx = WM.view.cx
        OM.DB.lastCy = WM.view.cy
        OM.DB.lastZoom = WM.view.zoom
    end
    WM.RequestRender()
    WM._lastZoomTs = os.clock() or 0
    OM.Fire("VIEW_CHANGED", WM.view.cx, WM.view.cy, WM.view.zoom)
end

-- Pre-allocated caches to kill GC churn & redundant Apollo widget/CColor/tooltip calls!
local kColorCache = {}
local function GetColor(hex)
    hex = hex or "ffffffff"
    local c = kColorCache[hex]
    if not c then
        c = OM.ColorFromHex(hex)
        kColorCache[hex] = c
    end
    return c
end

local kCatMeta = {
    datacube  = { opt = "showDatacubes",     minZ = 0.90, sz = 19, spr = "CRB_MinimapSprites:sprMM_EldanStone",              col = "ff70e8ff", en = "Datacube",                de = "Datacube" },
    armor     = { opt = "showVendorArmor",   minZ = 0.85, sz = 21, spr = "IconSprites:Icon_MapNode_Map_Vendor_Armor",          col = "ff74b9ff", en = "Armor Vendor",            de = "Rüstungsverkäufer" },
    weapon    = { opt = "showVendorWeapon",  minZ = 0.85, sz = 21, spr = "IconSprites:Icon_MapNode_Map_Vendor_Weapon",         col = "ffff9f43", en = "Weapon Vendor",           de = "Waffenverkäufer" },
    vendor    = { opt = "showVendors",       minZ = 1.30, sz = 19, spr = "IconSprites:Icon_MapNode_Map_Vendor",                col = "ffffd166", en = "Vendor",                  de = "Händler" },
    trade     = { opt = "showVendorTrade",   minZ = 1.00, sz = 19, spr = "IconSprites:Icon_MapNode_Map_Vendor_Tradeskill",     col = "ffd9a066", en = "Tradeskill Vendor",       de = "Handwerkshändler" },
    mount     = { opt = "showVendorMount",   minZ = 0.80, sz = 21, spr = "IconSprites:Icon_MapNode_Map_Vendor_Mount",          col = "ff52ff9b", en = "Mount Vendor",            de = "Reittier-Händler" },
    housing   = { opt = "showVendorHousing", minZ = 0.85, sz = 21, spr = "IconSprites:Icon_MapNode_Map_Vendor_Housing",        col = "ffc792ff", en = "Housing Vendor",          de = "Housing-Händler" },
    special   = { opt = "showVendorSpecial", minZ = 0.95, sz = 20, spr = "IconSprites:Icon_MapNode_Map_Vendor_ElderGem",       col = "ffffe28a", en = "Special Vendor",          de = "Spezialhändler" },
    amp       = { opt = "showAmpReset",      minZ = 0.80, sz = 22, spr = "IconSprites:Icon_MapNode_Map_Trainer",               col = "ff3be0ff", en = "AMP Reset / Trainer",     de = "AMP-Reset / Trainer" },
    bank      = { opt = "showBank",          minZ = 0.80, sz = 22, spr = "IconSprites:Icon_MapNode_Map_Bank",                  col = "ffffd166", en = "Bank",                    de = "Bank" },
    auction   = { opt = "showAuction",       minZ = 0.80, sz = 22, spr = "IconSprites:Icon_MapNode_Map_AuctionHouse",          col = "ffffc857", en = "Auction House / CX",      de = "Auktionshaus / CX" },
    mail      = { opt = "showMail",          minZ = 1.25, sz = 17, spr = "IconSprites:Icon_MapNode_Map_Mailbox",               col = "ff9ee4ff", en = "Mailbox",                 de = "Briefkasten" },
    craft     = { opt = "showCraftStations", minZ = 1.00, sz = 20, spr = "IconSprites:Icon_MapNode_Map_Tradeskill",            col = "ffe8b86d", en = "Crafting / Rune Station", de = "Handwerks-/Runenstation" },
    dye       = { opt = "showDyeCostume",    minZ = 0.95, sz = 20, spr = "IconSprites:Icon_MapNode_Map_DyeSpecialist",         col = "ffff8ad4", en = "Dye / Costume",           de = "Farben & Kostüme" },
    bind      = { opt = "showBindPoints",    minZ = 0.95, sz = 20, spr = "IconSprites:Icon_MapNode_Map_Gate",                  col = "ff52ff9b", en = "Bind Point / Transmat",   de = "Bindepunkt / Transmat" },
    service   = { opt = "showCityServices",  minZ = 0.90, sz = 21, spr = "IconSprites:Icon_MapNode_Map_Contracts",             col = "ff70e8ff", en = "Service / Contracts",     de = "Verträge / Gildenregister" },
    challenge = { opt = "showChallenges",    minZ = 0.95, sz = 22, spr = "CRB_MinimapSprites:sprMM_TargetObjective",             col = "ffffb347", en = "Challenge",               de = "Herausforderung" },
    questhub  = { opt = "showQuestHubs",     minZ = 0.70, sz = 22, spr = "CRB_MinimapSprites:sprMM_QuestHub",                  col = "ffffe28a", en = "Quest Hub",               de = "Quest-Knotenpunkt" },
    path      = { opt = "showPathNodes",     minZ = 1.00, sz = 19, spr = "IconSprites:Icon_MapNode_Map_Explorer",              col = "ff6fe378", en = "Path Node",               de = "Pfad-Ziel" },
    worldboss = { opt = "showWorldBosses",   minZ = 0.35, sz = 26, spr = "CRB_MinimapSprites:sprMM_TargetCreature",            col = "ffff5c6c", en = "World Boss",              de = "Weltboss" },
}

-- Build spatial index for the 3,233 WorldMarkers ONCE (precomputed canvas coords + zone id + bucket!)
local function EnsureWorldMarkerIndex()
    if WM._wmIndexed then return end
    local wmData = OM.Data and OM.Data.WorldMarkers
    if not wmData or #wmData == 0 or not OM.Stitch then return end
    WM._wmIndexed = true
    local buckets = {}
    local bosses = {}
    for i = 1, #wmData do
        local m = wmData[i]
        local cx, cy = OM.Stitch.WorldToCanvas(m[2], m[3], m[4])
        if cx and cy then
            local wz = OM.Stitch.ZoneAtWorld(m[2], m[3], m[4])
            local entry = { m = m, cx = cx, cy = cy, zid = wz and wz.id or 0 }
            if m[1] == "worldboss" then
                bosses[#bosses + 1] = entry
            end
            local bx = math.floor(cx / 256)
            local by = math.floor(cy / 256)
            local bk = bx * 100 + by
            local list = buckets[bk]
            if not list then list = {} buckets[bk] = list end
            list[#list + 1] = entry
        end
    end
    WM._wmBuckets = buckets
    WM._wmBosses = bosses
end

-- Interactive marker button pool (pure Lua wrapper table around WildStar userdata Window!)
local function AcquireMarker(parent, idx)
    local slot = WM.markerPool[idx]
    if not slot then
        local btn = Apollo.LoadForm(OM.Addon.xmlDoc, "MapMarkerBtn", parent, OM.Addon)
        slot = {
            btn = btn,
            icon = btn:FindChild("Icon"),
            spr = nil,
            col = nil,
            tip = nil,
            shown = false,
        }
        WM.markerPool[idx] = slot
    end
    return slot
end

function WM.UpdateMarkers()
    local layer = OM.Addon.wndMarkers
    if not layer then return end
    local db = OM.DB or OM.DefaultSettings
    local view = WM.view
    local vw, vh = view.vw, view.vh
    local zoom = view.zoom
    local scale = (db.iconScale or 1.0)
    local iconZoomFloor = (db.iconsFrom and db.iconsFrom > 0) and db.iconsFrom or 0.0
    local minCx, minCy = OM.Stitch.ScreenToCanvas(-30, -30, view)
    local maxCx, maxCy = OM.Stitch.ScreenToCanvas(vw + 30, vh + 30, view)
    local idx = 0

    local function PlaceMarker(cx, cy, size, sprite, color, tooltip, data)
        if not cx or not cy then return end
        if cx < minCx or cx > maxCx or cy < minCy or cy > maxCy then return end
        local sx = (cx - view.cx) * zoom + vw * 0.5
        local sy = (cy - view.cy) * zoom + vh * 0.5
        idx = idx + 1
        local slot = AcquireMarker(layer, idx)
        local btn = slot.btn
        local hs = size * 0.5
        local x0, y0 = sx - hs, sy - hs
        local x1, y1 = sx + hs, sy + hs
        if not slot.x0 or math.abs(slot.x0 - x0) >= 0.5 or math.abs(slot.y0 - y0) >= 0.5 or math.abs(slot.sz - size) >= 0.5 then
            btn:SetAnchorOffsets(x0, y0, x1, y1)
            slot.x0, slot.y0, slot.sz = x0, y0, size
        end
        local icon = slot.icon
        if icon then
            local spr = sprite or "OM_Dot"
            if slot.spr ~= spr then
                icon:SetSprite(spr)
                slot.spr = spr
            end
            local col = color or "ffffffff"
            if slot.col ~= col then
                icon:SetBGColor(GetColor(col))
                slot.col = col
            end
        end
        local tip = tooltip or ""
        if slot.tip ~= tip then
            btn:SetTooltip(tip)
            slot.tip = tip
        end
        if slot.data ~= data then
            btn:SetData(data)
            slot.data = data
        end
        if not slot.shown then
            btn:Show(true)
            slot.shown = true
        end
    end

    -- 1. Dungeons, Raids, Adventures, Shiphands & Battlegrounds
    if db.showDungeons and zoom >= iconZoomFloor and OM.Data and OM.Data.Instances then
        for _, inst in ipairs(OM.Data.Instances) do
            local cx, cy = OM.Stitch.WorldToCanvas(inst.cont, inst.x, inst.y)
            if cx then
                local col = (inst.kind == "Raid" and OM.Colors.Raid)
                    or (inst.kind == "Adventure" and OM.Colors.Adventure)
                    or (inst.kind == "PvP" and "ffff6b81")
                    or (inst.kind == "Shiphand" and "ff9ee8ff")
                    or OM.Colors.Dungeon
                local lcol = OM.LevelColor(inst.minL, inst.maxL)
                local tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"%s\">%s  •  %s %d-%d</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Click to open interior map</P>",
                    col, OM.LocName(inst), lcol, inst.kind, OM.L("LVL"), inst.minL, inst.maxL)
                local sz = math.floor(20 * scale + 0.5)
                PlaceMarker(cx, cy, sz, "IconSprites:Icon_MapNode_Map_Portal", col, tip, { kind = "instance", item = inst })
            end
        end
    end

    -- 1b. Intercontinental Shuttle & Portal Endpoints (click to jump!)
    if db.showTransports and zoom >= math.max(0.2, iconZoomFloor) and zoom <= 1.4 and OM.Routes then
        for _, tr in ipairs(OM.Routes.GetAll()) do
            local fx, fy = OM.Stitch.WorldToCanvas(tr.fc, tr.fx, tr.fy)
            if fx then
                local col = (tr.fac == "Exile" and OM.Colors.Exile) or (tr.fac == "Dominion" and OM.Colors.Dominion) or OM.Colors.Contested
                local dest = OM.IsGerman() and tr.tDe or tr.tEn
                local tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s -> %s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Click to jump to destination</P>",
                    col, tr.kind, dest)
                PlaceMarker(fx, fy, math.floor(16 * scale + 0.5), "IconSprites:Icon_MapNode_Map_RapidTransport", col, tip, { kind = "transport", item = tr, isOrigin = true })
            end
        end
    end

    -- 2. Flight Masters (Taxis)
    local taxiFloor = (db.iconsFrom and db.iconsFrom > 0) and db.iconsFrom or 0.45
    local playerFac = nil
    if db.hideOtherFaction then
        local pu = GameLib.GetPlayerUnit()
        if pu and pu.GetFaction then pcall(function() playerFac = pu:GetFaction() end) end
    end
    if db.showTaxis and zoom >= taxiFloor and OM.Data and OM.Data.TaxiNodes then
        for _, t in pairs(OM.Data.TaxiNodes) do
            local facOk = true
            if db.hideOtherFaction and playerFac and t.fac and t.fac ~= 0 and t.fac ~= playerFac then
                facOk = false
            end
            local cx, cy = nil, nil
            if facOk then
                cx, cy = OM.Stitch.WorldToCanvas(t.cont, t.x, t.y)
            end
            if cx and cy then
                local learned = OM.Flights and OM.Flights.IsLearned(t.id)
                if not db.foundOnly or learned then
                    local isSel = OM.Flights and OM.Flights.selectedFrom and OM.Flights.selectedFrom.id == t.id
                    local col = isSel and "ffffd166" or (learned and "ff4ef2ff" or "ffc2d6e4")
                    local facTxt = (t.fac == 166 and "Dominion") or (t.fac == 167 and "Exile") or "Neutral"
                    local tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Taxi • %s\nClick two nodes to plan route</P>",
                        col, OM.LocName(t), facTxt)
                    local sprite = learned and "IconSprites:Icon_MapNode_Map_Taxi" or "IconSprites:Icon_MapNode_Map_Taxi_Undiscovered"
                    local sz = math.floor((isSel and 24 or 19) * scale + 0.5)
                    PlaceMarker(cx, cy, sz, sprite, col, tip, { kind = "taxi", item = t })
                end
            end
        end
    end

    -- 2b. Cached Townsfolk / Services / Gathering Nodes / Rares
    if zoom >= math.max(0.65, iconZoomFloor) and OM.Townsfolk and db.townsfolk then
        for _, tf in pairs(db.townsfolk) do
            local meta = OM.Townsfolk.Categories[tf.cat]
            if meta and db[meta.key] then
                local cx, cy = OM.Stitch.WorldToCanvas(tf.cont, tf.x, tf.y)
                if cx then
                    local tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">%s (Cached)</P>",
                        meta.color, tf.name or tf.cat, tf.cat)
                    PlaceMarker(cx, cy, math.floor(16 * scale + 0.5), meta.sprite, meta.color, tip, { kind = "townsfolk", item = tf })
                end
            end
        end
    end

    -- 2c. Real WildStar World Markers
    --     Zoomed far out (< 0.70x): ONLY iterate the tiny 50-item boss list instead of 180+ buckets!
    EnsureWorldMarkerIndex()
    local wmCap = (zoom < 0.90) and 60 or 110
    if zoom < 0.70 and iconZoomFloor == 0 then
        if db.showWorldBosses and WM._wmBosses and zoom >= 0.35 then
            local meta = kCatMeta.worldboss
            local fogOn = (db.fogOfWar == true)
            local bosses = WM._wmBosses
            for i = 1, #bosses do
                local entry = bosses[i]
                local fogOk = (not fogOn) or (entry.zid > 0 and OM.Stitch.IsZoneVisited(entry.zid))
                if fogOk and entry.cx >= minCx and entry.cx <= maxCx and entry.cy >= minCy and entry.cy <= maxCy then
                    local nm = entry.m[6]
                    if not entry._tip then
                        entry._tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">%s</P>",
                            meta.col, nm, meta.en)
                    end
                    if not entry._data then
                        entry._data = { kind = "worldmarker", item = entry.m, name = nm }
                    end
                    PlaceMarker(entry.cx, entry.cy, math.floor(meta.sz * scale + 0.5), meta.spr, meta.col, entry._tip, entry._data)
                end
            end
        end
    elseif WM._wmBuckets then
        local dcById, dcByTitle, dcProg = nil, nil, nil
        local clgDone = nil
        local dcSpots = OM.CharDB and OM.CharDB.collectedDcSpots
        if OM.Sync then
            dcById, dcByTitle, dcProg = OM.Sync.GetDatacubes()
            clgDone = OM.Sync.GetChallenges()
        end
        local playerFacCode = (playerFac == 167 and "E") or (playerFac == 166 and "D") or nil
        local playerPathType = nil
        if db.showPathNodes then
            pcall(function()
                if PlayerPathLib and PlayerPathLib.GetPlayerPathType then
                    playerPathType = PlayerPathLib.GetPlayerPathType()
                end
            end)
        end
        local fogOn = (db.fogOfWar == true)
        local wmCount = 0
        local bx0 = math.floor(minCx / 256)
        local bx1 = math.floor(maxCx / 256)
        local by0 = math.floor(minCy / 256)
        local by1 = math.floor(maxCy / 256)

        for bx = bx0, bx1 do
            if wmCount >= wmCap then break end
            for by = by0, by1 do
                if wmCount >= wmCap then break end
                local list = WM._wmBuckets[bx * 100 + by]
                if list then
                    for i = 1, #list do
                        if wmCount >= wmCap then break end
                        local entry = list[i]
                        local m = entry.m
                        local meta = kCatMeta[m[1]]
                        if meta and db[meta.opt] then
                            local minZ = (iconZoomFloor > 0) and iconZoomFloor or meta.minZ
                            if zoom >= minZ then
                                local mf = m[5]
                                if not (db.hideOtherFaction and playerFacCode and mf ~= "" and mf ~= playerFacCode) then
                                    local fogOk = (not fogOn) or (entry.zid > 0 and OM.Stitch.IsZoneVisited(entry.zid))
                                    if fogOk and entry.cx >= minCx and entry.cx <= maxCx and entry.cy >= minCy and entry.cy <= maxCy then
                                        local nm = m[6]
                                        local col = meta.col
                                        local catLbl = meta.en
                                        local skipMarker = false
                                        if m[1] == "path" and playerPathType ~= nil and nm then
                                            local nl = string.lower(nm)
                                            if string.find(nl, "explorer", 1, true) and playerPathType ~= 3 then
                                                skipMarker = true
                                            elseif string.find(nl, "settler", 1, true) and playerPathType ~= 1 then
                                                skipMarker = true
                                            elseif string.find(nl, "scientist", 1, true) and playerPathType ~= 2 then
                                                skipMarker = true
                                            elseif string.find(nl, "soldier", 1, true) and playerPathType ~= 0 then
                                                skipMarker = true
                                            end
                                        elseif m[1] == "datacube" and dcById then
                                            local rid = m[8]
                                            if dcSpots and OM.Sync and dcSpots[OM.Sync.DcSpotKey(m[2], m[3], m[4])] then
                                                skipMarker = true
                                            elseif rid and rid > 0 and dcById[rid] then
                                                skipMarker = true
                                            elseif dcByTitle and OM.Sync then
                                                local ne = OM.Sync.NormLoreTitle(m[6])
                                                local nd = OM.Sync.NormLoreTitle(m[7])
                                                if (ne and dcByTitle[ne]) or (nd and dcByTitle[nd]) then
                                                    skipMarker = true
                                                end
                                            end
                                            if not skipMarker and rid and rid > 0 and dcProg and dcProg[rid] then
                                                local p = dcProg[rid]
                                                catLbl = string.format("%s (%d/%d collected)", catLbl, p.done or 0, p.total or 0)
                                            end
                                        elseif m[1] == "challenge" and clgDone and m[8] and clgDone[m[8]] then
                                            col = "8852ff9b"
                                            catLbl = catLbl .. " (✓ Completed)"
                                        end
                                        if not skipMarker then
                                            -- Cache tooltip & data table directly on pre-indexed entry (0 GC churn!)
                                            local tipKey = col .. "|" .. catLbl
                                            if entry._tipKey ~= tipKey then
                                                entry._tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">%s</P>",
                                                    col, nm, catLbl)
                                                entry._tipKey = tipKey
                                            end
                                            if not entry._data then
                                                entry._data = { kind = "worldmarker", item = m, name = nm }
                                            end
                                            PlaceMarker(entry.cx, entry.cy, math.floor(meta.sz * scale + 0.5), meta.spr, col, entry._tip, entry._data)
                                            wmCount = wmCount + 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 2d. Pluggable Submodules (Events, QuestGivers catalog, and any third-party OpenMapAPI modules!)
    if OM.Modules and OM.Modules.EmitMarkers then
        OM.Modules.EmitMarkers(PlaceMarker, view, scale, playerFac, iconZoomFloor)
    end

    -- 3. Live Quest Objective / Turn-In / Public Event markers (distinct from Quest Giver '!' icons!)
    if db.showQuests and OM.Quests and OM.Quests.markers then
        for _, qm in ipairs(OM.Quests.markers) do
            local tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ffeaf6ff\">%s</P>",
                qm.color or "ffffd166", qm.title or "Quest", qm.sub or "")
            local sz = math.floor((qm.kind == "Quest" and 30 or 26) * scale + 0.5)
            PlaceMarker(qm.cx, qm.cy, sz, qm.icon or "CRB_MinimapSprites:sprMM_QuestTracked", qm.color or "ffffd166", tip, { kind = "quest", item = qm })
        end
    end

    -- 4. User Map Pins (always on top!)
    if db.showPins and db.pins then
        for _, pin in ipairs(db.pins) do
            local tip = string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Click to edit / set waypoint</P>",
                pin.color or "ff3be0ff", pin.note or "Map Pin")
            local sz = math.floor(24 * scale + 0.5)
            PlaceMarker(pin.cx, pin.cy, sz, "IconSprites:Icon_MapNode_Map_NavPoint", pin.color or "ff3be0ff", tip, { kind = "pin", item = pin })
        end
    end

    -- Only hide buttons that were actually shown in the previous pass!
    local prevMax = WM._lastActiveMarkers or #WM.markerPool
    for i = idx + 1, prevMax do
        local slot = WM.markerPool[i]
        if slot and slot.shown then
            slot.btn:Show(false)
            slot.shown = false
        end
    end
    WM._lastActiveMarkers = idx
    WM.activeMarkers = idx
end

function WM.UpdateCoords(sx, sy)
    local wnd = OM.Addon.wndCoords
    if not wnd then return end
    if not OM.DB or not OM.DB.showCoords then
        wnd:Show(false)
        return
    end
    wnd:Show(true)

    local pText = ""
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if pl then
        local zn = pl.zone and OM.LocName(pl.zone) or OM.LocName(pl.cont)
        pText = string.format("%s: %s (%.0f, %.0f)", OM.L("PLAYER"), zn, pl.x, pl.z)
    else
        pText = OM.L("PLAYER") .. ": —"
    end

    local cText = ""
    if sx and sy then
        local cx, cy = OM.Stitch.ScreenToCanvas(sx, sy, WM.view)
        local cont, wx, wz, z = OM.Stitch.CanvasToWorld(cx, cy)
        WM.lastCursorWorld = { cont = cont, x = wx, z = wz, zone = z, cx = cx, cy = cy }
        if cont then
            local zn = z and OM.LocName(z) or OM.LocName(cont)
            if z and z.minL and z.minL > 0 then
                zn = zn .. string.format(" [%d-%d]", z.minL, z.maxL)
            end
            cText = string.format("%s: %s (%.0f, %.0f)", OM.L("CURSOR"), zn, wx, wz)
        else
            cText = string.format("%s: Planet Nexus", OM.L("CURSOR"))
        end
    end

    local wpDist = OM.Nav and OM.Nav.GetWaypointDistanceText()
    if wpDist then
        cText = cText .. "   |   " .. wpDist
    end
    wnd:SetText(pText .. "     |     " .. cText)
end

-- Frame tick (~30-60 FPS while map is open)
function WM.Tick(dt)
    local wndMain = OM.Addon.wndMain
    if not wndMain or not wndMain:IsShown() then return end

    OM.Win.UpdateMoveFade(wndMain)

    if WM.glide then
        local g = WM.glide
        g.t = g.t + (dt or 0.033)
        local u = OM.Clamp(g.t / g.dur, 0, 1)
        -- Ease-out cubic
        local e = 1 - (1 - u) * (1 - u) * (1 - u)
        WM.view.cx = OM.Lerp(g.sx, g.tx, e)
        WM.view.cy = OM.Lerp(g.sy, g.ty, e)
        WM.view.zoom = OM.Lerp(g.sz, g.tz, e)
        WM.ClampView()
        WM.dirty = true
        if u >= 1 then
            WM.glide = nil
            if OM.DB then
                OM.DB.lastCx = WM.view.cx
                OM.DB.lastCy = WM.view.cy
                OM.DB.lastZoom = WM.view.zoom
            end
        end
    end

    -- Only animate overlay when a real dynamic animation is active!
    -- (Quest objective outlines/rings are static so they NEVER strobe/flicker at 12 Hz!)
    local now = os.clock() or 0
    local pingActive = (OM.Nav and OM.Nav.IsPingActive and OM.Nav.IsPingActive(now)) or false
    local hasAnim = pingActive
        or (OM.CharDB and OM.CharDB.waypoint ~= nil)
        or (OM.DB and OM.DB.showTransports and WM.view.zoom <= 1.25)
        or (OM.Flights and OM.Flights.activeRoute ~= nil)
    local animInterval = pingActive and 0.04 or 0.08
    if hasAnim and (now - (WM._lastAnimTs or 0)) >= animInterval then
        WM._lastAnimTs = now
        WM.overlayDirty = true
    end

    if WM.dirty and OM.Addon.wndCanvas then
        WM.dirty = false
        WM.overlayDirty = true
        WM.UpdateViewportSize()
        OM.Stitch.Render(OM.Addon.wndCanvas, WM.view)
        -- During rapid wheel-zooming, throttle marker button relayout to ~7 Hz (huge C++ UI speedup!)
        -- then immediately snap crisp once zooming stops.
        local isZooming = (now - (WM._lastZoomTs or 0)) < 0.16
        local mInterval = isZooming and 0.14 or 0.08
        if (now - (WM._lastMarkerTs or 0)) >= mInterval then
            WM._lastMarkerTs = now
            WM.UpdateMarkers()
        else
            WM._markersPending = true
        end
    elseif WM._markersPending and (now - (WM._lastMarkerTs or 0)) >= ((now - (WM._lastZoomTs or 0)) < 0.16 and 0.14 or 0.08) then
        WM._markersPending = false
        WM._lastMarkerTs = now
        WM.UpdateMarkers()
    end

    if WM.overlayDirty and OM.Addon.wndOverlay then
        WM.overlayDirty = false
        OM.Stitch.RenderOverlay(OM.Addon.wndOverlay, WM.view, OM.Addon.wndPlayer)
    end

    if OM.Debug and OM.Debug.enabled then
        OM.Debug.Update()
    end
end

-- Update coordinate readout box cleanly in native WildStar metal box
function WM.UpdateCoordsSplit(sx, sy)
    local wnd = OM.Addon.wndCoords
    if not wnd then return end
    WM.UpdateCoords(sx, sy)
end
