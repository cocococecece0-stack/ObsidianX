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

@Composable fun SettingsScreen(go:(Page)->Unit) {
    val c=LocalConfig.current
    val vm=LocalVM.current
    var token by remember(c.key) { mutableStateOf(c.key) }
    var profile by remember{mutableStateOf(false)}
    var reset by remember{mutableStateOf(false)}
    val game=LocalGame.current
    val system=remember { android.app.ActivityManager.MemoryInfo().also { vm.app.getSystemService(android.app.ActivityManager::class.java).getMemoryInfo(it) } }
    val used=(system.totalMem-system.availMem) shr 20
    Column(verticalArrangement=Arrangement.spacedBy(8.dp)){
        Header(s("Settings")){Current()}
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()),verticalArrangement=Arrangement.spacedBy(10.dp)) {
            Row(Modifier.height(IntrinsicSize.Max),horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                Panel(Modifier.weight(1f).fillMaxHeight()){
                    Section("General","settings")
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)){Label(s("Interface language"),10)}
                        val langs=listOf("en","ru","uk")
                        Tabs(langs.map{it.uppercase()},langs.indexOf(c.language),Modifier.width(119.dp)){vm.set("lang" to langs[it])}
                    }
                    OXToggle(c.cache,s("Cache only")){vm.set("cache" to it)}
                    OXToggle(c.wifi,s("Wi-Fi downloads")){vm.set("wifi" to it)}
                    OXToggle(c.privacy,s("Streamer Mode")){vm.set("privacy" to it)}
                    Action(s("Control Studio"),mod=Modifier.fillMaxWidth()){go(Page.EDIT)}
                }
                Panel(Modifier.weight(1f).fillMaxHeight()){
                    Section("Performance","bolt")
                    Row {Label("RAM");Spacer(Modifier.weight(1f));Label("${used} / "+vm.ram+" MiB",10,muted)}
                    Meter(used.toFloat(),0f..vm.ram.toFloat(),pink)
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Label(s("Java Runtime"));Spacer(Modifier.weight(1f))
                        val java=runCatching{vm.app.engine.plan(vm.root,c,game,vm.ram,null).java}.getOrNull()
                        Label("Java "+(java ?: "—")+" · "+s("Auto"),10,muted)
                    }
                    Label(s("Power"),10,muted)
                    Tabs(Power.entries.map{s(it.label)},c.power.ordinal){vm.power(Power.entries[it])}
                }
            }
            Row(Modifier.height(IntrinsicSize.Max),horizontalArrangement=Arrangement.spacedBy(10.dp)) {
                Panel(Modifier.weight(1f).fillMaxHeight()){
                    Section("Video & Audio","layers")
                    Row(verticalAlignment=Alignment.CenterVertically){
                        Label(s("Renderer"));Spacer(Modifier.weight(1f))
                        Choice(c.renderer.name,Renderer.entries.map{it.name},Modifier.width(115.dp)){vm.set("renderer" to it)}
                    }
                    Row(verticalAlignment=Alignment.CenterVertically){
                        Label(s("Max FPS"));Spacer(Modifier.weight(1f))
                        Tabs(listOf("45","60"),if(c.fps==45)0 else 1,Modifier.width(114.dp)){vm.set("fps" to if(it==0)45 else 60)}
                    }
                    Label(s("Render scale")+"   "+c.scale+"%")
                    Meter(c.scale.toFloat(),50f..100f){vm.set("scale" to it.toInt())}
                }
                Panel(Modifier.weight(1f).fillMaxHeight()){
                    Section("Diagnostics & Account","shirt")
                    Row(Modifier.fillMaxWidth().tap{if(!c.privacy)profile=true}.padding(4.dp),horizontalArrangement=Arrangement.spacedBy(7.dp)){
                        Avatar()
                        Column {Label(if(c.privacy)s("Player") else c.player,11,bold=true);Label(s("Local profile"),10,muted)}
                    }
                    DiagnosticsShare()
                    Field(token,s("CurseForge API key"),Modifier.fillMaxWidth(),true){token=it.trim()}
                    Action(s("Save")){vm.set("key" to token);vm.alerts.tryEmit("Saved locally")}
                }
            }
        }
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)){
            Action(s("Storage Doctor"),mod=Modifier.weight(1f)){go(Page.STATS)}
            Action(s("Clear Web Cache"),mod=Modifier.weight(1f)){vm.job{File(vm.app.cacheDir,"web").deleteRecursively();vm.alerts.emit("Web Cache Cleared")}}
            Action(s("Reset Defaults"),mod=Modifier.weight(1f)){reset=true}
        }
    }
    if(profile) Modal({profile=false}){ Player();Action(s("Close")){profile=false} }
    if(reset) Confirm(s("Reset launcher preferences?"),{reset=false}){
        vm.power(Power.BALANCED)
        vm.set("lang" to "en","preset" to 1,"cache" to false,"wifi" to false,"radius" to 16,"glow" to 60,"palette" to 0,"haptics" to true,"sensitivity" to 100,"opacity" to 100)
    }
}

@Composable private fun Section(name:String,icon:String) {
    Row(horizontalArrangement=Arrangement.spacedBy(5.dp),verticalAlignment=Alignment.CenterVertically) {
        Glyph(icon,12,muted)
        Title(s(name))
    }
}
