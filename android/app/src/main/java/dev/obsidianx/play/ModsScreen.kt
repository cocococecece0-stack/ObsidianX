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

@Composable fun ModsScreen(workshop:()->Unit) = BrowserCatalog(listOf(Kind.PACK,Kind.MOD,Kind.RESOURCE,Kind.SHADER),workshop)
@Composable fun PackWorkshopScreen(back:()->Unit) = BrowserCatalog(listOf(Kind.PACK,Kind.PLUGIN),back)

@Composable private fun BrowserCatalog(kinds:List<Kind>,navigate:()->Unit) {
    val vm=LocalVM.current
    val g=LocalGame.current
    val c=LocalConfig.current
    val net=remember(c){Network(vm.app,c)}
    val scope=rememberCoroutineScope()
    val changes by vm.changes.collectAsStateWithLifecycle()
    val busy by vm.busy.collectAsStateWithLifecycle()
    var kind by rememberSaveable{mutableStateOf(if(Kind.MOD in kinds)Kind.MOD else kinds.first())}
    var query by rememberSaveable{mutableStateOf("")}
    var browser by remember{mutableStateOf<String?>(null)}
    var hits by remember{mutableStateOf<List<Hit>?>(null)}
    var loading by remember{mutableStateOf(false)}
    var review by remember{mutableStateOf<Hit?>(null)}
    var incoming by remember{mutableStateOf<Incoming?>(null)}
    var problem by remember{mutableStateOf("")}
    val installer=remember(net,g){Installer(vm,g,net)}
    val installed=remember(changes,kind,g.id) {
        val folder=File(vm.dir(g),kind.dir)
        if(kind.dir.isEmpty()) emptyList() else folder.listFiles().orEmpty().filter{it.isFile && !it.isHidden}.sortedBy{it.name}
    }
    val packs by produceState<Set<String>>(emptySet(),changes,kind,g.id) {
        value=if(kind!=Kind.PACK) emptySet() else withContext(Dispatchers.IO){
            vm.games.value.mapNotNull{game->
                val marker=File(vm.dir(game),".source-digest")
                runCatching{if(marker.length() in 40L..128L)marker.readText() else null}.getOrNull()
            }.toSet()
        }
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
    } else Column(Modifier.padding(horizontal=if(Kind.PLUGIN in kinds)40.dp else 0.dp),verticalArrangement=Arrangement.spacedBy(8.dp)) {
        val workshop=Kind.PLUGIN in kinds
        if(workshop) {
            var url by remember {mutableStateOf("")}
            Row(Modifier.fillMaxWidth(),verticalAlignment=Alignment.CenterVertically) {
                Action(s("Back"),click=navigate)
                Box(Modifier.weight(1f),contentAlignment=Alignment.Center){Title(s("Build workshop"),14)}
                Current()
            }
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)) {
                Box(Modifier.glass().padding(horizontal=16.dp,vertical=7.dp)){Label(g.game)}
                Box(Modifier.glass(active=true).padding(horizontal=18.dp,vertical=7.dp)){Label(g.loader)}
                Label(s("Install only trusted archives and JAR files."),10,muted)
            }
            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                Field(url,"https://",Modifier.weight(1f)){url=it.trim()}
                Action(s("Import")){
                    val address=url.toHttpUrlOrNull()
                    if(address!=null && address.isHttps && address.username.isEmpty() && address.password.isEmpty()){
                        val name=address.pathSegments.last()
                        if(name.substringAfterLast('.').lowercase() in setOf("zip","mrpack","jar")){
                            if(!loading) {
                                loading=true
                                scope.launch{
                                    var tmp:Incoming?=null
                                    try {
                                        withContext(Dispatchers.IO){tmp=installer.download(address.toString(),name)}
                                        incoming=tmp
                                        tmp=null
                                    } catch(e:CancellationException){throw e}
                                    catch(_:Exception){vm.alerts.emit("Unsupported or oversized download")}
                                    finally {tmp?.file?.parentFile?.deleteRecursively();loading=false}
                                }
                            }
                        } else browser=address.toString()
                    } else vm.alerts.tryEmit("Unsupported or oversized download")
                }
            }
        } else Header(s("Mods & Packs")){
            Action(s("Build workshop"),click=navigate)
            Current()
        }
        Tabs(kinds.map{s(if(it==Kind.RESOURCE)"Texture packs" else it.title)},kinds.indexOf(kind)){i->
            if(!loading){kind=kinds[i];hits=null;problem=""}
        }
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
            Field(query,"⌕   "+s("Search"),Modifier.weight(1f)){if(!loading){query=it;hits=null}}
            if(loading) CircularProgressIndicator(Modifier.size(22.dp))
            else Action(s("Search online")){search()}
            if(hits!=null) Action(s("Installed")){hits=null}
        }
        if(problem.isNotEmpty()) Label(s(problem))
        val transfer by vm.installing.collectAsStateWithLifecycle()
        val rows=hits
        val local=installed.filter{it.name.contains(query,true)}
        if(rows?.isEmpty()==true || (rows==null && local.isEmpty())) Label(s("No matches"),12,muted)
        LazyColumn(Modifier.weight(1f),verticalArrangement=Arrangement.spacedBy(5.dp)) {
            if(rows!=null) items(rows) { h->
                Panel(Modifier.fillMaxWidth()) {
                    Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(9.dp)) {
                        Column(Modifier.weight(1f)) {
                            Label(h.name,13,bold=true)
                            Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(6.dp)) {
                                Box(Modifier.clip(shape).background(palette.highlight(.45f)).padding(horizontal=6.dp,vertical=2.dp)){Label(h.source,9,bold=true)}
                                Label(listOfNotNull(h.version,if(h.verified)g.loader else s("Unverified"),if(h.both && kind==Kind.PACK)s("Client and server") else null).joinToString(" · "),10,muted)
                            }
                        }
                        if(h.verified) {
                            val p=transfer?.takeIf{it.first==h.digest}?.second
                            val done=h.digest in packs || installed.any{it.name==h.artifact && it.length()==h.size}
                            TransferAction(s(when{p!=null->"Downloading…";done->"Installed";kind==Kind.PACK->"Install";else->"+ Add to instance"}),p){
                                if(!busy && !done) review=h
                            }
                        }
                        else Action(s("Browser")){browser=h.link}
                    }
                }
            } else items(local,key={it.path}) { file->
                Row(Modifier.fillMaxWidth().height(48.dp).glass(shelf=true).padding(horizontal=13.dp),verticalAlignment=Alignment.CenterVertically) {
                    Box(Modifier.size(30.dp).background(palette.accent,shape),contentAlignment=Alignment.Center){Glyph("puzzle")}
                    Column(Modifier.weight(1f).padding(horizontal=10.dp)){
                        Label(file.name.removeSuffix(".disabled"))
                        Label((file.length()/1024).toString()+" KB  ·  "+g.game,10,muted)
                    }
                    OXToggle(!file.name.endsWith(".disabled"),change={on->vm.job{
                        val next=File(file.parentFile,if(on) file.name.removeSuffix(".disabled") else file.name+".disabled")
                        check(!next.exists() && file.renameTo(next))
                    }})
                }
            }
        }
        Row(verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            Box(Modifier.weight(1f)){Label(g.game+"  ·  "+g.loader,10,muted)}
            Action(s("Browser"),true){browser="https://www.planetminecraft.com/"}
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
        Modal({discard()}) {
            Label(s("Install only trusted archives and JAR files."),12,bold=true)
            Text(item.host+"\n"+item.file.name+"\n"+g.name+" · "+g.game+
                if(Kind.PLUGIN in item.kinds) "\n"+s("Server only · saved in plugins/") else "")
            Action(s("Cancel")){discard()}
            if(!busy) Line { item.kinds.forEach{ dest->
                Action(s(if(dest==Kind.PACK)"New Instance" else dest.title),true) {
                    incoming=null
                    vm.job {
                        try {installer.accept(item,dest);vm.alerts.emit("Installation complete")}
                        finally {item.file.parentFile!!.deleteRecursively()}
                    }
                }
            } }
        }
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
