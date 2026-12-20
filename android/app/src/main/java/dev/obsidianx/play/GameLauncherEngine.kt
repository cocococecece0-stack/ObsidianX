package dev.obsidianx.play

import java.io.File
import java.util.UUID
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*
import org.json.JSONObject

enum class Renderer { GL4ES, LTW, ANGLE, Zink }
enum class Power(val label:String,val fps:Int,val scale:Int,val cores:Int,val renderer:Renderer) {
    COOL("Cool",45,75,2,Renderer.GL4ES), BALANCED("Balanced",60,85,3,Renderer.LTW),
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
fun interface RuntimeBridge { suspend fun launch(plan:LaunchPlan) }
class GameLauncherEngine(var runtime:RuntimeBridge? = null) {
    fun plan(root:File,config:Config,game:Instance,ram:Long,address:String?):LaunchPlan {
        val dir = File(root,"instances/"+game.id)
        val p = game.game.split('.').map { it.toInt() }
        val java = when {
            p.first() >= 26 -> 25
            p[1] >= 21 || (p[1]==20 && p.getOrElse(2){0}>=5) -> 21
            p[1] >= 17 -> 17
            else -> 8
        }
        val heap = (ram*35/100).coerceIn(384,4096)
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
    suspend fun launch(plan:LaunchPlan) {
        val backend = runtime ?: error("Runtime missing")
        options(plan.directory,mapOf("maxFps" to plan.fps.toString()))
        backend.launch(plan)
    }
}
