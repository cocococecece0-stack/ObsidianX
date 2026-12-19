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
             CFBundleShortVersionString="1.1504", CFBundleVersion="1504", CFBundleName="ObsidianX", CFBundleExecutable="ObsidianX", UIRequiresFullScreen=True, MinimumOSVersion="16.0", NSSupportsLiveActivities=True)
plist["UIAppFonts"] = list(dict.fromkeys(plist.get("UIAppFonts", []) + ["Monocraft.ttf","Monocraft-Bold.ttf"]))
plist["CFBundleURLTypes"][0].update(CFBundleURLName="dev.obsidianx.play", CFBundleURLSchemes=["obsidianxplay"])
for key in ["UISupportedInterfaceOrientations", "UISupportedInterfaceOrientations~ipad"]:
    plist[key] = ["UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight"]
plist["NSLocalNetworkUsageDescription"]="ObsidianX использует локальную сеть для поиска серверов игры."
plist["NSMicrophoneUsageDescription"]="Микрофон используется модами голосового чата."
info.write_bytes(plistlib.dumps(plist, sort_keys=False))
# Only allow fixed widget actions. External links cannot select servers, files or command lines.
edit("Natives/SceneDelegate.m", "@implementation SceneDelegate", """@implementation SceneDelegate
- (void)scene:(UIScene *)scene openURLContexts:(NSSet<UIOpenURLContext *> *)contexts {
    NSString *url=contexts.anyObject.URL.absoluteString;
    if ([url isEqual:@"obsidianxplay://last"] || [url isEqual:@"obsidianxplay://favorite"]) {
        [NSUserDefaults.standardUserDefaults setObject:@{@"last":@([url hasSuffix:@"//last"]),@"time":NSDate.date} forKey:@"ox.widget.request"];
    }
}""")
edit("Natives/SceneDelegate.m", "    launchInitialViewController(self.window);", """    [self scene:scene openURLContexts:connectionOptions.URLContexts];
    launchInitialViewController(self.window);""")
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
from direct_connect import integrate_direct_connect
integrate(edit)
integrate_direct_connect(edit)
edit("Natives/SurfaceViewController.m", 'resolutionScale = getPrefFloat(@"video.resolution") / 100.0;',
     'resolutionScale = OXRenderScale((int)getPrefFloat(@"video.resolution")) / 100.0;')
edit("Natives/SurfaceViewController.m", '    [super viewDidLoad];', '    OXSetDrawPolicy();\n    [super viewDidLoad];')
# The simulator job checks out only the launcher. The device job also builds MobileGlues.
mg = Path("Natives/external/MobileGlues/src/main/cpp/config/settings.cpp")
if mg.is_file():
    edit(mg, '#include "settings.h"', '#include "settings.h"\n#include <cstdlib>')
    edit(mg, '    global_settings.multidraw_mode = multidrawMode;',
         '''    if (multidrawMode == multidraw_mode_t::Auto && std::getenv("OX_A13_DRAW_ELEMENTS"))
        multidrawMode = multidraw_mode_t::DrawElements;
    global_settings.multidraw_mode = multidrawMode;''')
make = Path("Makefile").read_text(encoding="utf-8")
recipe = "jre: native\n"
for v in (8,17,21,25):
    dest = f"$(OUTPUTDIR)/java_runtimes/java-{v}-openjdk"
    recipe += f"\tmkdir -p {dest}\n\ttar -xf runtime-{v}.tar.xz -C {dest}\n"
    recipe += f"\tcp $(WORKINGDIR)/libawt_xawt.dylib {dest}/lib/\n"
edit("Makefile", make[make.index("jre: native"):make.index("dep_mg:")], recipe+"\n")
edit("Makefile", make[make.index("ifneq ($(call METHOD_DEPCHECK,ldid)"):make.index("ifneq ($(call METHOD_DEPCHECK,curl")], "")
edit("Makefile", make[make.index("\tldid -S $(OUTPUTDIR)/Payload/"):make.index("\tchmod -R 755 $(OUTPUTDIR)/Payload")], "")

# Keep Mach-O target names, JNI lookups and the bundle executable in sync.
for rel in ["Natives/CMakeLists.txt", "Makefile", "Natives/main.m", "Natives/JavaLauncher.m",
            "Natives/dyld_patch_platform.m", "JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java",
            "JavaApp/src/launcher/net/kdt/pojavlaunch/uikit/UIKit.java",
            "JavaApp/src/launcher/net/kdt/pojavlaunch/value/MinecraftAccount.java"]:
    src=Path(rel)
    data=src.read_text(encoding="utf8")
    if rel=="Natives/main.m":
        data=data.replace('isNotSandboxed ? @"/AngelAuraAmethyst":@""','isNotSandboxed ? @"/ObsidianX":@""')
    for token in ("AngelAuraAmethyst","Angel Aura Amethyst","Amethyst"):
        data=data.replace(token,"ObsidianX")
    src.write_bytes(data.encode("utf8"))
cover = root / "Play" / "Eclipse.png"
Path("Natives/resources/OXEclipse.png").write_bytes(cover.read_bytes())

Path("Natives/resources/OXShard.png").write_bytes((root/"Play"/"Shard.png").read_bytes())
Path("Natives/resources/OXSunset.png").write_bytes((root/"Play"/"Sunset.png").read_bytes())

for font,expected in {
    "Monocraft.ttf":"262e31822e0a75be567b02320bfa092143d871e8a273e529d1c5ab0c04cd215f",
    "Monocraft-Bold.ttf":"d5b840fa300981271fbccb2385e27f61f4220c6a81b497e60ff582a2ede5ce99",
    "Monocraft-OFL.txt":"f69c147003e052dbc9d96c40a9f73647e72766cfda95a597b94ed827fe25acb1"
}.items():
    data=(root/"SwiftUI16/Resources"/font).read_bytes()
    if hashlib.sha256(data).hexdigest()!=expected:
        raise SystemExit("Bad SHA256: "+font)
    (Path("Natives/resources")/font).write_bytes(data)
for ui in (root/"SwiftUI16/Resources").glob("OXUI*.png"):
    (Path("Natives/resources")/ui.name).write_bytes(ui.read_bytes())
Path("Natives/resources/OXFortress.png").write_bytes((root/"SwiftUI16/Resources/OXFortress.png").read_bytes())
# CMake's Makefiles generator cannot compile Swift directly. Link the whole-module object.
edit("Natives/CMakeLists.txt", "  LauncherNewsViewController.m", '''  LauncherNewsViewController.m
  "${CMAKE_CURRENT_LIST_DIR}/OXShell.o"''')
edit("Natives/CMakeLists.txt", '  "-framework UniformTypeIdentifiers"', '''  "-framework UniformTypeIdentifiers"
  "-framework SwiftUI"
  "-L$ENV{OX_SWIFT_LIB}"
  "-L${CMAKE_OSX_SYSROOT}/usr/lib/swift"
  "-Wl,-rpath,/usr/lib/swift"''')
edit("Natives/CMakeLists.txt", "-target arm64-apple-ios -mcpu", "-target arm64-apple-ios16.0 -mcpu")
