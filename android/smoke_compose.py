"""Exercise the installed debug APK, not a preview composition."""
from pathlib import Path
import re
import subprocess
import time
import xml.etree.ElementTree as ET

def adb(*args):
    return subprocess.check_output(["adb", *args], timeout=30)

out = Path("screens")
out.mkdir(exist_ok=True)

def find(label):
    for attempt in range(5):
        adb("shell", "pidof", "dev.obsidianx.play")
        adb("shell", "uiautomator", "dump", "/sdcard/ox.xml")
        doc = ET.fromstring(adb("exec-out", "cat", "/sdcard/ox.xml"))
        for node in doc.iter("node"):
            if node.get("package") == "dev.obsidianx.play" and label in (node.get("text"), node.get("hint"), node.get("content-desc")):
                return node
        time.sleep(2)
    raise AssertionError((label, [n.get("text") for n in doc.iter("node") if n.get("text")]))

def capture(name):
    (out / (name + ".png")).write_bytes(adb("exec-out", "screencap", "-p"))

def tap(label):
    node = find(label)
    x, y, r, b = map(int, re.findall(r"\d+", node.get("bounds")))
    adb("shell", "input", "tap", str((x+r)//2), str((y+b)//2))
    time.sleep(2)

try:
    find("Minecraft: Java Edition")
    capture("home")
    for page, content, title in [
        ("Instances & Versions", "options.txt", "collection"),
        ("Mods & Packs", "Resource Packs", "mods"),
        ("Build workshop", "Modpacks", "workshop"),
        ("Controls & Layout", "Control Studio", "controls"),
        ("Chat command", "/", "chat"),
        ("Saves & Worlds", "saves/", "worlds"),
        ("Custom Theme", "Color Presets", "theme"),
        ("Skin studio", "3D", "skins"),
        ("3D", "2D", "skin3d"),
        ("Direct Connect", "Server address", "direct"),
        ("Settings", "RU", "settings"),
        ("Storage Doctor", "Import CSV", "diagnostics"),
    ]:
        tap(page)
        find(content)
        capture(title)
        if title in {"workshop", "chat", "skin3d", "direct", "diagnostics"}:
            tap("Back")
    tap("RU")
    find("Настройки")
    capture("ru")
    tap("UK")
    find("Налаштування")
    capture("uk")
except Exception:
    capture("failure")
    raise
