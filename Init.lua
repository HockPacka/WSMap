-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Init.lua
-- Addon registration, lifecycle, slash commands, input events, InterfaceMenuList, timers.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Addon = OM.Addon

function Addon:new(o)
    o = o or {}
    setmetatable(o, self)
    return o
end

function Addon:Init()
    Apollo.RegisterAddon(self, false, "WSMap", {})
end

function Addon:OnLoad()
    -- Load sprites & XML document
    Apollo.LoadSprites("OpenMapSprites.xml", "WSMap")
    self.xmlDoc = XmlDoc.CreateFromFile("OpenMap.xml")
    self.xmlDoc:RegisterCallback("OnDocumentReady", self)

    -- Default saved state until OnRestore runs
    OM.DB = OM.MergeDefaults(OM.DB, OM.DefaultSettings)
    OM.CharDB = OM.MergeDefaults(OM.CharDB, OM.DefaultCharSettings)
    OM.DetectLang()

    -- Slash commands
    Apollo.RegisterSlashCommand("wsmap", "OnSlashCommand", self)
    Apollo.RegisterSlashCommand("wsm", "OnSlashCommand", self)
    Apollo.RegisterSlashCommand("openmap", "OnSlashCommand", self)
    Apollo.RegisterSlashCommand("om", "OnSlashCommand", self)

    -- Optional ZoneMap intercept (overrides M key & Interface Menu Map button!)
    Apollo.RegisterEventHandler("InterfaceMenuListHasLoaded", "OnInterfaceMenuListHasLoaded", self)
    Apollo.RegisterEventHandler("ToggleZoneMap", "OnToggleZoneMapIntercept", self)
    Apollo.RegisterEventHandler("TaxiWindowOpen", "OnTaxiWindowOpen", self)
    Apollo.RegisterEventHandler("ResolutionChanged", "OnResolutionChanged", self)
    Apollo.RegisterEventHandler("WindowManagementReady", "InstallZoneMapOverride", self)
    Apollo.RegisterEventHandler("SubZoneChanged", "OnZoneChangedPriority", self)
    Apollo.RegisterEventHandler("ChangeWorld", "OnZoneChangedPriority", self)
    Apollo.RegisterEventHandler("UnitCreated", "OnUnitCreatedScan", self)
    Apollo.RegisterEventHandler("QuestStateChanged", "OnQuestOrLevelChanged", self)
    Apollo.RegisterEventHandler("QuestObjectiveUpdated", "OnQuestOrLevelChanged", self)
    Apollo.RegisterEventHandler("EpisodeStateChanged", "OnQuestOrLevelChanged", self)
    Apollo.RegisterEventHandler("PlayerLevelChange", "OnQuestOrLevelChanged", self)
    Apollo.RegisterEventHandler("DatacubeUpdated", "OnDatacubeUpdated", self)
    Apollo.RegisterEventHandler("ChallengeCompleted", "OnCollectibleChanged", self)
    Apollo.RegisterEventHandler("ChallengeTierAchieved", "OnCollectibleChanged", self)

    -- Internal events
    OM.On("VIEW_DIRTY", function()
        if OM.WorldMap then OM.WorldMap.RequestRender() end
    end)
    OM.On("OVERLAY_DIRTY", function()
        if OM.WorldMap then OM.WorldMap.RequestOverlay() end
    end)
    OM.On("WINDOW_RESIZED", function(isMax)
        local btn = self.wndMain and self.wndMain:FindChild("BtnFullscreen")
        if btn then btn:SetText(isMax and OM.L("RESTORE") or OM.L("FULLSCREEN")) end
    end)
end

function Addon:OnDocumentReady()
    if self.xmlDoc == nil then return end

    -- Initialize data indexes & subsystems
    OM.Stitch.Init()
    OM.Flights.Init()
    OM.Pins.Init()
    OM.Friends.Init()

    -- Create windows
    self.wndMain = Apollo.LoadForm(self.xmlDoc, "OpenMapMain", nil, self)
    if self.wndMain then
        self.wndMain:Show(false)
        self.wndCanvas = self.wndMain:FindChild("MapCanvas")
        self.wndOverlay = self.wndMain:FindChild("OverlayLayer")
        self.wndMarkers = self.wndMain:FindChild("MarkerLayer")
        self.wndPlayer = self.wndMain:FindChild("PlayerLayer")
        self.wndCoords = self.wndMain:FindChild("CoordsLabel")
        self.wndStatus = self.wndMain:FindChild("StatusLabel")
        self.wndMenu = self.wndMain:FindChild("MenuDrawer")
        self.wndSearchResults = self.wndMain:FindChild("SearchResults")
        self.wndInteriorOverlay = self.wndMain:FindChild("InteriorOverlay")
        self.wndPinEditor = self.wndMain:FindChild("PinEditor")
        self.wndPinList = self.wndMain:FindChild("PinListWindow")
        self.wndSettingsSub = self.wndMain:FindChild("SettingsSubWindow")
        self.wndProgress = self.wndMain:FindChild("ProgressWindow")
        self.wndPrequests = self.wndMain:FindChild("PrequestsWindow")
        self.wndInstances = self.wndMain:FindChild("InstancesWindow")
        self.wndCodeBox = self.wndMain:FindChild("CodeBox")
        self.wndNews = self.wndMain:FindChild("NewsWindow")
        self.wndDebug = self.wndMain:FindChild("DebugOverlay")

        -- Populate live localized names directly from the player's own WildStar client!
        local zmInit = self.wndInteriorOverlay and self.wndInteriorOverlay:FindChild("InteriorZoneMap")
        if OM.Runtime and zmInit then
            OM.Runtime.LoadFromZoneMap(zmInit)
        end

        -- Localize chrome labels
        self:ApplyLocalizedLabels()
        OM.Panel.SyncRailStates()
        OM.Win.ApplySavedGeometry(self.wndMain)
        OM.WorldMap.UpdateViewportSize()
        OM.WorldMap.SetView(OM.DB.lastCx or 2340.0, OM.DB.lastCy or 1240.0, OM.DB.lastZoom or 0.30)
    end

    -- Periodic timer created paused; started ONLY while OpenMap is open (0 CPU when closed!)
    self.tPollTimer = ApolloTimer.Create(0.35, true, "OnPollTimer", self)
    self.tPollTimer:Stop()
    self.lastFrameTime = os.clock() or 0
    self._nextFrameActive = false

    -- Install the in-game ZoneMap override (delayed once too in case ZoneMap loads after us)
    self:InstallZoneMapOverride()
    self.tOverrideTimer = ApolloTimer.Create(1.0, false, "InstallZoneMapOverride", self)
    self.tOverrideTimer2 = ApolloTimer.Create(3.0, false, "InstallZoneMapOverride", self)
end

-- Clean, airtight & reversible override of Carbine's ZoneMap (handles M key, InterfaceMenu button, QuestTracker, etc.)
function Addon:InstallZoneMapOverride()
    local zm = Apollo.GetAddon("ZoneMap")
    if not zm then return end
    if not zm._omHooked then
        zm._omOrigToggleWindow = zm.ToggleWindow
        zm._omHooked = true
        zm.ToggleWindow = function(zmSelf, ...)
            if OM.DB and OM.DB.interceptZoneMap and not OM._allowClassicOnce then
                if zmSelf.wndMain and zmSelf.wndMain:IsVisible() then
                    zmSelf.wndMain:Close()
                end
                OM.Addon:ToggleMap()
                return
            end
            OM._allowClassicOnce = false
            return zm._omOrigToggleWindow(zmSelf, ...)
        end
    end
    if OM.DB and OM.DB.interceptZoneMap then
        -- Remove Carbine's direct ToggleZoneMap event handler so pressing M NEVER fires the old map!
        pcall(function() Apollo.RemoveEventHandler("ToggleZoneMap", zm) end)
        -- If Carbine's ZoneMap happens to be visible right now, close it cleanly
        if zm.wndMain and zm.wndMain:IsVisible() then
            pcall(function() zm.wndMain:Close() end)
        end
    else
        -- Restore Carbine's ToggleZoneMap handler if user turned override OFF
        pcall(function()
            Apollo.RemoveEventHandler("ToggleZoneMap", zm)
            Apollo.RegisterEventHandler("ToggleZoneMap", "ToggleWindow", zm)
        end)
    end
end

function Addon:OpenClassicZoneMap()
    local zm = Apollo.GetAddon("ZoneMap")
    if not zm then
        self:Print("ZoneMap addon not found.")
        return
    end
    if self.wndMain and self.wndMain:IsShown() then
        self:CloseMap()
    end
    OM._allowClassicOnce = true
    if zm.ToggleWindow then
        zm:ToggleWindow()
    end
end

function Addon:ApplyLocalizedLabels()
    if not self.wndMain then return end
    local function SetText(child, key)
        local w = self.wndMain:FindChild(child)
        if w then w:SetText(OM.L(key)) end
    end
    SetText("TitleText", "TITLE")
    local bp = self.wndMain and self.wndMain:FindChild("BtnProgress")
    if bp then bp:SetText("    " .. OM.L("PROGRESS")) end
    SetText("BtnDropPin", "DROP_PIN")
    SetText("BtnFullscreen", OM.DB.maximized and "RESTORE" or "FULLSCREEN")
    self:UpdateArtButton()
    SetText("HintLabel", "HINT")
    SetText("BtnBackWorld", "BACK_WORLD")
    SetText("TabMap", "TAB_MAP")
    SetText("TabLook", "TAB_LOOK")
    SetText("TabMore", "TAB_MORE")
    local sb = self.wndMain:FindChild("SearchInput")
    if sb then sb:SetPrompt(OM.L("SEARCH")) end
    local btnFind = self.wndMain:FindChild("BtnFindMe")
    if btnFind then btnFind:SetTooltip(OM.L("FIND_ME")) end
end

function Addon:SetStatusText(msg)
    if self.wndStatus then
        self.wndStatus:SetText(msg or "")
    end
end

-- Save / Restore (Account & Character)
function Addon:OnSave(eType)
    if eType == GameLib.CodeEnumAddonSaveLevel.Account then
        local out = OM.CopyTable(OM.DB or OM.DefaultSettings)
        out._saveVersion = OM.SaveVersion
        return out
    elseif eType == GameLib.CodeEnumAddonSaveLevel.Character then
        return OM.CopyTable(OM.CharDB or OM.DefaultCharSettings)
    end
    return nil
end

function Addon:OnRestore(eType, tData)
    if eType == GameLib.CodeEnumAddonSaveLevel.Account then
        OM.DB = OM.MergeDefaults(tData, OM.DefaultSettings)
        -- Migration: v1.0.0 defaulted interceptZoneMap to false; enable override once on upgrade
        if (tonumber(tData and tData._saveVersion) or 1) < 2 then
            OM.DB.interceptZoneMap = true
            OM.DB._saveVersion = OM.SaveVersion
        end
        OM.DetectLang()
        if self.wndMain then
            OM.Win.ApplySavedGeometry(self.wndMain)
            self:ApplyLocalizedLabels()
            OM.WorldMap.RequestRender()
        end
        self:InstallZoneMapOverride()
    elseif eType == GameLib.CodeEnumAddonSaveLevel.Character then
        OM.CharDB = OM.MergeDefaults(tData, OM.DefaultCharSettings)
    end
end

-- Interface Menu List integration
function Addon:OnInterfaceMenuListHasLoaded()
    Event_FireGenericEvent("InterfaceMenuList_NewAddOn", "WSMap", {
        "ToggleWSMap",
        "",
        "WSMap_Icon",
    })
    Apollo.RegisterEventHandler("ToggleWSMap", "ToggleMap", self)
    Apollo.RegisterEventHandler("ToggleOpenMap", "ToggleMap", self)
end

-- Intercept of Carbine's default ToggleZoneMap event (M key, Interface Menu Map button, etc.)
function Addon:OnToggleZoneMapIntercept()
    if OM.DB and OM.DB.interceptZoneMap and not OM._allowClassicOnce then
        self:InstallZoneMapOverride()
        local zmAddon = Apollo.GetAddon("ZoneMap")
        if zmAddon and zmAddon.wndMain and zmAddon.wndMain:IsVisible() then
            pcall(function() zmAddon.wndMain:Close() end)
        end
        self:ToggleMap()
    end
end

function Addon:OnTaxiWindowOpen()
    -- Automatically mark nearby taxi node as learned!
    local pl = OM.Nav.UpdatePlayer()
    if not pl or not OM.Data or not OM.Data.TaxiNodes then return end
    local bestId, bestD = nil, 900.0 -- 30m^2
    for nid, n in pairs(OM.Data.TaxiNodes) do
        if n.cont == pl.cont.id then
            local dx, dy = n.x - pl.x, n.y - pl.z
            local d2 = dx * dx + dy * dy
            if d2 < bestD then
                bestD = d2
                bestId = nid
            end
        end
    end
    if bestId then
        OM.Flights.MarkLearned(bestId)
        OM.Fire("VIEW_DIRTY")
    end
end

function Addon:OnResolutionChanged()
    if self.wndMain then
        OM.Win.ApplySavedGeometry(self.wndMain)
        OM.WorldMap.UpdateViewportSize()
        OM.WorldMap.RequestRender()
    end
end

-- Slash command dispatcher
function Addon:OnUnitCreatedScan(u)
    if not OM.DB then return end
    -- Skip expensive unit inspection unless at least one live-cache layer is enabled!
    if not (OM.DB.showVendors or OM.DB.showServices or OM.DB.showGatherNodes or OM.DB.showRares) then
        return
    end
    if OM.Townsfolk and OM.Townsfolk.RecordUnit then
        OM.Townsfolk.RecordUnit(u)
    end
end

function Addon:OnSlashCommand(cmd, args)
    args = OM.Trim(args or "")
    local sub = string.lower(string.match(args, "^(%S+)") or "")
    if sub == "" or sub == "toggle" then
        self:ToggleMap()
    elseif sub == "find" or sub == "me" then
        self:OpenMap()
        OM.Nav.FindMe()
    elseif sub == "world" or sub == "reset" then
        self:OpenMap()
        OM.Nav.ResetWorldView()
    elseif sub == "fog" then
        OM.DB.fogOfWar = not OM.DB.fogOfWar
        self:SetStatusText(OM.L(OM.DB.fogOfWar and "FOG_ON" or "FOG_OFF"))
        OM.Panel.SyncRailStates()
        OM.WorldMap.RequestRender()
    elseif sub == "nearest" or sub == "findnearest" then
        local what = OM.Trim(string.sub(args, #sub + 1))
        OM.Nav.FindNearest(what)
    elseif sub == "pos" or sub == "coords" then
        local pl = OM.Nav.UpdatePlayer()
        if pl then
            local zn = pl.zone and OM.LocName(pl.zone) or OM.LocName(pl.cont)
            self:Print(string.format("%s (%.0f, %.0f)", zn, pl.x, pl.z))
        else
            self:Print("Player position not available.")
        end
    elseif sub == "classic" or sub == "default" then
        self:OpenClassicZoneMap()
    elseif sub == "art" then
        local m = string.lower(OM.Trim(string.sub(args, 4)))
        if m == "terrain" or m == "ingame" then self:SetArtMode("terrain")
        elseif m == "holo" or m == "original" then self:SetArtMode("holo")
        elseif m == "blend" then self:SetArtMode("blend")
        else self:OnBtnArtMode() end
    elseif sub == "debug" then
        OM.Debug.Toggle()
    elseif sub == "qdebug" then
        if OM.QuestCatalog and OM.QuestCatalog.DumpDebug then
            OM.QuestCatalog.DumpDebug()
        end
        if OM.Quests and OM.Quests.Refresh then
            local qm = OM.Quests.Refresh(true)
            self:Print("  Live Quest/Objective markers: " .. tostring(qm and #qm or 0))
            if qm then
                for i = 1, math.min(#qm, 5) do
                    local m = qm[i]
                    self:Print(string.format("    [%d] %s @ (%.0f, %.0f) c=%s", i, tostring(m.title), m.x or 0, m.y or 0, tostring(m.cont)))
                end
            end
            if OM.Quests._debugLog then
                for i = 1, #OM.Quests._debugLog do
                    self:Print("    dbg: " .. OM.Quests._debugLog[i])
                end
            end
        end
    elseif sub == "bench" then
        self:OpenMap()
        OM.Debug.RunBench()
    elseif sub == "pins" then
        self:OpenMap()
        OM.Pins.OpenList()
    elseif sub == "progress" or sub == "collect" or sub == "lore" then
        self:OpenMap()
        if OM.Progress then OM.Progress.Toggle() end
    elseif sub == "clearcache" then
        if OM.Townsfolk then OM.Townsfolk.ClearCache() end
        self:Print("Townsfolk/Node cache cleared.")
    elseif sub == "news" then
        self:OpenMap()
        OM.News.Open()
    elseif sub == "about" or sub == "credits" or sub == "license" or sub == "licenses" then
        self:OpenMap()
        OM.News.OpenAbout()
    elseif sub == "report" then
        self:OpenMap()
        OM.Report.OpenReport()
    elseif sub == "clearwp" then
        OM.Nav.ClearWaypoint()
        self:SetStatusText("Waypoint cleared")
        self:Print("Waypoint cleared.")
    elseif sub == "share" then
        local pl = OM.Nav and OM.Nav.lastPlayerLoc or (OM.Nav and OM.Nav.UpdatePlayer and OM.Nav.UpdatePlayer())
        if pl then
            local zn = (pl.zone and OM.LocName(pl.zone)) or OM.LocName(pl.cont) or "Nexus"
            local msg = string.format("[WSMap] %s (%.0f, %.0f) -> /wsmap wp %d %.0f %.0f", zn, pl.x, pl.z, pl.cont.id, pl.x, pl.z)
            self:Print(msg)
            if OM.Report and OM.Report.ShowCode then
                OM.Report.ShowCode("Share Waypoint (Ctrl+C)", msg)
            end
        else
            self:Print("Player position not available.")
        end
    elseif sub == "wp" then
        local cid, wx, wz = string.match(args, "^wp%s+(%d+)%s+([-%d%.]+)%s+([-%d%.]+)")
        if cid and wx and wz then
            cid, wx, wz = tonumber(cid), tonumber(wx), tonumber(wz)
            local cx, cy = OM.Stitch.WorldToCanvas(cid, wx, wz)
            if cx and cy then
                OM.Nav.SetWaypoint(cx, cy, cid, wx, wz, string.format("Shared (%.0f, %.0f)", wx, wz))
                self:OpenMap()
                OM.WorldMap.GlideTo(cx, cy, 1.5)
            end
        else
            self:Print("Usage: /wsmap wp <contId> <x> <z>")
        end
    elseif sub == "export" then
        self:OpenMap()
        OM.Report.ShowCode("Export Pins (Ctrl+C)", OM.Pins.ExportCode())
    elseif sub == "import" then
        local payload = OM.Trim(string.sub(args, 7))
        local n = OM.Pins.ImportCode(payload)
        self:Print("Imported " .. tostring(n) .. " pin(s).")
    elseif sub == "lang" then
        local l = string.lower(OM.Trim(string.sub(args, 5)))
        if l == "de" or l == "en" or l == "auto" then
            OM.DB.lang = l
            OM.DetectLang()
            self:ApplyLocalizedLabels()
            OM.WorldMap.RequestRender()
            self:Print("Language set to: " .. OM._lang)
        end
    else
        self:Print("/wsmap [find | world | fog | progress | nearest <type> | debug | news | about | report | clearwp | export | import <code>]")
    end
end

-- Release & restore WildStar Action Combat / Mouselook cleanly while OpenMap is open
function Addon:ReleaseMouseLook()
    if not (OM.DB and OM.DB.releaseMouseLook) then return end
    pcall(function()
        if GameLib.IsMouseLockOn and GameLib.IsMouseLockOn() then
            OM._restoreMouseLock = true
            -- Firing ToggleMouseLock or calling deprecated SetMouseLock releases mouselook reliably
            if GameLib.SetMouseLock then
                GameLib.SetMouseLock(false)
            end
            if GameLib.SetMouseLockLite then
                GameLib.SetMouseLockLite(false)
            end
            Event_FireGenericEvent("MouseLockReleased")
        end
    end)
    -- Also clear any hold/explicit mouselook console var temporarily if present
    pcall(function()
        if Apollo.GetConsoleVariable and Apollo.SetConsoleVariable then
            local v = Apollo.GetConsoleVariable("camera.mouselock")
            if v and v ~= 0 then
                OM._savedMouseLockCVar = v
                Apollo.SetConsoleVariable("camera.mouselock", 0)
            end
        end
    end)
end

function Addon:RestoreMouseLook()
    if OM._savedMouseLockCVar ~= nil then
        local v = OM._savedMouseLockCVar
        OM._savedMouseLockCVar = nil
        pcall(function()
            if Apollo.SetConsoleVariable then
                Apollo.SetConsoleVariable("camera.mouselock", v)
            end
        end)
    end
    if OM._restoreMouseLock then
        OM._restoreMouseLock = false
        pcall(function()
            if GameLib.SetMouseLock then
                GameLib.SetMouseLock(true)
            end
        end)
    end
end

function Addon:OnZoneChangedPriority()
    if not self.wndMain or not self.wndMain:IsShown() then return end
    if OM.Dungeons then
        OM.Dungeons.browsingWorldFromInterior = false
        local interior = OM.Dungeons.DetectCurrentInterior()
        if interior then
            OM.Dungeons._Open(interior.id, interior.folder, interior.title, interior.sub, true, nil)
        else
            if OM.Dungeons.active then
                OM.Dungeons.Close(false)
            end
            if OM.WorldMap and OM.WorldMap.FocusCaveIfInside then
                OM.WorldMap.FocusCaveIfInside(false)
            end
        end
    end
end

function Addon:OpenMap()
    if not self.wndMain then return end
    self:ReleaseMouseLook()
    -- Invoke() (with InterruptControl="1") natively tells WildStar's input stack to release mouselook!
    if self.wndMain.Invoke then
        self.wndMain:Invoke()
    else
        self.wndMain:Show(true)
    end
    self.wndMain:ToFront()
    -- Enable NextFrame & PollTimer ONLY while OpenMap is visible (0 idle CPU!)
    if not self._nextFrameActive then
        Apollo.RegisterEventHandler("NextFrame", "OnNextFrame", self)
        self._nextFrameActive = true
        self.lastFrameTime = os.clock() or 0
    end
    if self.tPollTimer then self.tPollTimer:Start() end
    OM.Nav.UpdatePlayer()
    if OM.Nav and OM.Nav.TriggerPing then
        OM.Nav.TriggerPing(1.8)
    end
    OM.Quests.Refresh(true)
    OM.WorldMap.UpdateViewportSize()

    -- Keep right-edge rail & chrome ALWAYS cleanly above MapCanvas & InteriorOverlay!
    local rail = self.wndMain:FindChild("EdgeRail")
    if rail then rail:ToFront() end
    local bpBack = self.wndMain:FindChild("BtnProgressBack")
    if bpBack then bpBack:ToFront() end
    local bp = self.wndMain:FindChild("BtnProgress")
    if bp then bp:ToFront() end
    if OM.Nav and OM.Nav.UpdateClearWPButton then
        OM.Nav.UpdateClearWPButton()
    end

    -- Priority: if player is inside a dungeon, raid, adventure, shiphand, cave, or subzone,
    -- show that interior / area map FIRST (matching original OpenMap)!
    local interior = OM.Dungeons and OM.Dungeons.DetectCurrentInterior()
    if interior and (OM.DB.autoInterior ~= false) and not OM.Dungeons.browsingWorldFromInterior then
        OM.Dungeons._Open(interior.id, interior.folder, interior.title, interior.sub, true, nil)
        return
    end

    -- Entering a seamless Planet Nexus cave? Automatically reveal and zoom right onto it!
    if OM.WorldMap and OM.WorldMap.FocusCaveIfInside and OM.WorldMap.FocusCaveIfInside(true) then
        return
    end

    if OM.DB.reopenMode == "player" then
        OM.Nav.FindMe(true)
    elseif OM.DB.reopenMode == "world" then
        OM.Nav.ResetWorldView(true)
    end
    OM.WorldMap.RequestRender()
end

function Addon:CloseMap()
    if not self.wndMain then return end
    OM.Win.SaveGeometry(self.wndMain)
    if OM.Dungeons then
        -- Next open inside a dungeon/interior prioritizes that interior map again
        OM.Dungeons.browsingWorldFromInterior = false
    end
    if self.wndMain.Close then
        self.wndMain:Close()
    else
        self.wndMain:Show(false)
    end
    -- Detach NextFrame & stop PollTimer immediately when closed (0 idle calls!)
    if self._nextFrameActive then
        pcall(function() Apollo.RemoveEventHandler("NextFrame", self) end)
        self._nextFrameActive = false
    end
    if self.tPollTimer then self.tPollTimer:Stop() end
    self:RestoreMouseLook()
end

function Addon:ToggleMap()
    if not self.wndMain then return end
    if self.wndMain:IsShown() then
        self:CloseMap()
    else
        self:OpenMap()
    end
end

-- Per-frame & poll timers
function Addon:OnNextFrame()
    if not self.wndMain or not self.wndMain:IsShown() then return end
    local now = os.clock() or 0
    local dt = math.min(0.1, math.max(0.001, now - (self.lastFrameTime or now)))
    self.lastFrameTime = now
    OM.WorldMap.Tick(dt)
end

function Addon:OnPollTimer()
    if not self.wndMain or not self.wndMain:IsShown() then return end
    -- Keep mouselook released if anything tried to re-lock while OpenMap is active
    if OM.DB and OM.DB.releaseMouseLook then
        pcall(function()
            if GameLib.IsMouseLockOn and GameLib.IsMouseLockOn() and GameLib.SetMouseLock then
                GameLib.SetMouseLock(false)
            end
        end)
    end
    local old = OM.Nav.lastPlayerLoc
    local cur = OM.Nav.UpdatePlayer()
    -- Live-sync Planet Nexus cave state & position when walking into or out of any cave!
    if OM.WorldMap and OM.WorldMap.GetCurrentCaveZone then
        local curCave = OM.WorldMap.GetCurrentCaveZone()
        local curCaveId = curCave and curCave.id or nil
        if curCaveId ~= OM.WorldMap.activeCaveId then
            if curCaveId then
                OM.WorldMap.FocusCaveIfInside(false)
            else
                OM.WorldMap.activeCaveId = nil
                OM.WorldMap.RequestRender()
            end
        end
    end
    if cur and (not old or math.abs(cur.x - old.x) > 0.5 or math.abs(cur.z - old.z) > 0.5 or math.abs((cur.heading or 0) - (old.heading or 0)) > 0.03) then
        if OM.DB and OM.DB.followPlayer and not (OM.WorldMap and OM.WorldMap.dragging) then
            OM.WorldMap.SetView(cur.cx, cur.cy, OM.WorldMap.view.zoom)
        else
            -- Player moved/turned: ONLY redraw the lightweight OverlayLayer (player arrow), NOT the whole map!
            OM.WorldMap.RequestOverlay()
        end
    end
    if OM.DB.showQuests then
        OM.Quests.Refresh(false)
    end
    if OM.DB.showFriends then
        OM.Friends.Tick()
    end
end

-----------------------------------------------------------------------------------------------
-- Window & Canvas Input Handlers
-----------------------------------------------------------------------------------------------

function Addon:OnCloseBtn()
    OM.Win.SaveGeometry(self.wndMain)
    if OM.Dungeons then
        OM.Dungeons.browsingWorldFromInterior = false
    end
    if self.wndMain and self.wndMain:IsShown() then
        if self.wndMain.Close then self.wndMain:Close() else self.wndMain:Show(false) end
    end
    if self._nextFrameActive then
        pcall(function() Apollo.RemoveEventHandler("NextFrame", self) end)
        self._nextFrameActive = false
    end
    if self.tPollTimer then self.tPollTimer:Stop() end
    self:RestoreMouseLook()
end

function Addon:OnWindowMoveEnd()
    OM.Win.SaveGeometry(self.wndMain)
end

function Addon:OnWindowResize()
    OM.Win.SaveGeometry(self.wndMain)
    OM.WorldMap.UpdateViewportSize()
    OM.WorldMap.RequestRender()
end

function Addon:OnCanvasMouseWheel(wndHandler, wndControl, nLastRelativeX, nLastRelativeY, fScrollAmount, bConsumeMouseWheel)
    if not self.wndMain or not self.wndMain:IsShown() then return false end
    -- If interior ZoneMapWindow is open, let Carbine's ZoneMapWindow handle its own zoom
    if OM.Dungeons and OM.Dungeons.active then return false end

    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end

    -- Always resolve cursor position directly inside MapCanvas so child buttons/layers zoom accurately
    local sx, sy = nLastRelativeX or 0, nLastRelativeY or 0
    if self.wndCanvas and self.wndCanvas.GetMouse then
        local pt = self.wndCanvas:GetMouse()
        if pt and pt.x and pt.y then
            sx = pt.x
            sy = pt.y
        end
    end
    local vw = OM.WorldMap.view.vw or 1100
    local vh = OM.WorldMap.view.vh or 650
    if sx < 0 or sy < 0 or sx > vw or sy > vh then
        sx = vw * 0.5
        sy = vh * 0.5
    end

    local factor = (delta > 0) and 1.28 or (1.0 / 1.28)
    OM.WorldMap.ZoomAtScreenPoint(sx, sy, factor)
    OM.WorldMap.UpdateCoords(sx, sy)

    pcall(function()
        if Sound and Sound.Play then
            Sound.Play(delta > 0 and Sound.PlayUI14ZoomInPhysical or Sound.PlayUI15ZoomOutPhysical)
        end
    end)
    return true
end

function Addon:OnCanvasMouseButtonDown(wndHandler, wndControl, eMouseButton, nLastRelativeX, nLastRelativeY, bDoubleClick)
    if wndHandler ~= wndControl then return false end
    local WM = OM.WorldMap

    -- Close search popup on canvas click
    if self.wndSearchResults and self.wndSearchResults:IsShown() then
        self.wndSearchResults:Show(false)
    end

    -- Middle click = Find Me
    if eMouseButton == GameLib.CodeEnumInputMouse.Middle then
        OM.Nav.FindMe()
        return true
    end

    -- Right click:
    --   1) Direct right-click on active waypoint crosshair or edge arrow -> clear waypoint!
    --   2) Shift+Right-Click -> set (or toggle off) quick GPS waypoint
    --   3) Plain Right-Click -> zoom out
    if eMouseButton == GameLib.CodeEnumInputMouse.Right then
        local wp = OM.CharDB and OM.CharDB.waypoint
        if wp and wp.cx and wp.cy and not (Apollo.IsShiftKeyDown and Apollo.IsShiftKeyDown()) then
            local wx, wy = OM.Stitch.CanvasToScreen(wp.cx, wp.cy, WM.view)
            local vw, vh = WM.view.vw or 1100, WM.view.vh or 650
            local tx, ty = wx, wy
            if wx < 0 or wx > vw or wy < 0 or wy > vh then
                local m = 26
                tx = OM.Clamp(wx, m, vw - m)
                ty = OM.Clamp(wy, m, vh - m)
            end
            local dx = (nLastRelativeX or 0) - tx
            local dy = (nLastRelativeY or 0) - ty
            if (dx * dx + dy * dy) <= (24 * 24) then
                OM.Nav.ClearWaypoint()
                self:SetStatusText("Waypoint cleared")
                return true
            end
        end
        if Apollo.IsShiftKeyDown and Apollo.IsShiftKeyDown() then
            local cx, cy = OM.Stitch.ScreenToCanvas(nLastRelativeX, nLastRelativeY, WM.view)
            local cont, wx, wz, z = OM.Stitch.CanvasToWorld(cx, cy)
            local lbl = z and OM.LocName(z) or (cont and OM.LocName(cont) or "Waypoint")
            OM.Nav.ToggleWaypoint(cx, cy, cont and cont.id or 0, wx or 0, wz or 0, lbl)
            return true
        end
        WM.ZoomAtScreenPoint(nLastRelativeX, nLastRelativeY, 1.0 / 1.65)
        return true
    end

    -- Left click
    if eMouseButton == GameLib.CodeEnumInputMouse.Left then
        -- Ctrl+Click = drop a new Map Pin right here!
        if Apollo.IsControlKeyDown and Apollo.IsControlKeyDown() then
            local cx, cy = OM.Stitch.ScreenToCanvas(nLastRelativeX, nLastRelativeY, WM.view)
            local cont, wx, wz, z = OM.Stitch.CanvasToWorld(cx, cy)
            local note = z and OM.LocName(z) or (cont and OM.LocName(cont) or "Map Pin")
            local pin = OM.Pins.Add(cx, cy, cont and cont.id or 0, wx or 0, wz or 0, note, "ff3be0ff")
            if pin then OM.Pins.OpenEditor(pin) end
            return true
        end

        -- Double-click = zoom in toward cursor
        if bDoubleClick then
            WM.ZoomAtScreenPoint(nLastRelativeX, nLastRelativeY, 1.75)
            return true
        end

        -- Start panning
        WM.dragging = true
        WM.dragMoved = false
        WM.dragStartX = nLastRelativeX
        WM.dragStartY = nLastRelativeY
        WM.dragStartCx = WM.view.cx
        WM.dragStartCy = WM.view.cy
        WM.glide = nil
        return true
    end
    return false
end

function Addon:OnCanvasMouseMove(wndHandler, wndControl, nLastRelativeX, nLastRelativeY)
    local WM = OM.WorldMap
    if WM.dragging then
        local dx = nLastRelativeX - WM.dragStartX
        local dy = nLastRelativeY - WM.dragStartY
        if math.abs(dx) > 2 or math.abs(dy) > 2 then
            WM.dragMoved = true
            if OM.DB and OM.DB.followPlayer then
                OM.DB.followPlayer = false
                self:SetStatusText("Follow Player: OFF")
            end
        end
        WM.view.cx = WM.dragStartCx - dx / WM.view.zoom
        WM.view.cy = WM.dragStartCy - dy / WM.view.zoom
        WM.ClampView()
        WM.RequestRender()
    end
    local now = os.clock() or 0
    if (now - (self._lastMoveCoordsTs or 0)) >= 0.04 then
        self._lastMoveCoordsTs = now
        local prevZoneId = WM.lastCursorWorld and WM.lastCursorWorld.zone and WM.lastCursorWorld.zone.id or nil
        WM.UpdateCoords(nLastRelativeX, nLastRelativeY)
        if OM.DB and OM.DB.hoverHighlight then
            local curZoneId = WM.lastCursorWorld and WM.lastCursorWorld.zone and WM.lastCursorWorld.zone.id or nil
            if curZoneId ~= prevZoneId then
                WM.RequestOverlay()
            end
        end
    end
    return false
end

function Addon:OnCanvasMouseButtonUp(wndHandler, wndControl, eMouseButton, nLastRelativeX, nLastRelativeY)
    local WM = OM.WorldMap
    if WM.dragging then
        WM.dragging = false
        OM.DB.lastCx = WM.view.cx
        OM.DB.lastCy = WM.view.cy
        OM.DB.lastZoom = WM.view.zoom
    end
    return false
end

-- Marker click handler (Dungeons, Transports, Taxis, Quests, Pins, Townsfolk)
function Addon:OnMarkerClick(wndHandler, wndControl, eMouseButton)
    local data = wndControl and wndControl:GetData()
    if not data then return end
    if data.kind == "instance" then
        OM.Dungeons.OpenInstance(data.item)
    elseif data.kind == "transport" then
        if OM.Routes then OM.Routes.JumpToEndpoint(data.item, data.isOrigin) end
    elseif data.kind == "taxi" then
        OM.Flights.OnNodeClick(data.item)
    elseif data.kind == "pin" then
        OM.Pins.OpenEditor(data.item)
    elseif data.kind == "quest" then
        OM.Nav.ToggleWaypoint(data.item.cx, data.item.cy, data.item.cont, data.item.x, data.item.y, data.item.title)
    elseif data.kind == "townsfolk" then
        local tf = data.item
        local cx, cy = OM.Stitch.WorldToCanvas(tf.cont, tf.x, tf.y)
        if cx then OM.Nav.ToggleWaypoint(cx, cy, tf.cont, tf.x, tf.y, tf.name or tf.cat) end
    elseif data.kind == "worldmarker" then
        local m = data.item
        local cx, cy = OM.Stitch.WorldToCanvas(m[2], m[3], m[4])
        if cx then OM.Nav.ToggleWaypoint(cx, cy, m[2], m[3], m[4], data.name or m[6]) end
    elseif data.kind == "submodule" then
        if OM.Modules then OM.Modules.HandleClick(data.modId, data.item) end
    end
end

-- Direct Right-Click on a marker (deletes pin or clears taxi route immediately!)
function Addon:OnMarkerMouseDown(wndHandler, wndControl, eMouseButton)
    if eMouseButton ~= GameLib.CodeEnumInputMouse.Right then return false end
    local data = wndControl and wndControl:GetData()
    if not data then return false end
    if data.kind == "pin" and data.item then
        OM.Pins.Remove(data.item.id)
        return true
    elseif data.kind == "taxi" and OM.Flights then
        OM.Flights.ClearRoute()
        self:SetStatusText("")
        return true
    end
    return false
end

-- Double-click TopBar toggles Fullscreen/Maximize
function Addon:OnTopBarMouseDown(wndHandler, wndControl, eMouseButton, x, y, bDoubleClick)
    if wndHandler == wndControl and bDoubleClick and eMouseButton == GameLib.CodeEnumInputMouse.Left then
        OM.Win.ToggleMaximize(self.wndMain)
        return true
    end
    return false
end

function Addon:OnPinListClose()
    if self.wndPinList then self.wndPinList:Show(false) end
end

-- Toolbar buttons
function Addon:UpdateArtButton()
    local btn = self.wndMain and self.wndMain:FindChild("BtnArtMode")
    if not btn then return end
    local mode = (OM.DB and OM.DB.artMode) or "terrain"
    if mode == "holo" then
        btn:SetText(OM.L("ART_HOLO"))
    elseif mode == "blend" then
        btn:SetText(OM.L("ART_BLEND"))
    else
        btn:SetText(OM.L("ART_TERRAIN"))
    end
end

function Addon:SetArtMode(mode)
    if not OM.DB then return end
    OM.DB.artMode = mode
    self:UpdateArtButton()
    OM.WorldMap.RequestRender()
    if OM.Panel and OM.Panel.isOpen and OM.Panel.activeTab == "look" then
        OM.Panel.BuildTab("look")
    end
end

function Addon:OnBtnArtMode()
    local mode = (OM.DB and OM.DB.artMode) or "terrain"
    if mode == "terrain" then
        self:SetArtMode("holo")
    elseif mode == "holo" then
        self:SetArtMode("blend")
    else
        self:SetArtMode("terrain")
    end
end

function Addon:OnBtnMenu() OM.Panel.Toggle() end
function Addon:OnBtnDropPin()
    local WM = OM.WorldMap
    local cx, cy = WM.view.cx, WM.view.cy
    local cont, wx, wz, z = OM.Stitch.CanvasToWorld(cx, cy)
    local note = z and OM.LocName(z) or "Map Pin"
    local pin = OM.Pins.Add(cx, cy, cont and cont.id or 0, wx or 0, wz or 0, note, "ff3be0ff")
    if pin then OM.Pins.OpenEditor(pin) end
end
function Addon:OnBtnFullscreen() OM.Win.ToggleMaximize(self.wndMain) end
function Addon:OnBtnBackWorld() OM.Dungeons.Close(true) end
-- Interior direct 2048x2048 viewer input handlers (smooth zoom, pan, right-click back!)
function Addon:OnInteriorWheel(wndHandler, wndControl, x, y, fScrollAmount)
    if not (OM.Dungeons and OM.Dungeons.active) then return false end
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local factor = (delta > 0) and 1.25 or (1.0 / 1.25)
    OM.Dungeons.zoom = OM.Clamp(OM.Dungeons.zoom * factor, 0.5, 28.0)
    OM.Dungeons.Render()
    return true
end

function Addon:OnInteriorCanvasDown(wndHandler, wndControl, eMouseButton, x, y)
    if eMouseButton == GameLib.CodeEnumInputMouse.Right then
        OM.Dungeons.Close(true)
        return true
    elseif eMouseButton == GameLib.CodeEnumInputMouse.Left then
        OM.Dungeons.dragging = true
        OM.Dungeons.dragStartX = x
        OM.Dungeons.dragStartY = y
        OM.Dungeons.dragStartPanX = OM.Dungeons.panX
        OM.Dungeons.dragStartPanY = OM.Dungeons.panY
        return true
    end
    return false
end

function Addon:OnInteriorCanvasMove(wndHandler, wndControl, x, y)
    if OM.Dungeons and OM.Dungeons.dragging then
        OM.Dungeons.panX = OM.Dungeons.dragStartPanX + (x - OM.Dungeons.dragStartX)
        OM.Dungeons.panY = OM.Dungeons.dragStartPanY + (y - OM.Dungeons.dragStartY)
        OM.Dungeons.Render()
    end
    return false
end

function Addon:OnInteriorCanvasUp(wndHandler, wndControl, eMouseButton, x, y)
    if OM.Dungeons then
        local moved = math.abs((x or 0) - (OM.Dungeons.dragStartX or 0)) + math.abs((y or 0) - (OM.Dungeons.dragStartY or 0))
        local wasDrag = OM.Dungeons.dragging
        OM.Dungeons.dragging = false
        if wasDrag and moved < 8 and OM.Dungeons._bossHits and OM.BossLoot then
            for i = 1, #OM.Dungeons._bossHits do
                local bh = OM.Dungeons._bossHits[i]
                local dx, dy = (x or 0) - bh.x, (y or 0) - bh.y
                if (dx * dx + dy * dy) <= (bh.r * bh.r) then
                    OM.BossLoot.OpenBoss(bh.inst, bh.bid)
                    return true
                end
            end
        end
    end
    return false
end

function Addon:OnBtnZoomIn()
    if OM.Dungeons and OM.Dungeons.active then
        OM.Dungeons.zoom = OM.Clamp(OM.Dungeons.zoom * 1.3, 0.5, 28.0)
        OM.Dungeons.Render()
        return
    end
    OM.WorldMap.ZoomAtScreenPoint(OM.WorldMap.view.vw * 0.5, OM.WorldMap.view.vh * 0.5, 1.35)
end
function Addon:OnBtnZoomOut()
    if OM.Dungeons and OM.Dungeons.active then
        OM.Dungeons.zoom = OM.Clamp(OM.Dungeons.zoom / 1.3, 0.5, 28.0)
        OM.Dungeons.Render()
        return
    end
    OM.WorldMap.ZoomAtScreenPoint(OM.WorldMap.view.vw * 0.5, OM.WorldMap.view.vh * 0.5, 1.0 / 1.35)
end
function Addon:OnBtnWorldReset()
    if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
    OM.Nav.ResetWorldView()
end
function Addon:OnBtnFindMe()
    if OM.Dungeons and OM.Dungeons.active then
        local cur = OM.Dungeons.DetectCurrentInterior()
        if cur and cur.id == OM.Dungeons.currentZoneId then
            local zm = self.wndInteriorOverlay and self.wndInteriorOverlay:FindChild("InteriorZoneMap")
            if zm and zm.CenterOnPlayer then pcall(function() zm:CenterOnPlayer() end) end
            return
        end
        OM.Dungeons.Close(true)
    end
    OM.Nav.FindMe()
end

-- Interior right-click = back to Planet Nexus
function Addon:OnInteriorMouseDown(wndHandler, wndControl, eMouseButton)
    if eMouseButton == GameLib.CodeEnumInputMouse.Right then
        OM.Dungeons.Close(true)
        return true
    end
    return false
end

-- Menu drawer handlers
function Addon:OnMenuTab(wndHandler, wndControl)
    local tab = wndControl and wndControl:GetData() or wndControl:GetName()
    if tab == "TabMap" then tab = "map"
    elseif tab == "TabLook" then tab = "look"
    elseif tab == "TabMore" then tab = "more" end
    OM.Panel.SetTab(tab)
end

function Addon:OnMenuCheck(wndHandler, wndControl)
    local key = wndControl and wndControl:GetData()
    if not key or not OM.DB then return end
    if type(key) == "string" and string.sub(key, 1, 4) == "mod_" then
        local modId = string.sub(key, 5)
        if OM.Modules then OM.Modules.SetEnabled(modId, wndControl:IsChecked()) end
        OM.WorldMap.RequestRender()
        return
    end
    if key == "fogOfWar" then
        OM.DB.fogOfWar = wndControl:IsChecked()
        self:SetStatusText(OM.L(OM.DB.fogOfWar and "FOG_ON" or "FOG_OFF"))
        OM.Panel.SyncRailStates()
        OM.WorldMap.RequestRender()
        return
    end
    OM.DB[key] = wndControl:IsChecked()
    if key == "interceptZoneMap" then
        self:InstallZoneMapOverride()
    end
    OM.Panel.SyncRailStates()
    OM.WorldMap.RequestRender()
    OM.WorldMap.UpdateCoords()
end

function Addon:OnSubWinClose()
    if self.wndSettingsSub then self.wndSettingsSub:Show(false) end
end

function Addon:OnSubWinTabClick(wndHandler, wndControl)
    if not wndControl then return end
    local nm = wndControl:GetName() or ""
    local tab = string.match(nm, "^SubTab_(.+)$")
    if tab and OM.Panel and OM.Panel.OpenSubMenu then
        OM.Panel.OpenSubMenu(tab)
    end
end

-- Explicit mouse-wheel scrolling handler for SettingsSubWindow columns (prevents map zoom bleed!)
function Addon:OnSubColWheel(wndHandler, wndControl, x, y, fScrollAmount)
    if not wndControl then return false end
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local target = wndControl
    local nm = wndControl:GetName()
    if nm ~= "SubColLeft" and nm ~= "SubColRight" then
        local p = wndControl:GetParent()
        while p do
            local pn = p:GetName()
            if pn == "SubColLeft" or pn == "SubColRight" then
                target = p
                break
            end
            p = p:GetParent()
        end
    end
    local pos = target:GetVScrollPos() or 0
    local maxPos = target:GetVScrollRange() or 0
    target:SetVScrollPos(OM.Clamp(pos - delta * 52, 0, maxPos))
    return true
end

function Addon:OnSubStarToggle(wndHandler, wndControl)
    local key = wndControl and wndControl:GetData()
    if not key then return end
    local on = OM.Panel.ToggleFavorite(key)
    wndControl:SetTextColor(OM.ColorFromHex(on and "ffffd166" or "ff6c8aa0"))
end

function Addon:OnSubMenuFooterClick(wndHandler, wndControl)
    local mode = wndControl and wndControl:GetData()
    if mode == "back_quick" then
        OM.Panel.BackToQuick()
    else
        OM.Panel.OpenSubMenu(OM.Panel.activeTab or "map")
    end
end

-- Right-edge vertical Icon-Rail handlers (matching the WoW OpenMap screenshot!)
function Addon:OnRailToggle() OM.Panel.ToggleRail() end
function Addon:OnRailAction(wndHandler, wndControl)
    local nm = wndControl and wndControl:GetName()
    if nm == "RailBtnWorld" then
        self:OnBtnWorldReset()
    elseif nm == "RailBtnFindMe" then
        self:OnBtnFindMe()
    elseif nm == "RailBtnPin" then
        self:OnBtnDropPin()
    elseif nm == "RailBtnFog" then
        OM.DB.fogOfWar = wndControl:IsChecked() and true or false
        self:SetStatusText(OM.L(OM.DB.fogOfWar and "FOG_ON" or "FOG_OFF"))
        OM.WorldMap.RequestRender()
    elseif nm == "RailBtnCaves" then
        OM.DB.showCaveOverlays = wndControl:IsChecked() and true or false
        self:SetStatusText(OM.DB.showCaveOverlays and "Cave/Interior Map Displays: ON" or "Cave/Interior Map Displays: OFF (auto when inside)")
        OM.WorldMap.RequestRender()
    elseif nm == "RailBtnMenu" then
        OM.Panel.Toggle()
    end
    OM.Panel.SyncRailStates()
    if OM.Panel.isOpen then
        if OM.Panel.subOpen then OM.Panel.BuildTab(OM.Panel.activeTab) else OM.Panel.BuildQuickMenu() end
    end
end

function Addon:OnMenuSlider(wndHandler, wndControl, fNewValue, fOldValue)
    local data = wndControl and wndControl:GetData()
    if not data or not data.key or not OM.DB then return end
    local val = tonumber(fNewValue) or 0
    OM.DB[data.key] = val
    if data.labelWnd and data.meta then
        data.labelWnd:SetText(OM.L(data.meta.label) .. ": " .. string.format(data.meta.fmt, val * data.meta.mult))
    end
    if data.key == "maxZoom" then
        OM.WorldMap.ClampView()
    end
    OM.WorldMap.RequestRender()
end

function Addon:OnMenuAction(wndHandler, wndControl)
    local id = wndControl and wndControl:GetData()
    if not id or id == "" then return end
    if type(id) == "string" and string.sub(id, 1, 6) == "floor_" then
        local fid = tonumber(string.sub(id, 7))
        if fid and OM.Dungeons and OM.Dungeons.active then
            OM.Dungeons.SwitchFloor(fid)
        end
        return
    end
    if id == "resetview" then OM.Nav.ResetWorldView()
    elseif id == "art_terrain" then self:SetArtMode("terrain")
    elseif id == "art_holo" then self:SetArtMode("holo")
    elseif id == "art_blend" then self:SetArtMode("blend")
    elseif id == "classic" then self:OpenClassicZoneMap()
    elseif id == "pins_list" then OM.Pins.OpenList()
    elseif id == "clear_cache" then
        if OM.Townsfolk then OM.Townsfolk.ClearCache() end
        self:Print("Service/Node cache cleared.")
    elseif id == "cycle_reopen" then
        local order = { remember = "player", player = "world", world = "remember" }
        OM.DB.reopenMode = order[OM.DB.reopenMode or "remember"] or "remember"
        if self.wndSettingsSub and self.wndSettingsSub:IsShown() then
            OM.Panel.OpenSubMenu(OM.Panel.subWinTab or "settings")
        else
            OM.Panel.BuildTab("more")
        end
    elseif id == "cycle_unexp" then
        local order = { show = "dim", dim = "hide", hide = "show" }
        OM.DB.unexplored = order[OM.DB.unexplored or "show"] or "show"
        if self.wndSettingsSub and self.wndSettingsSub:IsShown() then
            OM.Panel.OpenSubMenu(OM.Panel.subWinTab or "settings")
        else
            OM.Panel.BuildTab("more")
        end
        OM.Panel.SyncRailStates()
        OM.WorldMap.RequestRender()
    elseif id == "cycle_unexp_quick" then
        local order = { show = "dim", dim = "hide", hide = "show" }
        OM.DB.unexplored = order[OM.DB.unexplored or "show"] or "show"
        OM.Panel.BuildQuickMenu()
        OM.Panel.SyncRailStates()
        OM.WorldMap.RequestRender()
    elseif id == "cycle_lang" then
        local order = { auto = "de", de = "en", en = "auto" }
        OM.DB.lang = order[OM.DB.lang or "auto"] or "auto"
        OM.DetectLang()
        self:ApplyLocalizedLabels()
        if self.wndSettingsSub and self.wndSettingsSub:IsShown() then
            OM.Panel.OpenSubMenu(OM.Panel.subWinTab or "settings")
        else
            OM.Panel.BuildTab("more")
        end
        OM.WorldMap.RequestRender()
    elseif id == "reset_opts" then
        local keepPins = OM.DB.pins
        OM.DB = OM.CopyTable(OM.DefaultSettings)
        OM.DB.pins = keepPins or {}
        OM.DetectLang()
        self:ApplyLocalizedLabels()
        if self.wndSettingsSub and self.wndSettingsSub:IsShown() then
            OM.Panel.OpenSubMenu(OM.Panel.subWinTab or "nodes")
        else
            OM.Panel.BuildTab(OM.Panel.activeTab)
        end
        OM.WorldMap.RequestRender()
        self:Print("Settings reset (pins kept).")
    elseif id == "clearwp" then OM.Nav.ClearWaypoint()
    elseif id == "export" then OM.Report.ShowCode("Export Pins (Ctrl+C)", OM.Pins.ExportCode())
    elseif id == "report" then OM.Report.OpenReport()
    elseif id == "news" then OM.News.Open()
    elseif id == "about" then OM.News.OpenAbout()
    end
end

-- Search box handlers
function Addon:OnSearchChanged(wndHandler, wndControl, strText)
    OM.Panel.UpdateSearch(strText)
end

function Addon:OnSearchResultClick(wndHandler, wndControl)
    local idx = wndControl and wndControl:GetData()
    if type(idx) == "string" and string.sub(idx, 1, 8) == "pinjump_" then
        local pIdx = tonumber(string.sub(idx, 9))
        local pin = pIdx and OM.DB and OM.DB.pins and OM.DB.pins[pIdx]
        if pin then
            if self.wndPinList then self.wndPinList:Show(false) end
            if OM.Dungeons and OM.Dungeons.active then OM.Dungeons.Close(true) end
            OM.WorldMap.GlideTo(pin.cx, pin.cy, 1.35)
            OM.Pins.OpenEditor(pin)
        end
        return
    end
    local r = idx and OM.Panel.searchResults[idx]
    if self.wndSearchResults then self.wndSearchResults:Show(false) end
    if r and r.onPick then r.onPick() end
end

-- Pin editor handlers
function Addon:OnPinSave() OM.Pins.SaveEditor() end
function Addon:OnPinDelete()
    if OM.Pins.selected then OM.Pins.Remove(OM.Pins.selected.id) end
    if self.wndPinEditor then self.wndPinEditor:Show(false) end
end
function Addon:OnPinFollow() OM.Pins.FollowSelected() end
function Addon:OnPinShare() OM.Pins.ShareSelected() end
function Addon:OnPinClose() if self.wndPinEditor then self.wndPinEditor:Show(false) end end
function Addon:OnPinColor(wndHandler, wndControl)
    local nm = wndControl and wndControl:GetName()
    local map = {
        PinColCyan = "ff3be0ff", PinColGold = "ffffd166", PinColRed = "ffff5c6c",
        PinColGreen = "ff52ff9b", PinColPurple = "ffc792ff", PinColWhite = "ffffffff",
    }
    if map[nm] then OM.Pins.SetEditorColor(map[nm]) end
end

-- Modal close buttons
function Addon:OnCodeClose() if self.wndCodeBox then self.wndCodeBox:Show(false) end end
function Addon:OnNewsClose() if self.wndNews then self.wndNews:Show(false) end end

-- Collectibles & Zone Progress drawer handlers
function Addon:OnBtnClearWP()
    if OM.Nav then
        OM.Nav.ClearWaypoint()
        self:SetStatusText("Waypoint cleared")
    end
end
function Addon:OnBtnProgress()
    if OM.Progress then OM.Progress.Toggle() end
end
function Addon:OnProgressClose()
    if OM.Progress then OM.Progress.Close() end
end
function Addon:OnProgressTab(wndHandler, wndControl)
    local nm = wndControl and wndControl:GetName() or ""
    if string.sub(nm, 1, 5) == "PTab_" and OM.Progress then
        OM.Progress.SetTab(string.sub(nm, 6))
    end
end
function Addon:OnProgressCardClick(wndHandler, wndControl)
    local d = wndControl and wndControl:GetData()
    if not d or not OM.Progress then return end
    if type(d) == "table" then
        OM.Progress.SelectZone(d.zoneId, d.cat)
    else
        OM.Progress.SelectZone(d)
    end
end
function Addon:OnProgressBack()
    if OM.Progress then OM.Progress.BackToGrid() end
end
function Addon:OnProgressCurZone()
    if OM.Progress then OM.Progress.OpenCurrentZone() end
end
function Addon:OnProgressOpenMap()
    if OM.Progress then OM.Progress.OpenSelectedZoneMap() end
end
function Addon:OnProgressCatSelect(wndHandler, wndControl)
    local cat = wndControl and wndControl:GetData()
    if cat and OM.Progress then OM.Progress.SelectCategory(cat) end
end
function Addon:OnProgressItemClick(wndHandler, wndControl)
    local idx = wndControl and wndControl:GetData()
    if idx and OM.Progress then OM.Progress.OnItemClick(idx) end
end
function Addon:OnProgressGridWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndProgress and self.wndProgress:FindChild("ProgressGridPane")
    if not body or not body:IsShown() then return true end
    body:SetVScrollPos(OM.Clamp((body:GetVScrollPos() or 0) - delta * 64, 0, body:GetVScrollRange() or 0))
    return true
end
function Addon:OnProgressCatWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndProgress and self.wndProgress:FindChild("ProgressCatList")
    if not body then return true end
    body:SetVScrollPos(OM.Clamp((body:GetVScrollPos() or 0) - delta * 52, 0, body:GetVScrollRange() or 0))
    return true
end
function Addon:OnProgressItemWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndProgress and self.wndProgress:FindChild("ProgressItemList")
    if not body then return true end
    body:SetVScrollPos(OM.Clamp((body:GetVScrollPos() or 0) - delta * 52, 0, body:GetVScrollRange() or 0))
    return true
end
function Addon:OnProgressScopeToggle()
    if OM.Progress then OM.Progress.OpenCurrentZone() end
end
function Addon:OnProgressHideDoneToggle()
    if OM.Progress then OM.Progress.ToggleHideDone() end
end
function Addon:OnBtnInstances()
    if OM.BossLoot then OM.BossLoot.Toggle() end
end
function Addon:OnInstancesClose()
    if OM.BossLoot then OM.BossLoot.Close() end
end
function Addon:OnJournalTab(wndHandler, wndControl)
    local nm = wndControl and wndControl:GetName() or ""
    if string.sub(nm, 1, 5) == "JTab_" and OM.BossLoot then
        OM.BossLoot.SetTab(string.sub(nm, 6))
    end
end
function Addon:OnJournalMode(wndHandler, wndControl)
    local nm = wndControl and wndControl:GetName() or ""
    if string.sub(nm, 1, 6) == "JMode_" and OM.BossLoot then
        OM.BossLoot.SetMode(string.sub(nm, 7))
    end
end
function Addon:OnJournalCardClick(wndHandler, wndControl)
    local key = wndControl and wndControl:GetData()
    if key and OM.BossLoot then OM.BossLoot.SelectInstance(key) end
end
function Addon:OnJournalBack()
    if OM.BossLoot then OM.BossLoot.BackToGrid() end
end
function Addon:OnJournalBossClick(wndHandler, wndControl)
    local bid = wndControl and wndControl:GetData()
    if bid and OM.BossLoot then OM.BossLoot.SelectBoss(bid) end
end
function Addon:OnJournalLootClick(wndHandler, wndControl)
    local idx = wndControl and wndControl:GetData()
    if idx and OM.BossLoot then OM.BossLoot.OnLootClick(idx) end
end
function Addon:OnJournalLootTooltip(wndHandler, wndControl)
    local idx = wndControl and wndControl:GetData()
    if idx and OM.BossLoot then OM.BossLoot.ShowLootTooltip(wndControl, idx) end
end
function Addon:OnJournalOpenMap()
    if OM.BossLoot then OM.BossLoot.OpenSelectedMap() end
end
function Addon:OnJournalEntrance()
    if OM.BossLoot then OM.BossLoot.WaypointToEntrance() end
end
function Addon:OnJournalToggleKilled()
    if OM.BossLoot then OM.BossLoot.ToggleSelectedBossKilled() end
end
function Addon:OnJournalLocateBoss()
    if OM.BossLoot then OM.BossLoot.LocateSelectedBoss() end
end
function Addon:OnJournalBossWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndInstances and self.wndInstances:FindChild("JournalBossList")
    if not body then return true end
    body:SetVScrollPos(OM.Clamp((body:GetVScrollPos() or 0) - delta * 52, 0, body:GetVScrollRange() or 0))
    return true
end
function Addon:OnJournalLootWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndInstances and self.wndInstances:FindChild("JournalLootList")
    if not body then return true end
    body:SetVScrollPos(OM.Clamp((body:GetVScrollPos() or 0) - delta * 52, 0, body:GetVScrollRange() or 0))
    return true
end
function Addon:OnInstancesWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndInstances and self.wndInstances:FindChild("JournalGridPane")
    if not body or not body:IsShown() then return true end
    local pos = body:GetVScrollPos() or 0
    local maxPos = body:GetVScrollRange() or 0
    body:SetVScrollPos(OM.Clamp(pos - delta * 64, 0, maxPos))
    return true
end
function Addon:OnBtnPrequests()
    if OM.Prequests then OM.Prequests.Toggle() end
end
function Addon:OnProgressSearchChanged(wndHandler, wndControl)
    if OM.Progress and OM.Progress.SetSearch then
        OM.Progress.SetSearch(wndControl and wndControl:GetText() or "")
    end
end
function Addon:OnJournalSearchChanged(wndHandler, wndControl)
    if OM.BossLoot and OM.BossLoot.SetSearch then
        OM.BossLoot.SetSearch(wndControl and wndControl:GetText() or "")
    end
end
function Addon:OnPrequestsClose()
    if OM.Prequests then OM.Prequests.Close() end
end
function Addon:OnPrequestsTab(wndHandler, wndControl)
    local nm = wndControl and wndControl:GetName() or ""
    if string.sub(nm, 1, 6) == "PQTab_" and OM.Prequests then
        OM.Prequests.SetTab(string.sub(nm, 7))
    end
end
function Addon:OnPrequestsHideDone()
    if OM.Prequests then OM.Prequests.ToggleHideDone() end
end
function Addon:OnPrequestsLocateClick(wndHandler, wndControl)
    local idx = wndControl and wndControl:GetData()
    if idx and OM.Prequests then OM.Prequests.OnNodeClick(idx) end
end
function Addon:OnPrequestsJournalClick(wndHandler, wndControl)
    local ik = wndControl and wndControl:GetData()
    if ik and OM.Prequests then OM.Prequests.OpenInBossJournal(ik) end
end
function Addon:OnPrequestsWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = self.wndPrequests and self.wndPrequests:FindChild("PrequestsBody")
    if not body then return true end
    local pos = body:GetVScrollPos() or 0
    local maxPos = body:GetVScrollRange() or 0
    body:SetVScrollPos(OM.Clamp(pos - delta * 52, 0, maxPos))
    return true
end
function Addon:OnProgressCatClick(wndHandler, wndControl)
    local cat = wndControl and wndControl:GetData()
    if not cat then return end
    if type(cat) == "string" and string.sub(cat, 1, 3) == "bl_" then
        if OM.BossLoot then OM.BossLoot.ToggleInst(string.sub(cat, 4)) end
        return
    end
    if type(cat) == "string" and string.sub(cat, 1, 3) == "pq_" then
        if OM.Prequests then OM.Prequests.ToggleCategory(string.sub(cat, 4)) end
        return
    end
    if OM.Progress then OM.Progress.ToggleCategory(cat) end
end
function Addon:OnProgressWheel(wndHandler, wndControl, x, y, fScrollAmount)
    local delta = tonumber(fScrollAmount) or 0
    if delta == 0 then return true end
    local body = nil
    if self.wndPrequests and self.wndPrequests:IsShown() then
        body = self.wndPrequests:FindChild("PrequestsBody")
    else
        body = self.wndProgress and self.wndProgress:FindChild("ProgressBody")
    end
    if not body then return true end
    local pos = body:GetVScrollPos() or 0
    local maxPos = body:GetVScrollRange() or 0
    body:SetVScrollPos(OM.Clamp(pos - delta * 52, 0, maxPos))
    return true
end

function Addon:OnQuestOrLevelChanged(queQuest, eState)
    if OM.QuestCatalog and OM.QuestCatalog.RecordQuestState and queQuest then
        OM.QuestCatalog.RecordQuestState(queQuest, eState)
    end
    if OM.Sync and OM.Sync.Invalidate then
        OM.Sync.Invalidate()
    elseif OM.QuestCatalog and OM.QuestCatalog.Invalidate then
        OM.QuestCatalog.Invalidate()
    end
    if self.wndMain and self.wndMain:IsShown() then
        if OM.Quests and OM.Quests.Refresh then OM.Quests.Refresh(true) end
        if OM.WorldMap and OM.WorldMap.RequestRender then OM.WorldMap.RequestRender() end
    end
end

function Addon:OnDatacubeUpdated()
    if OM.Sync and OM.Sync.RecordNearbyDatacubeSpot then
        OM.Sync.RecordNearbyDatacubeSpot()
    end
    self:OnCollectibleChanged()
end

function Addon:OnCollectibleChanged()
    if OM.Sync and OM.Sync.Invalidate then
        OM.Sync.Invalidate()
    end
    if self.wndMain and self.wndMain:IsShown() then
        if OM.Progress and OM.Progress.isOpen then OM.Progress.Refresh() end
        if OM.Prequests and OM.Prequests.isOpen then OM.Prequests.Refresh() end
        if OM.WorldMap and OM.WorldMap.RequestRender then OM.WorldMap.RequestRender() end
    end
end

function Addon:OnProgressZoneClick(wndHandler, wndControl)
    local d = wndControl and wndControl:GetData()
    if type(d) == "string" and string.sub(d, 1, 7) == "blnode_" then
        local idx = tonumber(string.sub(d, 8))
        if idx and OM.BossLoot then OM.BossLoot.OnNodeClick(idx) end
    elseif type(d) == "string" and string.sub(d, 1, 7) == "pqnode_" then
        local idx = tonumber(string.sub(d, 8))
        if idx and OM.Prequests then OM.Prequests.OnNodeClick(idx) end
    elseif type(d) == "string" and string.sub(d, 1, 5) == "node_" then
        local idx = tonumber(string.sub(d, 6))
        if idx and OM.Progress then OM.Progress.OnNodeClick(idx) end
    elseif d and OM.Progress then
        OM.Progress.JumpToZone(d)
    end
end

-----------------------------------------------------------------------------------------------
-- Instantiate & register OpenMap
-----------------------------------------------------------------------------------------------
local OpenMapInst = Addon:new()
OpenMapInst:Init()
OM.Addon = OpenMapInst
