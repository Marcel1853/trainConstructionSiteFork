#!/usr/bin/env bash
# Migrationstest: 0.5.7 (aus Git) erzeugt einen Spielstand mit kaputten Builder-Daten,
# danach lädt die aktuelle Version ihn (Lua-Migration läuft) und prüft die Daten.
# Aufruf: [TESTMOD=…] tools/tests/migration.sh [ALTE_VERSION_GIT_REF]   (Standard: v0.5.7, tcs-migrationtest)
# Controller-Lebenspunkte: TESTMOD=tcs-migration-health tools/tests/migration.sh v0.5.9
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MOD_DIR="$(cd "$HERE/../.." && pwd)"
REF="${1:-v0.5.7}"
TESTMOD="${TESTMOD:-tcs-migrationtest}"
FACTORIO="${FACTORIO:-/mnt/6459bc3a-dd91-42e5-8723-71427d99d0ba/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio}"
MODS_SOURCE="${MODS_SOURCE:-$HOME/.factorio/mods}"

WORK="$(mktemp -d)"; [ -n "${KEEP:-}" ] && echo "Arbeitsordner: $WORK"
trap '[ -n "${KEEP:-}" ] || rm -rf "$WORK"' EXIT
mkdir -p "$WORK/mods" "$WORK/data/saves" "$WORK/old/trainConstructionSiteFork"
git -C "$MOD_DIR" archive "$REF" | tar -x -C "$WORK/old/trainConstructionSiteFork"
ln -s "$WORK/old/trainConstructionSiteFork" "$WORK/mods/trainConstructionSiteFork"
ln -s "$MODS_SOURCE/FactoryLib" "$WORK/mods/FactoryLib"
cp -r "$HERE/$TESTMOD" "$WORK/mods/"
printf '[path]\nread-data=__PATH__executable__/../../data\nwrite-data=%s/data\n' "$WORK" > "$WORK/config.ini"
F=("$FACTORIO" -c "$WORK/config.ini" --mod-directory "$WORK/mods")
# Ohne Spieler pausiert ein Server sonst; nicht öffentlich, nicht im LAN
printf '{"name": "tcs-migrationtest", "description": "", "auto_pause": false, "visibility": {"public": false, "lan": false}, "require_user_verification": false}' > "$WORK/server-settings.json"

# 1. Alte Version: Karte erzeugen, als Server laufen lassen, bis der Testmod gespeichert hat
"${F[@]}" --create "$WORK/start.zip" > /dev/null 2>&1
"${F[@]}" --start-server "$WORK/start.zip" --server-settings "$WORK/server-settings.json" > "$WORK/server.out" 2>&1 &
PID=$!
for _ in $(seq 1 60); do
  sleep 1
  grep -q "Saving finished" "$WORK/server.out" 2>/dev/null && break
done
kill "$PID" 2>/dev/null; wait "$PID" 2>/dev/null || true
grep -o "\[SELFTEST\].*" "$WORK/server.out" "$WORK/data/factorio-current.log" 2>/dev/null | sed "s/^[^:]*://" | sort -u || true
SAVE="$(ls "$WORK"/data/saves/migration*.zip 2>/dev/null | head -1)"
[ -n "$SAVE" ] || { echo "Kein Spielstand gespeichert:"; tail -20 "$WORK/server.out"; exit 1; }

# 2. Neue Version: Spielstand laden (Migration) und prüfen
rm "$WORK/mods/trainConstructionSiteFork"
ln -s "$MOD_DIR" "$WORK/mods/trainConstructionSiteFork"
"${F[@]}" --benchmark "$SAVE" --benchmark-ticks 200 > /dev/null 2>&1 || true
LOG="$WORK/data/factorio-current.log"
grep -o "\[SELFTEST\].*" "$LOG" || echo "Keine [SELFTEST]-Zeilen – Log prüfen."
grep -B2 -A12 "Error" "$LOG" | head -30 || true
