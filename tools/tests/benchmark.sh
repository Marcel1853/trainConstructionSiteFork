#!/usr/bin/env bash
# Misst die UPS-Kosten der Mod mit dem Lasttest (tools/tests/tcs-loadtest).
# Aufruf: tools/tests/benchmark.sh [TICKS] [GIT_REF]
#   Ohne GIT_REF wird der Arbeitsstand gemessen, sonst dieser Stand aus Git.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MOD_DIR="$(cd "$HERE/../.." && pwd)"
TICKS="${1:-3600}"
REF="${2:-}"
FACTORIO="${FACTORIO:-/mnt/6459bc3a-dd91-42e5-8723-71427d99d0ba/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio}"
MODS_SOURCE="${MODS_SOURCE:-$HOME/.factorio/mods}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/mods" "$WORK/data"
if [ -n "$REF" ]; then
  mkdir -p "$WORK/old/trainConstructionSiteFork"
  git -C "$MOD_DIR" archive "$REF" | tar -x -C "$WORK/old/trainConstructionSiteFork"
  ln -s "$WORK/old/trainConstructionSiteFork" "$WORK/mods/trainConstructionSiteFork"
else
  ln -s "$MOD_DIR" "$WORK/mods/trainConstructionSiteFork"
fi
ln -s "$MODS_SOURCE/FactoryLib" "$WORK/mods/FactoryLib"
cp -r "$HERE/tcs-loadtest" "$WORK/mods/"

mkdir -p "$WORK/data/saves"
printf '[path]\nread-data=__PATH__executable__/../../data\nwrite-data=%s/data\n' "$WORK" > "$WORK/config.ini"
printf '{"name": "tcs-loadtest", "description": "", "auto_pause": false, "visibility": {"public": false, "lan": false}, "require_user_verification": false}' > "$WORK/server-settings.json"

# 1. Anlage aufbauen und speichern, damit der teure Aufbau-Tick nicht mitgemessen wird
"$FACTORIO" -c "$WORK/config.ini" --mod-directory "$WORK/mods" --create "$WORK/start.zip" > /dev/null 2>&1
"$FACTORIO" -c "$WORK/config.ini" --mod-directory "$WORK/mods" --start-server "$WORK/start.zip" \
  --server-settings "$WORK/server-settings.json" > "$WORK/server.out" 2>&1 &
PID=$!
for _ in $(seq 1 60); do sleep 1; grep -q "Saving finished" "$WORK/server.out" 2>/dev/null && break; done
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
SAVE="$(ls "$WORK"/data/saves/bench*.zip 2>/dev/null | head -1)"
[ -n "$SAVE" ] || { echo "Kein Spielstand gebaut:"; tail -10 "$WORK/server.out"; exit 1; }

# 2. Messen
OUT="$("$FACTORIO" -c "$WORK/config.ini" --mod-directory "$WORK/mods" --benchmark "$SAVE" --benchmark-ticks "$TICKS" 2>&1)"
grep -o "\[SELFTEST\].*" "$WORK/data/factorio-current.log" || true
echo "$OUT" | grep -i "avg\|Performed" || { echo "Keine Messwerte:"; echo "$OUT" | tail -10; exit 1; }
