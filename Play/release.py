"""Integrate the Play 1.0 controls and runtime into the pinned source tree."""
from pathlib import Path
import shutil

def integrate(edit):
    native = Path("Natives")
    for name in ("OXVector.m", "OXEngine.h", "OXSceneView.h", "OXStudio.h", "OXStudio.m", "OXWork.h", "OXDiagnostic.h", "OXDiagnostic.m", "OXPolicy.h", "OXOverlay.m", "OXTheme.h", "OXCatalog.m", "OXCatalog.h"):
        shutil.copyfile(Path(__file__).with_name(name), native / name)

    def change(file, a, b):
        edit(str(native / file), a, b)

    change("CMakeLists.txt", '"-framework WebKit"', '"-framework ImageIO"\n  "-framework WebKit"')

    def replace(file, start, end, body):
        text = (native / file).read_text(encoding="utf8")
        i = text.index(start)
        change(file, text[i:text.index(end, i)], body)

    change("CMakeLists.txt", "  OXSettings.m", "  OXSettings.m\n  OXStudio.m\n  OXOverlay.m\n  OXVector.m\n  OXDiagnostic.m\n  OXCatalog.m")
    change("LauncherSplitViewController.m", "self.delegate = self;", """self.delegate = self;
    self.presentsWithGesture = NO;
    self.displayModeButtonVisibility = UISplitViewControllerDisplayModeButtonVisibilityNever;
    self.preferredDisplayMode = UISplitViewControllerDisplayModeSecondaryOnly;""")
    replace("LauncherSplitViewController.m", "    BOOL isPortrait = size.height > size.width;", "\n}", """
    self.preferredDisplayMode = UISplitViewControllerDisplayModeSecondaryOnly;""")
    change("LauncherPreferences.m", '#import "LauncherPreferences.h"', '#import "LauncherPreferences.h"\n#import "OXPolicy.h"')
    replace("LauncherPreferences.m", "    NSDictionary *pref = getPrefObject(@\"java.java_homes\");",
            "#pragma mark Renderer", '''    NSString *root = [NSBundle.mainBundle.bundlePath stringByAppendingPathComponent:@"java_runtimes"];
    if ([defaultJRETag isEqual:@"execute_jar"]) minVersion = MAX(17, minVersion);
    return OXFindHome(root, minVersion);
}

''')
    change("egl_bridge.m", "    br_swap_buffers();", """    extern void OXDidSwap(void);
    br_swap_buffers();
    OXDidSwap();""")
    surface = "SurfaceViewController.m"
    change(surface, '#import "authenticator/BaseAuthenticator.h"', '#import "authenticator/BaseAuthenticator.h"\n#import "OXPolicy.h"')
    change(surface, '    [self launchMinecraft];', '''    extern void OXAttachMeter(UIView *);
    OXAttachMeter(self.view);
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(oxQuick:) name:@"OXQuickCommand" object:nil];
    if (!OXInt(@"ox.streamer",0) && PLProfiles.current.selectedProfileName) {
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSString *name = PLProfiles.current.selectedProfileName;
        [defaults setObject:name forKey:@"ox.recent"];
        [NSNotificationCenter.defaultCenter postNotificationName:@"OXDidPlay" object:nil];
        NSMutableArray *items = [[defaults stringArrayForKey:@"ox.history"] mutableCopy] ?: [NSMutableArray array];
        [items removeObject:name];
        [items insertObject:name atIndex:0];
        if (items.count > 8) [items removeObjectsInRange:NSMakeRange(8,items.count-8)];
        [defaults setObject:items forKey:@"ox.history"];
    }
    [self launchMinecraft];''')
    change(surface, '@implementation SurfaceViewController\n', '''@implementation SurfaceViewController
- (void)oxQuick:(NSNotification *)event {
    if (!self.view.window || !isGrabbing || OXInt(@"ox.streamer",0) || !OXInt(@"ox.sendCommand",0)) return;
    NSString *command = event.object;
    if (![command isKindOfClass:NSString.class] || command.length > 48 ||
        [command rangeOfString:@"^/(rtp|spawn|home|back|help|tp [A-Za-z0-9_]{1,16})$" options:NSRegularExpressionSearch].length != command.length || !command.length) return;
    static NSTimeInterval last;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (now-last < .5) return;
    last = now;
    CallbackBridge_nativeSendKey(84,0,1,0);
    CallbackBridge_nativeSendKey(84,0,0,0);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,250*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (!self.view.window || isGrabbing || UIApplication.sharedApplication.applicationState != UIApplicationStateActive || OXInt(@"ox.streamer",0)) return;
        for (NSUInteger i=0;i<command.length;i++) CallbackBridge_nativeSendChar([command characterAtIndex:i]);
        CallbackBridge_nativeSendKey(GLFW_KEY_ENTER,0,1,0);
        CallbackBridge_nativeSendKey(GLFW_KEY_ENTER,0,0,0);
    });
}
''')
    change(surface, '        launchJVM(', '''        if (minVersion <= 0) minVersion = (int)OXJavaForVersion(self.metadata[@"inheritsFrom"] ?: self.metadata[@"id"]);
        launchJVM(''')
    change("MinecraftOptionUtils.m", '#import "MinecraftOptionUtils.h"', '#import "MinecraftOptionUtils.h"\n#import "OXPolicy.h"\n#import "OXEngine.h"')
    change("MinecraftOptionUtils.m", '    [options save];', '''    NSString *custom=[options.optionsPath stringByAppendingString:@".ox-graphics"];
    if (OXApplyLight(OXInt(@"ox.light",0),[NSFileManager.defaultManager fileExistsAtPath:custom])) {
        NSString *backup = [options.optionsPath stringByAppendingString:@".pre-obsidian"];
        NSFileManager *fm = NSFileManager.defaultManager;
        if ([fm fileExistsAtPath:options.optionsPath] && ![fm fileExistsAtPath:backup]) {
            [fm copyItemAtPath:options.optionsPath toPath:backup error:nil];
        }
        [options setKey:@"graphicsMode" value:@"0"];
        [options setKey:@"fancyGraphics" value:@"false"];
        [options setKey:@"particles" value:@"2"];
        [options setKey:@"renderClouds" value:@"false"];
        [options setKey:@"entityShadows" value:@"false"];
        [options setKey:@"renderDistance" value:[@(OXInt(@"ox.chunks",4)) stringValue]];
        [options setKey:@"simulationDistance" value:@"5"];
        [options setKey:@"mipmapLevels" value:@"0"];
        [options setKey:@"biomeBlendRadius" value:[@(OXInt(@"ox.blend",0)) stringValue]];
        [options setKey:@"entityDistanceScaling" value:[NSString stringWithFormat:@"%.2f",OXInt(@"ox.entities",75)/100.0]];
        [options setKey:@"ao" value:OXInt(@"ox.ao",0) ? @"true" : @"false"];
    }
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    NSInteger fps = [prefs integerForKey:@"ox.video.fps"];
    if (fps >= 10 && fps <= 260) [options setKey:@"maxFps" value:@(fps).stringValue];
    NSNumber *master = [prefs objectForKey:@"ox.video.volume"];
    if (master && master.doubleValue >= 0 && master.doubleValue <= 100)
        [options setKey:@"soundCategory_master" value:@(master.doubleValue/100.0).stringValue];
    NSString *language = [prefs stringForKey:@"ox.video.lang"];
    if (language.length && [@[@"en_us",@"ru_ru",@"uk_ua",@"es_es",@"de_de"] containsObject:language])
        [options setKey:@"lang" value:language];
    [options save];''')
    nav = "LauncherNavigationController.m"
    change(nav, '    NSString *versionId = PLProfiles.current.profiles[self.versionTextField.text][@"lastVersionId"];',
           '    NSString *versionId = PLProfiles.current.selectedProfile[@"lastVersionId"];')
    # Modern Fabric profiles inherit the full vanilla arguments. Combine rather than dropping either list.
    utils = "MinecraftResourceUtils.m"
    change(utils, '    inheritsFrom[@"arguments"] = json[@"arguments"];', '''
    if (json[@"arguments"]) {
        NSMutableDictionary *args = [inheritsFrom[@"arguments"] mutableCopy] ?: [NSMutableDictionary new];
        for (NSString *key in @[@"jvm",@"game"]) {
            NSArray *base = args[key] ?: @[];
            args[key] = [base arrayByAddingObjectsFromArray:json[@"arguments"][key] ?: @[]];
        }
        inheritsFrom[@"arguments"] = args;
    }''')
    change(utils, 'if ([libAdded[@"name"] hasPrefix:libName])', 'if ([libAddedName isEqual:libName])')
    dl = "MinecraftResourceDownloadTask.m"
    change(dl, '#import "OXLocal.h"', '''#import "OXLocal.h"
#import "OXCatalog.h"
#import "OXPolicy.h"''')
    change(dl, '    if (!OXVanillaURL(source)) {', '''    if (!OXVanillaURL(source) && !(OXRepositories(source).count && sha.length==40)) {''')
    change(dl, '@"Недоступный источник %@ для %@. Выберите Vanilla 1.20.5."', 'OXText(@"Unsupported source %@ for %@")')
    change(dl, '    if (getPrefBool(@"general.check_sha")) {', '    if (sha.length == 40 || getPrefBool(@"general.check_sha")) {')
    change(dl, '    for (NSString *name in assets[@"objects"]) {', '    for (NSString *name in assets[@"objects"]) @autoreleasepool {')
    change(dl, '    for (NSDictionary *library in self.metadata[@"libraries"]) {', '    for (NSDictionary *library in self.metadata[@"libraries"]) @autoreleasepool {')
    change(dl, '    NSData *data = [NSData dataWithContentsOfFile:path];', '    NSData *data = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:nil];')
    change(dl, '            NSArray *libTasks = [self downloadClientLibraries];', '''            dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0), ^{
            NSDictionary *failure=OXResolveLibraries(self.metadata[@"libraries"], self.progress);
            if (self.progress.cancelled) return;
            if (failure) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [self.progress cancel];
                    self.handleError();
                    [NSNotificationCenter.defaultCenter postNotificationName:@"OXLibraryMissing" object:failure];
                });
                return;
            }
            NSArray *libTasks = [self downloadClientLibraries];''')
    change(dl, '            [self.metadata removeObjectForKey:@"assetIndexObj"];', '''            [self.metadata removeObjectForKey:@"assetIndexObj"];
            });''')
    change(dl, '            artifact[@"sha1"] = library[@"checksums"][0];',
           '            artifact[@"sha1"] = library[@"sha1"] ?: [library[@"checksums"] firstObject];')
    change(dl, '            if (inheritsFromDict) {', '''            if (inheritsFromDict[@"NSErrorObject"] || !inheritsFromDict) {
                [self finishDownloadWithErrorString:@"Отсутствует базовая версия Minecraft. Сначала загрузите её через каталог."];
                return;
            }
            if (inheritsFromDict) {''')
    change(dl, '            version = (id)[MinecraftResourceUtils findVersion:json[@"inheritsFrom"] inList:remoteVersionList];',
           '''            version = (id)[MinecraftResourceUtils findVersion:json[@"inheritsFrom"] inList:remoteVersionList];
            if (!version) { completionBlock(); return; }''')
    change(dl, '    NSString *sha = url.stringByDeletingLastPathComponent.lastPathComponent;', '    NSString *sha = version[@"sha1"] ?: url.stringByDeletingLastPathComponent.lastPathComponent;')

    # Original GLFW wait functions return immediately. Sleep only for waits requested by the game.
    shutil.copyfile(Path(__file__).with_name("OXWait.h"), native / "OXWait.h")
    glfw = "../JavaApp/src/lwjgl/org/lwjgl/glfw/GLFW.java"
    replace(glfw, "    public static void glfwWaitEvents() {}", "    public static int glfwGetInputMode", '''
    private static native void oxWait(double seconds);
    private static native void oxWake();
    private static final boolean oxIdle = !Boolean.getBoolean("obsidian.legacyWait");

    public static void glfwWaitEvents() {
        glfwWaitEventsTimeout(0.05);
    }

    public static void glfwWaitEventsTimeout(double timeout) {
        if (!oxIdle) return;
        if (timeout > 0 && Double.isFinite(timeout)) oxWait(timeout);
        glfwPollEvents();
    }

    public static void glfwPostEmptyEvent() { oxWake(); }

''')
    bridge = "input_bridge_v3.m"
    change(bridge, '#include "jni.h"', '''#include "jni.h"
#include "OXWait.h"
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_GLFW_oxWait(JNIEnv *env, jclass clazz, jdouble t) { OXWait(t); }
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_GLFW_oxWake(JNIEnv *env, jclass clazz) { OXWake(); }
''')
    # Drain a snapshot. Do not erase key releases posted during callback dispatch.
    change(bridge, 'void pojavPumpEvents(void* window) {', '''
static pthread_mutex_t oxQueue = PTHREAD_MUTEX_INITIALIZER;
static GLFWInputEvent oxBatch[8000];
static size_t oxCount;
static BOOL oxDrained;

void pojavPumpEvents(void* window) {''')
    replace(bridge, '    //__android_log_print(ANDROID_LOG_INFO, "input_bridge_v3", "pojavPumpevents', '    if((cLastX != cursorX', '''
    if (!oxDrained) {
        pthread_mutex_lock(&oxQueue);
        oxCount = atomic_exchange_explicit(&eventCounter, 0, memory_order_acq_rel);
        if (oxCount) memcpy(oxBatch, events, oxCount*sizeof(GLFWInputEvent));
        pthread_mutex_unlock(&oxQueue);
        oxDrained = YES;
    }
    size_t counter = oxCount;
''')
    change(bridge, 'GLFWInputEvent event = events[i];','GLFWInputEvent event = oxBatch[i];')
    change(bridge, '''    atomic_store_explicit(&eventCounter, counter, memory_order_release);
}
void pojavRewindEvents() {
    atomic_store_explicit(&eventCounter, 0, memory_order_release);''','''}
void pojavRewindEvents() {
    oxDrained = NO;''')
    src = native / bridge
    body = src.read_text(encoding="utf8")
    begin = "    size_t counter = atomic_load_explicit(&eventCounter, memory_order_acquire);"
    signal = "    atomic_store_explicit(&eventCounter, counter, memory_order_release);"
    if body.count(signal) != 2 or body.count(begin) != 2:
        raise ValueError("Input bridge changed")
    body = body.replace(begin, "    pthread_mutex_lock(&oxQueue);\n" + begin)
    src.write_bytes(body.replace(signal, signal + "\n    pthread_mutex_unlock(&oxQueue);\n    OXWake();").encode())
    change(bridge, '    if (!isUseStackQueueCall) {\n        GLFW_invoke_CursorPos', '    OXWake();\n    if (!isUseStackQueueCall) {\n        GLFW_invoke_CursorPos')
    change("JavaLauncher.m", '    margv[++margc] = "-Xms128M";', '''
    if ([NSUserDefaults.standardUserDefaults boolForKey:@"ox.legacyWait"])
        margv[++margc] = "-Dobsidian.legacyWait=true";
    if (!launchJar) {
        NSString *custom = [PLProfiles resolveKeyForCurrentProfile:@"javaArgs"];
        for (NSString *option in OXWorkerArguments(OXBudget(),custom))
            margv[++margc] = option.UTF8String;
    }
    margv[++margc] = "-Xms128M";''')
    change("LauncherProfilesViewController.m", '@"lastVersionId": @"latest-release"', '@"lastVersionId": @"1.20.5"')
    change("LauncherProfilesViewController.m", 'self.title = localize(@"Profiles", nil);','self.title = @"Инстансы и загрузчики";')
    from performance import integrate_perf
    integrate_perf(change, replace)

    button = "customcontrols/ControlButton.m"
    change(button, "    self.frame = CGRectMake(propX, propY, propW, propH);", """    if (self.properties[@"oxAngle"]) self.transform=CGAffineTransformIdentity;
    self.frame = CGRectMake(propX, propY, propW, propH);""")
    change(button, "    self.layer.borderWidth = propStrokeWidth;", """    self.layer.borderWidth = propStrokeWidth;
    if (self.properties[@"oxAngle"] && !isControlModifiable) {
        if ([self.properties[@"oxHex"] boolValue]) {
            UIBezierPath *outline=[UIBezierPath bezierPath];
            for (int i=0;i<6;i++) {
                CGFloat a=M_PI*i/3;
                CGPoint point=CGPointMake(propW*(1+cos(a))/2,propH*(1+sin(a))/2);
                if (i==0) [outline moveToPoint:point]; else [outline addLineToPoint:point];
            }
            [outline closePath];
            CAShapeLayer *mask=[CAShapeLayer layer];
            mask.frame=self.bounds; mask.path=outline.CGPath; self.layer.mask=mask;
        }
        self.transform=CGAffineTransformMakeRotation([self.properties[@"oxAngle"] doubleValue]*M_PI/180);
    }""")
    change(button, "- (BOOL)canSnap:(ControlButton *)button {", """- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (![super pointInside:point withEvent:event]) return NO;
    if (!self.properties[@"oxAngle"] || isControlModifiable) return YES;
    if ([self.layer.mask isKindOfClass:CAShapeLayer.class])
        return CGPathContainsPoint(((CAShapeLayer *)self.layer.mask).path,NULL,point,NO);
    return [[UIBezierPath bezierPathWithRoundedRect:self.bounds cornerRadius:self.layer.cornerRadius] containsPoint:point];
}

- (BOOL)canSnap:(ControlButton *)button {""")
    change(surface, """- (void)executebtn_down:(ControlButton *)sender
{
    if(self.shouldTriggerHaptic) {""", """- (void)executebtn_down:(ControlButton *)sender
{
    NSString *command=sender.properties[@"oxCommand"];
    if ([command isKindOfClass:NSString.class] && command.length) {
        extern void OXRunMacro(NSString *,double);
        OXRunMacro(command,[sender.properties[@"oxCooldown"] doubleValue]);
        return;
    }
    NSArray *sequence=sender.properties[@"oxSequence"];
    if ([sequence isKindOfClass:NSArray.class] && sequence.count<=4) {
        __weak ControlButton *source=sender;
        for (NSUInteger i=0;i<sequence.count;i++) {
            NSNumber *key=sequence[i];
            if (![key isKindOfClass:NSNumber.class] || key.intValue<32 || key.intValue>348) continue;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,i*90*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                if (!source.window || source.hidden || UIApplication.sharedApplication.applicationState!=UIApplicationStateActive) return;
                CallbackBridge_nativeSendKey(key.intValue,0,1,0);
                CallbackBridge_nativeSendKey(key.intValue,0,0,0);
            });
        }
    }
    if(self.shouldTriggerHaptic && (!sender.properties[@"oxHaptic"] || [sender.properties[@"oxHaptic"] boolValue])) {""")
    change(surface, "CGRectContainsPoint(button.frame, location)", "[button pointInside:[button convertPoint:location fromView:button.superview] withEvent:nil]")

    # Observe only game-originated coordinate copies, never read the system clipboard.
    change("ios_uikit_bridge.m", "            UIPasteboard.generalPasteboard.string = @(copySrcC);", """
            jsize count=(*env)->GetArrayLength(env,copySrc);
            if (count>0 && !copySrcC[count-1]) count--;
            NSString *text=[[NSString alloc] initWithBytes:copySrcC length:count encoding:NSUTF8StringEncoding];
            if (text) {
                UIPasteboard.generalPasteboard.string=text;
                if (text.length<220 && [text hasPrefix:@"/execute in "] && [text containsString:@" run tp @s "]) {
                    dispatch_async(dispatch_get_main_queue(), ^{
                        [NSNotificationCenter.defaultCenter postNotificationName:@"OXGamePosition" object:text];
                    });
                }
            }""")
