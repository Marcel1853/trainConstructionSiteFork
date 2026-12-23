#!/usr/bin/env bash
# Grafischer Test (öffnet ein Factorio-Fenster, Steam fragt nach – wird mit
# steam-bestätigen.py bestätigt, Kopie aus UTLogistics/docs/werkzeuge/).
# Eigener Datenordner, die eigenen Factorio-Einstellungen werden nur gelesen. Die Mod wird kopiert und um eine
# Remote-Schnittstelle „tcs-test“ ergänzt, damit der Testmod echte Fensterklicks auslösen kann.
# Ergebnis: [TCSG]-Zeilen, Bilder nach docs/screenshots/<Datum>-grafik/. Beendet nur das eigene Factorio.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
MOD_DIR="$(cd "$HERE/../../.." && pwd)"
H="$HOME/.factorio"
F=/mnt/6459bc3a-dd91-42e5-8723-71427d99d0ba/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio
W="${WORK:-$HOME/.cache/tcs-grafik}"
pgrep -f "reaper SteamLaunch AppId=427520" > /dev/null && { echo "Ein anderes Factorio läuft noch."; exit 1; }
rm -rf "$W"; mkdir -p "$W/mods" "$W/data"
sed "s#^write-data=.*#write-data=$W/data#; s#^read-data=.*#read-data=__PATH__executable__/../../data#" "$H/config/config.ini" > "$W/config.ini"
cp "$H/mods/mod-settings.dat" "$W/mods/" 2>/dev/null || true
jq 'del(."service-token")' "$H/player-data.json" > "$W/data/player-data.json" 2>/dev/null || true
ln -s "$H/mods/FactoryLib" "$W/mods/FactoryLib"
mkdir "$W/mods/trainConstructionSiteFork"
rsync -a --exclude docs --exclude .git --exclude tools --exclude dist "$MOD_DIR/" "$W/mods/trainConstructionSiteFork/"
cat >> "$W/mods/trainConstructionSiteFork/control.lua" <<'L'
-- nur in der Testkopie: Fensterklicks für den grafischen Test
local function tcsFind(element, name)
  if element.name == name then return element end
  for _, child in pairs(element.children) do
    local found = tcsFind(child, name)
    if found then return found end
  end
end
local function tcsElement(playerIndex, name)
  local p = game.get_player(playerIndex)
  for _, root in pairs{p.gui.screen, p.gui.center, p.gui.left, p.gui.top, p.gui.relative} do
    local found = tcsFind(root, name)
    if found then return found end
  end
end
remote.add_interface("tcs-test", {
  has = function(playerIndex, name) return tcsElement(playerIndex, name) ~= nil end,
  click = function(playerIndex, name, item)
    local element = tcsElement(playerIndex, name)
    if not element then return false, "Element " .. name .. " fehlt" end
    if item then
      local found
      for i, text in pairs(element.items) do if text == item then found = i end end
      if not found then return false, "Eintrag " .. item .. " fehlt" end
      element.selected_index = found
    end
    Traindepot.Gui:onClickElement(element, playerIndex)
    Traincontroller.Gui:onClickElement(element, playerIndex)
    return true, name
  end,
})
L
cp -r "$HERE/tcs-grafiktest_0.0.1" "$W/mods/"
setsid nohup "$F" -c "$W/config.ini" --mod-directory "$W/mods" --load-scenario "tcs-grafiktest/tcs-grafiktest" > "$W/run.log" 2>&1 < /dev/null &
python3 "$HERE/steam-bestätigen.py" 90 "$W/config.ini" || true
for _ in $(seq 1 90); do
  grep -qE "TCSG\] fertig|Error while running|non-recoverable" "$W/data/factorio-current.log" 2>/dev/null && break
  sleep 5
done
sleep 3
grep -oE "\[TCSG\] .*" "$W/data/factorio-current.log" | grep -v "\] bild" || echo "Keine [TCSG]-Zeilen."
grep -A8 "Error while running" "$W/data/factorio-current.log" | head -12 || true
for p in $(pgrep -f "x64_/factorio -c $W/config.ini"); do kill -TERM "$p"; done
KEEP="$MOD_DIR/docs/screenshots/$(date +%F_%H%M)-grafik"
mkdir -p "$KEEP" && cp "$W/data/script-output/tcs-grafik/"*.png "$KEEP/" 2>/dev/null && echo "Bilder: $KEEP"
