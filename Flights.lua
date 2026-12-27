-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Flights.lua
-- Taxi / Flight Master network from Data/Taxis.lua with Dijkstra shortest-path route planner.
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local Flights = {}
OM.Flights = Flights

Flights.graph = {}
Flights.selectedFrom = nil
Flights.activeRoute = nil
Flights.activeCost = 0
Flights.activeTime = 0

function Flights.Init()
    Flights.graph = {}
    local routes = OM.Data and OM.Data.TaxiRoutes or {}
    for i = 1, #routes do
        local r = routes[i]
        local a, b, price = r[1], r[2], r[3]
        local list = Flights.graph[a]
        if not list then
            list = {}
            Flights.graph[a] = list
        end
        list[#list + 1] = { to = b, price = price }
    end
end

function Flights.MarkLearned(taxiId)
    if not OM.CharDB then return end
    OM.CharDB.learnedTaxis = OM.CharDB.learnedTaxis or {}
    OM.CharDB.learnedTaxis[taxiId] = true
end

function Flights.IsLearned(taxiId)
    return OM.CharDB and OM.CharDB.learnedTaxis and OM.CharDB.learnedTaxis[taxiId] == true
end

-- Dijkstra shortest route by price + hop penalty
function Flights.FindRoute(fromId, toId)
    local nodes = OM.Data and OM.Data.TaxiNodes
    if not nodes or not nodes[fromId] or not nodes[toId] then return nil end
    if fromId == toId then return { nodes[fromId] }, 0, 0 end

    local dist = { [fromId] = 0 }
    local prev = {}
    local visited = {}

    while true do
        local bestId, bestDist = nil, math.huge
        for nid, d in pairs(dist) do
            if not visited[nid] and d < bestDist then
                bestId = nid
                bestDist = d
            end
        end
        if not bestId or bestId == toId then break end
        visited[bestId] = true

        local edges = Flights.graph[bestId]
        if edges then
            for i = 1, #edges do
                local e = edges[i]
                local nd = bestDist + (e.price or 10) + 1
                if nd < (dist[e.to] or math.huge) then
                    dist[e.to] = nd
                    prev[e.to] = { from = bestId, price = e.price or 0 }
                end
            end
        end
    end

    if not prev[toId] then return nil end

    local path = {}
    local totalPrice = 0
    local totalDist = 0
    local cur = toId
    while cur do
        path[#path + 1] = nodes[cur]
        local p = prev[cur]
        if p then
            totalPrice = totalPrice + p.price
            local a, b = nodes[p.from], nodes[cur]
            if a and b and a.cont == b.cont then
                local dx, dy = b.x - a.x, b.y - a.y
                totalDist = totalDist + math.sqrt(dx * dx + dy * dy)
            else
                totalDist = totalDist + 2000
            end
            cur = p.from
        else
            cur = nil
        end
    end

    -- Reverse path
    local rev = {}
    for i = #path, 1, -1 do
        rev[#rev + 1] = path[i]
    end
    local estSeconds = math.max(8, math.floor(totalDist / 110.0 + 0.5))
    return rev, totalPrice, estSeconds
end

function Flights.OnNodeClick(node)
    if not node then return end
    if not Flights.selectedFrom then
        Flights.selectedFrom = node
        Flights.activeRoute = nil
        OM.Addon:SetStatusText(OM.LocName(node) .. " — " .. OM.L("TAXI_PICK"))
        OM.Fire("VIEW_DIRTY")
        return
    end
    if Flights.selectedFrom.id == node.id then
        Flights.selectedFrom = nil
        Flights.activeRoute = nil
        OM.Addon:SetStatusText("")
        OM.Fire("VIEW_DIRTY")
        return
    end
    local path, price, secs = Flights.FindRoute(Flights.selectedFrom.id, node.id)
    if not path then
        OM.Addon:SetStatusText(OM.L("TAXI_NO_ROUTE"))
        Flights.activeRoute = nil
    else
        Flights.activeRoute = path
        Flights.activeCost = price
        Flights.activeTime = secs
        OM.Addon:SetStatusText(string.format(OM.L("TAXI_ROUTE_FMT"), #path - 1, OM.FormatCopper(price), secs))
    end
    Flights.selectedFrom = nil
    OM.Fire("VIEW_DIRTY")
end

function Flights.ClearRoute()
    Flights.selectedFrom = nil
    Flights.activeRoute = nil
    OM.Fire("VIEW_DIRTY")
end
