package dev.obsidianx.play

import android.app.Application
import android.app.ActivityManager
import android.content.Context
import androidx.datastore.preferences.core.*
import androidx.datastore.preferences.preferencesDataStore
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.*
import java.io.File
import java.util.UUID

private val Context.store by preferencesDataStore("obsidian")
class LauncherApp:Application() { val engine = GameLauncherEngine(this) }
data class Config(val player:String="Player",val accounts:List<String> = listOf("Player"),
    val selected:String="",val language:String="en",val power:Power=Power.BALANCED,
    val fps:Int=60,val scale:Int=85,val renderer:Renderer=Power.BALANCED.renderer,val cache:Boolean=false,
    val wifi:Boolean=false,val layout:String="",val key:String="",val recent:List<String> = emptyList(),
    val palette:Int=0,val radius:Int=16,val glow:Int=60,val preset:Int=1,val privacy:Boolean=false,
    val alpha:Int=100,val sensitivity:Int=100,val haptics:Boolean=true,val heap:Int=0,val servers:String="[]",val cosmetic:String="None")

class Launcher(application:Application):AndroidViewModel(application) {
    val app=application as LauncherApp
    val root = app.filesDir
    val instances = File(root,"instances")
    val layouts = File(root,"layouts")
    val skins = File(root,"skins")
    val games = MutableStateFlow<List<Instance>>(emptyList())
    val changes = MutableStateFlow(0)
    val ram = ActivityManager.MemoryInfo().also { app.getSystemService(ActivityManager::class.java).getMemoryInfo(it) }.totalMem shr 20
    private fun decode(p:Preferences):Config {
        fun v(k:String,d:String="")=p[stringPreferencesKey(k)] ?: d
        val mode=Power.valueOf(v("power","BALANCED"))
        return Config(v("player","Player"),v("accounts","Player").split(','),v("selected"),v("lang","en"),mode,
            v("fps",mode.fps.toString()).toInt(),v("scale",mode.scale.toString()).toInt(),
            Renderer.valueOf(v("renderer",mode.renderer.name)),v("cache").toBoolean(),v("wifi").toBoolean(),
            v("layout."+v("selected")),v("key"),v("recent").split(',').filter{it.isNotEmpty()},
            v("palette","0").toInt(),v("radius","16").toInt(),v("glow","60").toInt(),
            v("preset","1").toInt(),v("privacy").toBoolean(),
            v("opacity","100").toInt(),v("sensitivity","100").toInt(),v("haptics","true").toBoolean(),v("heap","0").toInt(),
            v("servers","[]"),v("cosmetic."+v("player","Player"),"None"))
    }
    val config = app.store.data.map(::decode).stateIn(viewModelScope,SharingStarted.Eagerly,Config())
    val alerts = MutableSharedFlow<String>(extraBufferCapacity=8)
    val busy = MutableStateFlow(false)
    val installing=MutableStateFlow<Pair<String,Int>?>(null)
    private var preparation:Job?=null
    fun stopLaunch(){ preparation?.cancel() }
    fun job(block:suspend ()->Unit)=runTask(false,block)
    private fun runTask(game:Boolean,block:suspend ()->Unit) {
        if(!busy.compareAndSet(false,true)) return
        val task=viewModelScope.launch(Dispatchers.IO,start=CoroutineStart.LAZY) {
            try { block();changes.update { it+1 } }
            catch(e:CancellationException) { throw e }
            catch(e:Exception) { alerts.emit(e.message?.takeIf { it in errors } ?: "Operation failed") }
            }
        if(game) preparation=task
        task.invokeOnCompletion { busy.value=false }
        task.start()
    }
    private val errors = setOf("Operation failed","Checksum mismatch","Renderer unavailable","Unsupported version","Unsupported ABI","Cache only","Wi-Fi downloads",
        "Name already in use","Unsupported or oversized download","No compatible mods found","Use 3–16 Latin letters, digits or underscores.")
    private suspend fun write(vararg items:Pair<String,Any>) {
        app.store.edit { p-> items.forEach { (k,v)->p[stringPreferencesKey(k)] = v.toString() } }
    }
    fun set(vararg items:Pair<String,Any>) { viewModelScope.launch { write(*items) } }
    fun player(n:String) {
        if(!n.matches(Regex("[a-zA-Z0-9_]{3,16}"))) { alerts.tryEmit("Use 3–16 Latin letters, digits or underscores.");return }
        set("player" to n,"accounts" to (config.value.accounts+n).distinct().joinToString(","))
    }
    fun power(p:Power)=set("power" to p.name,"fps" to p.fps,"scale" to p.scale,"renderer" to p.renderer.name)
    fun dir(g:Instance)=File(instances,g.id)
    private fun read() = instances.listFiles().orEmpty().mapNotNull { if(it.name.startsWith(".")) null else runCatching { Instance.read(it) }.getOrNull() }.sortedBy { it.name }
    private suspend fun activate(g:Instance) {
        app.store.edit { p->
            val recent = (listOf(g.id)+decode(p).recent).distinct().take(6)
            p[stringPreferencesKey("selected")]=g.id
            p[stringPreferencesKey("recent")]=recent.joinToString(",")
        }
    }
    fun select(g:Instance)=job { activate(g) }
    suspend fun create(name:String,version:String,loader:String,prepare:suspend (File)->Unit={}) {
        require(name.isNotBlank() && name.length<=64 && version.matches(Regex("""\d{1,2}\.\d{1,2}(\.\d{1,2})?""")))
        require(loader in loaders)
        if(read().any{it.name.equals(name,true)}) error("Name already in use")
        val g=Instance(UUID.randomUUID().toString(),name,version,loader)
        val tmp=File(instances,"."+g.id)
        try {
            for(folder in listOf("mods","resourcepacks","shaderpacks","config","saves")) check(File(tmp,folder).mkdirs())
            prepare(tmp)
            File(tmp,"instance.json").atomic(g.json().toString())
            check(tmp.renameTo(dir(g)))
            games.value=read()
            activate(g)
        } finally { tmp.deleteRecursively() }
    }
    fun remove(g:Instance)=job {
        require(games.value.size>1)
        val bin=File(root,"archive").apply{mkdirs()}
        check(dir(g).renameTo(File(bin,g.id)))
        games.value=read()
        if(g.id==config.value.selected) activate(games.value.first())
    }
    fun launch(g:Instance,address:String?=null)=runTask(true) {
        val cfg=config.value
        check(cfg.selected==g.id)
        app.engine.launch(app.engine.plan(root,cfg,g,ram,address),cfg)
    }
    init { job {
        layouts.mkdirs();skins.mkdirs();instances.mkdirs()
        val prefs=decode(app.store.data.first())
        val list=read()
        if(list.isEmpty()) create("Fabric 1.20.5","1.20.5","Fabric")
        else { games.value=list;if(list.none{it.id==prefs.selected}) activate(list.first()) }
    } }
}
val loaders=listOf("Fabric","Vanilla","Forge","NeoForge","Quilt")
