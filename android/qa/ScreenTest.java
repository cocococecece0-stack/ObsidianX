// SPDX-License-Identifier: GPL-3.0-only
package dev.obsidianx.screens;
import android.app.*;
import android.content.Intent;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.*;
import android.widget.TextView;

// Exercises only the local dashboard. No game startup, account or policy acceptance.
public final class ScreenTest extends Instrumentation {
    @Override public void onCreate(Bundle args) { super.onCreate(args); start(); }
    private View find(View root,String title){
        if(root instanceof TextView && title.contentEquals(((TextView) root).getText()))return root;
        if(root instanceof ViewGroup){
            ViewGroup group=(ViewGroup)root;
            for(int i=0;i<group.getChildCount();i++){
                View entry=find(group.getChildAt(i),title);
                if(entry!=null)return entry;
            }
        }
        return null;
    }
    @Override public void onStart(){
        Bundle result=new Bundle();
        try{
            Intent launch=new Intent().setClassName(getTargetContext(),"dev.obsidianx.mobile.Home")
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            Activity home=startActivitySync(launch);
            waitForIdleSync();
            int index=0;
            for(String screen:new String[]{"Главная","●   Steve","Система","Версии"}){
                boolean[] clicked={false};
                if (index==0) clicked[0]=true; else runOnMainSync(()->{
                    View v=find(home.getWindow().getDecorView(),screen);
                    clicked[0]=v!=null && v.performClick();
                });
                if(!clicked[0])throw new IllegalStateException(screen);
                waitForIdleSync();
                SystemClock.sleep(1600);
                android.graphics.Bitmap frame=getUiAutomation().takeScreenshot();
                if(frame==null || frame.getWidth()<frame.getHeight())throw new IllegalStateException("Missing landscape frame");
                try(java.io.FileOutputStream out=getTargetContext().openFileOutput("screen"+index+".png",0)){
                    if(!frame.compress(android.graphics.Bitmap.CompressFormat.PNG,100,out))throw new IllegalStateException("PNG failed");
                }
                frame.recycle();
                index++;
            }
            result.putString("screens","complete");finish(Activity.RESULT_OK,result);
        } catch(Throwable t){
            result.putString("failure",t.toString()); finish(Activity.RESULT_CANCELED,result);
        }
    }
}
