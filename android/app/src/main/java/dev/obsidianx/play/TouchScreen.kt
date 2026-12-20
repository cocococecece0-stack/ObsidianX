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


import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import android.view.InputDevice

@Composable fun TouchScreen(edit:()->Unit) {
    val vm=LocalVM.current
    val c=LocalConfig.current
    val game=LocalGame.current
    val vibration=LocalHapticFeedback.current
    var tab by remember { mutableIntStateOf(0) }
    val layouts=remember {listOf("")+vm.layouts.listFiles().orEmpty().filter{it.extension=="json"}.map{it.name}}
    val pads=remember(c.layout,c.preset){loadPads(vm.layouts,c,c.layout)}
    Column(verticalArrangement=Arrangement.spacedBy(8.dp)){
        Header(s("Controls & Layout")) {
            Choice(c.layout,layouts,Modifier.width(125.dp),title={it.ifEmpty{s("Link layout")}}){
                vm.set("layout."+game.id to it)
            }
            Current()
        }
        Tabs(listOf(s("Onscreen Touch"),s("Gamepad"),s("Keyboard & Mouse")),tab){tab=it}
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().clip(RoundedCornerShape(13.dp))){
            Image(painterResource(R.drawable.ox_uiworld),null,Modifier.matchParentSize(),contentScale=ContentScale.Crop)
            if(tab==0) pads.forEach{p->
                val side=minOf(maxHeight*.30f,p.side.dp*.64f)
                Box(Modifier.offset((maxWidth-side)*p.x,(maxHeight-side)*p.y).size(side)
                    .clip(shape).background(ink.copy(alpha=(p.alpha*c.alpha/100).coerceIn(0f,1f)))
                    .border(1.dp,accent,shape).tap{
                        if(c.haptics)vibration.performHapticFeedback(HapticFeedbackType.LongPress)
                        edit()
                    },contentAlignment=Alignment.Center){
                    Label(if(p.chat!=null)"/" else Keys.names(p.keys,s("Space")),9)
                }
            } else {
                val devices=InputDevice.getDeviceIds().asList().mapNotNull{InputDevice.getDevice(it)}.filter{
                    !it.isVirtual && if(tab==1) it.supportsSource(InputDevice.SOURCE_GAMEPAD) || it.supportsSource(InputDevice.SOURCE_JOYSTICK)
                    else it.keyboardType==InputDevice.KEYBOARD_TYPE_ALPHABETIC || it.supportsSource(InputDevice.SOURCE_MOUSE)
                }
                Stack(Modifier.fillMaxSize().background(ink.copy(alpha=.94f)).padding(12.dp)) {
                    Title(s(if(tab==1)"Gamepad" else "Keyboard & Mouse"))
                    if(devices.isEmpty()) Label(s("Offline"),12,muted)
                    devices.forEach{Label(it.name)}
                    Action(s("Input settings")){
                        vm.app.startActivity(android.content.Intent(android.provider.Settings.ACTION_BLUETOOTH_SETTINGS)
                            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                }
            }
        }
        Panel {
            Row(horizontalArrangement=Arrangement.spacedBy(24.dp)){
                Column(Modifier.weight(1f)){
                    Label(s("Button Opacity")+"    "+c.alpha+"%")
                    Meter(c.alpha.toFloat(),15f..100f){vm.set("opacity" to it.toInt())}
                }
                Column(Modifier.weight(1f)){
                    Label(s("Touch Sensitivity")+"    "+c.sensitivity+"%")
                    Meter(c.sensitivity.toFloat(),10f..200f){vm.set("sensitivity" to it.toInt())}
                }
            }
            Row(verticalAlignment=Alignment.CenterVertically) {
                Box(Modifier.width(160.dp)){OXToggle(c.haptics,s("Haptic Feedback")){vm.set("haptics" to it)}}
                Spacer(Modifier.weight(1f))
                Action(s("Edit Layout"),true,click=edit)
            }
        }
    }
}
