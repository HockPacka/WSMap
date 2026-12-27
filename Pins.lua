-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — Pins.lua
-- Unlimited user map pins (Ctrl+Click) with notes, colors, waypoints, ICComm sharing & codes.
-----------------------------------------------------------------------------------------------

require "ICCommLib"

local OM = OpenMapNS
local Pins = {}
OM.Pins = Pins

Pins.ColorPresets = {
    { key = "cyan",   hex = "ff3be0ff", label = "Cyan" },
    { key = "gold",   hex = "ffffd166", label = "Gold" },
    { key = "red",    hex = "ffff5c6c", label = "Red" },
    { key = "green",  hex = "ff52ff9b", label = "Green" },
    { key = "purple", hex = "ffc792ff", label = "Purple" },
    { key = "white",  hex = "ffffffff", label = "White" },
}

Pins.selected = nil
Pins.comm = nil

function Pins.Init()
    pcall(function()
        if ICCommLib and ICCommLib.JoinChannel then
            Pins.comm = ICCommLib.JoinChannel("OpenMapPins", ICCommLib.CodeEnumICCommChannelType.Global)
            if Pins.comm then
                Pins.comm:SetReceivedMessageFunction("OnPinMessage", OM.Addon)
            end
        end
    end)
end

function Pins.Add(cx, cy, contId, wx, wz, note, color)
    if not OM.DB then return nil end
    OM.DB.pins = OM.DB.pins or {}
    local pin = {
        id = tostring(os.time() or 0) .. "_" .. tostring(math.random(1000, 9999)),
        cx = cx,
        cy = cy,
        cont = contId or 0,
        x = wx or 0,
        y = wz or 0,
        note = (note and note ~= "") and note or "Map Pin",
        color = color or "ff3be0ff",
    }
    OM.DB.pins[#OM.DB.pins + 1] = pin
    OM.Fire("PINS_CHANGED")
    OM.Fire("VIEW_DIRTY")
    return pin
end

function Pins.Remove(pinId)
    if not OM.DB or not OM.DB.pins then return end
    for i = #OM.DB.pins, 1, -1 do
        if OM.DB.pins[i].id == pinId then
            table.remove(OM.DB.pins, i)
            break
        end
    end
    if Pins.selected and Pins.selected.id == pinId then
        Pins.selected = nil
    end
    OM.Fire("PINS_CHANGED")
    OM.Fire("VIEW_DIRTY")
end

function Pins.OpenEditor(pin)
    Pins.selected = pin
    local wnd = OM.Addon.wndPinEditor
    if not wnd then return end
    local eb = wnd:FindChild("PinNoteInput")
    if eb then eb:SetText(pin.note or "") end
    local lbl = wnd:FindChild("PinCoords")
    if lbl then
        if pin.x and pin.y and pin.cont and pin.cont > 0 then
            local c = OM.Stitch.contById[pin.cont]
            lbl:SetText(string.format("%s  (%.0f, %.0f)", c and OM.LocName(c) or "Nexus", pin.x, pin.y))
        else
            lbl:SetText(string.format("Canvas (%.0f, %.0f)", pin.cx, pin.cy))
        end
    end
    wnd:Show(true)
    wnd:ToFront()
end

function Pins.SaveEditor()
    local wnd = OM.Addon.wndPinEditor
    local pin = Pins.selected
    if not wnd or not pin then return end
    local eb = wnd:FindChild("PinNoteInput")
    if eb then pin.note = OM.Trim(eb:GetText()) end
    if pin.note == "" then pin.note = "Map Pin" end
    wnd:Show(false)
    OM.Fire("PINS_CHANGED")
    OM.Fire("VIEW_DIRTY")
end

function Pins.SetEditorColor(hex)
    if not Pins.selected then return end
    Pins.selected.color = hex
    OM.Fire("PINS_CHANGED")
    OM.Fire("VIEW_DIRTY")
end

function Pins.FollowSelected()
    local pin = Pins.selected
    if not pin then return end
    OM.Nav.SetWaypoint(pin.cx, pin.cy, pin.cont, pin.x, pin.y, pin.note)
    OM.Addon:Print("Waypoint set: " .. tostring(pin.note))
end

function Pins.ExportCode(singlePin)
    local list = singlePin and { singlePin } or (OM.DB and OM.DB.pins or {})
    local parts = { "OMPINS1" }
    for i = 1, #list do
        local p = list[i]
        local safeNote = string.gsub(p.note or "Pin", "[|;]", " ")
        parts[#parts + 1] = string.format("%.1f;%.1f;%d;%.0f;%.0f;%s;%s",
            p.cx or 0, p.cy or 0, p.cont or 0, p.x or 0, p.y or 0, p.color or "ff3be0ff", safeNote)
    end
    return table.concat(parts, "|")
end

function Pins.ImportCode(code)
    if not code or string.sub(code, 1, 8) ~= "OMPINS1|" then return 0 end
    local count = 0
    for chunk in string.gmatch(string.sub(code, 9), "[^|]+") do
        local cx, cy, cont, x, y, col, note = string.match(chunk, "^([%-%d%.]+);([%-%d%.]+);(%d+);([%-%d%.]+);([%-%d%.]+);(%x+);(.*)$")
        if cx and cy then
            Pins.Add(tonumber(cx), tonumber(cy), tonumber(cont), tonumber(x), tonumber(y), note, col)
            count = count + 1
        end
    end
    return count
end

function Pins.ShareSelected()
    local pin = Pins.selected
    if not pin then return end
    local code = Pins.ExportCode(pin)
    if Pins.comm then
        pcall(function() Pins.comm:SendMessage(code) end)
    end
    if OM.Report then
        OM.Report.ShowCode("Share Pin Code", code)
    end
end

function Pins.OpenList()
    local wnd = OM.Addon.wndPinList
    if not wnd then return end
    local list = wnd:FindChild("PinListItems")
    if not list then return end
    list:DestroyChildren()
    local pins = (OM.DB and OM.DB.pins) or {}
    if #pins == 0 then
        local row = Apollo.LoadForm(OM.Addon.xmlDoc, "MenuActionRow", list, OM.Addon)
        if row then
            local btn = row:FindChild("ActionBtn")
            if btn then btn:SetText("(No pins yet — Ctrl+Click map!)"); btn:SetData("") end
        end
    else
        for i = 1, #pins do
            local p = pins[i]
            local row = Apollo.LoadForm(OM.Addon.xmlDoc, "SearchResultRow", list, OM.Addon)
            if row then
                local btn = row:FindChild("ResultBtn")
                if btn then
                    local c = OM.Stitch.contById[p.cont]
                    btn:SetText(string.format("%s  (%s %.0f, %.0f)", p.note or "Pin", c and OM.LocName(c) or "Nexus", p.x or 0, p.y or 0))
                    btn:SetData("pinjump_" .. tostring(i))
                end
            end
        end
    end
    list:ArrangeChildrenVert(Window.CodeEnumArrangeOrigin.LeftOrTop)
    wnd:Show(true)
    wnd:ToFront()
end

function OM.Addon:OnPinMessage(channel, strMessage, strSender)
    if type(strMessage) ~= "string" then return end
    if string.sub(strMessage, 1, 8) ~= "OMPINS1|" then return end
    local pl = GameLib.GetPlayerUnit()
    if pl and strSender == pl:GetName() then return end
    local n = Pins.ImportCode(strMessage)
    if n > 0 then
        self:Print(string.format("Received %d shared pin(s) from %s.", n, tostring(strSender)))
    end
end
