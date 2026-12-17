#import "../Bridges/ObsidianX-Bridging-Header.h"
#import <Metal/Metal.h>
#include <mach/mach.h>
#include <dlfcn.h>
#include <stdlib.h>
#include <math.h>
#include <stdatomic.h>
#include <pthread.h>
#include <unistd.h>
#include "../GLFW/OXHost.h"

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
    _Atomic(uint64_t) _swaps;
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
    if (!_context || !_api.eglSwapBuffers(_display, _surface)) return NO;
    _swaps++;
    return YES;
}


typedef struct { int kind, code; double x,y; } Event;
static pthread_mutex_t queueLock = PTHREAD_MUTEX_INITIALIZER;
static Event events[2048];
static unsigned head, tail;
static atomic_bool quitting, grabbed;
static atomic_int limit = 60;
static double lastSwap;
void OXClose(void) { quitting = 1; }
BOOL OXGrabbed(void) { return grabbed; }
void OXFrameLimit(int fps) { limit = MAX(1,fps); }
void OXEvent(int kind,int code,double x,double y) {
    pthread_mutex_lock(&queueLock);
    unsigned next=(tail+1)%2048;
    if (head != tail && (kind==3 || kind==4) && events[(tail+2047)%2048].kind==kind) {
        Event *e=&events[(tail+2047)%2048];
        e->x=kind==3 ? e->x+x : x;
        e->y=kind==3 ? e->y+y : y;
    } else if (next != head) {
        events[tail]=(Event){kind,code,x,y}; tail=next;
    } else { quitting=1; }
    pthread_mutex_unlock(&queueLock);
}
static int pollInput(void *owner,int *kind,int *code,double *x,double *y) {
    pthread_mutex_lock(&queueLock);
    int found=head!=tail;
    if(found) {
        Event e=events[head]; head=(head+1)%2048;
        *kind=e.kind; *code=e.code; *x=e.x; *y=e.y;
    }
    pthread_mutex_unlock(&queueLock);
    return found;
}
static void *windowHandle(void *p) { return p; }
static int bindContext(void *p,int attach) {
    int ok=[(__bridge OXSurface *)p attachGame:attach];
    if (!ok) quitting=1;
    return ok;
}
static int swapGame(void *p) {
    double delay=lastSwap+1.0/limit-CACurrentMediaTime();
    if(delay>0) usleep((useconds_t)(MIN(0.1,delay)*1000000));
    if(quitting || ![(__bridge OXSurface *)p present]) { quitting=1; return 0; }
    lastSwap=CACurrentMediaTime();
    return 1;
}
static int closing(void *p) { return quitting; }
static void grab(void *p,int on) { grabbed=on; }
static void hint(void *p,int key,int value) {
    if (!key && value>0) limit=MAX(1,MIN((int)limit,120/value));
}
- (BOOL)attachGame:(BOOL)attach {
    return _context && _api.eglMakeCurrent(_display,attach?_surface:NULL,attach?_surface:NULL,attach?_context:NULL);
}
- (NSString *)bindGame {
    if (![self attachGame:NO]) return @"EGL detach failed";
    NSString *path=[NSBundle.mainBundle.privateFrameworksPath stringByAppendingPathComponent:@"liboxglfw.dylib"];
    void *handle=dlopen(path.fileSystemRepresentation,RTLD_NOW|RTLD_GLOBAL);
    void (*bindHost)(OXHost)=handle ? (void (*)(OXHost))dlsym(handle,"oxBind") : NULL;
    if(!bindHost) return @"GLFW bridge unavailable";
    head=tail=0; quitting=0; grabbed=0; lastSwap=0;
    bindHost((OXHost){(__bridge void *)self,windowHandle,bindContext,swapGame,closing,pollInput,grab,hint});
    return nil;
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
