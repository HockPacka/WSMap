-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Modules.lua
-- Pluggable submodule registry (Events, QuestGivers, or third-party addon submodules via
-- OpenMapAPI.RegisterModule(def)). Each submodule can be toggled individually in OpenMap's Menu.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Modules = {}
OM.Modules = Modules

Modules.registry = {}
Modules.order = {}

function Modules.Register(def)
    if type(def) ~= "table" or not def.id or def.id == "" then return false end
    local id = def.id
    if not Modules.registry[id] then
        Modules.order[#Modules.order + 1] = id
    end
    Modules.registry[id] = {
        id         = id,
        nameDe     = def.nameDe or def.nameEn or id,
        nameEn     = def.nameEn or def.nameDe or id,
        descDe     = def.descDe or "",
        descEn     = def.descEn or "",
        icon       = def.icon or "CRB_MinimapSprites:sprMM_POI",
        minZoom    = def.minZoom or 0.30,
        maxDraw    = def.maxDraw or 160,
        defaultOn  = (def.defaultOn == true),
        getMarkers = def.getMarkers,
        onClick    = def.onClick,
    }
    if OM.WorldMap then OM.WorldMap.RequestRender() end
    return true
end

function Modules.List()
    local out = {}
    for i = 1, #Modules.order do
        local m = Modules.registry[Modules.order[i]]
        if m then out[#out + 1] = m end
    end
    return out
end

function Modules.IsEnabled(id)
    local m = Modules.registry[id]
    if not m then return false end
    if OM.DB and type(OM.DB.modules) == "table" and OM.DB.modules[id] ~= nil then
        return OM.DB.modules[id] == true
    end
    return m.defaultOn == true
end

function Modules.SetEnabled(id, enabled)
    if not OM.DB then return end
    OM.DB.modules = OM.DB.modules or {}
    OM.DB.modules[id] = (enabled == true)
    OM.Fire("MODULES_CHANGED", id, enabled == true)
    if OM.WorldMap then OM.WorldMap.RequestRender() end
end

function Modules.Toggle(id)
    Modules.SetEnabled(id, not Modules.IsEnabled(id))
end

function Modules.EmitMarkers(placeFn, view, scale, playerFac, iconZoomFloor)
    local db = OM.DB or OM.DefaultSettings
    local vw, vh = view.vw, view.vh
    local zoom = view.zoom
    local fogOn = (db.fogOfWar == true)
    local playerFacCode = (playerFac == 167 and "E") or (playerFac == 166 and "D") or nil

    for i = 1, #Modules.order do
        local id = Modules.order[i]
        local mod = Modules.registry[id]
        if mod and Modules.IsEnabled(id) and type(mod.getMarkers) == "function" then
            local minZ = (iconZoomFloor and iconZoomFloor > 0) and iconZoomFloor or mod.minZoom
            if zoom >= minZ then
                local ok, items = pcall(mod.getMarkers, view)
                if ok and type(items) == "table" then
                    local drawn = 0
                    local cap = (zoom < 0.50 and math.min(mod.maxDraw, 40)) or (zoom < 0.90 and math.min(mod.maxDraw, 80)) or mod.maxDraw
                    for j = 1, #items do
                        if drawn >= cap then break end
                        local it = items[j]
                        local mf = it.fac or ""
                        if not (db.hideOtherFaction and playerFacCode and mf ~= "" and mf ~= playerFacCode) then
                            local cx, cy = it.cx, it.cy
                            if (not cx or not cy) and it.cont and it.x and it.y then
                                cx, cy = OM.Stitch.WorldToCanvas(it.cont, it.x, it.y)
                            end
                            if cx and cy then
                                local fogOk = true
                                if fogOn and not it.alwaysShow and it.cont and it.x and it.y then
                                    if it._zid == nil then
                                        local wz = OM.Stitch.ZoneAtWorld(it.cont, it.x, it.y)
                                        it._zid = wz and wz.id or 0
                                    end
                                    fogOk = (it._zid > 0) and OM.Stitch.IsZoneVisited(it._zid) or false
                                end
                                if fogOk then
                                    local sx, sy = OM.Stitch.CanvasToScreen(cx, cy, view)
                                    if sx >= -24 and sx <= vw + 24 and sy >= -24 and sy <= vh + 24 then
                                        local sz = math.floor((it.size or 16) * scale + 0.5)
                                        if not it._data then
                                            it._data = { kind = "submodule", modId = id, item = it }
                                        end
                                        placeFn(cx, cy, sz, it.sprite or mod.icon, it.color or "ffffffff", it.tooltip or "", it._data)
                                        drawn = drawn + 1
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

function Modules.HandleClick(modId, item)
    local mod = Modules.registry[modId]
    if mod and type(mod.onClick) == "function" then
        pcall(mod.onClick, item)
        return
    end
    if item and item.cont and item.x and item.y then
        local cx, cy = item.cx, item.cy
        if not cx or not cy then
            cx, cy = OM.Stitch.WorldToCanvas(item.cont, item.x, item.y)
        end
        if cx and cy then
            OM.Nav.SetWaypoint(cx, cy, item.cont, item.x, item.y, item.title or modId)
        end
    end
end
