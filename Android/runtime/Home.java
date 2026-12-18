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
            GradientDrawable d=new GradientDrawable(GradientDrawable.Orientation.TL_BR,new int[]{0xffa52062,0xffd62553,0xffec2343});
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
    private void render(){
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
            default:
                LinearLayout feature=box(false);
                add(feature,text("A N D R O I D     /     0.4   ARM64",11,RED,true),20,0);
                add(feature,text("ObsidianX",46,WHITE,true),58,0);
                add(feature,text("Java Edition    ·    "+player(),16,SOFT,true),26,0);
                add(feature,button(slotTitle(version())+"    /    "+version()+"    ⌄",false,()->open("Версии")),44,8);
                boolean ready=prefs.contains("java_"+version());
                add(feature,button(busy?"Проверяем…":ready?"Играть   ▶":"Создать инстанс   →",true,()->{
                    if(ready)play();else prepare(version());
                }),52,9);
                add(feature,text(ready?"Профиль готов  ·  Java "+prefs.getInt("java_"+version(),0):"Сначала выберите версию в библиотеке",12,SOFT,false),26,5);
                content.addView(feature,new LinearLayout.LayoutParams(Math.min(dp(345),getResources().getDisplayMetrics().widthPixels/2),-2));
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
        add(content,text("ObsidianX    /    0.4   ·   GPLv3   ·   Runtime ZalithLauncher2",12,SOFT,false),36,10);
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
