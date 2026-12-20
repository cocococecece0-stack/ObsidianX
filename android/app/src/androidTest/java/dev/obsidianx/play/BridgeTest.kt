package dev.obsidianx.play

import android.app.Instrumentation
import android.os.Bundle
import java.io.File

/** Instrumentation and probe.jar are in the test package only. */
class BridgeTest:Instrumentation() {
    private var client=false
    override fun onCreate(args:Bundle?){
        super.onCreate(args)
        client=args?.getString("client")=="yes"
        start()
    }

    private fun testFabric(app:LauncherApp,dir:File){
        val cfg=Config(heap=1152)
        val spec=Instance("test","test","1.20.5","Fabric")
        val plan=app.engine.plan(app.filesDir,cfg,spec,4096,null).copy(directory=dir)
        val latest=File(dir,"logs/latest.log")
        latest.delete()
        kotlinx.coroutines.runBlocking(kotlinx.coroutines.Dispatchers.IO) {
            app.engine.launch(plan,cfg)
        }
        repeat(180){ tick->
            Thread.sleep(1000)
            if(tick>15 && tick%5==0){
                val am=app.getSystemService(android.app.ActivityManager::class.java)
                check(am.runningAppProcesses.orEmpty().any{it.processName==app.packageName+":game"}){"Game exited"}
            }
            val stdout=File(dir,"logs/obsidian.log").readText()
            if("Exception in thread" in stdout || "Minecraft has crashed" in stdout || "JVM exit " in stdout)
                error("Client stopped")
            if(latest.exists()){
                val log=latest.readText()
                if("Loading Minecraft 1.20.5 with Fabric Loader" in log && "textures/atlas/gui.png-atlas" in log){
                    Thread.sleep(15000)
                    check(!File(dir,"crash-reports").exists())
                    val am=app.getSystemService(android.app.ActivityManager::class.java)
                    check(am.runningAppProcesses.orEmpty().any{it.processName==app.packageName+":game"}){"Client exited after loading"}
                    val frame=checkNotNull(uiAutomation.takeScreenshot())
                    try {
                        val colors=mutableSetOf<Int>()
                        for(y in frame.height/4 until 3*frame.height/4 step 5)
                            for(x in frame.width/4 until 3*frame.width/4 step 5) colors+=frame.getPixel(x,y)
                        check(colors.size>32){"No rendered client image"}
                    } finally {frame.recycle()}
                    return
                }
            }
        }
        error("Timeout waiting for Minecraft renderer")
    }
    override fun onStart(){
        val app=targetContext.applicationContext as LauncherApp
        val root=app.filesDir
        val dir=File(root,"bridge-test").apply{mkdirs()}
        val jar=File(dir,"probe.jar")
        context.assets.open("probe.jar").use{src->jar.outputStream().use{src.copyTo(it)}}
        val runtime=RuntimeManager(app)
        try {
            if(client) {
                testFabric(app,dir)
                finish(0,Bundle().apply{putString("result","OX-FABRIC-PASS")})
                return
            }
            for(major in listOf(17,21)){
                val spec=Instance("test","test",if(major==17)"1.20.1" else "1.20.5","Vanilla")
                val cfg=Config(renderer=Renderer.GL4ES,heap=512)
                val plan=app.engine.plan(root,cfg,spec,2048,null).copy(directory=dir)
                val home=runtime.prepare(major)
                val log=File(dir,"logs/obsidian.log")
                log.parentFile!!.mkdirs()
                log.writeText("")
                runtime.open(plan,cfg,ClientFiles("RuntimeProbe","probe",listOf(jar)),home,runtime.graphics(plan.renderer))
                val ok=(1..60).any{
                    Thread.sleep(1000)
                    log.readText().contains("OX-GL-OK $major")
                }
                check(ok){"No GLFW frame on Java $major"}
                Thread.sleep(2000)
            }
            finish(0,Bundle().apply{putString("result","OX-RUNTIME-PASS")})
        } catch(e:Throwable){
            finish(1,Bundle().apply{putString("failure",e.stackTraceToString())})
        }
    }
}
