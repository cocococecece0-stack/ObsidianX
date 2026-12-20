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
import android.content.Intent
import android.net.Uri

@Composable fun Player() {
    val vm=LocalVM.current
    val c=LocalConfig.current
    var nick by remember { mutableStateOf("") }
    Label(s("Local player"),13,bold=true)
    Choice(c.player,c.accounts){ vm.player(it) }
    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)) {
        Field(nick,s("Name"),Modifier.weight(1f)){nick=it.take(16)}
        Action("+"){vm.player(nick);nick=""}
    }
}
fun blockIcon(g:Instance)=when(g.loader){
    "Vanilla"->R.drawable.ox_uiblock1
    "Fabric"->R.drawable.ox_uiblock0
    else->R.drawable.ox_uiblock2
}
@Composable fun HomeScreen(games:List<Instance>,right:Dp,go:(Page)->Unit) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val c=LocalConfig.current
    val latest=(listOf(g)+c.recent.mapNotNull{id->games.find{it.id==id}}+games).distinctBy{it.id}
    val ctx=LocalContext.current
    val look=palette
    val gap=Arrangement.spacedBy(10.dp,Alignment.CenterVertically)
    Row(Modifier.fillMaxSize(),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Column(Modifier.weight(1f).fillMaxHeight().verticalScroll(rememberScrollState()),verticalArrangement=gap) {
            Box(Modifier.fillMaxWidth().height(142.dp).glass()) {
                Image(painterResource(R.drawable.fortress),null,Modifier.matchParentSize(),contentScale=ContentScale.Crop)
                Box(Modifier.matchParentSize().background(Brush.verticalGradient(listOf(ink.copy(alpha=.05f),ink.copy(alpha=.38f),base))))
                Column(Modifier.align(Alignment.BottomStart).padding(10.dp),verticalArrangement=Arrangement.spacedBy(5.dp)) {
                    Label("Minecraft: Java Edition",16,bold=true)
                    Choice(g.id,games.map{it.id},Modifier.background(look.rail.copy(alpha=.9f),shape),title={id->
                        val item=games.first{it.id==id}
                        if(c.privacy)item.loader else item.game+" · "+item.loader+(if(item.id!=g.id)" · "+item.name else "")
                    }) { id->vm.select(games.first{it.id==id}) }
                    Box(Modifier.tap{go(Page.COLLECTION)}){Label(s("Snapshots  /  Modded  /  Other Versions"),10,muted)}
                }
            }
            Box(Modifier.fillMaxWidth().height(52.dp).clip(RoundedCornerShape(9.dp)).background(look.action())
                .background(Brush.verticalGradient(listOf(Color.White.copy(alpha=.16f),ink.copy(alpha=.16f)))).tap{vm.launch(g)}.padding(2.dp)
                .border(1.dp,Color.White.copy(alpha=.32f),shape),contentAlignment=Alignment.Center) {
                Column(horizontalAlignment=Alignment.CenterHorizontally){
                    Title(s("PLAY"),20)
                    Label(if(c.privacy)"ObsidianX" else g.loader+" · "+c.renderer.name+" · "+s("Preview build"),10)
                }
            }
            Column(verticalArrangement=Arrangement.spacedBy(6.dp)) {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Title(s("Instances"));Spacer(Modifier.weight(1f))
                    Box(Modifier.tap{go(Page.COLLECTION)}){Label(s("Recent"),10)}
                }
                Row(Modifier.horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(8.dp)){
                    latest.forEach{item->
                        val active=item.id==g.id
                        Column(Modifier.size(115.dp,64.dp).glass(active).tap{vm.select(item)}.padding(7.dp),verticalArrangement=Arrangement.SpaceBetween){
                            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)) {
                                Image(painterResource(blockIcon(item)),null,Modifier.size(18.dp))
                                Column {
                                    Label(if(c.privacy)s("Instance ")+(games.indexOf(item)+1) else item.name,10)
                                    Label(item.loader,10,muted)
                                }
                            }
                            Row {
                                Label(if(c.privacy)"•••" else item.game,10,if(active)look.accent else muted)
                                Spacer(Modifier.weight(1f));Label(if(active)"◉" else "○",11,if(active)look.accent else muted)
                            }
                        }
                    }
                }
            }
        }
        Column(Modifier.width(right).fillMaxHeight().verticalScroll(rememberScrollState()),verticalArrangement=gap){
            Column(Modifier.fillMaxWidth().glass().padding(9.dp),verticalArrangement=Arrangement.spacedBy(7.dp)){
                Title(s("Touch Controls"),10)
                Row(horizontalArrangement=Arrangement.spacedBy(4.dp)){
                    listOf("Quick","Classic","Large").forEachIndexed{i,key->
                        Column(Modifier.weight(1f).tap{vm.set("preset" to i)},horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)){
                            Box(Modifier.fillMaxWidth().height(28.dp).glass(c.preset==i),contentAlignment=Alignment.Center){
                                Glyph(listOf("bolt","classic","cross")[i],16)
                            }
                            Label(s(key),9)
                        }
                    }
                }
            }
            Column(Modifier.fillMaxWidth().glass().padding(9.dp),verticalArrangement=Arrangement.spacedBy(5.dp)) {
                Label(s("News & Shortcuts"),10,bold=true)
                Row(horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                    listOf("Release notes","Direct Connect").forEachIndexed { i,key->
                        Column(Modifier.weight(1f).height(56.dp).glass().tap{
                            if(i==1) go(Page.SERVER)
                            else runCatching { ctx.startActivity(Intent(Intent.ACTION_VIEW,Uri.parse("https://github.com/cocococecece0-stack/ObsidianX/releases"))) }
                        },horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)) {
                            Image(painterResource(if(i==0)R.drawable.ox_shard else R.drawable.ox_sunset),null,Modifier.fillMaxWidth().height(36.dp),contentScale=ContentScale.Crop)
                            Label(s(key),9)
                        }
                    }
                }
            }
            Column(Modifier.fillMaxWidth().glass().padding(9.dp),verticalArrangement=Arrangement.spacedBy(2.dp)){
                Title(s("System & Privacy"),10)
                val info=remember { android.app.ActivityManager.MemoryInfo().also{vm.app.getSystemService(android.app.ActivityManager::class.java).getMemoryInfo(it)} }
                val used=(info.totalMem-info.availMem) shr 20
                Box(Modifier.tap{go(Page.STATS)}){Label("RAM · "+used+" / "+vm.ram+" MiB",10,muted)}
                Meter(used.toFloat(),0f..vm.ram.toFloat(),pink)
                OXToggle(c.privacy,s("Streamer Mode")){vm.set("privacy" to it)}
                OXToggle(c.cache,s("Cache only")){vm.set("cache" to it)}
                OXToggle(c.wifi,s("Wi-Fi downloads")){vm.set("wifi" to it)}
            }
        }
    }
}
