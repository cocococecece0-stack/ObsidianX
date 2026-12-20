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

import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

object Keys {
    fun codes(text:String):List<Int> = text.trim().split(Regex("""[\s+]+""")).mapNotNull{it.toIntOrNull()}
    fun valid(text:String)=text.trim().matches(Regex("""\d+([ +]+\d+)*""")) && codes(text).all{it in 32..348} && codes(text).size<=8
    fun names(text:String,space:String="Space")=codes(text).joinToString(" + ") { n->
        when(n) {
            32->space;256->"Esc";257->"Enter";258->"Tab";259->"Backspace";260->"Ins";261->"Del"
            262->"→";263->"←";264->"↓";265->"↑";340,344->"Shift";341,345->"Ctrl";342,346->"Alt"
            in 290..314->"F"+(n-289)
            in 48..57,in 65..90->n.toChar().toString()
            else->"GLFW "+n
        }
    }
}
data class Pad(val x:Float=.45f,val y:Float=.45f,val keys:String="32",val chat:String?=null,val side:Float=56f,val alpha:Float=.8f) {
    fun json()=JSONObject().put("x",x.toDouble()).put("y",y.toDouble()).put("keys",keys)
        .put("chat",chat).put("side",side.toDouble()).put("alpha",alpha.toDouble())
}
internal fun loadPads(layouts:File,cfg:Config,filename:String)=mutableStateListOf<Pad>().apply {
    val file=File(layouts,filename)
    if(file.isFile) runCatching {
        addAll(JSONArray(file.readText()).objects().map {
            Pad(it.getDouble("x").toFloat(),it.getDouble("y").toFloat(),it.getString("keys"),
                if(it.has("chat")) it.getString("chat") else null,it.getDouble("side").toFloat(),it.getDouble("alpha").toFloat())
        })
    }
    if(isEmpty()) {
        val side=listOf(33f,42f,52f)[cfg.preset]
        add(Pad(.90f,.75f,"32",side=side*1.32f))
        add(Pad(.12f,.49f,"87",side=side))
        add(Pad(.04f,.70f,"65",side=side))
        add(Pad(.12f,.70f,"83",side=side))
        add(Pad(.20f,.70f,"68",side=side))
        add(Pad(.90f,.05f,"256",side=side))
        add(Pad(.79f,.05f,"84",side=side))
    }
}

@Composable fun ControlsEditorScreen(back:()->Unit) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val cfg=LocalConfig.current
    var filename by remember{mutableStateOf(cfg.layout.ifEmpty{"OX-"+UUID.randomUUID().toString()+".json"})}
    val pads=remember {loadPads(vm.layouts,cfg,filename)}
    var selected by remember{mutableIntStateOf(0)}
    val space=s("Space")
    val b=pads[selected]
    val valid=pads.all{it.chat?.let{cmd->cmd.startsWith("/") && cmd.length in 2..256 && cmd.none(Char::isISOControl)} ?: Keys.valid(it.keys)}
    Column(Modifier.padding(horizontal=14.dp),verticalArrangement=Arrangement.spacedBy(7.dp)) {
        Row(Modifier.fillMaxWidth().glass().padding(5.dp),horizontalArrangement=Arrangement.spacedBy(7.dp),verticalAlignment=Alignment.CenterVertically) {
                Action(s("Back"),click=back)
                Title(s("Control Studio"),12)
                Spacer(Modifier.weight(1f))
                Action("+"){if(pads.size<64){pads.add(Pad());selected=pads.lastIndex}}
                if(valid) Action(s("Save"),true){
                    val file=File(vm.layouts,filename)
                    val text=JSONArray(pads.map{it.json()}).toString()
                    vm.job{file.atomic(text);vm.set("layout."+g.id to file.name);vm.alerts.emit("Saved locally")}
                }
                Action(s("New layout")){filename="OX-"+UUID.randomUUID().toString()+".json";selected=0;pads.clear();pads.add(Pad())}
            }
        Row(Modifier.weight(1f),horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            BoxWithConstraints(Modifier.fillMaxHeight().weight(1f).clip(shape)) {
                Image(painterResource(R.drawable.fortress),null,Modifier.matchParentSize(),contentScale=ContentScale.Crop)
                Box(Modifier.matchParentSize().background(ink.copy(alpha=.57f)))
                Canvas(Modifier.matchParentSize()){
                    val spacing=14.dp.toPx()
                    for(i in 0..(size.width/spacing).toInt()) drawLine(Color.White.copy(alpha=.09f),androidx.compose.ui.geometry.Offset(i*spacing,0f),androidx.compose.ui.geometry.Offset(i*spacing,size.height),1f)
                    for(i in 0..(size.height/spacing).toInt()) drawLine(Color.White.copy(alpha=.09f),androidx.compose.ui.geometry.Offset(0f,i*spacing),androidx.compose.ui.geometry.Offset(size.width,i*spacing),1f)
                }
                val tint=palette.accent
                pads.forEachIndexed { i,pad->
                    val side=minOf(pad.side.dp,maxWidth,maxHeight)
                    val dx=with(LocalDensity.current){ (maxWidth-side).toPx().coerceAtLeast(1f) }
                    val dy=with(LocalDensity.current){ (maxHeight-side).toPx().coerceAtLeast(1f) }
                    Box(Modifier.offset{IntOffset((pad.x*dx).toInt(),(pad.y*dy).toInt())}.size(side)
                        .clip(shape).background((if(selected==i) tint else ink).copy(alpha=pad.alpha))
                        .border(1.dp,accent,shape).tap{selected=i}.pointerInput(i,dx,dy,cfg.sensitivity) {
                            detectDragGestures(onDragStart={selected=i}){change,move->
                                change.consume()
                                val old=pads[i]
                                pads[i]=old.copy(x=(old.x+move.x/dx*cfg.sensitivity/100).coerceIn(0f,1f),y=(old.y+move.y/dy*cfg.sensitivity/100).coerceIn(0f,1f))
                            }
                        },contentAlignment=Alignment.Center) {
                        Label(pad.chat ?: when(pad.keys){"32"->s("Jump");"87"->"↑";"65"->"←";"83"->"↓";"68"->"→";else->Keys.names(pad.keys,space)},10)
                    }
                }
            }
            Stack(Modifier.width(212.dp).glass().padding(8.dp)) {
                Title(s("Button action"))
                Tabs(listOf(s("Keys"),s("Chat command")),if(b.chat==null)0 else 1){i->
                    if(i==1)pads[selected]=b.copy(keys="",chat=b.chat ?: "/")
                    else if(b.chat!=null)pads[selected]=b.copy(chat=null,keys="32")
                }
                if(b.chat!=null) Field(b.chat,"/home"){pads[selected]=b.copy(chat=it.take(256),keys="")}
                else {
                    Field(b.keys,s("Keys")){pads[selected]=b.copy(keys=it.take(32))}
                    Label(Keys.names(b.keys,space),12,accent)
                }
                if(!valid) Label(s(if(b.chat==null)"Keys" else "Chat command")+" !",12,ruby)
                Label(s("Button size")+" · "+b.side.toInt())
                Meter(b.side,32f..160f){pads[selected]=pads[selected].copy(side=it)}
                Label(s("Button Opacity")+" · "+(b.alpha*100).toInt()+"%")
                Meter(b.alpha,.15f..1f){pads[selected]=pads[selected].copy(alpha=it)}
                Action(s("Mirror for left hand"),mod=Modifier.fillMaxWidth()){pads.indices.forEach{i->pads[i]=pads[i].copy(x=1f-pads[i].x)}}
                if(pads.size>1) Action(s("Delete")){pads.removeAt(selected);selected=0}
            }
        }
        Line {
            listOf("32","87","65","83","68","340","341","69","84","256","292").forEach{code->
                Action("+ "+when(code){"32"->s("Jump");"340"->s("Sneak");"341"->s("Sprint");"69"->s("Inventory");"84"->s("Chat");else->Keys.names(code,space)}){if(pads.size<64){pads.add(Pad(keys=code));selected=pads.lastIndex}}
            }
        }
    }
}
