-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Friends.lua
-- Optional live friend/guild location sharing via ICCommLib with class colors & roster badges.
-----------------------------------------------------------------------------------------------

require "ICCommLib"

local OM = OpenMapNS
local Friends = {}
OM.Friends = Friends

Friends.locs = {}
Friends.comm = nil
Friends.lastBroadcast = 0

local kClassColors = {
    [1] = "ffeb5e34", -- Warrior
    [2] = "ff52ff9b", -- Engineer
    [3] = "ff38d6ff", -- Esper
    [4] = "ffffd166", -- Medic
    [5] = "ffc792ff", -- Stalker
    [7] = "ff80f0ff", -- Spellslinger
}

function Friends.Init()
    pcall(function()
        if ICCommLib and ICCommLib.JoinChannel then
            Friends.comm = ICCommLib.JoinChannel("OpenMapLoc", ICCommLib.CodeEnumICCommChannelType.Guild)
            if Friends.comm then
                Friends.comm:SetReceivedMessageFunction("OnLocMessage", OM.Addon)
            end
        end
    end)
end

function Friends.Tick()
    if not OM.DB or not OM.DB.showFriends or not Friends.comm then return end
    local now = os.clock() or 0
    if (now - Friends.lastBroadcast) < 5.0 then return end
    local pl = OM.Nav and OM.Nav.lastPlayerLoc
    if not pl or not pl.cx or not pl.cy then return end
    local inInstance = false
    pcall(function()
        if MatchingGame and MatchingGame.IsInMatchingInstance then
            inInstance = MatchingGame.IsInMatchingInstance()
        end
    end)
    if inInstance then return end
    local pu = GameLib.GetPlayerUnit()
    local clsId = pu and pu.GetClassId and pu:GetClassId() or 0
    Friends.lastBroadcast = now
    local msg = string.format("OML2|%.1f|%.1f|%d|%d", pl.cx, pl.cy, pl.cont and pl.cont.id or 0, clsId)
    pcall(function() Friends.comm:SendMessage(msg) end)
end

function OM.Addon:OnLocMessage(channel, strMessage, strSender)
    if type(strMessage) ~= "string" then return end
    local cx, cy, cid, cls = string.match(strMessage, "^OML2|([%-%d%.]+)|([%-%d%.]+)|(%d+)|(%d+)$")
    if not cx then
        cx, cy, cid = string.match(strMessage, "^OML1|([%-%d%.]+)|([%-%d%.]+)|(%d+)$")
        cls = "0"
    end
    if not cx or not cy then return end
    local pl = GameLib.GetPlayerUnit()
    if pl and strSender == pl:GetName() then return end
    local clsId = tonumber(cls) or 0
    Friends.locs[strSender] = {
        cx = tonumber(cx),
        cy = tonumber(cy),
        cont = tonumber(cid),
        color = kClassColors[clsId] or "ff80d8ff",
        ts = os.clock() or 0,
    }
    OM.Fire("OVERLAY_DIRTY")
end
