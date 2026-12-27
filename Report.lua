-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Report.lua
-- Diagnostic / feedback report code generator (OMWS1|...) and generic copyable code dialog.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Report = {}
OM.Report = Report

function Report.BuildCode(note)
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    local v = OM.WorldMap and OM.WorldMap.view
    local wid = pl and pl.worldId or 0
    local zname = (pl and pl.zone and pl.zone.folder) or "unknown"
    local px = pl and pl.x or 0
    local pz = pl and pl.z or 0
    local vcx = v and v.cx or 0
    local vcy = v and v.cy or 0
    local vz = v and v.zoom or 0
    local cleanNote = string.gsub(note or "", "[|\r\n]", " ")
    return string.format("OMWS1|v%s|w%d|%s|p=%.0f,%.0f|v=%.0f,%.0f,%.2f|%s",
        OM.Version, wid, zname, px, pz, vcx, vcy, vz, cleanNote)
end

function Report.ShowCode(title, code)
    local wnd = OM.Addon.wndCodeBox
    if not wnd then
        OM.Addon:Print(code)
        return
    end
    local lbl = wnd:FindChild("CodeTitle")
    if lbl then lbl:SetText(title or "OpenMap Code") end
    local eb = wnd:FindChild("CodeInput")
    if eb then
        eb:SetText(code or "")
        eb:SetFocus()
        eb:SetSel(0, #(code or ""))
    end
    wnd:Show(true)
    wnd:ToFront()
end

function Report.OpenReport()
    Report.ShowCode("OpenMap Report Code (Ctrl+C)", Report.BuildCode(""))
end
