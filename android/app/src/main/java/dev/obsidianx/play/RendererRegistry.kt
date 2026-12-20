package dev.obsidianx.play

import java.io.File

data class Graphics(val library:String,val env:Map<String,String>)

object RendererRegistry {
    fun select(renderer:Renderer,lib:File,custom:File):Graphics {
        fun resolve(name:String)=File(lib,name).takeIf{it.isFile} ?: File(custom,name)
        val env=linkedMapOf("LIBGL_ES" to "3","LIBGL_MIPMAP" to "3","LIBGL_NORMALIZE" to "1",
            "LIBGL_NOINTOVLHACK" to "1","FORCE_VSYNC" to "false","POJAV_NATIVEDIR" to lib.path)
        val gl=when(renderer) {
            Renderer.GL4ES->{
                env["POJAV_RENDERER"]="opengles3"
                "libgl4es_114.so"
            }
            Renderer.LTW->{
                env["POJAV_RENDERER"]="opengles3_ltw"
                env["POJAVEXEC_EGL"]="libltw.so"
                "libltw.so"
            }
            Renderer.ANGLE->{
                env["POJAV_RENDERER"]="opengles3"
                env["EGL_PLATFORM"]="android"
                env["LIBGL_EGL"]=resolve("libEGL_angle.so").path
                env["LIBGL_GLES"]=resolve("libGLESv2_angle.so").path
                env["POJAVEXEC_EGL"]=env.getValue("LIBGL_EGL")
                "libgl4es_114.so"
            }
            Renderer.Zink->{
                env["POJAV_RENDERER"]="vulkan_zink"
                env["MESA_LOADER_DRIVER_OVERRIDE"]="zink"
                env["GALLIUM_DRIVER"]="zink"
                env["POJAV_ZINK_PREFER_SYSTEM_DRIVER"]="1"
                "libOSMesa.so"
            }
        }
        return Graphics(resolve(gl).path,env)
    }
}
