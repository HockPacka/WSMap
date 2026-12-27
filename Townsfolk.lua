-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Townsfolk.lua
-- Live scanner & persistent account cache for Vendors, Bank/AH/Mail/Trainers, Gathering Nodes
-- (Mining, Relic, Survivalist, Farming), Bind Points, and Rare enemies.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Townsfolk = {}
OM.Townsfolk = Townsfolk

Townsfolk.Categories = {
    vendor = { key = "showVendors",     color = "ffffd166", sprite = "IconSprites:Icon_MapNode_Map_Vendor" },
    service= { key = "showServices",    color = "ff5cc8ff", sprite = "IconSprites:Icon_MapNode_Map_CityDirections" },
    bind   = { key = "showServices",    color = "ff52ff9b", sprite = "IconSprites:Icon_MapNode_Map_Gate" },
    mine   = { key = "showGatherNodes", color = "ffd9a066", sprite = "IconSprites:Icon_MapNode_Map_Node_Mining" },
    relic  = { key = "showGatherNodes", color = "ffc792ff", sprite = "IconSprites:Icon_MapNode_Map_Node_Relic" },
    tree   = { key = "showGatherNodes", color = "ff6fe378", sprite = "IconSprites:Icon_MapNode_Map_Node_Tree" },
    plant  = { key = "showGatherNodes", color = "ff9eff52", sprite = "IconSprites:Icon_MapNode_Map_Node_Plant" },
    rare   = { key = "showRares",       color = "ffff5c6c", sprite = "CRB_MinimapSprites:sprMM_TargetCreature" },
}

local function ClassifyUnit(u)
    if not u or not u:IsValid() then return nil end
    local ok, utype = pcall(function() return u:GetType() end)
    if not ok then return nil end

    -- Check gathering nodes & vendors via rewards/name/type
    local name = string.lower(u:GetName() or "")
    local rewards = {}
    pcall(function() rewards = u:GetRewardInfo() or {} end)

    local ok2, act = pcall(function() return u:GetActivationState() end)
    if ok2 and type(act) == "table" then
        if act.Bank then return "service" end
        if act.Auction then return "service" end
        if act.Commodity then return "service" end
        if act.Mail then return "service" end
        if act.GuildBank then return "service" end
        if act.GuildRegistrar then return "service" end
        if act.BindPoint then return "bind" end
        if act.Vendor then return "vendor" end
        if act.TradeskillTrainer then return "service" end
        if act.Repair then return "vendor" end
        if act.FlightPath then return nil end -- tracked separately in Flights.lua
    end

    if utype == "Harvest" then
        if string.find(name, "iron") or string.find(name, "titanium") or string.find(name, "platinum")
           or string.find(name, "xenocite") or string.find(name, "galactium") or string.find(name, "novacite")
           or string.find(name, "shadeslate") or string.find(name, "zephyrite") or string.find(name, "eisen") then
            return "mine"
        elseif string.find(name, "relic") or string.find(name, "relikt") then
            return "relic"
        elseif string.find(name, "tree") or string.find(name, "baum") or string.find(name, "wood") or string.find(name, "holz") then
            return "tree"
        else
            return "plant"
        end
    end

    -- Rare / Elite mobs
    local ok3, rank = pcall(function() return u:GetRank() end)
    if ok3 and rank and Unit and Unit.CodeEnumRank and rank == Unit.CodeEnumRank.Rare then
        return "rare"
    end

    return nil
end

function Townsfolk.RecordUnit(u)
    if not OM.DB then return end
    local cat = ClassifyUnit(u)
    if not cat then return end
    local pos = u:GetPosition()
    if not pos then return end
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if not pl or not pl.cont then return end
    local contId = pl.cont.id
    local name = u:GetName() or cat

    OM.DB.townsfolk = OM.DB.townsfolk or {}
    -- Deduplicate by category + rounded 18m grid cell
    local gx = math.floor(pos.x / 18 + 0.5)
    local gz = math.floor(pos.z / 18 + 0.5)
    local key = string.format("%d:%s:%d:%d", contId, cat, gx, gz)
    if not OM.DB.townsfolk[key] then
        OM.DB.townsfolk[key] = {
            cat = cat,
            cont = contId,
            x = math.floor(pos.x + 0.5),
            y = math.floor(pos.z + 0.5),
            name = name,
        }
        OM.Fire("VIEW_DIRTY")
    end
end

function Townsfolk.Count()
    if not OM.DB or not OM.DB.townsfolk then return 0 end
    local n = 0
    for _ in pairs(OM.DB.townsfolk) do n = n + 1 end
    return n
end

function Townsfolk.ClearCache()
    if OM.DB then
        OM.DB.townsfolk = {}
        OM.Fire("VIEW_DIRTY")
    end
end
