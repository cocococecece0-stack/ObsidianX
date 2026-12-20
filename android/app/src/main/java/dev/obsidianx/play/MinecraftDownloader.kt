package dev.obsidianx.play

import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONObject
import org.json.JSONArray
import java.io.File
import java.io.InputStream
import java.nio.file.Files
import java.nio.file.StandardCopyOption.*
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicInteger

internal fun ByteArray.hex()=joinToString(""){"%02x".format(it)}
internal fun InputStream.digest(algorithm:String):String=use { src->
    val md=MessageDigest.getInstance(algorithm)
    val buf=ByteArray(65536)
    while(true){
        val n=src.read(buf)
        if(n<0) break
        md.update(buf,0,n)
    }
    md.digest().hex()
}

data class Transfer(val phase:String,val done:Int,val total:Int)
data class ClientFiles(val main:String,val index:String,val jars:List<File>,val args:List<String> = emptyList())
internal data class Artifact(val path:String,val url:String,val sha:String,val size:Long=-1)
internal object MinecraftMetadata {
    fun version(manifest:JSONObject,id:String):JSONObject =
        manifest.getJSONArray("versions").objects().first { it.getString("id")==id }

    fun allows(lib:JSONObject,arch:String):Boolean {
        val rules=lib.optJSONArray("rules") ?: return true
        var allowed=false
        for(rule in rules.objects()){
            val os=rule.optJSONObject("os")
            if(os!=null){
                if(os.optString("name","linux")!="linux") continue
                if(os.has("arch") && !Regex(os.getString("arch")).matches(arch)) continue
                if(os.has("version") && !Regex(os.getString("version")).containsMatchIn(System.getProperty("os.version",""))) continue
            }
            if(rule.has("features")) continue
            allowed=rule.getString("action")=="allow"
        }
        return allowed
    }
    fun libs(game:JSONObject,fabric:JSONObject?,arch:String):List<Artifact>{
        val unique=linkedMapOf<String,Artifact>()
        for(l in fabric?.optJSONArray("libraries").objects()+game.getJSONArray("libraries").objects()){
            val parts=l.getString("name").split(':')
            if(parts.size<3 || parts[0]=="org.lwjgl" || parts.drop(3).any{it.startsWith("natives-")} || !allows(l,arch)) continue
            val key=parts.take(2).joinToString(":")+":"+parts.drop(3).joinToString(":")
            if(key in unique) continue
            // Both sides of JNA must match the Android libjnidispatch.so ABI (6.1.6).
            if(parts[0]=="net.java.dev.jna" && parts[1] in setOf("jna","jna-platform")){
                val path="net/java/dev/jna/"+parts[1]+"/5.13.0/"+parts[1]+"-5.13.0.jar"
                val sha=if(parts[1]=="jna")"1200e7ebeedbe0d10062093f32925a912020e747" else "88e9a306715e9379f3122415ef4ae759a352640d"
                unique[key]=Artifact("libraries/"+path,"https://libraries.minecraft.net/"+path,sha)
                continue
            }
            val a=l.optJSONObject("downloads")?.optJSONObject("artifact")
            if(a==null && l.has("downloads")) continue
            val path=a?.getString("path") ?: (parts[0].replace('.','/')+"/"+parts[1]+"/"+parts[2]+"/"+parts.drop(1).joinToString("-")+".jar")
            val url=a?.getString("url") ?: (l.optString("url","https://libraries.minecraft.net").trimEnd('/')+"/"+path)
            unique[key]=Artifact("libraries/"+path,url,(a?:l).optString("sha1"),(a?:l).optLong("size",-1))
        }
        return unique.values.toList()
    }
}

class MinecraftDownloader(private val root:File,private val net:Network) {
    private val progress=MutableStateFlow(Transfer("Minecraft",0,1))
    val state=progress.asStateFlow()

    private fun file(path:String):File {
        val f=File(root,path)
        require(!path.contains(':') && f.canonicalFile.toPath().startsWith(root.canonicalFile.toPath()))
        return f
    }
    private fun metadata(path:String,url:String,refresh:Boolean=false):String {
        val target=file(path)
        if(target.isFile && (!refresh || net.c.cache)) return target.readText()
        try {
            net.request(url){r->
                val raw=r.body!!.byteStream().use { src->
                    val out=java.io.ByteArrayOutputStream()
                    val buf=ByteArray(8192)
                    while(true){
                        val n=src.read(buf)
                        if(n<0)break
                        require(out.size()+n<=12*1024*1024)
                        out.write(buf,0,n)
                    }
                    out.toString("UTF-8")
                }
                when {
                    path.endsWith(".sha1")->require(raw.trim().substringBefore(" ").matches(Regex("[0-9a-fA-F]{40}")))
                    raw.trimStart().startsWith("[")->JSONArray(raw)
                    else->JSONObject(raw)
                }
                target.atomic(raw)
            }
        }catch(e:Exception){if(!target.isFile)throw e}
        return target.readText()
    }
    private suspend fun fetch(a:Artifact):File {
        val dst=file(a.path)
        val sha=a.sha.ifBlank{metadata(a.path+".sha1",a.url+".sha1").trim().substringBefore(" ")}
        require(sha.matches(Regex("[a-fA-F0-9]{40}")))
        if(dst.isFile && (a.size<0 || dst.length()==a.size) &&
            dst.inputStream().digest("SHA-1").equals(sha,true))return dst
        net.guard()
        dst.parentFile!!.mkdirs()
        val task=currentCoroutineContext()
        for(attempt in 0..2){
            val tmp=File.createTempFile("jar",".part",dst.parentFile)
            try {
                net.request(a.url){r->
                    val md=MessageDigest.getInstance("SHA-1")
                    var count=0L
                    r.body!!.byteStream().use{src->tmp.outputStream().use{out->
                        val buf=ByteArray(65536)
                        while(true) {
                            task.ensureActive()
                            val n=src.read(buf)
                            if(n<0)break
                            count+=n
                            require(count<=if(a.size>=0)a.size else 256L*1024*1024)
                            md.update(buf,0,n)
                            out.write(buf,0,n)
                        }
                    }}
                    if((a.size>=0 && count!=a.size) || !md.digest().hex().equals(sha,true))throw java.io.IOException("Checksum mismatch")
                }
                Files.move(tmp.toPath(),dst.toPath(),ATOMIC_MOVE,REPLACE_EXISTING)
                return dst
            } catch(e:CancellationException){throw e}
            catch(e:Exception){if(attempt==2)throw e;delay(500L shl attempt)}
            finally {tmp.delete()}
        }
        error("Checksum mismatch")
    }

    private fun fabric(id:String):JSONObject {
        val endpoint="https://meta.fabricmc.net/v2/versions/loader/"+id
        val path="versions/"+id+"/fabric.json"
        if(file(path).isFile)return JSONObject(file(path).readText())
        val entries=JSONArray(metadata("versions/"+id+"/loaders.json",endpoint))
        val loader=entries.objects().map{it.getJSONObject("loader")}.first{it.optBoolean("stable")}.getString("version")
        require(loader.matches(Regex("[a-zA-Z0-9.+_-]+")))
        return JSONObject(metadata(path,endpoint+"/"+loader+"/profile/json"))
    }

    suspend fun install(plan:LaunchPlan):ClientFiles=withContext(Dispatchers.IO){
        val id=plan.instance.game
        val folder="versions/"+id+"/"
        val list=JSONObject(metadata("version_manifest_v2.json","https://piston-meta.mojang.com/mc/game/version_manifest_v2.json",!file(folder+"version.json").exists()))
        val entry=MinecraftMetadata.version(list,id)
        val game=JSONObject(fetch(Artifact(folder+"version.json",entry.getString("url"),entry.getString("sha1"))).readText())
        val required=game.getJSONObject("javaVersion").getInt("majorVersion")
        require(game.getString("id")==id && (required==plan.java || required==16 && plan.java==17))
        val loader=if(plan.instance.loader=="Fabric")fabric(id) else null
        if(loader!=null)require(loader.getString("inheritsFrom")==id)
        val client=game.getJSONObject("downloads").getJSONObject("client")
        val index=game.getJSONObject("assetIndex")
        val name=index.getString("id")
        fun spec(path:String,o:JSONObject)=Artifact(path,o.getString("url"),o.getString("sha1"),o.getLong("size"))
        val json=JSONObject(fetch(spec("assets/indexes/"+name+".json",index)).readText()).getJSONObject("objects")
        val libs=MinecraftMetadata.libs(game,loader,System.getProperty("os.arch","aarch64"))
        val jar=spec(folder+"client.jar",client)
        val assets=json.keys().asSequence().map{json.getJSONObject(it)}.map{
            val h=it.getString("hash")
            val suffix=h.take(2)+"/"+h
            Artifact("assets/objects/"+suffix,"https://resources.download.minecraft.net/"+suffix,h,it.getLong("size"))
        }.distinctBy{it.sha}.toList()
        val work=libs+jar+assets
        val cursor=AtomicInteger()
        val done=AtomicInteger()
        progress.value=Transfer(id,0,work.size)
        coroutineScope {
            repeat(5){
                launch{
                    while(isActive){
                        val item=work.getOrNull(cursor.getAndIncrement()) ?: break
                        try {fetch(item)}catch(e:Exception){
                            if(e is CancellationException)throw e
                            throw java.io.IOException(item.path+": "+e.message,e)
                        }
                        val count=done.incrementAndGet()
                        if(count%8==0 || count==work.size)progress.value=Transfer(id,count,work.size)
                    }
                }
            }
        }
        ClientFiles((loader?:game).getString("mainClass"),name,(libs+jar).map{file(it.path)},
            loader?.optJSONObject("arguments")?.optJSONArray("game").strings())
    }
}
