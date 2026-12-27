-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — API.lua
-- Public read/hook API exposed as global OpenMapAPI for other WildStar addons.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS

OpenMapAPI = {
    Version = OM.Version,

    IsOpen = function()
        return OM.Addon and OM.Addon.wndMain and OM.Addon.wndMain:IsShown() or false
    end,

    Open = function()
        if OM.Addon then OM.Addon:OpenMap() end
    end,

    Close = function()
        if OM.Addon then OM.Addon:CloseMap() end
    end,

    WorldToCanvas = function(contId, wx, wz)
        return OM.Stitch.WorldToCanvas(contId, wx, wz)
    end,

    CanvasToWorld = function(cx, cy)
        return OM.Stitch.CanvasToWorld(cx, cy)
    end,

    GlideTo = function(cx, cy, zoom)
        if OM.WorldMap then OM.WorldMap.GlideTo(cx, cy, zoom) end
    end,

    AddPin = function(contId, wx, wz, note, color)
        local cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz)
        if not cx then return nil end
        return OM.Pins.Add(cx, cy, contId, wx, wz, note, color)
    end,

    SetWaypoint = function(contId, wx, wz, label)
        local cx, cy = OM.Stitch.WorldToCanvas(contId, wx, wz)
        if not cx then return false end
        OM.Nav.SetWaypoint(cx, cy, contId, wx, wz, label)
        return true
    end,

    RegisterCallback = function(event, fn)
        OM.On(event, fn)
    end,

    RegisterModule = function(def)
        if OM.Modules then return OM.Modules.Register(def) end
        return false
    end,

    GetModules = function()
        if OM.Modules then return OM.Modules.List() end
        return {}
    end,

    SetModuleEnabled = function(id, enabled)
        if OM.Modules then OM.Modules.SetEnabled(id, enabled) end
    end,

    -- Custom Map Support (for community addons, private servers & ParaWorldEditor exports!)
    RegisterContinent = function(def)
        if OM.Stitch and OM.Stitch.RegisterContinent then
            return OM.Stitch.RegisterContinent(def)
        end
        return false
    end,

    RegisterZone = function(def)
        if OM.Stitch and OM.Stitch.RegisterZone then
            return OM.Stitch.RegisterZone(def)
        end
        return false
    end,

    RegisterInstance = function(def)
        if OM.Stitch and OM.Stitch.RegisterInstance then
            return OM.Stitch.RegisterInstance(def)
        end
        return false
    end,

    RegisterCustomMap = function(bundle)
        if type(bundle) ~= "table" then return false end
        local ok = true
        for _, c in ipairs(bundle.continents or {}) do
            if OM.Stitch and OM.Stitch.RegisterContinent then OM.Stitch.RegisterContinent(c) else ok = false end
        end
        for _, z in ipairs(bundle.zones or {}) do
            if OM.Stitch and OM.Stitch.RegisterZone then OM.Stitch.RegisterZone(z) else ok = false end
        end
        for _, inst in ipairs(bundle.instances or {}) do
            if OM.Stitch and OM.Stitch.RegisterInstance then OM.Stitch.RegisterInstance(inst) else ok = false end
        end
        for _, mod in ipairs(bundle.modules or {}) do
            if OM.Modules and OM.Modules.Register then OM.Modules.Register(mod) else ok = false end
        end
        return ok
    end,

    GetContinents = function()
        return (OM.Data and OM.Data.Continents) or {}
    end,

    GetZones = function()
        return (OM.Data and OM.Data.Zones) or {}
    end,
}
