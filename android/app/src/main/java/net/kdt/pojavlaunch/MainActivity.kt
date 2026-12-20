package net.kdt.pojavlaunch

import org.lwjgl.glfw.CallbackBridge

// AWT JNI callbacks. Do not automatically open links from downloaded code.
object MainActivity {
    @JvmStatic fun openLink(link:String){CallbackBridge.accessAndroidClipboard(2000,link)}
    @JvmStatic fun querySystemClipboard(){
        AWTInputBridge.nativeClipboardReceived(CallbackBridge.accessAndroidClipboard(2001,null).orEmpty(),"text/plain")
    }
    @JvmStatic fun putClipboardData(text:String?,mime:String?){
        if(mime=="text/plain")CallbackBridge.accessAndroidClipboard(2000,text)
    }
}
object AWTInputBridge {
    @JvmStatic external fun nativeClipboardReceived(text:String,mime:String)
}
