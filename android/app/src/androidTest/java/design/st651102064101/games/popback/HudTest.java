package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
import android.view.MotionEvent;
import android.widget.Button;
import androidx.test.core.app.ActivityScenario;
import androidx.test.platform.app.InstrumentationRegistry;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import static org.junit.Assert.*;

// Test screen on the actual device. No camera, real room secret or user image is involved.
public class HudTest {
    private Game state(String phase) throws JSONException { return state(phase,false); }

    private Game state(String phase, boolean drill) throws JSONException {
        JSONObject player = new JSONObject().put("hp", 75).put("ammo", 3).put("ready", false)
                .put("verified",true);
        JSONObject me = new JSONObject(player.toString()).put("hp",phase.equals("finished") ? 0 : 100);
        JSONObject duel = new JSONObject().put("a",player).put("b",me).put("phase",phase)
                .put("active",true).put("drill",drill).put("round",1).put("beginAt",12);
        return new Game(new JSONObject().put("revision",1).put("time",10).put("duel",duel));
    }

    private void render(Hud hud, String name, String button, boolean enabled) throws IOException {
        int w = 2160, h = 1080;
        for (int i = 0; i<3; i++) {
            hud.measure(View.MeasureSpec.makeMeasureSpec(w,View.MeasureSpec.EXACTLY),
                    View.MeasureSpec.makeMeasureSpec(h,View.MeasureSpec.EXACTLY));
            hud.layout(0,0,w,h);
            hud.getViewTreeObserver().dispatchOnPreDraw();
            Bitmap image = Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
            image.eraseColor(0xff356477);
            hud.draw(new Canvas(image));
            if (i == 2 && "yes".equals(InstrumentationRegistry.getArguments().getString("render"))) {
                try (FileOutputStream stream = new FileOutputStream(new File(hud.getContext().getCacheDir(),name + ".png"))) {
                    image.compress(Bitmap.CompressFormat.PNG,100,stream);
                }
            }
            image.recycle();
        }
        boolean found = false;
        for (int i = 0; i < hud.getChildCount(); i++) {
            if (!(hud.getChildAt(i) instanceof Button b)) continue;
            if (b.getVisibility() != View.VISIBLE) continue;
            assertTrue(b.getLeft() >= 0 && b.getTop() >= 0 && b.getRight() <= w && b.getBottom() <= h);
            if (String.valueOf(b.getContentDescription()).startsWith("เลือกอาวุธ ")) {
                int room=b.getWidth()-b.getCompoundPaddingLeft()-b.getCompoundPaddingRight();
                assertTrue("Clipped loadout: "+b.getText(),b.getPaint().measureText(b.getText().toString())<=room+1);
                assertEquals(1,b.getLineCount());
                assertEquals(0,b.getLayout().getEllipsisCount(0));
            }
            if (b.getText().toString().equals(button)) {
                found = true;
                assertEquals(enabled,b.isEnabled());
            }
        }
        assertTrue(button,found);
    }

    // Inspect the real transparent GL layer over an empty synthetic scene.
    @Test public void woundsKeepSightClear() {
        CombatOverlay layer=new CombatOverlay();
        Bitmap image=Bitmap.createBitmap(720,360,Bitmap.Config.ARGB_8888);
        Canvas c=new Canvas(image);
        layer.effects(c,720,360,10,-10,1,500);
        assertEquals(0,image.getPixel(0,0));
        layer.effects(c,720,360,10,9.97,1,475);
        assertTrue((image.getPixel(0,0)>>>24)>50);
        assertEquals(0,image.getPixel(360,180));
        image.eraseColor(0);
        layer.effects(c,720,360,12,9.97,1,100);
        assertTrue((image.getPixel(0,0)>>>24)>100);
        assertEquals(0,image.getPixel(360,180));
        image.recycle();
    }

    @Test public void slowFramesOnlyResizeTheModelSurface() throws Exception {
        try (var activity=ActivityScenario.launch(MainActivity.class)) {
            Blaster[] rig=new Blaster[1];
            android.widget.FrameLayout[] root=new android.widget.FrameLayout[1];
            android.view.TextureView[] model=new android.view.TextureView[1];
            activity.onActivity(owner->{
                root[0]=new android.widget.FrameLayout(owner);
                rig[0]=new Blaster(owner.getResources());
                rig[0].mount(root[0]);
                model[0]=(android.view.TextureView)root[0].getChildAt(0);
                root[0].addView(new View(owner));
                owner.setContentView(root[0]);
                rig[0].visible(true);
            });
            try {
                InstrumentationRegistry.getInstrumentation().waitForIdleSync();
                for (int i=0;i<40 && !model[0].isAvailable();i++) Thread.sleep(50);
                activity.onActivity(owner->{
                    assertTrue(model[0].isAvailable());
                    int width=root[0].getWidth(),height=root[0].getHeight();
                    assertTrue(width>0 && height>0);
                    double t=20;
                    for (int i=0;i<48;i++) rig[0].draw(width,height,t+=.016,false,17);
                    assertEquals(width,model[0].getWidth());
                    assertEquals(height,model[0].getHeight());
                    for (int i=0;i<15;i++) rig[0].draw(width,height,t+=.060,false,17);
                });
                InstrumentationRegistry.getInstrumentation().waitForIdleSync();
                activity.onActivity(owner->{
                    var view=model[0];
                    int w=root[0].getWidth(),h=root[0].getHeight();
                    assertEquals(Math.min(Math.min(w,h),640),Math.min(view.getWidth(),view.getHeight()));
                    assertEquals(w,view.getWidth()*view.getScaleX(),.1);
                    assertEquals(h,view.getHeight()*view.getScaleY(),.1);
                    assertEquals(w,root[0].getChildAt(1).getWidth());
                    assertEquals(h,root[0].getChildAt(1).getHeight());
                });
            } finally { activity.onActivity(owner->rig[0].close()); }
        }
    }

    @Test public void weaponMeshes() throws Exception {
        try (ActivityScenario<MainActivity> activity=ActivityScenario.launch(MainActivity.class)) {
            Blaster[] rig=new Blaster[1];
            android.view.TextureView[] texture=new android.view.TextureView[1];
            activity.onActivity(owner -> {
                android.widget.FrameLayout parent=new android.widget.FrameLayout(owner);
                rig[0]=new Blaster(owner.getResources());
                rig[0].mount(parent);
                texture[0]=(android.view.TextureView)parent.getChildAt(0);
                owner.setContentView(parent);
                rig[0].visible(true);
            });
            try {
                Thread.sleep(250);
                for(Game.Weapon item:Game.Weapon.values()) {
                    activity.onActivity(owner -> {
                        rig[0].select(item);
                        rig[0].drone(0,198,110,.96f);
                        rig[0].draw(720,360,Game.clock(),item==Game.Weapon.M16,item.capacity);
                    });
                    if (!item.rigged()) {
                        // Drive the opening pose with several timestamps as a game would.
                        for (int frame=0;frame<3;frame++) {
                            Thread.sleep(165);
                            activity.onActivity(owner -> {
                                rig[0].drone(0,198,110,.96f);
                                rig[0].draw(720,360,Game.clock(),item==Game.Weapon.M16,item.capacity);
                            });
                        }
                    } else {
                        // Allow the asynchronous GPU upload, then finish the draw animation.
                        if (item==Game.Weapon.P17) Thread.sleep(1300);
                        for(int j=0;j<8;j++) {
                            Thread.sleep(90);
                            activity.onActivity(owner -> {
                                rig[0].drone(0,198,110,.96f);
                                rig[0].draw(720,360,Game.clock(),false,item.capacity);
                            });
                        }
                    }
                    // Wait for the last submitted GL draw to reach the
                    // surface. A fixed sleep can read the previous weapon
                    // or the empty first frame during a cold mesh upload.
                    java.util.concurrent.CountDownLatch drawn=new java.util.concurrent.CountDownLatch(1);
                    rig[0].afterRender(drawn::countDown);
                    assertTrue(item+" GPU timeout",drawn.await(6,java.util.concurrent.TimeUnit.SECONDS));
                    Thread.sleep(350);
                    activity.onActivity(owner -> {
                        Bitmap pixels=texture[0].getBitmap(960,480);
                        assertNotNull(pixels);
                        int solid=0, aircraft=0;
                        for(int y=0;y<480;y+=3) for(int x=0;x<960;x+=3)
                            if ((pixels.getPixel(x,y)>>>24)>125) {
                                if (y>240) solid++;
                                if (x<385 && y<225) aircraft++;
                            }
                        if ("yes".equals(InstrumentationRegistry.getArguments().getString("render"))) {
                            try (var out=new FileOutputStream(new File(owner.getCacheDir(),item.name()+".png"))) {
                                pixels.compress(Bitmap.CompressFormat.PNG,100,out);
                            } catch(IOException e) { throw new AssertionError(e); }
                        }
                        assertTrue(item+" gun "+solid,solid>550);
                        assertTrue(item+" drone "+aircraft,aircraft>35);
                        assertTrue((pixels.getPixel(5,5)>>>24)<10);
                        pixels.recycle();
                    });
                }
                // Read back just the transparent model surface. Check actual
                // moving geometry, low-ammo colour, empty and refill states.
                int[] counts={12,7,4,2,0,17};
                int[] expected={0x47ff91,0xffe330,0xff8514,0xff3029,0xff3029,0x47ff91};
                int[] lit=new int[counts.length];
                for (int i=0;i<counts.length;i++) {
                    int step=i, remaining=counts[i];
                    activity.onActivity(owner -> {
                        rig[0].select(Game.Weapon.P17);
                        rig[0].draw(720,360,Game.clock(),true,remaining);
                    });
                    Thread.sleep(280);
                    activity.onActivity(owner -> {
                        Bitmap frame=texture[0].getBitmap(960,480);
                        int expectedColor=expected[step];
                        for (int y=257;y<305;y++) for (int x=445;x<515;x++) {
                            int rgb=frame.getPixel(x,y);
                            int r=(rgb>>16)&255, g=(rgb>>8)&255, b=rgb&255;
                            if (Math.abs(r-((expectedColor>>16)&255))<25 &&
                                Math.abs(g-((expectedColor>>8)&255))<25 &&
                                Math.abs(b-(expectedColor&255))<25) lit[step]++;
                        }
                        if ("yes".equals(InstrumentationRegistry.getArguments().getString("render"))) {
                            try (var out=new FileOutputStream(new File(owner.getCacheDir(),"counter-"+remaining+".png"))) {
                                frame.compress(Bitmap.CompressFormat.PNG,100,out);
                            } catch(IOException e) { throw new AssertionError(e); }
                        }
                        assertTrue("panel "+remaining+" matching pixels="+lit[step],lit[step]>35);
                        assertEquals("clear above front post",0,frame.getPixel(480,234)>>>24);
                        assertTrue("iron sight on axis",(frame.getPixel(480,246)>>>24)>100);
                        assertTrue("support glove",(frame.getPixel(406,370)>>>24)>100);
                        frame.recycle();
                    });
                }
                assertTrue("12 has more lit strokes than 17",lit[0]>lit[5]);
            } finally { activity.onActivity(owner -> rig[0].close()); }
        }
    }

    @Test public void flashAndEjectionLeaveTheCameraClear() throws Exception {
        try (var activity=ActivityScenario.launch(MainActivity.class)) {
            Blaster[] gun=new Blaster[1];
            android.view.TextureView[] texture=new android.view.TextureView[1];
            activity.onActivity(owner -> {
                var parent=new android.widget.FrameLayout(owner);
                gun[0]=new Blaster(owner.getResources());
                gun[0].mount(parent);
                texture[0]=(android.view.TextureView)parent.getChildAt(0);
                owner.setContentView(parent);
                gun[0].visible(true);
                gun[0].select(Game.Weapon.RIFLE);
            });
            try {
                Thread.sleep(320);
                for (int step=0;step<5;step++) {
                    double now=21+step*.25;
                    activity.onActivity(owner -> gun[0].draw(720,360,now,false,24));
                    Thread.sleep(240);
                }
                for (double dt:new double[]{0,.012,.068,.116,.198,.58}) {
                    activity.onActivity(owner -> {
                        if (dt==0) gun[0].animate(false,true,22);
                        if (dt==.116) gun[0].animate(false,true,22.1);
                        gun[0].draw(720,360,22+dt,false,dt<.1?23:22);
                    });
                    Thread.sleep(240);
                    activity.onActivity(owner -> {
                        Bitmap pixels=texture[0].getBitmap(960,480);
                        // The wood on the handguard also reflects orange light.
                        // Count fire in front of the band, then brass well to the
                        // right of the optic. A stale frame must fail either test.
                        int hot=0,brass=0;
                        for (int y=150;y<325;y++) for (int x=365;x<890;x++) {
                            int c=pixels.getPixel(x,y);
                            if ((c>>>24)>85 && ((c>>16)&255)>193 && ((c>>8)&255)>92) {
                                if (x<510) hot++;
                                if (x>=668) brass++;
                            }
                        }
                        if ("yes".equals(InstrumentationRegistry.getArguments().getString("render"))) {
                            try (var out=new FileOutputStream(new File(owner.getCacheDir(),"burst-"+Math.round(1000*dt)+".png"))) {
                                pixels.compress(Bitmap.CompressFormat.PNG,100,out);
                            } catch(IOException e) { throw new AssertionError(e); }
                        }
                        if (dt==.012 || dt==.116) assertTrue("no flash at "+dt+", pixels "+hot,hot>90);
                        if (dt==.068 || dt==.198) assertTrue("only the tracer should remain at "+dt,hot<25);
                        if (dt==.198) assertTrue("missing ejected brass, pixels "+brass,brass>40);
                        if (dt==.58) {
                            assertTrue("flash should have cleared, pixels "+hot,hot<5);
                            assertTrue("casings should have cleared, pixels "+brass,brass<5);
                        }
                        pixels.recycle();
                    });
                }
            } finally { activity.onActivity(owner -> gun[0].close()); }
        }
    }

    @Test public void magazineColours() {
        int[] bands={0,0,0,1,1,1,2,2,2,3,3,3,3,3,3,3,3,3};
        for (int n=0;n<bands.length;n++) assertEquals(bands[n],Game.Weapon.P17.ammoBand(n));
        assertEquals(2,Game.Weapon.M16.ammoBand(15));
        assertEquals(1,Game.Weapon.M16.ammoBand(9));
        assertEquals(0,Game.Weapon.M16.ammoBand(4));
        assertEquals(0,Game.Weapon.SHOTGUN.ammoBand(1));
        assertEquals(3,Game.Weapon.P12.ammoBand(7));
    }

    private static void touch(Hud hud,int action,long duration,float x,float y) {
        MotionEvent event=MotionEvent.obtain(500,500+duration,action,x,y,0);
        try { assertTrue(hud.dispatchTouchEvent(event)); }
        finally { event.recycle(); }
    }

    @Test public void lostTrackingDuringCountdownKeepsExitAndWarnings() {
        try (ActivityScenario<MainActivity> activity=ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(owner -> {
                Hud hud=new Hud(owner);
                owner.setContentView(hud);
                hud.practice=new Practice(owner,() -> null,hud.blaster);
                hud.show(Hud.Screen.PRACTICE);
                try {
                    render(hud,"tracking","×",true);
                    assertTrue(hud.practice.needsTracking());
                    hud.practice.round=new TrainingRound();
                    hud.practice.round.elapsed=-3;
                    owner.dark=true;
                    render(hud,"tracking-dark","×",true);
                    assertEquals(-3,hud.practice.round.elapsed,0);
                    boolean torch=false;
                    for (int i=0;i<hud.getChildCount();i++) {
                        View child=hud.getChildAt(i);
                        if (child.getVisibility()!=View.VISIBLE) continue;
                        String name=String.valueOf(child.getContentDescription());
                        assertFalse(name.equals("วางเป้า") || name.equals("ยิง"));
                        if (name.equals("เปิดไฟฉาย")) torch=true;
                    }
                    assertTrue(torch);
                    owner.dark=false;
                    hud.show(Hud.Screen.HOME);
                } catch (IOException e) { throw new AssertionError(e); }
            });
        }
    }

    @Test public void heldFireIsPacedAndReleasingDoesNotAddAShot() throws Exception {
        try (ActivityScenario<MainActivity> activity=ActivityScenario.launch(MainActivity.class)) {
            final Button[] fire={null};
            final var times=new java.util.concurrent.CopyOnWriteArrayList<Long>();
            activity.onActivity(owner -> {
                Hud hud=new Hud(owner);
                owner.setContentView(hud);
                hud.cameraReady=true;
                try {
                    hud.install(state("live"),Game.clock());
                    render(hud,"trigger","ยิง",true);
                } catch (IOException | JSONException e) { throw new AssertionError(e); }
                for (int i=0;i<hud.getChildCount();i++) {
                    if (hud.getChildAt(i) instanceof Button b && b.getText().toString().equals("ยิง")) {
                        fire[0]=b;
                        b.setOnClickListener(v -> times.add(android.os.SystemClock.uptimeMillis()));
                    }
                }
                assertNotNull(fire[0]);
                // Exercise the mounted PlayButton outside the continually redrawn
                // fake match so ActivityScenario's idle detection can't delay UP.
                hud.removeView(fire[0]);
                owner.setContentView(fire[0]);
            });
            Thread.sleep(300);
            final long[] down={0};
            for (var gun:new Game.Weapon[]{Game.Weapon.P17,Game.Weapon.SMG,Game.Weapon.SHOTGUN,Game.Weapon.GRENADE}) {
                times.clear();
                activity.onActivity(owner -> {
                    owner.weapon=gun;
                    down[0]=android.os.SystemClock.uptimeMillis();
                    press(fire[0],MotionEvent.ACTION_DOWN);
                });
                Thread.sleep(660);
                activity.onActivity(owner -> {
                    int n=times.size();
                    if(n>0) {
                        long delay=times.get(0)-down[0];
                        android.util.Log.i("PopbackCadence",gun+" first ms="+delay+" shots="+n);
                        assertTrue(gun+" first response "+delay+" ms",delay<=80);
                    }
                    press(fire[0],MotionEvent.ACTION_UP);
                    if(gun==Game.Weapon.GRENADE) assertEquals(0,n);
                    if(gun==Game.Weapon.SHOTGUN) assertEquals(1,n);
                    if(gun==Game.Weapon.P17) assertTrue("pistol "+n,n>=2 && n<=4);
                    if(gun==Game.Weapon.SMG) assertTrue("smg "+n,n>=5 && n<=9);
                    assertEquals("no final tap",n,times.size());
                    for(int j=1;j<n;j++)
                        assertTrue("no catch-up bursts",times.get(j)-times.get(j-1) >= gun.intervalMS()*.78);
                });
                int finalCount=times.size();
                Thread.sleep(255);
                assertEquals("no more shots after lifting finger",finalCount,times.size());
            }
            times.clear();
            activity.onActivity(owner -> {
                owner.weapon=Game.Weapon.SMG;
                press(fire[0],MotionEvent.ACTION_DOWN);
                fire[0].setEnabled(false);
                fire[0].setEnabled(true);
            });
            Thread.sleep(350);
            activity.onActivity(owner -> press(fire[0],MotionEvent.ACTION_CANCEL));
            assertTrue("cannot fire through interruption",times.isEmpty());
        }
    }

    private static void press(Button b,int action) {
        long now=android.os.SystemClock.uptimeMillis();
        MotionEvent event=MotionEvent.obtain(now-660,now,action,10,10,0);
        try { assertTrue(b.dispatchTouchEvent(event)); }
        finally { event.recycle(); }
    }

    @Test public void followFingerWithoutTriggering() {
        try (ActivityScenario<MainActivity> activity=ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(owner -> {
                Hud hud=new Hud(owner);
                owner.setContentView(hud);
                try {
                    hud.cameraReady=true;
                    hud.install(state("live"),Game.clock());
                    render(hud,"controls","ยิง",true);
                    int tested=0;
                    for (int i=0;i<hud.getChildCount();i++) {
                        if (!(hud.getChildAt(i) instanceof Button b)) continue;
                        String title=b.getText().toString();
                        if (!title.equals("ยิง") && !title.equals("เล็ง") && !title.equals("↻")) continue;
                        int[] taps={0};
                        b.setOnClickListener(v -> taps[0]++);
                        float x=b.getX()+b.getWidth()/2f,y=b.getY()+b.getHeight()/2f;
                        touch(hud,MotionEvent.ACTION_DOWN,0,x,y);
                        touch(hud,MotionEvent.ACTION_MOVE,460,x+30,y-210);
                        assertEquals(y-210,b.getY()+b.getHeight()/2f,.5f);
                        touch(hud,MotionEvent.ACTION_UP,610,x+45,y-260);
                        if (!title.equals("ยิง")) { x+=45; y-=260; }
                        assertEquals(y,b.getY()+b.getHeight()/2f,.5f);
                        assertEquals(x,b.getX()+b.getWidth()/2f,.5f);
                        touch(hud,MotionEvent.ACTION_DOWN,0,x,y);
                        touch(hud,MotionEvent.ACTION_MOVE,130,x+110,y+41);
                        touch(hud,MotionEvent.ACTION_CANCEL,170,x+110,y+41);
                        assertEquals(x,b.getX()+b.getWidth()/2f,.5f);
                        touch(hud,MotionEvent.ACTION_DOWN,0,x,y);
                        touch(hud,MotionEvent.ACTION_UP,530,x,y);
                        assertEquals("drag, cancellation and hold must not tap",0,taps[0]);
                        touch(hud,MotionEvent.ACTION_DOWN,0,x,y);
                        touch(hud,MotionEvent.ACTION_UP,80,x,y);
                        assertEquals("normal tap on moved button",1,taps[0]);
                        tested++;
                    }
                    assertEquals(3,tested);
                    render(hud,"moved","ยิง",true);
                    owner.dark=true;
                    render(hud,"dark","ยิง",true);
                    owner.dark=false;
                    // Stop the live redraw before ActivityScenario waits for idle.
                    hud.show(Hud.Screen.HOME);
                } catch (IOException | JSONException e) { throw new AssertionError(e); }
            });
        }
    }

    @Test public void screens() {
        try (ActivityScenario<MainActivity> activity = ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(owner -> {
                Hud hud = new Hud(owner);
                // Attach the test layout for TextView measurement and keep the bitmap independent of the camera.
                owner.setContentView(hud);
                try {
                    render(hud,"home","สแกนเข้าห้อง",true);
                    hud.show(Hud.Screen.SOLO);
                    render(hud,"solo","ฝึกยิงโดรน",true);
                    owner.weapon=Game.Weapon.MINI;
                    hud.refreshWeapon();
                    render(hud,"solo-mini","M134 MINIGUN  99 นัด  ›",true);
                    owner.weapon=Game.Weapon.P17;
                    hud.refreshWeapon();
                    hud.show(Hud.Screen.CREDITS);
                    render(hud,"credits","×",true);
                    hud.show(Hud.Screen.SCAN);
                    render(hud,"scan","×",true);
                    hud.install(state("lobby"),Game.clock());
                    render(hud,"pending","เปิดกล้อง…",false);
                    hud.cameraReady = true;
                    render(hud,"lobby","พร้อม",true);
                    hud.install(state("countdown"),Game.clock());
                    render(hud,"countdown","×",true);
                    hud.install(state("live"),Game.clock());
                    hud.sight = new Sight(Game.Zone.TORSO,new android.graphics.PointF(.5f,.23f),2f,true,false,Game.clock());
                    render(hud,"live","ยิง",true);
                    double failedAt=Game.clock()-.8;
                    hud.analysisFailed(failedAt);
                    assertFalse(hud.canFire());
                    assertFalse(hud.analysisUnavailable(failedAt+.3));
                    assertTrue(hud.analysisUnavailable(failedAt+.6));
                    assertSame(Sight.EMPTY,hud.sight);
                    render(hud,"analysis-retry","ยิง",false);
                    hud.analysisFailedAt=Double.NaN;
                    assertTrue(hud.canFire());
                    assertTrue(hud.canPause());
                    for (int i=0;i<hud.getChildCount();i++) {
                        View child=hud.getChildAt(i);
                        assertFalse("visible pause button",child.getVisibility()==View.VISIBLE &&
                                "พักเกม".equals(child.getContentDescription()));
                    }
                    Button aim = null;
                    for (int i=0;i<hud.getChildCount();i++)
                        if (hud.getChildAt(i) instanceof Button b && "เล็ง".contentEquals(b.getText())) aim=b;
                    assertNotNull(aim);
                    assertTrue(aim.performClick());
                    hud.sight = new Sight(Game.Zone.TORSO,new android.graphics.PointF(.55f,.35f),2f,true,false,Game.clock());
                    render(hud,"zoom","1.5×",true);
                    assertTrue(aim.performClick());
                    render(hud,"wide","เล็ง",true);
                    Referee referee = new Referee();
                    for (Game.Action action:new Game.Action[]{Game.Action.VERIFIED,Game.Action.READY,Game.Action.HELD}) {
                        double time = action == Game.Action.HELD ? 6 : 0;
                        referee.apply(true,action,Game.Zone.MISS,time);
                        referee.apply(false,action,Game.Zone.MISS,time);
                    }
                    hud.install(new Game(referee.snapshot(6)),Game.clock());
                    referee.apply(false,Game.Action.FIRE,Game.Zone.TORSO,6.01);
                    referee.apply(true,Game.Action.FIRE,Game.Zone.ARM,6.02);
                    referee.apply(false,Game.Action.FIRE,Game.Zone.LEG,6.24);
                    hud.install(new Game(referee.tick(6.40)),Game.clock());
                    hud.sight = new Sight(Game.Zone.TORSO,new android.graphics.PointF(.5f,.23f),2f,true,false,Game.clock());
                    render(hud,"hit","ยิง",true);
                    aim.performClick();
                    hud.install(new Game(referee.apply(true,Game.Action.PAUSE,Game.Zone.MISS,6.41)),Game.clock());
                    render(hud,"paused","เล่นต่อ",true);
                    assertFalse(hud.canPause());
                    assertEquals(View.GONE,aim.getVisibility());
                    hud.connection(true);
                    render(hud,"reconnecting","×",true);
                    hud.connection(false);
                    render(hud,"restored","เล่นต่อ",true);
                    hud.cameraReady = false;
                    render(hud,"camera-wait","เล่นต่อ",false);
                    hud.cameraReady = true;
                    hud.warmup.restart(7);
                    hud.install(new Game(referee.apply(false,Game.Action.RESUME,Game.Zone.MISS,7)),Game.clock());
                    render(hud,"acquiring","ยิง",false);
                    for (double at : new double[]{7.1,7.2,7.3})
                        hud.warmup.observe(new Sight(Game.Zone.MISS,null,1,false,false,at),at+.05);
                    render(hud,"waiting-for-peer","ยิง",false);
                    referee.apply(false,Game.Action.HELD,Game.Zone.MISS,7.4);
                    hud.install(new Game(referee.apply(true,Game.Action.HELD,Game.Zone.MISS,7.41)),Game.clock());
                    render(hud,"resumed","ยิง",true);
                    hud.install(state("finished"),Game.clock());
                    render(hud,"finished","เล่นอีก",true);
                    // The opt-in drill uses a separate sustained-lock check and
                    // must still be able to send its confirmed shot.
                    hud.warmup.restart(8);
                    hud.install(state("live",true),Game.clock());
                    assertTrue(hud.canFire());
                    hud.connection(true);
                    assertFalse(hud.canFire());
                    hud.connection(false);
                    hud.show(Hud.Screen.HOME);
                } catch (IOException | JSONException e) {
                    throw new AssertionError(e);
                }
            });
        }
    }
}
