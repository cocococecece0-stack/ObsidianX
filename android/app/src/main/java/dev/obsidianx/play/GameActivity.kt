package dev.obsidianx.play

import android.content.Intent
import android.content.IntentFilter
import android.content.res.Configuration
import android.graphics.SurfaceTexture
import android.os.*
import android.view.*
import android.widget.FrameLayout
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.unit.dp
import androidx.core.view.*
import androidx.lifecycle.lifecycleScope
import java.io.File
import java.util.Locale
import java.util.concurrent.atomic.AtomicInteger
import kotlin.concurrent.thread
import kotlinx.coroutines.*
import net.kdt.pojavlaunch.utils.JREUtils
import org.lwjgl.glfw.CallbackBridge as Input

class GameActivity:ComponentActivity(),TextureView.SurfaceTextureListener {
    private val w by lazy{intent.getIntExtra("w",0)}
    private val h by lazy{intent.getIntExtra("h",0)}
    private val directory by lazy{File(requireNotNull(intent.getStringExtra("dir")))}
    private var surface:Surface?=null
    private var started=false
    @Volatile private var ready=false
    private val frames=AtomicInteger()
    private var expanded by mutableStateOf(false)
    private var pointer by mutableStateOf(false)
    private var status by mutableStateOf("JVM")
    private var failure by mutableStateOf(false)
    private var chat:Job?=null
    private val pressed=mutableMapOf<Int,Int>()
    private val active=mutableMapOf<Int,Pad>()
    private val speed by lazy{intent.getIntExtra("speed",100)/100f}
    private val alpha by lazy{intent.getIntExtra("alpha",100)/100f}
    private val privacy by lazy{intent.getBooleanExtra("privacy",false)}
    private var camera=-1
    private var x=0f
    private var y=0f
    private var lastX=0f
    private var lastY=0f
    private var clicking=false
    private lateinit var controls:FrameLayout
    private val buttons=mutableMapOf<View,Pad>()

    override fun onCreate(state:Bundle?){
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        WindowCompat.setDecorFitsSystemWindows(window,false)
        WindowCompat.getInsetsController(window,window.decorView).apply{
            systemBarsBehavior=WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
        val root=FrameLayout(this)
        val texture=TextureView(this).apply{surfaceTextureListener=this@GameActivity}
        root.addView(texture,FrameLayout.LayoutParams(-1,-1))
        controls=FrameLayout(this)
        root.addView(controls,FrameLayout.LayoutParams(-1,-1))
        ViewCompat.setOnApplyWindowInsetsListener(controls){view,insets->
            val cut=insets.getInsets(WindowInsetsCompat.Type.displayCutout())
            view.setPadding(cut.left,cut.top,cut.right,cut.bottom)
            insets
        }
        val lang=intent.getStringExtra("lang") ?: "en"
        val strings=Strings(createConfigurationContext(Configuration(resources.configuration).apply{setLocale(Locale.forLanguageTag(lang))}),lang)
        val pads=loadPads(directory,Config(),".ox-controls.json")
        for(pad in pads){
            val label=if(pad.chat!=null) "/" else Keys.names(pad.keys,strings.get("Space"))
            val view=android.widget.TextView(this).apply{
                text=label
                textSize=11f
                gravity=Gravity.CENTER
                setTextColor(android.graphics.Color.WHITE)
                background=android.graphics.drawable.GradientDrawable().apply{
                    cornerRadius=10f*resources.displayMetrics.density
                    setColor(0xb4150f24.toInt())
                    setStroke(2,0xffa78bfa.toInt())
                }
                this.alpha=pad.alpha*this@GameActivity.alpha
            }
            buttons[view]=pad
            controls.addView(view,FrameLayout.LayoutParams(1,1))
        }
        controls.addOnLayoutChangeListener { v,_,_,_,_,_,_,_,_->
            val width=v.width-v.paddingLeft-v.paddingRight
            val height=v.height-v.paddingTop-v.paddingBottom
            val scale=minOf(width/740f,height/344f)
            buttons.forEach{(view,p)->
                val side=(p.side*scale).toInt().coerceAtLeast(1)
                val params=view.layoutParams as FrameLayout.LayoutParams
                val dx=((width-side)*p.x).toInt()
                val dy=((height-side)*p.y).toInt()
                if(params.width!=side || params.leftMargin!=dx || params.topMargin!=dy){
                    params.width=side;params.height=side;params.leftMargin=dx;params.topMargin=dy
                    view.layoutParams=params
                }
            }
        }
        controls.setOnTouchListener{_,event->input(event)}
        val menu=ComposeView(this)
        menu.setContent {
            CompositionLocalProvider(LocalStrings provides strings){
                Column(Modifier.background(ink.copy(alpha=.8f),shape).padding(3.dp),horizontalAlignment=Alignment.CenterHorizontally){
                    Action(if(failure)s("Operation failed") else if(expanded)status else "Ⅱ"){
                        expanded=!expanded
                        if(ready && Input.grabbed && expanded)stroke(256)
                    }
                    if(expanded || failure){
                        var confirm by remember{mutableStateOf(false)}
                        Row(horizontalArrangement=Arrangement.spacedBy(5.dp)){
                            Action(s("Mouse"),pointer){pointer=!pointer}
                            Action("Esc"){stroke(256)}
                            Action(s("Return")){confirm=true}
                        }
                        if(!privacy) LogTail(File(directory,"logs/obsidian.log"),5)
                        if(confirm) Confirm(s("Exit game?"),{confirm=false}){finish()}
                    }
                }
            }
        }
        root.addView(menu,FrameLayout.LayoutParams(-2,-2,Gravity.TOP or Gravity.CENTER_HORIZONTAL))
        setContentView(root)
        onBackPressedDispatcher.addCallback(this,object:OnBackPressedCallback(true){
            override fun handleOnBackPressed(){if(ready)stroke(256);expanded=!expanded}
        })
        lifecycleScope.launch {
            var last=SystemClock.elapsedRealtime()
            while(isActive){
                delay(1500)
                val now=SystemClock.elapsedRealtime()
                val fps=frames.getAndSet(0)*1000/(now-last).coerceAtLeast(1)
                last=now
                if(!expanded)continue
                val temp=registerReceiver(null,IntentFilter(Intent.ACTION_BATTERY_CHANGED))?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE,-1)
                val ram=withContext(Dispatchers.IO){Debug.getPss()/1024}
                status="$fps FPS · $ram MiB"+if(temp!=null && temp>=0)" · "+temp/10f+" °C" else ""
            }
        }
    }

    private fun stroke(code:Int){
        if(!ready)return
        Input.nativeSendKey(code,0,1,0)
        Input.nativeSendKey(code,0,0,0)
    }
    private fun button(pad:Pad,down:Boolean) {
        if(!ready)return
        val command=pad.chat
        if(command!=null){
            if(down && command.startsWith("/") && chat?.isActive!=true && Input.grabbed){
                chat=lifecycleScope.launch {
                    stroke(84)
                    repeat(20){if(Input.grabbed)delay(40)}
                    if(Input.grabbed)return@launch
                    delay(90)
                    command.forEach{Input.nativeSendChar(it)}
                    delay(80);stroke(257);delay(300)
                }
            }
            return
        }
        Keys.codes(pad.keys).forEach{key->
            val count=pressed[key] ?: 0
            if(down || count>0) {
                if((down && count==0) || (!down && count==1))Input.nativeSendKey(key,0,if(down)1 else 0,0)
                pressed[key]=count+if(down)1 else -1
            }
        }
    }
    private fun release(){
        chat?.cancel()
        active.values.forEach{button(it,false)}
        active.clear()
        if(clicking && ready)Input.nativeSendMouseButton(0,0,0)
        clicking=false;camera=-1
    }
    private fun input(e:MotionEvent):Boolean {
        if(!ready)return true
        if(e.actionMasked==MotionEvent.ACTION_CANCEL){release();return true}
        for(i in 0 until e.pointerCount){
            val id=e.getPointerId(i)
            val a=if(i==e.actionIndex)e.actionMasked else MotionEvent.ACTION_MOVE
            if(a==MotionEvent.ACTION_POINTER_UP || a==MotionEvent.ACTION_UP){
                active.remove(id)?.let{button(it,false)}
                if(camera==id){
                    if(clicking)Input.nativeSendMouseButton(0,0,0)
                    clicking=false;camera=-1
                }
                continue
            }
            val px=e.getX(i);val py=e.getY(i)
            if(camera!=id){
                val target=buttons.entries.lastOrNull{(v,_)->px>=v.left && px<v.right && py>=v.top && py<v.bottom}
                if(active[id]!==target?.value){
                    active.remove(id)?.let{button(it,false)}
                    if(target!=null){
                        active[id]=target.value
                        button(target.value,true)
                        if(intent.getBooleanExtra("haptic",true))controls.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    }
                }
                if(target!=null || camera!=-1 || a==MotionEvent.ACTION_MOVE)continue
                camera=id;lastX=px;lastY=py
            }
            if(Input.grabbed && !pointer){x+=(px-lastX)*speed;y+=(py-lastY)*speed}
            else {x=px*w/controls.width;y=py*h/controls.height}
            lastX=px;lastY=py
            Input.nativeSendCursorPos(x,y)
            if(a!=MotionEvent.ACTION_MOVE && (pointer || !Input.grabbed)){
                clicking=true;Input.nativeSendMouseButton(0,1,0)
            }
        }
        return true
    }

    override fun onSurfaceTextureAvailable(t:SurfaceTexture,width:Int,height:Int){
        t.setDefaultBufferSize(w,h)
        val s=Surface(t)
        surface=s
        if(started){if(ready)JREUtils.setupBridgeWindow(s);return}
        started=true
        thread(name="ObsidianX-JVM"){
            try {
                val result=RuntimeManager(this).run(intent,s){ready=true}
                check(result==0){"JVM exit $result"}
                runOnUiThread{finish()}
            } catch(e:Throwable){
                File(directory,"logs/obsidian.log").appendText(e.stackTraceToString())
                runOnUiThread{ready=false;failure=true}
            }
        }
    }
    override fun onSurfaceTextureUpdated(t:SurfaceTexture){frames.incrementAndGet()}
    override fun onSurfaceTextureSizeChanged(t:SurfaceTexture,width:Int,height:Int){t.setDefaultBufferSize(w,h)}
    override fun onSurfaceTextureDestroyed(t:SurfaceTexture):Boolean {
        if(ready)JREUtils.releaseBridgeWindow()
        surface?.release();surface=null
        return true
    }
    override fun onPause(){release();super.onPause()}
    override fun onDestroy(){
        super.onDestroy()
        if(isFinishing && android.os.Process.myPid()!=0)android.os.Process.killProcess(android.os.Process.myPid())
    }
}
