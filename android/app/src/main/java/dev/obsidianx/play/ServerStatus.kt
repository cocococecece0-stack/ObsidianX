package dev.obsidianx.play

import android.content.Context
import android.net.ConnectivityManager
import org.json.JSONObject
import org.xbill.DNS.DClass
import org.xbill.DNS.Message
import org.xbill.DNS.Name
import org.xbill.DNS.Record
import org.xbill.DNS.SRVRecord
import org.xbill.DNS.Section
import org.xbill.DNS.Type
import java.io.*
import java.net.*
import kotlin.random.Random

data class Address(val name:String,val port:Int,val srv:Boolean=false)
data class Status(val version:String,val online:Int,val max:Int,val ping:Long,val icon:android.graphics.Bitmap?=null)
object ServerStatus {
    fun parse(input:String):Address {
        val uri=URI("tcp://"+input.trim())
        val host=requireNotNull(uri.host).removeSurrounding("[","]")
        require(uri.path.isNullOrEmpty() && uri.userInfo==null && uri.query==null && uri.fragment==null)
        require(uri.port==-1 || uri.port in 1..65535)
        return Address(host,if(uri.port==-1) 25565 else uri.port,uri.port==-1 && ':' !in host && host.any{it.isLetter()})
    }
    fun query(host:String):Message = Message.newQuery(Record.newRecord(Name.fromString("_minecraft._tcp."+host.trimEnd('.')+"."),Type.SRV,DClass.IN))
    fun resolve(q:Message,reply:Message,random:Random=Random.Default):Address? {
        require(q.header.id==reply.header.id && q.question==reply.question)
        val records=reply.getSection(Section.ANSWER).filterIsInstance<SRVRecord>().filter {
            it.name==q.question.name && it.port>0 && it.target!=Name.root
        }
        val priority=records.minOfOrNull{it.priority} ?: return null
        val group=records.filter{it.priority==priority}
        val total=group.sumOf{it.weight}
        var n=if(total==0) 0 else random.nextInt(total)
        val r=if(total==0) group.random(random) else group.first { n-=it.weight;n<0 }
        return Address(r.target.toString().trimEnd('.'),r.port)
    }
    private fun srv(app:Context,a:Address):Address {
        if(!a.srv) return a
        val cm=app.getSystemService(ConnectivityManager::class.java)
        val link=cm.getLinkProperties(cm.activeNetwork) ?: return a
        val q=query(a.name)
        // Let Android handle Private DNS, VPNs and DNS caching where raw queries are available.
        if(android.os.Build.VERSION.SDK_INT>=29) {
            val answer=java.util.concurrent.CompletableFuture<Address?>()
            val cancel=android.os.CancellationSignal()
            val resolver=android.net.DnsResolver.getInstance()
            return try {
                resolver.rawQuery(cm.activeNetwork,q.toWire(),0,java.util.concurrent.Executor { it.run() },cancel,
                    object:android.net.DnsResolver.Callback<ByteArray> {
                        override fun onAnswer(data:ByteArray,rcode:Int) {
                            answer.complete(runCatching {
                                // Android may replace the transaction ID for a cached response.
                                val reply=Message(data)
                                reply.header.id=q.header.id
                                resolve(q,reply)
                            }.getOrNull())
                        }
                        override fun onError(error:android.net.DnsResolver.DnsException) { answer.complete(null) }
                    })
                answer.get(3,java.util.concurrent.TimeUnit.SECONDS) ?: a
            } catch(_:Exception) { a } finally { cancel.cancel() }
        }
        if(android.os.Build.VERSION.SDK_INT>=28 && link.isPrivateDnsActive) return a
        for(dns in link.dnsServers.take(2)) {
            val result=runCatching {
                DatagramSocket().use { s->
                    s.connect(dns,53);s.soTimeout=1400
                    val bytes=q.toWire()
                    s.send(DatagramPacket(bytes,bytes.size))
                    val packet=DatagramPacket(ByteArray(4096),4096)
                    s.receive(packet)
                    resolve(q,Message(packet.data.copyOf(packet.length)))
                }
            }.getOrNull()
            if(result!=null) return result
        }
        return a
    }
    private fun OutputStream.vint(value:Int) {
        var n=value
        while(n and -128 != 0) { write(n and 127 or 128);n=n ushr 7 }
        write(n)
    }
    private fun InputStream.vint():Int {
        var n=0
        repeat(5) {
            val b=read();require(b>=0)
            n=n or ((b and 127) shl (7*it))
            if(b<128) return n
        }
        error("Bad VarInt")
    }
    private fun favicon(value:String):android.graphics.Bitmap? {
        val prefix="data:image/png;base64,"
        if(!value.startsWith(prefix) || value.length>65536) return null
        return runCatching {
            val bytes=android.util.Base64.decode(value.substring(prefix.length),android.util.Base64.DEFAULT)
            val bounds=android.graphics.BitmapFactory.Options().apply{inJustDecodeBounds=true}
            android.graphics.BitmapFactory.decodeByteArray(bytes,0,bytes.size,bounds)
            if(bounds.outWidth==64 && bounds.outHeight==64 && bounds.outMimeType=="image/png")
                android.graphics.BitmapFactory.decodeByteArray(bytes,0,bytes.size) else null
        }.getOrNull()
    }
    fun ping(net:Network,address:String):Status {
        net.guard()
        val a=parse(address)
        val endpoint=srv(net.app,a)
        return Socket().use { socket->
            socket.connect(InetSocketAddress(endpoint.name,endpoint.port),5500)
            socket.soTimeout=5500
            val output=DataOutputStream(socket.getOutputStream())
            val input=DataInputStream(socket.getInputStream())
            val bytes=ByteArrayOutputStream()
            val h=DataOutputStream(bytes)
            val name=a.name.toByteArray()
            h.vint(0);h.vint(-1);h.vint(name.size);h.write(name);h.writeShort(a.port);h.vint(1)
            output.vint(bytes.size());output.write(bytes.toByteArray());output.writeShort(256);output.flush()
            val length=input.vint()
            require(length in 2..1048576 && input.vint()==0)
            val size=input.vint();require(size in 2..length)
            val info=JSONObject(ByteArray(size).also{input.readFully(it)}.toString(Charsets.UTF_8))
            val start=System.nanoTime()
            output.vint(9);output.vint(1);output.writeLong(start);output.flush()
            require(input.vint()==9 && input.vint()==1 && input.readLong()==start)
            val players=info.optJSONObject("players")
            Status(info.getJSONObject("version").getString("name"),players?.optInt("online") ?: 0,
                players?.optInt("max") ?: 0,(System.nanoTime()-start)/1000000,favicon(info.optString("favicon")))
        }
    }
}
