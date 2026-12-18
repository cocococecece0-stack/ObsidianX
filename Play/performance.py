"""Play patches for the pinned input, logging and JVM code."""
def integrate_perf(change, replace):
    edges = "SurfaceViewController+Navigation.m"
    change(edges, '#import "SurfaceViewController.h"', '#import "SurfaceViewController.h"\n#import "OXPolicy.h"')
    replace(edges, '- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {', '- (BOOL)prefersStatusBarHidden {', """
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures {
    if (!self.menuView.hidden) return UIRectEdgeNone;
    return OXInt(@"ox.guardSwipe",0) ? UIRectEdgeBottom | UIRectEdgeRight : UIRectEdgeNone;
}
- (BOOL)prefersHomeIndicatorAutoHidden {
    return self.menuView.hidden && !OXInt(@"ox.guardSwipe",0);
}

""")
    surface = "SurfaceViewController.m"
    change(surface, '@property(nonatomic) id controllerConnectCallback, controllerDisconnectCallback;',
           '''@property(nonatomic) id controllerConnectCallback, controllerDisconnectCallback;
@property(nonatomic,strong) CADisplayLink *oxInput;''')
    change(surface, '#import "OXPolicy.h"', '#import "OXDiagnostic.h"')
    change(surface, '@implementation SurfaceViewController', '''@implementation SurfaceViewController
- (void)dealloc {
    [_oxInput invalidate];
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    if (_controllerConnectCallback) [center removeObserver:_controllerConnectCallback];
    if (_controllerDisconnectCallback) [center removeObserver:_controllerDisconnectCallback];
    if (_mouseConnectCallback) [center removeObserver:_mouseConnectCallback];
    if (_mouseDisconnectCallback) [center removeObserver:_mouseDisconnectCallback];
}
- (void)oxSyncInput {
    BOOL gyro = getPrefBool(@"control.gyroscope_enable") && getPrefInt(@"control.gyroscope_sensitivity") > 0;
    self.oxInput.paused = !OXNeedsInputTicks(gyro,GCController.controllers.count);
}
''')
    change(surface, '    [displayLink addToRunLoop:', '''    self.oxInput = displayLink;
    [self oxSyncInput];
    [displayLink addToRunLoop:''')
    change(surface, '    [KeyboardInput initKeycodeTable];', '''    [KeyboardInput initKeycodeTable];
    __weak SurfaceViewController *oxOwner = self;''')
    for device in ("Mouse connected", "Mouse disconnected", "Controller connected", "Controller disconnected"):
        needle = '        NSLog(@"Input: ' + device + '!");'
        change(surface, needle, '''        SurfaceViewController *self = oxOwner;
        if (!self) return;
''' + needle)
    change(surface, '@"controll.hardware_hide"', '@"control.hardware_hide"')
    change(surface, '        [ControllerInput registerControllerCallbacks:controller];',
           '''        [ControllerInput registerControllerCallbacks:controller];
        self.oxInput.paused = NO;''')
    change(surface, '        [ControllerInput unregisterControllerCallbacks:controller];',
           '''        [ControllerInput unregisterControllerCallbacks:controller];
        [self oxSyncInput];''')
    change(surface, '    BOOL gyroEnabled = ', '    [self oxSyncInput];\n    BOOL gyroEnabled = ')
    ctrl = "input/ControllerInput.m"
    marker = '+ (void)unregisterControllerCallbacks:(GCController *)controller {'
    change(ctrl, marker, marker + '\n    lastXValue = lastYValue = lastFrameTime = 0;')
    change(ctrl, 'CGFloat deltaTimeScale = (frameTime - lastFrameTime) /',
           'CGFloat deltaTimeScale = MIN(frameTime - lastFrameTime,0.05) /')
    change("input/GyroInput.m", 'CGFloat deltaTimeScale = (frameTime - lastFrameTime) /',
           'CGFloat deltaTimeScale = MIN(frameTime - lastFrameTime,0.05) /')

    # Bound memory used by the non-terminating pipe reader. The kernel retains writes
    # on process exit. Forcing a device flush on every message stalls chatty mods.
    replace("main.m", '        static BOOL filteredSessionID;', '        [file closeFile];', r'''        ssize_t rsize;
        char buf[8192];
        while (1) {
            rsize = read(pfd[0], buf, sizeof(buf)-1);
            if (rsize < 0 && errno == EINTR) continue;
            if (rsize <= 0) break;
            @autoreleasepool {
                buf[rsize] = '\0';
                char *sessionID = strstr(buf, "(Session ID is ");
                if (sessionID) {
                    size_t available = sizeof(buf) - (size_t)(sessionID-buf);
                    snprintf(sessionID, available, "(hidden)\n");
                    rsize = strlen(buf);
                }
                if ([NSUserDefaults.standardUserDefaults boolForKey:@"ox.streamer"]) continue;
                if (canAppendToLog) [PLLogOutputView appendToLog:@(buf) ?: @""];
                [file writeData:[NSData dataWithBytes:buf length:rsize] error:nil];
            }
        }
''')
    change("main.m", '#import "PLLogOutputView.h"', '#import "PLLogOutputView.h"\n#include <errno.h>')
    log = "PLLogOutputView.m"
    change(log, '#import "utils.h"', '#import "utils.h"\n#import "OXDiagnostic.h"')
    replace(log, '- (void)actionShareLatestlog {', '- (void)actionStartStopLogOutput {',
            '''- (void)actionShareLatestlog {
    OXShareDiagnostics(currentVC(), self.navigationBar);
}

''')
    replace(log, '        NSString *linesStr = [NSString stringWithContentsOfFile:latestlogPath',
            '        NSArray *lines = [linesStr', '''        NSString *linesStr = OXLogPart(@(getenv("AME_HOME")),latestlogPath,NO);
''')
    change("input_bridge_v3.m", '#include "OXWait.h"', '''#include "OXWait.h"
double OXReadWaitMS(unsigned *calls) { return OXConsumeWaitMS(calls); }''')
    j = "JavaLauncher.m"
    change(j, '#import "JavaLauncher.h"', '#import "JavaLauncher.h"\n#import "OXDiagnostic.h"\n#import <os/proc.h>')
    change(j, '    if (!validateVirtualMemorySpace(allocmem)) {',
           '''    if (!launchJar && getPrefBool(@"java.auto_ram")) {
        NSProcessInfo *p=NSProcessInfo.processInfo;
        OXResources plan=OXPlan(p.physicalMemory>>20,(int)p.processorCount,(int)p.thermalState);
        uint64_t available=os_proc_available_memory()>>20;
        allocmem=OXAutoHeap(plan,allocmem,available);
        NSLog(@"[ObsidianX] headroom %llu MiB, automatic Xmx %d MiB",available,allocmem);
        if (allocmem<=0) {
            UIKit_returnToSplitView();
            showDialog(@"ObsidianX", @"Мало памяти для игры. Закройте другие приложения и повторите запуск.");
            return 1;
        }
    }
    if (!launchJar) OXRecordLaunch(gameDir, PLProfiles.current.selectedProfile[@"lastVersionId"], javaHome, allocmem, width, height);
    if (!validateVirtualMemorySpace(allocmem)) {''')
    change(j, '    return pJLI_Launch(++margc, margv,','    int oxExitCode = pJLI_Launch(++margc, margv,')
    change(j, 'JNI_TRUE, JNI_FALSE, JNI_TRUE);', '''JNI_TRUE, JNI_FALSE, JNI_TRUE);
    if (!launchJar) OXRecordExit(oxExitCode);
    return oxExitCode;''')
