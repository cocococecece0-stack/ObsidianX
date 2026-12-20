package dev.obsidianx.play

import android.app.Instrumentation
import android.os.Bundle
import java.io.File

/** Instrumentation and probe.jar are in the test package only. */
class BridgeTest:Instrumentation() {
    override fun onCreate(args:Bundle?){super.onCreate(args);start()}
    override fun onStart(){
        val app=targetContext.applicationContext as LauncherApp
        val root=app.filesDir
        val dir=File(root,"bridge-test").apply{mkdirs()}
        val jar=File(dir,"probe.jar")
        context.assets.open("probe.jar").use{src->jar.outputStream().use{src.copyTo(it)}}
        val runtime=RuntimeManager(app)
        try {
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
