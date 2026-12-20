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
    var create by remember{mutableStateOf(false)}
    var search by remember{mutableStateOf("")}
    var filter by remember{mutableIntStateOf(0)}
    var detail by remember{mutableStateOf(false)}
    Column(verticalArrangement=Arrangement.spacedBy(8.dp)){
        Header(s("Instances & Versions")){
            Field(search,s("Search instances..."),Modifier.width(164.dp)){search=it}
            Action("+ "+s("New Instance"),true){create=true}
        }
        Line {
            listOf(s("All"),s("Modded"),"Vanilla").forEachIndexed{i,t->
                Action(t,i==filter){filter=i}
            }
            Action("options.txt"){detail=true}
            if(!cfg.privacy) Action(s("Share build card")){vm.job{
                val share=card(vm,g)
                withContext(Dispatchers.Main){ctx.startActivity(Intent.createChooser(share,null))}
            }}
        }
        val visible=games.filter{ (filter==0 || (it.loader=="Vanilla")== (filter==2)) &&
            (it.name.contains(search,true) || it.game.contains(search,true)) }
        LazyVerticalGrid(GridCells.Adaptive(225.dp),Modifier.weight(1f),horizontalArrangement=Arrangement.spacedBy(9.dp),verticalArrangement=Arrangement.spacedBy(9.dp)) {
            items(visible,key={it.id}){item->
                val current=item.id==g.id
                val count=remember(item){File(vm.dir(item),"mods").listFiles().orEmpty().count{it.extension=="jar"}}
                Panel(Modifier.tap{vm.select(item)},current) {
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                        Image(painterResource(blockIcon(item)),null,Modifier.size(38.dp))
                        Column(Modifier.weight(1f)){
                            Label(if(cfg.privacy)item.loader else item.name,12,bold=true)
                            Label(item.loader+" · "+item.game,10,muted)
                        }
                        if(current) Action("•••"){detail=true}
                    }
                    Row(verticalAlignment=Alignment.CenterVertically){
                        Label(s("Mods")+" · "+count,10,muted);Spacer(Modifier.weight(1f))
                        Action(s(if(current)"Play" else "Select"),current){if(current)vm.launch(item) else vm.select(item)}
                    }
                }
            }
        }
    }
    if(detail) Modal({detail=false}){
        Header("options.txt"){Action(s("Close")){detail=false}}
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
            if(games.size>1) Action(s("Archive")){archive=true}
        }

    }
    if(create) Modal({create=false}){
        Header(s("New Instance")){Action(s("Close")){create=false}}
        Field(name,s("Instance name"),Modifier.fillMaxWidth()){name=it}
        Field(version,"Minecraft",Modifier.fillMaxWidth()){version=it}
        Choice(loader,loaders){loader=it}
        Action(s("New Instance"),true){vm.job{vm.create(name.ifBlank{loader+" "+version},version,loader)}}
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
