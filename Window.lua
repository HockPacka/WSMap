-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Window.lua
-- Move, resize, maximize/fullscreen toggle, geometry persistence, and Move Fade.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Win = {}
OM.Win = Win

Win.draggingMove = false
Win.draggingResize = false
Win.dragStartMouse = nil
Win.dragStartRect = nil
Win.savedRestore = nil
Win._suppressSave = false

function Win.GetScreenSize()
    local sz = Apollo.GetDisplaySize()
    if sz then return sz.nWidth or 1920, sz.nHeight or 1080 end
    return 1920, 1080
end

function Win.ApplySavedGeometry(wnd)
    if not wnd or not OM.DB then return end
    local sw, sh = Win.GetScreenSize()
    Win._suppressSave = true
    if OM.DB.maximized then
        wnd:SetAnchorOffsets(16, 16, sw - 16, sh - 16)
    else
        local w = OM.Clamp(OM.DB.winWidth or 1200, 680, sw - 20)
        local h = OM.Clamp(OM.DB.winHeight or 780, 440, sh - 20)
        -- Guard against previously corrupted fullscreen-sized "windowed" geometry!
        if w >= sw - 64 and h >= sh - 64 then
            w = math.min(1200, sw - 80)
            h = math.min(780, sh - 80)
            OM.DB.winWidth = w
            OM.DB.winHeight = h
            OM.DB.winLeft = math.floor((sw - w) * 0.5)
            OM.DB.winTop = math.floor((sh - h) * 0.5)
        end
        local l = OM.DB.winLeft
        local t = OM.DB.winTop
        if not l or not t then
            l = math.floor((sw - w) * 0.5)
            t = math.floor((sh - h) * 0.5)
        end
        l = OM.Clamp(l, 0, math.max(0, sw - 160))
        t = OM.Clamp(t, 0, math.max(0, sh - 100))
        wnd:SetAnchorOffsets(l, t, l + w, t + h)
    end
    Win._suppressSave = false
end

function Win.SaveGeometry(wnd)
    if not wnd or not OM.DB or OM.DB.maximized or Win._suppressSave then return end
    local l, t, r, b = wnd:GetAnchorOffsets()
    local sw, sh = Win.GetScreenSize()
    local w, h = r - l, b - t
    if w < 300 or h < 200 then return end
    -- Never overwrite windowed geometry with a fullscreen-sized rect!
    if w >= sw - 48 and h >= sh - 48 then return end
    OM.DB.winLeft = l
    OM.DB.winTop = t
    OM.DB.winWidth = w
    OM.DB.winHeight = h
end

function Win.ToggleMaximize(wnd)
    if not wnd or not OM.DB then return end
    local sw, sh = Win.GetScreenSize()
    if not OM.DB.maximized then
        Win.SaveGeometry(wnd)
        OM.DB.maximized = true
        Win._suppressSave = true
        wnd:SetAnchorOffsets(16, 16, sw - 16, sh - 16)
        Win._suppressSave = false
    else
        OM.DB.maximized = false
        Win.ApplySavedGeometry(wnd)
    end
    if OM.WorldMap then
        OM.WorldMap.UpdateViewportSize()
        OM.WorldMap.RequestRender()
    end
    OM.Fire("WINDOW_RESIZED", OM.DB.maximized)
end

-- Move Fade: gently fades the map window while your character is running so you can see ahead!
-- Note: WildStar's Unit class has no GetVelocity(), so we detect movement via GetPosition() delta.
Win._lastPos = nil
Win._movingUntil = 0

function Win.UpdateMoveFade(wnd)
    if not wnd or not wnd:IsShown() or not OM.DB then return end
    local target = 1.0
    if OM.DB.moveFade then
        local u = GameLib.GetPlayerUnit()
        if u and u.GetPosition then
            local pos = u:GetPosition()
            local now = os.clock() or 0
            if pos then
                local prev = Win._lastPos
                if prev then
                    local dx = pos.x - prev.x
                    local dz = pos.z - prev.z
                    if (dx * dx + dz * dz) > 0.04 then
                        Win._movingUntil = now + 0.25
                    end
                end
                Win._lastPos = { x = pos.x, z = pos.z }
                if now < Win._movingUntil then
                    target = OM.Clamp(OM.DB.moveFadeAlpha or 0.45, 0.15, 0.95)
                end
            end
        end
    end
    local cur = wnd:GetOpacity() or 1.0
    if math.abs(cur - target) > 0.02 then
        wnd:SetOpacity(cur + (target - cur) * 0.25)
    elseif cur ~= target then
        wnd:SetOpacity(target)
    end
end
