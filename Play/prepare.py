"""Apply the ObsidianX Play delta to a clean, pinned Amethyst checkout."""
import hashlib
import json
import plistlib
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
rev = "f98c4133c72d39e06ceac42b57cc4477c52105fc"
if subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip() != rev:
    raise SystemExit("Wrong Amethyst revision")
for name, expected in json.loads((root / "Native/stack.lock.json").read_bytes()).items():
    data = subprocess.check_output(["git", "show", "HEAD:" + name])
    if hashlib.sha256(data).hexdigest() != expected:
        raise SystemExit("Bad SHA256: " + name)

def edit(file, before, after):
    path = Path(file)
    text = path.read_text(encoding="utf-8")
    if text.count(before) != 1:
        raise SystemExit("Unexpected upstream source: " + file)
    path.write_bytes(text.replace(before, after).encode())

info = Path("Natives/Info.plist")
plist = plistlib.loads(info.read_bytes())
plist.update(CFBundleDisplayName="ObsidianX", CFBundleIdentifier="dev.obsidianx.play",
             CFBundleShortVersionString="0.6.2", CFBundleVersion="62")
plist["CFBundleURLTypes"][0].update(CFBundleURLName="dev.obsidianx.play", CFBundleURLSchemes=["obsidianxplay"])
info.write_bytes(plistlib.dumps(plist, sort_keys=False))
from customize import customize
customize(edit)
edit("Natives/PLProfiles.m", '@"lastVersionId": @"latest-release"', '@"lastVersionId": @"1.20.5"')
for category, version in [("1_16_5_older", 8), ("1_17_newer", 17), ("execute_jar", 8)]:
    edit("Natives/PLPreferences.m", f'@"{category}": @"{version}"', f'@"{category}": @"21"')
for version in (8, 17):
    edit("Natives/PLPreferences.m", f'                @"{version}": @"internal",\n', "")
edit("Natives/CMakeLists.txt", "@executable_path/java_runtimes/java-8-openjdk/lib",
     "@executable_path/java_runtimes/java-21-openjdk/lib")
edit("Natives/LauncherNavigationController.m", "[super viewDidLoad];", """[super viewDidLoad];
    self.view.tintColor = [UIColor colorWithRed:0.68 green:0.48 blue:1 alpha:1];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;""")
edit("Natives/LauncherNavigationController.m", "- (void)launchMinecraft:(UIButton *)sender {", """
- (void)launchMinecraft:(UIButton *)sender {
    if (NSProcessInfo.processInfo.thermalState == NSProcessInfoThermalStateCritical) {
        UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"ObsidianX Play"
            message:@"iPhone перегрелся. Дайте ему остыть перед запуском игры."
            preferredStyle:UIAlertControllerStyleAlert];
        [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
        [self presentViewController:alert animated:YES completion:nil];
        return;
    }""")

# Keep native, Java, assets and payload recipes. Package only the independently verified JRE.
make = Path("Makefile").read_text(encoding="utf-8")
edit("Makefile", make[make.index("jre: native"):make.index("dep_mg:")],
     '''jre: native
\tmkdir -p $(OUTPUTDIR)/java_runtimes/java-21-openjdk
\ttar -xf runtime.tar.xz -C $(OUTPUTDIR)/java_runtimes/java-21-openjdk
\tcp $(WORKINGDIR)/libawt_xawt.dylib $(OUTPUTDIR)/java_runtimes/java-21-openjdk/lib/

''')
edit("Makefile", make[make.index("ifneq ($(call METHOD_DEPCHECK,ldid)"):make.index("ifneq ($(call METHOD_DEPCHECK,curl")], "")
edit("Makefile", make[make.index("\tldid -S $(OUTPUTDIR)/Payload/"):make.index("\tchmod -R 755 $(OUTPUTDIR)/Payload")], "")
