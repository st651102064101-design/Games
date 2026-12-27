package design.st651102064101.games.popback;

import android.graphics.BitmapFactory;
import android.os.PowerManager;
import android.os.SystemClock;
import android.view.WindowManager;
import androidx.test.core.app.ActivityScenario;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.File;
import java.nio.file.Files;
import org.json.JSONArray;
import org.junit.Test;
import static org.junit.Assert.*;
import static design.st651102064101.games.popback.MonocularCover.*;

public class MotionTest {
    @Test public void replay() throws Exception {
        var context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        var dir=new File(context.getCacheDir(),"motion-test");
        var manifest=new File(dir,"labels.json");
        org.junit.Assume.assumeTrue(manifest.isFile());
        int count=new JSONArray(new String(Files.readAllBytes(manifest.toPath()))).length();
        int[] rgb=new int[N];
        int seconds=Integer.parseInt(InstrumentationRegistry.getArguments().getString("heatSeconds","0"));
        assertTrue(seconds>=0 && seconds<=3600);
        var power=context.getSystemService(PowerManager.class);
        var rig=new Blaster[1];
        try(var activity=seconds>0 ? ActivityScenario.launch(MainActivity.class):null;
            var model=CoverStream.open(context.getAssets());
            var writer=Files.newBufferedWriter(new File(dir,"result.txt").toPath())) {
            if(activity!=null) activity.onActivity(owner -> {
                owner.getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                var parent=new android.widget.FrameLayout(owner);
                rig[0]=new Blaster(owner.getResources());
                rig[0].mount(parent);
                owner.setContentView(parent);
                rig[0].visible(true);
                rig[0].select(Game.Weapon.MINI);
            });
            try {
            int frames=0,peak=-1,noMap=0;
            long begin=SystemClock.elapsedRealtime(),last=begin-15000,maxGap=0;
            do {
            MonocularCover.Estimate previous=null;
            for(int i=0;i<count;i++) {
                long now=SystemClock.elapsedRealtime(),elapsed=now-begin;
                if(seconds>0) {
                    if(elapsed>=seconds*1000L && frames>=count) break;
                    if(now-last>=15000) {
                        int heat=android.os.Build.VERSION.SDK_INT>=29 ? power.getCurrentThermalStatus():-1;
                        peak=Math.max(heat,peak);
                        writer.write("HEAT ms="+elapsed+" frames="+frames+" thermal="+heat+" peak="+peak+" maxGapMs="+maxGap+" noMap="+noMap+"\n");
                        writer.flush();
                        assertTrue("critical thermal state",heat<PowerManager.THERMAL_STATUS_CRITICAL);
                        last=now;
                    }
                    activity.onActivity(owner -> {
                        int n=(int)Math.min(99,(elapsed%9350)/55);
                        rig[0].animate(n==99,n<99,Game.clock());
                        rig[0].drone(0,198,110,.96f);
                        rig[0].draw(720,360,Game.clock(),n<55,99-n,true);
                    });
                }
                var file=new File(dir,String.format(java.util.Locale.ROOT,"%04d.png",i));
                var image=BitmapFactory.decodeFile(file.toString());
                assertNotNull(image);
                for(int y=0;y<H;y++) for(int x=0;x<W;x++)
                    rgb[y*W+x]=image.getPixel((2*x+1)*image.getWidth()/(2*W),(2*y+1)*image.getHeight()/(2*H));
                image.recycle();
                long t=System.nanoTime();
                var result=model.predict(rgb,new float[]{0,1,1,1,0,0,1,0},null);
                previous=MonocularCover.stabilize(result,previous);
                long ms=(System.nanoTime()-t)/1000000;
                boolean hidden=result!=null && result.depth().hides(0,0,2);
                boolean hit=result!=null && result.depth().intercepted(new float[]{0,0,0,2},new float[]{0,0,0,0});
                if(result==null) noMap++;
                if(frames<count) writer.write("FRAME "+i+" "+(hidden?1:0)+" "+(hit?1:0)+" "+ms+" "+(result!=null?1:0)+"\n");
                frames++;
                if(seconds>0) {
                    Thread.sleep(Math.max(0,100-(SystemClock.elapsedRealtime()-now)));
                    maxGap=Math.max(maxGap,SystemClock.elapsedRealtime()-now);
                }
            }
            } while(SystemClock.elapsedRealtime()-begin<seconds*1000L);
            if(seconds>0) writer.write("COMPLETE ms="+(SystemClock.elapsedRealtime()-begin)+" frames="+frames+" peak="+peak+" maxGapMs="+maxGap+" noMap="+noMap+"\n");
            assertTrue(count>0);
            } finally {
                if(activity!=null) activity.onActivity(owner->rig[0].close());
            }
        }
    }
}
