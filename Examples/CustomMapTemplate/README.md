# Custom Map Template für OpenMapWS

Mit diesem Template kannst du jede eigene Karte (z. B. aus **ParaWorldEditor** oder für Private-Server) als eigenes WildStar-Addon an **OpenMap** andocken — ohne `OpenMap` selbst zu verändern.

## Dateien
- `toc.xml` — registriert das Custom-Addon.
- `CustomMapSprites.xml` — definiert eigene Texturen (`.tga`/`.tex`).
- `CustomMap.lua` — ruft `OpenMapAPI.RegisterCustomMap({...})` auf.

## Automatische Platzierung & Koordinaten
Lasse `compCx` und `compCy` einfach weg: OpenMap platziert deinen Kontinent **automatisch überlappungsfrei** neben Planet Nexus und erweitert die Weltgrenzen (`WORLD_W`/`WORLD_H`) dynamisch.

Exakte Welt-zu-Canvas-Formel:
- `canvasX = c.cx + (wx - c.wx0) * c.scale`
- `canvasY = c.cy + (wz - c.wz0) * c.scale`

## Optionale Streifen-Maskierung (ohne schwarze Box)
Wie bei `Farside` kannst du einer Zone `strips = { { "SpriteName", u0, v0, u1, v1 }, ... }` und dem Kontinent `noFrame = true` mitgeben — dann schwebt die Karte sauber frei im Raum.

## Automatische Erkennung aus dem Client
Unbekannte Zonen/Kontinente, die ein Private-Server über `MapZone`/`MapContinent` ausliefert, werden zusätzlich von `RuntimeData.lua` automatisch erkannt und registriert.
