-----------------------------------------------------------------------------------------------
-- WSMap — BossLoot.lua (Raids & Dungeons Journal!)
-- Large centered Adventure-Guide-style window:
--   • Separate tabs: Dungeons | Raids | World Bosses
--   • Visual card grid with real preview map images & live X/X Bosses progress
--   • Split detail view: Boss list on the LEFT, Boss Loot Table on the RIGHT
--   • Clickable boss icons on interior Dungeon/Raid maps jump straight to that boss's loot!
-----------------------------------------------------------------------------------------------

require "Tooltip"
require "Item"

local OM = OpenMapNS
local BL = {}
OM.BossLoot = BL

BL.isOpen = false
BL.activeTab = "Dungeon"        -- "Dungeon" | "Raid" | "WorldBoss"
BL.diffMode = "all"             -- "all" | "normal" | "vet" | "hard" (hard = Prime on Dungeons, HM/High on Raids)
BL.searchQuery = ""
BL.selectedInstKey = nil        -- nil = Card Grid view, non-nil = Split Detail view
BL.selectedBossId = nil
BL.lootActions = {}

-- Exact Item2.csv powerLevel cutoffs splitting:
--   Dungeons: Normal (i14-46) | Veteran (i78, i80) | Prime (i5 scaling, i85 Coldblood)
--   Raids:    GA/DS Base (i96/i116) vs High (i100/i120) | Y-83/RMT Normal vs Hardmode (i130 vs i135/140)
local kModeRules = {
    GeneticArchives  = { normalMax = 96,  hardMin = 100 },
    Datascape        = { normalMax = 116, hardMin = 120 },
    AugmentorsRaid   = { normalMax = 96,  hardMin = 116 },
    RedmoonTerror    = { normalMax = 130, hardMin = 135 },
    ProtoAcad        = { normalMax = 20,  normalOnly = true },
    Stormtalon       = { normalMax = 35,  vetMin = 70, vetMax = 82, primeIsScale = true },
    KelVoreth        = { normalMax = 38,  vetMin = 70, vetMax = 82, primeIsScale = true },
    Skullcano        = { normalMax = 48,  vetMin = 70, vetMax = 82, primeIsScale = true },
    SwordMaiden      = { normalMax = 48,  vetMin = 70, vetMax = 82, primeIsScale = true },
    ColdbloodCitadel = { vetMin = 70, vetMax = 82, primeMin = 85, primeIsScale = true, noNormal = true },
    Protogames       = { vetMin = 70, vetMax = 82, primeIsScale = true, noNormal = true },
}

local function ClassifyItemMode(instKey, pl)
    local r = kModeRules[instKey]
    if not r then return "both" end
    if r.normalOnly then return "normal" end
    pl = tonumber(pl) or 0
    if r.primeIsScale and pl == 5 then return "hard" end
    if r.primeMin and pl >= r.primeMin then return "hard" end
    if r.vetMin and pl >= r.vetMin and (not r.vetMax or pl <= r.vetMax) then return "vet" end
    if r.hardMin and pl >= r.hardMin then return "hard" end
    if r.normalMax and pl <= r.normalMax then return "normal" end
    return "both"
end

local function FilterLootForMode(instKey, loot, mode)
    if not loot then return {} end
    if mode == "all" or not kModeRules[instKey] then return loot end
    local out = {}
    for i = 1, #loot do
        local im = ClassifyItemMode(instKey, loot[i][3])
        if im == "both" or im == mode then
            out[#out + 1] = loot[i]
        end
    end
    return out
end

-- Exact WildStar Item.CodeEnumItemQuality mapping (matches UI/ChatLog/ChatLog.lua!)
local kQualColor = {}
local kQualName = {}
local function InitQualTables()
    local qEnum = Item and Item.CodeEnumItemQuality
    if qEnum then
        kQualColor[qEnum.Inferior]  = "ff9d9d9d"
        kQualColor[qEnum.Average]   = "ffffffff"
        kQualColor[qEnum.Good]      = "ff52ff9b"
        kQualColor[qEnum.Excellent] = "ff38b6ff"
        kQualColor[qEnum.Superb]    = "ffc792ff"
        kQualColor[qEnum.Legendary] = "ffff9f43"
        kQualColor[qEnum.Artifact]  = "ffff6eb4"
        kQualName[qEnum.Inferior]   = "Inferior"
        kQualName[qEnum.Average]    = "Average"
        kQualName[qEnum.Good]       = "Good"
        kQualName[qEnum.Excellent]  = "Excellent"
        kQualName[qEnum.Superb]     = "Superb"
        kQualName[qEnum.Legendary]  = "Legendary"
        kQualName[qEnum.Artifact]   = "Artifact"
    else
        kQualColor = { [1]="ff9d9d9d", [2]="ffffffff", [3]="ff52ff9b", [4]="ff38b6ff", [5]="ffc792ff", [6]="ffff9f43", [7]="ffff6eb4" }
        kQualName  = { [1]="Inferior", [2]="Average",  [3]="Good",     [4]="Excellent",[5]="Superb",   [6]="Legendary",[7]="Artifact" }
    end
end
InitQualTables()

local kKindColor = {
    Dungeon   = "ff4fe3a5",
    Raid      = "ffff9f43",
    WorldBoss = "ffff5c6c",
}

-- Native WildStar painted widescreen artwork sprites (built-in matchmaker.xml — 0 bytes shipped!)
local kPreviewSprite = {
    GeneticArchives  = "matchmaker:Matchmaker_BG_ShiphandsInfestation",
    Datascape        = "matchmaker:Matchmaker_BG_RaidDatascape",
    AugmentorsRaid   = "matchmaker:Matchmaker_BG_ShiphandsRageLogic",
    RedmoonTerror    = "matchmaker:Matchmaker_BG_DungeonSkullcano",
    ProtoAcad        = "matchmaker:Matchmaker_BG_Dungeons",
    Stormtalon       = "matchmaker:Matchmaker_BG_DungeonStormtalon",
    KelVoreth        = "matchmaker:Matchmaker_BG_DungeonKelVoreth",
    Skullcano        = "matchmaker:Matchmaker_BG_DungeonSkullcano",
    SwordMaiden      = "matchmaker:Matchmaker_BG_DungeonSwordmaiden",
    ColdbloodCitadel = "matchmaker:Matchmaker_BG_RegionNorthernWilds",
    Protogames       = "matchmaker:Matchmaker_BG_Dungeons",
    WorldBosses      = "matchmaker:Matchmaker_BG_WorldStory",
}

local function FindInstanceEntry(key)
    if not key or not OM.Data or not OM.Data.BossLoot then return nil end
    for _, inst in ipairs(OM.Data.BossLoot) do
        if inst.key == key then return inst end
    end
    return nil
end

local function FindInstanceMeta(key)
    if not key or not OM.Data or not OM.Data.Instances then return nil end
    if key == "ProtoAcad" then
        local fac = nil
        pcall(function()
            local pu = GameLib.GetPlayerUnit and GameLib.GetPlayerUnit()
            if pu and pu.GetFaction then fac = pu:GetFaction() end
        end)
        key = (fac == 166) and "ProtoAcadDom" or "ProtoAcadExile"
    end
    for _, inst in ipairs(OM.Data.Instances) do
        if inst.key == key then return inst end
    end
    return nil
end

local function GetDefeatedTable(mode)
    if not OM.CharDB then return nil end
    local m = mode or BL.diffMode
    if m == "hard" then
        OM.CharDB.defeatedBossesHM = OM.CharDB.defeatedBossesHM or {}
        return OM.CharDB.defeatedBossesHM
    elseif m == "vet" then
        OM.CharDB.defeatedBossesVet = OM.CharDB.defeatedBossesVet or {}
        return OM.CharDB.defeatedBossesVet
    end
    OM.CharDB.defeatedBosses = OM.CharDB.defeatedBosses or {}
    return OM.CharDB.defeatedBosses
end

local function IsBossDefeated(bossId, mode)
    local tbl = GetDefeatedTable(mode)
    return tbl and (tbl[bossId] == true) or false
end

local function CountBossesDefeated(inst, mode)
    local done, total = 0, 0
    for _, b in ipairs(inst.bosses or {}) do
        if b.cid and b.cid > 0 then
            total = total + 1
            if IsBossDefeated(b.id, mode) then done = done + 1 end
        end
    end
    return done, total
end

function BL.SetMode(mode)
    if mode ~= "all" and mode ~= "normal" and mode ~= "vet" and mode ~= "hard" then
        mode = "all"
    end
    BL.diffMode = mode
    BL.Refresh()
end

function BL.SetSearch(q)
    BL.searchQuery = string.lower(OM.Trim and OM.Trim(q or "") or (q or ""))
    BL.Refresh()
end

local function InstanceMatchesSearch(inst, q)
    if not q or q == "" then return true end
    if string.find(string.lower(inst.en or ""), q, 1, true) then return true end
    if inst.zones and string.find(string.lower(inst.zones), q, 1, true) then return true end
    for _, b in ipairs(inst.bosses or {}) do
        if string.find(string.lower(b.en or ""), q, 1, true) then return true end
        for _, it in ipairs(b.loot or {}) do
            if string.find(string.lower(it[4] or ""), q, 1, true) then return true end
        end
    end
    return false
end

function BL.Toggle()
    local wnd = OM.Addon and OM.Addon.wndInstances
    if not wnd then return end
    if OM.Progress and OM.Progress.isOpen then OM.Progress.Close() end
    if OM.Prequests and OM.Prequests.isOpen then OM.Prequests.Close() end
    BL.isOpen = not wnd:IsShown()
    wnd:Show(BL.isOpen)
    if BL.isOpen then
        wnd:ToFront()
        BL.Refresh()
    end
end

function BL.Close()
    local wnd = OM.Addon and OM.Addon.wndInstances
    if wnd then wnd:Show(false) end
    BL.isOpen = false
end

function BL.SetTab(tabKind)
    if tabKind ~= "Dungeon" and tabKind ~= "Raid" and tabKind ~= "WorldBoss" then
        tabKind = "Dungeon"
    end
    BL.activeTab = tabKind
    BL.selectedInstKey = nil
    BL.selectedBossId = nil
    BL.Refresh()
end

function BL.SelectInstance(instKey)
    local inst = FindInstanceEntry(instKey)
    if not inst then return end
    BL.activeTab = inst.kind or BL.activeTab
    BL.selectedInstKey = inst.key
    BL.selectedBossId = (inst.bosses and inst.bosses[1] and inst.bosses[1].id) or nil
    BL.Refresh()
end

function BL.BackToGrid()
    BL.selectedInstKey = nil
    BL.selectedBossId = nil
    BL.Refresh()
end

function BL.SelectBoss(bossId)
    BL.selectedBossId = bossId
    BL.RefreshDetail()
end

function BL.OpenBoss(instKey, bossId)
    local wnd = OM.Addon and OM.Addon.wndInstances
    if not wnd then return end
    if OM.Progress and OM.Progress.isOpen then OM.Progress.Close() end
    if OM.Prequests and OM.Prequests.isOpen then OM.Prequests.Close() end
    local inst = FindInstanceEntry(instKey)
    if inst then
        BL.activeTab = inst.kind or BL.activeTab
    end
    BL.selectedInstKey = instKey
    BL.selectedBossId = bossId
    BL.isOpen = true
    wnd:Show(true)
    wnd:ToFront()
    BL.Refresh()
end

function BL.ToggleSelectedBossKilled()
    if not BL.selectedBossId or not OM.CharDB then return end
    local tbl = GetDefeatedTable(BL.diffMode)
    if not tbl then return end
    if tbl[BL.selectedBossId] then
        tbl[BL.selectedBossId] = nil
    else
        tbl[BL.selectedBossId] = true
    end
    BL.RefreshDetail()
end

function BL.OpenSelectedMap()
    local meta = FindInstanceMeta(BL.selectedInstKey)
    if meta and OM.Dungeons and OM.Dungeons.OpenInstance then
        BL.Close()
        OM.Dungeons.OpenInstance(meta)
    end
end

function BL.WaypointToEntrance()
    local meta = FindInstanceMeta(BL.selectedInstKey)
    if not meta then return end
    BL.Close()
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    local cx, cy = OM.Stitch.WorldToCanvas(meta.cont, meta.x, meta.y)
    if cx and cy then
        if OM.Nav and OM.Nav.SetWaypoint then
            OM.Nav.SetWaypoint(cx, cy, meta.cont, meta.x, meta.y, meta.en)
        end
        if OM.WorldMap and OM.WorldMap.GlideTo then
            OM.WorldMap.GlideTo(cx, cy, 1.35)
        end
    end
end

function BL.LocateSelectedBoss()
    local inst = FindInstanceEntry(BL.selectedInstKey)
    if not inst then return end
    local boss = nil
    for _, b in ipairs(inst.bosses or {}) do
        if b.id == BL.selectedBossId then boss = b break end
    end
    if not boss then return end
    if boss.pos == "world" and boss.cont and boss.cont > 0 then
        BL.Close()
        if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
        local cx, cy = OM.Stitch.WorldToCanvas(boss.cont, boss.wx, boss.wz)
        if cx and cy then
            if OM.Nav and OM.Nav.SetWaypoint then
                OM.Nav.SetWaypoint(cx, cy, boss.cont, boss.wx, boss.wz, boss.en)
            end
            if OM.WorldMap and OM.WorldMap.GlideTo then
                OM.WorldMap.GlideTo(cx, cy, 1.6)
            end
        end
    elseif (boss.pos == "poi" or boss.pos == "zone") and boss.z and boss.z > 0 then
        local meta = FindInstanceMeta(inst.key)
        local fz = OM.Stitch and OM.Stitch.zoneById and OM.Stitch.zoneById[boss.z]
        BL.Close()
        if meta and OM.Dungeons and OM.Dungeons.OpenInstance then
            OM.Dungeons.OpenInstance(meta)
            if fz and OM.Dungeons.SwitchFloor then
                OM.Dungeons.SwitchFloor(boss.z)
            end
        elseif fz and OM.Dungeons and OM.Dungeons.OpenZoneInterior then
            OM.Dungeons.OpenZoneInterior(fz, inst.en)
        end
    elseif OM.Addon and OM.Addon.Print then
        OM.Addon:Print(boss.en .. " — no interior pin available in MapZonePOI.csv.")
    end
end

function BL.ShowLootTooltip(wndControl, idx)
    if not wndControl or not idx then return end
    local entry = BL.lootActions[idx]
    if not entry then return end
    local itemObj = entry.itemObj
    if not itemObj and entry.id and Item and Item.GetDataFromId then
        pcall(function() itemObj = Item.GetDataFromId(entry.id) end)
        entry.itemObj = itemObj
    end
    if itemObj and Tooltip and Tooltip.GetItemTooltipForm then
        local itemEquipped = nil
        pcall(function()
            if itemObj.GetEquippedItemForItemType then
                itemEquipped = itemObj:GetEquippedItemForItemType()
            end
        end)
        pcall(function()
            Tooltip.GetItemTooltipForm(OM.Addon, wndControl, itemObj, {
                bPrimary = true,
                bSelling = false,
                itemCompare = itemEquipped,
            })
        end)
    else
        wndControl:SetTooltip(string.format(
            "<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"%s\">%s</P><P Font=\"CRB_InterfaceSmall\" TextColor=\"ff8eb0c6\">Item ID: %d  •  iLvl %d</P>",
            entry.qCol or "ffffffff", entry.name or "Item", entry.id or 0, entry.ilvl or 0
        ))
    end
end

function BL.OnLootClick(idx)
    local entry = BL.lootActions[idx]
    if entry and entry.fn then entry.fn() end
end

local function GetModeLabels(tab, instKey)
    if tab == "WorldBoss" then
        return nil, nil, nil, nil, nil
    end
    if tab == "Dungeon" then
        return "Normal", "Prime", "Normal", "Prime", "Vet"
    end
    -- Raids: GA & DS had a single raid difficulty (i96/i116 base vs i100/i120 higher boss/token drops)
    if instKey == "GeneticArchives" or instKey == "Datascape" then
        return "Base Tier", "High Tier", "Base", "High", nil
    end
    if instKey == "AugmentorsRaid" or instKey == "RedmoonTerror" then
        return "Normal", "Hardmode", "Normal", "HM", nil
    end
    -- Raid Grid overview (mixes GA/DS + Y-83/RMT)
    return "Base / Normal", "High / HM", "Base", "HM", nil
end

local function UpdateTabs(wnd)
    local tabs = { "Dungeon", "Raid", "WorldBoss" }
    for _, tk in ipairs(tabs) do
        local active = (BL.activeTab == tk)
        local btn = wnd:FindChild("JTab_" .. tk)
        local line = wnd:FindChild("JTabLine_" .. tk)
        if btn then
            btn:SetTextColor(OM.ColorFromHex(active and "ffffe066" or "ff7ee7ff"))
        end
        if line then line:Show(active) end
    end

    -- Adapt difficulty controls dynamically to the active tab AND specific raid!
    local isWB = (BL.activeTab == "WorldBoss")
    local isRaid = (BL.activeTab == "Raid")
    if isRaid and BL.diffMode == "vet" then
        BL.diffMode = "all"
    end
    local lblN, lblH = GetModeLabels(BL.activeTab, BL.selectedInstKey)
    local mLbl = wnd:FindChild("JModeLabel")
    local wbHint = wnd:FindChild("JModeWBHint")
    local bAll = wnd:FindChild("JMode_all")
    local bNorm = wnd:FindChild("JMode_normal")
    local bVet = wnd:FindChild("JMode_vet")
    local bHard = wnd:FindChild("JMode_hard")
    if mLbl then mLbl:Show(not isWB) end
    if bAll then bAll:Show(not isWB) end
    if bVet then bVet:Show((not isWB) and (not isRaid)) end
    if bNorm then
        bNorm:Show(not isWB)
        bNorm:SetText(lblN or "Normal")
        if BL.selectedInstKey == "GeneticArchives" or BL.selectedInstKey == "Datascape" then
            bNorm:SetTooltip("Single raid difficulty — base boss/trash item tier (i96 / i116)")
        elseif isRaid then
            bNorm:SetTooltip("Normal difficulty (20-man raid)")
        else
            bNorm:SetTooltip("Normal leveling dungeons (5-man, i14-i46)")
        end
    end
    if bHard then
        bHard:Show(not isWB)
        bHard:SetText(lblH or "Prime")
        if BL.selectedInstKey == "GeneticArchives" or BL.selectedInstKey == "Datascape" then
            bHard:SetTooltip("Single raid difficulty — higher boss/token item tier (i100 / i120)")
        elseif isRaid then
            bHard:SetTooltip("Optional Hardmode encounter difficulty (20-man raid)")
        else
            bHard:SetTooltip("Prime scaling dungeons (5-man Lvl 50, i5 / i85)")
        end
    end
    if wbHint then wbHint:Show(isWB) end
    for _, mk in ipairs({ "all", "normal", "vet", "hard" }) do
        local ml = wnd:FindChild("JModeLine_" .. mk)
        if ml then
            local showLine = (not isWB) and (not (isRaid and mk == "vet")) and (BL.diffMode == mk)
            ml:Show(showLine)
        end
    end
end

function BL.RefreshGrid()
    local wnd = OM.Addon and OM.Addon.wndInstances
    if not wnd then return end
    local grid = wnd:FindChild("JournalGridPane")
    if not grid then return end
    grid:DestroyChildren()

    local list = (OM.Data and OM.Data.BossLoot) or {}
    local cards = {}
    for _, inst in ipairs(list) do
        if inst.kind == BL.activeTab and InstanceMatchesSearch(inst, BL.searchQuery) then
            cards[#cards + 1] = inst
        end
    end

    local gw = grid:GetWidth() or 892
    local cw, ch = 210, 178
    local gap = 12
    local cols = math.max(1, math.floor((gw + gap) / (cw + gap)))
    local accentHex = kKindColor[BL.activeTab] or "ff226a8c"

    for idx, inst in ipairs(cards) do
        local colIdx = (idx - 1) % cols
        local rowIdx = math.floor((idx - 1) / cols)
        local x0 = 6 + colIdx * (cw + gap)
        local y0 = 6 + rowIdx * (ch + gap)
        local card = Apollo.LoadForm(OM.Addon.xmlDoc, "JournalCard", grid, OM.Addon)
        if card then
            card:SetAnchorOffsets(x0, y0, x0 + cw, y0 + ch)
            local done, total = CountBossesDefeated(inst)
            local bCol = OM.ColorFromHex(done >= total and total > 0 and "ff52ff9b" or accentHex)
            for _, bn in ipairs({ "CardBorderTop", "CardBorderBot", "CardBorderL", "CardBorderR" }) do
                local bw = card:FindChild(bn)
                if bw then bw:SetBGColor(bCol) end
            end
            local img = card:FindChild("CardImg")
            if img then
                local spr = kPreviewSprite[inst.key] or "IconSprites:Icon_MapNode_Map_Portal"
                img:SetSprite(spr)
            end
            local tl = card:FindChild("CardTitle")
            if tl then tl:SetText(inst.en or inst.key) end
            local lv = card:FindChild("CardLvl")
            if lv then
                if inst.kind == "WorldBoss" then
                    lv:SetText("Outdoor • Lvl 20-50")
                elseif inst.lvl then
                    lv:SetText("Lvl " .. inst.lvl)
                else
                    lv:SetText("Lvl 50")
                end
            end
            local pr = card:FindChild("CardProg")
            if pr then
                local _, _, sN, sH, sV = GetModeLabels(inst.kind, inst.key)
                local mTag = (BL.diffMode == "hard" and sH) and (" " .. sH)
                    or ((BL.diffMode == "vet" and sV) and (" " .. sV)
                    or ((BL.diffMode == "normal" and sN) and (" " .. sN) or ""))
                pr:SetText(string.format("%d/%d%s", done, total, mTag ~= "" and mTag or " Bosses"))
                local pCol = (done >= total and total > 0) and "ff52ff9b"
                    or (BL.diffMode == "hard" and "ffff6b81" or (BL.diffMode == "vet" and "ffffd166" or "ffffe066"))
                pr:SetTextColor(OM.ColorFromHex(pCol))
            end
            local btn = card:FindChild("CardBtn")
            if btn then btn:SetData(inst.key) end
        end
    end
    pcall(function() grid:RecalcContentExtents() end)
    pcall(function() grid:SetVScrollPos(0) end)
end

function BL.RefreshDetail()
    local wnd = OM.Addon and OM.Addon.wndInstances
    if not wnd then return end
    local inst = FindInstanceEntry(BL.selectedInstKey)
    if not inst then return end

    UpdateTabs(wnd)
    local done, total = CountBossesDefeated(inst, BL.diffMode)
    local meta = FindInstanceMeta(inst.key)
    local _, _, shortN, shortH, shortV = GetModeLabels(inst.kind, inst.key)
    local modeTag = (BL.diffMode == "hard" and shortH) and (" (" .. shortH .. ")")
        or ((BL.diffMode == "vet" and shortV) and (" (" .. shortV .. ")")
        or ((BL.diffMode == "normal" and shortN) and (" (" .. shortN .. ")") or ""))
    local sizeTag = (inst.lvl and inst.lvl ~= "") and ("  [" .. inst.lvl .. "]") or ""

    local dt = wnd:FindChild("JDetailTitle")
    if dt then dt:SetText((inst.en or inst.key) .. sizeTag .. modeTag) end
    local dp = wnd:FindChild("JDetailProg")
    if dp then
        dp:SetText(string.format("%d/%d Bosses%s", done, total, modeTag))
        dp:SetTextColor(OM.ColorFromHex(done >= total and total > 0 and "ff52ff9b" or (BL.diffMode == "hard" and "ffff6b81" or "ffffe066")))
    end
    local bMap = wnd:FindChild("JBtnOpenMap")
    if bMap then bMap:Show(meta ~= nil) end
    local bEnt = wnd:FindChild("JBtnEntrance")
    if bEnt then bEnt:Show(meta ~= nil) end

    -- LEFT PANE: Boss List
    local bossList = wnd:FindChild("JournalBossList")
    local selBoss = nil
    if bossList then
        bossList:DestroyChildren()
        for _, b in ipairs(inst.bosses or {}) do
            local isSel = (b.id == BL.selectedBossId)
            if isSel then selBoss = b end
            local killed = IsBossDefeated(b.id)
            local row = Apollo.LoadForm(OM.Addon.xmlDoc, "JournalBossRow", bossList, OM.Addon)
            if row then
                local selBar = row:FindChild("BossSelBar")
                if selBar then selBar:Show(isSel) end
                local btn = row:FindChild("BossBtn")
                if btn then btn:SetData(b.id) end
                local pWnd = row:FindChild("BossPortrait")
                local fWnd = row:FindChild("BossIconFallback")
                if pWnd and b.cid and b.cid > 0 then
                    local okC = pcall(function() pWnd:SetCostumeToCreatureId(b.cid) end)
                    pWnd:Show(okC)
                    if fWnd then fWnd:Show(not okC) end
                else
                    if pWnd then pWnd:Show(false) end
                    if fWnd then fWnd:Show(true) end
                end
                local nm = row:FindChild("BossName")
                if nm then
                    nm:SetText(b.en or "Boss")
                    nm:SetTextColor(OM.ColorFromHex(isSel and "ffffe066" or (killed and "ff52ff9b" or "ffeaf6ff")))
                end
                local mt = row:FindChild("BossMeta")
                if mt then
                    local lc = #FilterLootForMode(inst.key, b.loot, BL.diffMode)
                    local pt = (b.pos == "poi" or b.pos == "world") and " • On Map" or ""
                    mt:SetText(string.format("%d items%s", lc, pt))
                end
                local ck = row:FindChild("BossCheck")
                if ck then ck:SetText(killed and "✓" or "") end
            end
        end
        bossList:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
        pcall(function() bossList:RecalcContentExtents() end)
    end

    -- RIGHT PANE: Selected Boss Loot Table
    if not selBoss and inst.bosses and inst.bosses[1] then
        selBoss = inst.bosses[1]
        BL.selectedBossId = selBoss.id
    end
    local lootList = wnd:FindChild("JournalLootList")
    BL.lootActions = {}
    local bh = wnd:FindChild("JBossHeader")
    local bKill = wnd:FindChild("JBtnMarkKilled")
    local bLoc = wnd:FindChild("JBtnLocateBoss")

    if selBoss then
        local killed = IsBossDefeated(selBoss.id)
        if bh then bh:SetText(selBoss.en .. " — Loot Table" .. modeTag) end
        -- Update Live Interactive 3D Boss Model on the far right (always auto-fit "Target" camera!)
        local modelWnd = wnd:FindChild("BossModel3D")
        local modelNm = wnd:FindChild("BossModelName")
        if modelNm then modelNm:SetText(selBoss.en or "") end
        if modelWnd then
            if selBoss.cid and selBoss.cid > 0 then
                local okM = pcall(function() modelWnd:SetCostumeToCreatureId(selBoss.cid) end)
                pcall(function() modelWnd:SetCamera("Target") end)
                pcall(function() if modelWnd.ResetSpin then modelWnd:ResetSpin() end end)
                modelWnd:Show(okM)
            else
                modelWnd:Show(false)
            end
        end
        if bKill then
            bKill:SetText(killed and "✓ Killed" or "Mark Killed")
            bKill:SetTextColor(OM.ColorFromHex(killed and "ff52ff9b" or "ffffe066"))
            bKill:Show(true)
        end
        local canLoc = (selBoss.pos == "poi" or selBoss.pos == "zone" or (selBoss.pos == "world" and selBoss.cont and selBoss.cont > 0))
        if bLoc then bLoc:Show(canLoc) end

        if lootList then
            lootList:DestroyChildren()
            local rawLoot = FilterLootForMode(inst.key, selBoss.loot, BL.diffMode)
            local loot = rawLoot
            if BL.searchQuery and BL.searchQuery ~= "" then
                local q = BL.searchQuery
                loot = {}
                for _, it in ipairs(rawLoot) do
                    if string.find(string.lower(it[4] or ""), q, 1, true) or string.find("i" .. tostring(it[3] or 0), q, 1, true) then
                        loot[#loot + 1] = it
                    end
                end
            end
            if #loot == 0 then
                local r = Apollo.LoadForm(OM.Addon.xmlDoc, "JournalLootRow", lootList, OM.Addon)
                if r then
                    local qs = r:FindChild("QualStripe")
                    if qs then qs:SetBGColor(OM.ColorFromHex("ff5a6c7a")) end
                    local nm = r:FindChild("LootName")
                    if nm then
                        local rInfo = kModeRules[inst.key]
                        if BL.diffMode == "normal" and rInfo and rInfo.noNormal then
                            nm:SetText("Level 50 only (no Normal mode) — switch to Veteran or Prime!")
                            nm:SetTextColor(OM.ColorFromHex("ffffd166"))
                        elseif BL.diffMode ~= "all" and rInfo and rInfo.normalOnly then
                            nm:SetText("Level 10 Normal only (no Veteran / Prime drops in Item2.csv)")
                            nm:SetTextColor(OM.ColorFromHex("ff52ff9b"))
                        elseif BL.diffMode ~= "all" and selBoss.loot and #selBoss.loot > 0 then
                            nm:SetText("No items in this difficulty — try All or switch mode.")
                            nm:SetTextColor(OM.ColorFromHex("ffffe066"))
                        else
                            nm:SetText("Shared instance drop pool (no boss-named item in Item2.csv)")
                            nm:SetTextColor(OM.ColorFromHex("ff8eb0c6"))
                        end
                    end
                end
            else
                for _, item in ipairs(loot) do
                    local iid, q, pl, inm = item[1], item[2] or 3, item[3] or 0, item[4] or "Item"
                    local qCol = kQualColor[q] or "ffffffff"
                    local itemObj = nil
                    local iconSpr = nil
                    pcall(function()
                        if Item and Item.GetDataFromId then
                            itemObj = Item.GetDataFromId(iid)
                            if itemObj then
                                if itemObj.GetIcon then iconSpr = itemObj:GetIcon() end
                                if itemObj.GetItemQuality then
                                    local lq = itemObj:GetItemQuality()
                                    if lq and kQualColor[lq] then
                                        q = lq
                                        qCol = kQualColor[lq]
                                    end
                                end
                            end
                        end
                    end)
                    local r = Apollo.LoadForm(OM.Addon.xmlDoc, "JournalLootRow", lootList, OM.Addon)
                    if r then
                        local qs = r:FindChild("QualStripe")
                        if qs then qs:SetBGColor(OM.ColorFromHex(qCol)) end
                        local icf = r:FindChild("LootIconFrame")
                        if icf then icf:SetBGColor(OM.ColorFromHex(qCol)) end
                        local ic = r:FindChild("LootIcon")
                        if ic then
                            if iconSpr and iconSpr ~= "" then
                                ic:SetSprite(iconSpr)
                            else
                                ic:SetSprite("IconSprites:Icon_ItemMisc_Bag_0001")
                            end
                        end
                        local il = r:FindChild("LootIlvl")
                        if il then il:SetText(pl > 0 and ("i" .. tostring(pl)) or "") end
                        local nm = r:FindChild("LootName")
                        if nm then
                            local badge = ""
                            if BL.diffMode == "all" and kModeRules[inst.key] then
                                local im = ClassifyItemMode(inst.key, pl)
                                if im == "hard" and shortH then badge = " [" .. shortH .. "]"
                                elseif im == "vet" and shortV then badge = " [" .. shortV .. "]"
                                elseif im == "normal" and shortN then badge = " [" .. shortN .. "]"
                                end
                            end
                            nm:SetText(inm .. badge)
                            nm:SetTextColor(OM.ColorFromHex(qCol))
                        end
                        local ql = r:FindChild("LootQual")
                        if ql then
                            ql:SetText(kQualName[q] or "")
                            ql:SetTextColor(OM.ColorFromHex(qCol))
                        end
                        local idx = #BL.lootActions + 1
                        BL.lootActions[idx] = {
                            id = iid,
                            name = inm,
                            ilvl = pl,
                            qCol = qCol,
                            itemObj = itemObj,
                            fn = function()
                                -- Try native WildStar Item Inspect/Context/Link on click!
                                if itemObj and Event_FireGenericEvent then
                                    pcall(function() Event_FireGenericEvent("ItemLink", itemObj) end)
                                end
                                if OM.Addon and OM.Addon.Print then
                                    OM.Addon:Print(string.format("%s — %s (Item ID: %d, iLvl %d, %s)", selBoss.en, inm, iid, pl, kQualName[q] or "Item"))
                                end
                            end,
                        }
                        local lb = r:FindChild("LootBtn")
                        if lb then lb:SetData(idx) end
                    end
                end
            end
            lootList:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
            pcall(function() lootList:RecalcContentExtents() end)
            pcall(function() lootList:SetVScrollPos(0) end)
        end
    end
end

function BL.Refresh()
    local wnd = OM.Addon and OM.Addon.wndInstances
    if not wnd or not wnd:IsShown() then return end
    UpdateTabs(wnd)
    local grid = wnd:FindChild("JournalGridPane")
    local detail = wnd:FindChild("JournalDetailPane")
    if BL.selectedInstKey then
        if grid then grid:Show(false) end
        if detail then detail:Show(true) end
        BL.RefreshDetail()
    else
        if detail then detail:Show(false) end
        if grid then grid:Show(true) end
        BL.RefreshGrid()
    end
end
