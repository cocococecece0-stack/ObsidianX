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
             CFBundleShortVersionString="1.0", CFBundleVersion="100", UIRequiresFullScreen=True)
plist["CFBundleURLTypes"][0].update(CFBundleURLName="dev.obsidianx.play", CFBundleURLSchemes=["obsidianxplay"])
for key in ["UISupportedInterfaceOrientations", "UISupportedInterfaceOrientations~ipad"]:
    plist[key] = ["UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"]
info.write_bytes(plistlib.dumps(plist, sort_keys=False))
from customize import customize
customize(edit)
edit("Natives/PLProfiles.m", '@"lastVersionId": @"latest-release"', '@"lastVersionId": @"1.20.5"')
edit("Natives/PLPreferences.m", '@"21": @"internal"', '@"21": @"internal", @"25": @"internal"')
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

from release import integrate
integrate(edit)
make = Path("Makefile").read_text(encoding="utf-8")
recipe = "jre: native\n"
for v in (8,17,21,25):
    dest = f"$(OUTPUTDIR)/java_runtimes/java-{v}-openjdk"
    recipe += f"\tmkdir -p {dest}\n\ttar -xf runtime-{v}.tar.xz -C {dest}\n"
    recipe += f"\tcp $(WORKINGDIR)/libawt_xawt.dylib {dest}/lib/\n"
edit("Makefile", make[make.index("jre: native"):make.index("dep_mg:")], recipe+"\n")
edit("Makefile", make[make.index("ifneq ($(call METHOD_DEPCHECK,ldid)"):make.index("ifneq ($(call METHOD_DEPCHECK,curl")], "")
edit("Makefile", make[make.index("\tldid -S $(OUTPUTDIR)/Payload/"):make.index("\tchmod -R 755 $(OUTPUTDIR)/Payload")], "")
