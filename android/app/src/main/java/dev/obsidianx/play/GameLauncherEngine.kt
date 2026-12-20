package dev.obsidianx.play

import java.io.File
import java.util.UUID
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*
import org.json.JSONObject
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.asStateFlow

enum class Renderer { GL4ES, LTW, ANGLE, Zink }
enum class Power(val label:String,val fps:Int,val scale:Int,val cores:Int,val renderer:Renderer) {
    COOL("Cool",45,75,2,Renderer.GL4ES), BALANCED("Balanced",60,85,3,Renderer.GL4ES),
    MAX("Maximum",60,100,6,Renderer.Zink)
}
data class Instance(val id:String,val name:String,val game:String,val loader:String) {
    fun json() = JSONObject().put("name",name).put("game",game).put("loader",loader)
    companion object {
        fun read(dir:File):Instance {
            val o = JSONObject(File(dir,"instance.json").readText())
            return Instance(dir.name,o.getString("name"),o.getString("game"),o.getString("loader"))
        }
    }
}
fun File.atomic(text:String) {
    parentFile!!.mkdirs()
    val tmp = File.createTempFile("write",".tmp",parentFile)
    try { tmp.writeText(text);Files.move(tmp.toPath(),toPath(),ATOMIC_MOVE,REPLACE_EXISTING) }
    finally { tmp.delete() }
}
fun options(dir:File,changes:Map<String,String>) {
    val live = File(dir,"options.txt")
    val copy = File(dir,"options.txt.pre-obsidian")
    val old = if(live.exists()) live.readText() else ""
    if(!copy.exists()) copy.atomic(old)
    live.atomic((old.lines().filter { it.isNotBlank() && it.substringBefore(':') !in changes } +
        changes.map { it.key+":"+it.value }).joinToString("\n",postfix="\n"))
}
data class LaunchPlan(val instance:Instance,val directory:File,val java:Int,val renderer:Renderer,
    val scale:Int,val fps:Int,val jvm:List<String>,val args:List<String>,val layout:File?,val skin:File?)
class GameLauncherEngine(private val app:LauncherApp?=null) {
    private val transfer=kotlinx.coroutines.flow.MutableStateFlow<Transfer?>(null)
    val progress=transfer.asStateFlow()
    companion object {
        fun maxHeap(ram:Long)=(ram*45/100).coerceIn(384,4096).toInt()
        fun classpath(glfw:File,files:ClientFiles)=(listOf(glfw)+files.jars).distinct().joinToString(File.pathSeparator){it.absolutePath}
        fun command(plan:LaunchPlan,files:ClientFiles,root:File,home:File,lib:File,common:File,graphics:Graphics,w:Int,h:Int):List<String> {
            val cacio=common.listFiles().orEmpty().filter{it.name.startsWith("cacio-")}.sorted().joinToString(":"){it.absolutePath}
            val game=plan.directory.absolutePath
            val opts=mutableListOf("java")
            opts+=plan.jvm
            opts+=listOf("-Djava.home=$home","-Duser.home=$game","-Djava.io.tmpdir="+File(root,"tmp"),
                "-Djava.library.path=$lib","-Djna.boot.library.path=$lib","-Dorg.lwjgl.librarypath=$lib",
                "-Dorg.lwjgl.opengl.libname="+graphics.library,"-Dorg.lwjgl.openal.libname=$lib/libopenal.so",
                "-Dorg.lwjgl.freetype.libname=$lib/libfreetype.so","-Dorg.lwjgl.vulkan.libname=libvulkan.so",
                "-Dpojav.path.minecraft=$game","-Dglfwstub.windowWidth=$w","-Dglfwstub.windowHeight=$h",
                "-Dglfwstub.initEgl=false","-Dlog4j2.formatMsgNoLookups=true","-Dos.name=Linux",
                "-Dloader.disable_forked_guis=true","-Djava.awt.headless=false","-Dcacio.managed.screensize="+w+"x"+h,
                "-Dcacio.font.fontmanager=sun.awt.X11FontManager","-Dcacio.font.fontscaler=sun.font.FreetypeFontScaler",
                "-Dawt.toolkit=com.github.caciocavallosilano.cacio.ctc.CTCToolkit",
                "-Djava.awt.graphicsenv=com.github.caciocavallosilano.cacio.ctc.CTCGraphicsEnvironment",
                "-Djava.system.class.loader=com.github.caciocavallosilano.cacio.ctc.CTCPreloadClassLoader",
                "-Xbootclasspath/a:$cacio")
            for(pkg in listOf("java.awt","java.awt.peer","sun.awt.image","sun.java2d","java.awt.dnd.peer","sun.awt","sun.awt.event","sun.awt.datatransfer","sun.font"))
                opts+="--add-exports=java.desktop/$pkg=ALL-UNNAMED"
            opts+="--add-exports=java.base/sun.security.action=ALL-UNNAMED"
            for(pkg in listOf("java.base/java.util","java.desktop/java.awt","java.desktop/sun.font","java.desktop/sun.java2d","java.base/java.lang.reflect","java.base/java.net"))
                opts+="--add-opens=$pkg=ALL-UNNAMED"
            if(plan.instance.loader=="Fabric") opts+=listOf("-XX:+UnlockDiagnosticVMOptions","-XX:-UseBASE64Intrinsics","-DFabricMcEmu= net.minecraft.client.main.Main ")
            opts+=listOf("-cp",classpath(File(common,"lwjgl-glfw-classes.jar"),files),files.main)
            opts+=plan.args
            opts+=listOf("--assetsDir",File(root,"minecraft/assets").path,"--assetIndex",files.index,
                "--accessToken","0","--userType","legacy","--versionType","release","--width",w.toString(),"--height",h.toString())
            return opts+files.args
        }
    }
    fun plan(root:File,config:Config,game:Instance,ram:Long,address:String?):LaunchPlan {
        val dir = File(root,"instances/"+game.id)
        val p = game.game.split('.').map { it.toInt() }
        val java = when {
            p.first() >= 26 -> 25
            p[1] >= 21 || (p[1]==20 && p.getOrElse(2){0}>=5) -> 21
            p[1] >= 17 -> 17
            else -> 8
        }
        val heap = (config.heap.takeIf{it>0} ?: (ram*35/100).toInt()).coerceIn(384,maxHeap(ram))
        val jvm = listOf("-Xmx"+heap+"M","-XX:ActiveProcessorCount="+minOf(config.power.cores,Runtime.getRuntime().availableProcessors()))
        val uuid = UUID.nameUUIDFromBytes(("OfflinePlayer:"+config.player).toByteArray()).toString()
        val args = mutableListOf("--gameDir",dir.path,"--username",config.player,"--uuid",uuid,"--version",game.game)
        if(address!=null) {
            val host = ServerStatus.parse(address)
            if(p.first()>=26 || p[1]>=20) args += listOf("--quickPlayMultiplayer",address)
            else args += listOf("--server",host.name,"--port",host.port.toString())
        }
        return LaunchPlan(game,dir,java,config.renderer,config.scale,config.fps,jvm,args,
            config.layout.takeIf { it.isNotEmpty() }?.let { File(root,"layouts/"+it) }?.takeIf { it.isFile },
            File(dir,"skin.png").takeIf { it.isFile })
    }
    suspend fun launch(plan:LaunchPlan,c:Config)=coroutineScope {
        val context=requireNotNull(app)
        val log=File(plan.directory,"logs/obsidian.log")
        log.parentFile!!.mkdirs()
        if(log.exists())log.renameTo(File(log.parentFile,"obsidian.previous.log"))
        log.writeText("ObsidianX · "+plan.instance.game+" · "+plan.renderer+" · Java "+plan.java+"\n")
        try {
            check(plan.java in setOf(17,21) && plan.instance.loader in listOf("Vanilla","Fabric")){"Unsupported version"}
            val runtime=RuntimeManager(context)
            val gfx=runtime.graphics(plan.renderer)
            transfer.value=Transfer("Java "+plan.java,0,1)
            val home=runtime.prepare(plan.java)
            val files=run {
                val loader=MinecraftDownloader(File(context.filesDir,"minecraft"),Network(context,c))
                val updates=launch {loader.state.collect{transfer.value=it}}
                try {loader.install(plan)} finally {updates.cancelAndJoin()}
            }
            options(plan.directory,mapOf("maxFps" to plan.fps.toString(),"enableVsync" to "false"))
            withContext(Dispatchers.Main){runtime.open(plan,c,files,home,gfx)}
        } catch(e:Exception){
            log.appendText(e.stackTraceToString()+"\n")
            throw generateSequence<Throwable>(e){it.cause}.firstOrNull{it.message in listOf("Cache only","Wi-Fi downloads","Checksum mismatch")} ?: e
        } finally {transfer.value=null}
    }
}
