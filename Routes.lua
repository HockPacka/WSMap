-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Routes.lua
-- Intercontinental Shuttles, Arkships & Portals rendered as glowing dotted arcs across
-- Planet Nexus. Clicking an endpoint glides straight to its destination continent!
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Routes = {}
OM.Routes = Routes

function Routes.GetAll()
    return (OM.Data and OM.Data.Transports) or {}
end

function Routes.DrawDottedLine(wnd, x0, y0, x1, y1, color, dotSize, spacing, addSpriteFn)
    local dx = x1 - x0
    local dy = y1 - y0
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 8 then return end
    local steps = math.min(60, math.max(2, math.floor(len / (spacing or 18))))
    local tOff = ((os.clock() or 0) * 0.45) % 1.0
    local hs = (dotSize or 3.5) * 0.5
    for i = 0, steps - 1 do
        local u = (i + tOff) / steps
        if u >= 0 and u <= 1 then
            local px = x0 + dx * u
            local py = y0 + dy * u
            addSpriteFn(wnd, "OM_Dot", px - hs, py - hs, px + hs, py + hs, color)
        end
    end
end

function Routes.JumpToEndpoint(tr, isOrigin)
    if not tr or not OM.WorldMap then return end
    local tc = isOrigin and tr.tc or tr.fc
    local tx = isOrigin and tr.tx or tr.fx
    local ty = isOrigin and tr.ty or tr.fy
    local cx, cy = OM.Stitch.WorldToCanvas(tc, tx, ty)
    if cx and cy then
        if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
        OM.WorldMap.GlideTo(cx, cy, 1.05)
        local destName = OM.IsGerman() and (isOrigin and tr.tDe or tr.fDe) or (isOrigin and tr.tEn or tr.fEn)
        OM.Addon:SetStatusText(tr.kind .. " -> " .. tostring(destName))
    end
end
