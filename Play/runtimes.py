"""Download fixed iOS OpenJDK distributions before the Amethyst build."""
from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import hashlib
import shutil
import subprocess
import zipfile

pins = {
    8: ("20260712", "d39b627dfd96ef0224da3f36641c127da875c801a06ad4beceef02bd38807c59"),
    17: ("20260708", "75e19f724afb6ffc86635fcbccc43e1e8b7345f0794261c745b16678561fe76f"),
    21: ("20260708", "64043966e5e67e47bd244bb1e27f52367895674699f46693703ebd9a120b73fa"),
    25: ("20260710", "3686cc278ff2d394b13cc449907259596451829bab0187786264c598dd6bd888"),
}

def fetch(v):
    day, sha = pins[v]
    path = Path(f"runtime-{v}.zip")
    subprocess.run(["curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "--retry", "3",
                    "--max-time", "300", f"https://assets.angelauramc.dev/openjdk/ios-arm64/jre{v}-ios-aarch64.zip",
                    "-o", str(path)], check=True)
    if hashlib.sha256(path.read_bytes()).hexdigest() != sha:
        raise ValueError(f"SHA-256 mismatch for Java {v}")
    with zipfile.ZipFile(path) as z, z.open(f"jre{v}-ios-arm64-{day}-release.tar.xz") as src:
        with Path(f"runtime-{v}.tar.xz").open("wb") as dst:
            shutil.copyfileobj(src, dst)
    print("Verified", v, sha)

if __name__ == "__main__":
    with ThreadPoolExecutor(3) as pool:
        list(pool.map(fetch, pins))
