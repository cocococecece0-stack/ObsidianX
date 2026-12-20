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

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas as SurfaceCanvas
import android.graphics.Matrix as Transform
import android.graphics.Paint as Pen
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.input.pointer.pointerInput
import kotlin.math.*

private data class Face(val depth:Float,val points:FloatArray,val x:Int,val y:Int,val w:Int,val h:Int,val tint:Int?)
private fun drawSkin(canvas:SurfaceCanvas,bitmap:Bitmap,width:Float,height:Float,angle:Float,slim:Boolean,tilt:Float,cosmetic:String="None") {
    val faces=mutableListOf<Face>()
    val scale=min(width/30,height/48)
    val co=cos(angle);val si=sin(angle)
    fun box(x:Int,y:Int,w:Int,h:Int,d:Int,u:Int,v:Int,offset:Int=0,tint:Int?=null) {
        val corners=Array(8){ i->
            val a=x+(if(i%4 in 1..2)w else 0)
            val b=y+(if(i%4>=2)h else 0)-16
            val z=offset+(if(i<4) d*.5f else -d*.5f)
            val depth=z*co-a*si
            floatArrayOf(width/2+scale*(a*co+z*si),height/2+scale*(b+depth*tilt),depth)
        }
        fun face(ids:List<Int>,sx:Int,sy:Int,sw:Int,sh:Int) {
            val p=ids.map{corners[it]}
            val xy=p.flatMap{listOf(it[0],it[1])}.toFloatArray()
            if((xy[2]-xy[0])*(xy[5]-xy[1])-(xy[3]-xy[1])*(xy[4]-xy[0])>0.01f)
                faces.add(Face(p.sumOf{it[2].toDouble()}.toFloat(),xy,sx,sy,sw,sh,tint))
        }
        face(listOf(0,1,2,3),u+d,v+d,w,h)
        face(listOf(5,4,7,6),u+2*d+w,v+d,w,h)
        face(listOf(4,0,3,7),u,v+d,d,h)
        face(listOf(1,5,6,2),u+d+w,v+d,d,h)
        face(listOf(4,5,1,0),u+d,v,w,d)
        face(listOf(3,2,6,7),u+d+w,v,w,d)
    }
    accessory(cosmetic){x,y,w,h,d,z,t->box(x,y,w,h,d,0,0,z,t)}
    val a=if(slim)3 else 4
    box(-4,0,8,8,8,0,0);box(-4,8,8,12,4,16,16)
    box(-4-a,8,a,12,4,40,16);box(4,8,a,12,4,32,48)
    box(-4,20,4,12,4,0,16);box(0,20,4,12,4,16,48)
    val paint=Pen().apply{isFilterBitmap=false}
    for(f in faces.sortedBy{it.depth}) {
        val w=f.w.toFloat();val h=f.h.toFloat()
        val m=Transform()
        if(!m.setPolyToPoly(floatArrayOf(0f,0f,w,0f,w,h,0f,h),0,f.points,0,4)) continue
        canvas.save();canvas.concat(m);canvas.clipRect(0f,0f,w,h)
        if(f.tint!=null) canvas.drawRect(0f,0f,w,h,paint.apply{color=f.tint}) else canvas.drawBitmap(bitmap,-f.x.toFloat(),-f.y.toFloat(),paint);canvas.restore()
    }
}
private fun baseSkin(slim:Boolean):Bitmap {
    val b=Bitmap.createBitmap(64,64,Bitmap.Config.ARGB_8888)
    b.eraseColor(0xffa86549.toInt())
    val canvas=SurfaceCanvas(b)
    fun rect(x:Int,y:Int,w:Int,h:Int,c:Long){canvas.drawRect(x.toFloat(),y.toFloat(),(x+w).toFloat(),(y+h).toFloat(),Pen().apply{color=c.toInt()})}
    rect(0,0,32,11,if(slim)0xffb75c20 else 0xff392635)
    rect(24,8,8,8,if(slim)0xffb75c20 else 0xff392635)
    rect(9,12,6,1,0xfffafaff);rect(10,12,1,1,0xff3b286d);rect(13,12,1,1,0xff3b286d)
    rect(11,14,2,1,0xff6a352e)
    val shirt=if(slim)0xff688748 else 0xff168996
    rect(16,16,24,16,shirt);rect(40,16,16,8,shirt);rect(32,48,16,8,shirt)
    rect(0,16,16,16,0xff453989);rect(16,48,16,16,0xff453989)
    return b
}
@Composable fun SkinStudioScreen(back:()->Unit) {
    val vm=LocalVM.current
    val root=vm.dir(LocalGame.current)
    var slim by remember{mutableStateOf(File(root,"model").takeIf{it.exists()}?.readText()=="Alex")}
    var three by remember{mutableStateOf(false)}
    val config=LocalConfig.current
    var fitting by remember{mutableStateOf(false)}
    var yaw by remember{mutableFloatStateOf(.42f)}
    var chosen by remember{mutableStateOf(File(root,"skin.png").takeIf{it.exists()})}
    val rev by vm.changes.collectAsStateWithLifecycle()
    val list=remember(rev){vm.skins.listFiles().orEmpty().filter{it.extension=="png"}.sortedByDescending{it.lastModified()}}
    val image=remember(chosen,slim,rev){chosen?.let{BitmapFactory.decodeFile(it.path)} ?: baseSkin(slim)}
    val picker=rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()){uri->
        if(uri!=null) vm.job {
            val r=vm.app.contentResolver
            require(r.getType(uri)=="image/png")
            val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true}
            r.openInputStream(uri)!!.use{ BitmapFactory.decodeStream(it,null,opts) }
            require(opts.outWidth==64 && opts.outHeight==64 && opts.outMimeType=="image/png")
            val b=r.openInputStream(uri)!!.use{BitmapFactory.decodeStream(it)}
            val file=File(vm.skins,java.util.UUID.randomUUID().toString()+".png")
            file.outputStream().use{check(b.compress(Bitmap.CompressFormat.PNG,100,it))}
            withContext(Dispatchers.Main){chosen=file}
        }
    }
    Row(Modifier.fillMaxSize().padding(horizontal=20.dp),horizontalArrangement=Arrangement.spacedBy(10.dp)) {
        Column(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)) {
        Line {Action(s("Back"),click=back);Title(s("Skin studio"),14)}
        Canvas(Modifier.weight(1f).fillMaxWidth().background(tile,shape).pointerInput(three) {
            if(three) detectDragGestures{change,delta->change.consume();yaw+=delta.x*.015f}
        }) {
            drawIntoCanvas{cv->
                if(three) drawSkin(cv.nativeCanvas,image,size.width,size.height,yaw,slim,.22f,config.cosmetic)
                else {
                    drawSkin(cv.nativeCanvas,image,size.width/2,size.height,0f,slim,0f)
                    cv.nativeCanvas.save();cv.nativeCanvas.translate(size.width/2,0f)
                    drawSkin(cv.nativeCanvas,image,size.width/2,size.height,PI.toFloat(),slim,0f);cv.nativeCanvas.restore()
                }
            }
        }
        Tabs(listOf("Steve","Alex"),if(slim)1 else 0){slim=it==1}
        }
        Stack(Modifier.weight(1f)) {
            Tabs(listOf("2D","3D",s("Cosmetics")),if(fitting)2 else if(three)1 else 0){three=it!=0;fitting=it==2}
            if(fitting){
                accessories.forEach{item->Action(s(item),config.cosmetic==item,Modifier.fillMaxWidth()){
                    vm.set("cosmetic."+config.player to item)
                }}
                Label(s("Local preview only · no account upload"),10,muted)
                return@Stack
            }
            var library by remember{mutableStateOf(false)}
            Line {
                Action(s("Import")){picker.launch(arrayOf("image/png"))}
                Action(s("Library"),library){library=!library}
                Action(s("Apply to instance"),true){vm.job{
                    File(root,"skin.png").outputStream().use{image.compress(Bitmap.CompressFormat.PNG,100,it)}
                    File(root,"model").atomic(if(slim)"Alex" else "Steve")
                    vm.alerts.emit("Saved locally")
                }}
            }
            Text(s("Local preview only · no account upload"),color=muted,fontSize=12.sp)
            if(!library) Image(image.asImageBitmap(),null,Modifier.fillMaxWidth().height(145.dp).glass(),contentScale=androidx.compose.ui.layout.ContentScale.Fit,filterQuality=FilterQuality.None)
            Line {Title(s("Library"));Action(s("Reset")){chosen=null}}
            list.forEach { file->Action(file.name.take(8),chosen==file,Modifier.fillMaxWidth()){chosen=file} }
        }
    }
}
