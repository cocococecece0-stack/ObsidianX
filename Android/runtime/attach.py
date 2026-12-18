"""Apply the Android ARM64 preview to the pinned GPLv3 ZalithLauncher2 source."""
from pathlib import Path
import shutil

module = Path("ZalithLauncher")
def replace(file, old, new):
    s = file.read_text(encoding="utf8")
    if s.count(old) != 1:
        raise RuntimeError(f"Unexpected upstream in {file}: {old}")
    file.write_text(s.replace(old,new),encoding="utf8")

build = module/"build.gradle.kts"
replace(build,"applicationId = zalithPackageName",'applicationId = "dev.obsidianx.runtime"')
replace(build,'signingConfigs.getByName("debugBuild")','signingConfigs.getByName("debug")')
manifest = module/"src/main/AndroidManifest.xml"
for icon in ["@mipmap/ic_launcher_round","@mipmap/ic_launcher"]:
    replace(manifest, '"'+icon+'"','"@drawable/ox_mark"')
out = module/"src/main/res/drawable-nodpi/ox_mark.png"
out.parent.mkdir(parents=True,exist_ok=True)
shutil.copyfile(Path(__file__).resolve().parents[2]/"Play/Mark.png",out)
launcher = module/"src/main/java/com/movtery/zalithlauncher/game/launch/Launcher.kt"
replace(launcher,'args.add("-XX:ActiveProcessorCount=${java.lang.Runtime.getRuntime().availableProcessors()}")','''val cores = java.lang.Runtime.getRuntime().availableProcessors()
        val budget = if (ramAllocation <= 1600) 3 else 4
        val visible = cores.coerceIn(1, budget)
        args.add("-XX:ActiveProcessorCount=$visible")
        if (args.none { it.startsWith("-Dmax.bg.threads=") })
            args.add("-Dmax.bg.threads=${(visible - 1).coerceAtLeast(1)}")''')

# Keep the upstream unpacker, version verifier and VM. Use our own entry screen.
root = Path(__file__).resolve().parents[1]
java = module/"src/main/java"
runtime = java/"com/movtery/zalithlauncher"
client = java/"dev/obsidianx/mobile"
client.mkdir(parents=True,exist_ok=True)
for source in ("Home.java","Inventory.java"):
    shutil.copyfile(root/"src"/source,client/source)
shutil.copyfile(root/"runtime/Session.kt", client/"Session.kt")
for name in ("Sunset","Eclipse"):
    shutil.copyfile(root.parent/"Play"/(name+".png"),out.with_name("ox_"+name.lower()+".png"))
entry = '<activity\n            android:name=".ui.activities.MainActivity"'
replace(manifest, entry, """<activity android:name="dev.obsidianx.mobile.Home" android:exported="false"
            android:screenOrientation="sensorLandscape" android:configChanges="keyboardHidden|orientation|screenSize|smallestScreenSize|screenLayout|keyboard|navigation" />
        """+entry)
splash = runtime/"ui/activities/SplashActivity.kt"
replace(splash, "private fun swapToMain() {\n        val forward = Intent(this, MainActivity::class.java)",
        "private fun swapToMain() {\n        val forward = Intent(this, dev.obsidianx.mobile.Home::class.java)")
flow = runtime/"game/launch/GameLaunchFlow.kt"
replace(flow,"class GameLaunchFlow(scope: CoroutineScope)", "class GameLaunchFlow(scope: CoroutineScope, private val localSession: Account? = null)")
replace(flow,"val account = AccountsManager.currentAccountFlow.value ?: return",
        "val account = localSession ?: AccountsManager.currentAccountFlow.value ?: return")
home = client/"Home.java"
replace(home,"import android.app.*;", "import android.app.*;\nimport com.movtery.zalithlauncher.R;")
for name in ("mark","sunset","eclipse"):
    replace(home,"R.drawable."+name,"R.drawable.ox_"+name)
replace(home,"private boolean busy;", """private boolean busy;
    private Session session;
    void sessionStatus(String text, boolean finished) {
        if(isDestroyed())return;
        message=text;
        if(finished){busy=false;render();}
        else statusLine.setText(text);
    }
    private void play(){
        if(busy)return;
        busy=true;message="Проверка клиента…";render();
        if(session==null)session=new Session(this);
        session.play(version(),player());
    }""")
replace(home,'jobs.shutdownNow();','if(session!=null)session.close();jobs.shutdownNow();')
replace(home,'0.2   ALPHA','0.3   ARM64')
replace(home,'Android 0.2','Android 0.3')
replace(home,'Версии и инстансы   →','Играть   ▶')
replace(home,'if(ready)open("Версии");else prepare(version());','if(ready)play();else prepare(version());')
replace(home,'Локальные профили и инстансы    /    Игровой движок ещё не подключён','ObsidianX   /   Локальная игра    ·    ARM64')
replace(home,'Скачиваются только метаданные версии','Сначала выберите версию в библиотеке')
replace(home,'Метаданные готовы  ·  Java ','Профиль готов  ·  Java ')
replace(home,'    private void settings(LinearLayout content){',"""    private void settings(LinearLayout content){
        add(content,button("Открыть модуль Zalith",false,()->{
            if(!busy)startActivity(new Intent(this,com.movtery.zalithlauncher.ui.activities.MainActivity.class));
        }),46,8);""")

# Change only the visual panel. The agreement reader and confirmation remain upstream.
welcome = runtime/"ui/screens/splash/WelcomeScreen.kt"
source = welcome.read_text(encoding="utf8")
start = source.index("    var welcomeText by remember")
end = source.index("\n}\n\n@Composable\nprivate fun TabletWelcomeScreen",start)
replace(welcome,source[start:end],"""    Box(modifier = modifier, contentAlignment = Alignment.BottomStart) {
        Image(
            painter = painterResource(R.drawable.ox_sunset),
            contentDescription = null,
            contentScale = androidx.compose.ui.layout.ContentScale.Crop,
            modifier = Modifier.fillMaxSize().clip(RoundedCornerShape(26.dp))
        )
        Column(modifier = Modifier.padding(24.dp)) {
            Text("JAVA EDITION    /    ARM64", color = androidx.compose.ui.graphics.Color(0xFFFFA1BD),
                style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold)
            Text("ObsidianX", color = androidx.compose.ui.graphics.Color.White,
                style = MaterialTheme.typography.headlineLarge, fontWeight = FontWeight.Black)
        }
    }""")
replace(welcome,"import androidx.compose.ui.draw.alpha","import androidx.compose.ui.draw.alpha\nimport androidx.compose.ui.draw.clip")
replace(welcome,"painterResource(R.drawable.img_launcher)","painterResource(R.drawable.ox_mark)")
replace(splash,"ZalithLauncherTheme {","ZalithLauncherTheme(darkTheme = true, dynamicColor = false) {")
