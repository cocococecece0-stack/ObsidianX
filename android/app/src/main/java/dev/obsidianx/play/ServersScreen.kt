package dev.obsidianx.play

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.*
import java.io.File

import androidx.compose.ui.layout.ContentScale
import org.json.JSONArray
import org.json.JSONObject

private data class NetworkEntry(val title:String,val host:String,val tags:List<String>,val offline:Boolean=false)
private val formatting=Regex("§[0-9a-fk-orx]",RegexOption.IGNORE_CASE)
private val modes=listOf("Anarchy","Mini-games","PvP","BedWars","Murder","SkyBlock")
private val defaults=listOf(
    NetworkEntry("Hypixel","mc.hypixel.net",modes.drop(1)),
    NetworkEntry("2b2t","2b2t.org",listOf("Anarchy","PvP")),
    NetworkEntry("CubeCraft","play.cubecraft.net",listOf("Mini-games","PvP"))
)

@Composable fun ServersScreen(){
    val vm=LocalVM.current
    val c=LocalConfig.current
    val g=LocalGame.current
    var mode by remember{mutableStateOf("")}
    var adding by remember{mutableStateOf(false)}
    val custom=remember(c.servers){JSONArray(c.servers).objects().map{
        NetworkEntry(it.getString("title"),it.getString("host"),listOf(it.getString("tag")),it.optBoolean("offline"))
    }}
    fun save(list:List<NetworkEntry>){
        val json=JSONArray()
        list.forEach{json.put(JSONObject().put("title",it.title).put("host",it.host).put("tag",it.tags.first()).put("offline",it.offline))}
        vm.set("servers" to json.toString())
    }
    val entries=(custom+defaults).distinctBy{it.host.lowercase()}
    val results=remember(c.servers,c.cache,c.wifi){mutableStateMapOf<String,Status?>()}
    LaunchedEffect(c.servers,c.cache,c.wifi){
        if(!c.cache) while(isActive){
            entries.chunked(4).forEach{batch->coroutineScope{
                batch.forEach{e->launch{
                    results[e.host]=withContext(Dispatchers.IO){runCatching{ServerStatus.ping(Network(vm.app,c),e.host)}.getOrNull()}
                }}
            }}
            delay(60000)
        }
    }
    Column(verticalArrangement=Arrangement.spacedBy(6.dp)){
        Header(s("Server modes")){
            Label(s("Server totals"),10,muted)
            Action("+ "+s("Add server"),true){adding=true}
        }
        Line {
            Action(s("All"),mode.isEmpty()){mode=""}
            modes.forEach{tag->
                val count=entries.filter{tag in it.tags}.mapNotNull{results[it.host]?.online}
                Action(s(tag)+" · "+(if(count.isEmpty())"—" else count.sum()),tag==mode){mode=if(tag==mode)"" else tag}
            }
        }
        androidx.compose.foundation.lazy.LazyColumn(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)){
            entries.filter{mode.isEmpty()||mode in it.tags}.forEach{e->item(key=e.host){
                val result=results[e.host]
                Panel(Modifier.fillMaxWidth()){
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)){
                        val badge=result?.icon
                        if(badge!=null && !c.privacy) Image(badge.asImageBitmap(),null,Modifier.size(32.dp)) else Glyph("bolt",21,palette.accent)
                        Column(Modifier.weight(1f)){
                            Label(if(c.privacy)s("Servers") else e.title,13,bold=true)
                            Label(if(result!=null) (if(c.privacy)"" else result.version.replace(formatting,"").trim().take(32)+" · ")+result.online+
                                (if(result.max>0 && result.max>=result.online) "/"+result.max else "")+" · "+result.ping+" ms"
                                else s(if(c.cache)"Cache only" else if(results.containsKey(e.host))"Offline" else "Checking…"),10,muted)
                        }
                        if(e.offline)Label(s("Offline accounts"),10,palette.accent)
                        if(e in custom) Action(s("Remove")){save(custom-e)}
                        PlayAction(g,address=e.host)
                    }
                }
            }}
        }
    }
    if(adding)Modal({adding=false}){
        var name by remember{mutableStateOf("")}
        var host by remember{mutableStateOf("")}
        var tag by remember{mutableStateOf(modes.first())}
        var offline by remember{mutableStateOf(false)}
        Field(name,s("Name")){name=it.take(48)}
        Field(host,s("Server address")){host=it.trim().take(259)}
        Choice(tag,modes,title={s(it)}){tag=it}
        OXToggle(offline,s("Offline accounts (manual label)")){offline=it}
        if(custom.size<64 && entries.none{it.host.equals(host,true)} && runCatching{ServerStatus.parse(host)}.isSuccess){
            Action(s("Save"),true){save(custom+NetworkEntry(name.ifBlank{host},host,listOf(tag),offline));adding=false}
        } else Label(s("Check address, port and favorites."))
    }
}
