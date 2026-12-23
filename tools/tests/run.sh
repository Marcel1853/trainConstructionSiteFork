#!/usr/bin/env bash
# Selbsttest ohne Grafik: startet Factorio mit eigenem Datenordner (Spielerdaten bleiben unberührt),
# lädt Mod + FactoryLib + Testmod, erzeugt eine neue Karte und lässt N Ticks laufen.
# Aufruf: tools/tests/run.sh [TICKS] [TESTMOD]   (Standard: 3600, tcs-selftest)
# Der Testmod schreibt „[SELFTEST] PASS …“ / „[SELFTEST] FAIL …“ per log().
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
MOD_DIR="$(cd "$HERE/../.." && pwd)"
TICKS="${1:-7200}"
TESTMOD="${2:-tcs-selftest}"
FACTORIO="${FACTORIO:-/mnt/6459bc3a-dd91-42e5-8723-71427d99d0ba/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio}"
MODS_SOURCE="${MODS_SOURCE:-$HOME/.factorio/mods}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/mods" "$WORK/data"
ln -s "$MOD_DIR" "$WORK/mods/$(basename "$MOD_DIR")"
ln -s "$MODS_SOURCE/FactoryLib" "$WORK/mods/FactoryLib"
cp -r "$HERE/$TESTMOD" "$WORK/mods/"

printf '[path]\nread-data=__PATH__executable__/../../data\nwrite-data=%s/data\n' "$WORK" > "$WORK/config.ini"
# Fester Kartenstartwert: sonst sieht jeder Lauf anders aus und die Bots brauchen unterschiedlich lange
printf '{"seed": 1234567, "peaceful_mode": true}' > "$WORK/map-gen-settings.json"
"$FACTORIO" -c "$WORK/config.ini" --mod-directory "$WORK/mods" --map-gen-settings "$WORK/map-gen-settings.json" --create "$WORK/test.zip" > "$WORK/create.out" 2>&1 \
  || { echo "Karte erzeugen fehlgeschlagen:"; tail -30 "$WORK/create.out"; exit 1; }
"$FACTORIO" -c "$WORK/config.ini" --mod-directory "$WORK/mods" --benchmark "$WORK/test.zip" \
  --benchmark-ticks "$TICKS" > "$WORK/bench.out" 2>&1 || true

LOG="$WORK/data/factorio-current.log"
grep -o "\[SELFTEST\].*" "$LOG" || echo "Keine [SELFTEST]-Zeilen – Log prüfen."
grep -B2 -A12 "Error\|error while running" "$LOG" | head -40 || true
[ -n "${KEEP_LOG:-}" ] && cp "$LOG" "$KEEP_LOG"
echo "PASS: $(grep -c '\[SELFTEST\] PASS' "$LOG" || true)  FAIL: $(grep -c '\[SELFTEST\] FAIL' "$LOG" || true)"
