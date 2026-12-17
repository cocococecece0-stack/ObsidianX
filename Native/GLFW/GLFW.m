#import <UIKit/UIKit.h>
#include <jni.h>
#include "OXHost.h"

// Amethyst JavaApp/src/lwjgl GLFW ABI. All callbacks are invoked by glfwPollEvents.
static OXHost host;
static void *current;
static double cursorX, cursorY;
static unsigned char *keys;
static jobject buffer;
static int entered;
void oxBind(OXHost value) { host = value; }
int pojavInit(int modern) { return host.owner != NULL; }
void *pojavCreateContext(void *share) { return host.context(host.owner); }
void *pojavGetCurrentContext(void) { return current; }
void pojavMakeCurrent(void *context) {
    current = host.current(host.owner, context != NULL) ? context : NULL;
}
void pojavSwapBuffers(void *window) { if (current) host.swap(host.owner); }
void pojavSwapInterval(int interval) { host.hint(host.owner, 0, interval); }
void pojavSetWindowHint(int key, int value) { host.hint(host.owner, key, value); }
void pojavTerminate(void) { if (current) pojavMakeCurrent(NULL); }
void *glfwGetCocoaWindow(void *window) { return NULL; } // UIKit has no NSWindow
void *glfwGetCocoaMonitor(void *monitor) { return NULL; }

#define CALLBACK(name) \
static jlong name; \
JNIEXPORT jlong JNICALL Java_org_lwjgl_glfw_GLFW_nglfwSet##name##Callback(JNIEnv *env,jclass cls,jlong win,jlong ptr) { \
    jlong old = name; name = ptr; return old; \
}
CALLBACK(Char)
CALLBACK(CharMods)
CALLBACK(CursorEnter)
CALLBACK(CursorPos)
CALLBACK(FramebufferSize)
CALLBACK(Key)
CALLBACK(MouseButton)
CALLBACK(Scroll)
CALLBACK(WindowSize)

JNIEXPORT jboolean JNICALL Java_org_lwjgl_glfw_GLFW_oxClosing(JNIEnv *env,jclass cls) {
    return host.closing(host.owner) ? JNI_TRUE : JNI_FALSE;
}
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_GLFW_nglfwSetShowingWindow(JNIEnv *env,jclass cls,jlong win) {
    if (buffer) { (*env)->DeleteGlobalRef(env, buffer); buffer = NULL; }
    keys = NULL;
    entered = 0;
    if (win) {
        jfieldID field = (*env)->GetStaticFieldID(env, cls, "keyDownBuffer", "Ljava/nio/ByteBuffer;");
        if (!field) return;
        jobject ref = (*env)->GetStaticObjectField(env,cls,field);
        buffer = (*env)->NewGlobalRef(env,ref);
        keys = (*env)->GetDirectBufferAddress(env,buffer);
    }
}
void pojavPumpEvents(void *window) {
    if (!entered && CursorEnter) {
        ((void(*)(void *,int))CursorEnter)(window,1);
        entered = 1;
    }
    int kind, code;
    double x,y;
    for (int i=0; i<512 && host.event(host.owner,&kind,&code,&x,&y); i++) {
        if (kind==1) {
            if (keys && code>=31 && code<348) keys[code-31] = (int)x;
            if (Key) ((void(*)(void *,int,int,int,int))Key)(window,code,0,(int)x,0);
        } else if (kind==2) {
            if (MouseButton) ((void(*)(void *,int,int,int))MouseButton)(window,code,(int)x,0);
        } else if (kind==3 || kind==4) {
            cursorX = kind==3 ? cursorX+x : x;
            cursorY = kind==3 ? cursorY+y : y;
            if (CursorPos) ((void(*)(void *,double,double))CursorPos)(window,cursorX,cursorY);
        } else if (kind==5 && Char) {
            ((void(*)(void *,unsigned))Char)(window,code);
        }
    }
}
void pojavRewindEvents(void) { entered = current ? entered : 0; }
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPos(JNIEnv *env,jclass cls,jlong win,jobject x,jobject y) {
    double *a=x ? (*env)->GetDirectBufferAddress(env,x) : NULL;
    double *b=y ? (*env)->GetDirectBufferAddress(env,y) : NULL;
    if(a)*a=cursorX;
    if(b)*b=cursorY;
}
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_GLFW_nglfwGetCursorPosA(JNIEnv *env,jclass cls,jlong win,jdoubleArray x,jdoubleArray y) {
    if(x)(*env)->SetDoubleArrayRegion(env,x,0,1,&cursorX);
    if(y)(*env)->SetDoubleArrayRegion(env,y,0,1,&cursorY);
}
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_GLFW_glfwSetCursorPos(JNIEnv *env,jclass cls,jlong win,jdouble x,jdouble y) {
    cursorX=x; cursorY=y;
}
JNIEXPORT void JNICALL Java_org_lwjgl_glfw_CallbackBridge_nativeSetGrabbing(JNIEnv *env,jclass cls,jboolean grab) {
    host.grab(host.owner,grab);
}
JNIEXPORT jstring JNICALL Java_org_lwjgl_glfw_CallbackBridge_nativeClipboard(JNIEnv *env,jclass cls,jint action,jbyteArray data) {
    @autoreleasepool {
        __block NSString *text = nil;
        if (action==2000 && data) {
            jsize size=(*env)->GetArrayLength(env,data);
            NSMutableData *bytes=[NSMutableData dataWithLength:size];
            (*env)->GetByteArrayRegion(env,data,0,size,bytes.mutableBytes);
            text=[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
        }
        void (^access)(void) = ^{
            if(action==2000 && text) UIPasteboard.generalPasteboard.string=text;
            if(action==2001) text=UIPasteboard.generalPasteboard.string;
        };
        if(NSThread.isMainThread) access(); else dispatch_sync(dispatch_get_main_queue(),access);
        if(!text) return NULL;
        NSMutableData *chars=[NSMutableData dataWithLength:text.length*sizeof(jchar)];
        [text getCharacters:chars.mutableBytes range:NSMakeRange(0,text.length)];
        return (*env)->NewString(env,chars.bytes,(jsize)text.length);
    }
}
