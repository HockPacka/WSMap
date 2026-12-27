-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Modules/Events.lua (Submodule: "events")
-- Shows all WildStar Public Events (82), Live/Seasonal Events (34), AND live active events
-- from PublicEventsLib. Click any event to set a GPS waypoint!
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS

local _staticCache, _staticLang = nil, nil

local function GetStaticEvents(isDe)
    if _staticCache and _staticLang == isDe then return _staticCache end
    _staticLang = isDe
    local out = {}
    local data = OM.Data and OM.Data.Events
    if data then
        for i = 1, #data do
            local e = data[i]
            local kind, cont, wx, wz, fac, lvl, en, de = e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8]
            local nm = (isDe and de and de ~= "") and de or en
            local isLive = (kind == "live")
            local col = isLive and "ffffd166" or "ff5ce1e6"
            local spr = isLive and "IconSprites:Icon_MapNode_Map_Contracts" or "CRB_MinimapSprites:sprMM_BattlegroundActive"
            local sub = isLive
                and (isDe and "Live-/Saison-Event" or "Live / Seasonal Event")
                or ((lvl and lvl > 0) and string.format("%s • Lvl %d+", isDe and "Öffentliches Event" or "Public Event", lvl) or (isDe and "Öffentliches Event" or "Public Event"))
            local tip = string.format(
                "<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ffeaf6ff\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">%s</P>",
                col, nm, sub, isDe and "Klick für Wegpunkt" or "Click to set waypoint"
            )
            local cx, cy = nil, nil
            if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(cont, wx, wz) end
            out[#out + 1] = {
                cont = cont, x = wx, y = wz, cx = cx, cy = cy, fac = fac,
                title = nm, size = isLive and 24 or 22, sprite = spr, color = col, tooltip = tip,
            }
        end
    end
    _staticCache = out
    return out
end

local _liveCache, _combinedCache, _liveTs = {}, nil, 0

local function BuildEventsMarkers()
    local isDe = OM.IsGerman()
    local now = os.clock() or 0
    if (now - _liveTs) > 2.5 or not _combinedCache then
        _liveTs = now
        _liveCache = {}
        local pl = OM.Nav and OM.Nav.lastPlayerLoc
        local curContId = pl and pl.cont and pl.cont.id or nil
        pcall(function()
            if not PublicEventsLib or not PublicEventsLib.GetActivePublicEventList then return end
            local list = PublicEventsLib.GetActivePublicEventList() or {}
            for i = 1, #list do
                local ev = list[i]
                local locs = ev:GetLocations() or {}
                local loc = locs[1]
                if loc and loc.x and loc.z and curContId then
                    local nm = ev:GetName() or "Active Event"
                    local tip = string.format(
                        "<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"ff52ff9b\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff9effbe\">LIVE • Active now!</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Click to set waypoint</P>",
                        nm
                    )
                    _liveCache[#_liveCache + 1] = {
                        cont = curContId, x = loc.x, y = loc.z, fac = "",
                        title = nm, size = 28, sprite = "CRB_MinimapSprites:sprMM_BattlegroundActive",
                        color = "ff52ff9b", tooltip = tip, alwaysShow = true,
                    }
                end
            end
        end)
        local stat = GetStaticEvents(isDe)
        if #_liveCache == 0 then
            _combinedCache = stat
        else
            local out = {}
            for i = 1, #_liveCache do out[#out + 1] = _liveCache[i] end
            for i = 1, #stat do out[#out + 1] = stat[i] end
            _combinedCache = out
        end
    end
    return _combinedCache
end

if OM.Modules then
    OM.Modules.Register({
        id = "events",
        nameDe = "Events (Public & Saison)",
        nameEn = "Events (Public & Live)",
        descDe = "82 Public Events, 34 Live-Events & aktive Events live",
        descEn = "82 Public Events, 34 Live Events & live active events",
        icon = "CRB_MinimapSprites:sprMM_BattlegroundActive",
        minZoom = 0.28,
        maxDraw = 140,
        defaultOn = true,
        getMarkers = BuildEventsMarkers,
    })
end
