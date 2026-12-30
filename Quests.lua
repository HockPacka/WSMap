-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Quests.lua
-- Live tracked & active quests, objective map regions, and public events from WildStar APIs.
-- Verified against Carbine UI/ZoneMap/ZoneMap.lua (GetMapRegions() takes NO arguments and
-- returns { { nWorldId, nWorldZoneId, tRegions, tIndicator = { x, y, z } }, ... }).
-----------------------------------------------------------------------------------------------

require "QuestLib"
require "PlayerPathLib"
require "PublicEventsLib"

local OM = OpenMapNS
local Quests = {}
OM.Quests = Quests

Quests.markers = {}
Quests.regions = {}
Quests.lastRefresh = 0
Quests._lastSig = ""

local function ResolveContId(nWorldId, fallbackContId)
    if nWorldId and OM.Stitch and OM.Stitch.contByWorldId and OM.Stitch.contByWorldId[nWorldId] then
        return OM.Stitch.contByWorldId[nWorldId].id
    end
    return fallbackContId
end

local function BuildObjectiveSummary(q, qState)
    local parts = {}
    local objByIdx = {}
    pcall(function()
        local objList = q.GetVisibleObjectiveData and q:GetVisibleObjectiveData() or nil
        if type(objList) ~= "table" then return end
        for _, obj in ipairs(objList) do
            if obj then
                local idx = obj.nIndex
                local needed = obj.nNeeded or 0
                local done = obj.nCompleted or 0
                local desc = obj.strDescription or ""
                local line = desc
                if qState ~= Quest.QuestState_Achieved and needed > 1 then
                    line = string.format("%d/%d %s", done, needed, desc)
                end
                if idx ~= nil then
                    objByIdx[idx] = line
                end
                if desc ~= "" and (qState == Quest.QuestState_Achieved or done < needed or needed == 0) then
                    parts[#parts + 1] = line
                end
            end
        end
    end)
    return objByIdx, table.concat(parts, "\n")
end

local function ExtractVecXZ(v)
    if v == nil then return nil, nil end
    local ok, x, z = pcall(function() return v.x, v.z end)
    if ok and type(x) == "number" and type(z) == "number" then
        return x, z
    end
    return nil, nil
end

local function ExtractRegionPoint(reg)
    if reg == nil then return nil, nil end
    local okInd, ind = pcall(function() return reg.tIndicator end)
    if okInd and ind ~= nil then
        local x, z = ExtractVecXZ(ind)
        if x and z then return x, z end
    end
    -- Fallback: average center of tRegions if tIndicator is missing
    local okRegs, tregs = pcall(function() return reg.tRegions end)
    if okRegs and type(tregs) == "table" and #tregs > 0 then
        local sx, sz, n = 0, 0, 0
        for _, r in pairs(tregs) do
            local x, z = ExtractVecXZ(r)
            if x and z then
                sx = sx + x
                sz = sz + z
                n = n + 1
            elseif type(r) == "table" and type(r.tPoints) == "table" then
                for _, pt in pairs(r.tPoints) do
                    local px, pz = ExtractVecXZ(pt)
                    if px and pz then
                        sx = sx + px
                        sz = sz + pz
                        n = n + 1
                    end
                end
            end
        end
        if n > 0 then
            return sx / n, sz / n
        end
    end
    return nil, nil
end

local function ExtractRegionShapes(reg)
    -- Returns list of raw world-space shapes from reg.tRegions:
    --   { kind = "poly", pts = { {wx, wz}, ... } }
    --   { kind = "circle", wx = x, wz = z, radius = r }
    local shapes = {}
    if reg == nil then return shapes end
    local okRegs, tregs = pcall(function() return reg.tRegions end)
    if not okRegs or type(tregs) ~= "table" then return shapes end

    local function ExtractPolyFromList(list)
        if type(list) ~= "table" then return nil end
        local pts = {}
        for _, pt in pairs(list) do
            local px, pz = ExtractVecXZ(pt)
            if px and pz then
                pts[#pts + 1] = { px, pz }
            end
        end
        if #pts >= 3 then
            -- Cap extreme vertex counts gently so rendering stays ultra fast
            if #pts > 48 then
                local slim = {}
                local step = #pts / 48
                local idx = 1
                while idx <= #pts do
                    slim[#slim + 1] = pts[math.floor(idx)]
                    idx = idx + step
                end
                pts = slim
            end
            return pts
        end
        return nil
    end

    for _, r in pairs(tregs) do
        if r ~= nil then
            -- Case A: table with tPoints polygon
            local okTp, tpts = pcall(function() return r.tPoints end)
            if okTp and type(tpts) == "table" then
                local poly = ExtractPolyFromList(tpts)
                if poly then
                    shapes[#shapes + 1] = { kind = "poly", pts = poly }
                end
            else
                -- Case B: table/userdata with radius + center
                local rad = nil
                pcall(function() rad = r.fRadius or r.nRadius or r.radius end)
                local cx, cz = nil, nil
                pcall(function()
                    local c = r.tLocation or r.tCenter or r.tIndicator or r
                    cx, cz = ExtractVecXZ(c)
                end)
                if type(rad) == "number" and rad > 1 and cx and cz then
                    shapes[#shapes + 1] = { kind = "circle", wx = cx, wz = cz, radius = rad }
                elseif type(r) == "table" then
                    -- Case C: nested array of Vector3 points
                    local poly = ExtractPolyFromList(r)
                    if poly then
                        shapes[#shapes + 1] = { kind = "poly", pts = poly }
                    end
                end
            end
        end
    end
    return shapes
end

-- 2D convex hull (Andrew's monotone chain) in canvas coordinates for clean multi-point outlines
local function ComputeConvexHull(pts)
    local n = #pts
    if n < 3 then return pts end
    local sorted = {}
    for i = 1, n do sorted[i] = pts[i] end
    table.sort(sorted, function(a, b)
        if a[1] ~= b[1] then return a[1] < b[1] end
        return a[2] < b[2]
    end)
    local function Cross(o, a, b)
        return (a[1] - o[1]) * (b[2] - o[2]) - (a[2] - o[2]) * (b[1] - o[1])
    end
    local lower = {}
    for i = 1, n do
        local p = sorted[i]
        while #lower >= 2 and Cross(lower[#lower - 1], lower[#lower], p) <= 0 do
            lower[#lower] = nil
        end
        lower[#lower + 1] = p
    end
    local upper = {}
    for i = n, 1, -1 do
        local p = sorted[i]
        while #upper >= 2 and Cross(upper[#upper - 1], upper[#upper], p) <= 0 do
            upper[#upper] = nil
        end
        upper[#upper + 1] = p
    end
    lower[#lower] = nil
    upper[#upper] = nil
    for i = 1, #upper do lower[#lower + 1] = upper[i] end
    return lower
end

-- Expand convex polygon outward around centroid by padWorld meters (scaled to canvas coords)
local function ExpandPolygon(pts, pad)
    local n = #pts
    if n < 3 or pad <= 0 then return pts end
    local sx, sy = 0, 0
    for i = 1, n do
        sx = sx + pts[i][1]
        sy = sy + pts[i][2]
    end
    local cx, cy = sx / n, sy / n
    local out = {}
    for i = 1, n do
        local dx = pts[i][1] - cx
        local dy = pts[i][2] - cy
        local d = math.sqrt(dx * dx + dy * dy)
        if d > 0.001 then
            out[i] = { pts[i][1] + (dx / d) * pad, pts[i][2] + (dy / d) * pad }
        else
            out[i] = { pts[i][1], pts[i][2] }
        end
    end
    return out
end

-- Build clean clustered area regions (circles / expanded convex hulls) from objective world points
local function AppendClusteredPointRegions(regions, pts, contId, meta)
    local n = #pts
    if n == 0 or not contId or not OM.Stitch then return end
    local c = OM.Stitch.contById and OM.Stitch.contById[contId]
    local cScale = (c and c.scale) or 0.1
    local clusters = {}
    local maxClusterDist = 230.0
    for i = 1, n do
        local p = pts[i]
        local placed = false
        for ci = 1, #clusters do
            local cl = clusters[ci]
            local dx = p[1] - cl.cx
            local dz = p[2] - cl.cz
            if (dx * dx + dz * dz) <= (maxClusterDist * maxClusterDist) then
                local cnt = #cl.pts + 1
                cl.pts[cnt] = p
                cl.cx = cl.cx + (p[1] - cl.cx) / cnt
                cl.cz = cl.cz + (p[2] - cl.cz) / cnt
                placed = true
                break
            end
        end
        if not placed then
            clusters[#clusters + 1] = { cx = p[1], cz = p[2], pts = { p } }
        end
    end

    for ci = 1, #clusters do
        local cl = clusters[ci]
        local ccx, ccy = OM.Stitch.WorldToCanvas(contId, cl.cx, cl.cz)
        if ccx and ccy then
            if #cl.pts >= 3 then
                local canvasPts = {}
                for k = 1, #cl.pts do
                    local kx, ky = OM.Stitch.WorldToCanvas(contId, cl.pts[k][1], cl.pts[k][2])
                    if kx and ky then
                        canvasPts[#canvasPts + 1] = { kx, ky }
                    end
                end
                if #canvasPts >= 3 then
                    local hull = ComputeConvexHull(canvasPts)
                    if #hull >= 3 then
                        local padCanvas = 42.0 * cScale
                        hull = ExpandPolygon(hull, padCanvas)
                        local maxR = 0
                        for k = 1, #hull do
                            local dx = hull[k][1] - ccx
                            local dy = hull[k][2] - ccy
                            local d = math.sqrt(dx * dx + dy * dy)
                            if d > maxR then maxR = d end
                        end
                        regions[#regions + 1] = {
                            kind = "poly",
                            cont = contId,
                            cx = ccx,
                            cy = ccy,
                            radiusCanvas = math.max(maxR, 35.0 * cScale),
                            pts = hull,
                            isActive = meta.isActive,
                            isAchieved = meta.isAchieved,
                            qNum = meta.qNum,
                            color = meta.color,
                        }
                    end
                end
            elseif #cl.pts == 2 then
                local dx = cl.pts[2][1] - cl.pts[1][1]
                local dz = cl.pts[2][2] - cl.pts[1][2]
                local rad = math.min(200.0, math.sqrt(dx * dx + dz * dz) * 0.5 + 42.0)
                regions[#regions + 1] = {
                    kind = "circle",
                    cont = contId,
                    cx = ccx,
                    cy = ccy,
                    worldRadius = rad,
                    isActive = meta.isActive,
                    isAchieved = meta.isAchieved,
                    qNum = meta.qNum,
                    color = meta.color,
                }
            else
                regions[#regions + 1] = {
                    kind = "circle",
                    cont = contId,
                    cx = ccx,
                    cy = ccy,
                    worldRadius = meta.defaultRadius or 55.0,
                    isActive = meta.isActive,
                    isAchieved = meta.isAchieved,
                    qNum = meta.qNum,
                    color = meta.color,
                }
            end
        end
    end
end

function Quests.Refresh(force)
    local now = os.clock() or 0
    if not force and (now - Quests.lastRefresh) < 1.5 then
        return Quests.markers
    end
    Quests.lastRefresh = now

    local out = {}
    local regions = {}
    local seenQuestObj = {}
    local seenQuests = {}
    local questEntries = {}
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if not pl and OM.Nav and OM.Nav.UpdatePlayer then
        pl = OM.Nav.UpdatePlayer()
    end
    local curContId = pl and pl.cont and pl.cont.id or nil
    local db = OM.DB or OM.DefaultSettings
    Quests._debugLog = {}

    local function CollectQuest(q)
        if not q then return end
        local qState = nil
        pcall(function() qState = q:GetState() end)
        if qState == nil then return end

        local qid = nil
        pcall(function() if q.GetId then qid = q:GetId() end end)
        local qTitle = "Quest"
        pcall(function() qTitle = q:GetTitle() or "Quest" end)
        local qKey = tostring(qid or qTitle)
        if seenQuests[qKey] then return end
        seenQuests[qKey] = true

        -- Skip completed quests when hideCompletedQuests is enabled
        if db.hideCompletedQuests ~= false and qState == Quest.QuestState_Completed then
            return
        end
        -- Skip unaccepted Mentioned/Unknown quests that are too high level
        if db.hideHighLevelQuests ~= false and (qState == Quest.QuestState_Mentioned or qState == Quest.QuestState_Unknown) then
            local plvl, clvl = 0, 0
            pcall(function() plvl = GameLib.GetPlayerLevel() or 0 end)
            pcall(function() clvl = q:GetConLevel() or 0 end)
            if plvl > 0 and clvl > 0 and (clvl - 3) > plvl then
                return
            end
        end

        local isActive = false
        pcall(function() if q.IsActiveQuest then isActive = (q:IsActiveQuest() == true) end end)
        questEntries[#questEntries + 1] = {
            q = q,
            qid = tonumber(qid) or 999999,
            qTitle = qTitle,
            qKey = qKey,
            qState = qState,
            isActive = isActive,
        }
    end

    local function ProcessQuest(entry, qNum)
        local q = entry.q
        local qid = (entry.qid ~= 999999) and entry.qid or nil
        local qTitle = entry.qTitle
        local qKey = entry.qKey
        local qState = entry.qState
        local isActive = entry.isActive

        local isAchieved = (qState == Quest.QuestState_Achieved)
        local isCommTurnIn = false
        local isCommFromRec = false
        pcall(function() if q.IsCommunicatorReceived then isCommTurnIn = (q:IsCommunicatorReceived() == true) end end)
        pcall(function() if q.IsCommunicatorReceivedFromRec then isCommFromRec = (q:IsCommunicatorReceivedFromRec() == true) end end)
        local hasCommTurnIn = isCommTurnIn and not isCommFromRec
        local color = isAchieved and (hasCommTurnIn and "ff38b6ff" or "ff52ff9b") or (isActive and "ff5ce1ff" or "ffffd166")
        local icon = isAchieved and (hasCommTurnIn and "IconSprites:Icon_MapNode_Map_Quest" or "CRB_MinimapSprites:sprMM_QuestCompleteUntracked") or "CRB_MinimapSprites:sprMM_QuestTracked"
        local commTag = hasCommTurnIn and " [Comms Turn-In]" or ""
        local regMeta = { isActive = isActive, isAchieved = isAchieved, qNum = qNum, color = color, defaultRadius = isAchieved and 22.0 or 55.0 }

        local objByIdx, allSummary = BuildObjectiveSummary(q, qState)

        -- Carbine ZoneMap.lua calls queCurr:GetMapRegions() with NO arguments!
        local addedForQuest = 0
        local addedRegionForQuest = 0
        local regPtsByCont = {}
        local regs = nil
        local okReg, errReg = pcall(function() regs = q:GetMapRegions() end)
        if okReg and type(regs) == "table" then
            for objIdx, reg in pairs(regs) do
                local wx, wz = ExtractRegionPoint(reg)
                local nwid = nil
                pcall(function() nwid = reg.nWorldId end)
                local contId = ResolveContId(nwid, curContId)
                if contId then
                    -- Extract real area polygon/circle shapes for objective zone outlines!
                    local shapes = ExtractRegionShapes(reg)
                    if #shapes > 0 and not isAchieved then
                        for si = 1, #shapes do
                            local sh = shapes[si]
                            if sh.kind == "poly" then
                                local cPts = {}
                                local sx, sy = 0, 0
                                for pi = 1, #sh.pts do
                                    local kx, ky = nil, nil
                                    if OM.Stitch then kx, ky = OM.Stitch.WorldToCanvas(contId, sh.pts[pi][1], sh.pts[pi][2]) end
                                    if kx and ky then
                                        cPts[#cPts + 1] = { kx, ky }
                                        sx = sx + kx
                                        sy = sy + ky
                                    end
                                end
                                if #cPts >= 3 then
                                    local ccx, ccy = sx / #cPts, sy / #cPts
                                    local maxR = 0
                                    for pi = 1, #cPts do
                                        local dx = cPts[pi][1] - ccx
                                        local dy = cPts[pi][2] - ccy
                                        local d = math.sqrt(dx * dx + dy * dy)
                                        if d > maxR then maxR = d end
                                    end
                                    -- Skip degenerate / continent-spanning polygons
                                    if maxR >= 2.0 and maxR <= 260.0 then
                                        regions[#regions + 1] = {
                                            kind = "poly",
                                            cont = contId,
                                            cx = ccx,
                                            cy = ccy,
                                            radiusCanvas = maxR,
                                            pts = cPts,
                                            isActive = isActive,
                                            isAchieved = isAchieved,
                                            qNum = qNum,
                                            color = color,
                                        }
                                        addedRegionForQuest = addedRegionForQuest + 1
                                    end
                                end
                            elseif sh.kind == "circle" then
                                local ccx, ccy = nil, nil
                                if OM.Stitch then ccx, ccy = OM.Stitch.WorldToCanvas(contId, sh.wx, sh.wz) end
                                if ccx and ccy then
                                    regions[#regions + 1] = {
                                        kind = "circle",
                                        cont = contId,
                                        cx = ccx,
                                        cy = ccy,
                                        worldRadius = math.min(260.0, math.max(18.0, sh.radius)),
                                        isActive = isActive,
                                        isAchieved = isAchieved,
                                        qNum = qNum,
                                        color = color,
                                    }
                                    addedRegionForQuest = addedRegionForQuest + 1
                                end
                            end
                        end
                    end
                end
                if wx and wz and contId then
                    if not regPtsByCont[contId] then regPtsByCont[contId] = {} end
                    regPtsByCont[contId][#regPtsByCont[contId] + 1] = { wx, wz }
                    local dedupeKey = string.format("%s|%d|%d|%d", qKey, contId, math.floor(wx / 8), math.floor(wz / 8))
                    if not seenQuestObj[dedupeKey] then
                        local cx, cy = nil, nil
                        if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz) end
                        if cx and cy then
                            seenQuestObj[dedupeKey] = true
                            local sub = objByIdx[objIdx] or allSummary or (isAchieved and (hasCommTurnIn and "Ready to turn in via Comms" or "Ready to turn in") or "")
                            if hasCommTurnIn and sub ~= "" and not string.find(sub, "Comms", 1, true) then
                                sub = sub .. "\nTurn in via Communicator"
                            end
                            local header = isAchieved and (qTitle .. (hasCommTurnIn and " (Comms Turn In)" or " (Turn In)")) or string.format("(%d) %s%s", qNum, qTitle, commTag)
                            out[#out + 1] = {
                                kind = "Quest",
                                qNum = qNum,
                                isActive = isActive,
                                title = header,
                                sub = sub,
                                cx = cx,
                                cy = cy,
                                cont = contId,
                                x = wx,
                                y = wz,
                                color = color,
                                icon = icon,
                                quest = q,
                                isAchieved = isAchieved,
                            }
                            addedForQuest = addedForQuest + 1
                        end
                    end
                end
            end
        end

        -- If GetMapRegions() returned points without polygon shapes, draw clean area circles/hulls!
        if addedRegionForQuest == 0 then
            for contId, pts in pairs(regPtsByCont) do
                AppendClusteredPointRegions(regions, pts, contId, regMeta)
            end
        end

        -- Fallback to exact QuestObjective.csv + WorldLocation2.csv coords whenever GetMapRegions() is empty!
        local qoData = (qid and OM.Data and OM.Data.QuestObjectives and OM.Data.QuestObjectives[qid]) or nil
        local csvCalls, csvW2cNil, csvDedup = 0, 0, 0
        if addedForQuest == 0 and qoData then
            local csvPtsByCont = {}
            local function AddCsvPoint(contId, wx, wz, subText)
                csvCalls = csvCalls + 1
                contId = tonumber(contId)
                wx = tonumber(wx)
                wz = tonumber(wz)
                if not contId or not wx or not wz then return end
                if not csvPtsByCont[contId] then csvPtsByCont[contId] = {} end
                csvPtsByCont[contId][#csvPtsByCont[contId] + 1] = { wx, wz }
                local dedupeKey = string.format("%s|%d|%d|%d", qKey, contId, math.floor(wx / 8), math.floor(wz / 8))
                if seenQuestObj[dedupeKey] then
                    csvDedup = csvDedup + 1
                    return
                end
                local cx, cy = nil, nil
                if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz) end
                if cx and cy then
                    seenQuestObj[dedupeKey] = true
                    local finalSub = subText or allSummary or (isAchieved and (hasCommTurnIn and "Ready to turn in via Comms" or "Ready to turn in") or "")
                    if hasCommTurnIn and finalSub ~= "" and not string.find(finalSub, "Comms", 1, true) then
                        finalSub = finalSub .. "\nTurn in via Communicator"
                    end
                    local header = isAchieved and (qTitle .. (hasCommTurnIn and " (Comms Turn In)" or " (Turn In)")) or string.format("(%d) %s%s", qNum, qTitle, commTag)
                    out[#out + 1] = {
                        kind = "Quest",
                        qNum = qNum,
                        isActive = isActive,
                        title = header,
                        sub = finalSub,
                        cx = cx,
                        cy = cy,
                        cont = contId,
                        x = wx,
                        y = wz,
                        color = color,
                        icon = icon,
                        quest = q,
                        isAchieved = isAchieved,
                        fromCsv = true,
                    }
                    addedForQuest = addedForQuest + 1
                else
                    csvW2cNil = csvW2cNil + 1
                end
            end

            if isAchieved and qoData.r then
                AddCsvPoint(qoData.r[1], qoData.r[2], qoData.r[3], "Ready to turn in")
            elseif qoData.o then
                local objList = nil
                pcall(function() objList = q.GetVisibleObjectiveData and q:GetVisibleObjectiveData() or nil end)
                local placedAny = false
                if type(objList) == "table" and #objList > 0 then
                    for _, obj in ipairs(objList) do
                        local needed = obj and obj.nNeeded or 0
                        local done = obj and obj.nCompleted or 0
                        local idx = obj and obj.nIndex
                        if idx ~= nil and (done < needed or needed == 0) and qoData.o[idx] then
                            local sub = objByIdx[idx] or obj.strDescription or allSummary
                            for _, pt in ipairs(qoData.o[idx]) do
                                AddCsvPoint(pt[1], pt[2], pt[3], sub)
                                placedAny = true
                            end
                        end
                    end
                end
                if not placedAny then
                    for idx, pts in pairs(qoData.o) do
                        for _, pt in ipairs(pts) do
                            AddCsvPoint(pt[1], pt[2], pt[3], objByIdx[idx] or allSummary)
                        end
                    end
                end
            elseif qoData.r then
                AddCsvPoint(qoData.r[1], qoData.r[2], qoData.r[3], allSummary)
            end

            for contId, pts in pairs(csvPtsByCont) do
                AppendClusteredPointRegions(regions, pts, contId, regMeta)
            end
        end

        if addedForQuest == 0 and #Quests._debugLog < 4 then
            Quests._debugLog[#Quests._debugLog + 1] = string.format(
                "%s (id=%s st=%s): 0 pts (okReg=%s regN=%s csv=%s calls=%d nilW2C=%d dup=%d)",
                qTitle, tostring(qid), tostring(qState), tostring(okReg),
                tostring(type(regs) == "table" and "tbl" or type(regs)),
                tostring(qoData ~= nil), csvCalls, csvW2cNil, csvDedup
            )
        end
    end

    -- 1a. Tracked episodes (exact ZoneMap.lua call signature!)
    local ok1, err1 = pcall(function()
        if not QuestLib or not QuestLib.GetTrackedEpisodes then return end
        local eps = QuestLib.GetTrackedEpisodes(false) or {}
        for _, ep in pairs(eps) do
            if ep and ep.GetTrackedQuests then
                local okQ, qList = pcall(function() return ep:GetTrackedQuests(0, false) end)
                if not okQ or type(qList) ~= "table" then
                    okQ, qList = pcall(function() return ep:GetTrackedQuests() end)
                end
                if okQ and type(qList) == "table" then
                    for _, q in pairs(qList) do
                        local okP, errP = pcall(CollectQuest, q)
                        if not okP and #Quests._debugLog < 6 then
                            Quests._debugLog[#Quests._debugLog + 1] = "ERR1: " .. tostring(errP)
                        end
                    end
                end
            end
        end
    end)
    if not ok1 and #Quests._debugLog < 6 then
        Quests._debugLog[#Quests._debugLog + 1] = "OUTER1: " .. tostring(err1)
    end

    -- 1b. Also check active/accepted quests from GetAllEpisodes(false, true) in case a quest is untracked
    pcall(function()
        if not QuestLib or not QuestLib.GetAllEpisodes or not QuestLib.GetKnownCategories then return end
        local cats = QuestLib.GetKnownCategories() or {}
        local eps = QuestLib.GetAllEpisodes(false, true) or {}
        for _, ep in pairs(eps) do
            if ep and ep.GetAllQuests then
                for _, qc in pairs(cats) do
                    local cid = nil
                    pcall(function() if qc and qc.GetId then cid = qc:GetId() end end)
                    if cid ~= nil then
                        local okQ, qList = pcall(function() return ep:GetAllQuests(cid) end)
                        if okQ and type(qList) == "table" then
                            for _, q in pairs(qList) do
                                local st = nil
                                pcall(function() st = q:GetState() end)
                                if st == Quest.QuestState_Accepted or st == Quest.QuestState_Achieved then
                                    CollectQuest(q)
                                end
                            end
                        end
                    end
                end
            end
        end
    end)

    -- Deterministic ordering: active quest first, then by ID / title so quest numbers NEVER jump!
    table.sort(questEntries, function(a, b)
        if a.isActive ~= b.isActive then return a.isActive end
        if a.qid ~= b.qid then return a.qid < b.qid end
        return a.qTitle < b.qTitle
    end)
    for i = 1, #questEntries do
        local okP, errP = pcall(ProcessQuest, questEntries[i], i)
        if not okP and #Quests._debugLog < 6 then
            Quests._debugLog[#Quests._debugLog + 1] = "PROC: " .. tostring(errP)
        end
    end

    -- 1c. Live Player Path Missions (Explorer / Settler / Scientist / Soldier)
    pcall(function()
        if not PlayerPathLib or not PlayerPathLib.GetCurrentEpisode or not PlayerPathLib.GetPlayerPathType then return end
        local ep = PlayerPathLib.GetCurrentEpisode()
        if not ep or not ep.GetMissions then return end
        local pType = PlayerPathLib.GetPlayerPathType()
        local pMeta = {
            [0] = { icon = "IconSprites:Icon_MapNode_Map_Soldier",   col = "ffff6b6b", name = "Soldier" },
            [1] = { icon = "IconSprites:Icon_MapNode_Map_Settler",   col = "ff52ff9b", name = "Settler" },
            [2] = { icon = "IconSprites:Icon_MapNode_Map_Scientist", col = "ff5cc8ff", name = "Scientist" },
            [3] = { icon = "IconSprites:Icon_MapNode_Map_Explorer",  col = "ffffd166", name = "Explorer" },
        }
        local meta = pMeta[pType] or { icon = "IconSprites:Icon_MapNode_Map_Explorer", col = "ff6fe378", name = "Path" }
        for _, pm in ipairs(ep:GetMissions() or {}) do
            if pm and pm.GetMapRegions then
                local st = pm.GetMissionState and pm:GetMissionState() or 0
                local isDone = (PathMission and st == PathMission.PathMissionState_Complete)
                if not isDone then
                    local nm = (pm.GetName and pm:GetName()) or (meta.name .. " Mission")
                    local regs = nil
                    pcall(function() regs = pm:GetMapRegions() end)
                    if type(regs) == "table" then
                        for _, reg in pairs(regs) do
                            local wx, wz = ExtractRegionPoint(reg)
                            local contId = ResolveContId(reg and reg.nWorldId, curContId)
                            if wx and wz and contId then
                                local cx, cy = nil, nil
                                if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz) end
                                if cx and cy then
                                    out[#out + 1] = {
                                        kind = "Path",
                                        title = nm,
                                        sub = meta.name .. " Path Mission",
                                        cx = cx,
                                        cy = cy,
                                        cont = contId,
                                        x = wx,
                                        y = wz,
                                        color = meta.col,
                                        icon = meta.icon,
                                    }
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
    end)

    -- 2. Active Public Events
    pcall(function()
        if not PublicEventsLib or not PublicEventsLib.GetActivePublicEventList then return end
        local events = PublicEventsLib.GetActivePublicEventList() or {}
        for _, ev in ipairs(events) do
            local locs = ev:GetLocations() or {}
            local loc = locs[1]
            if loc and loc.x and loc.z and curContId then
                local cx, cy = OM.Stitch.WorldToCanvas(curContId, loc.x, loc.z)
                if cx then
                    out[#out + 1] = {
                        kind = "Event",
                        title = ev:GetName() or "Public Event",
                        sub = ev:GetElapsedTime() and "Active Event" or "",
                        cx = cx,
                        cy = cy,
                        cont = curContId,
                        x = loc.x,
                        y = loc.z,
                        color = "ff52ff9b",
                        icon = "CRB_MinimapSprites:sprMM_BattlegroundActive",
                    }
                end
            end
        end
    end)

    Quests.markers = out
    Quests.regions = regions
    local sig = tostring(#out) .. "#" .. tostring(#regions)
    for i = 1, math.min(#out, 16) do
        local m = out[i]
        sig = sig .. "|" .. tostring(m.qNum or 0) .. ":" .. tostring(m.isActive and 1 or 0) .. ":" .. tostring(m.isAchieved and 1 or 0) .. ":" .. tostring(math.floor(m.x or 0)) .. ":" .. tostring(math.floor(m.y or 0))
    end
    if sig ~= Quests._lastSig then
        Quests._lastSig = sig
        if OM.WorldMap and OM.WorldMap.RequestRender then
            OM.WorldMap.RequestRender()
        end
    end
    return out
end
