"""Stage only the two exact Amethyst substitutions, outside the Java classpath."""
import hashlib
import json
from pathlib import Path
import urllib.request
import time

PIN = {
    "net/java/dev/jna/jna/5.13.0/jna-5.13.0.jar": (
        "1200e7ebeedbe0d10062093f32925a912020e747",
        "66d4f819a062a51a1d5627bffc23fac55d1677f0e0a1feba144aabdd670a64bb"),
    "org/ow2/asm/asm-all/5.0.4/asm-all-5.0.4.jar": (
        "e6244859997b3d4237a552669279780876228909",
        "f2f3a7e41674226013ba35dc6bdcb39c2cf6bf0baf7d367b94d8b91846136446"),
}

def stage(directory, upstream, cache=None):
    directory.mkdir(exist_ok=True, parents=True)
    mapping = {}
    for relative, (sha1, sha256) in PIN.items():
        url = "https://repo1.maven.org/maven2/" + relative
        if url not in upstream or sha1 not in upstream:
            raise ValueError("Amethyst library substitution changed")
        name = Path(relative).name
        if cache:
            data = (cache / name).read_bytes()
        else:
            for attempt, base in enumerate(("https://repo.maven.apache.org/maven2/",
                                            "https://repo1.maven.org/maven2/",
                                            "https://libraries.minecraft.net/")):
                try:
                    with urllib.request.urlopen(base + relative, timeout=45) as response:
                        data = response.read(3_000_000)
                    break
                except OSError:
                    if attempt == 2:
                        raise
                    time.sleep(1)
        if hashlib.sha256(data).hexdigest() != sha256 or hashlib.sha1(data).hexdigest() != sha1:
            raise ValueError(f"Invalid {name}")
        (directory / name).write_bytes(data)
        mapping[url] = dict(path=relative, sha1=sha1, sha256=sha256)
        print("Validated", name, sha256)
    (directory / "pins.json").write_text(json.dumps(mapping, sort_keys=True))

if __name__ == "__main__":
    stage(Path("Natives/resources/OXCompat"), Path("Natives/MinecraftResourceUtils.m").read_text())
