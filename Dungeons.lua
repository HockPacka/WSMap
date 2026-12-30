-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Dungeons.lua
-- Renders ANY of WildStar's 477+ dungeons, raids, adventures, shiphands, caves, and subzones
-- DIRECTLY at full native 2048x2048 resolution from the player's own ClientData.archive
-- (OM_Zone_<folder> sprites in OpenMapSprites.xml) — never blank, zero shipped game assets!
-- Supports smooth mouse-wheel zoom, click-drag pan, floor/wing switching, and live player arrow.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Dungeons = {}
OM.Dungeons = Dungeons

Dungeons.active = false
Dungeons.currentZoneId = nil
Dungeons.currentFolder = nil
Dungeons.currentSprite = nil
Dungeons.currentTitle = ""
Dungeons.currentSub = ""
Dungeons.currentFloors = nil
Dungeons.returnView = nil
Dungeons.browsingWorldFromInterior = false

-- Pan/zoom state inside the interior viewer
Dungeons.zoom = 1.0
Dungeons.panX = 0.0
Dungeons.panY = 0.0
Dungeons.dragging = false
Dungeons.dragStartX = 0
Dungeons.dragStartY = 0
Dungeons.dragStartPanX = 0
Dungeons.dragStartPanY = 0

function Dungeons.DetectCurrentInterior()
    local zmap = nil
    pcall(function() zmap = GameLib.GetCurrentZoneMap() end)
    local wid = nil
    pcall(function() wid = GameLib.GetCurrentWorldId() end)

    local zEntry = nil
    if zmap then
        if zmap.id and OM.Stitch.zoneById[zmap.id] then
            zEntry = OM.Stitch.zoneById[zmap.id]
        elseif zmap.strFolder and OM.Stitch.zoneByFolder[string.lower(zmap.strFolder)] then
            zEntry = OM.Stitch.zoneByFolder[string.lower(zmap.strFolder)]
        end
    end

    local isOutdoorWorld = wid and (OM.Stitch.contByWorldId[wid] ~= nil)

    -- Only auto-switch to InteriorOverlay for separate content/instance worlds (Dungeons, Raids,
    -- Adventures, Shiphands, Arenas, BGs). Seamless Planet Nexus caves stay right on the main
    -- stitched world map (displayed inline when zoomed in)!
    if isOutdoorWorld then
        return nil
    end

    if zEntry then
        return {
            id = zEntry.id,
            folder = zEntry.folder,
            title = OM.LocName(zEntry),
            sub = "Instance / Dungeon  •  " .. (zEntry.folder or ""),
            isInstance = true,
        }
    end

    if zmap and zmap.id then
        return {
            id = zmap.id,
            folder = zmap.strFolder,
            title = zmap.strName or zmap.strFolder or "Area Map",
            sub = "Instance / Area Map",
            isInstance = true,
        }
    end
    return nil
end

function Dungeons.OpenInstance(inst)
    if not inst then return end
    local instId = inst.z or inst.zoneId
    local z = OM.Stitch.zoneById[instId] or OM.Stitch.zoneByFolder[string.lower(inst.folder or "")]
    local targetId = z and z.id or instId
    local targetFolder = z and z.folder or inst.folder
    -- If the instance entry is a *Parent container and has floors, prefer its first real floor map!
    if inst.floors and #inst.floors > 0 and targetFolder and string.find(string.lower(targetFolder), "parent") then
        local fz = OM.Stitch.zoneById[inst.floors[1].id]
        if fz then
            targetId = fz.id
            targetFolder = fz.folder
        end
    end
    local sub = string.format("%s  •  %s %d-%d", inst.kind or "Instance", OM.L("LVL"), inst.minL or 1, inst.maxL or 50)
    Dungeons._Open(targetId, targetFolder, OM.LocName(inst), sub, true, inst.floors)
end

function Dungeons.OpenZoneInterior(zone, subOverride, bCenterOnPlayer)
    if not zone then return end
    Dungeons._Open(zone.id, zone.folder, OM.LocName(zone), subOverride or zone.folder or "Interior", bCenterOnPlayer, nil)
end

function Dungeons.SwitchFloor(floorId)
    local fz = OM.Stitch.zoneById[floorId]
    if not fz then return end
    Dungeons.currentZoneId = fz.id
    Dungeons.currentFolder = fz.folder
    Dungeons.currentSprite = "OM_Zone_" .. tostring(fz.folder)
    Dungeons.zoom = 1.0
    Dungeons.panX = 0.0
    Dungeons.panY = 0.0
    local lblTitle = OM.Addon.wndInteriorOverlay and OM.Addon.wndInteriorOverlay:FindChild("InteriorTitle")
    if lblTitle then lblTitle:SetText(OM.LocName(fz)) end
    Dungeons.Render()
end

function Dungeons.Render()
    local overlay = OM.Addon.wndInteriorOverlay
    if not overlay or not Dungeons.active then return end
    local canvas = overlay:FindChild("InteriorCanvas")
    if not canvas then return end
    canvas:DestroyAllPixies()

    local vw = canvas:GetWidth() or 800
    local vh = canvas:GetHeight() or 560
    if vw < 10 or vh < 10 then return end

    -- Subtle dark backdrop
    canvas:AddPixie({
        strSprite = "OM_NexusBackdrop",
        loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { 0, 0, vw, vh } },
        cr = "ccffffff",
    })

    -- Square crisp 2048x2048 map fitted cleanly to viewport, scaled by Dungeons.zoom & panned!
    local side = math.min(vw, vh) * 0.96 * Dungeons.zoom
    local cx = vw * 0.5 + Dungeons.panX
    local cy = vh * 0.5 + Dungeons.panY
    local x0, y0 = cx - side * 0.5, cy - side * 0.5
    local x1, y1 = cx + side * 0.5, cy + side * 0.5

    if Dungeons.currentSprite then
        canvas:AddPixie({
            strSprite = Dungeons.currentSprite,
            loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { x0, y0, x1, y1 } },
            cr = "ffffffff",
        })
    end

    -- Draw internal POIs (boss rooms, wing doors, landmarks) from MapZonePOI.csv!
    local z = Dungeons.currentZoneId and OM.Stitch.zoneById[Dungeons.currentZoneId]
    Dungeons._bossHits = {}
    local bossNames = {}
    local bossPins = (z and OM.Data and OM.Data.BossPins and OM.Data.BossPins[z.id]) or nil
    if bossPins then
        for i = 1, #bossPins do
            bossNames[string.lower(bossPins[i].en)] = true
        end
    end
    if z and z.iwx1 and z.iwx0 and (z.iwx1 - z.iwx0) > 1 and OM.Data and OM.Data.POIs then
        local pois = OM.Data.POIs
        for i = 1, #pois do
            local p = pois[i]
            if p.z == z.id and p.x and p.y then
                local pnm = OM.LocName(p)
                if not bossNames[string.lower(pnm or "")] then
                    local ux = (p.x - z.iwx0) / (z.iwx1 - z.iwx0)
                    local uz = (p.y - z.iwz0) / (z.iwz1 - z.iwz0)
                    if ux >= -0.05 and ux <= 1.05 and uz >= -0.05 and uz <= 1.05 then
                        local px = x0 + ux * side
                        local py = y0 + uz * side
                        canvas:AddPixie({
                            strSprite = "CRB_MinimapSprites:sprMM_POI",
                            loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - 7, py - 7, px + 7, py + 7 } },
                            cr = "eeffe066",
                        })
                        canvas:AddPixie({
                            strText = pnm,
                            strFont = "CRB_InterfaceSmall_B",
                            loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - 95 + 1, py + 7 + 1, px + 95 + 1, py + 23 + 1 } },
                            crText = "ee000810",
                            flagsText = { DT_CENTER = true, DT_VCENTER = true, DT_SINGLELINE = true },
                        })
                        canvas:AddPixie({
                            strText = pnm,
                            strFont = "CRB_InterfaceSmall_B",
                            loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - 95, py + 7, px + 95, py + 23 } },
                            crText = "fffff2c8",
                            flagsText = { DT_CENTER = true, DT_VCENTER = true, DT_SINGLELINE = true },
                        })
                    end
                end
            end
        end
    end

    -- Draw EXACT Boss Icons (clickable to open Boss Loot Table!) on Dungeon & Raid maps!
    if z and bossPins and z.iwx1 and z.iwx0 and (z.iwx1 - z.iwx0) > 1 then
        for i = 1, #bossPins do
            local bp = bossPins[i]
            local ux = (bp.x - z.iwx0) / (z.iwx1 - z.iwx0)
            local uz = (bp.y - z.iwz0) / (z.iwz1 - z.iwz0)
            if ux >= -0.08 and ux <= 1.08 and uz >= -0.08 and uz <= 1.08 then
                local px = x0 + ux * side
                local py = y0 + uz * side
                local bsz = 14
                canvas:AddPixie({
                    strSprite = "CRB_MegamapSprites:sprMap_PlayerPulse",
                    loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - 18, py - 18, px + 18, py + 18 } },
                    cr = "88ff4455",
                })
                canvas:AddPixie({
                    strSprite = "CRB_MinimapSprites:sprMM_TargetCreature",
                    loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - bsz, py - bsz, px + bsz, py + bsz } },
                    cr = "ffff5c6c",
                })
                canvas:AddPixie({
                    strText = bp.en,
                    strFont = "CRB_InterfaceSmall_BB",
                    loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - 110 + 1, py + 12 + 1, px + 110 + 1, py + 28 + 1 } },
                    crText = "ff00060c",
                    flagsText = { DT_CENTER = true, DT_VCENTER = true, DT_SINGLELINE = true },
                })
                canvas:AddPixie({
                    strText = bp.en,
                    strFont = "CRB_InterfaceSmall_BB",
                    loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - 110, py + 12, px + 110, py + 28 } },
                    crText = "ffffc857",
                    flagsText = { DT_CENTER = true, DT_VCENTER = true, DT_SINGLELINE = true },
                })
                Dungeons._bossHits[#Dungeons._bossHits + 1] = {
                    x = px, y = py, r = 20, inst = bp.inst, bid = bp.bid,
                }
            end
        end
    end

    -- Draw live player arrow if standing inside this exact zone/instance!
    local z = Dungeons.currentZoneId and OM.Stitch.zoneById[Dungeons.currentZoneId]
    local pu = GameLib.GetPlayerUnit()
    local zmap = nil
    pcall(function() zmap = GameLib.GetCurrentZoneMap() end)
    if z and pu and zmap and zmap.id == z.id then
        local pos = pu:GetPosition()
        if pos and z.iwx1 and z.iwx0 and (z.iwx1 - z.iwx0) > 1 then
            local ux = (pos.x - z.iwx0) / (z.iwx1 - z.iwx0)
            local uz = (pos.z - z.iwz0) / (z.iwz1 - z.iwz0)
            local px = x0 + ux * side
            local py = y0 + uz * side
            local f = pu:GetFacing()
            local hdg = f and math.atan2(f.x, -f.z) or 0
            local sz = 18
            canvas:AddPixie({
                strSprite = "CRB_MegamapSprites:sprMap_PlayerPulse",
                loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - sz * 1.35, py - sz * 1.35, px + sz * 1.35, py + sz * 1.35 } },
                cr = "993be0ff",
            })
            canvas:AddPixie({
                strSprite = "CRB_MinimapSprites:sprMM_PlayerMarker",
                loc = { fPoints = { 0, 0, 0, 0 }, nOffsets = { px - sz, py - sz, px + sz, py + sz } },
                cr = "ffffffff",
                fRotation = hdg,
            })
        end
    end
end

function Dungeons._Open(zoneId, folder, title, sub, bCenterOnPlayer, floors)
    local overlay = OM.Addon.wndInteriorOverlay
    if not overlay then
        OM.Addon:Print("Interior viewer unavailable.")
        return
    end
    if not Dungeons.active and OM.WorldMap then
        Dungeons.returnView = {
            cx = OM.WorldMap.view.cx,
            cy = OM.WorldMap.view.cy,
            zoom = OM.WorldMap.view.zoom,
        }
    end
    local z = zoneId and OM.Stitch.zoneById[zoneId]
    folder = folder or (z and z.folder) or ""

    Dungeons.active = true
    Dungeons.currentZoneId = zoneId
    Dungeons.currentFolder = folder
    Dungeons.currentSprite = (folder ~= "") and ("OM_Zone_" .. folder) or nil
    Dungeons.currentTitle = title or (z and OM.LocName(z)) or "Interior"
    Dungeons.currentSub = sub or ""
    Dungeons.currentFloors = floors
    Dungeons.zoom = 1.0
    Dungeons.panX = 0.0
    Dungeons.panY = 0.0

    -- Floor/wing side panel docked cleanly to the LEFT of EdgeRail!
    local floorPanel = overlay:FindChild("FloorPanel")
    local floorList = floorPanel and floorPanel:FindChild("FloorList")
    local canvas = overlay:FindChild("InteriorCanvas")
    if floorPanel and floorList then
        floorList:DestroyChildren()
        if floors and #floors > 1 then
            for i = 1, #floors do
                local fl = floors[i]
                local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuActionRow", floorList, OM.Addon)
                if row then
                    local btn = row:FindChild("ActionBtn")
                    if btn then
                        btn:SetText(OM.LocName(fl))
                        btn:SetData("floor_" .. tostring(fl.id))
                    end
                end
            end
            floorList:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
            floorPanel:Show(true)
            if canvas then canvas:SetAnchorOffsets(0, 44, -288, 0) end
        else
            floorPanel:Show(false)
            if canvas then canvas:SetAnchorOffsets(0, 44, -56, 0) end
        end
    end

    -- Hide world map canvas beneath
    if OM.Addon.wndCanvas then OM.Addon.wndCanvas:Show(false) end

    local lblTitle = overlay:FindChild("InteriorTitle")
    if lblTitle then lblTitle:SetText(Dungeons.currentTitle) end
    local lblSub = overlay:FindChild("InteriorSub")
    if lblSub then lblSub:SetText(Dungeons.currentSub .. "   |   " .. OM.L("INTERIOR_HINT")) end
    local btnBack = overlay:FindChild("BtnBackWorld")
    if btnBack then btnBack:SetText(OM.L("BACK_WORLD")) end

    overlay:Show(true)
    overlay:ToFront()
    Dungeons.Render()

    -- Keep floating chrome/popups strictly ABOVE InteriorOverlay!
    if OM.Addon.wndMenu and OM.Addon.wndMenu:IsShown() then OM.Addon.wndMenu:ToFront() end
    if OM.Addon.wndSearchResults and OM.Addon.wndSearchResults:IsShown() then OM.Addon.wndSearchResults:ToFront() end
    if OM.Addon.wndNews and OM.Addon.wndNews:IsShown() then OM.Addon.wndNews:ToFront() end
    if OM.Addon.wndCodeBox and OM.Addon.wndCodeBox:IsShown() then OM.Addon.wndCodeBox:ToFront() end
    if OM.Addon.wndPinEditor and OM.Addon.wndPinEditor:IsShown() then OM.Addon.wndPinEditor:ToFront() end
    if OM.Addon.wndSettingsSub and OM.Addon.wndSettingsSub:IsShown() then OM.Addon.wndSettingsSub:ToFront() end
    if OM.Addon.wndInstances and OM.Addon.wndInstances:IsShown() then OM.Addon.wndInstances:ToFront() end
    if OM.Addon.wndPrequests and OM.Addon.wndPrequests:IsShown() then OM.Addon.wndPrequests:ToFront() end
    if OM.Addon.wndProgress and OM.Addon.wndProgress:IsShown() then OM.Addon.wndProgress:ToFront() end
    local rail = OM.Addon.wndMain and OM.Addon.wndMain:FindChild("EdgeRail")
    if rail then rail:ToFront() end
    local bm = OM.Addon.wndMain and OM.Addon.wndMain:FindChild("BtnMenu")
    if bm then bm:ToFront() end
    for _, bn in ipairs({ "BtnInstancesBack", "BtnInstances", "BtnPrequestsBack", "BtnPrequests", "BtnProgressBack", "BtnProgress" }) do
        local bw = OM.Addon.wndMain and OM.Addon.wndMain:FindChild(bn)
        if bw then bw:ToFront() end
    end

    OM.Fire("INTERIOR_CHANGED", true, zoneId)
end

function Dungeons.Close(bFromUser)
    local overlay = OM.Addon.wndInteriorOverlay
    if overlay then overlay:Show(false) end
    Dungeons.active = false
    Dungeons.currentZoneId = nil
    Dungeons.currentFolder = nil
    Dungeons.currentSprite = nil
    Dungeons.dragging = false
    if bFromUser then
        Dungeons.browsingWorldFromInterior = true
    end
    if OM.Addon.wndCanvas then OM.Addon.wndCanvas:Show(true) end
    local rail = OM.Addon.wndMain and OM.Addon.wndMain:FindChild("EdgeRail")
    if rail then rail:ToFront() end

    if Dungeons.returnView and OM.WorldMap then
        local rv = Dungeons.returnView
        Dungeons.returnView = nil
        OM.WorldMap.SetView(rv.cx, rv.cy, rv.zoom)
    elseif OM.WorldMap then
        OM.WorldMap.RequestRender()
    end
    OM.Fire("INTERIOR_CHANGED", false, nil)
end
