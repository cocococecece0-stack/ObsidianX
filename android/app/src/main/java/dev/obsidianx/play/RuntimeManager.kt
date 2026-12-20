package dev.obsidianx.play

import android.content.Context
import android.content.Intent
import android.os.Build
import android.system.Os
import android.system.OsConstants
import android.view.Surface
import java.io.File
import java.util.zip.ZipInputStream
import org.json.JSONArray
import net.kdt.pojavlaunch.utils.JREUtils
import org.lwjgl.glfw.CallbackBridge

class RuntimeManager(private val ctx:Context) {
    val nativeDir=File(ctx.applicationInfo.nativeLibraryDir)
    private val root=File(ctx.filesDir,"runtimes")
    private val common=File(root,"common")
    fun graphics(renderer:Renderer):Graphics {
        val gfx=RendererRegistry.select(renderer,nativeDir,File(ctx.filesDir,"renderers"))
        check(File(gfx.library).isFile && listOfNotNull(gfx.env["LIBGL_EGL"],gfx.env["LIBGL_GLES"]).all{File(it).isFile}){"Renderer unavailable"}
        return gfx
    }

    fun prepare(major:Int):File {
        require(major==17 || major==21)
        val abi=Build.SUPPORTED_ABIS.firstOrNull{it=="arm64-v8a" || it=="x86_64"} ?: error("Unsupported ABI")
        val prefix="runtime/$abi/$major"
        val sha=ctx.assets.open("$prefix.sha256").bufferedReader().use{it.readText().trim()}
        common.mkdirs()
        for(name in ctx.assets.list("runtime/common").orEmpty()){
            val jar=File(common,name)
            val raw=ctx.assets.open("runtime/common/$name").use{it.readBytes()}
            if(!jar.exists() || !jar.readBytes().contentEquals(raw)){
                val tmp=File.createTempFile("jar",".tmp",common)
                tmp.writeBytes(raw)
                check(tmp.setReadOnly() && tmp.renameTo(jar))
            }
        }
        val home=File(root,"java-$major")
        val marker=File(home,".version")
        if(marker.isFile && marker.readText()==sha && File(home,"lib/server/libjvm.so").isFile &&
            File(home,"lib/modules").isFile && File(home,"lib/libjli.so").isFile)return home
        val stage=File(root,"stage-$major")
        stage.deleteRecursively()
        check(stage.mkdirs())
        try {
            val actual=ctx.assets.open("$prefix.oxjre").digest("SHA-256")
            check(actual==sha){"Checksum mismatch"}
            ZipInputStream(ctx.assets.open("$prefix.oxjre").buffered()).use {zip->
                while(true){
                    val entry=zip.nextEntry ?: break
                    val out=File(stage,entry.name)
                    require(out.canonicalPath.startsWith(stage.canonicalPath+"/"))
                    out.parentFile!!.mkdirs()
                    out.outputStream().use{zip.copyTo(it,65536)}
                    if(out.extension=="so")check(out.setReadOnly())
                }
            }
            check(File(stage,"lib/modules").isFile && File(stage,"lib/server/libjvm.so").isFile)
            File(stage,".version").atomic(sha)
            val old=File(root,"old-$major")
            old.deleteRecursively()
            if(home.exists())check(home.renameTo(old))
            if(!stage.renameTo(home)){old.renameTo(home);error("JRE install")}
            old.deleteRecursively()
            return home
        } finally {stage.deleteRecursively()}
    }

    fun open(plan:LaunchPlan,c:Config,files:ClientFiles,home:File,gfx:Graphics) {
        val metrics=ctx.resources.displayMetrics
        fun scaled(n:Int)=((n*plan.scale/100) and -2).coerceAtLeast(2)
        val w=scaled(maxOf(metrics.widthPixels,metrics.heightPixels))
        val h=scaled(minOf(metrics.widthPixels,metrics.heightPixels))
        val argv=GameLauncherEngine.command(plan,files,ctx.filesDir,home,nativeDir,common,gfx,w,h)
        val pads=loadPads(File(ctx.filesDir,"layouts"),c,plan.layout?.name.orEmpty())
        val data=File(plan.directory,".ox-controls.json")
        data.atomic(JSONArray(pads.map{it.json()}).toString())
        ctx.startActivity(Intent(ctx,GameActivity::class.java).apply{
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra("argv",argv.toTypedArray())
            putExtra("dir",plan.directory.path)
            putExtra("home",home.path)
            putExtra("renderer",plan.renderer.name)
            putExtra("w",w);putExtra("h",h)
            putExtra("lang",c.language);putExtra("privacy",c.privacy)
            putExtra("alpha",c.alpha);putExtra("speed",c.sensitivity);putExtra("haptic",c.haptics)
        })
    }

    // Only called in :game. ART and HotSpot share one native window and file descriptors.
    fun run(intent:Intent,surface:Surface,ready:()->Unit):Int {
        val home=File(requireNotNull(intent.getStringExtra("home")))
        val dir=File(requireNotNull(intent.getStringExtra("dir")))
        val graphics=graphics(Renderer.valueOf(requireNotNull(intent.getStringExtra("renderer"))))
        val w=intent.getIntExtra("w",0)
        val h=intent.getIntExtra("h",0)
        val tmp=File(ctx.filesDir,"tmp").apply{mkdirs()}
        val log=File(dir,"logs/obsidian.log")
        log.parentFile!!.mkdirs()
        val fd=Os.open(log.path,OsConstants.O_CREAT or OsConstants.O_APPEND or OsConstants.O_WRONLY,384)
        try {Os.dup2(fd,1);Os.dup2(fd,2)} finally {Os.close(fd)}
        val paths="$home/lib/server:$home/lib:$nativeDir:"+File(ctx.filesDir,"renderers")+":/system/lib64:/vendor/lib64"
        val env=graphics.env+mapOf("JAVA_HOME" to home.path,"HOME" to dir.path,"TMPDIR" to tmp.path,
            "LD_LIBRARY_PATH" to paths,"MESA_GLSL_CACHE_DIR" to tmp.path,
            "AWTSTUB_WIDTH" to w.toString(),"AWTSTUB_HEIGHT" to h.toString())
        env.forEach{(k,v)->Os.setenv(k,v,true)}
        CallbackBridge.app=ctx.applicationContext
        // :game exits independently. No process-exit interception or ByteHook is needed.
        System.loadLibrary("pojavexec")
        System.loadLibrary("pojavexec_awt")
        JREUtils.setLdLibraryPath(paths)
        check(JREUtils.chdir(dir.path)==0)
        CallbackBridge.nativeSetUseInputStackQueue(true)
        CallbackBridge.nativeSendScreenSize(w,h)
        JREUtils.setupBridgeWindow(surface)
        fun load(path:String){check(JREUtils.dlopen(path)){"dlopen: "+path}}
        load(graphics.library)
        load("$home/lib/libjli.so")
        load("$home/lib/server/libjvm.so")
        for(name in listOf("verify","java","net","nio","awt","awt_headless","freetype","fontmanager")){
            val lib=File(home,"lib/lib$name.so")
            if(lib.isFile) JREUtils.dlopen(lib.path) else JREUtils.dlopen("$nativeDir/lib$name.so")
        }
        File(home,"lib").listFiles().orEmpty().filter{it.extension=="so"}.forEach{JREUtils.dlopen(it.path)}
        load("$nativeDir/libopenal.so")
        ready()
        return com.oracle.dalvik.VMLauncher.launchJVM(requireNotNull(intent.getStringArrayExtra("argv")))
    }
}
