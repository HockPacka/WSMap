-----------------------------------------------------------------------------------------------
-- OpenMap for WildStar — News.lua
-- "What's New" changelog & "About / Credits & Licenses" window (MIT + third-party notices).
-----------------------------------------------------------------------------------------------

local OM = OpenMapNS
local News = {}
OM.News = News

local kMitBody =
    "Permission is hereby granted, free of charge, to any person obtaining a copy\n" ..
    "of this software and associated documentation files (the \"Software\"), to deal\n" ..
    "in the Software without restriction, including without limitation the rights\n" ..
    "to use, copy, modify, merge, publish, distribute, sublicense, and/or sell\n" ..
    "copies of the Software, and to permit persons to whom the Software is\n" ..
    "furnished to do so, subject to the following conditions:\n\n" ..
    "The above copyright notice and this permission notice shall be included in all\n" ..
    "copies or substantial portions of the Software.\n\n" ..
    "THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\n" ..
    "IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,\n" ..
    "FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE\n" ..
    "AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER\n" ..
    "LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,\n" ..
    "OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE\n" ..
    "SOFTWARE."

function News.Open()
    local wnd = OM.Addon.wndNews
    if not wnd then return end
    local title = wnd:FindChild("NewsTitle")
    if title then
        title:SetText(OM.IsGerman() and ("WSMap v" .. OM.Version .. " — Was ist neu") or ("WSMap v" .. OM.Version .. " — What's New"))
    end
    local body = wnd:FindChild("NewsBody")
    if body then
        local lines = {}
        for _, rel in ipairs(OM.Changelog or {}) do
            lines[#lines + 1] = string.format("v%s  (%s) — %s", rel.version, rel.date or "", rel.title or "")
            for _, note in ipairs(rel.notes or {}) do
                lines[#lines + 1] = "  • " .. note
            end
            lines[#lines + 1] = ""
        end
        body:SetText(table.concat(lines, "\n"))
    end
    if OM.DB then
        OM.DB.lastNewsVersion = OM.Version
    end
    wnd:Show(true)
    wnd:ToFront()
end

function News.OpenAbout()
    local wnd = OM.Addon.wndNews
    if not wnd then return end
    local isDe = OM.IsGerman()
    local title = wnd:FindChild("NewsTitle")
    if title then
        title:SetText(isDe and ("WSMap v" .. OM.Version .. " — Über, Credits & Lizenzen") or ("WSMap v" .. OM.Version .. " — About, Credits & Licenses"))
    end
    local body = wnd:FindChild("NewsBody")
    if body then
        local txt = table.concat({
            "WSMap (formerly OpenMapWS)  v" .. tostring(OM.Version),
            "Author: AgeofHockA",
            isDe and "Nahtlose Planet-Nexus-Weltkarte für WildStar (APIVersion 16)."
                 or  "Seamless stitched Planet Nexus world map for WildStar (APIVersion 16).",
            "",
            "================================================================",
            "CREDITS",
            "================================================================",
            isDe and "• Inspiriert von OpenMap (World of Warcraft) — MIT License."
                 or  "• Inspired by OpenMap (World of Warcraft) — MIT License.",
            isDe and "• WSMap enthält KEINE extrahierten WildStar-/NCSOFT-/Carbine-Texturen."
                 or  "• WSMap contains NO extracted WildStar / NCSOFT / Carbine textures.",
            isDe and "• Alle Spiel-Karten & UI-Symbole werden zur Laufzeit direkt aus dem WildStar-Client geladen."
                 or  "• All in-game map art & UI sprites are loaded directly from the player's WildStar client at runtime.",
            "",
            "================================================================",
            "1) WSMap (OpenMapWS) — MIT License",
            "================================================================",
            "Copyright (c) 2026 AgeofHockA (WSMap contributors)",
            "",
            kMitBody,
            "",
            "================================================================",
            "2) OpenMap (Third-Party Notice) — MIT License",
            "================================================================",
            "Copyright (c) 2026 OpenMap contributors",
            "",
            kMitBody,
            "",
            "================================================================",
            "3) WildStar / NCSOFT / Carbine Studios",
            "================================================================",
            isDe and "WildStar sowie alle zugehörigen Namen, Logos und Grafiken sind Eigentum von NCSOFT / Carbine Studios. Unabhängiges Community-Addon."
                 or  "WildStar and all related names, logos, and artwork belong to NCSOFT / Carbine Studios. Independent community addon, not affiliated with or endorsed by NCSOFT.",
        }, "\n")
        body:SetText(txt)
    end
    wnd:Show(true)
    wnd:ToFront()
end
