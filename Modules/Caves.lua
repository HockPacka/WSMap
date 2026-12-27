-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Modules/Caves.lua (Submodule: "caves")
-- Displays all 257 caves, caverns, exo-labs, vaults, mines & subzone interior maps directly
-- on Planet Nexus! Click any cave icon to open its full 2048x2048 map in InteriorOverlay.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS

local _cavesCache, _cavesLang = nil, nil

local function BuildCaveMarkers()
    local isDe = OM.IsGerman()
    if _cavesCache and _cavesLang == isDe then return _cavesCache end
    _cavesLang = isDe
    local out = {}
    local zones = (OM.Stitch and OM.Stitch.interiorZones) or {}
    for i = 1, #zones do
        local z = zones[i]
        -- Only caves/subzones that sit on one of our Planet Nexus continents (skip separate raid/instance worlds)
        if z.cont and z.cont > 0 and z.parent and z.parent ~= 0 and OM.Stitch.contById[z.cont] then
            -- Use exact WildStar entrance/door/exit coordinate (ex, ez) when available!
            local wx = z.ex or ((z.wx0 + z.wx1) * 0.5)
            local wz = z.ez or ((z.wz0 + z.wz1) * 0.5)
            local cx, cy = OM.Stitch.WorldToCanvas(z.cont, wx, wz)
            if cx and cy then
                local nm = OM.LocName(z)
                local parentZ = OM.Stitch.zoneById[z.parent]
                local parentNm = parentZ and OM.LocName(parentZ) or ""
                local sub = (parentNm ~= "")
                    and string.format("%s • %s", isDe and "Höhle / Innenraum" or "Cave / Interior", parentNm)
                    or  (isDe and "Höhle / Innenraum" or "Cave / Interior")
                local tip = string.format(
                    "<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"ffffc878\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ffeaf6ff\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">%s</P>",
                    nm, sub, isDe and "Klick öffnet 2048×2048 Innenkarte" or "Click to open 2048×2048 interior map"
                )
                out[#out + 1] = {
                    cont   = z.cont,
                    x      = wx,
                    y      = wz,
                    cx     = cx,
                    cy     = cy,
                    fac    = "",
                    title  = nm,
                    size   = 24,
                    sprite = "IconSprites:Icon_MapNode_Map_Gate",
                    color  = "ffffc878",
                    tooltip = tip,
                    zone   = z,
                }
            end
        end
    end
    _cavesCache = out
    return out
end

local function OnCaveClick(item)
    if item and item.zone and OM.Dungeons and OM.Dungeons.OpenZoneInterior then
        OM.Dungeons.OpenZoneInterior(item.zone)
    end
end

if OM.Modules then
    OM.Modules.Register({
        id         = "caves",
        nameDe     = "Höhlen & Innenräume (257)",
        nameEn     = "Caves & Interiors (257)",
        descDe     = "257 Höhlen, Kavernen, Exo-Labs & Gewölbe (klickbar)",
        descEn     = "257 caves, caverns, exo-labs & vaults (clickable)",
        icon       = "IconSprites:Icon_MapNode_Map_Gate",
        minZoom    = 0.78,
        maxDraw    = 100,
        defaultOn  = true,
        getMarkers = BuildCaveMarkers,
        onClick    = OnCaveClick,
    })
end
