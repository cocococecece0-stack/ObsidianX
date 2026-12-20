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
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.ui.text.input.PasswordVisualTransformation
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas as PhotoCanvas
import android.graphics.Paint as Pen
import android.graphics.LinearGradient
import android.graphics.Shader as PaintShader
import androidx.core.content.FileProvider
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.decoder.ErrorCorrectionLevel
import org.json.JSONObject
import java.util.zip.Deflater
import java.io.ByteArrayOutputStream
import java.util.zip.DeflaterOutputStream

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
@Composable fun HomeScreen(games:List<Instance>,go:(Page)->Unit) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val c=LocalConfig.current
    Row(horizontalArrangement=Arrangement.spacedBy(9.dp)) {
        Stack(Modifier.weight(1.8f)) {
            Box(Modifier.fillMaxWidth().height(124.dp).clip(shape)) {
                Image(painterResource(R.drawable.fortress),null,Modifier.matchParentSize(),contentScale=ContentScale.Crop)
                Box(Modifier.matchParentSize().background(Brush.verticalGradient(listOf(Color.Transparent,ink))))
                Column(Modifier.align(Alignment.BottomStart).padding(10.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
                    Label("Minecraft: Java Edition",19,bold=true)
                    Choice(g.id,games.map{it.id},title={id->games.first{it.id==id}.let{if(it.game in it.name) it.name else it.name+" · "+it.game}}) { id->vm.select(games.first{it.id==id}) }
                }
            }
            Column(Modifier.fillMaxWidth().clip(shape).background(hot).clickable{vm.launch(g)}.padding(9.dp),horizontalAlignment=Alignment.CenterHorizontally) {
                Text(s("Play").uppercase(),fontFamily=pixel,fontSize=21.sp,color=Color.White)
                Label(g.loader+" · "+c.renderer.name+" · "+s("Preview build"),10)
            }
            Label(s("Recent"),14,bold=true)
            Line {
                (c.recent.mapNotNull{id->games.find{it.id==id}}+games).distinctBy{it.id}.take(6).forEach { item->
                    Panel(Modifier.width(135.dp).clickable{vm.select(item)},item.id==g.id) {
                        Label(item.name,12,bold=true)
                        Label(item.loader+" · "+item.game,11,muted)
                    }
                }
            }
        }
        Stack(Modifier.weight(1f)) {
            Panel { Player() }
            Panel(Modifier.fillMaxWidth()) {
                Label(s("System"),13,bold=true)
                Label("RAM   "+vm.ram+" MiB",12,accent)
                Label(s("Instances")+"   "+games.size)
                Label(s(c.power.label)+" · "+c.fps+" FPS")
                Action(s("Direct Connect"),mod=Modifier.fillMaxWidth()){go(Page.SERVER)}
            }
            Action(s("Build workshop"),true,Modifier.fillMaxWidth()){go(Page.WORKSHOP)}
        }
    }
}
@Composable fun CollectionScreen(games:List<Instance>) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val cfg=LocalConfig.current
    val ctx=LocalContext.current
    var name by remember{mutableStateOf("")}
    var version by remember{mutableStateOf(g.game)}
    var loader by remember{mutableStateOf(g.loader)}
    var archive by remember{mutableStateOf(false)}
    val dir=vm.dir(g)
    val layouts=remember(g.id){listOf("")+vm.layouts.listFiles().orEmpty().filter{it.extension=="json"}.map{it.name}}
    Row(horizontalArrangement=Arrangement.spacedBy(9.dp)) {
        LazyVerticalGrid(GridCells.Adaptive(155.dp),Modifier.weight(1f),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
            items(games,key={it.id}){item->
                Panel(Modifier.clickable{vm.select(item)},item.id==g.id) {
                    Label(item.name,14,bold=true);Label(item.game+" · "+item.loader,12,accent)
                    Action(s(if(item.id==g.id) "Play" else "Select"),item.id==g.id){
                        if(item.id==g.id) vm.launch(item) else vm.select(item)
                    }
                }
            }
        }
        Stack(Modifier.weight(1.1f)) {
            Panel {
                Label(g.name,14,bold=true)
                Label("options.txt",11,muted)
                Line {
                    listOf("PvP",s("Balanced"),s("Shaders")).forEachIndexed{i,label->
                        Action(label){vm.job{
                            options(dir,mapOf("renderDistance" to listOf("4","7","10")[i],"graphicsMode" to if(i==0)"0" else "1",
                                "particles" to (2-i).toString(),"entityShadows" to (i==2).toString(),"maxFps" to cfg.fps.toString()))
                            vm.alerts.emit("Saved with backup")
                        }}
                    }
                    Action(s("Reset")){vm.job{File(dir,"options.txt").atomic(File(dir,"options.txt.pre-obsidian").readText());vm.alerts.emit("Saved locally")}}
                }
                Label(s("Button layout"),11,muted)
                Choice(cfg.layout,layouts,title={it.ifBlank{s("Auto")}}){vm.set("layout."+g.id to it)}
                Line {
                    Action(s("Share build card")){vm.job{
                        val share=card(vm,g)
                        withContext(Dispatchers.Main){ctx.startActivity(Intent.createChooser(share,null))}
                    }}
                    if(games.size>1) Action(s("Archive")){archive=true}
                }
            }
            Panel {
                Label(s("New Instance"),14,bold=true)
                Field(name,s("Instance name"),Modifier.fillMaxWidth()){name=it}
                Field(version,"Minecraft",Modifier.fillMaxWidth()){version=it}
                Choice(loader,loaders){loader=it}
                Action(s("New Instance"),true){vm.job{vm.create(name.ifBlank{loader+" "+version},version,loader)}}
            }
        }
    }
    if(archive) Confirm(s("Archive instance?"),{archive=false}){vm.remove(g)}
}

private fun card(vm:Launcher,g:Instance):Intent {
    val files=File(vm.dir(g),"mods").listFiles().orEmpty().filter{it.name.endsWith(".jar") || it.name.endsWith(".jar.disabled")}
    val map=JSONObject()
    files.forEach{map.put(it.name.removeSuffix(".disabled"),!it.name.endsWith(".disabled"))}
    val out=ByteArrayOutputStream()
    DeflaterOutputStream(out,Deflater(9,true)).use{it.write(map.toString().toByteArray())}
    val payload="OX1:mods:"+android.util.Base64.encodeToString(out.toByteArray(),android.util.Base64.NO_WRAP)
    require(payload.length<2100)
    val qr=QRCodeWriter().encode(payload,BarcodeFormat.QR_CODE,500,500,mapOf(EncodeHintType.ERROR_CORRECTION to ErrorCorrectionLevel.M))
    val bmp=Bitmap.createBitmap(1200,630,Bitmap.Config.ARGB_8888)
    val pen=Pen(Pen.ANTI_ALIAS_FLAG)
    val canvas=PhotoCanvas(bmp)
    pen.shader=LinearGradient(0f,0f,1200f,630f,0xff421333.toInt(),0xff190c3a.toInt(),PaintShader.TileMode.CLAMP)
    canvas.drawPaint(pen);pen.shader=null;pen.color=android.graphics.Color.WHITE
    pen.textSize=60f;pen.typeface=vm.app.resources.getFont(R.font.monocraft)
    canvas.drawText("ObsidianX",55f,110f,pen)
    pen.typeface=android.graphics.Typeface.DEFAULT_BOLD;pen.textSize=40f
    canvas.drawText(g.name.take(22),55f,213f,pen)
    pen.textSize=28f;canvas.drawText(g.loader+" · "+g.game,55f,275f,pen)
    pen.textSize=22f;files.sortedBy{it.name}.take(5).forEachIndexed{i,f->canvas.drawText(f.name.take(39),55f,355f+40f*i,pen)}
    for(y in 0 until 500) for(x in 0 until 500) bmp.setPixel(x+650,y+65,if(qr[x,y]) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
    val file=File(vm.app.cacheDir,"cards/"+g.id+".png")
    file.parentFile!!.mkdirs();file.outputStream().use{bmp.compress(Bitmap.CompressFormat.PNG,100,it)}
    val uri=FileProvider.getUriForFile(vm.app,vm.app.packageName+".files",file)
    return Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM,uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
}
@Composable fun SettingsScreen() {
    val c=LocalConfig.current
    val vm=LocalVM.current
    var token by remember { mutableStateOf(c.key) }
    Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Stack(Modifier.weight(1f)) {
            Panel {
                Label(s("General"),15,bold=true)
                Line { listOf("en","ru","uk").forEach{code->Action(code.uppercase(),c.language==code){vm.set("lang" to code)}} }
                for((k,label,value) in listOf(Triple("cache","Cache only",c.cache),Triple("wifi","Wi-Fi downloads",c.wifi))) {
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)){Label(s(label))}
                        Switch(value,{vm.set(k to it)})
                    }
                }
            }
            Panel { Player() }
        }
        Stack(Modifier.weight(1f)) {
            Panel {
                Label(s("Power"),15,bold=true)
                Choice(c.power.name,Power.entries.map{it.name},title={s(Power.valueOf(it).label)}){ vm.power(Power.valueOf(it)) }
                Line { Label(s("Max FPS"));listOf(45,60).forEach{v->Action(v.toString(),v==c.fps){vm.set("fps" to v)}} }
                var scale by remember(c.scale){mutableFloatStateOf(c.scale.toFloat())}
                Label(s("Render scale")+"   "+scale.toInt()+"%")
                Slider(scale,{scale=it},valueRange=50f..100f,onValueChangeFinished={vm.set("scale" to scale.toInt())})
                Label(s("Renderer"))
                Choice(c.renderer.name,Renderer.entries.map{it.name}){vm.set("renderer" to it)}
            }
            Panel {
                OutlinedTextField(token,{token=it.trim()},singleLine=true,label={Label(s("CurseForge API key"))},visualTransformation=PasswordVisualTransformation())
                Action(s("Save")){vm.set("key" to token)}
                DiagnosticsShare()
            }
        }
    }
}
