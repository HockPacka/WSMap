-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Modules/QuestCatalog.lua (Submodule: "questgivers")
-- Shows all 1,064 Quest Givers across Planet Nexus with live per-character filtering:
--   • hideCompletedQuests: hides Completed, Accepted & Achieved quests (QuestLib + CharDB!)
--   • preq_quest chain check: hides follow-up quests until prerequisite quests are completed
--   • exclusion check: hides quests excluded by a completed/taken sibling quest
--   • hideHighLevelQuests: hides quests whose preq_level > player level; auto-shows on level-up!
--   • Filtered tooltips show ONLY the exact remaining quests with [Daily] / [Group] tags!
--   • Spatial 256px bucket index keeps panning/zooming silky smooth!
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local QC = {}
OM.QuestCatalog = QC

local _qgBuckets = nil
local _qgAll = nil
local _completedIds = nil
local _hiddenIds = nil
local _hiddenCount = 0
local _completedCount = 0
local _scanTs = -999
local _loggedErr = false

QC.lastStats = nil

function QC.Invalidate()
    _scanTs = -999
end

function QC.RecordQuestState(queQuest, eState)
    if not queQuest then return end
    local qid = nil
    pcall(function() if queQuest.GetId then qid = queQuest:GetId() end end)
    local st = eState
    if st == nil then
        pcall(function() if queQuest.GetState then st = queQuest:GetState() end end)
    end
    if qid and qid > 0 and Quest and st == Quest.QuestState_Completed and OM.CharDB then
        OM.CharDB.completedQuests = OM.CharDB.completedQuests or {}
        OM.CharDB.completedQuests[qid] = true
    end
end

local function ScanHiddenQuests(force)
    local now = os.clock() or 0
    local ttl = (_hiddenCount > 0) and 6.0 or 1.0
    if not force and _hiddenIds and (now - _scanTs) < ttl then
        return _hiddenIds, _hiddenCount, _completedIds, _completedCount
    end
    _scanTs = now

    local hidden, completed = {}, {}
    local hCnt, cCnt = 0, 0
    local stats = {
        init = false, cats = 0, eps = 0, trackedEps = 0,
        completed = 0, achieved = 0, accepted = 0, other = 0,
        saved = 0, sampleDone = {}, err = nil,
    }

    local function MarkHidden(qid, bucket)
        if not qid or qid <= 0 then return end
        if not hidden[qid] then
            hidden[qid] = true
            hCnt = hCnt + 1
            if bucket then stats[bucket] = (stats[bucket] or 0) + 1 end
        end
    end

    local function MarkCompleted(qid, bucket)
        if not qid or qid <= 0 then return end
        if not completed[qid] then
            completed[qid] = true
            cCnt = cCnt + 1
        end
        MarkHidden(qid, bucket)
    end

    -- 1. Persisted per-character completed quest IDs (survives server trimming!)
    if OM.CharDB and type(OM.CharDB.completedQuests) == "table" then
        for qid, v in pairs(OM.CharDB.completedQuests) do
            local nid = tonumber(qid)
            if v and nid and nid > 0 then
                MarkCompleted(nid, "saved")
            end
        end
    end

    -- 2. Live WildStar QuestLib scan
    local stDone = Quest and Quest.QuestState_Completed
    local stAch  = Quest and Quest.QuestState_Achieved
    local stAcc  = Quest and Quest.QuestState_Accepted

    local function VisitQuest(q)
        if not q then return end
        local qid, st = nil, nil
        pcall(function() if q.GetId then qid = q:GetId() end end)
        pcall(function() if q.GetState then st = q:GetState() end end)
        if not qid or qid <= 0 then return end
        if stDone and st == stDone then
            MarkCompleted(qid, "completed")
            if OM.CharDB then
                OM.CharDB.completedQuests = OM.CharDB.completedQuests or {}
                OM.CharDB.completedQuests[qid] = true
            end
            if #stats.sampleDone < 6 then stats.sampleDone[#stats.sampleDone + 1] = qid end
        elseif stAch and st == stAch then
            MarkHidden(qid, "achieved")
        elseif stAcc and st == stAcc then
            MarkHidden(qid, "accepted")
        else
            stats.other = stats.other + 1
        end
    end

    local ok, err = pcall(function()
        if not QuestLib then return end
        stats.init = (QuestLib.IsInitialized and (QuestLib.IsInitialized() == true)) or (not QuestLib.IsInitialized)
        local cats = (QuestLib.GetKnownCategories and QuestLib.GetKnownCategories()) or {}
        stats.cats = #cats
        local eps = (QuestLib.GetAllEpisodes and QuestLib.GetAllEpisodes(true, true)) or {}
        for _, ep in pairs(eps) do
            stats.eps = stats.eps + 1
            if ep then
                if ep.GetAllQuests then
                    for _, qc in pairs(cats) do
                        local cid = nil
                        pcall(function() if qc and qc.GetId then cid = qc:GetId() end end)
                        if cid ~= nil then
                            local okQ, qList = pcall(function() return ep:GetAllQuests(cid) end)
                            if okQ and type(qList) == "table" then
                                for _, q in pairs(qList) do VisitQuest(q) end
                            end
                        end
                    end
                    local okAll, qAll = pcall(function() return ep:GetAllQuests() end)
                    if okAll and type(qAll) == "table" then
                        for _, q in pairs(qAll) do VisitQuest(q) end
                    end
                end
                if ep.GetTrackedQuests then
                    local okT, qTr = pcall(function() return ep:GetTrackedQuests() end)
                    if okT and type(qTr) == "table" then
                        for _, q in pairs(qTr) do VisitQuest(q) end
                    end
                end
            end
        end
        if QuestLib.GetTrackedEpisodes then
            local tEps = QuestLib.GetTrackedEpisodes() or {}
            for _, ep in pairs(tEps) do
                stats.trackedEps = stats.trackedEps + 1
                if ep and ep.GetTrackedQuests then
                    local okT, qTr = pcall(function() return ep:GetTrackedQuests() end)
                    if okT and type(qTr) == "table" then
                        for _, q in pairs(qTr) do VisitQuest(q) end
                    end
                end
            end
        end
    end)

    if not ok then
        stats.err = tostring(err)
        if not _loggedErr and OM.Addon and OM.Addon.Print then
            _loggedErr = true
            OM.Addon:Print("QuestCatalog scan error: " .. tostring(err))
        end
    end

    QC.lastStats = stats
    _hiddenIds = hidden
    _hiddenCount = hCnt
    _completedIds = completed
    _completedCount = cCnt
    return hidden, hCnt, completed, cCnt
end

function QC.DumpDebug()
    local hidden, hCnt, completed, cCnt = ScanHiddenQuests(true)
    local s = QC.lastStats or {}
    local plvl = 0
    pcall(function() plvl = GameLib.GetPlayerLevel() or 0 end)
    local db = OM.DB or OM.DefaultSettings
    OM.Addon:Print(string.format(
        "QuestDebug: lvl=%d hideDone=%s hideHigh=%s init=%s cats=%d eps=%d trEps=%d",
        plvl, tostring(db.hideCompletedQuests ~= false), tostring(db.hideHighLevelQuests ~= false),
        tostring(s.init), s.cats or 0, s.eps or 0, s.trackedEps or 0
    ))
    OM.Addon:Print(string.format(
        "  hidden=%d completed_total=%d (liveDone=%d achieved=%d accepted=%d saved=%d other=%d) err=%s",
        hCnt, cCnt, s.completed or 0, s.achieved or 0, s.accepted or 0, s.saved or 0, s.other or 0, tostring(s.err or "none")
    ))
    local check = { 5856, 5858, 6171, 5857, 5867, 5868 }
    local parts = {}
    for _, id in ipairs(check) do
        parts[#parts + 1] = string.format("%d:%s", id, hidden[id] and "HIDE" or "SHOW")
    end
    OM.Addon:Print("  LevianBay check: " .. table.concat(parts, "  "))
end

-- Build 256px spatial bucket index ONCE (silky-smooth zooming & panning!)
local function EnsureBuckets()
    if _qgBuckets then return _qgBuckets end
    local data = OM.Data and OM.Data.QuestGivers
    if not data then return {} end
    local buckets = {}
    local all = {}
    for i = 1, #data do
        local q = data[i]
        local cx, cy = nil, nil
        if OM.Stitch then cx, cy = OM.Stitch.WorldToCanvas(q[1], q[2], q[3]) end
        if cx and cy then
            local entry = { q = q, cx = cx, cy = cy }
            all[#all + 1] = entry
            local bx = math.floor(cx / 256)
            local by = math.floor(cy / 256)
            local bk = bx * 100 + by
            local list = buckets[bk]
            if not list then list = {} buckets[bk] = list end
            list[#list + 1] = entry
        end
    end
    _qgBuckets = buckets
    _qgAll = all
    return buckets
end

local function EvaluateQuestGiver(q, hideDone, hideHigh, playerLvl, hiddenMap, completedMap)
    local qcnt, minL, maxL, qList = q[5] or 1, q[6] or 0, q[7] or 0, q[12]
    if type(qList) ~= "table" or #qList == 0 then
        if hideHigh and playerLvl > 0 and minL > (playerLvl + 3) then
            return 0, 0, 0, ""
        end
        return qcnt, minL, maxL, q[10] or ""
    end

    local availCnt = 0
    local aMinL, aMaxL = 999, 0
    local titles = {}
    local hasDaily = false
    for j = 1, #qList do
        local qi = qList[j]
        local qid, reqL, conL = qi[1], qi[2] or 0, qi[3] or 0
        local qTitle, pq, ex, flags = qi[4], qi[5], qi[6], qi[7] or 0

        local blocked = false
        -- Hide completed / accepted / achieved quests
        if hideDone and hiddenMap and hiddenMap[qid] then
            blocked = true
        end
        -- Hide quests whose level prerequisite isn't met yet (auto-shows on level-up!)
        if not blocked and hideHigh and playerLvl > 0 and reqL > playerLvl then
            blocked = true
        end
        -- Hide follow-up quests whose prerequisite quest(s) aren't completed yet
        if not blocked and hideDone and type(pq) == "table" and completedMap then
            for k = 1, #pq do
                if not completedMap[pq[k]] then
                    blocked = true
                    break
                end
            end
        end
        -- Hide mutually excluded quests once any sibling exclusion quest is completed/accepted
        if not blocked and hideDone and type(ex) == "table" and hiddenMap then
            for k = 1, #ex do
                if hiddenMap[ex[k]] then
                    blocked = true
                    break
                end
            end
        end

        if not blocked then
            availCnt = availCnt + 1
            local dispL = (conL > 0) and conL or reqL
            if dispL > 0 then
                if dispL < aMinL then aMinL = dispL end
                if dispL > aMaxL then aMaxL = dispL end
            end
            local isRep = (flags == 1 or flags == 3)
            local isGrp = (flags == 2 or flags == 3)
            if isRep then hasDaily = true end
            if #titles < 4 and qTitle and qTitle ~= "" then
                local tag = ""
                if isRep then tag = tag .. " [Daily]" end
                if isGrp then tag = tag .. " [Group]" end
                titles[#titles + 1] = qTitle .. tag
            end
        end
    end
    if aMinL == 999 then aMinL = 0 end
    local titleStr = table.concat(titles, "\n")
    if availCnt > 4 then
        titleStr = titleStr .. string.format("\n+%d more...", availCnt - 4)
    end
    return availCnt, aMinL, aMaxL, titleStr, hasDaily
end

local function BuildQuestGiverMarkers(view)
    local db = OM.DB or OM.DefaultSettings
    local hideDone = (db.hideCompletedQuests ~= false)
    local hideHigh = (db.hideHighLevelQuests ~= false)
    local playerLvl = 0
    pcall(function() playerLvl = GameLib.GetPlayerLevel() or 0 end)
    local hiddenMap, hCnt, completedMap, cCnt = nil, 0, nil, 0
    if hideDone then
        hiddenMap, hCnt, completedMap, cCnt = ScanHiddenQuests(false)
    end

    local buckets = EnsureBuckets()
    local minCx, minCy, maxCx, maxCy = -99999, -99999, 99999, 99999
    if view and OM.Stitch then
        minCx, minCy = OM.Stitch.ScreenToCanvas(-30, -30, view)
        maxCx, maxCy = OM.Stitch.ScreenToCanvas(view.vw + 30, view.vh + 30, view)
    end
    local bx0, bx1 = math.floor(minCx / 256), math.floor(maxCx / 256)
    local by0, by1 = math.floor(minCy / 256), math.floor(maxCy / 256)
    local filterSig = string.format("%d|%d|%d|%d|%d", hideDone and 1 or 0, hideHigh and 1 or 0, playerLvl, hCnt, cCnt)

    local out = {}
    for bx = bx0, bx1 do
        for by = by0, by1 do
            local list = buckets[bx * 100 + by]
            if list then
                for i = 1, #list do
                    local entry = list[i]
                    if entry.cx >= minCx and entry.cx <= maxCx and entry.cy >= minCy and entry.cy <= maxCy then
                        if entry._sig ~= filterSig then
                            local q = entry.q
                            local availCnt, aMinL, aMaxL, titleStr, hasDaily = EvaluateQuestGiver(q, hideDone, hideHigh, playerLvl, hiddenMap, completedMap)
                            entry._sig = filterSig
                            if availCnt > 0 then
                                local nm = q[8] or "Quest Giver"
                                local fac = q[4] or ""
                                local lvlTxt = ""
                                if aMinL > 0 then
                                    lvlTxt = (aMinL == aMaxL) and ("Lvl " .. aMinL) or ("Lvl " .. aMinL .. "-" .. aMaxL)
                                end
                                local facTxt = (fac == "E" and "Exile") or (fac == "D" and "Dominion") or ""
                                local headerSub = string.format("%d %s%s%s",
                                    availCnt,
                                    (availCnt == 1) and "Quest" or "Quests",
                                    (lvlTxt ~= "" and ("  •  " .. lvlTxt) or ""),
                                    (facTxt ~= "" and ("  •  " .. facTxt) or "")
                                )
                                local col = hasDaily and "ff6fe3ff" or "ffffe28a"
                                local tip = string.format(
                                    "<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ffeaf6ff\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff9ee4ff\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Click to set waypoint</P>",
                                    col, nm, headerSub, titleStr
                                )
                                entry._marker = {
                                    cont = q[1], x = q[2], y = q[3], cx = entry.cx, cy = entry.cy, fac = fac,
                                    title = nm, size = 20, sprite = "IconSprites:Icon_MapNode_Map_Quest",
                                    color = col, tooltip = tip,
                                }
                            else
                                entry._marker = nil
                            end
                        end
                        if entry._marker then
                            out[#out + 1] = entry._marker
                        end
                    end
                end
            end
        end
    end
    return out
end

if OM.Modules then
    OM.Modules.Register({
        id = "questgivers",
        nameDe = "Quest Givers (Catalog)",
        nameEn = "Quest Givers (Catalog)",
        descDe = "1,064 Quest Givers with chains, levels & titles",
        descEn = "1,064 Quest Givers with chains, levels & titles",
        icon = "IconSprites:Icon_MapNode_Map_Quest",
        minZoom = 0.72,
        maxDraw = 180,
        defaultOn = false,
        getMarkers = BuildQuestGiverMarkers,
    })
end
