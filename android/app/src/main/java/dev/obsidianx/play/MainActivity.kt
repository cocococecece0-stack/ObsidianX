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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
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
enum class Page(val label:String) {
    HOME("Play"), COLLECTION("Instances & Versions"), MODS("Mods & Packs"), WORKSHOP("Build workshop"),
    TOUCH("Controls"), SKIN("Skin studio"), SERVER("Direct Connect"), STATS("Diagnostics"), SETTINGS("Settings")
}
@Composable private fun Shell(games:List<Instance>) {
    var page by rememberSaveable{mutableStateOf(Page.HOME)}
    val vm=LocalVM.current
    val busy by vm.busy.collectAsStateWithLifecycle()
    val lang=LocalStrings.current
    val toast=remember { SnackbarHostState() }
    LaunchedEffect(lang) { vm.alerts.collect { toast.showSnackbar(lang.get(it)) } }
    BackHandler(page!=Page.HOME) { page=Page.HOME }
    val icons=listOf(Icons.Default.PlayArrow,Icons.Default.List,Icons.Default.AddCircle,Icons.Default.Build,
        Icons.Default.Edit,Icons.Default.Person,Icons.Default.Send,Icons.Default.Info,Icons.Default.Settings)
    Box(Modifier.fillMaxSize().background(Brush.linearGradient(listOf(ink,Color(0xff1b102e),ink)))) {
        Row(Modifier.fillMaxSize().imePadding()) {
            val safe=WindowInsets.safeDrawing
            Column(Modifier.background(rail).windowInsetsPadding(safe.only(WindowInsetsSides.Start+WindowInsetsSides.Vertical))
                .width(152.dp).fillMaxHeight().verticalScroll(rememberScrollState()).padding(7.dp),
                horizontalAlignment=Alignment.CenterHorizontally) {
                Image(painterResource(R.drawable.ox_logo),null,Modifier.size(36.dp))
                Text("ObsidianX",fontFamily=pixel,color=accent,fontSize=15.sp)
                Spacer(Modifier.height(5.dp))
                Page.entries.forEachIndexed { i,item->
                    val selected=page==item
                    Row(Modifier.fillMaxWidth().heightIn(min=33.dp).clip(shape)
                        .then(if(selected) Modifier.background(hot) else Modifier)
                        .clickable { page=item }.padding(horizontal=7.dp,vertical=6.dp),
                        verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                        Icon(icons[i],null,Modifier.size(16.dp),tint=if(selected) Color.White else accent)
                        Text(s(item.label),fontSize=11.sp,lineHeight=13.sp,maxLines=2,color=Color.White)
                    }
                }
            }
            Box(Modifier.weight(1f).fillMaxHeight().windowInsetsPadding(safe.only(WindowInsetsSides.End+WindowInsetsSides.Vertical)).padding(9.dp)) {
                key(LocalGame.current.id,page) {
                    when(page) {
                        Page.HOME->HomeScreen(games){page=it}
                        Page.COLLECTION->CollectionScreen(games)
                        Page.MODS->ModsScreen()
                        Page.WORKSHOP->PackWorkshopScreen()
                        Page.TOUCH->ControlsEditorScreen()
                        Page.SKIN->SkinStudioScreen()
                        Page.SERVER->DirectScreen()
                        Page.STATS->DiagnosticsScreen()
                        Page.SETTINGS->SettingsScreen()
                    }
                }
            }
        }
        if(busy) LinearProgressIndicator(Modifier.fillMaxWidth().align(Alignment.TopCenter))
        SnackbarHost(toast,Modifier.align(Alignment.BottomCenter).windowInsetsPadding(WindowInsets.safeDrawing))
    }
}
