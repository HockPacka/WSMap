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

function Quests.Refresh(force)
    local now = os.clock() or 0
    if not force and (now - Quests.lastRefresh) < 1.5 then
        return Quests.markers
    end
    Quests.lastRefresh = now

    local out = {}
    local seenQuestObj = {}
    local seenQuests = {}
    local questNumMap = {}
    local nextQuestNum = 1
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if not pl and OM.Nav and OM.Nav.UpdatePlayer then
        pl = OM.Nav.UpdatePlayer()
    end
    local curContId = pl and pl.cont and pl.cont.id or nil
    local db = OM.DB or OM.DefaultSettings
    Quests._debugLog = {}

    local function ProcessQuest(q)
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

        local qNum = questNumMap[qKey]
        if not qNum then
            qNum = nextQuestNum
            questNumMap[qKey] = qNum
            nextQuestNum = nextQuestNum + 1
        end

        local isAchieved = (qState == Quest.QuestState_Achieved)
        local color = isAchieved and "ff52ff9b" or (isActive and "ff5ce1ff" or "ffffd166")
        local icon = isAchieved and "CRB_MinimapSprites:sprMM_QuestCompleteUntracked" or "CRB_MinimapSprites:sprMM_QuestTracked"

        local objByIdx, allSummary = BuildObjectiveSummary(q, qState)

        -- Carbine ZoneMap.lua calls queCurr:GetMapRegions() with NO arguments!
        local addedForQuest = 0
        local regs = nil
        local okReg, errReg = pcall(function() regs = q:GetMapRegions() end)
        if okReg and type(regs) == "table" then
            for objIdx, reg in pairs(regs) do
                local wx, wz = ExtractRegionPoint(reg)
                local nwid = nil
                pcall(function() nwid = reg.nWorldId end)
                local contId = ResolveContId(nwid, curContId)
                if wx and wz and contId then
                    local dedupeKey = string.format("%s|%d|%d|%d", qKey, contId, math.floor(wx / 8), math.floor(wz / 8))
                    if not seenQuestObj[dedupeKey] then
                        local cx, cy = nil, nil
                        if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz) end
                        if cx and cy then
                            seenQuestObj[dedupeKey] = true
                            local sub = objByIdx[objIdx] or allSummary or (isAchieved and "Ready to turn in" or "")
                            local header = isAchieved and (qTitle .. " (Turn In)") or string.format("(%d) %s", qNum, qTitle)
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

        -- Fallback to exact QuestObjective.csv + WorldLocation2.csv coords whenever GetMapRegions() is empty!
        local qoData = (qid and OM.Data and OM.Data.QuestObjectives and OM.Data.QuestObjectives[qid]) or nil
        local csvCalls, csvW2cNil, csvDedup = 0, 0, 0
        if addedForQuest == 0 and qoData then
            local function AddCsvPoint(contId, wx, wz, subText)
                csvCalls = csvCalls + 1
                contId = tonumber(contId)
                wx = tonumber(wx)
                wz = tonumber(wz)
                if not contId or not wx or not wz then return end
                local dedupeKey = string.format("%s|%d|%d|%d", qKey, contId, math.floor(wx / 8), math.floor(wz / 8))
                if seenQuestObj[dedupeKey] then
                    csvDedup = csvDedup + 1
                    return
                end
                local cx, cy = nil, nil
                if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz) end
                if cx and cy then
                    seenQuestObj[dedupeKey] = true
                    local header = isAchieved and (qTitle .. " (Turn In)") or string.format("(%d) %s", qNum, qTitle)
                    out[#out + 1] = {
                        kind = "Quest",
                        qNum = qNum,
                        isActive = isActive,
                        title = header,
                        sub = subText or allSummary or (isAchieved and "Ready to turn in" or ""),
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
                        local okP, errP = pcall(ProcessQuest, q)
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
                                    ProcessQuest(q)
                                end
                            end
                        end
                    end
                end
            end
        end
    end)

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
    local sig = tostring(#out)
    for i = 1, math.min(#out, 10) do
        sig = sig .. "|" .. tostring(out[i].title) .. ":" .. tostring(math.floor(out[i].x or 0))
    end
    if sig ~= Quests._lastSig then
        Quests._lastSig = sig
        if OM.WorldMap and OM.WorldMap.RequestRender then
            OM.WorldMap.RequestRender()
        end
    end
    return out
end
