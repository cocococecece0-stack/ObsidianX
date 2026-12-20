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

import android.os.Bundle
import androidx.activity.*
import androidx.activity.compose.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat

class MainActivity:ComponentActivity() {
    private val vm by viewModels<Launcher>()
    override fun onCreate(savedInstanceState:Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        WindowCompat.getInsetsController(window,window.decorView).apply {
            systemBarsBehavior=WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
        setContent {
            val c by vm.config.collectAsStateWithLifecycle()
            val games by vm.games.collectAsStateWithLifecycle()
            val current=games.find{it.id==c.selected} ?: games.firstOrNull()
            if(current!=null) Theme(vm,c,current) { Shell(games) }
            else Box(Modifier.fillMaxSize().background(ink),contentAlignment=Alignment.Center){ CircularProgressIndicator() }
        }
    }
}
enum class Page(val label:String,val icon:String="") {
    HOME("Play","play"), COLLECTION("Instances & Versions","layers"), MODS("Mods & Packs","puzzle"),
    SERVERS("Servers","bolt"), TOUCH("Controls & Layout","pad"), WORLDS("Saves & Worlds","folder"), STYLE("Custom Theme","brush"),
    SETTINGS("Settings","settings"), WORKSHOP("Build workshop"), SKIN("Skin studio"),
    SERVER("Direct Connect"), STATS("Diagnostics"), EDIT("Control Studio")
}

private val paths=mapOf(
    "play" to "M5 2L22 12L5 22Z",
    "layers" to "M1 7L12 1L23 7L12 13ZM1 12L4 10.4L12 15L20 10.4L23 12L12 18ZM1 17L4 15.4L12 20L20 15.4L23 17L12 23Z",
    "puzzle" to "M3 5H9V4C9 0 15 0 15 4V5H21V11H22C25 11 25 16 22 16H21V22H15C16 17 9 17 9 22H3V16C8 17 8 10 3 11Z",
    "pad" to "M2 8Q3 4 7 5L12 6L17 5Q21 4 22 8L24 17Q24 23 19 19L16 16H8L5 19Q0 23 0 17ZM6 8V10H4V12H6V14H8V12H10V10H8V8ZM15 11V13H17V11ZM18 8V10H20V8Z",
    "folder" to "M1 4H10L12 6H22V9H4L1 20ZM5 10H24L21 21H2Z",
    "brush" to "M7 14L20 1Q24 0 23 4L11 17ZM1 22Q4 20 4 17Q5 13 9 17Q14 22 1 22Z",
    "shirt" to "M1 6L8 2Q12 9 16 2L23 6L20 12L18 11V22H6V11L4 12Z",
    "bolt" to "M14 0L3 14H10L8 24L21 9H14Z",
    "cross" to "M10 2H14V10H22V14H14V22H10V14H2V10H10Z",
    "classic" to "M9 2H15V8H9ZM9 16H15V22H9ZM2 9H8V15H2ZM16 9H22V15H16Z",
    "chevron" to "M4 9L12 1L20 9L18 11L12 5L6 11ZM4 15L6 13L12 19L18 13L20 15L12 23Z",
    "settings" to "M9 1H15L16 4L19 3L22 8L20 11L22 14L19 20L16 19L15 23H9L8 19L5 20L2 15L4 12L2 9L5 3L8 4ZM8 12A4 4 0 1 0 16 12A4 4 0 1 0 8 12Z"
)
@Composable fun Glyph(name:String,side:Int=15,tint:Color=Color.White) {
    val path=remember(name){PathParser().parsePathString(paths.getValue(name)).toPath().apply{fillType=PathFillType.EvenOdd}}
    Canvas(Modifier.size(side.dp)){scale(size.width/24f,pivot=Offset.Zero){drawPath(path,tint)}}
}
@Composable fun Avatar() {
    val rows=listOf("00000000","00000000","00111100","01111110","12311321","11144111","11055011","11000011")
    val colors=listOf(0xff563829,0xffc7875c,0xffffffff,0xff443eaf,0xff87462e,0xffb05b52)
    Canvas(Modifier.size(23.dp)){
        val u=size.width/8f
        rows.forEachIndexed{y,row->row.forEachIndexed{x,d->drawRect(Color(colors[d.digitToInt()]),Offset(x*u,y*u),androidx.compose.ui.geometry.Size(u+.4f,u+.4f))}}
    }
}
@Composable private fun Sidebar(page:Page,width:Dp,count:Int,go:(Page)->Unit) {
    val c=LocalConfig.current
    val look=palette
    var profile by remember{mutableStateOf(false)}
    Column(Modifier.width(width).fillMaxHeight().background(look.rail).drawBehind{
        drawLine(edge,Offset(size.width,0f),Offset(size.width,size.height),1.dp.toPx())
    }.verticalScroll(rememberScrollState()).padding(horizontal=6.dp),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
        Image(painterResource(R.drawable.ox_logo),null,Modifier.size(44.dp).background(Brush.radialGradient(listOf(look.accent.copy(alpha=.55f),Color.Transparent))))
        Text("ObsidianX",style=androidx.compose.ui.text.TextStyle(brush=look.brand,fontFamily=pixel,fontSize=18.sp),modifier=Modifier.padding(bottom=9.dp))
        Row(Modifier.padding(bottom=8.dp),verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(4.dp)) {
            Row(Modifier.weight(1f).glass().tap{if(!c.privacy)profile=true}.padding(6.dp),
                horizontalArrangement=Arrangement.spacedBy(7.dp),verticalAlignment=Alignment.CenterVertically) {
                Avatar()
                Column(Modifier.weight(1f)) {
                    Label(if(c.privacy) s("Player") else c.player,10,bold=true)
                    Label(s(if(c.privacy)"Private" else "Offline profile"),9,muted)
                }
            }
            val skin=s("Skin studio")
            Box(Modifier.glass().semantics{contentDescription=skin}.tap{go(Page.SKIN)}.padding(6.dp)){Glyph("shirt",14)}
        }
        Page.entries.take(8).forEach { item->
            val active=item==page
            val compact=item==Page.COLLECTION
            Row(Modifier.fillMaxWidth().height(25.dp).clip(RoundedCornerShape(6.dp))
                .background(look.action(if(active).57f else 0f)).tap{go(item)}.padding(horizontal=if(compact)5.dp else 7.dp),
                verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(if(compact)3.dp else 6.dp)) {
                Glyph(item.icon,15,if(active)pink else muted)
                Box(Modifier.weight(1f)){Label(s(item.label),if(compact || s(item.label).length>17)10 else 11)}
                if(compact) Box(Modifier.background(edge,RoundedCornerShape(50)).padding(3.dp)){Label(count.toString(),9)}
            }
        }
    }
    if(profile) Modal({profile=false}) { Player();Action(s("Close")){profile=false} }
}
@Composable private fun Shell(games:List<Instance>) {
    var page by rememberSaveable{mutableStateOf(Page.HOME)}
    val vm=LocalVM.current
    val busy by vm.busy.collectAsStateWithLifecycle()
    val lang=LocalStrings.current
    val toast=remember { SnackbarHostState() }
    val go:(Page)->Unit={page=it}
    val back:()->Unit={page=when(page){
        Page.WORKSHOP->Page.MODS
        Page.EDIT->Page.TOUCH
        Page.STATS->Page.SETTINGS
        else->Page.HOME
    }}
    LaunchedEffect(lang) { vm.alerts.collect { toast.showSnackbar(lang.get(it)) } }
    BackHandler(page!=Page.HOME,back)
    val look=palette
    val railVisible=page.ordinal<8
    BoxWithConstraints(Modifier.fillMaxSize().drawBehind {
        drawRect(Brush.radialGradient(listOf(Color(0xff1a102e),base),Offset(size.width,0f),size.width*.67f))
    }) {
        val density=LocalDensity.current
        val cut=WindowInsets.safeDrawing
        val left=with(density){cut.getLeft(this,LayoutDirection.Ltr).toDp()}.coerceAtLeast(10.dp)
        val right=with(density){cut.getRight(this,LayoutDirection.Ltr).toDp()}.coerceAtLeast(10.dp)
        val inset=with(density){WindowInsets.displayCutout.getTop(this).toDp()+WindowInsets.displayCutout.getBottom(this).toDp()}
        val factor=minOf((maxWidth-left-right)/740.dp,(maxHeight-inset)/344.dp).coerceAtLeast(.65f)
        val designWidth=(maxWidth-left-right).value/factor
        val railWidth=minOf(180f,166f+(designWidth-740f)*.15f).dp
        if(railVisible) Box(Modifier.fillMaxHeight().width(left+railWidth*factor).background(look.rail))
        Row(Modifier.fillMaxSize().padding(start=left,end=right).windowInsetsPadding(cut.only(WindowInsetsSides.Vertical))) {
            CompositionLocalProvider(LocalDensity provides Density(density.density*factor,density.fontScale)) {
                if(railVisible) {Sidebar(page,railWidth,games.size,go);Spacer(Modifier.width(8.dp))}
                Box(Modifier.weight(1f).fillMaxHeight().padding(end=4.dp,top=4.dp,bottom=4.dp)) {
                    key(if(page==Page.MODS || page==Page.WORKSHOP) LocalGame.current.game+":"+LocalGame.current.loader else LocalGame.current.id,page) {
                        when(page) {
                            Page.HOME->HomeScreen(games,minOf(210f,182f+(designWidth-740f)*.25f).dp,go)
                            Page.COLLECTION->CollectionScreen(games)
                            Page.MODS->ModsScreen{go(Page.WORKSHOP)}
                            Page.WORKSHOP->PackWorkshopScreen(back)
                            Page.TOUCH->TouchScreen{go(Page.EDIT)}
                            Page.EDIT->ControlsEditorScreen(back)
                            Page.SKIN->SkinStudioScreen(back)
                            Page.SERVERS->ServersScreen()
                    Page.SERVER->Detail(s("Direct Connect"),back){DirectScreen()}
                            Page.STATS->Detail(s("Diagnostics"),back){DiagnosticsScreen()}
                            Page.SETTINGS->SettingsScreen(go)
                            Page.WORLDS->WorldsScreen()
                            Page.STYLE->StyleScreen()
                        }
                    }
                }
            }
        }
        val transfer by vm.app.engine.progress.collectAsStateWithLifecycle()
        if(busy) {
            val t=transfer
            if(t==null) LinearProgressIndicator(Modifier.fillMaxWidth().align(Alignment.TopCenter))
            else Column(Modifier.align(Alignment.TopCenter).width(230.dp).glass().padding(6.dp)){
                Label(t.phase+"   "+t.done+" / "+t.total)
                LinearProgressIndicator(progress={t.done.toFloat()/t.total},modifier=Modifier.fillMaxWidth())
            }
        }
        SnackbarHost(toast,Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing))
    }
}
@Composable fun Detail(title:String,back:()->Unit,content:@Composable ()->Unit) {
    Column(verticalArrangement=Arrangement.spacedBy(8.dp)) {
        Header(title){Action(s("Back"),click=back)}
        Box(Modifier.weight(1f)){content()}
    }
}
