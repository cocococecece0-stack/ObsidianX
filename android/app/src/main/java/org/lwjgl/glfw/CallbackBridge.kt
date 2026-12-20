package org.lwjgl.glfw

import android.content.*

// Names and descriptors are part of the Pojav JNI ABI. Use its ordinary JNI dispatch table.
object CallbackBridge {
    lateinit var app:Context
    @Volatile var grabbed=false
    @JvmStatic fun onGrabStateChanged(state:Boolean){grabbed=state}
    @JvmStatic fun accessAndroidClipboard(action:Int,text:String?):String? {
        val service=app.getSystemService(ClipboardManager::class.java)
        if(action==2000 && text!=null)service.setPrimaryClip(ClipData.newPlainText("Minecraft",text))
        if(action==2001)return service.primaryClip?.getItemAt(0)?.text?.toString()
        return null
    }
    @JvmStatic external fun nativeSetUseInputStackQueue(queue:Boolean)
    @JvmStatic external fun nativeSendChar(ch:Char):Boolean
    @JvmStatic external fun nativeSendCharMods(ch:Char,mods:Int):Boolean
    @JvmStatic external fun nativeSendKey(key:Int,scan:Int,action:Int,mods:Int)
    @JvmStatic external fun nativeSendCursorPos(x:Float,y:Float)
    @JvmStatic external fun nativeSendMouseButton(button:Int,action:Int,mods:Int)
    @JvmStatic external fun nativeSendScroll(dx:Double,dy:Double)
    @JvmStatic external fun nativeSendScreenSize(w:Int,h:Int)
}
