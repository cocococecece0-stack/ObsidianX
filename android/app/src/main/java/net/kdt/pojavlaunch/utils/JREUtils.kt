package net.kdt.pojavlaunch.utils

object JREUtils {
    @JvmStatic external fun setLdLibraryPath(path:String)
    @JvmStatic external fun chdir(path:String):Int
    @JvmStatic external fun dlopen(lib:String):Boolean
    @JvmStatic external fun setupBridgeWindow(surface:Any)
    @JvmStatic external fun releaseBridgeWindow()
}
