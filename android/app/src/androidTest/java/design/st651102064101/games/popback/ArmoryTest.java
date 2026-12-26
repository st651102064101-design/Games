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

    @Test public void chooseFilterCancelThenEquip() {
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
                assertTrue(item(window,"ใช้อาวุธ M134").performClick());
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
                    touch(fire,MotionEvent.ACTION_DOWN,start);
                    fire.postDelayed(()->{
                        remaining[0]=(int)fire.getTag();
                        touch(fire,MotionEvent.ACTION_UP,start);
                        remaining[1]=(int)fire.getTag();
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
