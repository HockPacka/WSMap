-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Modules/QuestCatalog.lua (Submodule: "questgivers")
-- Shows all 1,069 Quest Givers (incl. standalone Comms calls) with live filtering:
--   • hideCompletedQuests: hides Completed, Accepted & Achieved quests (QuestLib + CharDB!)
--   • Comms quests (CommunicatorMessages / flags 0x08): distinct cyan comm icon & tooltip tag
--   • Locked quests (preq_quest / level): distinct lock icon + exact prerequisite quest title(s)
--   • Supports ANY-prerequisite flag (preq_flags & 1) and sibling exclusion checks
--   • hideHighLevelQuests: hides level-locked quests until player level meets reqL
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

function QC.GetPlayerFilters()
    local lvl, cls, race, path = 0, nil, nil, nil
    pcall(function() lvl = GameLib.GetPlayerLevel() or 0 end)
    pcall(function()
        local pu = GameLib.GetPlayerUnit and GameLib.GetPlayerUnit()
        if pu then
            if pu.GetClassId then cls = pu:GetClassId() end
            if pu.GetRaceId then race = pu:GetRaceId() end
        end
    end)
    pcall(function()
        if PlayerPathLib and PlayerPathLib.GetPlayerPathType then
            path = PlayerPathLib.GetPlayerPathType()
        end
    end)
    return lvl, cls, race, path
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

function QC.GetCompletedSet()
    local hidden, _, completed = ScanHiddenQuests(false)
    return completed or {}, hidden or {}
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

local function EscXml(s)
    if not s or s == "" then return "" end
    return (string.gsub(string.gsub(string.gsub(tostring(s), "&", "&amp;"), "<", "&lt;"), ">", "&gt;"))
end

local function FormatQuestTitle(title, isRep, isGrp, isCommStart, isCommTurn)
    local tag = ""
    if isRep then tag = tag .. " [Daily]" end
    if isGrp then tag = tag .. " [Group]" end
    if isCommStart then
        tag = tag .. " [Via Comms]"
    elseif isCommTurn then
        tag = tag .. " [Comms Turn-In]"
    end
    return EscXml(title or "Quest") .. tag
end

local function FormatMissingPreqs(missingPq, anyPreq)
    local qt = (OM.Data and OM.Data.QuestTitles) or {}
    local names = {}
    for i = 1, #missingPq do
        local pid = missingPq[i]
        names[#names + 1] = EscXml(qt[pid] or ("Quest #" .. tostring(pid)))
    end
    if #names == 0 then return "" end
    if anyPreq and #names > 1 then
        return "Requires any: " .. table.concat(names, " / ")
    end
    return "Requires: " .. table.concat(names, ", ")
end

local function HasBit(mask, bitIdx)
    if not mask or mask <= 0 or not bitIdx or bitIdx < 0 then return true end
    return (math.floor(mask / (2 ^ bitIdx)) % 2) == 1
end

local function GetPlayerFilters()
    local lvl, cls, race, path = 0, nil, nil, nil
    pcall(function() lvl = GameLib.GetPlayerLevel() or 0 end)
    pcall(function()
        local pu = GameLib.GetPlayerUnit and GameLib.GetPlayerUnit()
        if pu then
            if pu.GetClassId then cls = pu:GetClassId() end
            if pu.GetRaceId then race = pu:GetRaceId() end
        end
    end)
    pcall(function()
        if PlayerPathLib and PlayerPathLib.GetPlayerPathType then
            path = PlayerPathLib.GetPlayerPathType()
        end
    end)
    return lvl, cls, race, path
end

local function EvaluateQuestGiver(q, hideDone, hideHigh, showLocked, showComms, playerLvl, playerCls, playerRace, playerPath, hiddenMap, completedMap)
    local qcnt, minL, maxL, qList = q[5] or 1, q[6] or 0, q[7] or 0, q[12]
    if type(qList) ~= "table" or #qList == 0 then
        if hideHigh and playerLvl > 0 and minL > (playerLvl + 3) then
            return nil
        end
        return {
            mode = "normal", count = qcnt, minL = minL, maxL = maxL,
            hasDaily = false, hasComm = false,
            openLines = { q[10] or "" }, commLines = {}, lockedLines = {},
            openCnt = qcnt, commCnt = 0, lockedCnt = 0,
        }
    end

    local openCnt, commCnt, lockedCnt = 0, 0, 0
    local preqLockedCnt = 0
    local aMinL, aMaxL = 999, 0
    local lMinL, lMaxL = 999, 0
    local hasDaily = false
    local openLines, commLines, lockedLines = {}, {}, {}

    for j = 1, #qList do
        local qi = qList[j]
        local qid, reqL, conL = qi[1], qi[2] or 0, qi[3] or 0
        local qTitle, pq, ex, flags, pqStarted, reqTbl = qi[4], qi[5], qi[6], qi[7] or 0, qi[8], qi[9]

        -- Lua 5.1 bitwise flag decoding (no bit32!)
        local isRep        = (flags % 2) == 1
        local isGrp        = (math.floor(flags / 2) % 2) == 1
        local isCommStart  = (math.floor(flags / 4) % 2) == 1
        local isCommTurn   = (math.floor(flags / 8) % 2) == 1
        local anyPreq      = (math.floor(flags / 16) % 2) == 1
        local anyPreqStart = (math.floor(flags / 32) % 2) == 1

        local hidden = false
        -- Hide quests unavailable for our Class, Race, or Player Path
        if type(reqTbl) == "table" then
            if reqTbl.c and playerCls and not HasBit(reqTbl.c, playerCls) then
                hidden = true
            elseif reqTbl.r and playerRace and not HasBit(reqTbl.r, playerRace) then
                hidden = true
            elseif reqTbl.p ~= nil and playerPath ~= nil and reqTbl.p ~= playerPath then
                hidden = true
            end
        end
        -- Hide completed / accepted / achieved quests
        if not hidden and hideDone and hiddenMap and hiddenMap[qid] then
            hidden = true
        end
        -- Hide mutually excluded quests once any sibling exclusion quest is completed/accepted
        if not hidden and hideDone and type(ex) == "table" and hiddenMap then
            for k = 1, #ex do
                if hiddenMap[ex[k]] then
                    hidden = true
                    break
                end
            end
        end

        if not hidden then
            -- Check level prerequisite & quest chain prerequisites (both completed & started-state)
            local lvlLocked = (playerLvl > 0 and reqL > playerLvl)
            local missingPq = nil
            local missingStartPq = nil
            local pqLocked = false
            if type(pq) == "table" and #pq > 0 and completedMap then
                local hasDonePq = false
                local miss = {}
                for k = 1, #pq do
                    if completedMap[pq[k]] then
                        hasDonePq = true
                    else
                        miss[#miss + 1] = pq[k]
                    end
                end
                if anyPreq then
                    if not hasDonePq then
                        pqLocked = true
                        missingPq = miss
                    end
                elseif #miss > 0 then
                    pqLocked = true
                    missingPq = miss
                end
            end
            if type(pqStarted) == "table" and #pqStarted > 0 and hiddenMap then
                local hasStartedPq = false
                local missS = {}
                for k = 1, #pqStarted do
                    if hiddenMap[pqStarted[k]] then
                        hasStartedPq = true
                    else
                        missS[#missS + 1] = pqStarted[k]
                    end
                end
                if anyPreqStart then
                    if not hasStartedPq then
                        pqLocked = true
                        missingStartPq = missS
                    end
                elseif #missS > 0 then
                    pqLocked = true
                    missingStartPq = missS
                end
            end

            local dispL = (conL > 0) and conL or reqL
            local tFormatted = FormatQuestTitle(qTitle, isRep, isGrp, isCommStart, isCommTurn)

            if pqLocked or lvlLocked then
                -- Show prequest-locked quests when showLocked is ON;
                -- level-locked quests respect hideHighLevelQuests (auto-show when eligible!).
                local allowLocked = (pqLocked and showLocked) or (lvlLocked and not hideHigh)
                if allowLocked then
                    if isCommStart and not showComms then
                        -- User explicitly hid Comms quests
                    else
                        lockedCnt = lockedCnt + 1
                        if pqLocked then preqLockedCnt = preqLockedCnt + 1 end
                        if dispL > 0 then
                            if dispL < lMinL then lMinL = dispL end
                            if dispL > lMaxL then lMaxL = dispL end
                        end
                        if #lockedLines < 4 then
                            local reasons = {}
                            if pqLocked and missingPq then
                                reasons[#reasons + 1] = FormatMissingPreqs(missingPq, anyPreq)
                            end
                            if pqLocked and missingStartPq then
                                reasons[#reasons + 1] = FormatMissingPreqs(missingStartPq, anyPreqStart)
                            end
                            if lvlLocked then
                                reasons[#reasons + 1] = "Requires Level " .. tostring(reqL)
                            end
                            lockedLines[#lockedLines + 1] = tFormatted .. "\n  (" .. table.concat(reasons, " • ") .. ")"
                        end
                    end
                end
            elseif isCommStart then
                if showComms then
                    commCnt = commCnt + 1
                    if isRep then hasDaily = true end
                    if dispL > 0 then
                        if dispL < aMinL then aMinL = dispL end
                        if dispL > aMaxL then aMaxL = dispL end
                    end
                    if #commLines < 4 then
                        commLines[#commLines + 1] = tFormatted
                    end
                end
            else
                openCnt = openCnt + 1
                if isRep then hasDaily = true end
                if dispL > 0 then
                    if dispL < aMinL then aMinL = dispL end
                    if dispL > aMaxL then aMaxL = dispL end
                end
                if #openLines < 4 then
                    openLines[#openLines + 1] = tFormatted
                end
            end
        end
    end

    local totalCnt = openCnt + commCnt + lockedCnt
    if totalCnt == 0 then return nil end

    local mode
    local minOut, maxOut
    if openCnt > 0 then
        mode = "normal"
        minOut = (aMinL == 999) and 0 or aMinL
        maxOut = aMaxL
    elseif commCnt > 0 then
        mode = "comms"
        minOut = (aMinL == 999) and 0 or aMinL
        maxOut = aMaxL
    else
        mode = (preqLockedCnt > 0) and "locked_preq" or "locked_lvl"
        minOut = (lMinL == 999) and 0 or lMinL
        maxOut = lMaxL
    end

    return {
        mode = mode,
        count = totalCnt,
        minL = minOut,
        maxL = maxOut,
        hasDaily = hasDaily,
        openCnt = openCnt,
        commCnt = commCnt,
        lockedCnt = lockedCnt,
        openLines = openLines,
        commLines = commLines,
        lockedLines = lockedLines,
    }
end

local function BuildQuestGiverMarkers(view)
    local db = OM.DB or OM.DefaultSettings
    local hideDone = (db.hideCompletedQuests ~= false)
    local hideHigh = (db.hideHighLevelQuests ~= false)
    local showLocked = (db.showLockedQuests ~= false)
    local showComms = (db.showCommsQuests ~= false)
    local playerLvl, playerCls, playerRace, playerPath = GetPlayerFilters()
    local hiddenMap, hCnt, completedMap, cCnt = nil, 0, nil, 0
    if hideDone or showLocked then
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
    local filterSig = string.format(
        "%d|%d|%d|%d|%d|%s|%s|%s|%d|%d",
        hideDone and 1 or 0, hideHigh and 1 or 0,
        showLocked and 1 or 0, showComms and 1 or 0,
        playerLvl, tostring(playerCls or ""), tostring(playerRace or ""), tostring(playerPath or ""),
        hCnt, cCnt
    )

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
                            local res = EvaluateQuestGiver(q, hideDone, hideHigh, showLocked, showComms, playerLvl, playerCls, playerRace, playerPath, hiddenMap, completedMap)
                            entry._sig = filterSig
                            if res then
                                local nm = q[8] or "Quest Giver"
                                local fac = q[4] or ""
                                local lvlTxt = ""
                                if res.minL > 0 then
                                    lvlTxt = (res.minL == res.maxL) and ("Lvl " .. res.minL) or ("Lvl " .. res.minL .. "-" .. res.maxL)
                                end
                                local facTxt = (fac == "E" and "Exile") or (fac == "D" and "Dominion") or ""

                                local sprite, col, size, stateTag
                                if res.mode == "comms" then
                                    sprite = "IconSprites:Icon_MapNode_Map_Quest"
                                    col = "ff38b6ff"
                                    size = 20
                                    stateTag = "Via Comms"
                                elseif res.mode == "locked_preq" then
                                    sprite = "IconSprites:Icon_MapNode_Map_Quest"
                                    col = "9999a3ad"
                                    size = 18
                                    stateTag = "Locked (Prequest)"
                                elseif res.mode == "locked_lvl" then
                                    sprite = "IconSprites:Icon_MapNode_Map_Quest"
                                    col = "7777808a"
                                    size = 18
                                    stateTag = "Locked (Level)"
                                else
                                    sprite = "IconSprites:Icon_MapNode_Map_Quest"
                                    col = res.hasDaily and "ff5ef2b8" or "ffffe28a"
                                    size = 20
                                    stateTag = ""
                                end

                                local headerParts = {}
                                if stateTag ~= "" then headerParts[#headerParts + 1] = stateTag end
                                local subCount = {}
                                if res.openCnt > 0 then subCount[#subCount + 1] = string.format("%d Open", res.openCnt) end
                                if res.commCnt > 0 then subCount[#subCount + 1] = string.format("%d Comms", res.commCnt) end
                                if res.lockedCnt > 0 then subCount[#subCount + 1] = string.format("%d Locked", res.lockedCnt) end
                                if #subCount > 0 then
                                    headerParts[#headerParts + 1] = table.concat(subCount, ", ")
                                end
                                if lvlTxt ~= "" then headerParts[#headerParts + 1] = lvlTxt end
                                if facTxt ~= "" then headerParts[#headerParts + 1] = facTxt end
                                local headerSub = table.concat(headerParts, "  •  ")

                                local tipParts = {
                                    string.format("<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P>", (res.mode == "locked_preq" or res.mode == "locked_lvl") and "ffb0b8c2" or col, EscXml(nm)),
                                    string.format("<P Font=\"CRB_InterfaceSmall\" TextColor=\"ffeaf6ff\">%s</P>", EscXml(headerSub)),
                                }
                                if res.openCnt > 0 and #res.openLines > 0 then
                                    local txt = table.concat(res.openLines, "\n")
                                    if res.openCnt > #res.openLines then
                                        txt = txt .. string.format("\n+%d more...", res.openCnt - #res.openLines)
                                    end
                                    tipParts[#tipParts + 1] = string.format("<P Font=\"CRB_InterfaceSmall\" TextColor=\"ffffe9a6\">%s</P>", txt)
                                end
                                if res.commCnt > 0 and #res.commLines > 0 then
                                    local txt = table.concat(res.commLines, "\n")
                                    if res.commCnt > #res.commLines then
                                        txt = txt .. string.format("\n+%d more...", res.commCnt - #res.commLines)
                                    end
                                    tipParts[#tipParts + 1] = string.format("<P Font=\"CRB_InterfaceSmall\" TextColor=\"ff7ee7ff\">%s</P>", txt)
                                    if res.mode == "comms" then
                                        tipParts[#tipParts + 1] = "<P Font=\"CRB_InterfaceSmall\" TextColor=\"ff5ce1ff\">Delivered via Communicator call</P>"
                                    end
                                end
                                if res.lockedCnt > 0 and #res.lockedLines > 0 then
                                    local txt = table.concat(res.lockedLines, "\n")
                                    if res.lockedCnt > #res.lockedLines then
                                        txt = txt .. string.format("\n+%d more...", res.lockedCnt - #res.lockedLines)
                                    end
                                    tipParts[#tipParts + 1] = string.format("<P Font=\"CRB_InterfaceSmall\" TextColor=\"ff9aa4ae\">%s</P>", txt)
                                end
                                tipParts[#tipParts + 1] = "<P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Click to set waypoint</P>"

                                entry._marker = {
                                    cont = q[1], x = q[2], y = q[3], cx = entry.cx, cy = entry.cy, fac = fac,
                                    title = nm, size = size, sprite = sprite,
                                    color = col, tooltip = table.concat(tipParts, ""),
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
        descDe = "1,069 Quest Givers (Open, Comms & Locked)",
        descEn = "1,069 Quest Givers (Open, Comms & Locked)",
        icon = "IconSprites:Icon_MapNode_Map_Quest",
        minZoom = 0.72,
        maxDraw = 180,
        defaultOn = false,
        getMarkers = BuildQuestGiverMarkers,
    })
end
