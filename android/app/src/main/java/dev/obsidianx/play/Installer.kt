package dev.obsidianx.play

import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import java.util.zip.ZipFile
import org.json.JSONObject
import okhttp3.HttpUrl.Companion.toHttpUrl
import java.util.UUID

private const val MB=1048576L
data class Incoming(val file:File,val host:String,val kinds:List<Kind>)
class Installer(val vm:Launcher,val g:Instance,val net:Network) {
    private val root=vm.dir(g)
    private val sources=CatalogProviders(net,g)
    private fun safe(s:String)=s.isNotBlank() && s.length<=180 && !s.startsWith('.') &&
        s.none{it in "/\\:" || it.isISOControl() || it.category==CharCategory.FORMAT}
    private fun copy(input:InputStream,file:File,limit:Long,sha:String="",expected:Long=0) {
        require(!file.exists())
        file.parentFile!!.mkdirs()
        val md=MessageDigest.getInstance(if(sha.length==40) "SHA-1" else "SHA-512")
        var count=0L
        file.outputStream().use { out->
            val buf=ByteArray(65536)
            while(true) {
                val n=input.read(buf)
                if(n<0) break
                count+=n
                if(expected>0) vm.installing.value?.let{ (id,_) ->
                    vm.installing.value=id to (100*count/expected).toInt().coerceAtMost(99)
                }
                require(count<=limit) { "Unsupported or oversized download" }
                out.write(buf,0,n);md.update(buf,0,n)
            }
        }
        require(count>0 && (expected==0L || expected==count))
        if(sha.isNotEmpty()) check(md.digest().joinToString(""){"%02x".format(it)}.equals(sha,true)) { "Checksum mismatch" }
    }
    private fun inspect(file:File):List<Kind> = ZipFile(file).use { zip->
        require(zip.size()<=50000)
        val names=zip.entries().asSequence().map{it.name}.toSet()
        when {
            file.extension=="jar" -> when {
                names.any{it in listOf("plugin.yml","paper-plugin.yml","bungee.yml","velocity-plugin.json")} -> listOf(Kind.PLUGIN)
                when(g.loader) {
                    "Fabric" -> "fabric.mod.json" in names
                    "Quilt" -> "quilt.mod.json" in names || "fabric.mod.json" in names
                    "Forge" -> "META-INF/mods.toml" in names || "mcmod.info" in names
                    "NeoForge" -> "META-INF/neoforge.mods.toml" in names || "META-INF/mods.toml" in names
                    else -> false
                } -> listOf(Kind.MOD)
                else -> emptyList()
            }
            "modrinth.index.json" in names -> listOf(Kind.PACK)
            file.extension=="mrpack" -> emptyList()
            else -> buildList {
                if("pack.mcmeta" in names) add(Kind.RESOURCE)
                if(names.any{it.startsWith("shaders/")}) add(Kind.SHADER)
                if(names.any{it.startsWith("mods/") || it.startsWith("config/")}) add(Kind.PACK)
            }
        }
    }
    fun download(url:String,name:String,sha:String="",size:Long=0):Incoming {
        val ext=name.substringAfterLast('.',"").lowercase()
        require(safe(name) && ext in listOf("jar","zip","mrpack")) { "Unsupported or oversized download" }
        val dir=File(vm.app.cacheDir,"web/"+UUID.randomUUID())
        val file=File(dir,name.substringBeforeLast('.')+"."+ext)
        var host=""
        try {
            net.request(url) { r->
                host=r.request.url.host
                val limit=if(ext=="jar") 64*MB else 512*MB
                val body=r.body!!
                require(body.contentLength()<=limit)
                copy(body.byteStream(),file,limit,sha,size)
            }
            return Incoming(file,host,inspect(file).also{require(it.isNotEmpty()){"Unsupported or oversized download"}})
        } catch(e:Exception) { dir.deleteRecursively(); throw e }
    }
    private fun commit(files:List<File>,kind:Kind) {
        val folder=File(root,kind.dir)
        require(kind!=Kind.PACK && (folder.isDirectory || folder.mkdirs()))
        val targets=files.map{File(folder,it.name)}
        require(targets.distinct().size==files.size && targets.none{it.exists() || File(it.path+".disabled").exists()}){"Name already in use"}
        val done=mutableListOf<File>()
        try {
            files.zip(targets).forEach { (src,dst)->
                val tmp=File.createTempFile("ox-",".part",folder)
                try { src.copyTo(tmp,true);check(tmp.renameTo(dst));done.add(dst) } finally { tmp.delete() }
            }
        } catch(e:Exception) { done.forEach{it.delete()};throw e }
    }
    suspend fun install(hit:Hit,kind:Kind) {
        require(hit.verified && hit.version==g.game)
        val queue=ArrayDeque<Hit>()
        queue.add(hit)
        vm.installing.value=hit.digest to 0
        val seen=mutableSetOf<String>()
        val files=mutableListOf<File>()
        try {
            while(queue.isNotEmpty()) {
                val item=queue.removeFirst()
                if(!seen.add(item.digest)) continue
                require(seen.size<=48 && item.digest.length in listOf(40,128) && item.size>0 &&
                    files.sumOf{it.length()}+item.size<=512*MB)
                val input=download(item.file,item.artifact,item.digest,item.size)
                files.add(input.file)
                require(kind in input.kinds)
                if(kind==Kind.PACK) { unpack(input.file,hit.digest);return }
                if(kind==Kind.MOD) for(dep in item.deps) {
                    if(queue.size>100) error("Build limit exceeded")
                    queue.add(if(item.source=="CurseForge") sources.curseFile(dep.toInt(),kind)
                        else sources.release(dep.substringBefore(':'),kind,dep.substringAfter(':',"").ifEmpty{null}))
                }
            }
            commit(files,kind)
        } finally { vm.installing.value=null;files.forEach{it.parentFile!!.deleteRecursively()} }
    }
    suspend fun accept(incoming:Incoming,kind:Kind) {
        require(kind in incoming.kinds)
        if(kind==Kind.PACK) unpack(incoming.file) else commit(listOf(incoming.file),kind)
    }
    private suspend fun unpack(file:File,digest:String?=null) {
        ZipFile(file).use { zip->
            val entry=zip.getEntry("modrinth.index.json")
            val index=entry?.let{
                require(it.size in 1..(4*MB))
                JSONObject(zip.getInputStream(it).bufferedReader().use{r->r.readText()})
            }
            val deps=index?.getJSONObject("dependencies")
            if(index!=null) require(index.getString("game")=="minecraft")
            val loader=if(deps==null) g.loader else when {
                deps.has("fabric-loader")->"Fabric"
                deps.has("quilt-loader")->"Quilt"
                deps.has("neoforge")->"NeoForge"
                deps.has("forge")->"Forge"
                deps.length()==1->"Vanilla"
                else->error("Loader unavailable")
            }
            val game=deps?.getString("minecraft") ?: g.game
            val name=(index?.optString("name") ?: file.nameWithoutExtension).take(50)+" "+UUID.randomUUID().toString().take(5)
            vm.create(name,game,loader) { dir->
                if(digest!=null) File(dir,".source-digest").writeText(digest)
                var total=0L
                fun dest(path:String,size:Long):File {
                    require(path.split('/').all(::safe) && path.substringBefore('/') in listOf("mods","config","resourcepacks","shaderpacks"))
                    require(size in 0..(128*MB))
                    total+=size;require(total<=1024*MB)
                    return File(dir,path)
                }
                index?.getJSONArray("files").objects().filter{it.optJSONObject("env")?.optString("client")!="unsupported"}.forEach { item->
                    val path=item.getString("path")
                    val hash=item.getJSONObject("hashes").getString("sha512")
                    require(hash.length==128)
                    val size=item.getLong("fileSize")
                    val target=dest(path,size)
                    val url=item.getJSONArray("downloads").strings().first{it.toHttpUrl().host in setOf("cdn.modrinth.com","github.com","raw.githubusercontent.com","gitlab.com")}
                    net.request(url){r->copy(r.body!!.byteStream(),target,size,hash,size)}
                }
                for(prefix in if(index==null) listOf("") else listOf("overrides/","client-overrides/")) {
                    for(e in zip.entries().asSequence().filter{!it.isDirectory && it.name.startsWith(prefix)}) {
                        val rel=e.name.removePrefix(prefix)
                        if(rel.substringBefore('/') !in listOf("mods","config","resourcepacks","shaderpacks")) continue
                        val target=dest(rel,e.size)
                        if(prefix=="client-overrides/" && rel.startsWith("config/")) target.delete()
                        if(e.size==0L) {target.parentFile!!.mkdirs();check(target.createNewFile())}
                        else zip.getInputStream(e).use{copy(it,target,e.size)}
                    }
                }
                check(total>0)
                if(deps!=null) File(dir,"dependencies.json").atomic(deps.toString())
            }
        }
    }
}
