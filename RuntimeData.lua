-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — RuntimeData.lua
-- Reads live localized zone, continent, subzone & custom-map info straight from the player's
-- own WildStar client via the embedded ZoneMapWindow — auto-discovers unknown/custom zones!
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Runtime = {}
OM.Runtime = Runtime

Runtime.loaded = false
Runtime.customCount = 0

function Runtime.LoadFromZoneMap(wndZoneMap)
    if not wndZoneMap or Runtime.loaded then return end
    Runtime.loaded = true
    Runtime.customCount = 0

    -- 1. Update localized names + auto-register unknown/custom zones on known continents
    for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
        local ok, zones = pcall(function() return wndZoneMap:GetContinentZoneInfo(c.id) end)
        if ok and type(zones) == "table" then
            for _, zi in ipairs(zones) do
                if zi.id and zi.strName and zi.strName ~= "" then
                    local existing = OM.Stitch.zoneById[zi.id]
                    if existing then
                        existing.liveName = zi.strName
                        if OM.IsGerman() then
                            existing.de = zi.strName
                        else
                            existing.en = zi.strName
                        end
                    elseif OM.Stitch.RegisterZone then
                        -- Auto-discovered custom/new zone from client DB!
                        local folder = zi.strFolder or ("CustomZone_" .. tostring(zi.id))
                        local wx0 = (zi.tWorldCoords and zi.tWorldCoords.nLeft) or c.wx0 or 0
                        local wz0 = (zi.tWorldCoords and zi.tWorldCoords.nTop) or c.wz0 or 0
                        local wx1 = (zi.tWorldCoords and zi.tWorldCoords.nRight) or (wx0 + 1024)
                        local wz1 = (zi.tWorldCoords and zi.tWorldCoords.nBottom) or (wz0 + 1024)
                        OM.Stitch.RegisterZone({
                            id     = zi.id,
                            folder = folder,
                            cont   = c.id,
                            parent = zi.parentZoneId or 0,
                            en     = zi.strName,
                            de     = zi.strName,
                            wx0 = wx0, wz0 = wz0, wx1 = wx1, wz1 = wz1,
                            spr    = "",
                            tex    = zi.strFolder and ("UI\\Maps\\" .. zi.strFolder .. "\\UI_CRB_Revealed.tex") or "",
                        })
                        Runtime.customCount = Runtime.customCount + 1
                    end
                end
            end
        end
    end

    -- 2. Refresh live continent localized names
    for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
        local ok, ci = pcall(function() return wndZoneMap:GetContinentInfo(c.id) end)
        if ok and type(ci) == "table" and ci.strName and ci.strName ~= "" then
            c.liveName = ci.strName
        end
    end

    -- 3. Auto-discover completely new continents (if client API exposes GetAllContinents)
    pcall(function()
        if not wndZoneMap.GetAllContinents then return end
        local all = wndZoneMap:GetAllContinents()
        if type(all) ~= "table" then return end
        for _, ci in ipairs(all) do
            if ci.id and not OM.Stitch.contById[ci.id] and ci.strName and ci.strName ~= "" then
                -- Skip tiny single-instance continents unless they have explicit world bounds
                if ci.tWorldCoords and ci.tWorldCoords.nRight and ci.tWorldCoords.nLeft then
                    local okZ, zlist = pcall(function() return wndZoneMap:GetContinentZoneInfo(ci.id) end)
                    if okZ and type(zlist) == "table" and #zlist > 1 then
                        OM.Stitch.RegisterContinent({
                            id       = ci.id,
                            key      = "Custom_" .. tostring(ci.id),
                            nameEn   = ci.strName,
                            nameDe   = ci.strName,
                            wx0      = ci.tWorldCoords.nLeft,
                            wz0      = ci.tWorldCoords.nTop,
                            wx1      = ci.tWorldCoords.nRight,
                            wz1      = ci.tWorldCoords.nBottom,
                            scale    = 0.085,
                            glow     = { 100, 235, 255 },
                        })
                        Runtime.customCount = Runtime.customCount + 1
                    end
                end
            end
        end
    end)

    if Runtime.customCount > 0 and OM.Addon and OM.Addon.Print then
        OM.Addon:Print(string.format("Auto-discovered %d custom map entries from client.", Runtime.customCount))
    end
end
