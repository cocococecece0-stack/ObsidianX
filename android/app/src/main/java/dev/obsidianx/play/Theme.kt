package dev.obsidianx.play

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.Crossfade
import androidx.compose.ui.graphics.graphicsLayer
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

import android.content.res.Configuration
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.*
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupProperties
import androidx.compose.ui.draw.shadow
import kotlin.math.roundToInt

// ThemeManager.OXPalette, in StyleShelf order.
data class Palette(val rail:Color,val start:Color,val end:Color,val accent:Color) {
    fun action(opacity:Float=1f)=Brush.horizontalGradient(listOf(start.copy(alpha=opacity),end.copy(alpha=opacity)))
    fun highlight(opacity:Float=1f)=Brush.horizontalGradient(listOf(accent.copy(alpha=opacity),Color(0xffc026d3).copy(alpha=opacity)))
    val brand get()=Brush.horizontalGradient(listOf(Color(0xffa78bfa),accent))
}
val palettes=listOf(
    Palette(Color(0xff150f24),Color(0xffe11d48),Color(0xff7c3aed),Color(0xff7c3aed)),
    Palette(Color(0xff2d193e),Color(0xffb242af),Color(0xff7436db),Color(0xffe5a3ff)),
    Palette(Color(0xff21142f),Color(0xffd51b33),Color(0xff8314be),Color(0xffc17aff)),
    Palette(Color(0xff0d162a),Color(0xff2753c9),Color(0xff672bc6),Color(0xff479df9))
)
val base=Color(0xff0f0b18)
val ink=Color(0xff090612)
val tile=Color(0xd91b142b)
val edge=Color(0xff352754)
val muted=Color(0xff9b92b3)
val track=Color(0xff483b59)
val pink=Color(0xfff15491)
val ruby=Color(0xffe11d48)
val accent=Color(0xffa78bfa)
val shape=RoundedCornerShape(8.dp)
val palette:Palette @Composable get()=palettes[LocalConfig.current.palette]
val pixel=FontFamily(Font(R.font.monocraft))
val LocalConfig=staticCompositionLocalOf { Config() }
val LocalGame=staticCompositionLocalOf<Instance>{error("No instance")}
val LocalVM=staticCompositionLocalOf<Launcher>{error("No launcher")}
private val ids=ConcurrentHashMap<String,Int>()
class Strings(val context:android.content.Context, val language:String) {
    private val extra=mapOf(
        "New layout" to ("Новая раскладка" to "Нова розкладка"),
        "No worlds" to ("В этой сборке пока нет миров" to "У цій збірці ще немає світів"),
        "Renderer unavailable" to ("Нет библиотек рендерера" to "Немає бібліотек рендерера"),
        "Unsupported version" to ("Поддерживаются Vanilla и Fabric для Java 17/21" to "Підтримуються Vanilla та Fabric для Java 17/21"),
        "Unsupported ABI" to ("Требуется ARM64 или x86_64" to "Потрібно ARM64 або x86_64"),
        "Return" to ("В лаунчер" to "До лаунчера"),
        "Exit game?" to ("Выйти из игры? Сначала сохраните мир." to "Вийти з гри? Спочатку збережіть світ."),
        "Mouse" to ("Мышь" to "Миша"),
        "Operation failed" to ("Операция не выполнена" to "Операцію не виконано"),
        "Archive" to ("В архив" to "До архіву"),
        "Archive instance?" to ("Убрать сборку в архив?" to "Перемістити збірку до архіву?"),
        "Render scale" to ("Масштаб рендера" to "Масштаб рендерингу"),
        "No telemetry" to ("Нет данных игровой сессии" to "Немає даних ігрового сеансу"),
        "Import CSV" to ("Открыть CSV" to "Відкрити CSV"),
        "Battery" to ("Аккумулятор" to "Акумулятор"),
        "CurseForge API key" to ("Ключ API CurseForge" to "Ключ API CurseForge"),
        "Preview build" to ("Тестовая версия" to "Тестова версія"),
        "Wi-Fi downloads" to ("Загружать по Wi-Fi" to "Завантажувати через Wi-Fi")
    )
    fun get(k:String):String {
        extra[k]?.let { return when(language) {
            "ru"->it.first;"uk"->it.second
            else->k
        } }
        val id=ids.getOrPut(k) {
            val code=MessageDigest.getInstance("SHA-256").digest(k.toByteArray()).take(8).joinToString(""){"%02x".format(it)}
            context.resources.getIdentifier("ox_"+code,"string",context.packageName)
        }
        return if(id!=0) context.getString(id) else k
    }
}
val LocalStrings=staticCompositionLocalOf<Strings>{error("No language")}
@Composable fun s(key:String)=LocalStrings.current.get(key)
@Composable fun Theme(vm:Launcher,c:Config,g:Instance,content:@Composable ()->Unit) {
    val context=LocalContext.current
    val strings=remember(c.language,context) {
        val cfg=Configuration(context.resources.configuration)
        cfg.setLocale(Locale.forLanguageTag(c.language))
        Strings(context.createConfigurationContext(cfg),c.language)
    }
    MaterialTheme(colorScheme=darkColorScheme(primary=accent,onPrimary=ink,surface=tile,background=base,onSurface=Color.White,onBackground=Color.White)) {
        CompositionLocalProvider(LocalStrings provides strings,LocalConfig provides c,LocalGame provides g,LocalVM provides vm,content=content)
    }
}
@Composable fun Label(text:String,size:Int=11,color:Color=Color.White,bold:Boolean=false) {
    Text(text,fontSize=size.sp,lineHeight=(size+2).sp,color=color,fontWeight=if(bold) FontWeight.SemiBold else FontWeight.Medium,
        maxLines=1,softWrap=false,overflow=TextOverflow.Ellipsis,style=TextStyle(fontFeatureSettings="tnum"))
}
@Composable fun Title(text:String,size:Int=11) {
    Text(text,fontFamily=pixel,fontSize=size.sp,lineHeight=(size+3).sp,color=Color.White,maxLines=1,overflow=TextOverflow.Ellipsis)
}
@Composable fun Modifier.tap(action:()->Unit):Modifier {
    val source=remember{MutableInteractionSource()}
    val down by source.collectIsPressedAsState()
    val scale by animateFloatAsState(if(down).96f else 1f,spring(.8f,540f),label="press")
    return graphicsLayer{scaleX=scale;scaleY=scale}.clickable(source,indication=null,onClick=action)
}
@Composable fun TransferAction(title:String,percent:Int?,mod:Modifier=Modifier.height(30.dp),large:Boolean=false,click:()->Unit) {
    val fraction by animateFloatAsState((percent?:0).coerceIn(0,100)/100f,label="bytes")
    Box(mod.glass().background(palette.action()).tap(click),contentAlignment=Alignment.Center){
        Box(Modifier.matchParentSize()){
            Box(Modifier.fillMaxHeight().fillMaxWidth(fraction).background(Color.White.copy(alpha=.22f)))
        }
        Column(Modifier.padding(horizontal=9.dp),horizontalAlignment=Alignment.CenterHorizontally){
            Crossfade(title,label="action"){
                val caption=it+if(percent==null) "" else " $percent%"
                if(large && percent==null) Title(caption,20) else Label(caption,if(large)16 else 10,bold=true)
            }
            if(large) Label(LocalGame.current.loader+" · "+LocalConfig.current.renderer.name+" · "+s("Preview build"),10)
        }
    }
}
@Composable fun PlayAction(g:Instance,large:Boolean=false,address:String?=null) {
    val vm=LocalVM.current
    val t by vm.app.engine.progress.collectAsState()
    val p=t?.let{(it.done.toDouble()*100/it.total.toDouble().coerceAtLeast(1.0)).toInt()}
    var showStop by remember(t!=null){mutableStateOf(false)}
    LaunchedEffect(t!=null){if(t!=null){kotlinx.coroutines.delay(600);showStop=true}}
    TransferAction(s(if(p==null) (if(address!=null)"Join" else if(large)"PLAY" else "Play") else if(!showStop)"Launching…" else "Stop"),
        p,if(large) Modifier.fillMaxWidth().height(52.dp) else Modifier.height(29.dp),large){
        if(t!=null) vm.stopLaunch() else vm.launch(g,address)
    }
}
@Composable fun Modifier.glass(active:Boolean=false,shelf:Boolean=false):Modifier {
    val c=LocalConfig.current
    val tint=palette.accent
    val form=if(shelf) RoundedCornerShape(c.radius.dp) else shape
    val glow=tint.copy(alpha=c.glow/350f)
    return this.then(if(active) Modifier.shadow(6.dp,form,false,glow,glow) else Modifier)
        .clip(form).background(if(shelf) palette.rail.copy(alpha=.65f) else tile)
        .background(tint.copy(alpha=if(active) c.glow/500f else 0f))
        .border(if(active) 1.4.dp else .7.dp,if(active)tint else edge,form)
}
@Composable fun Panel(mod:Modifier=Modifier,active:Boolean=false,content:@Composable ColumnScope.()->Unit) {
    Column(mod.glass(active,true).padding(horizontal=12.dp,vertical=8.dp),verticalArrangement=Arrangement.spacedBy(5.dp),content=content)
}
@Composable fun Action(text:String,active:Boolean=false,mod:Modifier=Modifier,click:()->Unit) {
    Box(mod.height(28.dp).glass().then(if(active) Modifier.background(palette.highlight()) else Modifier)
        .tap(click).padding(horizontal=9.dp),contentAlignment=Alignment.Center) { Label(text,10,bold=true) }
}
@Composable fun Line(content:@Composable RowScope.()->Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalAlignment=Alignment.CenterVertically,content=content)
}
@Composable fun Stack(mod:Modifier=Modifier,content:@Composable ColumnScope.()->Unit) {
    Column(mod.fillMaxHeight().verticalScroll(rememberScrollState()).padding(bottom=6.dp),verticalArrangement=Arrangement.spacedBy(8.dp),content=content)
}
@Composable fun Field(value:String,label:String,mod:Modifier=Modifier,secret:Boolean=false,update:(String)->Unit) {
    val source=remember{MutableInteractionSource()}
    val focus by source.collectIsFocusedAsState()
    BasicTextField(value,{update(it.take(2048))},mod.height(30.dp).glass(focus).padding(horizontal=9.dp)
        .semantics {contentDescription=label},singleLine=true,interactionSource=source,cursorBrush=SolidColor(accent),
        visualTransformation=if(secret) PasswordVisualTransformation() else VisualTransformation.None,
        textStyle=TextStyle(color=Color.White,fontSize=11.sp),decorationBox={input->
            Box(contentAlignment=Alignment.CenterStart){
                if(value.isEmpty()) Label(label,11,muted)
                input()
            }
        })
}
@Composable fun Choice(value:String,choices:List<String>,mod:Modifier=Modifier,title:@Composable (String)->String={it},select:(String)->Unit) {
    var open by remember { mutableStateOf(false) }
    Box(mod) {
        Row(Modifier.fillMaxWidth().height(25.dp).glass().tap{open=true}.padding(horizontal=8.dp),verticalAlignment=Alignment.CenterVertically) {
            Box(Modifier.weight(1f)){Label(title(value),10)}
            Glyph("chevron",11,muted)
        }
        if(open) Popup(alignment=Alignment.Center,onDismissRequest={open=false},properties=PopupProperties(focusable=true)) {
            Column(Modifier.width(194.dp).heightIn(max=210.dp).clip(shape).background(base).glass().verticalScroll(rememberScrollState()).padding(4.dp)) {
                choices.distinct().forEach{v->Action(title(v),v==value,Modifier.fillMaxWidth()){open=false;select(v)}}
            }
        }
    }
}
@Composable fun Modal(close:()->Unit,content:@Composable ColumnScope.()->Unit) {
    Dialog(onDismissRequest=close) {
        Panel(Modifier.widthIn(max=380.dp).clip(shape).background(base).verticalScroll(rememberScrollState()),content=content)
    }
}
@Composable fun Confirm(label:String,close:()->Unit,accept:()->Unit) {
    Modal(close) {
        Text(label,fontSize=12.sp,color=Color.White)
        Line { Action(s("Cancel")){close()};Action(s("Apply"),true){close();accept()} }
    }
}
@Composable fun Tabs(labels:List<String>,selected:Int,mod:Modifier=Modifier,pick:(Int)->Unit) {
    Row(mod.fillMaxWidth().glass().padding(3.dp),horizontalArrangement=Arrangement.spacedBy(3.dp)) {
        labels.forEachIndexed{i,t->
            Box(Modifier.weight(1f).height(25.dp).clip(RoundedCornerShape(6.dp))
                .background(palette.highlight(if(i==selected).55f else 0f)).tap{pick(i)},contentAlignment=Alignment.Center){Label(t,10)}
        }
    }
}
@Composable fun OXToggle(value:Boolean,label:String="",change:(Boolean)->Unit) {
    Row(Modifier.height(21.dp).semantics { role=Role.Switch;toggleableState=androidx.compose.ui.state.ToggleableState(value) }
        .tap{change(!value)},verticalAlignment=Alignment.CenterVertically) {
        if(label.isNotEmpty()) Box(Modifier.weight(1f)){Label(label,10)}
        Box(Modifier.size(28.dp,15.dp).clip(RoundedCornerShape(50)).background(track)
            .then(if(value)Modifier.background(palette.highlight()) else Modifier).padding(2.dp),
            contentAlignment=if(value)Alignment.CenterEnd else Alignment.CenterStart) {
            Box(Modifier.size(11.dp).background(Color.White,androidx.compose.foundation.shape.CircleShape))
        }
    }
}
@Composable fun Meter(value:Float,range:ClosedFloatingPointRange<Float>,color:Color=Color.White,change:((Float)->Unit)?=null) {
    val fraction=((value-range.start)/(range.endInclusive-range.start)).coerceIn(0f,1f)
    val handler by rememberUpdatedState(change)
    val fill=palette.highlight()
    val input=if(change==null) Modifier else Modifier.pointerInput(range){
        detectTapGestures{handler?.invoke(range.start+(range.endInclusive-range.start)*(it.x/size.width).coerceIn(0f,1f))}
    }.pointerInput(range){detectHorizontalDragGestures{drag,_->
        drag.consume();handler?.invoke(range.start+(range.endInclusive-range.start)*(drag.position.x/size.width).coerceIn(0f,1f))
    }}.semantics{progressBarRangeInfo=ProgressBarRangeInfo(value,range);setProgress{change(it.coerceIn(range));true}}
    Canvas(Modifier.fillMaxWidth().height(18.dp).then(input)) {
        val r=5.dp.toPx()
        val x=r+(size.width-2*r)*fraction
        val a=Offset(r,center.y);val b=Offset(x,center.y)
        drawLine(track,a,Offset(size.width-r,center.y),4.dp.toPx(),StrokeCap.Round)
        drawLine(fill,a,b,4.dp.toPx(),StrokeCap.Round)
        drawCircle(color,r,b)
    }
}
@Composable fun Header(title:String,content:@Composable RowScope.()->Unit={}) {
    Row(Modifier.fillMaxWidth().height(32.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)) {
        Box(Modifier.weight(1f)){Title(title,15)}
        content()
    }
}
@Composable fun Current() {
    val vm=LocalVM.current
    val games by vm.games.collectAsStateWithLifecycle()
    Choice(LocalGame.current.id,games.map{it.id},Modifier.width(143.dp),title={id->
        val game=games.find{it.id==id}
        if(LocalConfig.current.privacy) game?.loader.orEmpty() else game?.name.orEmpty()
    }){id->games.find{it.id==id}?.let{vm.select(it)}}
}
