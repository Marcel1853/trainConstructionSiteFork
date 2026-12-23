#!/usr/bin/env python3
"""Bestätigt die Steam-Abfrage „Starten Sie das Spiel mit benutzerdefinierten Argumenten“ beim Start eines Test-Factorio.

Aufruf: steam-bestätigen.py [Sekunden] [Muster]   (wartet höchstens so lange auf die Abfrage, Standard 90)
Muster: Teil der Befehlszeile des Test-Factorio (z. B. der config.ini-Pfad). Läuft es schon, ist keine Abfrage
mehr zu erwarten und das Skript hört sofort auf – sonst holte es Steam 90 Sekunden lang immer wieder nach vorn.
Holt Steam nach vorn und klickt auf „Fortfahren“ – nur wenn dort wirklich der blaue Knopf ist. Koordinaten gelten für
Steam in voller Größe auf 1920 × 1080. Bei anders langen Startbefehlen rutscht der Knopf etwas, deshalb die Suche in der Höhe.
"""
import subprocess, sys, time
from PIL import Image
from Xlib import X, display
from Xlib.ext import xtest

X_KNOPF, Y_KNOPF, SUCHE = 1015, 683, 90

def blau(p):
    return p[2] > 190 and p[0] < 90 and 90 < p[1] < 180

d = display.Display()
root = d.screen().root

def streifen():
    roh = root.get_image(X_KNOPF, Y_KNOPF - SUCHE, 1, 2 * SUCHE, X.ZPixmap, 0xFFFFFFFF)
    bild = Image.frombytes("RGB", (1, 2 * SUCHE), roh.data, "raw", "BGRX")
    return [Y_KNOPF - SUCHE + y for y in range(2 * SUCHE) if blau(bild.getpixel((0, y)))]

ende = time.time() + float(sys.argv[1] if len(sys.argv) > 1 else 90)
muster = sys.argv[2] if len(sys.argv) > 2 else None

def spiel_läuft():
    return muster is not None and subprocess.run(["pgrep", "-f", "x64_/factorio -c " + muster],
                                                 stdout=subprocess.DEVNULL).returncode == 0

while time.time() < ende:
    if spiel_läuft():
        print("Spiel läuft schon, keine Abfrage"); sys.exit(0)
    subprocess.run(["wmctrl", "-a", "Steam"])
    time.sleep(1.5)
    treffer = streifen()
    if 20 <= len(treffer) <= 45:
        xtest.fake_input(d, X.MotionNotify, x=1064, y=sum(treffer) // len(treffer)); d.sync(); time.sleep(0.2)
        xtest.fake_input(d, X.ButtonPress, 1); d.sync(); time.sleep(0.08)
        xtest.fake_input(d, X.ButtonRelease, 1); d.sync()
        print("bestätigt"); sys.exit(0)
    for _ in range(8):  # Steam nicht ständig nach vorn holen: höchstens alle ~10 Sekunden
        if spiel_läuft():
            print("Spiel läuft schon, keine Abfrage"); sys.exit(0)
        time.sleep(1)
print("keine Abfrage gefunden"); sys.exit(1)
