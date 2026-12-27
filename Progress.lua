-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Progress.lua
-- Bottom-right expandable Collectibles & Node-Locator drawer!
-- Click any category bar (Datacubes, Challenges, World Bosses, Path Nodes, Events, Taxis,
-- Dungeons, Zones) to expand its EXACT node positions — click any node to glide straight
-- there and drop a GPS waypoint (and automatically enable that layer on Planet Nexus!).
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Progress = {}
OM.Progress = Progress

Progress.isOpen = false
Progress.scope = "zone"      -- "zone" (current zone only) or "all" (whole Planet Nexus)
Progress.hideDone = false
Progress.expanded = "datacube"
Progress.nodeActions = {}

local kPathMeta = {
    [0] = { en = "Soldier",   de = "Soldat",          icon = "IconSprites:Icon_MapNode_Map_Soldier",   col = "ffff6b6b" },
    [1] = { en = "Settler",   de = "Siedler",         icon = "IconSprites:Icon_MapNode_Map_Settler",   col = "ff52ff9b" },
    [2] = { en = "Scientist", de = "Wissenschaftler", icon = "IconSprites:Icon_MapNode_Map_Scientist", col = "ff5cc8ff" },
    [3] = { en = "Explorer",  de = "Entdecker",       icon = "IconSprites:Icon_MapNode_Map_Explorer",  col = "ffffd166" },
}

local function CountTable(t)
    if type(t) ~= "table" then return 0 end
    local n = 0
    for _, v in pairs(t) do if v then n = n + 1 end end
    return n
end

local function CountComplete(list)
    if type(list) ~= "table" then return 0, 0 end
    local done, total = 0, 0
    for _, entry in pairs(list) do
        total = total + 1
        if entry.bIsComplete then done = done + 1 end
    end
    return done, total
end

local function GetCollectedDatacubeTitles()
    local set = {}
    pcall(function()
        if not DatacubeLib or not DatacubeLib.GetZonesWithDatacubes or not DatacubeLib.GetDatacubesForZone then return end
        for _, zi in pairs(DatacubeLib.GetZonesWithDatacubes() or {}) do
            local zid = zi.nZoneId or zi.id
            if zid then
                for _, dc in pairs(DatacubeLib.GetDatacubesForZone(zid) or {}) do
                    if dc.bIsComplete and dc.strTitle and dc.strTitle ~= "" then
                        set[string.lower(dc.strTitle)] = true
                    end
                end
            end
        end
    end)
    return set
end

local function MatchesScope(contId, wx, wz, filterZoneId)
    if Progress.scope ~= "zone" or not filterZoneId then return true end
    local wzEntry = OM.Stitch and OM.Stitch.ZoneAtWorld(contId, wx, wz)
    return wzEntry and wzEntry.id == filterZoneId
end

function Progress.Toggle()
    local wnd = OM.Addon and OM.Addon.wndProgress
    if not wnd then return end
    Progress.isOpen = not wnd:IsShown()
    wnd:Show(Progress.isOpen)
    if Progress.isOpen then
        wnd:ToFront()
        Progress.Refresh()
    end
end

function Progress.Close()
    local wnd = OM.Addon and OM.Addon.wndProgress
    if wnd then wnd:Show(false) end
    Progress.isOpen = false
end

function Progress.ToggleScope()
    Progress.scope = (Progress.scope == "zone") and "all" or "zone"
    Progress.Refresh()
end

function Progress.ToggleHideDone()
    Progress.hideDone = not Progress.hideDone
    Progress.Refresh()
end

function Progress.ToggleCategory(catKey)
    if Progress.expanded == catKey then
        Progress.expanded = nil
    else
        Progress.expanded = catKey
        -- Auto-enable the corresponding map layer so nodes immediately light up on Planet Nexus!
        if OM.DB then
            if catKey == "datacube" then OM.DB.showDatacubes = true
            elseif catKey == "challenge" then OM.DB.showChallenges = true
            elseif catKey == "worldboss" then OM.DB.showWorldBosses = true
            elseif catKey == "path" then OM.DB.showPathNodes = true
            elseif catKey == "taxi" then OM.DB.showTaxis = true
            elseif catKey == "dungeon" then OM.DB.showDungeons = true
            elseif catKey == "event" and OM.Modules then OM.Modules.SetEnabled("events", true)
            end
            if OM.WorldMap then OM.WorldMap.RequestRender() end
        end
    end
    Progress.Refresh()
end

function Progress.OnNodeClick(nodeIdx)
    local fn = Progress.nodeActions[nodeIdx]
    if fn then fn() end
end

local function AddNodeRow(parent, label, colorHex, actionFn)
    local r = Apollo.LoadForm(OM.Addon.xmlDoc, "ProgressZoneRow", parent, OM.Addon)
    if not r then return end
    local idx = #Progress.nodeActions + 1
    Progress.nodeActions[idx] = actionFn
    local btn = r:FindChild("ZoneBtn")
    if btn then
        btn:SetText("   " .. label)
        btn:SetTextColor(OM.ColorFromHex(colorHex or "ffeaf6ff"))
        btn:SetData("node_" .. tostring(idx))
    end
end

local function AddCatBar(parent, catKey, icon, label, done, total, colorHex, expandOnly)
    local row = Apollo.LoadForm(OM.Addon.xmlDoc, "ProgressBarRow", parent, OM.Addon)
    if not row then return end
    local arrow = (Progress.expanded == catKey) and "▼ " or "▸ "
    local btn = row:FindChild("CatBtn")
    if btn then btn:SetData(catKey) end
    local ic = row:FindChild("RowIcon")
    if ic then ic:SetSprite(icon) end
    local lb = row:FindChild("RowLabel")
    if lb then lb:SetText(arrow .. label) end
    local pct = (total > 0) and OM.Clamp(done / total, 0, 1) or 0
    local vl = row:FindChild("RowValue")
    if vl then
        if expandOnly then
            vl:SetText(tostring(total) .. " Nodes")
            vl:SetTextColor(OM.ColorFromHex("ff9ee4ff"))
        else
            vl:SetText(string.format("%d/%d (%d%%)", done, total, math.floor(pct * 100 + 0.5)))
            vl:SetTextColor(OM.ColorFromHex(pct >= 1.0 and "ff52ff9b" or "ffeaf6ff"))
        end
    end
    local fill = row:FindChild("BarFill")
    if fill then
        fill:SetBGColor(OM.ColorFromHex(pct >= 1.0 and "ff52ff9b" or colorHex))
        fill:SetAnchorPoints(0, 0, expandOnly and 1 or pct, 1)
    end
end

local function GlideAndWaypoint(contId, wx, wz, label, zoom)
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    local cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz)
    if cx and cy then
        OM.Nav.SetWaypoint(cx, cy, contId, wx, wz, label)
        OM.WorldMap.GlideTo(cx, cy, zoom or 1.65)
    end
end

function Progress.Refresh()
    local wnd = OM.Addon and OM.Addon.wndProgress
    if not wnd then return end
    local body = wnd:FindChild("ProgressBody")
    if not body then return end
    body:DestroyChildren()
    Progress.nodeActions = {}

    local isDe = OM.IsGerman()
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    local curZone = pl and pl.zone or nil
    local curZid = curZone and curZone.id or nil
    local useZoneFilter = (Progress.scope == "zone" and curZid ~= nil)

    local scopeBtn = wnd:FindChild("ProgressScopeBtn")
    if scopeBtn then
        if useZoneFilter then
            scopeBtn:SetText(isDe and "Akt. Zone" or "Cur. Zone")
        else
            scopeBtn:SetText(isDe and "Alle Zonen" or "All Zones")
        end
    end
    local title = wnd:FindChild("ProgressTitle")
    local hideBtn = wnd:FindChild("ProgressHideDoneBtn")
    if hideBtn then
        hideBtn:SetText(Progress.hideDone and "Open Only" or "Show All")
        hideBtn:SetTextColor(OM.ColorFromHex(Progress.hideDone and "ff52ff9b" or "ff9ee4ff"))
    end
    local achPts = (OM.Sync and OM.Sync.GetAchievementPoints) and OM.Sync.GetAchievementPoints() or 0
    if title then
        if useZoneFilter then
            title:SetText(OM.LocName(curZone))
        else
            title:SetText(achPts > 0 and string.format("Progress (%d AP)", achPts) or "Progress & Nodes")
        end
    end

    local wmData = (OM.Data and OM.Data.WorldMarkers) or {}

    -- Collect exact node lists matching current scope (synced by numeric ID!)
    local buckets = {
        datacube  = {},
        challenge = {},
        worldboss = {},
        path      = {},
    }
    local dcDoneCount, chDoneCount = 0, 0
    for i = 1, #wmData do
        local m = wmData[i]
        local b = buckets[m[1]]
        if b and MatchesScope(m[2], m[3], m[4], useZoneFilter and curZid or nil) then
            local nm = (isDe and m[7] and m[7] ~= "") and m[7] or m[6]
            local isDone = false
            if m[1] == "datacube" then
                if OM.Sync then
                    isDone = OM.Sync.IsDatacubeDone(m[8], m[6], m[7])
                end
                if isDone then dcDoneCount = dcDoneCount + 1 end
            elseif m[1] == "challenge" then
                if OM.Sync then
                    isDone = OM.Sync.IsChallengeDone(m[8])
                end
                if isDone then chDoneCount = chDoneCount + 1 end
            end
            b[#b + 1] = { cont = m[2], x = m[3], z = m[4], name = nm, done = isDone, id = m[8] }
        end
    end

    -- 1. Datacubes (with live ID-synced collected checkmarks!)
    AddCatBar(body, "datacube", "CRB_MinimapSprites:sprMM_EldanStone",
        "Datacubes", dcDoneCount, #buckets.datacube, "ff3be0ff")
    if Progress.expanded == "datacube" then
        table.sort(buckets.datacube, function(a, b)
            if a.done ~= b.done then return not a.done end
            return a.name < b.name
        end)
        local shown = 0
        for i = 1, #buckets.datacube do
            if shown >= 60 then break end
            local n = buckets.datacube[i]
            if not (Progress.hideDone and n.done) then
                local lbl = string.format("%s %s  (%.0f, %.0f)", n.done and "✓" or "•", n.name, n.x, n.z)
                AddNodeRow(body, lbl, n.done and "8852ff9b" or "ff9ee4ff", function()
                    if OM.DB then OM.DB.showDatacubes = true end
                    GlideAndWaypoint(n.cont, n.x, n.z, n.name, 1.85)
                end)
                shown = shown + 1
            end
        end
    end

    -- 1b. Journals & Tales (Chronicles) synced live via DatacubeLib!
    if OM.Sync and OM.Sync.GetLoreForZone then
        local lore = OM.Sync.GetLoreForZone(useZoneFilter and curZid or nil)
        if lore.jTotal > 0 then
            AddCatBar(body, "journals", "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Lore",
                "Journals", lore.jDone, lore.jTotal, "ff70e8ff")
            if Progress.expanded == "journals" then
                table.sort(lore.jList, function(a, b)
                    if a.done ~= b.done then return not a.done end
                    return a.title < b.title
                end)
                for i = 1, #lore.jList do
                    local jl = lore.jList[i]
                    if not (Progress.hideDone and jl.done) then
                        AddNodeRow(body, (jl.done and "✓ " or "• ") .. jl.title,
                            jl.done and "8852ff9b" or "ff9ee4ff", function()
                                if jl.zoneId then Progress.JumpToZone(jl.zoneId) end
                            end)
                    end
                end
            end
        end
        if lore.tTotal > 0 then
            AddCatBar(body, "tales", "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Lore",
                "Tales (Chronicles)", lore.tDone, lore.tTotal, "ffc792ff")
            if Progress.expanded == "tales" then
                table.sort(lore.tList, function(a, b)
                    if a.done ~= b.done then return not a.done end
                    return a.title < b.title
                end)
                for i = 1, #lore.tList do
                    local tl = lore.tList[i]
                    if not (Progress.hideDone and tl.done) then
                        AddNodeRow(body, (tl.done and "✓ " or "• ") .. tl.title,
                            tl.done and "8852ff9b" or "ffe2b8ff", function()
                                if tl.zoneId then Progress.JumpToZone(tl.zoneId) end
                            end)
                    end
                end
            end
        end
    end

    -- 2. Challenges (with live ID-synced completion checkmarks!)
    AddCatBar(body, "challenge", "CRB_MinimapSprites:sprMM_TargetObjective",
        "Challenges", chDoneCount, #buckets.challenge, "ffffb347")
    if Progress.expanded == "challenge" then
        table.sort(buckets.challenge, function(a, b)
            if a.done ~= b.done then return not a.done end
            return a.name < b.name
        end)
        local shown = 0
        for i = 1, #buckets.challenge do
            if shown >= 60 then break end
            local n = buckets.challenge[i]
            if not (Progress.hideDone and n.done) then
                AddNodeRow(body, string.format("%s %s  (%.0f, %.0f)", n.done and "✓" or "•", n.name, n.x, n.z),
                    n.done and "8852ff9b" or "ffffd494", function()
                    if OM.DB then OM.DB.showChallenges = true end
                    GlideAndWaypoint(n.cont, n.x, n.z, n.name, 1.7)
                end)
                shown = shown + 1
            end
        end
    end

    -- 3. Path Nodes (+ own Path level!)
    local pTitle = isDe and "Pfad-Ziele" or "Path Nodes"
    local pIcon = "IconSprites:Icon_MapNode_Map_Explorer"
    local pCol = "ff6fe378"
    pcall(function()
        if PlayerPathLib and PlayerPathLib.GetPlayerPathType then
            local meta = kPathMeta[PlayerPathLib.GetPlayerPathType()]
            if meta then
                pIcon = meta.icon
                pCol = meta.col
                local lvl = PlayerPathLib.GetPathLevel and PlayerPathLib.GetPathLevel() or 0
                pTitle = string.format("%s (Lvl %d)", isDe and meta.de or meta.en, lvl)
            end
        end
    end)
    AddCatBar(body, "path", pIcon, pTitle, 0, #buckets.path, pCol, true)
    if Progress.expanded == "path" then
        for i = 1, math.min(#buckets.path, 60) do
            local n = buckets.path[i]
            AddNodeRow(body, string.format("• %s  (%.0f, %.0f)", n.name, n.x, n.z), "ff9effbe", function()
                if OM.DB then OM.DB.showPathNodes = true end
                GlideAndWaypoint(n.cont, n.x, n.z, n.name, 1.7)
            end)
        end
    end

    -- 4. World Bosses
    AddCatBar(body, "worldboss", "CRB_MinimapSprites:sprMM_TargetCreature",
        isDe and "Weltbosse" or "World Bosses", 0, #buckets.worldboss, "ffff5c6c", true)
    if Progress.expanded == "worldboss" then
        for i = 1, math.min(#buckets.worldboss, 60) do
            local n = buckets.worldboss[i]
            AddNodeRow(body, string.format("• %s  (%.0f, %.0f)", n.name, n.x, n.z), "ffffa0a8", function()
                if OM.DB then OM.DB.showWorldBosses = true end
                GlideAndWaypoint(n.cont, n.x, n.z, n.name, 1.55)
            end)
        end
    end

    -- 5. Events (Public & Live!)
    local evList = {}
    for _, e in ipairs((OM.Data and OM.Data.Events) or {}) do
        if MatchesScope(e[2], e[3], e[4], useZoneFilter and curZid or nil) then
            evList[#evList + 1] = e
        end
    end
    AddCatBar(body, "event", "IconSprites:Icon_MapNode_Map_Contracts",
        isDe and "Events (Public & Saison)" or "Events (Public & Live)", 0, #evList, "ff5ce1e6", true)
    if Progress.expanded == "event" then
        for i = 1, math.min(#evList, 60) do
            local e = evList[i]
            local nm = (isDe and e[8] ~= "" and e[8]) or e[7]
            local col = (e[1] == "live") and "ffffd166" or "ff88f2ff"
            AddNodeRow(body, string.format("• %s  (%.0f, %.0f)", nm, e[3], e[4]), col, function()
                if OM.Modules then OM.Modules.SetEnabled("events", true) end
                GlideAndWaypoint(e[2], e[3], e[4], nm, 1.45)
            end)
        end
    end

    -- 6. Learned Flight Masters (Taxis)
    local taxiList, taxiDone = {}, 0
    for _, t in pairs((OM.Data and OM.Data.TaxiNodes) or {}) do
        if MatchesScope(t.cont, t.x, t.y, useZoneFilter and curZid or nil) then
            local learned = OM.Flights and OM.Flights.IsLearned(t.id)
            if learned then taxiDone = taxiDone + 1 end
            taxiList[#taxiList + 1] = { t = t, learned = learned }
        end
    end
    AddCatBar(body, "taxi", "IconSprites:Icon_MapNode_Map_Taxi",
        isDe and "Flugmeister (Taxis)" or "Flight Masters", taxiDone, #taxiList, "ffffd166")
    if Progress.expanded == "taxi" then
        table.sort(taxiList, function(a, b)
            if a.learned ~= b.learned then return not a.learned end
            return OM.LocName(a.t) < OM.LocName(b.t)
        end)
        for i = 1, math.min(#taxiList, 60) do
            local it = taxiList[i]
            local nm = OM.LocName(it.t)
            AddNodeRow(body, string.format("%s %s  (%.0f, %.0f)", it.learned and "✓" or "•", nm, it.t.x, it.t.y),
                it.learned and "8852ff9b" or "ffffe28a", function()
                    if OM.DB then OM.DB.showTaxis = true end
                    GlideAndWaypoint(it.t.cont, it.t.x, it.t.y, nm, 1.5)
                end)
        end
    end

    -- 7. Dungeons, Raids & Shiphands
    local instList = {}
    for _, inst in ipairs((OM.Data and OM.Data.Instances) or {}) do
        if MatchesScope(inst.cont, inst.x, inst.y, useZoneFilter and curZid or nil) then
            instList[#instList + 1] = inst
        end
    end
    AddCatBar(body, "dungeon", "IconSprites:Icon_MapNode_Map_Portal",
        isDe and "Dungeons & Raids" or "Dungeons & Raids", 0, #instList, "ff4fe3a5", true)
    if Progress.expanded == "dungeon" then
        for i = 1, math.min(#instList, 40) do
            local inst = instList[i]
            local nm = OM.LocName(inst)
            AddNodeRow(body, string.format("• %s [%s %d-%d]", nm, inst.kind or "Dungeon", inst.minL or 0, inst.maxL or 0),
                "ff7effcc", function()
                    if OM.Dungeons then OM.Dungeons.OpenInstance(inst) end
                end)
        end
    end

    -- 8. Explored Zones (with live Lore Journal/Tale counts!)
    local zVisited, zTotal = 0, 0
    local zRows = {}
    for _, z in ipairs((OM.Stitch and OM.Stitch.outdoorZones) or {}) do
        zTotal = zTotal + 1
        local vis = OM.Stitch.IsZoneVisited(z.id)
        if vis then zVisited = zVisited + 1 end
        local zt = OM.Data and OM.Data.ZoneTotals and OM.Data.ZoneTotals[z.id]
        zRows[#zRows + 1] = { z = z, vis = vis, zt = zt }
    end
    AddCatBar(body, "zones", "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Map",
        isDe and "Entdeckte Zonen" or "Explored Zones", zVisited, zTotal, "ff52ff9b")
    if Progress.expanded == "zones" then
        table.sort(zRows, function(a, b) return OM.LocName(a.z) < OM.LocName(b.z) end)
        for i = 1, #zRows do
            local zr = zRows[i]
            local extra = zr.zt and string.format("  (DC %d • J %d • T %d)", zr.zt.dc, zr.zt.jrn, zr.zt.tale) or ""
            AddNodeRow(body, (zr.vis and "✓ " or "• ") .. OM.LocName(zr.z) .. extra,
                zr.vis and "ff52ff9b" or "ffc2d6e4", function()
                    Progress.JumpToZone(zr.z.id)
                end)
        end
    end

    body:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    pcall(function() body:RecalcContentExtents() end)
end

function Progress.JumpToZone(zoneId)
    local z = OM.Stitch and OM.Stitch.zoneById[zoneId]
    if not z then return end
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    local bx0, by0, bx1, by1 = OM.Stitch.ZoneBoxOnCanvas(z)
    if bx0 then
        OM.WorldMap.GlideTo((bx0 + bx1) * 0.5, (by0 + by1) * 0.5, z.city and 1.85 or 1.05)
    end
end
