-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Stitch.lua
-- Seamless Planet Nexus stitched map canvas engine:
--   Render(wndCanvas, view)         -> static/semi-static map art, zones, labels, Nemesis, sketch
--   RenderOverlay(wndOverlay, view) -> ultra-fast dynamic layer: hover highlight, waypoint pulse &
--                                      offscreen edge arrow, animated routes, group/friends, player
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Stitch = {}
OM.Stitch = Stitch

Stitch.contById = {}
Stitch.contByKey = {}
Stitch.contByWorldId = {}
Stitch.zoneById = {}
Stitch.zoneByFolder = {}
Stitch.outdoorZones = {}
Stitch.interiorZones = {}
Stitch.visibleZoneCount = 0
Stitch.visiblePixieCount = 0
Stitch.overlayPixieCount = 0
Stitch._countingOverlay = false
Stitch.lastRenderMs = 0
Stitch.lastOverlayMs = 0
Stitch.lastDrawMode = {}
Stitch.lastPlayerScreen = nil

local kWorldW = 4680.0
local kWorldH = 2480.0

function Stitch.Init()
    local D = OM.Data
    if not D then return end
    kWorldW = D.WORLD_W or 4680.0
    kWorldH = D.WORLD_H or 2480.0

    Stitch.contById = {}
    Stitch.contByKey = {}
    Stitch.contByWorldId = {}
    for _, c in ipairs(D.Continents or {}) do
        Stitch.contById[c.id] = c
        Stitch.contByKey[c.key] = c
        for _, wid in ipairs(c.worldIds or {}) do
            Stitch.contByWorldId[wid] = c
        end
    end

    Stitch.zoneById = {}
    Stitch.zoneByFolder = {}
    Stitch.outdoorZones = {}
    Stitch.interiorZones = {}
    Stitch.caveZones = {}
    Stitch._isIntZone = {}
    Stitch._zoneRect = {}
    Stitch._zoneBox = {}
    Stitch._poiCoords = {}

    for _, z in ipairs(D.Zones or {}) do
        Stitch.zoneById[z.id] = z
        Stitch.zoneByFolder[string.lower(z.folder)] = z
        if z.spr and z.spr ~= "" and Stitch.contById[z.cont] then
            Stitch.outdoorZones[#Stitch.outdoorZones + 1] = z
        elseif z.tex and z.tex ~= "" then
            Stitch.interiorZones[#Stitch.interiorZones + 1] = z
            if z.parent and z.parent ~= 0 then
                Stitch._isIntZone[z.id] = true
            end
            if z.cont and z.cont > 0 and z.parent and z.parent ~= 0 and Stitch.contById[z.cont] then
                Stitch.caveZones[#Stitch.caveZones + 1] = z
            end
        end
        local c = Stitch.contById[z.cont]
        if c then
            if z.iwx0 then
                Stitch._zoneRect[z.id] = {
                    c.cx + (z.iwx0 - c.wx0) * c.scale, c.cy + (z.iwz0 - c.wz0) * c.scale,
                    c.cx + (z.iwx1 - c.wx0) * c.scale, c.cy + (z.iwz1 - c.wz0) * c.scale,
                }
            end
            if z.wx0 then
                Stitch._zoneBox[z.id] = {
                    c.cx + (z.wx0 - c.wx0) * c.scale, c.cy + (z.wz0 - c.wz0) * c.scale,
                    c.cx + (z.wx1 - c.wx0) * c.scale, c.cy + (z.wz1 - c.wz0) * c.scale,
                }
            end
        end
    end

    -- Precompute POI canvas coordinates ONCE (zero WorldToCanvas calls during pan/zoom!)
    for i = 1, #(D.POIs or {}) do
        local p = D.POIs[i]
        local c = Stitch.contById[p.cont]
        if c then
            Stitch._poiCoords[i] = { c.cx + (p.x - c.wx0) * c.scale, c.cy + (p.y - c.wz0) * c.scale }
        end
    end

    table.sort(Stitch.outdoorZones, function(a, b)
        local ra = (a.city and 3) or (a.parent ~= 0 and 2) or 1
        local rb = (b.city and 3) or (b.parent ~= 0 and 2) or 1
        if ra ~= rb then return ra < rb end
        return a.id < b.id
    end)
end

-- Auto-find a non-overlapping spot on Planet Nexus for a custom continent of size (w, h)
local function FindFreeContinentSlot(w, h)
    local gap = 140.0
    local maxRight = 0.0
    local minY = 120.0
    for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
        local r = (c.compCx or 0) + (c.compCw or 0)
        if r > maxRight then maxRight = r end
    end
    local px = maxRight + gap
    local py = minY
    -- Expand dynamic world bounds cleanly so clamping & ResetWorldView include the new continent
    if OM.Data then
        OM.Data.WORLD_W = math.max(OM.Data.WORLD_W or 4680.0, px + w + 140.0)
        OM.Data.WORLD_H = math.max(OM.Data.WORLD_H or 2480.0, py + h + 140.0)
        kWorldW = OM.Data.WORLD_W
        kWorldH = OM.Data.WORLD_H
    end
    return px, py
end

-- Register a custom continent/island dynamically (from a plugin addon or RuntimeData)
function Stitch.RegisterContinent(def)
    if type(def) ~= "table" or not def.id or not OM.Data then return false end
    OM.Data.Continents = OM.Data.Continents or {}
    -- Replace if same id already exists
    local existingIdx = nil
    for i, c in ipairs(OM.Data.Continents) do
        if c.id == def.id then existingIdx = i break end
    end

    local wx0 = tonumber(def.wx0) or -2048.0
    local wz0 = tonumber(def.wz0) or -2048.0
    local wx1 = tonumber(def.wx1) or 2048.0
    local wz1 = tonumber(def.wz1) or 2048.0
    local sc  = tonumber(def.scale) or 0.10
    local cwx0 = tonumber(def.compWx0) or wx0
    local cwz0 = tonumber(def.compWz0) or wz0
    local cwx1 = tonumber(def.compWx1) or wx1
    local cwz1 = tonumber(def.compWz1) or wz1

    local ccw = tonumber(def.compCw) or ((cwx1 - cwx0) * sc)
    local cch = tonumber(def.compCh) or ((cwz1 - cwz0) * sc)
    local ccx, ccy = tonumber(def.compCx), tonumber(def.compCy)
    if not ccx or not ccy then
        ccx, ccy = FindFreeContinentSlot(ccw, cch)
    else
        OM.Data.WORLD_W = math.max(OM.Data.WORLD_W or 4680.0, ccx + ccw + 140.0)
        OM.Data.WORLD_H = math.max(OM.Data.WORLD_H or 2480.0, ccy + cch + 140.0)
        kWorldW = OM.Data.WORLD_W
        kWorldH = OM.Data.WORLD_H
    end

    local entry = {
        id         = def.id,
        key        = def.key or ("Custom_" .. tostring(def.id)),
        sprite     = def.sprite or "",
        holoSprite = def.holoSprite or def.sprite or "",
        nameEn     = def.nameEn or def.nameDe or def.key or ("Custom Map " .. tostring(def.id)),
        nameDe     = def.nameDe or def.nameEn or def.key or ("Custom Map " .. tostring(def.id)),
        subEn      = def.subEn or "Custom Continent",
        subDe      = def.subDe or "Eigener Kontinent",
        faction    = def.faction or "Contested",
        worldIds   = def.worldIds or {},
        scale      = sc,
        wx0 = wx0, wz0 = wz0, wx1 = wx1, wz1 = wz1,
        cx  = ccx + (wx0 - cwx0) * sc,
        cy  = ccy + (wz0 - cwz0) * sc,
        cw  = (wx1 - wx0) * sc,
        ch  = (wz1 - wz0) * sc,
        compCx = ccx, compCy = ccy, compCw = ccw, compCh = cch,
        compWx0 = cwx0, compWz0 = cwz0, compWx1 = cwx1, compWz1 = cwz1,
        glow       = def.glow or { 80, 230, 255 },
        isCustom   = true,
        noFrame    = (def.noFrame == true),
    }

    if existingIdx then
        OM.Data.Continents[existingIdx] = entry
    else
        OM.Data.Continents[#OM.Data.Continents + 1] = entry
    end
    Stitch.contById[entry.id] = entry
    Stitch.contByKey[entry.key] = entry
    for _, wid in ipairs(entry.worldIds) do
        Stitch.contByWorldId[wid] = entry
    end
    if OM.WorldMap then OM.WorldMap.RequestRender() end
    OM.Fire("CUSTOM_MAP_ADDED", "continent", entry)
    return true, entry
end

-- Register a custom outdoor zone / subzone / city (with optional hex strips for zero-black-box zoom!)
function Stitch.RegisterZone(def)
    if type(def) ~= "table" or not def.id or not OM.Data then return false end
    OM.Data.Zones = OM.Data.Zones or {}
    local wx0 = tonumber(def.wx0) or 0
    local wz0 = tonumber(def.wz0) or 0
    local wx1 = tonumber(def.wx1) or (wx0 + 1024)
    local wz1 = tonumber(def.wz1) or (wz0 + 1024)
    local entry = {
        id     = def.id,
        folder = def.folder or ("CustomZone_" .. tostring(def.id)),
        cont   = tonumber(def.cont) or 0,
        parent = tonumber(def.parent) or 0,
        city   = (def.city == true),
        wx0 = wx0, wz0 = wz0, wx1 = wx1, wz1 = wz1,
        iwx0 = tonumber(def.iwx0) or wx0,
        iwz0 = tonumber(def.iwz0) or wz0,
        iwx1 = tonumber(def.iwx1) or wx1,
        iwz1 = tonumber(def.iwz1) or wz1,
        en     = def.en or def.nameEn or def.de or def.folder or ("Zone " .. tostring(def.id)),
        de     = def.de or def.nameDe or def.en or def.folder or ("Zone " .. tostring(def.id)),
        spr    = def.spr or def.sprite or "",
        tex    = def.tex or "",
        minL   = tonumber(def.minL) or 0,
        maxL   = tonumber(def.maxL) or 0,
        fac    = def.fac or "",
        wid    = tonumber(def.wid) or 0,
        isCustom = true,
    }

    -- Replace or append in Zones table
    local replaced = false
    for i, z in ipairs(OM.Data.Zones) do
        if z.id == entry.id then
            OM.Data.Zones[i] = entry
            replaced = true
            break
        end
    end
    if not replaced then
        OM.Data.Zones[#OM.Data.Zones + 1] = entry
    end

    -- Optional tight strip mask for seamless zero-black-box zoom fade-in
    if type(def.strips) == "table" and #def.strips > 0 then
        OM.Data.HexStrips = OM.Data.HexStrips or {}
        OM.Data.HexStrips[entry.id] = def.strips
    end

    Stitch.zoneById[entry.id] = entry
    Stitch.zoneByFolder[string.lower(entry.folder)] = entry
    -- Rebuild outdoor/interior list cleanly
    if entry.spr ~= "" and Stitch.contById[entry.cont] then
        local found = false
        for i, oz in ipairs(Stitch.outdoorZones) do
            if oz.id == entry.id then Stitch.outdoorZones[i] = entry found = true break end
        end
        if not found then Stitch.outdoorZones[#Stitch.outdoorZones + 1] = entry end
        table.sort(Stitch.outdoorZones, function(a, b)
            local ra = (a.city and 3) or (a.parent ~= 0 and 2) or 1
            local rb = (b.city and 3) or (b.parent ~= 0 and 2) or 1
            if ra ~= rb then return ra < rb end
            return a.id < b.id
        end)
    else
        local found = false
        for i, iz in ipairs(Stitch.interiorZones) do
            if iz.id == entry.id then Stitch.interiorZones[i] = entry found = true break end
        end
        if not found then Stitch.interiorZones[#Stitch.interiorZones + 1] = entry end
    end

    if OM.WorldMap then OM.WorldMap.RequestRender() end
    OM.Fire("CUSTOM_MAP_ADDED", "zone", entry)
    return true, entry
end

-- Register a custom Dungeon / Raid / Adventure / Interior map (with optional floors list!)
function Stitch.RegisterInstance(def)
    if type(def) ~= "table" or not def.zoneId or not OM.Data then return false end
    OM.Data.Instances = OM.Data.Instances or {}
    local entry = {
        zoneId = def.zoneId,
        folder = def.folder or ("CustomInst_" .. tostring(def.zoneId)),
        kind   = def.kind or "Dungeon",
        cont   = tonumber(def.cont) or 0,
        x      = tonumber(def.x) or 0,
        y      = tonumber(def.y) or 0,
        minL   = tonumber(def.minL) or 1,
        maxL   = tonumber(def.maxL) or 50,
        en     = def.en or def.nameEn or def.de or def.folder or "Custom Dungeon",
        de     = def.de or def.nameDe or def.en or def.folder or "Custom Dungeon",
        floors = def.floors or {},
        isCustom = true,
    }
    -- Also ensure zoneById knows its sprite if supplied
    if def.sprite or def.spr then
        Stitch.RegisterZone({
            id     = entry.zoneId,
            folder = entry.folder,
            cont   = 0,
            en     = entry.en,
            de     = entry.de,
            spr    = def.sprite or def.spr,
            tex    = def.tex or "",
            minL   = entry.minL,
            maxL   = entry.maxL,
            fac    = entry.kind,
        })
    end
    for i, inst in ipairs(OM.Data.Instances) do
        if inst.zoneId == entry.zoneId then
            OM.Data.Instances[i] = entry
            if OM.WorldMap then OM.WorldMap.RequestRender() end
            return true, entry
        end
    end
    OM.Data.Instances[#OM.Data.Instances + 1] = entry
    if OM.WorldMap then OM.WorldMap.RequestRender() end
    OM.Fire("CUSTOM_MAP_ADDED", "instance", entry)
    return true, entry
end

function Stitch.WorldToCanvas(contId, wx, wz)
    local c = Stitch.contById[contId]
    if not c then return nil, nil end
    return c.cx + (wx - c.wx0) * c.scale, c.cy + (wz - c.wz0) * c.scale
end

function Stitch.ContinentAtCanvas(cx, cy)
    local best, bestArea = nil, math.huge
    for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
        if cx >= c.compCx and cx <= c.compCx + c.compCw and cy >= c.compCy and cy <= c.compCy + c.compCh then
            local a = c.cw * c.ch
            if a < bestArea then
                best = c
                bestArea = a
            end
        end
    end
    return best
end

function Stitch.CanvasToWorld(cx, cy)
    local c = Stitch.ContinentAtCanvas(cx, cy)
    if not c then return nil, nil, nil, nil end
    local wx = c.wx0 + (cx - c.cx) / c.scale
    local wz = c.wz0 + (cy - c.cy) / c.scale
    local z = Stitch.ZoneAtWorld(c.id, wx, wz)
    return c, wx, wz, z
end

function Stitch.ZoneAtWorld(contId, wx, wz)
    local best, bestRank = nil, -1
    for i = 1, #Stitch.outdoorZones do
        local z = Stitch.outdoorZones[i]
        if z.cont == contId and wx >= z.wx0 and wx <= z.wx1 and wz >= z.wz0 and wz <= z.wz1 then
            local rank = (z.city and 3) or (z.parent ~= 0 and 2) or 1
            local area = (z.wx1 - z.wx0) * (z.wz1 - z.wz0)
            local score = rank * 1e12 - area
            if score > bestRank then
                best = z
                bestRank = score
            end
        end
    end
    return best
end

function Stitch.ZoneRectOnCanvas(z)
    local cached = Stitch._zoneRect and Stitch._zoneRect[z.id]
    if cached then return cached[1], cached[2], cached[3], cached[4] end
    local c = Stitch.contById[z.cont]
    if not c then return nil end
    return c.cx + (z.iwx0 - c.wx0) * c.scale, c.cy + (z.iwz0 - c.wz0) * c.scale,
           c.cx + (z.iwx1 - c.wx0) * c.scale, c.cy + (z.iwz1 - c.wz0) * c.scale
end

function Stitch.ZoneBoxOnCanvas(z)
    local cached = Stitch._zoneBox and Stitch._zoneBox[z.id]
    if cached then return cached[1], cached[2], cached[3], cached[4] end
    local c = Stitch.contById[z.cont]
    if not c then return nil end
    return c.cx + (z.wx0 - c.wx0) * c.scale, c.cy + (z.wz0 - c.wz0) * c.scale,
           c.cx + (z.wx1 - c.wx0) * c.scale, c.cy + (z.wz1 - c.wz0) * c.scale
end

function Stitch.MarkZoneVisited(zoneId)
    if not zoneId or not OM.CharDB then return end
    OM.CharDB.visitedZones = OM.CharDB.visitedZones or {}
    OM.CharDB.visitedZones[zoneId] = true
end

function Stitch.IsZoneVisited(zoneId)
    return OM.CharDB and OM.CharDB.visitedZones and OM.CharDB.visitedZones[zoneId] == true
end

function Stitch.GetCurrentPlayerLocation()
    local u = GameLib.GetPlayerUnit()
    if not u then return nil end
    local pos = u:GetPosition()
    if not pos then return nil end
    local cont = nil
    local wid = nil
    pcall(function() wid = GameLib.GetCurrentWorldId() end)
    if wid and Stitch.contByWorldId[wid] then
        cont = Stitch.contByWorldId[wid]
    end
    if not cont then
        local zmap = nil
        pcall(function() zmap = GameLib.GetCurrentZoneMap() end)
        if zmap and zmap.id and Stitch.zoneById[zmap.id] then
            cont = Stitch.contById[Stitch.zoneById[zmap.id].cont]
        elseif zmap and zmap.strFolder then
            local z = Stitch.zoneByFolder[string.lower(zmap.strFolder)]
            if z then cont = Stitch.contById[z.cont] end
        end
    end
    if not cont then return nil end
    local cx, cy = Stitch.WorldToCanvas(cont.id, pos.x, pos.z)
    local z = Stitch.ZoneAtWorld(cont.id, pos.x, pos.z)
    if z then Stitch.MarkZoneVisited(z.id) end
    local heading = 0
    local f = u:GetFacing()
    if f then
        -- WildStar AddPixie fRotation is in RADIANS (clockwise; verified from AbilityAMPs/Crafting.lua)
        heading = math.atan2(f.x, -f.z)
    end
    return {
        cont = cont,
        zone = z,
        x = pos.x,
        y = pos.y,
        z = pos.z,
        cx = cx,
        cy = cy,
        heading = heading,
        worldId = wid or 0,
    }
end

function Stitch.CanvasToScreen(cx, cy, view)
    return (cx - view.cx) * view.zoom + view.vw * 0.5, (cy - view.cy) * view.zoom + view.vh * 0.5
end

function Stitch.ScreenToCanvas(sx, sy, view)
    return (sx - view.vw * 0.5) / view.zoom + view.cx, (sy - view.vh * 0.5) / view.zoom + view.cy
end

-- Reusable zero-allocation pixie templates (~90% less Lua GC churn while zooming & panning!)
local kSprOff  = { 0, 0, 0, 0 }
local kSprLoc  = { fPoints = { 0, 0, 0, 0 }, nOffsets = kSprOff }
local kSprPix  = { strSprite = "", loc = kSprLoc, cr = "ffffffff", fRotation = 0 }

local kLineOff = { 0, 0, 0, 0 }
local kLineLoc = { fPoints = { 0, 0, 0, 0 }, nOffsets = kLineOff }
local kLinePix = { bLine = true, fWidth = 2.0, loc = kLineLoc, cr = "ffffffff" }

local kTxtOff  = { 0, 0, 0, 0 }
local kTxtLoc  = { fPoints = { 0, 0, 0, 0 }, nOffsets = kTxtOff }
local kTxtFlags = { DT_CENTER = true, DT_VCENTER = true, DT_SINGLELINE = true }
local kTxtPix  = { strText = "", strFont = "CRB_InterfaceMedium_B", loc = kTxtLoc, crText = "ffffffff", flagsText = kTxtFlags }

local function AddSpritePixie(wnd, sprite, x0, y0, x1, y1, color, rot)
    kSprOff[1], kSprOff[2], kSprOff[3], kSprOff[4] = x0, y0, x1, y1
    kSprPix.strSprite = sprite
    kSprPix.cr = color or "ffffffff"
    kSprPix.fRotation = rot or 0
    wnd:AddPixie(kSprPix)
    if Stitch._countingOverlay then
        Stitch.overlayPixieCount = Stitch.overlayPixieCount + 1
    else
        Stitch.visiblePixieCount = Stitch.visiblePixieCount + 1
    end
end

local function AddLinePixie(wnd, x0, y0, x1, y1, color, width)
    kLineOff[1], kLineOff[2], kLineOff[3], kLineOff[4] = x0, y0, x1, y1
    kLinePix.fWidth = width or 2.0
    kLinePix.cr = color or "ffffffff"
    wnd:AddPixie(kLinePix)
    if Stitch._countingOverlay then
        Stitch.overlayPixieCount = Stitch.overlayPixieCount + 1
    else
        Stitch.visiblePixieCount = Stitch.visiblePixieCount + 1
    end
end

local function AddTextPixie(wnd, text, x0, y0, x1, y1, font, color, flags)
    kTxtOff[1], kTxtOff[2], kTxtOff[3], kTxtOff[4] = x0, y0, x1, y1
    kTxtPix.strText = text or ""
    kTxtPix.strFont = font or "CRB_InterfaceMedium_B"
    kTxtPix.crText = color or "ffffffff"
    kTxtPix.flagsText = flags or kTxtFlags
    wnd:AddPixie(kTxtPix)
    if Stitch._countingOverlay then
        Stitch.overlayPixieCount = Stitch.overlayPixieCount + 1
    else
        Stitch.visiblePixieCount = Stitch.visiblePixieCount + 1
    end
end

-- Static/semi-static map art pass (only runs when view, settings, pins/sketch change!)
function Stitch.Render(wndCanvas, view)
    if not wndCanvas or not view then return end
    local t0 = os.clock() or 0
    local db = OM.DB or OM.DefaultSettings
    wndCanvas:DestroyAllPixies()
    Stitch.visibleZoneCount = 0
    Stitch.visiblePixieCount = 0
Stitch.overlayPixieCount = 0
Stitch._countingOverlay = false

    local vw, vh = view.vw, view.vh
    local zoom = view.zoom
    if vw <= 2 or vh <= 2 then return end

    -- 1. Backdrop
    AddSpritePixie(wndCanvas, "OM_NexusBackdrop", 0, 0, vw, vh, "ffffffff")

    -- 2. Optional holographic grid
    if db.showGrid then
        local step = (zoom < 0.5 and 512) or (zoom < 1.2 and 256) or 128
        local minCx, minCy = Stitch.ScreenToCanvas(0, 0, view)
        local maxCx, maxCy = Stitch.ScreenToCanvas(vw, vh, view)
        local startX = math.floor(minCx / step) * step
        local startY = math.floor(minCy / step) * step
        local gridCol = OM.HexAlpha("1a5a7a", zoom < 0.5 and 0.28 or 0.16)
        local count = 0
        for gx = startX, maxCx, step do
            if count > 20 then break end
            local sx = Stitch.CanvasToScreen(gx, 0, view)
            AddLinePixie(wndCanvas, sx, 0, sx, vh, gridCol, 1.0)
            count = count + 1
        end
        count = 0
        for gy = startY, maxCy, step do
            if count > 20 then break end
            local _, sy = Stitch.CanvasToScreen(0, gy, view)
            AddLinePixie(wndCanvas, 0, sy, vw, sy, gridCol, 1.0)
            count = count + 1
        end
    end

    -- 3. Runtime-safe Continent Cards (draws directly from UI\Maps\...\UI_CRB_Revealed*.tex!)
    --    Each continent sits cleanly inside its own glowing frame on Planet Nexus — zero NCSoft
    --    textures shipped, zero black-box overlap between neighboring zones!
    local artMode = db.artMode or "terrain"
    local fogOn = (db.fogOfWar == true)
    local baseAlpha = db.continentAlpha or 1.0
    local br = OM.Clamp(db.brightness or 1.0, 0.35, 1.4)
    local brByte = math.floor(math.min(1.0, br) * 255 + 0.5)
    local brRgb = string.format("%02x%02x%02x", brByte, brByte, brByte)

    local contColor = OM.HexAlpha(brRgb, baseAlpha)
    for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
        -- Farside's raw .tex has a pitch-black square background; draw it via zero-black-box
        -- hex strips in Step 4 instead so the moon floats cleanly in space!
        -- When Gebiets-Nebel (fogOfWar) is ON, hide full continent textures so ONLY discovered
        -- zones appear through the fog!
        local x0, y0 = Stitch.CanvasToScreen(c.compCx, c.compCy, view)
        local x1, y1 = Stitch.CanvasToScreen(c.compCx + c.compCw, c.compCy + c.compCh, view)
        if x1 >= -20 and x0 <= vw + 20 and y1 >= -20 and y0 <= vh + 20 then
            -- Keep the continent background visible even when Gebiets-Nebel (fogOfWar) is ON!
            -- Unvisited zones are covered with dark fog tiles in Step 4 (just like the original game).
            if c.key ~= "Farside" and not c.noFrame and c.sprite and c.sprite ~= "" then
                local spr = (artMode == "holo" and c.holoSprite and c.holoSprite ~= "") and c.holoSprite or c.sprite
                AddSpritePixie(wndCanvas, spr, x0, y0, x1, y1, contColor)
            end
        end
    end

    -- 4. Zero-black-box outdoor zone fade-in using pure-integer hex strips (Data/HexStrips.lua)!
    --    When fogOfWar is ON:
    --      Pass A: cover every UNVISITED zone's exact landmass strips with dark fog tiles ("e8050910").
    --      Pass B: draw every VISITED zone's sharp color strips ON TOP so discovered borders stay crisp!
    local hexStrips = OM.Data and OM.Data.HexStrips
    if hexStrips then
        local zDetailAlpha = OM.Clamp(db.zoneDetailAlpha or 1.0, 0.0, 1.0)
        local fadeBase = 0.0
        if fogOn then
            fadeBase = zDetailAlpha * baseAlpha
        elseif db.showZoneArt and zoom >= 0.85 then
            -- Keep ultra-fast continent textures (6 draw calls!) below 0.85x,
            -- then smoothly fade in crisp 2048x2048 zone strips!
            fadeBase = OM.Smoothstep(0.85, 1.18, zoom) * zDetailAlpha
            if artMode == "blend" then
                fadeBase = fadeBase * 0.80
            end
        end
        local unexp = db.unexplored or "show"
        local dimByte = math.floor(math.min(1.0, br * 0.52) * 255 + 0.5)
        local dimRgb = string.format("%02x%02x%02x", dimByte, dimByte, dimByte)

        local function DrawZoneStrips(z, colHex)
            local strips = hexStrips[z.id]
            if not strips or #strips == 0 then return false end
            local rx0, ry0, rx1, ry1 = Stitch.ZoneRectOnCanvas(z)
            if not rx0 then return false end
            local sx0, sy0 = Stitch.CanvasToScreen(rx0, ry0, view)
            local sx1, sy1 = Stitch.CanvasToScreen(rx1, ry1, view)
            if sx1 < -16 or sx0 > vw + 16 or sy1 < -16 or sy0 > vh + 16 then return false end
            local sw = sx1 - sx0
            local sh = sy1 - sy0
            local drew = false
            for j = 1, #strips do
                local st = strips[j]
                local px0 = sx0 + st[2] * sw
                local py0 = sy0 + st[3] * sh
                local px1 = sx0 + st[4] * sw
                local py1 = sy0 + st[5] * sh + 0.65
                if px1 >= -2 and px0 <= vw + 2 and py1 >= -2 and py0 <= vh + 2 and (px1 - px0) >= 1.5 and (py1 - py0) >= 1.5 then
                    AddSpritePixie(wndCanvas, colHex and "OM_White" or st[1], px0, py0, px1, py1, colHex or OM.HexAlpha(brRgb, fadeBase))
                    drew = true
                end
            end
            return drew
        end

        if fogOn then
            local fogCol = OM.HexAlpha("050910", 0.90)
            local visCol = OM.HexAlpha(brRgb, math.max(0.85, fadeBase))
            -- Pass A: cover unvisited zones with dark fog tiles (exact landmass silhouette!)
            for i = 1, #Stitch.outdoorZones do
                local z = Stitch.outdoorZones[i]
                local isFarside = (z.cont == 19)
                if not (isFarside and zoom < 0.45 and z.id ~= 28) then
                    if not Stitch.IsZoneVisited(z.id) then
                        if DrawZoneStrips(z, fogCol) then
                            Stitch.visibleZoneCount = Stitch.visibleZoneCount + 1
                        end
                    end
                end
            end
            -- Pass B: draw visited/discovered zones brightly ON TOP of fog!
            for i = 1, #Stitch.outdoorZones do
                local z = Stitch.outdoorZones[i]
                local isFarside = (z.cont == 19)
                if not (isFarside and zoom < 0.45 and z.id ~= 28) then
                    if Stitch.IsZoneVisited(z.id) then
                        local strips = hexStrips[z.id]
                        local rx0, ry0, rx1, ry1 = Stitch.ZoneRectOnCanvas(z)
                        if strips and rx0 then
                            local sx0, sy0 = Stitch.CanvasToScreen(rx0, ry0, view)
                            local sx1, sy1 = Stitch.CanvasToScreen(rx1, ry1, view)
                            if sx1 >= -16 and sx0 <= vw + 16 and sy1 >= -16 and sy0 <= vh + 16 then
                                local sw, sh = sx1 - sx0, sy1 - sy0
                                local useFull = (zoom >= 1.15) and (z.spr and z.spr ~= "")
                                            and (sx0 <= 0 and sx1 >= vw and sy0 <= 0 and sy1 >= vh)
                                Stitch.lastDrawMode[z.id] = useFull and "FULL2048" or "STRIPS"
                                if useFull then
                                    AddSpritePixie(wndCanvas, z.spr, sx0, sy0, sx1, sy1, visCol)
                                else
                                    for j = 1, #strips do
                                        local st = strips[j]
                                        local px0 = sx0 + st[2] * sw
                                        local py0 = sy0 + st[3] * sh
                                        local px1 = sx0 + st[4] * sw
                                        local py1 = sy0 + st[5] * sh + 0.65
                                        if px1 >= -2 and px0 <= vw + 2 and py1 >= -2 and py0 <= vh + 2 and (px1 - px0) >= 3.0 and (py1 - py0) >= 2.5 then
                                            AddSpritePixie(wndCanvas, st[1], px0, py0, px1, py1, visCol)
                                        end
                                    end
                                end
                                Stitch.visibleZoneCount = Stitch.visibleZoneCount + 1
                            end
                        end
                    end
                end
            end
        else
            for i = 1, #Stitch.outdoorZones do
                local z = Stitch.outdoorZones[i]
                local strips = hexStrips[z.id]
                if strips and #strips > 0 then
                    local isFarside = (z.cont == 19)
                    -- When zoomed far out, skip tiny Farside subzone strips so only main Farside moon draws
                    local skipFarSub = (isFarside and zoom < 0.45 and z.id ~= 28)
                    local visited = Stitch.IsZoneVisited(z.id)
                    local za = isFarside and (skipFarSub and 0 or baseAlpha) or fadeBase
                    if isFarside and not db.showZoneArt and z.id ~= 28 then
                        za = 0
                    end
                    local rgb = brRgb
                    if not visited and not isFarside then
                        if unexp == "hide" then
                            za = 0
                        elseif unexp == "dim" then
                            za = za * 0.45
                            rgb = dimRgb
                        end
                    end
                    if za > 0.02 then
                        local rx0, ry0, rx1, ry1 = Stitch.ZoneRectOnCanvas(z)
                        if rx0 then
                            local sx0, sy0 = Stitch.CanvasToScreen(rx0, ry0, view)
                            local sx1, sy1 = Stitch.CanvasToScreen(rx1, ry1, view)
                            if sx1 >= -16 and sx0 <= vw + 16 and sy1 >= -16 and sy0 <= vh + 16 then
                                local sw = sx1 - sx0
                                local sh = sy1 - sy0
                                local zCol = OM.HexAlpha(rgb, za)
                                local drew = false
                                -- When zoomed deep inside a zone (filling the viewport), draw the single
                                -- full-frame 2048x2048 OM_Zone_* sprite instead of horizontal sub-strips:
                                -- eliminates horizontal strip seams AND Stretchy="1" sub-rect UV drift!
                                local useFull = (zoom >= 1.15) and (z.spr and z.spr ~= "")
                                            and (sx0 <= 0 and sx1 >= vw and sy0 <= 0 and sy1 >= vh)
                                Stitch.lastDrawMode[z.id] = useFull and "FULL2048" or "STRIPS"
                                if useFull then
                                    AddSpritePixie(wndCanvas, z.spr, sx0, sy0, sx1, sy1, zCol)
                                    drew = true
                                elseif sw >= 48 and sh >= 48 then
                                    for j = 1, #strips do
                                        local st = strips[j]
                                        local px0 = sx0 + st[2] * sw
                                        local py0 = sy0 + st[3] * sh
                                        local px1 = sx0 + st[4] * sw
                                        local py1 = sy0 + st[5] * sh + 0.65
                                        if px1 >= -2 and px0 <= vw + 2 and py1 >= -2 and py0 <= vh + 2 and (px1 - px0) >= 3.0 and (py1 - py0) >= 2.5 then
                                            AddSpritePixie(wndCanvas, st[1], px0, py0, px1, py1, zCol)
                                            drew = true
                                        end
                                    end
                                end
                                if drew then
                                    Stitch.visibleZoneCount = Stitch.visibleZoneCount + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- 4b. Inline Cave / Interior map displays:
    --     • Active cave (standing inside): ALWAYS shown so position syncs live!
    --     • All caves when RailBtnCaves ("Show Cave Map Displays") is ON and zoomed in (>= 1.35)!
    local activeCaveId = OM.WorldMap and OM.WorldMap.activeCaveId
    local showCaveOv = (db.showCaveOverlays == true)
    local cavesOn = (not OM.Modules) or OM.Modules.IsEnabled("caves")
    local function DrawCaveOverlay(cz, caveFade)
        if not cz then return end
        local rx0, ry0, rx1, ry1 = Stitch.ZoneRectOnCanvas(cz)
        if not rx0 then return end
        local sx0, sy0 = Stitch.CanvasToScreen(rx0, ry0, view)
        local sx1, sy1 = Stitch.CanvasToScreen(rx1, ry1, view)
        local sw = sx1 - sx0
        local sh = sy1 - sy0
        if sw < 28 or sh < 28 or sx1 < -10 or sx0 > vw + 10 or sy1 < -10 or sy0 > vh + 10 then return end
        local caveStrips = OM.Data and OM.Data.CaveStrips
        local caveCol = OM.HexAlpha(brRgb, caveFade)
        local lblCol = OM.HexAlpha("ffe2a0", caveFade)
        local lblSh = OM.HexAlpha("000810", caveFade * 0.92)
        local strips = (hexStrips and hexStrips[cz.id]) or (caveStrips and caveStrips[cz.id])
        local lblY = sy0
        local lblX = (sx0 + sx1) * 0.5
        if strips and #strips > 0 then
            local minPy, minPx, maxPx = math.huge, math.huge, -math.huge
            for j = 1, #strips do
                local st = strips[j]
                local px0 = sx0 + st[2] * sw
                local py0 = sy0 + st[3] * sh
                local px1 = sx0 + st[4] * sw
                local py1 = sy0 + st[5] * sh + 0.65
                if py0 < minPy then minPy = py0 end
                if px0 < minPx then minPx = px0 end
                if px1 > maxPx then maxPx = px1 end
                if px1 >= -2 and px0 <= vw + 2 and py1 >= -2 and py0 <= vh + 2 and (px1 - px0) >= 1.5 and (py1 - py0) >= 1.5 then
                    AddSpritePixie(wndCanvas, st[1], px0, py0, px1, py1, caveCol)
                end
            end
            if minPy < math.huge then
                lblY = minPy
                lblX = (minPx + maxPx) * 0.5
            end
        else
            AddSpritePixie(wndCanvas, "OM_Zone_" .. cz.folder, sx0, sy0, sx1, sy1, caveCol)
        end
        local nm = OM.LocName(cz)
        AddTextPixie(wndCanvas, nm, lblX - 120 + 1, lblY - 17 + 1, lblX + 120 + 1, lblY - 1 + 1, "CRB_InterfaceSmall_B", lblSh)
        AddTextPixie(wndCanvas, nm, lblX - 120, lblY - 17, lblX + 120, lblY - 1, "CRB_InterfaceSmall_B", lblCol)
    end
    if showCaveOv and zoom >= 1.35 and Stitch.caveZones and #Stitch.caveZones > 0 then
        local caveFade = OM.Smoothstep(1.35, 2.2, zoom) * 0.96
        if caveFade > 0.04 then
            for i = 1, #Stitch.caveZones do
                local cz = Stitch.caveZones[i]
                local isActive = (activeCaveId ~= nil and cz.id == activeCaveId)
                local parentVis = isActive or (not fogOn) or Stitch.IsZoneVisited(cz.parent) or Stitch.IsZoneVisited(cz.id)
                if parentVis then
                    DrawCaveOverlay(cz, isActive and 0.96 or caveFade)
                end
            end
        end
    elseif cavesOn and activeCaveId and Stitch.zoneById and Stitch.zoneById[activeCaveId] then
        DrawCaveOverlay(Stitch.zoneById[activeCaveId], 0.96)
    end

    -- 5. Nemesis Region overlays (46 regions from MapZoneNemesisRegion.csv)
    if db.showNemesis and OM.Data and OM.Data.Nemesis then
        for i = 1, #OM.Data.Nemesis do
            local n = OM.Data.Nemesis[i]
            local x0, y0 = Stitch.WorldToCanvas(n.cont, n.wx0, n.wz0)
            local x1, y1 = Stitch.WorldToCanvas(n.cont, n.wx1, n.wz1)
            if x0 and x1 then
                local sx0, sy0 = Stitch.CanvasToScreen(x0, y0, view)
                local sx1, sy1 = Stitch.CanvasToScreen(x1, y1, view)
                if sx1 >= 0 and sx0 <= vw and sy1 >= 0 and sy0 <= vh then
                    local nc = (n.fac == 166) and "88ff5f45" or "883be0ff"
                    AddLinePixie(wndCanvas, sx0, sy0, sx1, sy0, nc, 1.5)
                    AddLinePixie(wndCanvas, sx1, sy0, sx1, sy1, nc, 1.5)
                    AddLinePixie(wndCanvas, sx1, sy1, sx0, sy1, nc, 1.5)
                    AddLinePixie(wndCanvas, sx0, sy1, sx0, sy0, nc, 1.5)
                end
            end
        end
    end

    -- 7. POI text labels (respects iconsFrom threshold & labelScale!)
    local lScale = OM.Clamp(db.labelScale or 1.0, 0.7, 1.6)
    local poiFrom = (db.iconsFrom and db.iconsFrom > 0) and db.iconsFrom or 0.90
    if db.showPOIs and not fogOn and zoom >= poiFrom and OM.Data and OM.Data.POIs then
        local pAlpha = OM.Smoothstep(poiFrom, poiFrom + 0.45, zoom) * 0.90
        local pCol = OM.HexAlpha("e2f2fc", pAlpha)
        local pShadow = OM.HexAlpha("000810", pAlpha * 0.85)
        local dCol = OM.HexAlpha("44d4ff", pAlpha * 0.9)
        local poiFont = (lScale >= 1.2) and "CRB_InterfaceMedium_B" or "CRB_InterfaceSmall_B"
        local pois = OM.Data.POIs
        local isIntMap = Stitch._isIntZone
        local poiCoords = Stitch._poiCoords
        for i = 1, #pois do
            local p = pois[i]
            local isIntPoi = p.z and isIntMap and isIntMap[p.z]
            if (not isIntPoi) or (p.z == activeCaveId) or (showCaveOv and zoom >= 1.35) then
                local pc = poiCoords and poiCoords[i]
                local cx, cy
                if pc then cx, cy = pc[1], pc[2] else cx, cy = Stitch.WorldToCanvas(p.cont, p.x, p.y) end
                if cx then
                    local sx, sy = Stitch.CanvasToScreen(cx, cy, view)
                    if sx >= -80 and sx <= vw + 80 and sy >= -30 and sy <= vh + 30 then
                        local nm = OM.LocName(p)
                        AddSpritePixie(wndCanvas, "CRB_MinimapSprites:sprMM_POI", sx - 6, sy - 6, sx + 6, sy + 6, dCol)
                        AddTextPixie(wndCanvas, nm, sx - 90 + 1, sy + 6 + 1, sx + 90 + 1, sy + 22 + 1, poiFont, pShadow)
                        AddTextPixie(wndCanvas, nm, sx - 90, sy + 6, sx + 90, sy + 22, poiFont, pCol)
                    end
                end
            end
        end
    end

    -- 8. Zone name + level range labels (scaled by labelScale)
    if db.showZoneLabels and zoom >= 0.34 and zoom <= 2.4 then
        local zIn = OM.Smoothstep(0.34, 0.52, zoom)
        local zOut = 1.0 - OM.Smoothstep(1.85, 2.4, zoom)
        local la = zIn * zOut * 0.96
        if la > 0.05 then
            local zFont = (lScale >= 1.25) and "CRB_HeaderSmall" or "CRB_InterfaceMedium_BB"
            local cFont = (lScale >= 1.25) and "CRB_InterfaceMedium_BB" or "CRB_InterfaceMedium_B"
            for i = 1, #Stitch.outdoorZones do
                local z = Stitch.outdoorZones[i]
                local bx0, by0, bx1, by1 = Stitch.ZoneBoxOnCanvas(z)
                local sx, sy = Stitch.CanvasToScreen((bx0 + bx1) * 0.5, (by0 + by1) * 0.5, view)
                if sx >= -120 and sx <= vw + 120 and sy >= -40 and sy <= vh + 40 then
                    local wScreen = (bx1 - bx0) * zoom
                    if wScreen >= (z.city and 48 or 68) and (not fogOn or Stitch.IsZoneVisited(z.id)) then
                        local name = OM.LocName(z)
                        local col = z.city and OM.HexAlpha("ffe28a", la) or OM.HexAlpha("f4fbff", la)
                        local sh = OM.HexAlpha("000810", la * 0.9)
                        local font = z.city and cFont or zFont
                        AddTextPixie(wndCanvas, name, sx - 130 + 1, sy - 14 + 1, sx + 130 + 1, sy + 10 + 1, font, sh)
                        AddTextPixie(wndCanvas, name, sx - 130, sy - 14, sx + 130, sy + 10, font, col)
                        if z.minL and z.minL > 0 and not z.city then
                            local lvlStr = (z.minL == z.maxL) and (OM.L("LVL") .. " " .. z.minL) or (OM.L("LVL") .. " " .. z.minL .. "-" .. z.maxL)
                            local lcol = OM.HexAlpha(OM.LevelColor(z.minL, z.maxL), la)
                            AddTextPixie(wndCanvas, lvlStr, sx - 80 + 1, sy + 7 + 1, sx + 80 + 1, sy + 23 + 1, "CRB_InterfaceSmall_B", sh)
                            AddTextPixie(wndCanvas, lvlStr, sx - 80, sy + 7, sx + 80, sy + 23, "CRB_InterfaceSmall_B", lcol)
                        end
                    end
                end
            end
        end
    end

    -- 9. Continent labels (skip duplicate title on Alizar/Olyssia/Isigrol which already bake it into Carbine's .tex!)
    if db.showContinentLabels and zoom <= 0.78 then
        local ca = (1.0 - OM.Smoothstep(0.46, 0.76, zoom)) * 0.95
        if ca > 0.05 then
            local contFont = (lScale >= 1.2) and "CRB_HeaderLarge" or "CRB_HeaderMedium"
            local bakedName = { Alizar = true, Olyssia = true, Isigrol = true }
            for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
                local cx = c.cx + c.cw * 0.5
                local cy = c.cy + c.ch * 0.94
                local sx, sy = Stitch.CanvasToScreen(cx, cy, view)
                local glowHex = string.format("%02x%02x%02x", c.glow[1], c.glow[2], c.glow[3])
                if not bakedName[c.key] then
                    local label = OM.LocName(c)
                    AddTextPixie(wndCanvas, label, sx - 150 + 2, sy - 20 + 2, sx + 150 + 2, sy + 14 + 2, contFont, OM.HexAlpha("000810", ca * 0.9))
                    AddTextPixie(wndCanvas, label, sx - 150, sy - 20, sx + 150, sy + 14, contFont, OM.HexAlpha(glowHex, ca))
                end
                local sub = OM.IsGerman() and c.subDe or c.subEn
                if sub and sub ~= "" then
                    AddTextPixie(wndCanvas, sub, sx - 140 + 1, sy + 8 + 1, sx + 140 + 1, sy + 26 + 1, "CRB_InterfaceSmall_B", OM.HexAlpha("000810", ca * 0.85))
                    AddTextPixie(wndCanvas, sub, sx - 140, sy + 8, sx + 140, sy + 26, "CRB_InterfaceSmall_B", OM.HexAlpha("d4ecf8", ca * 0.85))
                end
            end
        end
    end

    Stitch.lastRenderMs = ((os.clock() or t0) - t0) * 1000.0
end

-- Draw a static, crisp Quest Objective area outline + subtle translucent fill (ZERO flickering!)
local function DrawObjectiveRegion(wnd, reg, view, vw, vh)
    local sx, sy = Stitch.CanvasToScreen(reg.cx, reg.cy, view)
    local c = reg.cont and Stitch.contById and Stitch.contById[reg.cont]
    local ppm = ((c and c.scale) or 0.1) * view.zoom
    local isAct = (reg.isActive == true)
    local isAch = (reg.isAchieved == true)
    local baseRgb = isAch and "52ff9b" or (isAct and "3be0ff" or "ffd166")
    local lineCol = OM.HexAlpha(baseRgb, isAct and 0.90 or 0.72)
    local shadowCol = "88000810"
    local fillCol = OM.HexAlpha(baseRgb, isAct and 0.13 or 0.09)
    local glowCol = OM.HexAlpha(baseRgb, isAct and 0.22 or 0.15)
    local lineW = isAct and 2.6 or 2.0

    if reg.kind == "poly" and reg.pts and #reg.pts >= 3 then
        local rPx = (reg.radiusCanvas or 12) * view.zoom
        if sx + rPx < -40 or sx - rPx > vw + 40 or sy + rPx < -40 or sy - rPx > vh + 40 then return end
        local clampedR = OM.Clamp(rPx, 20, 340)
        -- Subtle area tint glow inside the polygon
        AddSpritePixie(wnd, "OM_Glow", sx - clampedR * 1.15, sy - clampedR * 1.15, sx + clampedR * 1.15, sy + clampedR * 1.15, glowCol)
        -- Dual-stroke perimeter outline so borders pop cleanly over any terrain color
        local pts = reg.pts
        local n = #pts
        for i = 1, n do
            local a = pts[i]
            local b = pts[(i < n) and (i + 1) or 1]
            local x0, y0 = Stitch.CanvasToScreen(a[1], a[2], view)
            local x1, y1 = Stitch.CanvasToScreen(b[1], b[2], view)
            AddLinePixie(wnd, x0, y0, x1, y1, shadowCol, lineW + 2.4)
        end
        for i = 1, n do
            local a = pts[i]
            local b = pts[(i < n) and (i + 1) or 1]
            local x0, y0 = Stitch.CanvasToScreen(a[1], a[2], view)
            local x1, y1 = Stitch.CanvasToScreen(b[1], b[2], view)
            AddLinePixie(wnd, x0, y0, x1, y1, lineCol, lineW)
        end
    else
        local rPx = OM.Clamp((reg.worldRadius or 55.0) * ppm, isAch and 16 or 20, isAch and 46 or 280)
        if sx + rPx < -30 or sx - rPx > vw + 30 or sy + rPx < -30 or sy - rPx > vh + 30 then return end
        -- Translucent zone tint fill + soft glow
        AddSpritePixie(wnd, "OM_Dot", sx - rPx, sy - rPx, sx + rPx, sy + rPx, fillCol)
        AddSpritePixie(wnd, "OM_Glow", sx - rPx * 1.08, sy - rPx * 1.08, sx + rPx * 1.08, sy + rPx * 1.08, glowCol)
        -- Dark outer halo ring + razor-sharp colored border ring (zero animation flicker!)
        if rPx <= 48 then
            AddSpritePixie(wnd, "OM_Ring", sx - rPx - 1.5, sy - rPx - 1.5, sx + rPx + 1.5, sy + rPx + 1.5, shadowCol)
            AddSpritePixie(wnd, "OM_Ring", sx - rPx, sy - rPx, sx + rPx, sy + rPx, lineCol)
        else
            -- Razor-sharp thin circular outline at large zoom levels (avoids scaled-up blurry ring texture!)
            local segs = 28
            local step = (math.pi * 2) / segs
            local px0, py0 = sx + rPx, sy
            for i = 1, segs do
                local a = i * step
                local px1 = sx + math.cos(a) * rPx
                local py1 = sy + math.sin(a) * rPx
                AddLinePixie(wnd, px0, py0, px1, py1, shadowCol, lineW + 2.2)
                px0, py0 = px1, py1
            end
            px0, py0 = sx + rPx, sy
            for i = 1, segs do
                local a = i * step
                local px1 = sx + math.cos(a) * rPx
                local py1 = sy + math.sin(a) * rPx
                AddLinePixie(wnd, px0, py0, px1, py1, lineCol, lineW)
                px0, py0 = px1, py1
            end
        end
    end
end

-- Fast dynamic overlay pass (runs cleanly without rebuilding the heavy map canvas!)
--   wndOverlay: sits BELOW MarkerLayer (hover box, routes, taxi lines, quest objective areas, waypoint line)
--   wndPlayer : sits STRICTLY ABOVE MarkerLayer (quest numbers, group/friends, bold player arrow, Find Me ping, edge arrows)
function Stitch.RenderOverlay(wndOverlay, view, wndPlayer)
    if not wndOverlay or not view then return end
    local t0 = os.clock() or 0
    local db = OM.DB or OM.DefaultSettings
    local topWnd = wndPlayer or wndOverlay
    wndOverlay:DestroyAllPixies()
    if wndPlayer and wndPlayer ~= wndOverlay then
        wndPlayer:DestroyAllPixies()
    end
    Stitch.overlayPixieCount = 0
    Stitch._countingOverlay = true

    local vw, vh = view.vw, view.vh
    if vw <= 2 or vh <= 2 then return end

    -- 1. Hover zone highlight box
    if db.hoverHighlight and OM.WorldMap and OM.WorldMap.lastCursorWorld and OM.WorldMap.lastCursorWorld.zone then
        local hz = OM.WorldMap.lastCursorWorld.zone
        local bx0, by0, bx1, by1 = Stitch.ZoneBoxOnCanvas(hz)
        if bx0 then
            local hx0, hy0 = Stitch.CanvasToScreen(bx0, by0, view)
            local hx1, hy1 = Stitch.CanvasToScreen(bx1, by1, view)
            local hc = "663be0ff"
            AddLinePixie(wndOverlay, hx0, hy0, hx1, hy0, hc, 1.5)
            AddLinePixie(wndOverlay, hx1, hy0, hx1, hy1, hc, 1.5)
            AddLinePixie(wndOverlay, hx1, hy1, hx0, hy1, hc, 1.5)
            AddLinePixie(wndOverlay, hx0, hy1, hx0, hy0, hc, 1.5)
        end
    end

    -- 2. Quest Objective Area Outlines & Shaded Zones (UNDER MarkerLayer so icons stay crisp & clickable!)
    if db.showQuests and OM.Quests and OM.Quests.regions then
        local regs = OM.Quests.regions
        -- Draw inactive/tracked regions first, then active cyan region on top
        for pass = 1, 2 do
            local wantActive = (pass == 2)
            for i = 1, #regs do
                local reg = regs[i]
                if ((reg.isActive == true) == wantActive) and reg.cx and reg.cy then
                    DrawObjectiveRegion(wndOverlay, reg, view, vw, vh)
                end
            end
        end
    end

    -- 3. Animated intercontinental shuttle & portal routes (Routes.lua)
    if db.showTransports and OM.Routes and view.zoom <= 1.25 then
        local ra = (1.0 - OM.Smoothstep(0.85, 1.25, view.zoom)) * 0.72
        if ra > 0.04 then
            local list = OM.Routes.GetAll()
            for i = 1, #list do
                local tr = list[i]
                local ax, ay = Stitch.WorldToCanvas(tr.fc, tr.fx, tr.fy)
                local bx, by = Stitch.WorldToCanvas(tr.tc, tr.tx, tr.ty)
                if ax and bx then
                    local sx0, sy0 = Stitch.CanvasToScreen(ax, ay, view)
                    local sx1, sy1 = Stitch.CanvasToScreen(bx, by, view)
                    local rgb = (tr.fac == "Exile" and "38d6ff") or (tr.fac == "Dominion" and "ff5f45") or "c792ff"
                    OM.Routes.DrawDottedLine(wndOverlay, sx0, sy0, sx1, sy1, OM.HexAlpha(rgb, ra), 4.0, 26, AddSpritePixie)
                end
            end
        end
    end

    -- 4. Animated dotted taxi route line (Flights.lua)
    if db.showTaxiRoutes and OM.Flights and OM.Flights.activeRoute then
        local route = OM.Flights.activeRoute
        for i = 1, #route - 1 do
            local a, b = route[i], route[i + 1]
            local ax, ay = Stitch.WorldToCanvas(a.cont, a.x, a.y)
            local bx, by = Stitch.WorldToCanvas(b.cont, b.x, b.y)
            if ax and bx then
                local sx0, sy0 = Stitch.CanvasToScreen(ax, ay, view)
                local sx1, sy1 = Stitch.CanvasToScreen(bx, by, view)
                AddLinePixie(wndOverlay, sx0, sy0, sx1, sy1, "66101c28", 5.0)
                if OM.Routes then
                    OM.Routes.DrawDottedLine(wndOverlay, sx0, sy0, sx1, sy1, "ffffd166", 5.5, 18, AddSpritePixie)
                else
                    AddLinePixie(wndOverlay, sx0, sy0, sx1, sy1, "eeffcf48", 2.6)
                end
            end
        end
    end

    -- 5. Waypoint pulsing ring + connector + offscreen Edge Arrow!
    local wp = OM.CharDB and OM.CharDB.waypoint
    if wp and wp.cx and wp.cy then
        local wx, wy = Stitch.CanvasToScreen(wp.cx, wp.cy, view)
        local pl = OM.Nav and OM.Nav.lastPlayerLoc
        if pl and pl.cx and pl.cy then
            local px, py = Stitch.CanvasToScreen(pl.cx, pl.cy, view)
            AddLinePixie(wndOverlay, px, py, wx, wy, "77ffe066", 2.0)
        end
        if wx >= 0 and wx <= vw and wy >= 0 and wy <= vh then
            local pulse = 18 + math.sin((os.clock() or 0) * 4.5) * 4
            AddSpritePixie(wndOverlay, "CRB_MegamapSprites:sprMap_PlayerPulseFast", wx - pulse * 1.4, wy - pulse * 1.4, wx + pulse * 1.4, wy + pulse * 1.4, "bbffd166")
            AddSpritePixie(topWnd, "IconSprites:Icon_MapNode_Map_NavPoint", wx - 14, wy - 20, wx + 14, wy + 8, "ffffd166")
        else
            -- Offscreen edge arrow clamped inside viewport margin
            local m = 26
            local ex = OM.Clamp(wx, m, vw - m)
            local ey = OM.Clamp(wy, m, vh - m)
            local ang = math.atan2(wx - ex, -(wy - ey))
            AddSpritePixie(topWnd, "OM_Dot", ex - 15, ey - 15, ex + 15, ey + 15, "cc040c16")
            AddSpritePixie(topWnd, "CRB_MinimapSprites:sprMM_NavPointArrow", ex - 12, ey - 12, ex + 12, ey + 12, "ffffd166", ang)
        end
    end

    -- 6. Static crisp Quest Objective numbers strictly ABOVE MarkerLayer (never occluded or flickering!)
    if db.showQuests and OM.Quests and OM.Quests.markers then
        local markers = OM.Quests.markers
        for i = 1, #markers do
            local qm = markers[i]
            if qm.kind == "Quest" and not qm.isAchieved and qm.qNum and qm.cx and qm.cy then
                local qx, qy = Stitch.CanvasToScreen(qm.cx, qm.cy, view)
                if qx >= -30 and qx <= vw + 30 and qy >= -30 and qy <= vh + 30 then
                    local ns = tostring(qm.qNum)
                    AddTextPixie(topWnd, ns, qx - 16 + 1, qy - 12 + 1, qx + 16 + 1, qy + 12 + 1, "CRB_InterfaceMedium_BB", "ff000000")
                    AddTextPixie(topWnd, ns, qx - 16, qy - 12, qx + 16, qy + 12, "CRB_InterfaceMedium_BB", "ffffffff")
                end
            end
        end
    end

    -- 7. Live party / raid members (above markers)
    if db.showGroup and OM.Nav then
        local members = OM.Nav.GetGroupPositions()
        for _, m in ipairs(members) do
            local sx, sy = Stitch.CanvasToScreen(m.cx, m.cy, view)
            if sx >= -20 and sx <= vw + 20 and sy >= -20 and sy <= vh + 20 then
                AddSpritePixie(topWnd, "IconSprites:Icon_MapNode_Map_GroupMember", sx - 10, sy - 10, sx + 10, sy + 10, m.color or "ffffffff")
                AddTextPixie(topWnd, m.name, sx - 60 + 1, sy + 9 + 1, sx + 60 + 1, sy + 23 + 1, "CRB_InterfaceSmall_B", "cc000000")
                AddTextPixie(topWnd, m.name, sx - 60, sy + 9, sx + 60, sy + 23, "CRB_InterfaceSmall_B", "ffe0ffe8")
            end
        end
    end

    -- 8. Live friends & guild members (with class colors, above markers)
    if db.showFriends and OM.Friends and OM.Friends.locs then
        local now = os.clock() or 0
        for name, fl in pairs(OM.Friends.locs) do
            if fl.cx and fl.cy and (now - (fl.ts or 0)) < 60 then
                local sx, sy = Stitch.CanvasToScreen(fl.cx, fl.cy, view)
                AddSpritePixie(topWnd, "IconSprites:Icon_Windows_UI_CRB_Friend", sx - 9, sy - 9, sx + 9, sy + 9, fl.color or "ffffffff")
                AddTextPixie(topWnd, name, sx - 60, sy + 8, sx + 60, sy + 22, "CRB_InterfaceSmall_B", fl.color or "ff9ee4ff")
            end
        end
    end

    -- 9. High-contrast Player Arrow + Find Me radar-ping burst + Offscreen Edge Arrow (strictly on top!)
    if db.showPlayerArrow then
        local pl = OM.Nav and OM.Nav.lastPlayerLoc
        if pl and pl.cx and pl.cy then
            local sx, sy = Stitch.CanvasToScreen(pl.cx, pl.cy, view)
            Stitch.lastPlayerScreen = { x = sx, y = sy, cx = pl.cx, cy = pl.cy }
            local now = os.clock() or 0
            local pingElapsed = now - (OM.Nav.pingStartTs or -999)
            local pingDur = OM.Nav.pingDuration or 2.4
            local pingActive = (pingElapsed >= 0 and pingElapsed < pingDur)

            if sx >= -30 and sx <= vw + 30 and sy >= -30 and sy <= vh + 30 then
                local aScale = OM.Clamp(db.playerArrowScale or 1.0, 0.6, 2.8)
                local sz = math.max(24, 26 * aScale)

                -- Expanding dual-wave thin radar ping burst on Find Me / Map Open (compact & razor-sharp!)
                if pingActive then
                    local segs = 24
                    local step = (math.pi * 2) / segs
                    for wave = 0, 1 do
                        local u = (pingElapsed - wave * 0.30) / (pingDur * 0.72)
                        if u > 0 and u < 1 then
                            local ease = 1 - (1 - u) * (1 - u)
                            local pr = sz * (0.70 + ease * 1.45)
                            local pa = (1 - u) * 0.85
                            local pCol = (wave == 0) and OM.HexAlpha("3be0ff", pa) or OM.HexAlpha("ffe066", pa * 0.85)
                            local px0, py0 = sx + pr, sy
                            for si = 1, segs do
                                local a = si * step
                                local px1 = sx + math.cos(a) * pr
                                local py1 = sy + math.sin(a) * pr
                                AddLinePixie(topWnd, px0, py0, px1, py1, pCol, 1.5)
                                px0, py0 = px1, py1
                            end
                        end
                    end
                end

                -- Subtle outer beacon glow so the eye snaps straight to the player (no static ring/circle)
                local gSz = sz * 1.38
                AddSpritePixie(topWnd, "OM_Glow", sx - gSz, sy - gSz, sx + gSz, sy + gSz, pingActive and "883be0ff" or "443be0ff")
                -- Crisp white player heading arrow strictly on top
                AddSpritePixie(topWnd, "CRB_MinimapSprites:sprMM_PlayerMarker", sx - sz, sy - sz, sx + sz, sy + sz, "ffffffff", pl.heading or 0)
            else
                -- Offscreen Player Edge Arrow pointing straight back to YOU!
                local m = 32
                local ex = OM.Clamp(sx, m, vw - m)
                local ey = OM.Clamp(sy, m, vh - m)
                local ang = math.atan2(sx - ex, -(sy - ey))
                AddSpritePixie(topWnd, "OM_Glow", ex - 26, ey - 26, ex + 26, ey + 26, "773be0ff")
                AddSpritePixie(topWnd, "OM_Dot", ex - 18, ey - 18, ex + 18, ey + 18, "e6040c16")
                AddSpritePixie(topWnd, "OM_Ring", ex - 19, ey - 19, ex + 19, ey + 19, "ffffe066")
                AddSpritePixie(topWnd, "CRB_MinimapSprites:sprMM_NavPointArrow", ex - 13, ey - 13, ex + 13, ey + 13, "ff3be0ff", ang)
                local ly = (ey < vh * 0.5) and (ey + 19) or (ey - 33)
                AddTextPixie(topWnd, "YOU", ex - 24 + 1, ly + 1, ex + 24 + 1, ly + 14 + 1, "CRB_InterfaceSmall_BB", "ff000000")
                AddTextPixie(topWnd, "YOU", ex - 24, ly, ex + 24, ly + 14, "CRB_InterfaceSmall_BB", "ffffe066")
            end
        end
    end

    Stitch._countingOverlay = false
    Stitch.lastOverlayMs = ((os.clock() or t0) - t0) * 1000.0
end
