"""Stage the pinned, unmodified Pojav Android binaries. No client files in the APK."""
import hashlib
import io
import lzma
from pathlib import Path, PurePosixPath
import shutil
import subprocess
import tarfile
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "app/build/generated/pojav"
APK = ROOT / "build/gladiolus.apk"
URL = "https://github.com/PojavLauncherTeam/PojavLauncher/releases/download/gladiolus/PojavLauncher.apk"
SHA = "cc8479e1600e3a094d2184bbb88b19809ce41a0f8f7882aefd4527c9d032fc56"


def verify(path):
    return path.is_file() and hashlib.sha256(path.read_bytes()).hexdigest() == SHA


def put(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def runtime(apk, source, abi, arch, major, machine):
    dest = OUT / "assets/runtime" / abi / f"{major}.oxjre"
    dest.parent.mkdir(parents=True, exist_ok=True)
    entries = {}
    for part in ["universal", "bin-" + arch]:
        with tarfile.open(fileobj=io.BytesIO(lzma.decompress(apk.read(f"assets/components/{source}/{part}.tar.xz")))) as tar:
            for m in tar:
                if m.isreg() or m.issym() or m.islnk():
                    p = PurePosixPath(m.name)
                    if p.is_absolute() or ".." in p.parts:
                        raise ValueError(m.name)
                    entries[str(p)] = tar.extractfile(m).read()
    for name in ["lib/server/libjvm.so", "lib/libjli.so"]:
        check_elf(entries[name], machine)
    if f'JAVA_VERSION="{major}.' not in entries['release'].decode():
        raise ValueError("Wrong Java version")
    entries["lib/libawt_xawt.so"] = apk.read(f"lib/{abi}/libawt_xawt.so")
    with ZipFile(dest, "w", ZIP_DEFLATED, compresslevel=3) as out:
        for name, data in entries.items():
            out.writestr(name, data)
    put(dest.with_suffix(".sha256"), hashlib.sha256(dest.read_bytes()).hexdigest().encode())


def check_elf(data, machine):
    if data[:5] != b"\x7fELF\x02" or int.from_bytes(data[18:20], "little") != machine:
        raise ValueError("Wrong native ABI")


def prepare():
    APK.parent.mkdir(parents=True, exist_ok=True)
    if not verify(APK):
        tmp = APK.with_suffix(".part")
        subprocess.run(["curl", "-fLsS", "--retry", "3", "-o", str(tmp), URL], check=True)
        if not verify(tmp):
            raise ValueError("Pojav APK checksum mismatch")
        tmp.replace(APK)
    if OUT.exists():
        shutil.rmtree(OUT)
    with ZipFile(APK) as apk:
        for abi, arch, machine in [("arm64-v8a", "arm64", 183), ("x86_64", "x86_64", 62)]:
            for n in apk.namelist():
                if n.startswith("lib/" + abi + "/") and n.endswith(".so"):
                    if Path(n).name in {"libexithook.so", "libbytehook.so"}:
                        continue
                    data = apk.read(n)
                    check_elf(data, machine)
                    put(OUT / "jni" / abi / Path(n).name, data)
            for major, source in [(17, "jre-new"), (21, "jre-21")]:
                runtime(apk, source, abi, arch, major, machine)
        for n in apk.namelist():
            if n.startswith(("assets/components/lwjgl3/", "assets/components/caciocavallo17/")) and n.endswith(".jar"):
                put(OUT / "assets/runtime/common" / Path(n).name, apk.read(n))
            if n.startswith("assets/licenses/") and not n.endswith("/"):
                put(OUT / n, apk.read(n))
    put(OUT / "assets/licenses/PojavLauncher.txt", (ROOT / "RUNTIME.md").read_bytes())
    put(OUT / "assets/licenses/LGPL-3.0.txt", (ROOT / "Pojav-LICENSE").read_bytes())


if __name__ == "__main__":
    prepare()
