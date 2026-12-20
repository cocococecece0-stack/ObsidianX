package dev.obsidianx.play

import org.junit.Test
import org.junit.Assert.*
import org.json.*
import org.xbill.DNS.*

class LauncherTest {
    @Test fun dedup() {
        val plain=Hit("Hangar","Fast Forge","fast","",downloads=1000)
        val newer=Hit("CurseForge","Fast","fast","",verified=true,digest="a",date=20)
        val old=newer.copy(source="Modrinth",date=10,digest="b",downloads=99)
        assertEquals(listOf(newer),Catalog.merge(listOf(plain,old,newer)))
        assertEquals(1,Catalog.merge(listOf(newer,newer.copy(name="Another",slug="alt"))).size)
        assertEquals(2,Catalog.merge(listOf(plain,old,plain.copy(name="Other",slug="other"))).size)
    }
    @Test fun ftb(){
        val h=Catalog.ftb(JSONObject("""{"id":100,"name":"FTB","versions":[{"targets":[{"name":"forge","version":"40"},{"name":"minecraft","version":"1.18.2"}]}]}"""))
        assertEquals("1.18.2",h.version)
        assertTrue(h.link.endsWith("/100"))
    }
    @Test fun atl(){
        val page=JSONObject("""{"data":[{"safeName":"MoonQuest","name":"Moon Quest","versions":[{"minecraft":"1.6.4","published":3},{"minecraft":"1.5","published":1}]}]}""")
        assertEquals("1.6.4",Catalog.atl(page,"moonquest").single().version)
        assertTrue(Catalog.atl(page,"test").isEmpty())
    }
    @Test fun spiget(){
        val p=Catalog.spiget(JSONArray("""[{"name":"LuckPerms","id":28140,"testedVersions":["1.19","1.20"]}]""")).single()
        assertEquals("Spigot",p.source)
        assertEquals("1.20",p.version)
        assertFalse(p.verified)
    }
    @Test fun keys(){
        assertEquals("W + Пробел",Keys.names("87 32","Пробел"))
        assertFalse(Keys.valid("87 -3"))
        assertTrue(Keys.valid("87+32"))
    }
    @Test fun srv(){
        val q=ServerStatus.query("example.org")
        assertEquals("_minecraft._tcp.example.org.",q.question.name.toString())
        val r=Message(q.header.id)
        r.addRecord(q.question,Section.QUESTION)
        for(p in listOf(2,1)) r.addRecord(SRVRecord(q.question.name,DClass.IN,60,p,10,25400+p,Name.fromString("game.example.org.")),Section.ANSWER)
        assertEquals(Address("game.example.org",25401),ServerStatus.resolve(q,Message(r.toWire())))
        assertFalse(ServerStatus.parse("example.org:25490").srv)
        assertTrue(ServerStatus.parse("example.org").srv)
    }
    @Test fun manifestAndLibraries(){
        val m=JSONObject("""{"versions":[{"id":"1.20.1"},{"id":"1.20.5","sha1":"chosen"}]}""")
        assertEquals("chosen",MinecraftMetadata.version(m,"1.20.5").getString("sha1"))
        val game=JSONObject("""{"libraries":[
            {"name":"org.lwjgl:lwjgl:3.3.3"},
            {"name":"org.test:test:1:natives-windows"},
            {"name":"org.test:win:1","rules":[{"action":"allow","os":{"name":"windows"}}]},
            {"name":"org.test:linux:1","rules":[{"action":"allow"},{"action":"disallow","os":{"name":"osx"}}]},
            {"name":"org.ow2.asm:asm:8.0"}
        ]}""")
        val fabric=JSONObject("""{"libraries":[{"name":"org.ow2.asm:asm:9.8","url":"https://maven.fabricmc.net/"}]}""")
        val jars=MinecraftMetadata.libs(game,fabric,"aarch64")
        assertEquals(2,jars.size)
        assertEquals("https://maven.fabricmc.net/org/ow2/asm/asm/9.8/asm-9.8.jar",jars.first().url)
        assertTrue(jars.last().path.endsWith("linux-1.jar"))
        assertEquals("a9993e364706816aba3e25717850c26c9cd0d89d","abc".byteInputStream().digest("SHA-1"))
    }
    @Test fun jnaNativeAbi(){
        val doc=JSONObject("""{"libraries":[{"name":"net.java.dev.jna:jna:5.14.0"},{"name":"net.java.dev.jna:jna-platform:5.14.0"}]}""")
        val jars=MinecraftMetadata.libs(doc,null,"aarch64")
        assertEquals(2,jars.size)
        assertTrue(jars.all{it.path.endsWith("-5.13.0.jar") && it.sha.length==40})
    }
    @Test fun argsAndClasspath(){
        val root=java.io.File("build/test").absoluteFile
        val engine=GameLauncherEngine()
        val cfg=Config(heap=1200,player="Player")
        val g=Instance("slot","test","1.20.5","Fabric")
        val plan=engine.plan(root,cfg,g,4096,null)
        val lib=root.resolve("lib")
        val files=ClientFiles("net.fabricmc.loader.impl.launch.knot.KnotClient","16",listOf(root.resolve("client.jar")))
        val args=GameLauncherEngine.command(plan,files,root,root.resolve("jdk"),lib,root,
            RendererRegistry.select(Renderer.LTW,lib,lib),1280,720)
        assertEquals(21,plan.java)
        assertEquals(17,engine.plan(root,cfg,g.copy(game="1.20.1"),4096,null).java)
        assertTrue("-Xmx1200M" in args)
        assertEquals(files.main,args[args.indexOf("-cp")+2])
        assertEquals(listOf(root.resolve("lwjgl-glfw-classes.jar"),root.resolve("client.jar")).joinToString(java.io.File.pathSeparator),args[args.indexOf("-cp")+1])
        assertEquals("16",args[args.indexOf("--assetIndex")+1])
        assertEquals("Player",args[args.indexOf("--username")+1])
        assertEquals("0",args[args.indexOf("--accessToken")+1])
        assertTrue(args.contains("-Dglfwstub.windowWidth=1280"))
    }
    @Test fun renderers(){
        val dir=java.io.File("libs")
        fun pick(r:Renderer)=RendererRegistry.select(r,dir,dir)
        assertEquals("opengles3",pick(Renderer.GL4ES).env["POJAV_RENDERER"])
        assertEquals("libltw.so",pick(Renderer.LTW).env["POJAVEXEC_EGL"])
        assertTrue(pick(Renderer.ANGLE).env.getValue("LIBGL_GLES").endsWith("libGLESv2_angle.so"))
        assertEquals("zink",pick(Renderer.Zink).env["GALLIUM_DRIVER"])
        assertEquals(45,Power.COOL.fps)
        assertEquals(60,Power.BALANCED.fps)
    }
}
