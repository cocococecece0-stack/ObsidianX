#import "../Bridges/ObsidianX-Bridging-Header.h"
#import <Metal/Metal.h>
#include <mach/mach.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <math.h>

uint64_t OXFootprint(void) {
    task_vm_info_data_t vm = {0};
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&vm, &n) == KERN_SUCCESS ? vm.phys_footprint : 0;
}

// EGL 1.5 handles and attribute widths on ARM64. All calls are confined to the UI thread.
typedef void *OXEGLHandle;
typedef unsigned int Flag;
typedef struct {
    OXEGLHandle (*eglGetPlatformDisplay)(Flag, OXEGLHandle, const intptr_t *);
    Flag (*eglInitialize)(OXEGLHandle,int *,int *);
    Flag (*eglBindAPI)(Flag);
    Flag (*eglChooseConfig)(OXEGLHandle,const int *,OXEGLHandle *,int,int *);
    OXEGLHandle (*eglCreateWindowSurface)(OXEGLHandle,OXEGLHandle,OXEGLHandle,const int *);
    OXEGLHandle (*eglCreateContext)(OXEGLHandle,OXEGLHandle,OXEGLHandle,const int *);
    Flag (*eglMakeCurrent)(OXEGLHandle,OXEGLHandle,OXEGLHandle,OXEGLHandle);
    Flag (*eglSwapBuffers)(OXEGLHandle,OXEGLHandle);
    Flag (*eglDestroyContext)(OXEGLHandle,OXEGLHandle);
    Flag (*eglDestroySurface)(OXEGLHandle,OXEGLHandle);
    Flag (*eglTerminate)(OXEGLHandle);
    int (*eglGetError)(void);
    void (*glClearColor)(float,float,float,float);
    void (*glClear)(Flag);
    void (*glScissor)(int,int,int,int);
    void (*glEnable)(Flag);
    void (*glDisable)(Flag);
    Flag (*glGetError)(void);
} Dispatch;

@implementation OXSurface {
    OXEGLHandle _egl, _gl, _display, _surface, _context;
    CAMetalLayer *_layer;
    Dispatch _api;
    uint64_t _swaps;
}
- (uint64_t)swaps { return _swaps; }

- (NSString *)fail:(NSString *)message {
    int code = _api.eglGetError ? _api.eglGetError() : 0;
    [self stop];
    return [NSString stringWithFormat:@"%@ (EGL 0x%04x)", message, code];
}

- (NSString *)start:(CAMetalLayer *)layer backend:(NSString *)backend {
    NSAssert(NSThread.isMainThread, @"EGL thread");
    [self stop];
    _swaps = 0;
    NSString *name = @{@"ANGLE-Metal": @"libGLESv2.framework/libGLESv2",
                       @"GL4ES": @"libgl4es_114.dylib", @"MobileGLUES": @"libmobileglues.dylib"}[backend];
    if (!name) return @"Неизвестный рендерер.";
    _layer = layer;
    layer.device = MTLCreateSystemDefaultDevice();
    if (!layer.device) return [self fail:@"Metal недоступен"];
    layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    layer.framebufferOnly = NO;
    NSString *dir = NSBundle.mainBundle.privateFrameworksPath;
    _egl = dlopen([dir stringByAppendingPathComponent:@"libEGL.framework/libEGL"].fileSystemRepresentation,
                  RTLD_NOW | RTLD_LOCAL | RTLD_FIRST);
    if (!_egl) return [self fail:[NSString stringWithFormat:@"libEGL · %s", dlerror()]];
#define LOAD(h, f) do { _api.f = (__typeof__(_api.f))dlsym(h, #f); if (!_api.f) return [self fail:@#f]; } while(0)
    LOAD(_egl, eglGetError);
    LOAD(_egl, eglGetPlatformDisplay);
    LOAD(_egl, eglInitialize);
    LOAD(_egl, eglBindAPI);
    LOAD(_egl, eglChooseConfig);
    LOAD(_egl, eglCreateWindowSurface);
    LOAD(_egl, eglCreateContext);
    LOAD(_egl, eglMakeCurrent);
    LOAD(_egl, eglSwapBuffers);
    LOAD(_egl, eglDestroyContext);
    LOAD(_egl, eglDestroySurface);
    LOAD(_egl, eglTerminate);
    // EGL_PLATFORM_ANGLE_ANGLE / EGL_PLATFORM_ANGLE_TYPE_METAL_ANGLE.
    const intptr_t platform[] = {0x3203, 0x3489, 0x3038};
    _display = _api.eglGetPlatformDisplay(0x3202, NULL, platform);
    if (!_display || !_api.eglInitialize(_display, NULL, NULL) || !_api.eglBindAPI(0x30A0))
        return [self fail:@"eglInitialize failed"];
    const int attributes[] = {0x3033,4, 0x3040,0x40, 0x3024,8, 0x3023,8, 0x3022,8,
                              0x3021,8, 0x3025,24, 0x3026,8, 0x3038};
    int count = 0;
    OXEGLHandle config = NULL;
    if (!_api.eglChooseConfig(_display, attributes, &config, 1, &count) || !count)
        return [self fail:@"EGL config ES3"];
    _surface = _api.eglCreateWindowSurface(_display, config, (__bridge void *)layer, NULL);
    const int contextAttrs[] = {0x3098, 3, 0x3038};
    _context = _api.eglCreateContext(_display, config, NULL, contextAttrs);
    if (!_surface || !_context || !_api.eglMakeCurrent(_display, _surface, _surface, _context))
        return [self fail:@"EGL context"];
    if ([backend isEqualToString:@"MobileGLUES"]) {
        NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ObsidianMG"];
        setenv("MG_DIR_PATH", path.fileSystemRepresentation, 1);
    }
    _gl = dlopen([dir stringByAppendingPathComponent:name].fileSystemRepresentation, RTLD_NOW | RTLD_LOCAL | RTLD_FIRST);
    if (!_gl) return [self fail:[NSString stringWithFormat:@"%@ · %s", name, dlerror()]];
    LOAD(_gl, glClear);
    LOAD(_gl, glClearColor);
    LOAD(_gl, glEnable);
    LOAD(_gl, glDisable);
    LOAD(_gl, glScissor);
    LOAD(_gl, glGetError);
#undef LOAD
    return nil;
}

// Interactive calibration draws a movable reticle using the selected translator.
- (BOOL)drawX:(float)x y:(float)y action:(BOOL)action {
    if (!_context || !NSThread.isMainThread) return NO;
    int w = (int)_layer.drawableSize.width, h = (int)_layer.drawableSize.height;
    if (w <= 0 || h <= 0) return NO;
    _api.glDisable(0x0C11);
    _api.glClearColor(0.052, 0.05, 0.085, 1);
    _api.glClear(0x4000);
    _api.glEnable(0x0C11);
    int cx = (int)(w*x), cy = (int)(h*(1-y)), s = MAX(2, (int)_layer.contentsScale);
    _api.glClearColor(action ? 0.25 : 0.75, action ? 0.96 : 0.62, 1, 1);
    _api.glScissor(cx-10*s,cy-s,20*s,2*s);
    _api.glClear(0x4000);
    _api.glScissor(cx-s,cy-10*s,2*s,20*s);
    _api.glClear(0x4000);
    _api.glDisable(0x0C11);
    return _api.glGetError() == 0 && [self present];
}

- (BOOL)present {
    if (!NSThread.isMainThread || !_context || !_api.eglSwapBuffers(_display, _surface)) return NO;
    _swaps++;
    return YES;
}

- (void)stop {
    if (_display) {
        _api.eglMakeCurrent(_display, NULL, NULL, NULL);
        if (_gl) { dlclose(_gl); _gl = NULL; }
        if (_context) _api.eglDestroyContext(_display, _context);
        if (_surface) _api.eglDestroySurface(_display, _surface);
        _api.eglTerminate(_display);
    }
    if (_egl) dlclose(_egl);
    _api = (Dispatch){0};
    _egl = _surface = _context = _display = NULL;
    _layer = nil;
}
- (void)dealloc { [self stop]; }
@end
