// SPDX-License-Identifier: GPL-3.0-only
package dev.obsidianx.mobile;

import android.app.*;
import com.movtery.zalithlauncher.R;
import android.os.*;
import android.content.*;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.view.*;
import android.widget.*;
import org.json.*;
import java.util.*;
import java.util.concurrent.*;

public final class Home extends Activity {
    private final ExecutorService jobs=Executors.newSingleThreadExecutor();
    private Inventory library;
    private SharedPreferences prefs;
    private String page="Главная", message="";
    private boolean busy;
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
        session.play(version(),player(),prefs.getInt("heap",0),prefs.getString("slot_"+version(),""));
    }
    private TextView statusLine;
    private int dp(int n){return Math.round(n*getResources().getDisplayMetrics().density);}
    private static final int WHITE=0xfffaf7ff, SOFT=0xffd1c4e1, RED=0xffff5273, GLASS=0xce211830;
    private String player(){return prefs.getString("player","Steve");}
    private String version(){return prefs.getString("game","1.20.1");}
    @Override public void onCreate(Bundle saved){
        super.onCreate(saved);
        prefs=getSharedPreferences("local",MODE_PRIVATE);
        library=new Inventory(getFilesDir());
        session=new Session(this);
        getWindow().setNavigationBarColor(0xff100b1a);
        if(saved!=null) page=saved.getString("page","Главная");
        render();
    }
    @Override protected void onSaveInstanceState(Bundle state){state.putString("page",page);super.onSaveInstanceState(state);}
    @Override protected void onDestroy(){if(session!=null)session.close();jobs.shutdownNow();super.onDestroy();}
    @Override public void onBackPressed(){if(page.equals("Главная"))super.onBackPressed();else open("Главная");}

    private GradientDrawable panel(int c){
        GradientDrawable d=new GradientDrawable();
        d.setColor(c);d.setCornerRadius(dp(15));d.setStroke(1,0x32ffffff);return d;
    }
    private LinearLayout box(boolean row){
        LinearLayout l=new LinearLayout(this);
        l.setOrientation(row?LinearLayout.HORIZONTAL:LinearLayout.VERTICAL);
        l.setGravity(Gravity.CENTER_VERTICAL);
        return l;
    }
    private TextView text(String s,int size,int color,boolean bold){
        TextView v=new TextView(this);v.setText(s);v.setTextSize(size);v.setTextColor(color);
        v.setTypeface(Typeface.create("sans-serif",bold?Typeface.BOLD:Typeface.NORMAL));
        v.setGravity(Gravity.CENTER_VERTICAL);return v;
    }
    private TextView button(String label,boolean hot,Runnable action){
        TextView v=text(label,15,WHITE,true);
        v.setPadding(dp(16),0,dp(16),0);v.setGravity(Gravity.CENTER);
        if(hot){
            GradientDrawable d=new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{0xffcf2138,0xffac215c,0xff7820c1});
            d.setCornerRadius(dp(15));v.setBackground(d);
        } else v.setBackground(panel(GLASS));
        v.setClickable(true);v.setFocusable(true);
        v.setOnClickListener(b->{b.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP);action.run();});
        return v;
    }
    private void add(LinearLayout l,View v,int h,int gap){
        LinearLayout.LayoutParams p=new LinearLayout.LayoutParams(-1,h<0?h:dp(h));
        p.topMargin=dp(gap);l.addView(v,p);
    }
    private void open(String next){page=next;message="";render();}
    private TextView tile(String label,Runnable action){
        TextView item=button(label,false,action);
        item.setPadding(dp(8),0,dp(8),0); item.setTextSize(13);
        item.setSingleLine(true); item.setEllipsize(android.text.TextUtils.TruncateAt.END);
        return item;
    }
    private LinearLayout column(LinearLayout row,float weight){
        ScrollView scroll=new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);scroll.setFillViewport(true);
        LinearLayout panel=box(false);
        panel.setGravity(Gravity.TOP);
        panel.setPadding(dp(7),dp(8),dp(7),dp(8));
        scroll.addView(panel,new ScrollView.LayoutParams(-1,-2));
        row.addView(scroll,new LinearLayout.LayoutParams(0,-1,weight));
        return panel;
    }
    private void dashboard(){
        LinearLayout scene=box(true);scene.setBackgroundColor(0xff100c19);
        scene.setPadding(dp(8),dp(5),dp(8),dp(5));
        LinearLayout nav=column(scene,23);nav.setBackground(panel(0xff1c1429));
        ImageView mark=new ImageView(this);mark.setImageResource(R.drawable.ox_mark);
        add(nav,mark,36,0);
        TextView logo=text("ObsidianX",17,0xffe2b6ff,true);logo.setGravity(Gravity.CENTER);add(nav,logo,27,2);
        add(nav,tile("●   "+player(),()->open("Игроки")),41,6);
        add(nav,tile("Библиотека",()->open("Версии")),41,6);
        add(nav,tile("Управление",()->{if(!busy)session.editLayout();}),41,6);
        add(nav,tile("Настройки",()->open("Система")),41,6);
        add(nav,tile("Инстансы",()->{if(prefs.contains("java_"+version()))slots();else open("Версии");}),41,6);
        LinearLayout center=column(scene,50);
        FrameLayout banner=new FrameLayout(this);
        banner.setBackground(panel(GLASS)); banner.setClipToOutline(true);
        ImageView art=new ImageView(this);art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        art.setImageResource(prefs.getBoolean("night",false)?R.drawable.ox_eclipse:R.drawable.ox_shard);
        banner.addView(art,new FrameLayout.LayoutParams(-1,-1));
        TextView title=text("Minecraft: Java Edition",21,WHITE,true);
        title.setBackground(new GradientDrawable(GradientDrawable.Orientation.BOTTOM_TOP,new int[]{0xf70d0917,0x00000000}));
        title.setGravity(Gravity.BOTTOM); title.setPadding(dp(12),0,0,dp(10));
        banner.addView(title,new FrameLayout.LayoutParams(-1,-1));
        int height=(int)(getResources().getDisplayMetrics().heightPixels/getResources().getDisplayMetrics().density);
        add(center,banner,Math.max(84,Math.min(190,height/3)),0);
        add(center,tile(slotTitle(version())+"    /    "+version()+"    ⌄",()->open("Версии")),42,5);
        boolean ready=prefs.contains("java_"+version());
        add(center,button(busy?"Подготовка…":ready?"▶   ИГРАТЬ":"Создать инстанс",true,()->{
            if(!busy){if(ready)play();else prepare(version());}
        }),50,7);
        add(center,text("Мои версии",14,SOFT,true),24,6);
        HorizontalScrollView cards=new HorizontalScrollView(this);
        LinearLayout strip=box(true);cards.addView(strip);
        for(String key:new TreeSet<>(prefs.getAll().keySet())){
            if(!key.startsWith("java_"))continue;
            String id=key.substring(5);
            TextView card=tile(id+"   /   Java "+prefs.getInt(key,0),()->{
                if(!busy){prefs.edit().putString("game",id).apply();render();}
            });
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(dp(145),dp(46)); lp.rightMargin=dp(6);strip.addView(card,lp);
        }
        strip.addView(tile("＋   Добавить",()->open("Версии")),dp(124),dp(46));add(center,cards,48,4);
        LinearLayout info=column(scene,27);
        LinearLayout sys=box(false);sys.setPadding(dp(11),dp(8),dp(8),dp(9));sys.setBackground(panel(GLASS));
        add(sys,text("Устройство",15,WHITE,true),25,0);
        ActivityManager.MemoryInfo ram=new ActivityManager.MemoryInfo();
        getSystemService(ActivityManager.class).getMemoryInfo(ram);
        add(sys,text(String.format(Locale.ROOT,"Свободно %.1f / %.1f ГБ",ram.availMem/1073741824.,ram.totalMem/1073741824.),12,SOFT,false),36,0);
        ProgressBar bar=new ProgressBar(this,null,android.R.attr.progressBarStyleHorizontal);
        bar.setProgress((int)(100*(ram.totalMem-ram.availMem)/ram.totalMem));add(sys,bar,9,1);
        String state="Android "+Build.VERSION.RELEASE;
        if(Build.VERSION.SDK_INT>=29){
            int level=getSystemService(PowerManager.class).getCurrentThermalStatus();
            state=level>=3?"Сильный нагрев":level>0?"Тёплый":"Норма";
        }
        add(sys,text(state,13,0xff9ae2c8,true),24,6);add(info,sys,-2,0);
        add(info,tile("Память Java",()->open("Система")),44,8);
        add(info,tile("Сменить фон",()->{prefs.edit().putBoolean("night",!prefs.getBoolean("night",false)).apply();render();}),44,7);
        statusLine=text(message.isEmpty()?"ARM64   /   0.5":message,12,SOFT,false);
        add(info,statusLine,-2,12);
        setContentView(scene);
    }
    private void render(){
        if(page.equals("Главная")){dashboard();return;}
        FrameLayout scene=new FrameLayout(this);
        ImageView art=new ImageView(this);
        art.setScaleType(ImageView.ScaleType.CENTER_CROP);
        art.setImageResource(prefs.getBoolean("night",false)?R.drawable.ox_eclipse:R.drawable.ox_shard);
        scene.addView(art,new FrameLayout.LayoutParams(-1,-1));
        View tint=new View(this);
        tint.setBackground(new GradientDrawable(GradientDrawable.Orientation.LEFT_RIGHT,new int[]{0xf90c0815,0xbc10081b,page.equals("Главная")?0x00120b20:0x9b150b26}));
        scene.addView(tint,new FrameLayout.LayoutParams(-1,-1));
        LinearLayout root=box(false);root.setGravity(Gravity.TOP);
        root.setPadding(dp(24),dp(10),dp(24),dp(8));scene.addView(root,new FrameLayout.LayoutParams(-1,-1));
        LinearLayout bar=box(true);
        ImageView icon=new ImageView(this);icon.setImageResource(R.drawable.ox_mark);
        bar.addView(icon,dp(38),dp(38));
        bar.addView(text("  ObsidianX",19,WHITE,true),new LinearLayout.LayoutParams(0,-1,1));
        for(String item:new String[]{"Главная","Версии","Игроки","Система"}){
            TextView tab=button(item,false,()->open(item));
            tab.setTextSize(14);tab.setTextColor(page.equals(item)?WHITE:SOFT);
            tab.setBackground(page.equals(item)?panel(0x993f245d):null);
            bar.addView(tab,new LinearLayout.LayoutParams(-2,dp(42)));
        }
        add(root,bar,46,0);
        ScrollView scroll=new ScrollView(this);scroll.setFillViewport(true);
        LinearLayout content=box(false);content.setPadding(0,dp(8),0,dp(8));
        scroll.addView(content,new ScrollView.LayoutParams(-1,-2));
        root.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        switch(page){
            case "Игроки": players(content);break;
            case "Версии": versions(content);break;
            case "Система": settings(content);break;
            default: open("Главная"); return;
        }
        statusLine=text(message,14,WHITE,true);
        if(busy || !message.isEmpty()) add(root,statusLine,24,0);
        add(root,text("ObsidianX   /   Локальная игра    ·    ARM64",12,SOFT,false),24,0);
        setContentView(scene);
    }
    private void players(LinearLayout content){
        add(content,text("Локальные игроки",25,WHITE,true),40,0);
        add(content,button("＋   Добавить игрока",true,this::createPlayer),48,10);
        for(String name:new TreeSet<>(prefs.getStringSet("names",Collections.singleton("Steve")))){
            add(content,button((name.equals(player())?"●    ":"")+name+"     /     "+Inventory.uuid(name).substring(0,8),false,()->{
                prefs.edit().putString("player",name).apply();render();
            }),48,8);
        }
    }
    private void createPlayer(){
        EditText input=new EditText(this);input.setHint("Ник");input.setSingleLine();
        AlertDialog d=new AlertDialog.Builder(this).setTitle("Новый игрок").setView(input)
            .setNegativeButton("Отмена",null).setPositiveButton("Выбрать",null).show();
        d.getButton(-1).setOnClickListener(v->{
            String name=input.getText().toString().trim();
            try{Inventory.uuid(name);}catch(IllegalArgumentException e){input.setError(e.getMessage());return;}
            Set<String> names=new HashSet<>(prefs.getStringSet("names",Collections.singleton("Steve")));
            for(String n:names)if(n.equalsIgnoreCase(name)){input.setError("Имя занято");return;}
            names.add(name);prefs.edit().putStringSet("names",names).putString("player",name).apply();d.dismiss();render();
        });
    }
    private void versions(LinearLayout content){
        add(content,text("Библиотека версий",25,WHITE,true),40,0);
        if(prefs.contains("java_"+version()))add(content,button("Инстансы   /   "+slotTitle(version())+"   ·   "+version(),false,this::slots),44,6);
        add(content,button(busy?"Обновляем…":"Загрузить каталог Mojang",true,()->runJob(()->{
            library.refresh();return "Каталог обновлён";
        })),46,6);
        ArrayList<String> ids=new ArrayList<>(Arrays.asList("1.20.1","1.20.5","1.16.5","1.12.2","1.8.9"));
        try {
            JSONArray list=library.list();
            for(int i=0;i<list.length();i++){
                JSONObject row=list.getJSONObject(i);
                String id=row.getString("id");
                if(row.getString("type").equals("release")&&!ids.contains(id))ids.add(id);
            }
        } catch(Exception e){message="Обновите каталог";}
        ListView choices=new ListView(this);
        ArrayAdapter<String> data=new ArrayAdapter<>(this,android.R.layout.simple_list_item_1,ids);
        choices.setAdapter(data);
        choices.setOnItemClickListener((p,v,i,key)->{prepare(data.getItem(i));((AlertDialog)choices.getTag()).dismiss();});
        add(content,button("Выбрать релиз    ·    "+ids.size(),false,()->{
            if(busy)return;
            AlertDialog d=new AlertDialog.Builder(this).setTitle("Создать инстанс").setView(choices).setNegativeButton("Закрыть",null).create();
            d.setOnDismissListener(x->{if(choices.getParent()!=null)((ViewGroup)choices.getParent()).removeView(choices);});
            choices.setTag(d);d.show();
        }),46,8);
        if(prefs.contains("java_"+version())){
            String selected=version();
            boolean present=new java.io.File(library.dir(selected),"client.jar").isFile();
            add(content,button((present?"Проверить клиент":"Скачать клиент")+"   /   "+selected,false,()->
                runJob(()->library.client(selected,pct->runOnUiThread(()->{
                    if(!isDestroyed()) statusLine.setText(selected+"    /    client.jar    "+pct+" %");
                })))),46,8);
        }
        for(String id:ids)if(prefs.contains("java_"+id))add(content,button((version().equals(id)?"●   ":"")+"Minecraft "+id+"    /    Java "+prefs.getInt("java_"+id,0),false,()->{
            if(busy)return;
            prefs.edit().putString("game",id).apply();open("Главная");
        }),46,8);
    }
    private void prepare(String id){
        runJob(()->{
            int major=library.prepare(id);
            prefs.edit().putInt("java_"+id,major).putString("game",id).apply();
            return "Инстанс создан  ·  SHA-1 проверен";
        });
    }
    private String slotTitle(String id){
        String slot=prefs.getString("slot_"+id,"");
        return slot.isEmpty()?"Основной":prefs.getString("title_"+slot,"Инстанс");
    }
    private void slots(){
        if(busy)return;
        String id=version();
        ArrayList<String> ids=new ArrayList<>(new TreeSet<>(prefs.getStringSet("slots_"+id,Collections.emptySet())));
        ArrayList<String> names=new ArrayList<>();
        names.add("Основной");
        for(String item:ids)names.add(prefs.getString("title_"+item,""));
        names.add("＋   Новый инстанс");
        new AlertDialog.Builder(this).setTitle("Инстансы   /   "+id).setItems(names.toArray(new String[0]),(dialog,index)->{
            if(index==names.size()-1){
                EditText input=new EditText(this);input.setSingleLine();input.setHint("Имя инстанса");
                AlertDialog create=new AlertDialog.Builder(this).setView(input).setNegativeButton("Отмена",null).setPositiveButton("Создать",null).show();
                create.getButton(-1).setOnClickListener(v->{
                    String name=input.getText().toString().trim();
                    if(name.isEmpty()||name.length()>28||names.stream().anyMatch(n->n.equalsIgnoreCase(name))){
                        input.setError("Укажите уникальное имя до 28 символов");return;
                    }
                    String slot=UUID.randomUUID().toString();
                    ids.add(slot);
                    prefs.edit().putString("title_"+slot,name).putStringSet("slots_"+id,new HashSet<>(ids))
                            .putString("slot_"+id,slot).apply();
                    create.dismiss();open("Главная");
                });
            } else {
                prefs.edit().putString("slot_"+id,index==0?"":ids.get(index-1)).apply();
                open("Главная");
            }
        }).show();
    }
    private void settings(LinearLayout content){
        add(content,text("Игра и управление",25,WHITE,true),42,0);
        add(content,button("Редактор сенсорной раскладки",true,()->{ if(!busy)session.editLayout(); }),48,6);
        int heap=prefs.getInt("heap",0);
        add(content,button("Память Java    /    "+(heap==0?"Авто":heap+" МиБ"),false,()->{
            if(busy)return;
            int[] values={0,768,1024,1280,1536,2048};
            new AlertDialog.Builder(this).setTitle("Лимит Java на следующий запуск")
                .setItems(new String[]{"Авто","768 МиБ","1024 МиБ","1280 МиБ","1536 МиБ","2048 МиБ"},(d,i)->{
                    prefs.edit().putInt("heap",values[i]).apply();render();
                }).show();
        }),48,8);
        add(content,text("Обложка",20,WHITE,true),36,12);
        for(String title:new String[]{"Кристалл","Затмение"}){
            boolean night=title.equals("Затмение");
            add(content,button((prefs.getBoolean("night",false)==night?"●    ":"")+title,false,()->{
                prefs.edit().putBoolean("night",night).apply();render();
            }),46,8);
        }
        add(content,button("Об авторе   /   vadimkapipirka",false,()->startActivity(new Intent(Intent.ACTION_VIEW,android.net.Uri.parse("https://t.me/vadimkapipirka")))),46,8);
        add(content,text("ObsidianX    /    0.5   ·   GPLv3   ·   Runtime ZalithLauncher2",12,SOFT,false),36,10);
    }
    private void runJob(Callable<String> task){
        if(busy)return;
        busy=true;message="Подготовка…";render();
        jobs.execute(()->{
            String result;
            try{result=task.call();}catch(Exception e){result="Ошибка загрузки: "+e.getMessage();}
            String status=result;
            runOnUiThread(()->{if(!isDestroyed()){busy=false;message=status;render();}});
        });
    }
}
