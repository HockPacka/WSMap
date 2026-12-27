-----------------------------------------------------------------------------------------------
-- OpenMap_CustomTemplate — Example Custom Map plugin for OpenMapWS
-- Demonstrates registering a custom continent, outdoor zone, dungeon, and custom markers/events!
-----------------------------------------------------------------------------------------------

local CustomMap = {}

function CustomMap:Init()
    Apollo.RegisterAddon(self)
end

function CustomMap:OnLoad()
    -- Wait briefly in case OpenMap loads after this plugin
    if OpenMapAPI and OpenMapAPI.RegisterCustomMap then
        self:RegisterWithOpenMap()
    else
        self.timer = ApolloTimer.Create(1.0, false, "RegisterWithOpenMap", self)
    end
end

function CustomMap:RegisterWithOpenMap()
    if not OpenMapAPI or not OpenMapAPI.RegisterCustomMap then return end

    OpenMapAPI.RegisterCustomMap({
        -- 1. Custom continent (leave compCx/compCy nil for automatic non-overlapping placement!)
        continents = {
            {
                id       = 9001,
                key      = "ParaWorld",
                nameEn   = "ParaWorld Island",
                nameDe   = "ParaWorld-Insel",
                subEn    = "Custom World",
                subDe    = "Eigene Welt",
                worldIds = { 4040 },            -- WildStar World.csv ID of your custom map
                wx0      = -2048.0, wz0 = -2048.0,
                wx1      =  2048.0, wz1 =  2048.0,
                scale    = 0.12,                -- canvas px per world meter
                sprite   = "MyCustom_Continent",
                glow     = { 90, 240, 210 },
                -- noFrame = true,              -- enable if using hex strips with no outer box
            },
        },

        -- 2. Custom outdoor zone (optionally pass `strips = { { sprite, u0, v0, u1, v1 }, ... }`)
        zones = {
            {
                id     = 900101,
                folder = "ParaWorldZone",
                cont   = 9001,
                en     = "ParaWorld Coast",
                de     = "ParaWorld-Küste",
                wx0    = -1024.0, wz0 = -1024.0,
                wx1    =  1024.0, wz1 =  1024.0,
                spr    = "MyCustom_Continent",
                minL   = 50, maxL = 50,
                fac    = "Contested",
                wid    = 4040,
            },
        },

        -- 3. Custom dungeon / raid / interior map (click to open in the 2048x2048 viewer!)
        instances = {
            {
                zoneId = 900102,
                folder = "ParaWorldDungeon",
                kind   = "Dungeon",
                cont   = 9001,
                x      = 240.0, y = -180.0,
                minL   = 50, maxL = 50,
                en     = "Eldan Vault (Custom)",
                de     = "Eldan-Gewölbe (Custom)",
                sprite = "MyCustom_Dungeon",
                floors = {
                    { id = 900102, en = "Main Hall", de = "Haupthalle" },
                },
            },
        },

        -- 4. Optional custom submodule (automatically gets a toggle in OpenMap's Menu!)
        modules = {
            {
                id        = "paraworld_poi",
                nameEn    = "ParaWorld Markers",
                nameDe    = "ParaWorld-Marker",
                icon      = "CRB_MinimapSprites:sprMM_EldanStone",
                minZoom   = 0.25,
                defaultOn = true,
                getMarkers = function()
                    return {
                        {
                            cont    = 9001,
                            x       = 0, y = 0,
                            title   = "ParaWorld Spawn",
                            size    = 18,
                            sprite  = "IconSprites:Icon_MapNode_Map_Gate",
                            color   = "ff52ff9b",
                            tooltip = "<P Font=\"CRB_InterfaceMedium_B\" TextColor=\"ff52ff9b\">ParaWorld Spawn</P>",
                        },
                    }
                end,
            },
        },
    })
end

local inst = setmetatable({}, { __index = CustomMap })
inst:Init()
