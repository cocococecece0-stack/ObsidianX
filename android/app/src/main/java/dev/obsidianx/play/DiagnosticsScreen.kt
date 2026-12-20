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

import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.geometry.Offset
import android.app.ActivityManager

@Composable fun DirectScreen() {
    val vm=LocalVM.current
    val c=LocalConfig.current
    val game=LocalGame.current
    val scope=rememberCoroutineScope()
    var input by remember{mutableStateOf("")}
    var ping by remember{mutableStateOf<Status?>(null)}
    var loading by remember{mutableStateOf(false)}
    var failed by remember{mutableStateOf(false)}
    Stack {
        Label(s("Server address"),12,muted)
        Panel(Modifier.fillMaxWidth()){
            Field(input,"play.example.org:25565",Modifier.fillMaxWidth()){if(!loading){input=it;failed=false;ping=null}}
            if(loading) LinearProgressIndicator(Modifier.fillMaxWidth())
            else if(runCatching { ServerStatus.parse(input) }.isSuccess) Line {
                Action(s("Check server"),true) {
                    loading=true;failed=false;ping=null
                    scope.launch {
                        try {ping=withContext(Dispatchers.IO){ServerStatus.ping(Network(vm.app,c),input)}}
                        catch(e:CancellationException){throw e}
                        catch(_:Exception){failed=true}
                        finally{loading=false}
                    }
                }
                Action(s("Connect")){vm.launch(game,input)}
            }
            if(failed) Label(s(if(c.cache)"Cache only" else "Offline"),13,ruby)
            ping?.let{
                Label(it.version.take(52),16,bold=true)
                Label(it.online.toString()+" / "+it.max+"   ·   "+it.ping+" ms",14,accent)
            }
        }
    }
}
private fun samples(file:File):List<Map<String,Float>> {
    if(!file.isFile) return emptyList()
    return file.bufferedReader().use { r->
        val names=r.readLine().orEmpty().lowercase().trim().split(",")
        require("fps" in names || "ram_mb" in names || "thermal" in names)
        val rows=ArrayDeque<Map<String,Float>>()
        r.lineSequence().forEach { line->
            val fields=line.split(",")
            if(fields.size==names.size) {
                rows.add(names.zip(fields).mapNotNull{ (k,v)-> v.toFloatOrNull()?.takeIf{it.isFinite()}?.let{k to it} }.toMap())
                if(rows.size>240) rows.removeFirst()
            }
        }
        rows.toList()
    }
}
@Composable fun DiagnosticsShare() {
    val ctx=LocalContext.current
    val vm=LocalVM.current
    val g=LocalGame.current
    val c=LocalConfig.current
    Action(s("Share diagnostics")) {
        vm.job{
            val data=samples(File(vm.dir(g),"session.csv"))
            val text=buildString {
                appendLine("ObsidianX Android · "+android.os.Build.MODEL+" · API "+android.os.Build.VERSION.SDK_INT)
                appendLine(g.loader+" "+g.game+" · "+c.renderer+" · "+c.scale+"% · "+c.fps+" FPS · "+vm.ram+" MiB")
                appendLine("fps,thermal,temperature,ram_mb,stalls_100ms")
                data.takeLast(120).forEach{row->appendLine(listOf("fps","thermal","temperature","ram_mb","stalls_100ms").joinToString(","){row[it]?.toString().orEmpty()})}
            }
            withContext(Dispatchers.Main){ctx.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT,text),null))}
        }
    }
}
@Composable fun DiagnosticsScreen() {
    val vm=LocalVM.current
    val g=LocalGame.current
    val rev by vm.changes.collectAsStateWithLifecycle()
    val csv=File(vm.dir(g),"session.csv")
    val pick=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null) vm.job{
            val tmp=File.createTempFile("csv",".tmp",vm.app.cacheDir)
            try {
                vm.app.contentResolver.openInputStream(uri)!!.use { src->
                    tmp.outputStream().use { dest->
                        val buf=ByteArray(8192);var total=0
                        while(true){val n=src.read(buf);if(n<0)break;total+=n;require(total<=4*1024*1024);dest.write(buf,0,n)}
                    }
                }
                require(samples(tmp).isNotEmpty())
                csv.atomic(tmp.readText())
            } finally { tmp.delete() }
        }
    }
    val data by produceState(emptyList<Map<String,Float>>(),rev){value=withContext(Dispatchers.IO){runCatching{samples(csv)}.getOrDefault(emptyList())}}
    val disk by produceState(emptyMap<String,Long>(),rev){value=withContext(Dispatchers.IO){
        mapOf("Cache" to File(vm.app.cacheDir,"web"),"Instances" to vm.instances,"Archive" to File(vm.root,"archive"),"Skin" to vm.skins)
            .mapValues{it.value.walkTopDown().filter{f->f.isFile}.sumOf{f->f.length()}}
    }}
    val battery=remember(rev){vm.app.registerReceiver(null,IntentFilter(Intent.ACTION_BATTERY_CHANGED))?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE,-1)}
    val info=remember(rev){ ActivityManager.MemoryInfo().also{vm.app.getSystemService(ActivityManager::class.java).getMemoryInfo(it)} }
    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Stack(Modifier.weight(1.3f)) {
            Line { Action(s("Import CSV")){pick.launch(arrayOf("text/*","application/csv"))};DiagnosticsShare() }
            if(!LocalConfig.current.privacy) LogTail(File(vm.dir(g),"logs/obsidian.log"),10)
            if(data.isEmpty()) Label(s("No telemetry"),12,muted)
            for(k in listOf("fps","temperature","thermal","ram_mb")) {
                val points=data.mapNotNull{it[k]}
                if(points.isEmpty() && (k=="thermal" || (k=="temperature" && data.any{"thermal" in it}))) continue
                val color=when(k){"fps"->accent;"ram_mb"->Color(0xff58c6cf);else->pink}
                Panel(Modifier.fillMaxWidth()){
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Title(when(k){"ram_mb"->"RAM";"temperature"->"°C";else->k.uppercase()})
                        Spacer(Modifier.weight(1f))
                        Label(points.lastOrNull()?.let{it.toString()+if(k=="ram_mb")" MiB" else ""} ?: "—",12,color,true)
                    }
                    Canvas(Modifier.fillMaxWidth().height(41.dp)){
                        for(i in 0..3) drawLine(edge,Offset(0f,i*size.height/3),Offset(size.width,i*size.height/3),1.dp.toPx())
                        if(points.isEmpty()) return@Canvas
                        val peak=points.max().coerceAtLeast(1f)
                        fun pos(i:Int)=Offset(size.width*i/(points.size-1).coerceAtLeast(1),size.height*(1-points[i]/peak))
                        for(i in 1..points.lastIndex) drawLine(color,pos(i-1),pos(i),1.5.dp.toPx())
                        drawCircle(color,2.dp.toPx(),pos(points.lastIndex))
                    }
                }
            }
        }
        Stack(Modifier.weight(1f)) {
            Panel(Modifier.fillMaxWidth()) {
                Title("Android",13)
                Meter((info.totalMem-info.availMem).toFloat()/info.totalMem,0f..1f,accent)
                if(battery!=null && battery>=0) Label(s("Battery")+"   "+battery/10f+" °C")
                Label("RAM   "+((info.totalMem-info.availMem) shr 20)+" / "+vm.ram+" MiB")
            }
            Panel(Modifier.fillMaxWidth()) {
                Title(s("Storage Doctor"),13)
                disk.forEach{(name,n)->Row {
                    Label(s(if(name=="Cache")"Browser" else name))
                    Spacer(Modifier.weight(1f))
                    Label((n/1048576).toString()+" MiB",11,muted)
                }}
                Action(s("Clear Web Cache")) {vm.job{ File(vm.app.cacheDir,"web").deleteRecursively();vm.alerts.emit("Web Cache Cleared") }}
            }
        }
    }
}

@Composable fun LogTail(file:File,limit:Int) {
    val output by produceState("",file,limit) {
        var previous=-1L
        while(isActive){
            val n=file.length()
            if(n!=previous){
                previous=n
                value=withContext(Dispatchers.IO){
                    runCatching {
                        java.io.RandomAccessFile(file,"r").use{r->
                            val size=minOf(n,16384L).toInt()
                            r.seek(n-size)
                            val bytes=ByteArray(size)
                            r.readFully(bytes)
                            String(bytes,Charsets.UTF_8).trimEnd().lines().takeLast(limit).joinToString("\n")
                        }
                    }.getOrDefault("")
                }
            }
            delay(1000)
        }
    }
    if(output.isNotEmpty())Text(output,Modifier.widthIn(max=400.dp).glass().padding(6.dp),color=muted,
        fontFamily=androidx.compose.ui.text.font.FontFamily.Monospace,fontSize=10.sp,lineHeight=12.sp,maxLines=limit)
}
