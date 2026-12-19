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
    # Load once per game. Hardware mapping is part of the selected OX layout.
    change(surface, '[KeyboardInput initKeycodeTable];', '''extern void OXLoadHardware(void);
    OXLoadHardware();
    extern void OXAttachCommands(UIView *);
    dispatch_async(dispatch_get_main_queue(), ^{ OXAttachCommands(self.view); });
    [KeyboardInput initKeycodeTable];''')
    change(ctrl, '    int keycode;', '''    int keycode = GLFW_KEY_UNKNOWN;
    extern int OXMapped(char,int);
    int mapped = OXMapped('g',controllerKeycode);
    if (mapped) {
        if (mapped<0) CallbackBridge_nativeSendMouseButton(-mapped-1,pressed,0);
        else CallbackBridge_nativeSendKey(mapped,0,pressed,0);
        return;
    }''')
    change(ctrl, 'if (xValue != 0 && yValue != 0)', 'if (xValue != 0 || yValue != 0)')
    for side,stick,other in [(0,'left','right'),(1,'right','left')]:
        head = 'gamepad.'+stick+'Thumbstick.valueChangedHandler = ^(GCControllerDirectionPad * _Nonnull dpad, float xValue, float yValue) {'
        change(ctrl,head, 'extern BOOL OXSwapSticks(void); extern void OXAxes(int,float *,float *);\n    (OXSwapSticks() ? gamepad.'+other+'Thumbstick : gamepad.'+stick+'Thumbstick).'+head.split('Thumbstick.')[1]+'\n        OXAxes(OXSwapSticks() ? '+str(1-side)+' : '+str(side)+', &xValue, &yValue);')
    change('input/KeyboardInput.m','int keycode = keycodeTable[key.keyCode];','''int keycode = keycodeTable[key.keyCode];
    extern int OXMapped(char,int);
    int mapped = OXMapped('k',keycode);
    if (mapped) {
        if (mapped<0) CallbackBridge_nativeSendMouseButton(-mapped-1,isDown,0);
        else CallbackBridge_nativeSendKey(mapped,0,isDown,modifiers);
        return YES;
    }''')
    change(surface,'[self sendTouchPoint:CGPointMake(deltaX, -deltaY)', '''extern void OXAxes(int,float *,float *);
        OXAxes(2,&deltaX,&deltaY);
        [self sendTouchPoint:CGPointMake(deltaX, -deltaY)''')
    for button in ('LEFT','RIGHT','MIDDLE','4 + i'):
        code='GLFW_MOUSE_BUTTON_'+button
        change(surface,'CallbackBridge_nativeSendMouseButton('+code+', pressed, 0);',f'''extern int OXMapped(char,int);
        int mapped=OXMapped('m',{code});
        if (mapped>0) CallbackBridge_nativeSendKey(mapped,0,pressed,0);
        else CallbackBridge_nativeSendMouseButton(mapped ? -mapped-1 : {code},pressed,0);''')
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
        allocmem=OXProfileHeap(plan,allocmem,available,(int)OXInt(@"ox.power",0));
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
