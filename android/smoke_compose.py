"""Exercise the installed debug APK, not a preview composition."""
from pathlib import Path
import re
import os
import shlex
import json
import uuid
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

def seed_debug_emulator():
    # Disposable data for visual regression only. Never write to a physical device.
    if os.environ.get("GITHUB_ACTIONS") != "true" or adb("shell", "getprop", "ro.kernel.qemu").strip() != b"1":
        return
    package = "dev.obsidianx.play"

    def shell(*args):
        return adb("shell", "run-as", package, *args)

    root = "files/instances/"
    listing = shell("ls", "-1", root).decode()
    ids = re.findall(r"(?m)^[a-f0-9-]{36}$", listing.replace("\r", ""))
    assert ids, listing
    instance = next(i for i in ids if json.loads(shell("cat", root+i+"/instance.json"))["loader"] == "Fabric")
    base = root + instance
    for name in ["Creative", "Survival"]:
        folder = root + str(uuid.uuid4())
        meta = dict(name=name, game="1.20.5", loader="Vanilla")
        shell("mkdir", "-p", folder + "/mods")
        shell("sh", "-c", shlex.quote("echo " + shlex.quote(json.dumps(meta)) + " > " + folder + "/instance.json"))
    for name in ["Creative", "Hardcore", "Survival"]:
        shell("mkdir", "-p", base + "/saves/" + name)
        shell("touch", base + "/saves/" + name + "/level.dat")
    shell("touch", base + "/mods/check.jar.disabled")
    adb("shell", "am", "force-stop", package)
    adb("shell", "am", "start", "-W", "-n", package + "/.MainActivity")
    time.sleep(4)
    return True

try:
    seeded = seed_debug_emulator()
    find("Minecraft: Java Edition")
    capture("home")
    for page, content, title in [
        ("Instances & Versions", "options.txt", "collection"),
        ("Servers", "Server modes", "servers"),
        ("Mods & Packs", "Texture packs", "mods"),
        ("Build workshop", "Modpacks", "workshop"),
        ("Controls & Layout", "Onscreen Touch", "touch"),
        ("Edit Layout", "Control Studio", "controls"),
        ("Chat command", "/", "chat"),
        ("Saves & Worlds", "Backup" if seeded else "saves/", "worlds"),
        ("Custom Theme", "Color Presets", "theme"),
        ("Skin studio", "3D", "skins"),
        ("3D", "2D", "skin3d"),
        ("Cosmetics", "Crystal", "accessories"),
        ("Crown", "Wings", "crown"),
        ("Direct Connect", "Server address", "direct"),
        ("Settings", "RU", "settings"),
        ("Storage Doctor", "Import CSV", "diagnostics"),
    ]:
        tap(page)
        find(content)
        if title == "mods" and seeded:
            find("check.jar")
        capture(title)
        if title in {"workshop", "chat", "crown", "direct", "diagnostics"}:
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
