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

@Composable fun StyleScreen() {
    val c=LocalConfig.current
    val vm=LocalVM.current
    Stack {
        Header(s("Custom Theme"))
        Label(s("Color Presets"),12,bold=true)
        Row(horizontalArrangement=Arrangement.spacedBy(9.dp)){
            val icons=listOf(R.drawable.ox_uipreset0,R.drawable.ox_uipreset1,R.drawable.ox_uipreset2,R.drawable.ox_uipreset3)
            listOf("Obsidian Purple","Ender Amethyst","Nether Crimson","Deep Space").forEachIndexed{i,title->
                Column(Modifier.weight(1f).glass(c.palette==i).tap{vm.set("palette" to i)}.padding(4.dp),
                    horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(4.dp)){
                    Box {
                        Image(painterResource(icons[i]),null,Modifier.fillMaxWidth().height(70.dp).clip(shape),contentScale=ContentScale.Crop)
                        if(i==c.palette) Box(Modifier.align(Alignment.TopEnd).padding(5.dp)){Label("✓",15,bold=true)}
                    }
                    Label(s(title),10)
                }
            }
        }
        Panel {
            Row(horizontalArrangement=Arrangement.spacedBy(16.dp)) {
                Column(Modifier.weight(1f)) {
                    Row {Label(s("Accent Color"));Spacer(Modifier.weight(1f));Label("#%06X".format(palette.accent.toArgb() and 0xffffff),11,accent)}
                    Spacer(Modifier.height(10.dp))
                    Label(s("Glow Intensity")+"   "+c.glow+"%")
                    Meter(c.glow.toFloat(),0f..100f){vm.set("glow" to it.toInt())}
                }
                Column(Modifier.weight(1f)) {
                    Box(Modifier.fillMaxWidth().height(13.dp).clip(shape).background(palette.action()))
                    Spacer(Modifier.height(10.dp))
                    Label(s("Corner Radius")+"   "+c.radius)
                    Meter(c.radius.toFloat(),0f..24f){vm.set("radius" to it.toInt())}
                }
            }
        }
    }
}

@Composable fun WorldsScreen() {
    val g=LocalGame.current
    val vm=LocalVM.current
    val dir=File(vm.dir(g),"saves")
    val worlds=remember(g){dir.listFiles().orEmpty().filter{File(it,"level.dat").isFile}.sortedByDescending{it.lastModified()}}
    Stack {
        Header(s("Saves & Worlds")){Current()}
        if(worlds.isEmpty()) Panel(Modifier.fillMaxWidth()){
            Label(s("No worlds"),12,muted)
            Label("saves/",11,accent)
        }
        worlds.forEachIndexed { index,world->
            Panel(Modifier.fillMaxWidth()){
                Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(10.dp)){
                    Image(painterResource(R.drawable.ox_uiblock1),null,Modifier.size(38.dp))
                    Column(Modifier.weight(1f)) {
                        Label(if(LocalConfig.current.privacy)s("World")+" "+(index+1) else world.name,12,bold=true)
                        Label(java.text.DateFormat.getDateInstance().format(java.util.Date(world.lastModified())),10,muted)
                    }
                    Action(s("Backup")){vm.job{
                        val dest=File(vm.dir(g),"World-Backups/"+world.name+"-"+System.currentTimeMillis())
                        val tmp=File(dest.parentFile,"."+dest.name)
                        try {check(world.copyRecursively(tmp) && tmp.renameTo(dest))} finally {tmp.deleteRecursively()}
                        vm.alerts.emit("Saved to World-Backups")
                    }}
                }
            }
        }
    }
}
