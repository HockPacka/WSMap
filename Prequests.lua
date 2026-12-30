-----------------------------------------------------------------------------------------------
-- WSMap — Prequests.lua
-- Raid Attunements, Dungeon Intros & Endgame Zone Unlock Prequests drawer (above Progress!).
-- Live per-character tracking via QuestLib, OM.CharDB.completedQuests & AchievementsLib.
-- Click any quest or instance to glide directly to its Quest Giver NPC or portal on Planet Nexus!
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local PQ = {}
OM.Prequests = PQ

PQ.isOpen = false
PQ.activeTab = "all"     -- "all" | "raids" | "dung" | "prime" | "zones"
PQ.hideDone = false
PQ.nodeActions = {}

local kTabs = { "all", "raids", "dung", "prime", "zones" }

local function TabMatchesCat(tab, catId)
    if tab == "all" then return true end
    if tab == "raids" then return (catId == "ga" or catId == "ds") end
    return (tab == catId)
end

-- Map Instances.lua keys (like ProtoAcadExile/Dom) to BossLoot.lua keys
local function ToBossLootKey(instKey)
    if not instKey then return nil end
    if instKey == "ProtoAcadExile" or instKey == "ProtoAcadDom" then return "ProtoAcad" end
    return instKey
end

local kCategories = {
    {
        id = "ga",
        label = "Raid: Genetic Archives (Genesis Key)",
        icon = "IconSprites:Icon_MapNode_Map_Portal",
        col = "ffff9f43",
        achIds = { 5328, 5421, 5422, 6769, 6770 },
        items = {
            { e = 10491, d = 10492, title = "1. Just the Beginning",     lvl = 50, note = "Genesis Key chain start" },
            { e = 10493, d = 10494, title = "2. Experience Expeditions", lvl = 50, pqE = 10491, pqD = 10492, note = "Complete Expeditions" },
            { e = 10495, d = 10497, title = "3. A Thirst for Adventure", lvl = 50, pqE = 10493, pqD = 10494, note = "Complete Adventures" },
            { e = 10498, d = 10499, title = "4. The Genesis Key",        lvl = 50, pqE = 10495, pqD = 10497, note = "Obtain the Genesis Key" },
            { e = 10500, d = 10501, title = "5. Attuning the Key",       lvl = 50, pqE = 10498, pqD = 10499, inst = "GeneticArchives", note = "Complete GA Attunement" },
            { inst = "GeneticArchives", title = "-> Genetic Archives Entrance", lvl = 50, note = "Raid Portal (Olyssia/Isigrol)" },
        },
    },
    {
        id = "ds",
        label = "Raid: Datascape / Y-83 / Redmoon",
        icon = "IconSprites:Icon_MapNode_Map_Portal",
        col = "ffff6b81",
        achIds = { 2640, 5283, 5389, 7043 },
        items = {
            { e = 9489, d = 9559, title = "Ohmna-Potent",              lvl = 50, inst = "GeneticArchives", note = "Defeat Dreadphage Ohmna (GA)" },
            { both = 9491,        title = "The Datascape Opens",       lvl = 50, inst = "Datascape", note = "Datascape Raid Entry" },
            { both = 9075,        title = "Elemental Attunement",      lvl = 50, inst = "Datascape", note = "Elemental Pairs" },
            { inst = "Datascape",       title = "-> Datascape Entrance",     lvl = 50, note = "Raid Portal" },
            { inst = "AugmentorsRaid",  title = "-> Augmentors (Y-83)",      lvl = 50, achIds = { 6059 }, note = "Single-boss Raid" },
            { inst = "RedmoonTerror",   title = "-> Redmoon Terror (RMT)",   lvl = 50, note = "Endgame Raid" },
        },
    },
    {
        id = "dung",
        label = "Dungeons (Story & Intros)",
        icon = "IconSprites:Icon_MapNode_Map_Portal",
        col = "ff4fe3a5",
        items = {
            { e = 9763, d = 9764, title = "Protogames Preparations",   lvl = 10, instE = "ProtoAcadExile", instD = "ProtoAcadDom", note = "Protogames Academy" },
            { both = 9798,        title = "Academic Excellence",       lvl = 10, pqE = 9763, pqD = 9764, instE = "ProtoAcadExile", instD = "ProtoAcadDom", note = "Protogames Academy" },
            { e = 9733, d = 9734, title = "Stop the Ritual",           lvl = 20, inst = "Stormtalon", note = "Stormtalon's Lair" },
            { e = 9735, d = 9736, title = "Fall of the Forgemaster",   lvl = 25, inst = "KelVoreth", note = "Ruins of Kel Voreth" },
            { e = 9738, d = 9740, title = "Remove the Redmoon",        lvl = 35, inst = "Skullcano", note = "Skullcano" },
            { e = 9742, d = 9743, title = "Scour the Sanctuary",       lvl = 40, inst = "SwordMaiden", note = "Sanctuary of the Swordmaiden" },
            { both = 9767,        title = "Starting a Dynasty",        lvl = 50, inst = "Protogames", note = "Ultimate Protogames" },
            { both = 9813,        title = "Ultimate Protogames",       lvl = 50, pqBoth = 9767, inst = "Protogames", note = "Ultimate Protogames" },
        },
    },
    {
        id = "prime",
        label = "Prime Dungeons (Lvl 50)",
        icon = "CRB_MinimapSprites:sprMM_TargetObjective",
        col = "ff74b9ff",
        items = {
            { e = 9843,  d = 9844,  title = "Prime Stormtalon's Lair",          lvl = 50, inst = "Stormtalon" },
            { e = 9845,  d = 9846,  title = "Prime Ruins of Kel Voreth",        lvl = 50, inst = "KelVoreth" },
            { e = 9847,  d = 9848,  title = "Prime Skullcano",                  lvl = 50, inst = "Skullcano" },
            { e = 9849,  d = 9850,  title = "Prime Sanctuary of the Swordmaiden", lvl = 50, inst = "SwordMaiden" },
            { e = 9927,  d = 9928,  title = "Prime Ultimate Protogames",        lvl = 50, inst = "Protogames" },
            { e = 10094, d = 10095, title = "Prime Protogames Academy",         lvl = 50, instE = "ProtoAcadExile", instD = "ProtoAcadDom" },
        },
    },
    {
        id = "zones",
        label = "Endgame Zones & Unlocks",
        icon = "CRB_MinimapSprites:sprMM_QuestHub",
        col = "ffffd166",
        items = {
            { e = 9205,  d = 9208,  title = "Northern Wastes Intro",    lvl = 50, note = "Daily Zone" },
            { e = 9595,  d = 9594,  title = "Star-Comm Basin Intro",    lvl = 50, note = "Daily Zone" },
            { e = 9684,  d = 9683,  title = "Into the Defile",          lvl = 50, note = "Endgame Zone" },
            { e = 10024, d = 10419, title = "An Invitation to Arcterra", lvl = 50, note = "Arcterra Unlock" },
            { e = 10025, d = 10420, title = "Venture into Arcterra!",   lvl = 50, note = "Arcterra Unlock" },
            { both = 10507,         title = "The Key to Nexus",         lvl = 50, note = "World Story" },
        },
    },
}

local function GetPlayerFactionKey()
    local fac = nil
    pcall(function()
        local pu = GameLib.GetPlayerUnit and GameLib.GetPlayerUnit()
        if pu and pu.GetFaction then fac = pu:GetFaction() end
    end)
    if fac == 166 then return "d" end -- Dominion
    return "e"                         -- Exile default
end

local function ScanLiveQuestStates()
    local done, active = {}, {}
    if OM.CharDB and type(OM.CharDB.completedQuests) == "table" then
        for qid, v in pairs(OM.CharDB.completedQuests) do
            local nid = tonumber(qid)
            if v and nid and nid > 0 then done[nid] = true end
        end
    end
    local stDone = Quest and Quest.QuestState_Completed
    local stAcc  = Quest and Quest.QuestState_Accepted
    local stAch  = Quest and Quest.QuestState_Achieved
    pcall(function()
        if not QuestLib or not QuestLib.GetAllEpisodes then return end
        local cats = (QuestLib.GetKnownCategories and QuestLib.GetKnownCategories()) or {}
        for _, ep in pairs(QuestLib.GetAllEpisodes(true, true) or {}) do
            if ep and ep.GetAllQuests then
                for _, qc in pairs(cats) do
                    local cid = nil
                    pcall(function() if qc and qc.GetId then cid = qc:GetId() end end)
                    if cid ~= nil then
                        local okQ, qList = pcall(function() return ep:GetAllQuests(cid) end)
                        if okQ and type(qList) == "table" then
                            for _, q in pairs(qList) do
                                local qid, st = nil, nil
                                pcall(function() if q.GetId then qid = q:GetId() end end)
                                pcall(function() if q.GetState then st = q:GetState() end end)
                                if qid and qid > 0 then
                                    if stDone and st == stDone then
                                        done[qid] = true
                                    elseif (stAcc and st == stAcc) or (stAch and st == stAch) then
                                        active[qid] = true
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end)
    return done, active
end

local function CheckAnyAchievementDone(achIds)
    if type(achIds) ~= "table" or not AchievementsLib or not AchievementsLib.GetAchievementInfo then
        return false
    end
    for i = 1, #achIds do
        local ok, info = pcall(function() return AchievementsLib.GetAchievementInfo(achIds[i]) end)
        if ok and info and info.bComplete then
            return true
        end
    end
    return false
end

local function FindQuestCoords(qid, instKey)
    -- 1. Quest Giver NPC spawn in QuestGivers.lua
    if qid and qid > 0 and OM.Data and OM.Data.QuestGivers then
        for i = 1, #OM.Data.QuestGivers do
            local qg = OM.Data.QuestGivers[i]
            local ql = qg[12]
            if type(ql) == "table" then
                for j = 1, #ql do
                    if ql[j][1] == qid then
                        return qg[1], qg[2], qg[3], qg[8] or "Quest Giver"
                    end
                end
            end
        end
    end
    -- 2. Quest Objectives / Receiver in QuestObjectives.lua
    if qid and qid > 0 and OM.Data and OM.Data.QuestObjectives and OM.Data.QuestObjectives[qid] then
        local qo = OM.Data.QuestObjectives[qid]
        if qo.r then
            return qo.r[1], qo.r[2], qo.r[3], "Turn-In / Receiver"
        end
        if qo.o then
            for _, pts in pairs(qo.o) do
                if type(pts) == "table" and pts[1] then
                    return pts[1][1], pts[1][2], pts[1][3], "Objective"
                end
            end
        end
    end
    -- 3. Dungeon / Raid Portal in Instances.lua
    if instKey and OM.Data and OM.Data.Instances then
        for _, inst in ipairs(OM.Data.Instances) do
            if inst.key == instKey then
                return inst.cont, inst.x, inst.y, inst.en or instKey
            end
        end
    end
    return nil, nil, nil, nil
end

local function GlideAndWaypoint(contId, wx, wz, label)
    if not contId or not wx or not wz or not OM.Stitch then return end
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    local cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz)
    if cx and cy then
        if OM.Nav and OM.Nav.SetWaypoint then
            OM.Nav.SetWaypoint(cx, cy, contId, wx, wz, label)
        end
        if OM.WorldMap and OM.WorldMap.GlideTo then
            OM.WorldMap.GlideTo(cx, cy, 1.35)
        elseif OM.WorldMap and OM.WorldMap.SetView then
            OM.WorldMap.SetView(cx, cy, 1.35)
        end
    end
end

function PQ.Toggle()
    local wnd = OM.Addon and OM.Addon.wndPrequests
    if not wnd then return end
    if OM.Progress and OM.Progress.isOpen then
        OM.Progress.Close()
    end
    if OM.BossLoot and OM.BossLoot.isOpen then
        OM.BossLoot.Close()
    end
    PQ.isOpen = not wnd:IsShown()
    wnd:Show(PQ.isOpen)
    if PQ.isOpen then
        wnd:ToFront()
        PQ.Refresh()
    end
end

function PQ.Close()
    local wnd = OM.Addon and OM.Addon.wndPrequests
    if wnd then wnd:Show(false) end
    PQ.isOpen = false
end

function PQ.SetTab(tab)
    PQ.activeTab = tab or "all"
    PQ.Refresh()
end

function PQ.ToggleHideDone()
    PQ.hideDone = not PQ.hideDone
    PQ.Refresh()
end

function PQ.OpenInBossJournal(instKey)
    local bkey = ToBossLootKey(instKey)
    if not bkey or not OM.BossLoot then return end
    PQ.Close()
    if OM.BossLoot.OpenBoss then
        OM.BossLoot.OpenBoss(bkey, nil)
    elseif OM.BossLoot.SelectInstance then
        OM.BossLoot.Toggle()
        OM.BossLoot.SelectInstance(bkey)
    end
end

function PQ.ToggleCategory(catId)
    PQ.SetTab((catId == "ga" or catId == "ds") and "raids" or catId)
end

function PQ.OnNodeClick(idx)
    local fn = PQ.nodeActions[tonumber(idx)]
    if fn then fn() end
end

function PQ.Refresh()
    local wnd = OM.Addon and OM.Addon.wndPrequests
    if not wnd or not wnd:IsShown() then return end

    for _, tk in ipairs(kTabs) do
        local ln = wnd:FindChild("PQTabLine_" .. tk)
        if ln then ln:Show(PQ.activeTab == tk) end
        local bt = wnd:FindChild("PQTab_" .. tk)
        if bt then bt:SetNormalTextColor(OM.ColorFromHex(PQ.activeTab == tk and "ffffe066" or "ff7ee7ff")) end
    end
    local hideBtn = wnd:FindChild("PrequestsHideDoneBtn")
    if hideBtn then
        hideBtn:SetText(PQ.hideDone and "Open Only" or "Show All")
        hideBtn:SetNormalTextColor(OM.ColorFromHex(PQ.hideDone and "ff52ff9b" or "ff9ee4ff"))
    end

    local body = wnd:FindChild("PrequestsBody")
    if not body then return end
    body:DestroyChildren()
    PQ.nodeActions = {}

    local fk = GetPlayerFactionKey()
    local qDone, qActive = ScanLiveQuestStates()

    local overallDone, overallTotal = 0, 0
    for _, cat in ipairs(kCategories) do
        local catAchDone = CheckAnyAchievementDone(cat.achIds)
        for _, it in ipairs(cat.items) do
            local qid = it.both or (fk == "d" and it.d or it.e)
            if qid and qid > 0 then
                overallTotal = overallTotal + 1
                if qDone[qid] or catAchDone then overallDone = overallDone + 1 end
            end
        end
    end
    local sumWnd = wnd:FindChild("PrequestsSummary")
    if sumWnd then
        sumWnd:SetText(string.format("%s  •  %d/%d Completed", (fk == "d" and "Dominion" or "Exile"), overallDone, overallTotal))
    end

    local hasBossLootKey = {}
    if OM.Data and OM.Data.BossLoot then
        for _, bl in ipairs(OM.Data.BossLoot) do
            hasBossLootKey[bl.key] = true
        end
    end

    for _, cat in ipairs(kCategories) do
        if TabMatchesCat(PQ.activeTab, cat.id) then
            local catAchDone = CheckAnyAchievementDone(cat.achIds)
            local cDone, cTotal = 0, 0
            for _, it in ipairs(cat.items) do
                local qid = it.both or (fk == "d" and it.d or it.e)
                if qid and qid > 0 then
                    cTotal = cTotal + 1
                    if qDone[qid] or catAchDone then cDone = cDone + 1 end
                end
            end

            -- Section Header Row
            local sec = Apollo.LoadForm(OM.Addon.xmlDoc, "PrequestSectionRow", body, OM.Addon)
            if sec then
                local sic = sec:FindChild("SecIcon")
                if sic then sic:SetSprite(cat.icon) end
                local stt = sec:FindChild("SecTitle")
                if stt then
                    stt:SetText(cat.label)
                    stt:SetTextColor(OM.ColorFromHex(cat.col or "ffffe066"))
                end
                local pct = (cTotal > 0) and OM.Clamp(cDone / cTotal, 0, 1) or (catAchDone and 1 or 0)
                local sbf = sec:FindChild("SecBarFill")
                if sbf then
                    sbf:SetBGColor(OM.ColorFromHex((pct >= 1.0 or catAchDone) and "ff52ff9b" or cat.col))
                    sbf:SetAnchorPoints(0, 0, pct, 1)
                end
                local scn = sec:FindChild("SecCount")
                if scn then
                    scn:SetText(cTotal > 0 and string.format("%d/%d", cDone, cTotal) or (catAchDone and "✓ Done" or "—"))
                    scn:SetTextColor(OM.ColorFromHex((pct >= 1.0 or catAchDone) and "ff52ff9b" or "ffeaf6ff"))
                end
            end

            for _, it in ipairs(cat.items) do
                local qid = it.both or (fk == "d" and it.d or it.e)
                local pqId = it.pqBoth or (fk == "d" and it.pqD or it.pqE)
                local instKey = it.inst or (fk == "d" and it.instD or it.instE)
                local blKey = ToBossLootKey(instKey)
                local itemAchDone = CheckAnyAchievementDone(it.achIds) or catAchDone
                local isDone = (qid and qid > 0 and (qDone[qid] or itemAchDone)) or (not qid and itemAchDone)

                if not (PQ.hideDone and isDone) then
                    local sym, col, statusTxt = "○", "ffffd166", "Open"
                    if qid and qid > 0 then
                        if isDone then
                            sym, col, statusTxt = "✓", "ff52ff9b", "Completed"
                        elseif qActive[qid] then
                            sym, col, statusTxt = "●", "ff5ce1ff", "In Quest Log"
                        elseif pqId and pqId > 0 and not qDone[pqId] then
                            sym, col, statusTxt = "■", "ff9aa4ae", "Locked"
                        end
                    else
                        sym, col, statusTxt = (itemAchDone and "✓" or "▸"), (itemAchDone and "ff52ff9b" or "ff7ee7ff"), (itemAchDone and "Unlocked" or "Portal")
                    end

                    local cId, wxX, wzZ, locHint = FindQuestCoords(qid, instKey)
                    local row = Apollo.LoadForm(OM.Addon.xmlDoc, "PrequestRow", body, OM.Addon)
                    if row then
                        local str = row:FindChild("PQStripe")
                        if str then str:SetBGColor(OM.ColorFromHex(col)) end
                        local chk = row:FindChild("PQCheck")
                        if chk then chk:SetText(sym) chk:SetTextColor(OM.ColorFromHex(col)) end
                        local ttt = row:FindChild("PQTitle")
                        if ttt then ttt:SetText(it.title) ttt:SetTextColor(OM.ColorFromHex(isDone and "8852ff9b" or "ffeaf6ff")) end
                        local ntt = row:FindChild("PQNote")
                        if ntt then
                            local note = it.note or ""
                            if locHint and note ~= "" then note = note .. "  •  " .. locHint
                            elseif locHint then note = locHint end
                            ntt:SetText(note)
                        end
                        local lvv = row:FindChild("PQLvl")
                        if lvv then lvv:SetText(it.lvl and ("Lvl " .. tostring(it.lvl)) or "") end
                        local stw = row:FindChild("PQStatus")
                        if stw then stw:SetText(statusTxt) stw:SetTextColor(OM.ColorFromHex(col)) end

                        local bJrn = row:FindChild("PQBtnJournal")
                        if bJrn then
                            if blKey and hasBossLootKey[blKey] then
                                bJrn:Show(true)
                                bJrn:SetData(blKey)
                            else
                                bJrn:Show(false)
                            end
                        end

                        local idx = #PQ.nodeActions + 1
                        PQ.nodeActions[idx] = function()
                            local rc, rx, rz, rh = FindQuestCoords(qid, instKey)
                            if rc and rx and rz then
                                PQ.Close()
                                GlideAndWaypoint(rc, rx, rz, it.title .. (rh and (" (" .. rh .. ")") or ""))
                            elseif OM.Addon and OM.Addon.Print then
                                OM.Addon:Print(it.title .. " — check Quest Log / Group Finder.")
                            end
                        end
                        local bLoc = row:FindChild("PQBtnLocate")
                        if bLoc then
                            bLoc:SetData(idx)
                            bLoc:SetText((cId and wxX and wzZ) and "Locate" or "No Pin")
                            bLoc:SetNormalTextColor(OM.ColorFromHex((cId and wxX and wzZ) and "ff7ee7ff" or "66708090"))
                        end
                    end
                end
            end
        end
    end

    body:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    pcall(function() body:RecalcContentExtents() end)
    pcall(function() body:SetVScrollPos(0) end)
end
