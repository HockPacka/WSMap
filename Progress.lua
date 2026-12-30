-----------------------------------------------------------------------------------------------
-- WSMap — Progress.lua (Zone Progress & Collectibles Journal!)
-- Large centered Adventure-Guide-style window matching the Raids & Dungeons Journal:
--   • Top Continent Tabs: All | Olyssia | Alizar | Isigrol | Arcterra | Farside | Halon | Islands
--   • Visual Zone Card Grid with zone map preview, Visited badge, level range & collectible bar
--   • Split Detail View:
--       Left  = Collectible Categories (Datacubes, Journals, Tales, Challenges, Path, Taxis,
--               World Bosses, Events, Dungeons & Raids) with live X/Y counters & progress bars
--       Right = Every collectible/node in that zone synced live via OM.Sync (click to locate!)
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Progress = {}
OM.Progress = Progress

Progress.isOpen = false
Progress.activeTab = "All"          -- "All" or continent key ("Olyssia", "Alizar", ...)
Progress.selectedZoneId = nil       -- nil = Card Grid view, non-nil = Split Detail view
Progress.selectedCat = "datacube"
Progress.hideDone = false
Progress.searchQuery = ""
Progress.itemActions = {}
Progress._zoneIndex = nil

local kTabs = { "All", "Olyssia", "Alizar", "Isigrol", "Arcterra", "Farside", "HalonRing", "Coralus" }

local kPathMeta = {
    [0] = { en = "Soldier Nodes",   icon = "IconSprites:Icon_MapNode_Map_Soldier",   col = "ffff6b6b" },
    [1] = { en = "Settler Hubs",    icon = "IconSprites:Icon_MapNode_Map_Settler",   col = "ff52ff9b" },
    [2] = { en = "Scientist Nodes", icon = "IconSprites:Icon_MapNode_Map_Scientist", col = "ff5cc8ff" },
    [3] = { en = "Explorer Nodes",  icon = "IconSprites:Icon_MapNode_Map_Explorer",  col = "ffffd166" },
}

local kFacColor = {
    Exile     = "ff3be0ff",
    Dominion  = "ffff6b6b",
    Contested = "ffffd166",
}

local function ResolveOutdoorZoneId(contId, wx, wz)
    if not OM.Stitch or not OM.Stitch.ZoneAtWorld then return nil end
    local z = OM.Stitch.ZoneAtWorld(contId, wx, wz)
    if not z then return nil end
    if z.parent and z.parent > 0 then
        local pz = OM.Stitch.zoneById and OM.Stitch.zoneById[z.parent]
        if pz and pz.spr and pz.spr ~= "" then
            return pz.id
        end
    end
    return z.id
end

-- Build spatial zone -> nodes index ONCE (subsequent opens are instant!)
local function EnsureZoneIndex()
    if Progress._zoneIndex then return Progress._zoneIndex end
    local idx = {}
    local function Bucket(zid)
        local b = idx[zid]
        if not b then
            b = {
                quest = {},
                datacube = {},
                journals = {},
                tales = {},
                challenge = {},
                worldboss = {},
                path = {},
                event = {},
                taxi = {},
                dungeon = {},
            }
            idx[zid] = b
        end
        return b
    end

    local wmData = (OM.Data and OM.Data.WorldMarkers) or {}
    local seenDcId = {}
    for i = 1, #wmData do
        local m = wmData[i]
        local kind = m[1]
        if kind == "datacube" then
            local zid = ResolveOutdoorZoneId(m[2], m[3], m[4])
            if zid then
                local b = Bucket(zid)
                local en = m[6] or ""
                local refId = tonumber(m[8]) or 0
                local entry = {
                    cont = m[2],
                    x = m[3],
                    z = m[4],
                    en = en ~= "" and en or "Datacube",
                    de = m[7] or "",
                    id = refId,
                    pathType = m[5],
                }
                if string.sub(en, 1, 6) == "TALES:" then
                    -- Multi-part Tale / Chronicle world spot
                    b.tales[#b.tales + 1] = entry
                elseif string.sub(en, 1, 15) == "DATACUBE ENTRY:" or string.sub(en, 1, 9) == "DATACUBE:" then
                    -- Deduplicate duplicate spawn records (DATACUBE ENTRY: vs DATACUBE:) by numeric ID!
                    local dk = (refId > 0) and (tostring(zid) .. "|" .. tostring(refId)) or nil
                    if not dk or not seenDcId[dk] then
                        if dk then seenDcId[dk] = true end
                        b.datacube[#b.datacube + 1] = entry
                    end
                else
                    -- Journals, books, dossiers, orders & miscellaneous lore notes
                    b.journals[#b.journals + 1] = entry
                end
            end
        elseif kind == "challenge" or kind == "worldboss" or kind == "path" then
            local zid = ResolveOutdoorZoneId(m[2], m[3], m[4])
            if zid then
                local b = Bucket(zid)
                b[kind][#b[kind] + 1] = {
                    cont = m[2],
                    x = m[3],
                    z = m[4],
                    fac = m[5] or "",
                    en = m[6] or kind,
                    de = m[7] or "",
                    id = tonumber(m[8]) or 0,
                }
            end
        end
    end

    for _, e in ipairs((OM.Data and OM.Data.Events) or {}) do
        local zid = ResolveOutdoorZoneId(e[2], e[3], e[4])
        if zid then
            local b = Bucket(zid)
            b.event[#b.event + 1] = {
                kind = e[1],
                cont = e[2],
                x = e[3],
                z = e[4],
                en = e[7] or "Event",
                de = e[8] or "",
            }
        end
    end

    for _, t in pairs((OM.Data and OM.Data.TaxiNodes) or {}) do
        local zid = ResolveOutdoorZoneId(t.cont, t.x, t.y)
        if zid then
            local b = Bucket(zid)
            b.taxi[#b.taxi + 1] = t
        end
    end

    for _, inst in ipairs((OM.Data and OM.Data.Instances) or {}) do
        local zid = ResolveOutdoorZoneId(inst.cont, inst.x, inst.y)
        if zid then
            local b = Bucket(zid)
            b.dungeon[#b.dungeon + 1] = inst
        end
    end

    -- Deduplicated per-zone quest list from QuestGivers.lua (keeps first NPC coord per quest ID)
    local seenZoneQuest = {}
    for _, qg in ipairs((OM.Data and OM.Data.QuestGivers) or {}) do
        local zid = ResolveOutdoorZoneId(qg[1], qg[2], qg[3])
        local qList = qg[12]
        if zid and type(qList) == "table" then
            local seen = seenZoneQuest[zid]
            if not seen then seen = {} seenZoneQuest[zid] = seen end
            local b = Bucket(zid)
            local fac = qg[4] or ""
            for j = 1, #qList do
                local qi = qList[j]
                local qid = qi[1]
                if qid and qid > 0 and not seen[qid] then
                    seen[qid] = true
                    b.quest[#b.quest + 1] = {
                        id = qid,
                        cont = qg[1],
                        x = qg[2],
                        z = qg[3],
                        fac = fac,
                        npc = qg[8] or "NPC",
                        reqL = qi[2] or 0,
                        conL = qi[3] or 0,
                        title = qi[4] or ("Quest " .. tostring(qid)),
                        flags = qi[7] or 0,
                        reqTbl = qi[9],
                    }
                end
            end
        end
    end

    Progress._zoneIndex = idx
    return idx
end

local function GetPlayerFactionStr()
    local fac = nil
    pcall(function()
        local pu = GameLib.GetPlayerUnit and GameLib.GetPlayerUnit()
        if pu and pu.GetFaction then fac = pu:GetFaction() end
    end)
    if fac == 166 then return "D", "Dominion" end
    return "E", "Exile"
end

local function HasBit(mask, bitIdx)
    if not mask or mask <= 0 or not bitIdx or bitIdx < 0 then return true end
    return (math.floor(mask / (2 ^ bitIdx)) % 2) == 1
end

local function GetZoneFilteredQuests(b)
    if not b or not b.quest then return {}, 0 end
    local pfKey = GetPlayerFactionStr()
    local completedMap, hiddenMap = {}, {}
    local pCls, pRace, pPath = nil, nil, nil
    if OM.QuestCatalog and OM.QuestCatalog.GetCompletedSet then
        completedMap, hiddenMap = OM.QuestCatalog.GetCompletedSet()
    end
    if OM.QuestCatalog and OM.QuestCatalog.GetPlayerFilters then
        _, pCls, pRace, pPath = OM.QuestCatalog.GetPlayerFilters()
    end
    local out = {}
    local doneCnt = 0
    for i = 1, #b.quest do
        local q = b.quest[i]
        local okFac = (q.fac == "" or q.fac == "B" or q.fac == pfKey)
        local okReq = true
        if okFac and type(q.reqTbl) == "table" then
            if q.reqTbl.c and pCls and not HasBit(q.reqTbl.c, pCls) then okReq = false
            elseif q.reqTbl.r and pRace and not HasBit(q.reqTbl.r, pRace) then okReq = false
            elseif q.reqTbl.p ~= nil and pPath ~= nil and q.reqTbl.p ~= pPath then okReq = false
            end
        end
        if okFac and okReq then
            local isDone = (completedMap[q.id] == true)
            local isActive = (not isDone and hiddenMap[q.id] == true)
            if isDone then doneCnt = doneCnt + 1 end
            out[#out + 1] = { q = q, done = isDone, active = isActive }
        end
    end
    return out, doneCnt
end

local function IsDatacubeEntryDone(e)
    if OM.Sync and OM.Sync.IsDatacubeDone and OM.Sync.IsDatacubeDone(e.id, e.en, e.de) then
        return true
    end
    if OM.CharDB and OM.CharDB.collectedDcSpots and OM.Sync and OM.Sync.DcSpotKey then
        local sk = OM.Sync.DcSpotKey(e.cont, e.x, e.z)
        if sk and OM.CharDB.collectedDcSpots[sk] then
            return true
        end
    end
    return false
end

local function GetPlayerPathType()
    local pType = nil
    pcall(function()
        if PlayerPathLib and PlayerPathLib.GetPlayerPathType then
            pType = PlayerPathLib.GetPlayerPathType()
        end
    end)
    return pType
end

local function GetZonePathNodes(b)
    if not b or not b.path then return {}, 0 end
    local pType = GetPlayerPathType()
    local pfKey = nil
    pcall(function()
        local pu = GameLib.GetPlayerUnit and GameLib.GetPlayerUnit()
        if pu and pu.GetFaction then
            pfKey = (pu:GetFaction() == 166) and "D" or "E"
        end
    end)
    local out = {}
    local doneCnt = 0
    for i = 1, #b.path do
        local n = b.path[i]
        local nl = string.lower(n.en or "")
        local skip = false
        if pType ~= nil then
            if string.find(nl, "explorer", 1, true) and pType ~= 3 then skip = true
            elseif string.find(nl, "settler", 1, true) and pType ~= 1 then skip = true
            elseif string.find(nl, "scientist", 1, true) and pType ~= 2 then skip = true
            elseif string.find(nl, "soldier", 1, true) and pType ~= 0 then skip = true
            end
        end
        if not skip and pfKey and n.fac and n.fac ~= "" and n.fac ~= pfKey then
            skip = true
        end
        -- Skip generic "Explorer Node" filler in progress counts when PathMission entries exist
        if not skip then
            local isDone = (n.id and n.id > 0 and OM.Sync and OM.Sync.IsPathMissionDone and OM.Sync.IsPathMissionDone(n.id)) or false
            if isDone then doneCnt = doneCnt + 1 end
            out[#out + 1] = n
        end
    end
    -- Prefer real named PathMission entries (id > 0) for Explorer so the list isn't flooded with generic nodes
    local named = {}
    local namedDone = 0
    for i = 1, #out do
        local n = out[i]
        if n.id and n.id > 0 then
            named[#named + 1] = n
            if OM.Sync and OM.Sync.IsPathMissionDone and OM.Sync.IsPathMissionDone(n.id) then
                namedDone = namedDone + 1
            end
        end
    end
    if #named > 0 then
        return named, namedDone
    end
    return out, doneCnt
end

local function GetZoneStats(z)
    local idx = EnsureZoneIndex()
    local b = idx[z.id]
    local qDone, qTot, qList = 0, 0, {}
    local dcDone, dcTot = 0, 0
    local chDone, chTot = 0, 0
    local txDone, txTot = 0, 0
    local wbTot, evTot, dgTot, pathDone, pathTot = 0, 0, 0, 0, 0

    if b then
        qList, qDone = GetZoneFilteredQuests(b)
        qTot = #qList
        dcTot = #b.datacube
        for i = 1, dcTot do
            if IsDatacubeEntryDone(b.datacube[i]) then dcDone = dcDone + 1 end
        end
        chTot = #b.challenge
        for i = 1, chTot do
            if OM.Sync and OM.Sync.IsChallengeDone and OM.Sync.IsChallengeDone(b.challenge[i].id) then
                chDone = chDone + 1
            end
        end
        txTot = #b.taxi
        for i = 1, txTot do
            if OM.Flights and OM.Flights.IsLearned and OM.Flights.IsLearned(b.taxi[i].id) then
                txDone = txDone + 1
            end
        end
        wbTot = #b.worldboss
        evTot = #b.event
        dgTot = #b.dungeon
        local pNodes, pDone = GetZonePathNodes(b)
        pathTot = #pNodes
        pathDone = pDone
    end

    local jDone, jTot, jItems = 0, 0, {}
    local tDone, tTot, tItems = 0, 0, {}
    local lore = (OM.Sync and OM.Sync.GetLoreForZone) and OM.Sync.GetLoreForZone(z.id, z.en) or { jDone = 0, jTotal = 0, jList = {}, tDone = 0, tTotal = 0, tList = {} }

    -- Prefer WorldMarkers clickable Journals/Tales spots when available, synced live against DatacubeLib!
    if b and #b.journals > 0 then
        jTot = #b.journals
        for i = 1, jTot do
            local e = b.journals[i]
            local done = IsDatacubeEntryDone(e)
            if done then jDone = jDone + 1 end
            jItems[#jItems + 1] = { title = e.en, done = done, x = e.x, z = e.z, cont = e.cont, isSpot = true }
        end
    elseif lore.jTotal > 0 then
        jDone, jTot, jItems = lore.jDone, lore.jTotal, lore.jList
    end

    if b and #b.tales > 0 then
        tTot = #b.tales
        for i = 1, tTot do
            local e = b.tales[i]
            local done = IsDatacubeEntryDone(e)
            if done then tDone = tDone + 1 end
            tItems[#tItems + 1] = { title = e.en, done = done, x = e.x, z = e.z, cont = e.cont, isSpot = true, id = e.id }
        end
    elseif lore.tTotal > 0 then
        tDone, tTot, tItems = lore.tDone, lore.tTotal, lore.tList
    end

    local totTracked = qTot + dcTot + chTot + jTot + tTot + txTot + pathTot
    local doneTracked = qDone + dcDone + chDone + jDone + tDone + txDone + pathDone
    return {
        b = b,
        qDone = qDone, qTot = qTot, qList = qList,
        dcDone = dcDone, dcTot = dcTot,
        chDone = chDone, chTot = chTot,
        jDone = jDone, jTot = jTot, jList = jItems,
        tDone = tDone, tTot = tTot, tList = tItems,
        txDone = txDone, txTot = txTot,
        wbTot = wbTot, evTot = evTot, dgTot = dgTot, pathDone = pathDone, pathTot = pathTot,
        done = doneTracked, total = totTracked,
    }
end

local function GetEligibleZones()
    local out = {}
    local contById = OM.Stitch and OM.Stitch.contById or {}
    local _, pFacName = GetPlayerFactionStr()
    for _, z in ipairs((OM.Stitch and OM.Stitch.outdoorZones) or {}) do
        if z.parent == 0 and z.spr and z.spr ~= "" then
            local c = contById[z.cont]
            if c and (Progress.activeTab == "All" or c.key == Progress.activeTab) then
                out[#out + 1] = z
            end
        end
    end
    -- Sort own faction & contested zones FIRST, then by level range, then opposite faction
    table.sort(out, function(a, b)
        local oa = (a.fac == "" or a.fac == "Contested" or a.fac == pFacName) and 0 or 1
        local ob = (b.fac == "" or b.fac == "Contested" or b.fac == pFacName) and 0 or 1
        if oa ~= ob then return oa < ob end
        local la, lb = a.minL or 0, b.minL or 0
        if la ~= lb then return la < lb end
        return (a.en or "") < (b.en or "")
    end)
    return out
end

local function IsActiveWaypoint(contId, wx, wz, label)
    local wp = OM.CharDB and OM.CharDB.waypoint
    if not wp or not contId or not wx or not wz then return false end
    if wp.cont ~= contId then return false end
    local dx = math.abs((wp.x or 0) - wx)
    local dy = math.abs((wp.y or 0) - wz)
    if dx < 2.0 and dy < 2.0 then
        return true
    end
    if label and wp.label and wp.label == label and dx < 12.0 and dy < 12.0 then
        return true
    end
    return false
end

local function GlideAndWaypoint(contId, wx, wz, label, zoom)
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    local cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz)
    if cx and cy then
        if OM.Nav and OM.Nav.ToggleWaypoint then
            local set = OM.Nav.ToggleWaypoint(cx, cy, contId, wx, wz, label)
            if set and OM.WorldMap and OM.WorldMap.GlideTo then
                OM.WorldMap.GlideTo(cx, cy, zoom or 1.65)
            end
        elseif OM.Nav and OM.Nav.SetWaypoint then
            OM.Nav.SetWaypoint(cx, cy, contId, wx, wz, label)
            if OM.WorldMap and OM.WorldMap.GlideTo then
                OM.WorldMap.GlideTo(cx, cy, zoom or 1.65)
            end
        end
        if Progress.isOpen and Progress.selectedZoneId then
            Progress.RefreshDetail()
        end
    end
end

function Progress.Toggle()
    local wnd = OM.Addon and OM.Addon.wndProgress
    if not wnd then return end
    if OM.Prequests and OM.Prequests.isOpen then OM.Prequests.Close() end
    if OM.BossLoot and OM.BossLoot.isOpen then OM.BossLoot.Close() end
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

function Progress.SetTab(tabKey)
    Progress.activeTab = tabKey or "All"
    Progress.selectedZoneId = nil
    Progress.Refresh()
end

function Progress.SelectZone(zoneId, catKey)
    local z = OM.Stitch and OM.Stitch.zoneById and OM.Stitch.zoneById[tonumber(zoneId)]
    if not z then return end
    Progress.selectedZoneId = z.id
    if catKey and catKey ~= "" then
        Progress.selectedCat = catKey
    else
        Progress.selectedCat = Progress.selectedCat or "datacube"
    end
    Progress.Refresh()
end

function Progress.OpenZone(zoneId)
    local wnd = OM.Addon and OM.Addon.wndProgress
    if not wnd then return end
    if OM.Prequests and OM.Prequests.isOpen then OM.Prequests.Close() end
    if OM.BossLoot and OM.BossLoot.isOpen then OM.BossLoot.Close() end
    Progress.selectedZoneId = tonumber(zoneId)
    Progress.isOpen = true
    wnd:Show(true)
    wnd:ToFront()
    Progress.Refresh()
end

function Progress.OpenCurrentZone()
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if not pl then
        pl = OM.Nav and OM.Nav.UpdatePlayer and OM.Nav.UpdatePlayer()
    end
    local z = pl and pl.zone
    if z and z.parent and z.parent > 0 and OM.Stitch and OM.Stitch.zoneById then
        local pz = OM.Stitch.zoneById[z.parent]
        if pz then z = pz end
    end
    if z and z.id then
        Progress.SelectZone(z.id)
    elseif OM.Addon and OM.Addon.Print then
        OM.Addon:Print("Current zone not available on Planet Nexus.")
    end
end

function Progress.BackToGrid()
    Progress.selectedZoneId = nil
    Progress.Refresh()
end

function Progress.ToggleHideDone()
    Progress.hideDone = not Progress.hideDone
    Progress.Refresh()
end

function Progress.SetSearch(q)
    Progress.searchQuery = string.lower(OM.Trim and OM.Trim(q or "") or (q or ""))
    Progress.Refresh()
end

function Progress.SelectCategory(catKey)
    Progress.selectedCat = catKey
    -- Auto-enable the matching map layer so nodes light up immediately when locating!
    if OM.DB then
        if catKey == "quest" and OM.Modules then OM.Modules.SetEnabled("questgivers", true)
        elseif catKey == "datacube" then OM.DB.showDatacubes = true
        elseif catKey == "challenge" then OM.DB.showChallenges = true
        elseif catKey == "worldboss" then OM.DB.showWorldBosses = true
        elseif catKey == "path" then OM.DB.showPathNodes = true
        elseif catKey == "taxi" then OM.DB.showTaxis = true
        elseif catKey == "dungeon" then OM.DB.showDungeons = true
        elseif catKey == "event" and OM.Modules then OM.Modules.SetEnabled("events", true)
        end
        if OM.WorldMap then OM.WorldMap.RequestRender() end
    end
    Progress.RefreshDetail()
end

function Progress.OnItemClick(idx)
    local fn = Progress.itemActions[tonumber(idx)]
    if fn then fn() end
end

function Progress.OpenSelectedZoneMap()
    if not Progress.selectedZoneId then return end
    local zid = Progress.selectedZoneId
    Progress.Close()
    Progress.JumpToZone(zid)
end

function Progress.JumpToZone(zoneId)
    local z = OM.Stitch and OM.Stitch.zoneById and OM.Stitch.zoneById[zoneId]
    if not z then return end
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    local bx0, by0, bx1, by1 = OM.Stitch.ZoneBoxOnCanvas(z)
    if bx0 then
        OM.WorldMap.GlideTo((bx0 + bx1) * 0.5, (by0 + by1) * 0.5, z.city and 1.85 or 1.05)
    end
end

function Progress.Refresh()
    local wnd = OM.Addon and OM.Addon.wndProgress
    if not wnd then return end

    -- Update top tab underline highlights
    for _, key in ipairs(kTabs) do
        local line = wnd:FindChild("PTabLine_" .. key)
        if line then line:Show(Progress.activeTab == key) end
        local btn = wnd:FindChild("PTab_" .. key)
        if btn then
            btn:SetNormalTextColor(OM.ColorFromHex(Progress.activeTab == key and "ffffe066" or "ff7ee7ff"))
        end
    end

    local apBadge = wnd:FindChild("ProgressAPBadge")
    if apBadge then
        local ap = (OM.Sync and OM.Sync.GetAchievementPoints) and OM.Sync.GetAchievementPoints() or 0
        local visCnt, totZ = 0, 0
        for _, z in ipairs((OM.Stitch and OM.Stitch.outdoorZones) or {}) do
            if z.parent == 0 and z.spr and z.spr ~= "" then
                totZ = totZ + 1
                if OM.Stitch.IsZoneVisited and OM.Stitch.IsZoneVisited(z.id) then
                    visCnt = visCnt + 1
                end
            end
        end
        local parts = {}
        if totZ > 0 then parts[#parts + 1] = string.format("%d/%d Zones", visCnt, totZ) end
        if ap > 0 then parts[#parts + 1] = string.format("%d AP", ap) end
        apBadge:SetText(table.concat(parts, "  •  "))
    end

    local hideBtn = wnd:FindChild("ProgressHideDoneBtn")
    if hideBtn then
        hideBtn:SetText(Progress.hideDone and "Open Only" or "Show All")
        hideBtn:SetNormalTextColor(OM.ColorFromHex(Progress.hideDone and "ff52ff9b" or "ff9ee4ff"))
    end

    local colHeader = wnd:FindChild("ProgressColHeader")
    local gridPane = wnd:FindChild("ProgressGridPane")
    local detailPane = wnd:FindChild("ProgressDetailPane")

    if Progress.selectedZoneId then
        if colHeader then colHeader:Show(false) end
        if gridPane then gridPane:Show(false) end
        if detailPane then detailPane:Show(true) end
        Progress.RefreshDetail()
    else
        if detailPane then detailPane:Show(false) end
        if colHeader then colHeader:Show(true) end
        if gridPane then gridPane:Show(true) end
        Progress.RefreshGrid()
    end
end

function Progress.RefreshGrid()
    local wnd = OM.Addon and OM.Addon.wndProgress
    local grid = wnd and wnd:FindChild("ProgressGridPane")
    if not grid then return end
    grid:DestroyChildren()

    local zones = GetEligibleZones()
    local contById = OM.Stitch and OM.Stitch.contById or {}
    local _, pFacName = GetPlayerFactionStr()
    local pType = GetPlayerPathType()
    local pMeta = (pType ~= nil and kPathMeta[pType]) or { en = "Path Nodes", icon = "IconSprites:Icon_MapNode_Map_Explorer", col = "ff6fe378" }

    for i = 1, #zones do
        local z = zones[i]
        local qMatch = true
        if Progress.searchQuery and Progress.searchQuery ~= "" then
            local q = Progress.searchQuery
            local c = contById[z.cont]
            local hay = string.lower((z.en or "") .. " " .. (z.fac or "") .. " " .. ((c and c.nameEn) or ""))
            qMatch = (string.find(hay, q, 1, true) ~= nil)
        end
        local st = GetZoneStats(z)
        local isComplete = (st.total > 0 and st.done >= st.total)
        if qMatch and not (Progress.hideDone and isComplete) then
        local isOppFac = (z.fac and z.fac ~= "" and z.fac ~= "Contested" and z.fac ~= pFacName)
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "ProgressZoneCard", grid, OM.Addon)
        if row then
            local facHex = kFacColor[z.fac] or "ff226a8c"
            local borderL = row:FindChild("ZBorderL")
            if borderL then borderL:SetBGColor(OM.ColorFromHex(isComplete and "ff52ff9b" or (isOppFac and "55607080" or facHex))) end

            local img = row:FindChild("ZImg")
            if img and z.spr and z.spr ~= "" then
                img:SetSprite(z.spr)
                if isOppFac then img:SetBGColor(OM.ColorFromHex("88aaaaaa")) end
            end

            local title = row:FindChild("ZTitle")
            if title then
                title:SetText(z.en or z.folder or "Zone")
                if isOppFac then title:SetTextColor(OM.ColorFromHex("99b0c4d4")) end
            end

            local lvl = row:FindChild("ZLvl")
            if lvl then
                if z.minL and z.minL > 0 then
                    lvl:SetText((z.minL == z.maxL) and ("Lvl " .. z.minL) or ("Lvl " .. z.minL .. "-" .. z.maxL))
                else
                    lvl:SetText("")
                end
            end

            local vis = OM.Stitch and OM.Stitch.IsZoneVisited and OM.Stitch.IsZoneVisited(z.id)
            local badge = row:FindChild("ZVisitedBadge")
            if badge then badge:Show(vis == true) end

            local pct = (st.total > 0) and OM.Clamp(st.done / st.total, 0, 1) or 0
            local fill = row:FindChild("ZBarFill")
            if fill then
                fill:SetBGColor(OM.ColorFromHex(isComplete and "ff52ff9b" or "ff3be0ff"))
                fill:SetAnchorPoints(0, 0, pct, 1)
            end

            local sumWnd = row:FindChild("ZSummary")
            if sumWnd then
                sumWnd:SetText(st.total > 0 and string.format("%d/%d", st.done, st.total) or "—")
                sumWnd:SetTextColor(OM.ColorFromHex(isComplete and "ff52ff9b" or "ff9ee4ff"))
            end

            local facWnd = row:FindChild("ZFacText")
            if facWnd then
                local c = contById[z.cont]
                local cName = (c and (c.nameEn or c.key)) or ""
                local fStr = (z.fac and z.fac ~= "") and z.fac or ""
                local info = (fStr ~= "" and cName ~= "") and (cName .. "  •  " .. fStr) or (cName ~= "" and cName or fStr)
                if st.total > 0 then
                    info = info .. string.format("  •  %d%%", math.floor(pct * 100 + 0.5))
                end
                facWnd:SetText(info)
            end

            local btn = row:FindChild("CardBtn")
            if btn then btn:SetData({ zoneId = z.id, cat = "quest" }) end

            -- Right-side 10 aligned Feature Icon + X/X cells (clickable straight into that category!)
            local featPane = row:FindChild("ZFeatPane")
            if featPane then
                local feats = {
                    { key = "quest",     icon = "IconSprites:Icon_MapNode_Map_Quest",                   label = "Quests",          done = st.qDone,  total = st.qTot,    col = "ffffe066", tracked = true },
                    { key = "datacube",  icon = "CRB_MinimapSprites:sprMM_EldanStone",                  label = "Datacubes",       done = st.dcDone, total = st.dcTot,   col = "ff3be0ff", tracked = true },
                    { key = "journals",  icon = "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Lore", label = "Journals",        done = st.jDone,  total = st.jTot,    col = "ff70e8ff", tracked = true },
                    { key = "tales",     icon = "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Lore", label = "Tales",           done = st.tDone,  total = st.tTot,    col = "ffc792ff", tracked = true },
                    { key = "challenge", icon = "CRB_MinimapSprites:sprMM_TargetObjective",             label = "Challenges",      done = st.chDone, total = st.chTot,   col = "ffffb347", tracked = true },
                    { key = "taxi",      icon = "IconSprites:Icon_MapNode_Map_Taxi",                    label = "Flight Masters",  done = st.txDone, total = st.txTot,   col = "ffffd166", tracked = true },
                    { key = "path",      icon = pMeta.icon,                                             label = pMeta.en,          done = st.pathDone, total = st.pathTot, col = pMeta.col,  tracked = true },
                    { key = "worldboss", icon = "CRB_MinimapSprites:sprMM_TargetCreature",              label = "World Bosses",    done = 0,         total = st.wbTot,   col = "ffff5c6c", tracked = false },
                    { key = "event",     icon = "IconSprites:Icon_MapNode_Map_Contracts",               label = "Events",          done = 0,         total = st.evTot,   col = "ff5ce1e6", tracked = false },
                    { key = "dungeon",   icon = "IconSprites:Icon_MapNode_Map_Portal",                  label = "Dungeons & Raids",done = 0,         total = st.dgTot,   col = "ff4fe3a5", tracked = false },
                }
                for fi = 1, #feats do
                    local f = feats[fi]
                    local cell = Apollo.LoadForm(OM.Addon.xmlDoc, "ProgressFeatCell", featPane, OM.Addon)
                    if cell then
                        local cx0 = (fi - 1) * 62 + 4
                        cell:SetAnchorOffsets(cx0, 3, cx0 + 60, 55)
                        local fic = cell:FindChild("FeatIcon")
                        local ftx = cell:FindChild("FeatText")
                        local fbt = cell:FindChild("FeatBtn")
                        local hasAny = (f.total > 0)
                        local allDone = (f.tracked and hasAny and f.done >= f.total)
                        if fic then
                            fic:SetSprite(f.icon)
                            fic:SetBGColor(OM.ColorFromHex(hasAny and (allDone and "ff52ff9b" or f.col) or "38506070"))
                        end
                        if ftx then
                            if not hasAny then
                                ftx:SetText("—")
                                ftx:SetTextColor(OM.ColorFromHex("446e8899"))
                            elseif f.tracked then
                                ftx:SetText(string.format("%d/%d", f.done, f.total))
                                ftx:SetTextColor(OM.ColorFromHex(allDone and "ff52ff9b" or "ffeaf6ff"))
                            else
                                ftx:SetText(tostring(f.total))
                                ftx:SetTextColor(OM.ColorFromHex(f.col))
                            end
                        end
                        if fbt then
                            fbt:SetData({ zoneId = z.id, cat = f.key })
                            if f.tracked then
                                fbt:SetTooltip(string.format("%s: %d/%d", f.label, f.done, f.total))
                            else
                                fbt:SetTooltip(string.format("%s: %d", f.label, f.total))
                            end
                        end
                    end
                end
            end
        end
        end
    end

    grid:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    pcall(function() grid:RecalcContentExtents() end)
end

function Progress.RefreshDetail()
    local wnd = OM.Addon and OM.Addon.wndProgress
    if not wnd or not Progress.selectedZoneId then return end
    local z = OM.Stitch and OM.Stitch.zoneById and OM.Stitch.zoneById[Progress.selectedZoneId]
    if not z then return end

    local st = GetZoneStats(z)
    local b = st.b

    local dTitle = wnd:FindChild("PDetailTitle")
    if dTitle then
        local lvlStr = (z.minL and z.minL > 0) and ((z.minL == z.maxL) and string.format("  [Lvl %d]", z.minL) or string.format("  [Lvl %d-%d]", z.minL, z.maxL)) or ""
        dTitle:SetText((z.en or z.folder or "Zone") .. lvlStr)
    end
    local dProg = wnd:FindChild("PDetailProg")
    if dProg then
        local pct = (st.total > 0) and math.floor((st.done / st.total) * 100 + 0.5) or 0
        dProg:SetText(st.total > 0 and string.format("%d / %d Collected (%d%%)", st.done, st.total, pct) or "Explore & Locate")
        dProg:SetTextColor(OM.ColorFromHex(st.total > 0 and st.done >= st.total and "ff52ff9b" or "ffffe066"))
    end

    local pType = GetPlayerPathType()
    local pMeta = (pType ~= nil and kPathMeta[pType]) or { en = "Path Nodes", icon = "IconSprites:Icon_MapNode_Map_Explorer", col = "ff6fe378" }

    local cats = {
        { key = "quest",     icon = "IconSprites:Icon_MapNode_Map_Quest",                       label = "Quests",              done = st.qDone,  total = st.qTot,    col = "ffffe066", tracked = true },
        { key = "datacube",  icon = "CRB_MinimapSprites:sprMM_EldanStone",                      label = "Datacubes",           done = st.dcDone, total = st.dcTot,   col = "ff3be0ff", tracked = true },
        { key = "journals",  icon = "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Lore",     label = "Journals",            done = st.jDone,  total = st.jTot,    col = "ff70e8ff", tracked = true },
        { key = "tales",     icon = "IconSprites:Icon_Windows32_UI_CRB_InterfaceMenu_Lore",     label = "Tales (Chronicles)",  done = st.tDone,  total = st.tTot,    col = "ffc792ff", tracked = true },
        { key = "challenge", icon = "CRB_MinimapSprites:sprMM_TargetObjective",                 label = "Challenges",          done = st.chDone, total = st.chTot,   col = "ffffb347", tracked = true },
        { key = "path",      icon = pMeta.icon,                                                 label = pMeta.en,              done = st.pathDone, total = st.pathTot, col = pMeta.col,  tracked = true },
        { key = "taxi",      icon = "IconSprites:Icon_MapNode_Map_Taxi",                        label = "Flight Masters",      done = st.txDone, total = st.txTot,   col = "ffffd166", tracked = true },
        { key = "worldboss", icon = "CRB_MinimapSprites:sprMM_TargetCreature",                  label = "World Bosses",        done = 0,         total = st.wbTot,   col = "ffff5c6c", tracked = false },
        { key = "event",     icon = "IconSprites:Icon_MapNode_Map_Contracts",                   label = "Events",              done = 0,         total = st.evTot,   col = "ff5ce1e6", tracked = false },
        { key = "dungeon",   icon = "IconSprites:Icon_MapNode_Map_Portal",                      label = "Dungeons & Raids",    done = 0,         total = st.dgTot,   col = "ff4fe3a5", tracked = false },
    }

    -- Keep selected category valid (or fall back to first non-empty category)
    local selCat = nil
    for _, c in ipairs(cats) do
        if c.key == Progress.selectedCat then selCat = c break end
    end
    if not selCat or selCat.total == 0 then
        for _, c in ipairs(cats) do
            if c.total > 0 then selCat = c Progress.selectedCat = c.key break end
        end
    end
    if not selCat then selCat = cats[1] end

    local catList = wnd:FindChild("ProgressCatList")
    if catList then
        catList:DestroyChildren()
        for _, c in ipairs(cats) do
            if c.total > 0 or c.key == "datacube" then
                local row = Apollo.LoadForm(OM.Addon.xmlDoc, "ProgressCatRow", catList, OM.Addon)
                if row then
                    local isSel = (c.key == Progress.selectedCat)
                    local selBar = row:FindChild("CatSelBar")
                    if selBar then selBar:Show(isSel) end
                    local btn = row:FindChild("CatBtn")
                    if btn then btn:SetData(c.key) end
                    local ic = row:FindChild("RowIcon")
                    if ic then ic:SetSprite(c.icon) end
                    local lb = row:FindChild("RowLabel")
                    if lb then
                        lb:SetText(c.label)
                        lb:SetTextColor(OM.ColorFromHex(isSel and "ffffe066" or "ffeaf6ff"))
                    end
                    local vl = row:FindChild("RowValue")
                    local pct = (c.tracked and c.total > 0) and OM.Clamp(c.done / c.total, 0, 1) or 1
                    if vl then
                        if c.tracked then
                            vl:SetText(string.format("%d/%d", c.done, c.total))
                            vl:SetTextColor(OM.ColorFromHex(c.total > 0 and c.done >= c.total and "ff52ff9b" or "ffeaf6ff"))
                        else
                            vl:SetText(tostring(c.total))
                            vl:SetTextColor(OM.ColorFromHex("ff9ee4ff"))
                        end
                    end
                    local fill = row:FindChild("BarFill")
                    if fill then
                        fill:SetBGColor(OM.ColorFromHex((c.tracked and c.total > 0 and c.done >= c.total) and "ff52ff9b" or c.col))
                        fill:SetAnchorPoints(0, 0, c.tracked and pct or 1, 1)
                    end
                end
            end
        end
        catList:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
        pcall(function() catList:RecalcContentExtents() end)
    end

    -- Build right-pane items list for selected category!
    local itemList = wnd:FindChild("ProgressItemList")
    local itemHeader = wnd:FindChild("PItemHeader")
    if itemHeader then
        itemHeader:SetText((z.en or "Zone") .. " — " .. (selCat.label or "Items"))
    end
    if not itemList then return end
    itemList:DestroyChildren()
    Progress.itemActions = {}

    local function PushItem(name, coordsText, statusText, done, stripeHex, actionFn, isWpActive)
        if Progress.hideDone and done and not isWpActive then return end
        if Progress.searchQuery and Progress.searchQuery ~= "" then
            if not string.find(string.lower(name or ""), Progress.searchQuery, 1, true) then
                return
            end
        end
        local idx = #Progress.itemActions + 1
        Progress.itemActions[idx] = actionFn
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "ProgressItemRow", itemList, OM.Addon)
        if not row then return end
        local stripe = row:FindChild("ItemStripe")
        if stripe then stripe:SetBGColor(OM.ColorFromHex((isWpActive or done) and "ff52ff9b" or stripeHex)) end
        local chk = row:FindChild("ItemCheck")
        if chk then
            chk:SetText(isWpActive and "►" or (done and "✓" or "•"))
            chk:SetTextColor(OM.ColorFromHex((isWpActive or done) and "ff52ff9b" or stripeHex))
        end
        local nm = row:FindChild("ItemName")
        if nm then
            nm:SetText(name or "Item")
            nm:SetTextColor(OM.ColorFromHex(isWpActive and "ff52ff9b" or (done and "8852ff9b" or "ffeaf6ff")))
        end
        local cr = row:FindChild("ItemCoords")
        if cr then
            cr:SetText(coordsText or "")
            if isWpActive then cr:SetTextColor(OM.ColorFromHex("ff9effbe")) end
        end
        local stw = row:FindChild("ItemStatus")
        if stw then
            stw:SetText(isWpActive and "Active Pin" or (statusText or (done and "Collected" or "Locate")))
            stw:SetTextColor(OM.ColorFromHex((isWpActive or done) and "ff52ff9b" or "ff7ee7ff"))
        end
        local btn = row:FindChild("ItemBtn")
        if btn then btn:SetData(idx) end
    end

    local sk = selCat.key
    if sk == "quest" then
        local list = {}
        for _, it in ipairs(st.qList or {}) do list[#list + 1] = it end
        table.sort(list, function(a, b2)
            if a.done ~= b2.done then return not a.done end
            if a.active ~= b2.active then return a.active end
            if (a.q.reqL or 0) ~= (b2.q.reqL or 0) then return (a.q.reqL or 0) < (b2.q.reqL or 0) end
            return (a.q.title or "") < (b2.q.title or "")
        end)
        for _, it in ipairs(list) do
            local q = it.q
            local isComm = (math.floor((q.flags or 0) / 4) % 2) == 1
            local isDaily = ((q.flags or 0) % 2) == 1
            local tag = isComm and " [Comms]" or (isDaily and " [Daily]" or "")
            local nm = string.format("%s%s", q.title or "Quest", tag)
            local cr = (q.reqL and q.reqL > 0) and string.format("Lvl %d • %.0f, %.0f", q.reqL, q.x, q.z) or string.format("%.0f, %.0f", q.x, q.z)
            local stTxt = it.done and "Completed" or (it.active and "In Log" or "Waypoint")
            local stripe = isComm and "ff38b6ff" or (isDaily and "ff5ef2b8" or "ffffe066")
            PushItem(nm, cr, stTxt, it.done, stripe, function()
                if OM.Modules then OM.Modules.SetEnabled("questgivers", true) end
                GlideAndWaypoint(q.cont, q.x, q.z, q.title or q.npc, 1.65)
            end, IsActiveWaypoint(q.cont, q.x, q.z, q.title or q.npc))
        end
    elseif sk == "datacube" and b then
        local list = {}
        for _, n in ipairs(b.datacube) do
            list[#list + 1] = { n = n, done = IsDatacubeEntryDone(n) }
        end
        table.sort(list, function(a, b2)
            if a.done ~= b2.done then return not a.done end
            return (a.n.en or "") < (b2.n.en or "")
        end)
        for _, it in ipairs(list) do
            local n = it.n
            PushItem(n.en, string.format("%.0f, %.0f", n.x, n.z), it.done and "Collected" or "Waypoint", it.done, "ff3be0ff", function()
                if OM.DB then OM.DB.showDatacubes = true end
                GlideAndWaypoint(n.cont, n.x, n.z, n.en, 1.85)
            end, IsActiveWaypoint(n.cont, n.x, n.z, n.en))
        end
    elseif sk == "journals" then
        local list = {}
        for _, j in ipairs(st.jList or {}) do list[#list + 1] = j end
        table.sort(list, function(a, b2)
            if a.done ~= b2.done then return not a.done end
            return (a.title or "") < (b2.title or "")
        end)
        for _, j in ipairs(list) do
            if j.isSpot and j.cont and j.x and j.z then
                PushItem(j.title, string.format("%.0f, %.0f", j.x, j.z), j.done and "Collected" or "Waypoint", j.done, "ff70e8ff", function()
                    if OM.DB then OM.DB.showDatacubes = true end
                    GlideAndWaypoint(j.cont, j.x, j.z, j.title, 1.85)
                end, IsActiveWaypoint(j.cont, j.x, j.z, j.title))
            else
                PushItem(j.title, "Zone Lore", j.done and "Collected" or "Open Zone", j.done, "ff70e8ff", function()
                    Progress.OpenSelectedZoneMap()
                end)
            end
        end
    elseif sk == "tales" then
        local list = {}
        for _, t in ipairs(st.tList or {}) do list[#list + 1] = t end
        table.sort(list, function(a, b2)
            if a.done ~= b2.done then return not a.done end
            return (a.title or "") < (b2.title or "")
        end)
        local _, _, dcProg = nil, nil, nil
        if OM.Sync and OM.Sync.GetDatacubes then
            _, _, dcProg = OM.Sync.GetDatacubes()
        end
        for _, t in ipairs(list) do
            if t.isSpot and t.cont and t.x and t.z then
                local p = (t.id and dcProg and dcProg[t.id]) or nil
                local cTxt = p and string.format("%d/%d • %.0f, %.0f", p.done or 0, p.total or 0, t.x, t.z) or string.format("%.0f, %.0f", t.x, t.z)
                PushItem(t.title, cTxt, t.done and "Collected" or "Waypoint", t.done, "ffc792ff", function()
                    if OM.DB then OM.DB.showDatacubes = true end
                    GlideAndWaypoint(t.cont, t.x, t.z, t.title, 1.85)
                end, IsActiveWaypoint(t.cont, t.x, t.z, t.title))
            else
                local pTxt = "Chronicle"
                if t.numTotal and t.numTotal > 0 then
                    pTxt = string.format("%d/%d parts", t.numDone or 0, t.numTotal)
                end
                PushItem(t.title, pTxt, t.done and "Collected" or "Open Zone", t.done, "ffc792ff", function()
                    Progress.OpenSelectedZoneMap()
                end)
            end
        end
    elseif sk == "challenge" and b then
        local list = {}
        for _, n in ipairs(b.challenge) do
            local done = OM.Sync and OM.Sync.IsChallengeDone and OM.Sync.IsChallengeDone(n.id) or false
            list[#list + 1] = { n = n, done = done }
        end
        table.sort(list, function(a, b2)
            if a.done ~= b2.done then return not a.done end
            return (a.n.en or "") < (b2.n.en or "")
        end)
        for _, it in ipairs(list) do
            local n = it.n
            PushItem(n.en, string.format("%.0f, %.0f", n.x, n.z), it.done and "Completed" or "Waypoint", it.done, "ffffb347", function()
                if OM.DB then OM.DB.showChallenges = true end
                GlideAndWaypoint(n.cont, n.x, n.z, n.en, 1.7)
            end, IsActiveWaypoint(n.cont, n.x, n.z, n.en))
        end
    elseif sk == "path" and b then
        local nodes = GetZonePathNodes(b)
        local list = {}
        for _, n in ipairs(nodes) do
            local done = (n.id and n.id > 0 and OM.Sync and OM.Sync.IsPathMissionDone and OM.Sync.IsPathMissionDone(n.id)) or false
            list[#list + 1] = { n = n, done = done }
        end
        table.sort(list, function(a, b2)
            if a.done ~= b2.done then return not a.done end
            return (a.n.en or "") < (b2.n.en or "")
        end)
        for _, it in ipairs(list) do
            local n = it.n
            PushItem(n.en, string.format("%.0f, %.0f", n.x, n.z), it.done and "Completed" or "Waypoint", it.done, pMeta.col, function()
                if OM.DB then OM.DB.showPathNodes = true end
                GlideAndWaypoint(n.cont, n.x, n.z, n.en, 1.7)
            end, IsActiveWaypoint(n.cont, n.x, n.z, n.en))
        end
    elseif sk == "taxi" and b then
        local list = {}
        for _, t in ipairs(b.taxi) do
            local learned = OM.Flights and OM.Flights.IsLearned and OM.Flights.IsLearned(t.id) or false
            list[#list + 1] = { t = t, learned = learned }
        end
        table.sort(list, function(a, b2)
            if a.learned ~= b2.learned then return not a.learned end
            return (a.t.en or "") < (b2.t.en or "")
        end)
        for _, it in ipairs(list) do
            local t = it.t
            local nm = OM.LocName and OM.LocName(t) or t.en
            PushItem(nm, string.format("%.0f, %.0f", t.x, t.y), it.learned and "Unlocked" or "Waypoint", it.learned, "ffffd166", function()
                if OM.DB then OM.DB.showTaxis = true end
                GlideAndWaypoint(t.cont, t.x, t.y, nm, 1.55)
            end, IsActiveWaypoint(t.cont, t.x, t.y, nm))
        end
    elseif sk == "worldboss" and b then
        for _, n in ipairs(b.worldboss) do
            PushItem(n.en, string.format("%.0f, %.0f", n.x, n.z), "Waypoint", false, "ffff5c6c", function()
                if OM.DB then OM.DB.showWorldBosses = true end
                GlideAndWaypoint(n.cont, n.x, n.z, n.en, 1.55)
            end, IsActiveWaypoint(n.cont, n.x, n.z, n.en))
        end
    elseif sk == "event" and b then
        for _, e in ipairs(b.event) do
            local col = (e.kind == "live") and "ffffd166" or "ff5ce1e6"
            PushItem(e.en, string.format("%.0f, %.0f", e.x, e.z), e.kind == "live" and "Seasonal" or "Event", false, col, function()
                if OM.Modules then OM.Modules.SetEnabled("events", true) end
                GlideAndWaypoint(e.cont, e.x, e.z, e.en, 1.45)
            end, IsActiveWaypoint(e.cont, e.x, e.z, e.en))
        end
    elseif sk == "dungeon" and b then
        for _, inst in ipairs(b.dungeon) do
            local nm = OM.LocName and OM.LocName(inst) or inst.en
            local sub = string.format("%s [%d-%d]", inst.kind or "Dungeon", inst.minL or 0, inst.maxL or 0)
            PushItem(nm, sub, "Open Map", false, "ff4fe3a5", function()
                Progress.Close()
                if OM.Dungeons and OM.Dungeons.OpenInstance then
                    OM.Dungeons.OpenInstance(inst)
                end
            end)
        end
    end

    if #Progress.itemActions == 0 then
        PushItem("No open items in this category", "", "", true, "ff52ff9b", function() end)
    end

    itemList:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    pcall(function() itemList:RecalcContentExtents() end)
end
