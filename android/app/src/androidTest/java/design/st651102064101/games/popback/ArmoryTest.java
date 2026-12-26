package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.GridView;
import android.widget.TextView;
import androidx.test.core.app.ActivityScenario;
import androidx.test.platform.app.InstrumentationRegistry;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import org.junit.Test;
import static org.junit.Assert.*;

public class ArmoryTest {
    private View find(View v,String key) {
        if (v instanceof TextView t && key.contentEquals(t.getText())) return v;
        if (key.equals(v.getContentDescription()) || (key.equals("grid") && v instanceof GridView)) return v;
        if (v instanceof ViewGroup group) for (int i=0;i<group.getChildCount();i++) {
            View child=find(group.getChildAt(i),key);
            if (child!=null) return child;
        }
        return null;
    }

    private View item(View v,String key) {
        View found=find(v,key);
        assertNotNull(key,found);
        return found;
    }

    private void render(View v,String name) {
        if (!"yes".equals(InstrumentationRegistry.getArguments().getString("render"))) return;
        Bitmap bitmap=Bitmap.createBitmap(v.getWidth(),v.getHeight(),Bitmap.Config.ARGB_8888);
        v.draw(new Canvas(bitmap));
        try (var out=new FileOutputStream(new File(v.getContext().getCacheDir(),name+".png"))) {
            bitmap.compress(Bitmap.CompressFormat.PNG,100,out);
        } catch (IOException e) { throw new AssertionError(e); }
        finally { bitmap.recycle(); }
    }

    @Test public void chooseFilterCancelThenEquip() throws InterruptedException {
        try (var activity=ActivityScenario.launch(MainActivity.class)) {
            Armory[] sheet=new Armory[1];
            activity.onActivity(host->{
                host.weapon=Game.Weapon.RIFLE;
                sheet[0]=new Armory(host,host.weapon,true);
                sheet[0].show();
            });
            InstrumentationRegistry.getInstrumentation().waitForIdleSync();
            activity.onActivity(host->{
                View window=sheet[0].getWindow().getDecorView();
                GridView grid=(GridView)item(window,"grid");
                assertEquals(40,grid.getCount());
                assertTrue(item(window,"ฟังเสียง").isEnabled());
                assertTrue(item(window,"ลองยิง").isEnabled());
                assertTrue(item(window,"ใช้อาวุธ AK-47").isEnabled());
                assertTrue(item(window,"600").isShown());
                render(window,"Armory-Android");
                assertTrue(item(window,"สไนเปอร์").performClick());
                assertEquals(4,grid.getCount());
                assertEquals(Game.Weapon.M2010,grid.getItemAtPosition(0));
                assertTrue(item(window,"ใช้อาวุธ M2010").isEnabled());
                assertTrue(item(window,"ปิดคลังอาวุธ").performClick());
                assertEquals(Game.Weapon.RIFLE,host.weapon);
                sheet[0]=new Armory(host,host.weapon,false);
                sheet[0].show();
            });
            InstrumentationRegistry.getInstrumentation().waitForIdleSync();
            activity.onActivity(host->{
                View window=sheet[0].getWindow().getDecorView();
                assertFalse(item(window,"ปิดเสียงอยู่").isEnabled());
                assertTrue(item(window,"ปืนกลหนัก").performClick());
            });
            InstrumentationRegistry.getInstrumentation().waitForIdleSync();
            activity.onActivity(host->{
                View window=sheet[0].getWindow().getDecorView();
                GridView grid=(GridView)item(window,"grid");
                assertEquals(4,grid.getCount());
                assertTrue(grid.performItemClick(grid.getChildAt(3),3,grid.getItemIdAtPosition(3)));
                assertTrue(item(window,"1091").isShown());
            });
            Thread.sleep(340); // allow the preview fade and grid rebind to finish
            activity.onActivity(host->{
                View window=sheet[0].getWindow().getDecorView();
                assertTrue(item(window,"M134 MINIGUN เลือกอยู่").isShown());
                render(window,"M134-Armory");
                assertTrue(item(window,"ใช้อาวุธ M134 MINIGUN").performClick());
                assertFalse(sheet[0].isShowing());
                assertEquals(Game.Weapon.MINI,host.weapon);
            });
        }
    }

    private void touch(View v,int action,long start) {
        long now=android.os.SystemClock.uptimeMillis();
        MotionEvent e=MotionEvent.obtain(start,now,action,v.getWidth()/2f,v.getHeight()/2f,0);
        try { assertTrue(v.dispatchTouchEvent(e)); } finally { e.recycle(); }
    }

    @Test public void offlineMagazineHoldsCancelsAndNeverEquips() throws Exception {
        try (var scenario=ActivityScenario.launch(MainActivity.class)) {
            var sheet=new WeaponRange[1];
            var trigger=new View[1];
            var runner=InstrumentationRegistry.getInstrumentation();
            var hostRef=new MainActivity[1];
            scenario.onActivity(host->{
                hostRef[0]=host;
                host.weapon=Game.Weapon.P17;
                sheet[0]=new WeaponRange(host,Game.Weapon.M16);
                sheet[0].show();
            });
            // ActivityScenario.onActivity waits for an idle looper. A live
            // animation can defer UP by seconds, so schedule it on DOWN.
            var ready=new java.util.concurrent.atomic.AtomicBoolean();
            try {
                for (int i=0;i<80 && !ready.get();i++) {
                    Thread.sleep(50);
                    runner.runOnMainSync(()->ready.set(sheet[0].getWindow().getDecorView().hasWindowFocus()));
                }
                assertTrue("range did not gain focus",ready.get());
                var released=new java.util.concurrent.CountDownLatch(1);
                var remaining=new int[2];
                runner.runOnMainSync(()->{
                    View window=sheet[0].getWindow().getDecorView();
                    View fire=trigger[0]=item(window,"ยิง");
                    assertEquals(30,fire.getTag());
                    assertTrue(fire.performClick());
                    assertEquals(29,fire.getTag());
                    assertTrue(item(window,"เดิน").performClick());
                    assertTrue(item(window,"หยุดเดิน").performClick());
                    assertTrue(item(window,"เล็งขยาย 1.5 เท่า").performClick());
                    assertTrue(item(window,"กลับมุมปกติ").performClick());
                    long start=android.os.SystemClock.uptimeMillis();
                    float homeY=fire.getY();
                    touch(fire,MotionEvent.ACTION_DOWN,start);
                    MotionEvent drag=MotionEvent.obtain(start,start+1,MotionEvent.ACTION_MOVE,
                            fire.getWidth()/2f,-fire.getHeight()/2f,0);
                    try { fire.dispatchTouchEvent(drag); } finally { drag.recycle(); }
                    assertTrue(fire.getY()<homeY);
                    fire.postDelayed(()->{
                        remaining[0]=(int)fire.getTag();
                        touch(fire,MotionEvent.ACTION_UP,start);
                        remaining[1]=(int)fire.getTag();
                        assertEquals(homeY,fire.getY(),.5f);
                        released.countDown();
                    },740);
                });
                assertTrue(released.await(6,java.util.concurrent.TimeUnit.SECONDS));
                assertEquals(remaining[0],remaining[1]);
                int left=remaining[0];
                assertTrue("rounds left after hold "+left,left<=26 && left>=20);
                runner.runOnMainSync(()->{
                    assertEquals(left,trigger[0].getTag());
                    assertTrue(item(sheet[0].getWindow().getDecorView(),"รีโหลด").performClick());
                    assertFalse(trigger[0].isEnabled());
                });
                Thread.sleep((long)(Game.Weapon.M16.reload*1000)+450);
                runner.runOnMainSync(()->{
                    View fire=trigger[0];
                    assertTrue(fire.isEnabled());
                    assertEquals(30,fire.getTag());
                    for (int i=0;i<30;i++) assertTrue(fire.performClick());
                    assertEquals(0,fire.getTag());
                    assertFalse(fire.isEnabled());
                });
                Thread.sleep((long)(Game.Weapon.M16.reload*1000)+450);
                runner.runOnMainSync(()->{
                    View fire=trigger[0];
                    assertEquals(30,fire.getTag());
                    touch(fire,MotionEvent.ACTION_DOWN,android.os.SystemClock.uptimeMillis());
                    assertTrue(item(sheet[0].getWindow().getDecorView(),"ปิดการลองยิง").performClick());
                    assertFalse(sheet[0].isShowing());
                    assertEquals(Game.Weapon.P17,hostRef[0].weapon);
                });
                Thread.sleep(375);
                runner.runOnMainSync(()->assertEquals(30,trigger[0].getTag()));
            } finally {
                runner.runOnMainSync(()->sheet[0].dismiss());
            }
        }
    }

    @Test public void rotaryMotionAndMagazine() {
        var drive=new RotaryMotion();
        var weapon=Game.Weapon.MINI;
        assertEquals(33,weapon.ordinal());
        assertTrue(weapon.rigged());
        assertEquals(99,weapon.capacity);
        assertEquals(55,weapon.intervalMS);
        assertEquals(19,weapon.damage(Game.Zone.TORSO));
        assertEquals(0,weapon.damage(Game.Zone.MISS));
        double t=0;
        drive.advance(t,false,false,false,false,false,false,0,false);
        assertEquals(RotaryMotion.Clip.EQUIP,drive.clip);
        int changes=0;
        for (int k=0;k<99;k++) {
            t+=.055;
            if (drive.advance(t,false,false,false,false,true,k==98,0,false)) changes++;
            assertTrue(drive.phase>=0 && drive.phase<=1);
            assertTrue(drive.spin>=0 && drive.spin<2*Math.PI);
        }
        assertEquals("Must not restart on each shot",2,changes);
        assertEquals(RotaryMotion.Clip.FIRE,drive.clip);
        for (int i=0;i<70;i++)
            drive.advance(t+=.055,false,false,false,false,false,false,0,false);
        assertEquals(RotaryMotion.Clip.RELOAD,drive.clip);
        assertTrue(drive.phase>.96);
        drive.advance(t+=.055,false,false,false,false,false,false,0,false);
        assertEquals(RotaryMotion.Clip.IDLE,drive.clip);
        drive.advance(t+=.055,false,false,false,false,false,false,1,false);
        assertEquals(RotaryMotion.Clip.INSPECT,drive.clip);
        drive.advance(t+=.055,false,false,false,false,true,false,1,false);
        drive.advance(t+=.15,false,false,false,false,false,false,1,false);
        assertEquals(RotaryMotion.Clip.BRAKE,drive.clip);
        double before=drive.spin;
        drive.advance(t+=.055,false,false,false,false,true,false,1,false);
        assertTrue(drive.spin!=before);
        drive.advance(t+=.055,false,false,true,false,false,false,1,false);
        assertEquals(0,drive.spin,0);
        drive.advance(t+=.055,false,false,false,true,true,false,1,false);
        assertEquals(RotaryMotion.Clip.IDLE,drive.clip);
        assertEquals(0,drive.spin,0);
    }

    @Test public void minigunHoldReleaseEmptyAndReload() throws Exception {
        var runner=InstrumentationRegistry.getInstrumentation();
        try (var scenario=ActivityScenario.launch(MainActivity.class)) {
            var bench=new WeaponRange[1];
            var host=new MainActivity[1];
            scenario.onActivity(owner->{
                host[0]=owner;
                owner.weapon=Game.Weapon.P17;
                bench[0]=new WeaponRange(owner,Game.Weapon.MINI);
                bench[0].show();
            });
            try {
                var ready=new java.util.concurrent.atomic.AtomicBoolean();
                for (int i=0;i<100 && !ready.get();i++) {
                    Thread.sleep(50);
                    runner.runOnMainSync(()->ready.set(bench[0].getWindow().getDecorView().hasWindowFocus()));
                }
                assertTrue("Range has no focus",ready.get());
                Thread.sleep(1850);
                var released=new java.util.concurrent.CountDownLatch(1);
                var remaining=new int[2];
                var root=bench[0].getWindow().getDecorView();
                if ("yes".equals(InstrumentationRegistry.getArguments().getString("render"))) {
                    var shot=runner.getUiAutomation().takeScreenshot();
                    try (var out=new FileOutputStream(new File(host[0].getCacheDir(),"M134-Android.png"))) {
                        shot.compress(Bitmap.CompressFormat.PNG,100,out);
                    } finally { shot.recycle(); }
                }
                runner.runOnMainSync(()->{
                    View fire=item(root,"ยิง");
                    assertEquals(99,fire.getTag());
                    assertTrue(item(root,"เดิน").performClick());
                    assertTrue(item(root,"วิ่ง").performClick());
                    assertTrue(item(root,"หยุดวิ่ง").performClick());
                    assertTrue(item(root,"ดูปืน").performClick());
                    assertTrue(fire.performClick());
                    assertEquals(98,fire.getTag());
                    long start=android.os.SystemClock.uptimeMillis();
                    touch(fire,MotionEvent.ACTION_DOWN,start);
                    fire.postDelayed(()->{
                        remaining[0]=(int)fire.getTag();
                        touch(fire,MotionEvent.ACTION_UP,start);
                        remaining[1]=(int)fire.getTag();
                        released.countDown();
                    },1040);
                });
                assertTrue(released.await(6,java.util.concurrent.TimeUnit.SECONDS));
                assertEquals(remaining[0],remaining[1]);
                int left=remaining[0];
                android.util.Log.i("PopbackTest","M134 range: 99 -> 98 -> "+left);
                assertTrue("rounds after one second "+left, left>=77 && left<=90);
                Thread.sleep(380);
                runner.runOnMainSync(()->{
                    View fire=item(root,"ยิง");
                    assertEquals(left,fire.getTag());
                    assertTrue(item(root,"เล็งขยาย 1.5 เท่า").performClick());
                    for (int i=0;i<left;i++) assertTrue(fire.performClick());
                    assertEquals(0,fire.getTag());
                    assertFalse(fire.isEnabled());
                    assertFalse(item(root,"ดูปืน").isEnabled());
                });
                Thread.sleep(4320);
                runner.runOnMainSync(()->{
                    View fire=item(root,"ยิง");
                    assertTrue(fire.isEnabled());
                    assertEquals(99,fire.getTag());
                    assertTrue(item(root,"กลับมุมปกติ").performClick());
                    assertTrue(item(root,"ปิดการลองยิง").performClick());
                    assertEquals(Game.Weapon.P17,host[0].weapon);
                });
            } finally {
                runner.runOnMainSync(()->bench[0].dismiss());
            }
        }
    }

    @Test public void actionsMatchTheMagazineAndSettleAtRest() {
        var motion=new WeaponMotion(InstrumentationRegistry.getInstrumentation().getTargetContext().getAssets());
        for (Game.Weapon gun:Game.Weapon.values()) {
            motion.select(gun);
            assertEquals(gun.reload,motion.length(WeaponMotion.RELOAD),.0001);
            assertEquals(3,gun.ammoBand(gun.capacity));
            assertEquals(0,gun.ammoBand(0));
            for (int clip=0;clip<5;clip++) {
                double span=motion.length(clip);
                assertTrue(span>0);
                for (int i=0;i<=60;i++) {
                    motion.sample(clip,span*i/60);
                    for (float v:motion.values) assertTrue(Float.isFinite(v) && Math.abs(v)<7);
                }
                for (float v:motion.values) assertEquals(0,v,.00001);
            }
            motion.sample(WeaponMotion.FIRE,.04);
            if (!gun.lob()) assertTrue(motion.values[16]>0 && motion.values[3]>0);
            if (gun==Game.Weapon.SHOTGUN) {
                motion.sample(WeaponMotion.FIRE,.31);
                assertTrue(motion.values[17]>.19 && motion.values[8]==motion.values[17]);
            }
            if (gun.action.equals("bolt")) {
                motion.sample(WeaponMotion.FIRE,.47);
                assertTrue(motion.values[15]>.14 && motion.values[20]>.55);
            }
            motion.sample(WeaponMotion.RELOAD,gun.reload*.45);
            if (gun==Game.Weapon.COACH) assertTrue(motion.values[18]<-.52);
            if (gun.action.equals("wheel")) assertTrue(motion.values[19]>.5 && motion.values[12]<-.1);
        }
    }

    @Test public void everyChoiceHasImagesAndSound() throws IOException {
        var context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        for (Game.Weapon weapon:Game.Weapon.values()) {
            assertEquals(760,Armory.plate(context,weapon,true).getWidth());
            assertEquals(380,Armory.plate(context,weapon,false).getWidth());
            for (String suffix:new String[]{"0","1"}) {
                try (var shot=context.getAssets().openFd("Sidearm/Sounds/"+weapon.report+suffix+".wav")) {
                    assertTrue(shot.getLength()>4096);
                }
            }
            if (weapon.lob()) continue;
            try (var reload=context.getAssets().openFd("Sidearm/Sounds/load_"+weapon.handling+".wav")) {
                assertTrue(reload.getLength()>4096);
            }
        }
    }
}
