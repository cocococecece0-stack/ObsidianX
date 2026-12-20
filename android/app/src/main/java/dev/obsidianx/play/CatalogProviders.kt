package dev.obsidianx.play

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.json.JSONArray
import org.json.JSONObject
import java.time.Instant
import java.util.concurrent.TimeUnit

fun JSONArray?.objects() = (0 until (this?.length() ?: 0)).mapNotNull { this?.optJSONObject(it) }
fun JSONArray?.strings() = (0 until (this?.length() ?: 0)).mapNotNull { this?.optString(it) }
enum class Kind(val title:String,val dir:String,val type:String) {
    MOD("Mods","mods","mod"), RESOURCE("Resource Packs","resourcepacks","resourcepack"),
    SHADER("Shaders","shaderpacks","shader"),PACK("Modpacks","","modpack"),PLUGIN("Server plugins","plugins","plugin")
}
data class Hit(val source:String,val name:String,val slug:String,val link:String,val version:String="",
    val verified:Boolean=false,val file:String="",val digest:String="",val size:Long=0,
    val date:Long=0,val downloads:Long=0,val artifact:String="",val deps:List<String> = emptyList(),val both:Boolean=false)

object Catalog {
    private fun norm(s:String)=s.lowercase().replace(Regex("""[\s_(-]+(fabric|quilt|forge|neoforge)\)?$"""),"").filter{it.isLetterOrDigit()}
    private val rank=compareBy<Hit>({it.verified},{it.digest.isNotEmpty()},{it.date},{it.downloads})
    fun merge(hits:List<Hit>):List<Hit> {
        val rows=mutableListOf<Pair<MutableSet<String>,Hit>>()
        for(hit in hits) {
            val keys=listOf(norm(hit.name),norm(hit.slug)).filter{it.isNotEmpty()}.toMutableSet()
            if(hit.digest.isNotBlank()) keys.add("#"+hit.digest.lowercase())
            if(hit.artifact.isNotEmpty()) keys.add("@"+hit.artifact.lowercase()+":"+hit.size)
            var best=hit
            var index=rows.size
            for(i in rows.indices.reversed()) if(rows[i].first.any{it in keys}) {
                val old=rows.removeAt(i)
                keys.addAll(old.first)
                if(rank.compare(old.second,best)>=0) best=old.second
                index=i
            }
            rows.add(index,keys to best)
        }
        return rows.map{it.second}
    }
    fun ftb(o:JSONObject):Hit {
        val latest=o.optJSONArray("versions").objects().sortedByDescending{it.optLong("updated")}
        val version=latest.flatMap { it.optJSONArray("targets").objects() }.firstOrNull { it.optString("name")=="minecraft" }
        return Hit("FTB",o.getString("name"),"","https://www.feed-the-beast.com/modpacks/"+o.getInt("id"),
            version?.optString("version").orEmpty(),downloads=o.optLong("installs"))
    }
    fun atl(o:JSONObject,q:String)=o.getJSONArray("data").objects().mapNotNull {
        val slug=it.getString("safeName")
        val version=it.optJSONArray("versions").objects().maxByOrNull{v->v.optLong("published")}
        if(version==null || !slug.matches(Regex("[A-Za-z0-9_-]+")) || !norm(it.getString("name")).contains(norm(q))) null
        else Hit("ATLauncher",it.getString("name"),slug,"https://atlauncher.com/pack/"+slug,version.getString("minecraft"))
    }
    fun spiget(a:JSONArray)=a.objects().map {
        Hit("Spigot",it.getString("name"),"","https://www.spigotmc.org/resources/"+it.getInt("id")+"/",
            it.optJSONArray("testedVersions").strings().lastOrNull().orEmpty(),downloads=it.optLong("downloads"))
    }
}

class Network(val app:Context,val c:Config) {
    companion object {
        private val client=OkHttpClient.Builder().connectTimeout(9,TimeUnit.SECONDS).readTimeout(20,TimeUnit.SECONDS)
            .followSslRedirects(false).build()
        private val privateClient=client.newBuilder().followRedirects(false).build()
    }
    fun guard() {
        if(c.cache) error("Cache only")
        if(c.wifi) {
            val cm=app.getSystemService(ConnectivityManager::class.java)
            if(cm.getNetworkCapabilities(cm.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)!=true) error("Wi-Fi downloads")
        }
    }
    fun request(url:String,block:(Response)->Unit) {
        guard()
        val req=Request.Builder().url(url).header("User-Agent","ObsidianX/1.1504 (Android)")
        val target=url.toHttpUrl()
        require(target.isHttps && target.username.isEmpty() && target.password.isEmpty())
        val cf=target.host=="api.curseforge.com" && target.port==443 && target.encodedPath.startsWith("/v1/mods/")
        if(cf) req.header("x-api-key",c.key)
        (if(cf) privateClient else client).newCall(req.build()).execute().use {
            check(it.isSuccessful && it.request.isHttps)
            block(it)
        }
    }
    fun get(url:String,vararg params:Pair<String,String>):String {
        val b=url.toHttpUrl().newBuilder()
        params.forEach{ b.addQueryParameter(it.first,it.second) }
        var result=""
        request(b.build().toString()) { r->
            val src=r.body!!.source()
            require(!src.request(12L*1024*1024+1))
            result=src.readUtf8()
        }
        return result
    }
}
class CatalogProviders(private val net:Network,private val g:Instance) {
    private val permits=Semaphore(4)
    private val mr="https://api.modrinth.com/v2/"
    private val cf="https://api.curseforge.com/v1/mods/"
    private val loader=g.loader.lowercase()
    private val loaderId=mapOf("forge" to "1","fabric" to "4","quilt" to "5","neoforge" to "6")[loader]
    private suspend fun <T> gather(ops:List<suspend ()->T>):List<T> = supervisorScope {
        val results=ops.map{op->async(Dispatchers.IO) {
            try { op() } catch(e:CancellationException) { throw e } catch(_:Exception) { null }
        }}.awaitAll()
        if(results.isNotEmpty() && results.all{it==null}) error("Operation failed")
        results.filterNotNull()
    }
    private fun date(s:String)=runCatching { Instant.parse(s).epochSecond }.getOrDefault(0)
    fun release(id:String,kind:Kind,pin:String?=null):Hit {
        require(id.matches(Regex("[A-Za-z0-9_-]+")))
        val list=if(pin!=null) {
            require(pin.matches(Regex("[A-Za-z0-9_-]+")))
            listOf(JSONObject(net.get(mr+"version/"+pin)))
        } else JSONArray(net.get(mr+"project/"+id+"/version","game_versions" to JSONArray(listOf(g.game)).toString())).objects()
        for(v in list) {
            val tags=v.optJSONArray("loaders").strings()
            if(v.getString("project_id")!=id || g.game !in v.optJSONArray("game_versions").strings()) continue
            val ok=when(kind) {
                Kind.MOD,Kind.PACK -> loader in tags
                Kind.RESOURCE -> "minecraft" in tags
                Kind.SHADER -> tags.any{it=="iris" || it=="optifine"}
                else -> false
            }
            if(!ok) continue
            val files=v.getJSONArray("files").objects()
            val f=files.firstOrNull{it.optBoolean("primary")} ?: files.firstOrNull() ?: continue
            val deps=v.optJSONArray("dependencies").objects().filter{it.optString("dependency_type")=="required"}.map {
                val project=it.getString("project_id")
                require(project!="null")
                project+if(it.isNull("version_id")) "" else ":"+it.getString("version_id")
            }
            val digest=f.getJSONObject("hashes").getString("sha512")
            require(digest.length==128 && f.getString("url").toHttpUrl().host=="cdn.modrinth.com")
            return Hit("Modrinth",id,id,"https://modrinth.com/"+kind.type+"/"+id,g.game,true,
                f.getString("url"),digest,f.getLong("size"),date(v.optString("date_published")),
                artifact=f.getString("filename"),deps=deps)
        }
        error("No compatible mods found")
    }
    private suspend fun modrinth(text:String,k:Kind):List<Hit> {
        val facets=JSONArray().put(JSONArray(listOf("project_type:"+k.type))).put(JSONArray(listOf("versions:"+g.game)))
        if(k==Kind.MOD || k==Kind.PACK) facets.put(JSONArray(listOf("categories:"+loader)))
        val hits=JSONObject(net.get(mr+"search","query" to text,"facets" to facets.toString(),"limit" to "10")).getJSONArray("hits").objects()
        return gather(hits.map { o-> suspend {
            permits.withPermit { release(o.getString("project_id"),k).copy(both=listOf("client_side","server_side").all{ o.optString(it) in setOf("required","optional") },name=o.getString("title"),slug=o.getString("slug"),downloads=o.optLong("downloads")) }
        } })
    }
    fun curseFile(id:Int,k:Kind):Hit {
        val filter=mutableListOf("gameVersion" to g.game)
        if(k==Kind.MOD) filter.add("modLoaderType" to requireNotNull(loaderId))
        val list=JSONObject(net.get(cf+id+"/files",*filter.toTypedArray())).getJSONArray("data").objects()
        for(f in list.sortedByDescending{it.optString("fileDate")}) {
            val tags=f.getJSONArray("gameVersions").strings().map{it.lowercase()}
            if(g.game !in tags || (k==Kind.MOD && loader !in tags) || f.isNull("downloadUrl")) continue
            val link=f.getString("downloadUrl")
            if(!link.toHttpUrl().host.endsWith(".forgecdn.net")) continue
            val sha=f.getJSONArray("hashes").objects().firstOrNull{it.optInt("algo")==1}?.getString("value") ?: continue
            val deps=f.optJSONArray("dependencies").objects().filter{it.optInt("relationType")==3}.map{it.getInt("modId").toString()}
            return Hit("CurseForge",id.toString(),id.toString(),"",g.game,true,link,sha,f.getLong("fileLength"),
                date(f.optString("fileDate")),artifact=f.getString("fileName"),deps=deps)
        }
        error("No compatible mods found")
    }
    private suspend fun curse(q:String,k:Kind):List<Hit> {
        val category=when(k){Kind.MOD->6;Kind.RESOURCE->12;Kind.SHADER->6552;else->return emptyList()}
        val hits=JSONObject(net.get(cf+"search","gameId" to "432","searchFilter" to q,"gameVersion" to g.game,
            "classId" to category.toString(),"pageSize" to "8")).getJSONArray("data").objects()
        return gather(hits.map { o-> suspend { permits.withPermit {
            curseFile(o.getInt("id"),k).copy(name=o.getString("name"),slug=o.getString("slug"),downloads=o.optLong("downloadCount"))
        } } })
    }
    suspend fun search(query:String,k:Kind):List<Hit> {
        net.guard()
        val q=query.trim()
        val ops=mutableListOf<suspend ()->List<Hit>>()
        if(k!=Kind.PLUGIN) ops.add { modrinth(q,k) }
        if(net.c.key.isNotBlank() && k!=Kind.PACK && k!=Kind.PLUGIN) ops.add { curse(q,k) }
        if(k==Kind.PACK) {
            ops.add { Catalog.atl(JSONObject(net.get("https://api.atlauncher.com/v1/packs/full/public")),q) }
            ops.add {
                val base="https://api.modpacks.ch/public/modpack/"
                val ids=JSONObject(net.get(base+"search/8","term" to q.ifBlank{"FTB"})).getJSONArray("packs").strings()
                gather(ids.take(8).map { id->suspend { permits.withPermit { Catalog.ftb(JSONObject(net.get(base+id.toInt()))) } } })
            }
        }
        if(k==Kind.PLUGIN) {
            ops.add {
                val base="https://api.spiget.org/v2/"
                val url=if(q.isBlank()) base+"resources" else (base+"search/resources/").toHttpUrl().newBuilder().addPathSegment(q).build().toString()
                Catalog.spiget(JSONArray(net.get(url,"size" to "12","sort" to "-downloads")))
            }
            ops.add {
                JSONObject(net.get("https://hangar.papermc.io/api/v1/projects","q" to q,"limit" to "12")).getJSONArray("result").objects().map {
                    val ns=it.getJSONObject("namespace")
                    Hit("Hangar",it.getString("name"),ns.getString("slug"),"https://hangar.papermc.io/"+ns.getString("owner")+"/"+ns.getString("slug"),
                        downloads=it.optJSONObject("stats")?.optLong("downloads") ?: 0)
                }
            }
        }
        return Catalog.merge(gather(ops).flatten())
    }
}
