-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Debug.lua
-- /openmap debug overlay + /openmap bench micro-benchmark.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Debug = {}
OM.Debug = Debug

Debug.enabled = false

function Debug.Toggle()
    Debug.enabled = not Debug.enabled
    local wnd = OM.Addon.wndDebug
    if wnd then wnd:Show(Debug.enabled) end
    OM.Addon:Print("Debug overlay " .. (Debug.enabled and "ON" or "OFF"))
end

function Debug.RunBench()
    local wm = OM.WorldMap
    local c = OM.Addon.wndCanvas
    local o = OM.Addon.wndOverlay
    if not wm or not c then return end
    local runs = 10
    local t0 = os.clock() or 0
    for _ = 1, runs do
        OM.Stitch.Render(c, wm.view)
    end
    local renderAvg = (((os.clock() or t0) - t0) * 1000.0) / runs
    local t1 = os.clock() or 0
    if o then
        for _ = 1, runs do
            OM.Stitch.RenderOverlay(o, wm.view)
        end
    end
    local overlayAvg = (((os.clock() or t1) - t1) * 1000.0) / runs
    OM.Addon:Print(string.format("Bench (%dx): Static=%.2fms  Overlay=%.2fms  Zones=%d  Pixies=%d",
        runs, renderAvg, overlayAvg, OM.Stitch.visibleZoneCount or 0, OM.Stitch.visiblePixieCount or 0))
end

function Debug.Update()
    if not Debug.enabled then return end
    local wnd = OM.Addon.wndDebug
    if not wnd or not wnd:IsShown() then return end
    local txt = wnd:FindChild("DebugText")
    if not txt then return end

    local wm = OM.WorldMap
    local v = wm and wm.view
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    local pu = GameLib.GetPlayerUnit()
    local rawPos = pu and pu.GetPosition and pu:GetPosition() or nil
    local rawFac = pu and pu.GetFacing and pu:GetFacing() or nil
    local zmap = nil
    pcall(function() zmap = GameLib.GetCurrentZoneMap() end)

    -- 1. MiniMap / WildStar engine raw position & facing
    local mmText = "n/a"
    if rawPos then
        local hdgDeg = rawFac and math.deg(math.atan2(rawFac.x, -rawFac.z)) or 0
        local fStr = rawFac and string.format("(%.2f, %.2f)", rawFac.x, rawFac.z) or "(n/a)"
        mmText = string.format("(%.2f, %.2f, %.2f) fac=%s hdg=%.1f° zmap=%s[%s]",
            rawPos.x, rawPos.y or 0, rawPos.z, fStr, hdgDeg,
            zmap and tostring(zmap.id or "?") or "?",
            zmap and tostring(zmap.strFolder or "-") or "-")
    end

    -- 2. WSMap computed canvas & screen arrow position + draw mode
    local wsText = "n/a"
    local zoneUvText = "n/a"
    local caveUvText = "none"
    local deltaText = "n/a"
    if pl and v then
        local sx, sy = OM.Stitch.CanvasToScreen(pl.cx, pl.cy, v)
        local zMode = (pl.zone and OM.Stitch.lastDrawMode and OM.Stitch.lastDrawMode[pl.zone.id]) or "?"
        wsText = string.format("%s w%d canvas=(%.2f, %.2f) scr=(%.1f, %.1f) mode=%s",
            OM.LocName(pl.cont), pl.worldId or 0, pl.cx, pl.cy, sx, sy, zMode)
        if pl.zone and pl.zone.iwx0 and pl.zone.iwx1 and (pl.zone.iwx1 - pl.zone.iwx0) > 1 then
            local z = pl.zone
            local u = (pl.x - z.iwx0) / (z.iwx1 - z.iwx0)
            local vv = (pl.z - z.iwz0) / (z.iwz1 - z.iwz0)
            zoneUvText = string.format("%s[%d] uv=(%.4f, %.4f) tex=(%.1f, %.1f) rect=(%.0f..%.0f, %.0f..%.0f)",
                z.folder, z.id, u, vv, u * 2048, vv * 2048, z.iwx0, z.iwx1, z.iwz0, z.iwz1)
        end
        if wm.activeCaveId and OM.Stitch.zoneById[wm.activeCaveId] then
            local cz = OM.Stitch.zoneById[wm.activeCaveId]
            if cz.iwx0 and cz.iwx1 and (cz.iwx1 - cz.iwx0) > 1 then
                local cu = (pl.x - cz.iwx0) / (cz.iwx1 - cz.iwx0)
                local cv = (pl.z - cz.iwz0) / (cz.iwz1 - cz.iwz0)
                caveUvText = string.format("%s[%d] uv=(%.4f, %.4f) tex=(%.1f, %.1f) side=%.0fm",
                    cz.folder, cz.id, cu, cv, cu * 2048, cv * 2048, cz.iwx1 - cz.iwx0)
            end
        end
        if rawPos then
            local dxm = pl.x - rawPos.x
            local dzm = pl.z - rawPos.z
            local ls = OM.Stitch.lastPlayerScreen
            local pxErr = ls and math.sqrt((ls.x - sx) ^ 2 + (ls.y - sy) ^ 2) or 0
            deltaText = string.format("world=(%+.2fm, %+.2fm) arrow_scr=%.1fpx", dxm, dzm, pxErr)
        end
    end

    local curText = "n/a"
    if wm and wm.lastCursorWorld and wm.lastCursorWorld.cont then
        local cw = wm.lastCursorWorld
        local hx = (cw.x + (OM.Data.ORIGIN_X or 32768)) / (OM.Data.HEX_W or 48)
        local hy = (cw.z + (OM.Data.ORIGIN_Z or 32768)) / (OM.Data.HEX_H or 55.4256)
        curText = string.format("(%.1f, %.1f) hex=(%.2f, %.2f) [%s]",
            cw.x, cw.z, hx, hy, cw.zone and cw.zone.folder or "-")
    end

    local visited = 0
    if OM.CharDB and OM.CharDB.visitedZones then
        for _ in pairs(OM.CharDB.visitedZones) do visited = visited + 1 end
    end
    local tfCount = OM.Townsfolk and OM.Townsfolk.Count() or 0
    local s = string.format(
        "WSMap v%s | Zoom: %.3f | Render: %.2fms | Overlay: %.2fms | Zones: %d | Pixies: %d+%d\nMiniMap: %s\nWSMap:   %s\nZoneUV:  %s\nCaveUV:  %s\nDelta:   %s | Visited: %d | Cache: %d | Pins: %d\nCursor:  %s",
        OM.Version,
        v and v.zoom or 0,
        OM.Stitch.lastRenderMs or 0,
        OM.Stitch.lastOverlayMs or 0,
        OM.Stitch.visibleZoneCount or 0,
        OM.Stitch.visiblePixieCount or 0,
        OM.Stitch.overlayPixieCount or 0,
        mmText,
        wsText,
        zoneUvText,
        caveUvText,
        deltaText,
        visited,
        tfCount,
        OM.DB and OM.DB.pins and #OM.DB.pins or 0,
        curText
    )
    txt:SetText(s)
end
