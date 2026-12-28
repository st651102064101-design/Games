package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.opengl.Matrix;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import androidx.test.core.app.ActivityScenario;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import static org.junit.Assert.*;
import static org.junit.Assume.assumeTrue;

public class TrainingTest {
    @Test public void sharedRoomBodyAssociation() {
        var a = SharedBodyAssociation.Alignment.from(new SharedBodyAssociation.Position(0,0,0),new SharedBodyAssociation.Position(0,0,-1));
        var b = SharedBodyAssociation.Alignment.from(new SharedBodyAssociation.Position(4,0,7),new SharedBodyAssociation.Position(5,0,7));
        assertNotNull(a);
        assertNotNull(b);
        assertEquals(a.position(new SharedBodyAssociation.Position(1,1,-2)),b.position(new SharedBodyAssociation.Position(6,1,8)));
        var body = new SharedBodyAssociation.Position(1,1.45,2);
        var near = new SharedBodyAssociation.Position(1.12,1,2);
        var apart = new SharedBodyAssociation.Position(0,1,2);
        var other = new SharedBodyAssociation.Seat(3,new SharedBodyAssociation.Position(2,1,3),.1,true);
        var one = new SharedBodyAssociation.Seat(1,near,.1,true);
        assertEquals(1,SharedBodyAssociation.identify(body,.1,java.util.List.of(one,new SharedBodyAssociation.Seat(2,apart,.1,true),other)));
        assertEquals(2,SharedBodyAssociation.identify(body,.1,java.util.List.of(new SharedBodyAssociation.Seat(1,apart,.1,true),new SharedBodyAssociation.Seat(2,near,.1,true),other)));
        assertEquals(-1,SharedBodyAssociation.identify(body,.1,java.util.List.of(one,new SharedBodyAssociation.Seat(2,near,.1,true),other)));
        assertEquals(-1,SharedBodyAssociation.identify(body,.1,java.util.List.of(one,new SharedBodyAssociation.Seat(2,apart,.5,true),other)));
        assertEquals(-1,SharedBodyAssociation.identify(body,.1,java.util.List.of(one,new SharedBodyAssociation.Seat(2,apart,.1,false),other)));
    }

    @Test public void weaponFollowsScreenRoll() {
        var context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        var blaster=new Blaster(context.getResources());
        for (int i=0;i<14;i++) blaster.sampleBank(.5,.866,i*.05);
        assertTrue(blaster.bankAt(.65)<-.35f);
        for (int i=14;i<28;i++) blaster.sampleBank(-.5,.866,i*.05);
        assertTrue(blaster.bankAt(1.35)>.35f);
        for (int i=28;i<42;i++) blaster.sampleBank(.04,.1,i*.05);
        assertEquals(0,blaster.bankAt(2.05),.01f);
        assertEquals(0,blaster.bankAt(3),0);
    }

    @Test public void discreteSurroundSpeakers() {
        int[] angle={0,-30,30,-90,90,-150,150};
        int[] speaker={2,0,1,6,7,4,5};
        for(int i=0;i<angle.length;i++) {
            float[] gains=SurroundAudio.gains(angle[i],1);
            for(int channel=0;channel<8;channel++) {
                assertEquals(channel==speaker[i] ? 1 : 0,gains[channel],.0001f);
            }
        }
    }

    @Test public void directionalFlight() {
        assertTrue(MainActivity.channel(1,-90,false) > 10*MainActivity.channel(1,-90,true));
        assertTrue(MainActivity.channel(1,90,true) > 10*MainActivity.channel(1,90,false));
        assertTrue(MainActivity.channel(1,180,true) < MainActivity.channel(1,0,true));
        var mix = new DroneAudio.Mix();
        mix.set(0,2,2,false,0,false,1);
        float hover = mix.gain, idle = mix.rate;
        assertEquals(.146875f, hover, .00001f);
        assertEquals(mix.left(), mix.right(), .00001f);
        mix.set(0,-2,2,false,0,false,1);
        assertTrue(mix.gain > 0 && mix.gain < hover);
        mix.set(0,2,2,true,0,false,1);
        assertTrue(mix.gain > 0 && mix.gain < hover*.4f);
        mix.set(0,5,5,false,0,false,1);
        assertTrue(mix.gain < hover);
        mix.set(-1,1,1.414f,false,1,false,1);
        assertTrue(mix.gain > hover && mix.left() > 4*mix.right() && mix.rate > idle);
        mix.set(1,1,1.414f,false,0,true,1);
        assertTrue(mix.right() > 4*mix.left() && mix.rate < idle);
    }

    @Test public void flightSamplesAndLifecycle() throws Exception {
        var assets = InstrumentationRegistry.getInstrumentation().getTargetContext().getAssets();
        var loaded = new java.util.concurrent.CountDownLatch(5);
        var cues = new java.util.HashMap<String,Integer>();
        var pool = new android.media.SoundPool.Builder().setMaxStreams(4).build();
        try {
            pool.setOnLoadCompleteListener((bank,id,status) -> { if (status == 0) loaded.countDown(); });
            for (String key:new String[]{"liftoff","spindown","rotor0","rotor1","rotor2"}) {
                try (var file=assets.openFd("Sidearm/Sounds/"+key+".wav")) {
                    cues.put(key,pool.load(file,1));
                }
            }
            assertTrue(loaded.await(5, java.util.concurrent.TimeUnit.SECONDS));
            var audio = new DroneAudio(pool,cues);
            DroneAudio.Mix[] swarm = {new DroneAudio.Mix(),new DroneAudio.Mix(),new DroneAudio.Mix()};
            for (int i=0;i<3;i++) swarm[i].set(i-1,2,2.2f,false,0,false,i);
            audio.update(swarm,true,0);
            assertEquals(3,audio.activeRotors());
            audio.destroyed(1);
            assertEquals(2,audio.activeRotors());
            swarm[1].gain=0;
            audio.update(swarm,false,.04);
            assertEquals(2,audio.activeRotors());
            audio.stop();
            assertEquals(0,audio.activeRotors());
            audio.update(swarm,false,.08);
            assertEquals(2,audio.activeRotors());
            audio.stop();
        } finally {
            pool.release();
        }
    }

    @Test public void simulatedHour() {
        for(int n=0;n<20;n++) {
            var round=new TrainingRound(Game.Weapon.MINI);
            int shots=0;
            for(int f=0;f<TrainingRound.LENGTH*30;f++) {
                if(round.fire(-1)) shots++;
                assertTrue(round.ammo>=0 && round.ammo<=round.weapon.capacity);
                round.advance(1.0/30,true);
            }
            round.advance(.000001,true); // floating point accumulation
            assertTrue(shots>round.weapon.capacity && round.finished() && round.hp>0);
        }
    }

    @Test public void automaticOriginUsesCameraAndNoFloorHit() {
        float[] eye={1,2,3};
        assertNull(FloorView.origin(eye,new float[]{0,1,0}));
        assertArrayEquals(eye,FloorView.origin(eye,new float[]{0,0,1}),.0001f);
        assertArrayEquals(eye,FloorView.origin(eye,new float[]{-1,0,0}),.0001f);
    }

    @Test public void incomingAndBlastTiming() {
        CombatField effects=new CombatField();
        Bitmap image=Bitmap.createBitmap(720,360,Bitmap.Config.ARGB_8888);
        Canvas c=new Canvas(image);
        effects.record(Game.Weapon.MINI,1,true,true,new android.graphics.PointF(.25f,.5f),1);
        effects.draw(null,c,720,360,1.07,0,null);
        assertTrue((image.getPixel(270,180)>>>24)>0);
        for(boolean incoming:new boolean[]{true,false}) {
            effects.reset();
            effects.record(Game.Weapon.GRENADE,2,incoming,true,null,1);
            image.eraseColor(0);
            effects.draw(null,c,720,360,2.75,0,null);
            assertTrue((image.getPixel(360,180)>>>24)>0);
            image.eraseColor(0);
            effects.draw(null,c,720,360,3.6,0,null);
            assertEquals(0,image.getPixel(360,180));
        }
        image.recycle();
    }

    @Test public void impactWorldProjection() {
        float[] matrix=new float[16];
        Matrix.perspectiveM(matrix,0,52,2,.05f,50);
        var hit=new SurfaceMarks.Surface(new float[]{0,0,-1},new float[]{1,0,0},new float[]{0,1,0});
        var frame=new FloorView.Sample(1,true,new float[3],matrix,null,false,1,hit);
        var marks=new SurfaceMarks();
        marks.aim(frame,true,1,1);
        marks.confirm(false,Game.Weapon.P17,1);
        marks.aim(frame,false,1,1);
        marks.confirm(true,Game.Weapon.P17,1);
        assertEquals(0,marks.size());
        marks.aim(frame,true,1,1);
        marks.confirm(true,Game.Weapon.MGL,1);
        assertEquals(0,marks.size());
        marks.aim(frame,true,1,1);
        marks.confirm(true,Game.Weapon.P17,1);
        Bitmap image=Bitmap.createBitmap(720,360,Bitmap.Config.ARGB_8888);
        Canvas canvas=new Canvas(image);
        marks.draw(canvas,frame,720,360,1,1.1);
        assertEquals(0,image.getPixel(360,180));
        marks.draw(canvas,frame,720,360,1,1.23);
        assertTrue((image.getPixel(360,180)>>>24)>180);
        image.eraseColor(0);
        Matrix.translateM(matrix,0,.25f,0,0);
        marks.draw(canvas,frame,720,360,1,1.24);
        assertEquals(0,image.getPixel(360,180));
        assertTrue((image.getPixel(452,180)>>>24)>180);
        marks.draw(canvas,frame,720,360,1,30);
        assertEquals(0,marks.size());
        image.recycle();
    }

    @Test public void rules() {
        TrainingRound round = new TrainingRound();
        round.advance(2,false);
        assertEquals(0,round.attacking);
        assertTrue(round.fire(0));
        assertTrue(round.fire(0));
        assertEquals(-1,round.attacking);
        assertEquals(1,round.score);
        for (int i=0;i<15;i++) assertTrue(round.fire(-1));
        assertFalse(round.fire(-1));
        round.advance(2,false);
        assertEquals(17,round.ammo);
        assertEquals(1,round.attacking);
        round.advance(1.2,false);
        assertTrue(round.impact>0);
        round.fire(1);
        round.fire(1);
        round.advance(.7,false);
        assertEquals(480,round.hp);
        round.advance(2,false);
        round.advance(1.2,false);
        round.advance(.7,true);
        assertEquals(480,round.hp);
        round.advance(TrainingRound.LENGTH,false);
        assertTrue(round.finished());
        assertFalse(round.fire(0));
    }

    @Test public void wavesAndBoss() {
        TrainingRound r = new TrainingRound();
        for (int n=1;n<=TrainingRound.BOSS_WAVE;n++) {
            assertEquals(n,r.wave);
            assertEquals(r.boss() ? 1 : n+2,java.util.Arrays.stream(r.health).filter(hp -> hp>0).count());
            if (!r.boss()) {
                boolean left=false, right=false, front=false, rear=false;
                for (int i=0;i<n+2;i++) {
                    float[] point=new float[4];
                    r.offset(i,point);
                    left |= point[0]<0; right |= point[0]>0;
                    front |= point[2]<0; rear |= point[2]>0;
                }
                assertTrue(left && right && front && rear);
            }
            for(int i=0;i<r.health.length;i++) {
                int hits=(r.health[i]+24)/25;
                for(int j=0;j<hits;j++) {
                    r.advance(r.ammo == 0 ? r.weapon.reload + .01 : .05,true);
                    assertTrue(r.fire(i));
                }
            }
            if(!r.boss()) assertTrue(r.intermission());
            r.advance(1.35,true);
            r.advance(.05,true);
        }
        assertTrue(r.cleared() && r.finished());
        assertEquals(19,r.score);
    }

    @Test public void projectAndShoot() {
        try (ActivityScenario<MainActivity> activity = ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(owner -> {
                float[] matrix = new float[16];
                Matrix.perspectiveM(matrix,0,62,2,.05f,50);
                float[] camera = {0,0,0}, base = FloorView.origin(camera,new float[]{0,0,1});
                Practice game = new Practice(owner,() -> new FloorView.Sample(Game.clock(),true,camera,
                        matrix,base,true,Float.POSITIVE_INFINITY,null),new Blaster(owner.getResources()));
                Bitmap rendered = Bitmap.createBitmap(1440,720,Bitmap.Config.ARGB_8888);
                Canvas canvas = new Canvas(rendered);
                canvas.scale(2,2);
                owner.dark=true;
                game.draw(canvas,720,360,Game.clock());
                assertNull(game.round);
                owner.dark=false;
                game.draw(canvas,720,360,Game.clock());
                assertTrue(game.counting());
                assertFalse(game.canFire());
                game.round.heading=0;
                game.round.advance(5,false);
                game.draw(canvas,720,360,Game.clock());
                assertTrue(game.canFire());
                if ("yes".equals(InstrumentationRegistry.getArguments().getString("render"))) {
                    try (java.io.FileOutputStream stream = new java.io.FileOutputStream(
                            new java.io.File(owner.getCacheDir(),"practice.png"))) {
                        rendered.compress(Bitmap.CompressFormat.PNG,100,stream);
                    } catch (java.io.IOException e) { throw new AssertionError(e); }
                }
                game.draw(canvas,720,360,Game.clock());
                game.trigger(false);
                assertEquals(25,game.round.health[1]);
                game.zoom=1.5f;
                game.draw(canvas,720,360,Game.clock());
                game.trigger(false);
                assertEquals(1,game.round.score);
                assertEquals(15,game.round.ammo);
                game.round.advance(TrainingRound.LENGTH+1,false);
                assertFalse(game.playing());
                game.replay();
                assertTrue(game.preparing());
                assertNull(game.round);
                game.draw(canvas,720,360,Game.clock());
                assertTrue(game.counting());
                assertEquals(17,game.round.ammo);
                rendered.recycle();
            });
        }
    }

    // Run only on an ARCore device with camera permission. No photos or video are captured.
    @Test public void duelCamera() throws Exception {
        assumeTrue("yes".equals(InstrumentationRegistry.getArguments().getString("practiceCamera")));
        try (ActivityScenario<MainActivity> activity = ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(MainActivity::duelCamera);
            Thread.sleep(3700);
            activity.onActivity(owner -> {
                ViewGroup root=owner.findViewById(android.R.id.content);
                ViewGroup layout=(ViewGroup)root.getChildAt(0);
                if (layout.getChildAt(0) instanceof FloorView duel) {
                    assertNotNull(duel.latest);
                    assertTrue(duel.recentAnalysis());
                    android.util.Log.i("PopbackSpace","ARCore duel depth="+duel.depthEnabled());
                } else {
                    assertTrue(owner.fallbackActive());
                    android.util.Log.i("PopbackSpace","CameraX fallback");
                }
                owner.back();
            });
        }
    }

    @Test public void liveCamera() throws Exception {
        assumeTrue("yes".equals(InstrumentationRegistry.getArguments().getString("practiceCamera")));
        try (ActivityScenario<MainActivity> activity = ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(MainActivity::train);
            Thread.sleep(3500);
            activity.onActivity(owner -> {
                ViewGroup root = owner.findViewById(android.R.id.content);
                ViewGroup layout = (ViewGroup)root.getChildAt(0);
                assertTrue("AR session is active",layout.getChildAt(0) instanceof FloorView);
                FloorView floor = (FloorView)layout.getChildAt(0);
                assertNotNull("First camera frame",floor.latest);
                assertTrue("Recent camera frame",Game.clock()-floor.latest.at()<1);
                Hud hud = (Hud)layout.getChildAt(layout.getChildCount()-1);
                assertEquals(Hud.Screen.PRACTICE,hud.screen);
                boolean place=false;
                for (int i=0;i<hud.getChildCount();i++) {
                    View v=hud.getChildAt(i);
                    if (v instanceof Button b && b.getVisibility()==View.VISIBLE && b.getText().toString().equals("วางเป้า"))
                        place=true;
                }
                assertFalse("no manual placement",place);
                owner.back();
                assertEquals(Hud.Screen.HOME,hud.screen);
            });
        }
    }
}
