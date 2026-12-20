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

import android.content.res.Configuration
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

val ink=Color(0xff0f0b18)
val rail=Color(0xff150f24)
val tile=Color(0xff20172f)
val edge=Color(0xff392a53)
val muted=Color(0xffb7aaca)
val accent=Color(0xffb995ff)
val violet=Color(0xff7c3aed)
val ruby=Color(0xffe11d48)
val hot=Brush.horizontalGradient(listOf(ruby,violet))
val pixel=FontFamily(Font(R.font.monocraft))
val shape=RoundedCornerShape(11.dp)
val LocalConfig=staticCompositionLocalOf { Config() }
val LocalGame=staticCompositionLocalOf<Instance>{error("No instance")}
val LocalVM=staticCompositionLocalOf<Launcher>{error("No launcher")}
private val ids=ConcurrentHashMap<String,Int>()
class Strings(val context:android.content.Context, val language:String) {
    private val extra=mapOf(
        "New layout" to ("Новая раскладка" to "Нова розкладка"),
        "Runtime missing" to ("Среда JVM не подключена. Запуск игры недоступен." to "Середовище JVM не підключене. Запуск гри недоступний."),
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
            else->if(k=="Runtime missing") "JVM runtime not connected. Game launch unavailable." else k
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
    MaterialTheme(colorScheme=darkColorScheme(primary=accent,onPrimary=ink,surface=tile,background=ink,onSurface=Color.White,onBackground=Color.White)) {
        CompositionLocalProvider(LocalStrings provides strings,LocalConfig provides c,LocalGame provides g,LocalVM provides vm,content=content)
    }
}
@Composable fun Label(text:String,size:Int=12,color:Color=Color.White,bold:Boolean=false) {
    Text(text,fontSize=size.sp,lineHeight=(size+3).sp,color=color,fontWeight=if(bold) FontWeight.Bold else FontWeight.Medium,maxLines=1,overflow=TextOverflow.Ellipsis)
}
@Composable fun Panel(mod:Modifier=Modifier,active:Boolean=false,content:@Composable ColumnScope.()->Unit) {
    Column(mod.clip(shape).background(if(active) Color(0xff35214f) else tile)
        .border(1.dp,if(active) accent else edge,shape).padding(10.dp),verticalArrangement=Arrangement.spacedBy(6.dp),content=content)
}
@Composable fun Action(text:String,active:Boolean=false,mod:Modifier=Modifier,click:()->Unit) {
    val bg=if(active) hot else Brush.linearGradient(listOf(Color(0xff392950),Color(0xff2b213e)))
    Box(mod.heightIn(min=36.dp).clip(shape).background(bg).clickable(onClick=click).padding(horizontal=10.dp,vertical=7.dp),contentAlignment=Alignment.Center) {
        Label(text,12,bold=true)
    }
}
@Composable fun Line(content:@Composable RowScope.()->Unit) {
    Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),horizontalArrangement=Arrangement.spacedBy(6.dp),verticalAlignment=Alignment.CenterVertically,content=content)
}
@Composable fun Stack(mod:Modifier=Modifier,content:@Composable ColumnScope.()->Unit) {
    Column(mod.fillMaxHeight().verticalScroll(rememberScrollState()).padding(bottom=6.dp),verticalArrangement=Arrangement.spacedBy(8.dp),content=content)
}
@Composable fun Field(value:String,label:String,mod:Modifier=Modifier,update:(String)->Unit) {
    OutlinedTextField(value,{update(it.take(2048))},mod,label={Label(label,11,muted)},shape=shape,singleLine=true,textStyle=LocalTextStyle.current.copy(fontSize=13.sp))
}
@Composable fun Choice(value:String,choices:List<String>,mod:Modifier=Modifier,title:@Composable (String)->String={it},select:(String)->Unit) {
    var open by remember { mutableStateOf(false) }
    Box(mod) {
        Action(title(value)+"   ▾",mod=Modifier.fillMaxWidth()){open=true}
        DropdownMenu(expanded=open,onDismissRequest={open=false}) {
            choices.distinct().forEach { v-> DropdownMenuItem(text={Text(title(v))},onClick={open=false;select(v)}) }
        }
    }
}
@Composable fun Confirm(label:String,close:()->Unit,accept:()->Unit) {
    AlertDialog(onDismissRequest=close,text={Text(label)},confirmButton={Action(s("Apply"),true){close();accept()}},
        dismissButton={Action(s("Cancel")){close()}})
}
