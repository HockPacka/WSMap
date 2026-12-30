-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Nav.lua
-- Find Me, reopen behavior, active waypoint, live player/group positions, unified search.
-----------------------------------------------------------------------------------------------

require "GroupLib"

local OM = OpenMapNS
local Nav = {}
OM.Nav = Nav

Nav.lastPlayerLoc = nil
Nav.pingStartTs = -999
Nav.pingDuration = 2.4

function Nav.TriggerPing(duration)
    Nav.pingStartTs = os.clock() or 0
    Nav.pingDuration = duration or 2.4
    if OM.WorldMap and OM.WorldMap.RequestOverlay then
        OM.WorldMap.RequestOverlay()
    end
end

function Nav.IsPingActive(now)
    now = now or os.clock() or 0
    local dt = now - (Nav.pingStartTs or -999)
    return dt >= 0 and dt < (Nav.pingDuration or 2.4)
end

function Nav.UpdatePlayer()
    local loc = OM.Stitch.GetCurrentPlayerLocation()
    if loc then
        Nav.lastPlayerLoc = loc
    end
    return loc
end

function Nav.FindMe(bInstant)
    local loc = Nav.UpdatePlayer()
    if not loc then
        OM.Addon:Print("Player position not available on this map.")
        return false
    end
    if OM.Dungeons and OM.Dungeons.active then
        OM.Dungeons.Close()
    end
    local targetZoom = loc.zone and loc.zone.city and 1.85 or 1.15
    if OM.DB then
        OM.DB.followPlayer = true
    end
    if OM.WorldMap then
        if bInstant then
            OM.WorldMap.SetView(loc.cx, loc.cy, targetZoom)
        else
            OM.WorldMap.GlideTo(loc.cx, loc.cy, targetZoom)
        end
    end
    Nav.TriggerPing(2.4)
    if not bInstant and OM.Addon and OM.Addon.SetStatusText then
        OM.Addon:SetStatusText("Follow Player: ON (drag map to stop)")
    end
    return true
end

function Nav.ResetWorldView(bInstant)
    if OM.DB then
        OM.DB.followPlayer = false
    end
    if OM.Dungeons and OM.Dungeons.active then
        OM.Dungeons.Close()
    end
    if OM.WorldMap then
        local vw = OM.WorldMap.view.vw or 1100
        local vh = OM.WorldMap.view.vh or 660
        local fit = math.min(vw / (OM.Data.WORLD_W or 4680), vh / (OM.Data.WORLD_H or 2480)) * 0.96
        if bInstant then
            OM.WorldMap.SetView((OM.Data.WORLD_W or 4680) * 0.5, (OM.Data.WORLD_H or 2480) * 0.5, fit)
        else
            OM.WorldMap.GlideTo((OM.Data.WORLD_W or 4680) * 0.5, (OM.Data.WORLD_H or 2480) * 0.5, fit)
        end
    end
end

function Nav.UpdateClearWPButton()
    local main = OM.Addon and OM.Addon.wndMain
    if not main then return end
    local hasWp = (OM.CharDB and OM.CharDB.waypoint ~= nil)
    for _, nm in ipairs({ "BtnClearWPBack", "BtnClearWP", "BtnClearWPIcon" }) do
        local w = main:FindChild(nm)
        if w then w:Show(hasWp == true) end
    end
end

function Nav.IsSameWaypoint(contId, wx, wz, label)
    local wp = OM.CharDB and OM.CharDB.waypoint
    if not wp then return false end
    if contId and wp.cont and wp.cont ~= contId then return false end
    if wx and wz and wp.x and wp.y then
        if math.abs(wp.x - wx) < 3.0 and math.abs(wp.y - wz) < 3.0 then
            return true
        end
    end
    if label and wp.label and wp.label == label and wx and wz and wp.x and wp.y then
        if math.abs(wp.x - wx) < 16.0 and math.abs(wp.y - wz) < 16.0 then
            return true
        end
    end
    return false
end

function Nav.SetWaypoint(cx, cy, contId, wx, wz, label)
    if not OM.CharDB then return end
    OM.CharDB.waypoint = {
        cx = cx,
        cy = cy,
        cont = contId,
        x = wx,
        y = wz,
        label = label or "Waypoint",
    }
    -- Only set WildStar native navpoint when on the player's CURRENT continent!
    pcall(function()
        local pl = Nav.lastPlayerLoc
        if GameLib.SetNavPoint and wx and wz and pl and pl.cont and pl.cont.id == contId then
            GameLib.SetNavPoint({ x = wx, y = 0, z = wz })
        elseif GameLib.ClearNavPoint then
            GameLib.ClearNavPoint()
        end
    end)
    Nav.UpdateClearWPButton()
    OM.Fire("VIEW_DIRTY")
    OM.Fire("WP_CHANGED", OM.CharDB.waypoint)
end

function Nav.ToggleWaypoint(cx, cy, contId, wx, wz, label)
    if Nav.IsSameWaypoint(contId, wx, wz, label) then
        Nav.ClearWaypoint()
        if OM.Addon and OM.Addon.SetStatusText then
            OM.Addon:SetStatusText("Waypoint cleared")
        end
        return false
    end
    Nav.SetWaypoint(cx, cy, contId, wx, wz, label)
    if OM.Addon and OM.Addon.SetStatusText then
        OM.Addon:SetStatusText("Waypoint: " .. tostring(label or "Target") .. " (Right-click to clear)")
    end
    return true
end

function Nav.ClearWaypoint()
    if OM.CharDB then
        OM.CharDB.waypoint = nil
    end
    pcall(function()
        if GameLib.ClearNavPoint then GameLib.ClearNavPoint() end
    end)
    Nav.UpdateClearWPButton()
    OM.Fire("VIEW_DIRTY")
    OM.Fire("WP_CHANGED", nil)
end

function Nav.GetWaypointDistanceText()
    local wp = OM.CharDB and OM.CharDB.waypoint
    local pl = Nav.lastPlayerLoc
    if not wp then return nil end
    if pl and pl.cont and wp.cont == pl.cont.id and wp.x and wp.y then
        local dx = wp.x - pl.x
        local dz = wp.y - pl.z
        local d = math.sqrt(dx * dx + dz * dz)
        if d >= 1000 then
            return string.format("%s: %.1f km", wp.label or "WP", d / 1000.0)
        end
        return string.format("%s: %d m", wp.label or "WP", math.floor(d + 0.5))
    end
    return wp.label or "WP"
end

-- Live party & raid positions mapped onto Planet Nexus
function Nav.GetGroupPositions()
    local out = {}
    if not GroupLib or not GroupLib.InGroup() then return out end
    local count = GroupLib.GetMemberCount() or 0
    for i = 1, count do
        local u = GroupLib.GetUnitForGroupMember(i)
        if u and u ~= GameLib.GetPlayerUnit() then
            local pos = u:GetPosition()
            if pos then
                local pl = Nav.lastPlayerLoc
                local contId = pl and pl.cont and pl.cont.id
                if contId then
                    local cx, cy = OM.Stitch.WorldToCanvas(contId, pos.x, pos.z)
                    if cx then
                        out[#out + 1] = {
                            name = u:GetName() or ("Member " .. i),
                            cx = cx,
                            cy = cy,
                            color = GroupLib.InRaid() and "ff60d2ff" or "ff52ff9b",
                        }
                    end
                end
            end
        end
    end
    return out
end

-- Unified search across continents, zones, cities, dungeons/interiors, taxis, POIs, pins
function Nav.Search(query, maxResults)
    query = string.lower(OM.Trim(query or ""))
    if #query < 2 then return {} end
    maxResults = maxResults or 24
    local res = {}

    local function Push(kind, title, sub, score, onPick)
        res[#res + 1] = { kind = kind, title = title, sub = sub or "", score = score, onPick = onPick }
    end

    local function MatchScore(name)
        if not name or name == "" then return nil end
        local low = string.lower(name)
        local pos = string.find(low, query, 1, true)
        if not pos then return nil end
        if low == query then return 100 end
        if pos == 1 then return 80 end
        return 50 - math.min(pos, 30)
    end

    -- Continents
    for _, c in ipairs((OM.Data and OM.Data.Continents) or {}) do
        local sc = MatchScore(c.nameEn) or MatchScore(c.nameDe)
        if sc then
            Push("Continent", OM.LocName(c), OM.IsGerman() and c.subDe or c.subEn, sc + 15, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                OM.WorldMap.GlideTo(c.cx + c.cw * 0.5, c.cy + c.ch * 0.5, 0.52)
            end)
        end
    end

    -- Outdoor zones & cities
    for _, z in ipairs(OM.Stitch.outdoorZones) do
        local sc = MatchScore(z.en) or MatchScore(z.de) or MatchScore(z.folder)
        if sc then
            local bx0, by0, bx1, by1 = OM.Stitch.ZoneBoxOnCanvas(z)
            local sub = (z.minL > 0) and (OM.L("LVL") .. " " .. z.minL .. "-" .. z.maxL) or (z.city and "City" or "Zone")
            Push(z.city and "City" or "Zone", OM.LocName(z), sub, sc + 12, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                OM.WorldMap.GlideTo((bx0 + bx1) * 0.5, (by0 + by1) * 0.5, z.city and 1.9 or 1.05)
            end)
        end
    end

    -- Major Dungeon / Raid / Adventure entrances
    for _, inst in ipairs((OM.Data and OM.Data.Instances) or {}) do
        local sc = MatchScore(inst.en) or MatchScore(inst.de)
        if sc then
            Push(inst.kind, OM.LocName(inst), OM.L("LVL") .. " " .. inst.minL .. "-" .. inst.maxL, sc + 10, function()
                local cx, cy = OM.Stitch.WorldToCanvas(inst.cont, inst.x, inst.y)
                if cx then
                    if OM.Dungeons then OM.Dungeons.OpenInstance(inst) end
                end
            end)
        end
    end

    -- All 476+ Interior maps (caves, exo-labs, dungeons, raids, shiphands)
    for _, z in ipairs(OM.Stitch.interiorZones) do
        local sc = MatchScore(z.en) or MatchScore(z.de) or MatchScore(z.folder)
        if sc then
            Push("Interior", OM.LocName(z), z.folder, sc, function()
                if OM.Dungeons then OM.Dungeons.OpenZoneInterior(z) end
            end)
        end
    end

    -- Flight masters (Taxis)
    for _, t in pairs((OM.Data and OM.Data.TaxiNodes) or {}) do
        local sc = MatchScore(t.en) or MatchScore(t.de)
        if sc then
            Push("Taxi", OM.LocName(t), "Flight Master", sc + 2, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                local cx, cy = OM.Stitch.WorldToCanvas(t.cont, t.x, t.y)
                if cx then OM.WorldMap.GlideTo(cx, cy, 1.4) end
            end)
        end
    end

    -- POIs
    for _, p in ipairs((OM.Data and OM.Data.POIs) or {}) do
        local sc = MatchScore(p.en) or MatchScore(p.de)
        if sc then
            Push("POI", OM.LocName(p), "", sc, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                local cx, cy = OM.Stitch.WorldToCanvas(p.cont, p.x, p.y)
                if cx then OM.WorldMap.GlideTo(cx, cy, 1.55) end
            end)
        end
    end

    -- 3,233 Real WildStar World Markers (Datacubes, Vendors, AMP Reset, Bank, AH, Bosses, etc.)
    for _, m in ipairs((OM.Data and OM.Data.WorldMarkers) or {}) do
        local sc = MatchScore(m[6]) or MatchScore(m[7]) or MatchScore(m[1])
        if sc then
            local cat = string.upper(string.sub(m[1], 1, 1)) .. string.sub(m[1], 2)
            local nm = (OM.IsGerman() and m[7] and m[7] ~= "") and m[7] or m[6]
            Push(cat, nm, m[5] ~= "" and (m[5] == "E" and "Exile" or "Dominion") or "", sc + 1, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                local cx, cy = OM.Stitch.WorldToCanvas(m[2], m[3], m[4])
                if cx then
                    OM.Nav.SetWaypoint(cx, cy, m[2], m[3], m[4], nm)
                    OM.WorldMap.GlideTo(cx, cy, 1.55)
                end
            end)
        end
    end

    -- 116 Public & Live/Seasonal Events
    for _, e in ipairs((OM.Data and OM.Data.Events) or {}) do
        local sc = MatchScore(e[7]) or MatchScore(e[8])
        if sc then
            local nm = (OM.IsGerman() and e[8] and e[8] ~= "") and e[8] or e[7]
            local sub = (e[1] == "live") and "Live Event" or ((e[6] and e[6] > 0) and ("Public Event Lvl " .. e[6] .. "+") or "Public Event")
            Push("Event", nm, sub, sc + 3, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                local cx, cy = OM.Stitch.WorldToCanvas(e[2], e[3], e[4])
                if cx then
                    OM.Nav.SetWaypoint(cx, cy, e[2], e[3], e[4], nm)
                    OM.WorldMap.GlideTo(cx, cy, 1.25)
                end
            end)
        end
    end

    -- 1,064 Quest Givers (matches NPC name OR quest title!)
    for _, q in ipairs((OM.Data and OM.Data.QuestGivers) or {}) do
        local sc = MatchScore(q[8]) or MatchScore(q[9]) or MatchScore(q[10]) or MatchScore(q[11])
        if sc then
            local nm = (OM.IsGerman() and q[9] and q[9] ~= "") and q[9] or q[8]
            local sub = (q[6] and q[6] > 0) and (OM.L("LVL") .. " " .. q[6] .. "-" .. q[7] .. " • " .. q[5] .. "Q") or (q[5] .. "Q")
            Push("Quest", nm, sub, sc - 2, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                local cx, cy = OM.Stitch.WorldToCanvas(q[1], q[2], q[3])
                if cx then
                    OM.Nav.SetWaypoint(cx, cy, q[1], q[2], q[3], nm)
                    OM.WorldMap.GlideTo(cx, cy, 1.50)
                end
            end)
        end
    end

    -- User pins
    for _, pin in ipairs((OM.DB and OM.DB.pins) or {}) do
        local sc = MatchScore(pin.note)
        if sc then
            Push("Pin", pin.note or "Pin", "User Pin", sc + 8, function()
                if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close() end
                OM.WorldMap.GlideTo(pin.cx, pin.cy, 1.4)
            end)
        end
    end

    table.sort(res, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        return a.title < b.title
    end)

    local trimmed = {}
    for i = 1, math.min(#res, maxResults) do
        trimmed[i] = res[i]
    end
    return trimmed
end

-- Find nearest world marker / taxi / dungeon to current player location & set GPS waypoint!
local kNearestAliases = {
    amp = "amp", reset = "amp", trainer = "amp",
    bank = "bank", vault = "bank",
    ah = "auction", auction = "auction", cx = "auction",
    armor = "armor", ruestung = "armor",
    weapon = "weapon", waffe = "weapon",
    vendor = "vendor", shop = "vendor", repair = "vendor", haendler = "vendor",
    trade = "trade",
    mount = "mount", reittier = "mount",
    housing = "housing", house = "housing",
    special = "special", elder = "special", renown = "special", pvp = "special",
    mail = "mail", post = "mail", brief = "mail",
    craft = "craft", rune = "craft", station = "craft",
    dye = "dye", costume = "dye", wardrobe = "dye",
    bind = "bind", transmat = "bind",
    service = "service", contract = "service",
    datacube = "datacube", cube = "datacube", dc = "datacube",
    boss = "worldboss", worldboss = "worldboss",
    challenge = "challenge",
    hub = "questhub", questhub = "questhub",
    taxi = "__taxi__", flight = "__taxi__",
    dungeon = "__dungeon__", instance = "__dungeon__",
}

function Nav.FindNearest(rawType)
    local pl = Nav.UpdatePlayer()
    if not pl or not pl.cont then
        OM.Addon:Print("Player position not available.")
        return false
    end
    local key = kNearestAliases[string.lower(OM.Trim(rawType or ""))]
    if not key then
        OM.Addon:Print("Usage: /wsmap nearest amp|bank|ah|armor|weapon|vendor|mail|craft|dye|bind|mount|datacube|boss|taxi|dungeon")
        return false
    end

    local bestD, bestLabel, bestCont, bestX, bestZ, bestInst = math.huge, nil, nil, nil, nil, nil
    local pFac = nil
    local pu = GameLib.GetPlayerUnit()
    if pu and pu.GetFaction then pcall(function() pFac = pu:GetFaction() end) end
    local pFacCode = (pFac == 167 and "E") or (pFac == 166 and "D") or nil

    local function Consider(cont, wx, wz, label, facMatch, inst)
        if cont ~= pl.cont.id then return end
        if facMatch == false then return end
        local dx, dz = wx - pl.x, wz - pl.z
        local d2 = dx * dx + dz * dz
        if d2 < bestD then
            bestD = d2
            bestLabel, bestCont, bestX, bestZ, bestInst = label, cont, wx, wz, inst
        end
    end

    if key == "__taxi__" then
        for _, t in pairs((OM.Data and OM.Data.TaxiNodes) or {}) do
            local okFac = (not pFacCode) or (not t.fac or t.fac == 0 or t.fac == pFac)
            Consider(t.cont, t.x, t.y, OM.LocName(t), okFac)
        end
    elseif key == "__dungeon__" then
        for _, inst in ipairs((OM.Data and OM.Data.Instances) or {}) do
            Consider(inst.cont, inst.x, inst.y, OM.LocName(inst), true, inst)
        end
    else
        local isDe = OM.IsGerman()
        for _, m in ipairs((OM.Data and OM.Data.WorldMarkers) or {}) do
            if m[1] == key then
                local okFac = (not pFacCode) or (m[5] == "" or m[5] == pFacCode)
                Consider(m[2], m[3], m[4], (isDe and m[7] ~= "" and m[7]) or m[6], okFac)
            end
        end
    end

    if not bestLabel then
        OM.Addon:Print("No matching '" .. tostring(rawType) .. "' found on " .. OM.LocName(pl.cont) .. ".")
        return false
    end

    local dist = math.floor(math.sqrt(bestD) + 0.5)
    local cx, cy = OM.Stitch.WorldToCanvas(bestCont, bestX, bestZ)
    if cx then
        Nav.SetWaypoint(cx, cy, bestCont, bestX, bestZ, bestLabel)
        if OM.Addon and OM.Addon.OpenMap then OM.Addon:OpenMap() end
        if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
        OM.WorldMap.GlideTo(cx, cy, 1.55)
    end
    OM.Addon:Print(string.format("Nearest %s: %s (%dm)", tostring(rawType), bestLabel, dist))
    return true
end
