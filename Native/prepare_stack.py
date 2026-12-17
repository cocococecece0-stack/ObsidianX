"""Fetch the pinned Amethyst iOS stack and adapt the GLFW host name for ObsidianX."""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import urllib.request
import zipfile

REV = "f98c4133c72d39e06ceac42b57cc4477c52105fc"
ROOT = Path(__file__).resolve().parent
LOCK = json.loads((ROOT / "stack.lock.json").read_text())
CACHE, APP = map(Path, sys.argv[1:3])
OUT = APP / "Stack"
FRAMEWORKS = APP / "Frameworks"
for directory in (OUT, FRAMEWORKS):
    directory.mkdir(parents=True, exist_ok=True)

def get(name):
    file = CACHE / name
    file.parent.mkdir(parents=True, exist_ok=True)
    digest = LOCK[name]
    if not file.exists() or hashlib.sha256(file.read_bytes()).hexdigest() != digest:
        url = f"https://raw.githubusercontent.com/AngelAuraMC/Amethyst-iOS/{REV}/{name}"
        for retry in range(3):
            try:
                with urllib.request.urlopen(url, timeout=90) as response:
                    data = response.read()
                if hashlib.sha256(data).hexdigest() != digest:
                    raise ValueError("SHA-256: " + name)
                file.write_bytes(data)
                break
            except OSError:
                if retry == 2:
                    raise
    return file

with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
    files = list(pool.map(get, LOCK))
sources = []
jars = []
for f in files:
    if f.suffix == ".dylib":
        shutil.copyfile(f, FRAMEWORKS / f.name)
    if f.suffix == ".jar":
        if f.parent.name == "caciocavallo17":
            shutil.copyfile(f, OUT / f.name)
        else:
            jars.append(f)
    if f.name == "LICENSE":
        shutil.copyfile(f, OUT / "Amethyst-LICENSE")
    if f.suffix == ".java" and "lwjgl" in f.parts:
        text = f.read_text(encoding="utf8")
        text = text.replace("import android.util.*;", "").replace("import net.kdt.pojavlaunch.Tools;", "")
        text = text.replace("ArrayMap<", "LinkedHashMap<")
        text = text.replace("mGLFWWindowMap.keyAt(mGLFWWindowMap.size() - 1)",
                            "new ArrayList<>(mGLFWWindowMap.keySet()).get(mGLFWWindowMap.size() - 1)")
        text = text.replace('System.getenv("BUNDLE_PATH") + "/AngelAuraAmethyst"', 'System.getProperty("ox.glfw")')
        text = text.replace('"AngelAuraAmethyst"', '"ObsidianX"')
        if f.name == "GLFW.java":
            assert 'System.load(System.getProperty("ox.glfw"))' in text
            text = text.replace('return internalGetWindow(window).shouldClose;',
                                'return oxClosing() || internalGetWindow(window).shouldClose;')
            text = text.replace('private static native void nglfwSetShowingWindow',
                                'private static native boolean oxClosing();\n    private static native void nglfwSetShowingWindow')
        dest = CACHE / "adapted" / f.name
        dest.parent.mkdir(exist_ok=True)
        dest.write_text(text, encoding="utf8")
        sources.append(dest)

classes = CACHE / "classes"
classes.mkdir(exist_ok=True)
compiler = [os.environ.get("JAVAC", "javac"), "-encoding", "UTF-8", "-proc:none"]
if "ECJ" in os.environ:
    compiler = [os.environ["JAVA"], "-jar", os.environ["ECJ"], "-21", "-proc:none", "-encoding", "UTF-8"]
subprocess.run(compiler + ["-cp", os.pathsep.join(map(str, jars)), "-d", str(classes)] +
               list(map(str, sources)), check=True)
# The adapted GLFW classes must win over the stock Java bindings, including inner classes.
entries = {f.relative_to(classes).as_posix(): f.read_bytes() for f in classes.rglob("*.class")}
assert b"ox.glfw" in entries["org/lwjgl/glfw/GLFW.class"]
for jar in jars:
    with zipfile.ZipFile(jar) as z:
        for name in z.namelist():
            if not name.endswith("/") and not name.startswith("META-INF/") and name != "module-info.class":
                entries.setdefault(name, z.read(name))
with zipfile.ZipFile(OUT / "lwjgl-ios.jar", "w", compression=zipfile.ZIP_DEFLATED) as z:
    for name, data in sorted(entries.items()):
        z.writestr(name, data)
awt = (CACHE / "Natives/awt_xawt/xawt_fake.m").read_text().replace('"../jni.h"', '<jni.h>')
(CACHE / "awt.m").write_text(awt)
print("Verified", len(files), "Amethyst inputs and assembled", len(entries), "LWJGL entries")
