"""Apply the Android ARM64 preview to the pinned GPLv3 ZalithLauncher2 source."""
from pathlib import Path
import shutil

module = Path("ZalithLauncher")
def replace(file, old, new):
    s = file.read_text(encoding="utf8")
    if s.count(old) != 1:
        raise RuntimeError(f"Unexpected upstream in {file}: {old}")
    file.write_text(s.replace(old,new),encoding="utf8")

build = module/"build.gradle.kts"
replace(build,"applicationId = zalithPackageName",'applicationId = "dev.obsidianx.play"')
replace(build,'signingConfigs.getByName("debugBuild")','signingConfigs.getByName("debug")')
manifest = module/"src/main/AndroidManifest.xml"
for icon in ["@mipmap/ic_launcher_round","@mipmap/ic_launcher"]:
    replace(manifest, '"'+icon+'"','"@drawable/ox_mark"')
out = module/"src/main/res/drawable-nodpi/ox_mark.png"
out.parent.mkdir(exist_ok=True)
shutil.copyfile(Path(__file__).resolve().parents[1]/"Play/Mark.png",out)
launcher = module/"src/main/java/com/movtery/zalithlauncher/game/launch/Launcher.kt"
replace(launcher,'args.add("-XX:ActiveProcessorCount=${java.lang.Runtime.getRuntime().availableProcessors()}")','''val cores = java.lang.Runtime.getRuntime().availableProcessors()
        val budget = if (ramAllocation <= 1600) 3 else 4
        val visible = cores.coerceIn(1, budget)
        args.add("-XX:ActiveProcessorCount=$visible")
        if (args.none { it.startsWith("-Dmax.bg.threads=") })
            args.add("-Dmax.bg.threads=${(visible - 1).coerceAtLeast(1)}")''')
