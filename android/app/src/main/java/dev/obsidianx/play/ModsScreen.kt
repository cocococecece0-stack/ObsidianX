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

import androidx.compose.foundation.lazy.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.activity.compose.BackHandler
import androidx.compose.ui.viewinterop.AndroidView
import android.webkit.*
import android.net.Uri
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.util.UUID

@Composable fun ModsScreen() = BrowserCatalog(listOf(Kind.MOD,Kind.RESOURCE,Kind.SHADER))
@Composable fun PackWorkshopScreen() = BrowserCatalog(listOf(Kind.PACK,Kind.PLUGIN))

@Composable private fun BrowserCatalog(kinds:List<Kind>) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val c=LocalConfig.current
    val net=remember(c){Network(vm.app,c)}
    val scope=rememberCoroutineScope()
    val changes by vm.changes.collectAsStateWithLifecycle()
    val busy by vm.busy.collectAsStateWithLifecycle()
    var kind by rememberSaveable{mutableStateOf(kinds.first())}
    var query by rememberSaveable{mutableStateOf("")}
    var browser by remember{mutableStateOf<String?>(null)}
    var hits by remember{mutableStateOf<List<Hit>?>(null)}
    var loading by remember{mutableStateOf(false)}
    var review by remember{mutableStateOf<Hit?>(null)}
    var incoming by remember{mutableStateOf<Incoming?>(null)}
    var problem by remember{mutableStateOf("")}
    val installer=remember(net,g){Installer(vm,g,net)}
    val installed=remember(changes,kind) {
        val folder=File(vm.dir(g),kind.dir)
        if(kind.dir.isEmpty()) emptyList() else folder.listFiles().orEmpty().filter{it.isFile && !it.isHidden}.sortedBy{it.name}
    }
    fun search() {
        if(loading) return
        problem="";loading=true
        scope.launch {
            try { hits=CatalogProviders(net,g).search(query,kind) }
            catch(e:CancellationException){throw e}
            catch(_:Exception){problem=if(c.cache) "Cache only" else "Sources unavailable"}
            finally { loading=false }
        }
    }
    if(browser!=null) {
        WebImportScreen(browser!!,net,{browser=null}) { item-> incoming=item;browser=null }
    } else Column(verticalArrangement=Arrangement.spacedBy(6.dp)) {
        Line {
            kinds.forEach { tab->Action(s(tab.title),tab==kind){if(!loading){kind=tab;hits=null;problem=""}} }
            Action(s("Browser")){browser="https://www.planetminecraft.com/"}
        }
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
            Field(query,s("Search"),Modifier.weight(1f)){if(!loading){query=it;hits=null}}
            if(loading) CircularProgressIndicator(Modifier.size(22.dp))
            else Action(s("Search online"),true){search()}
            if(hits!=null) Action(s("Installed")){hits=null}
        }
        Label(g.name+"  ·  "+g.game+"  ·  "+g.loader,11,accent)
        if(problem.isNotEmpty()) Label(s(problem))
        val rows=hits
        val local=installed.filter{it.name.contains(query,true)}
        if(rows?.isEmpty()==true || (rows==null && local.isEmpty())) Label(s("No matches"),12,muted)
        LazyColumn(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)) {
            if(rows!=null) items(rows) { h->
                Panel(Modifier.fillMaxWidth()) {
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)) {
                        Column(Modifier.weight(1f)) {
                            Label(h.name,13,bold=true)
                            Label(h.source+"   ·   "+h.version+"   "+(if(h.verified) s("Compatible") else s("Unverified")),11,accent)
                        }
                        if(h.verified) Action(s("Install"),true){review=h}
                        else Action(s("Browser")){browser=h.link}
                    }
                }
            } else items(local,key={it.path}) { file->
                Row(Modifier.fillMaxWidth().background(tile,shape).padding(horizontal=10.dp),verticalAlignment=Alignment.CenterVertically) {
                    Box(Modifier.weight(1f)){Label(file.name.removeSuffix(".disabled"))}
                    Switch(!file.name.endsWith(".disabled"),{on->vm.job{
                        val next=File(file.parentFile,if(on) file.name.removeSuffix(".disabled") else file.name+".disabled")
                        check(!next.exists() && file.renameTo(next))
                    }})
                }
            }
        }
    }
    review?.let { hit->
        Confirm(hit.name+"\n"+hit.source+" · "+g.game+"\n"+(if(kind==Kind.PACK) s("New Instance") else g.name)+
            (if(hit.deps.isEmpty()) "" else "\n"+s("Mods and required libraries")+" · "+hit.deps.size),{review=null}) {
            val category=kind
            vm.job{installer.install(hit,category);vm.alerts.emit("Installation complete")}
        }
    }
    incoming?.let{ item->
        fun discard(){item.file.parentFile!!.deleteRecursively();incoming=null}
        AlertDialog(onDismissRequest={discard()},title={Text(s("Install only trusted archives and JAR files."))},text={
            Text(item.host+"\n"+item.file.name+"\n"+g.name+" · "+g.game+
                if(Kind.PLUGIN in item.kinds) "\n"+s("Server only · saved in plugins/") else "")
        },dismissButton={Action(s("Cancel")){discard()}},confirmButton={
            if(!busy) Line { item.kinds.forEach{ dest->
                Action(s(if(dest==Kind.PACK)"New Instance" else dest.title),true) {
                    incoming=null
                    vm.job {
                        try {installer.accept(item,dest);vm.alerts.emit("Installation complete")}
                        finally {item.file.parentFile!!.deleteRecursively()}
                    }
                }
            } }
        })
    }
}

private val sites=mapOf("Planet Minecraft" to "https://www.planetminecraft.com/","Minecraft-Inside" to "https://minecraft-inside.ru/",
    "Minecraft Forum" to "https://www.minecraftforum.net/","Technic" to "https://www.technicpack.net/modpacks","FTB" to "https://www.feed-the-beast.com/modpacks")
@Composable fun WebImportScreen(start:String,net:Network,close:()->Unit,accept:(Incoming)->Unit) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val scope=rememberCoroutineScope()
    var address by remember{mutableStateOf(start)}
    var waiting by remember{mutableStateOf(false)}
    var web by remember { mutableStateOf<WebView?>(null) }
    fun allowed(url:String):Boolean {
        val u=url.toHttpUrlOrNull() ?: return false
        if(!u.isHttps || u.username.isNotEmpty() || u.password.isNotEmpty()) return false
        return runCatching { net.guard() }.onFailure{vm.alerts.tryEmit(if(net.c.cache)"Cache only" else "Wi-Fi downloads")}.isSuccess
    }
    fun download(url:String,name:String) {
        if(waiting || !allowed(url)) return
        waiting=true
        scope.launch {
            var cached:Incoming?=null
            try {
                withContext(Dispatchers.IO){ cached=Installer(vm,g,net).download(url,name) }
                accept(requireNotNull(cached));cached=null
            } catch(e:CancellationException) {throw e}
            catch(_:Exception){ vm.alerts.emit("Unsupported or oversized download") }
            finally {cached?.file?.parentFile?.deleteRecursively();waiting=false}
        }
    }
    BackHandler { if(web?.canGoBack()==true) web?.goBack() else close() }
    DisposableEffect(Unit){onDispose{web?.stopLoading();web?.destroy()}}
    Column {
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(5.dp)) {
            Action(s("Close")){close()}
            Action("‹"){web?.goBack()}
            Field(address,"https://",Modifier.weight(1f)){address=it}
            Action("↗",true){if(allowed(address)) web?.loadUrl(address)}
        }
        Line { sites.forEach{ (name,url)->Action(name){if(allowed(url)) web?.loadUrl(url)} } }
        if(waiting) LinearProgressIndicator(Modifier.fillMaxWidth())
        AndroidView(modifier=Modifier.fillMaxWidth().weight(1f),factory={ctx->
            WebView(ctx).apply {
                web=this
                settings.apply {
                    allowFileAccess=false;allowContentAccess=false
                    javaScriptEnabled=true;domStorageEnabled=true
                    mixedContentMode=WebSettings.MIXED_CONTENT_NEVER_ALLOW
                    setSupportMultipleWindows(false)
                }
                webViewClient=object:WebViewClient(){
                    override fun shouldOverrideUrlLoading(view:WebView,request:WebResourceRequest):Boolean {
                        val url=request.url.toString()
                        if(!allowed(url)) return true
                        val file=request.url.lastPathSegment.orEmpty()
                        if(request.isForMainFrame && file.substringAfterLast('.').lowercase() in setOf("jar","zip","mrpack")) {
                            download(url,file);return true
                        }
                        return false
                    }
                    override fun onPageFinished(view:WebView,url:String){address=url}
                }
                setDownloadListener { url,_,disposition,mime,_ ->
                    val file=Uri.parse(url).lastPathSegment.orEmpty()
                    val name=if(file.substringAfterLast('.').lowercase() in setOf("jar","zip","mrpack")) file else URLUtil.guessFileName(url,disposition,mime)
                    download(url,name)
                }
                if(allowed(start)) loadUrl(start)
            }
        })
    }
}
