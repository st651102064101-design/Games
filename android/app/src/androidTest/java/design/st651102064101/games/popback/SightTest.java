package design.st651102064101.games.popback;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.PointF;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import java.io.File;
import java.util.List;
import static org.junit.Assert.*;

public class SightTest {
    @Test public void lowLightIgnoresBriefDipsAndClearsWhenBright() {
        Sight.LowLight light=new Sight.LowLight();
        assertFalse(light.sample(.10,1));
        assertFalse(light.sample(.10,1.4));
        assertFalse(light.sample(.24,1.5));
        assertFalse(light.sample(.11,1.6));
        assertTrue(light.sample(.11,2.16));
        assertTrue(light.sample(.18,2.2));
        assertFalse(light.sample(.24,2.3));
    }

    @Test public void walkingNeedsCadenceAndFreshSamples() {
        Sight.Gait gait=new Sight.Gait();
        for(int i=0;i<=40;i++) {
            double t=i*.05;
            gait.sample(i==6 || i==16?1.12:1,0,0,t,true);
            assertEquals(i>=16 && i<=32,gait.moving(t));
        }
        gait.sample(1.1,0,0,2.05,true);
        gait.sample(1,0,0,2.15,true);
        gait.sample(1.1,0,0,2.35,true);
        assertTrue(gait.moving(2.36));
        assertFalse(gait.moving(2.7));
        gait.sample(0,0,-1,2.4,true);
        assertFalse(gait.moving(2.4));
    }

    @Test public void tiltRequiresRaisedPhoneThenOneSteadyHold() {
        for (double sign:new double[]{-1,1}) {
            Sight.TiltPause tilt=new Sight.TiltPause();
            for (int i=0;i<=15;i++) assertFalse(tilt.sample(0,0,sign,i/20.,true));
            assertFalse(tilt.sample(1,0,0,.8,true));
            for (int i=17;i<=35;i++) assertFalse(tilt.sample(.475,0,.88*sign,i/20.,true));
            for (int i=36;i<=40;i++) assertFalse(tilt.sample(0,0,sign,i/20.,true));
            assertFalse(tilt.sample(1,0,0,2.1,true));
            for (int i=43;i<=48;i++) assertFalse(tilt.sample(0,0,sign,i/20.,true));
            assertFalse(tilt.sample(0,0,sign,2.51,false));
            for (int i=52;i<=66;i++) assertFalse(tilt.sample(0,0,sign,i/20.,true));
            assertFalse(tilt.sample(1,0,0,3.35,true));
            for (int i=68;i<=73;i++) assertFalse(tilt.sample(0,0,sign,i/20.,true));
            assertFalse(tilt.sample(0,0,sign,4.1,true));
            assertFalse(tilt.sample(1,0,0,4.2,true));
            for (int i=43;i<=47;i++) assertFalse(tilt.sample(0,0,sign,i/10.,true));
            assertTrue(tilt.sample(0,0,sign,4.8,true));
            for (int i=49;i<=61;i++) assertFalse(tilt.sample(0,0,sign,i/10.,true));
        }
    }

    @Test public void onlyTiltCanAutoResume() {
        for (double z:new double[]{-1,1}) {
            Sight.TiltPause tilt=new Sight.TiltPause();
            assertFalse(tilt.lift(1,0,0,0,true,true));
            assertFalse(tilt.lift(1,0,0,.05,true,true));
            for (int t:new int[]{1,3}) {
                assertFalse(tilt.sample(1,0,0,t,true));
                for (int i=1;i<=6;i++)
                    assertEquals(i==6,tilt.sample(0,0,z,t+i/10.,true));
                if (t==1) {
                    assertFalse(tilt.lift(1,0,0,1.65,true,true));
                    assertFalse(tilt.lift(1,0,0,1.65,true,true));
                    assertFalse(tilt.lift(1,0,0,2.1,true,true));
                    assertTrue(tilt.lift(1,0,0,2.15,true,true));
                    assertFalse(tilt.lift(1,0,0,2.2,true,true));
                } else {
                    assertFalse(tilt.lift(1,0,0,3.7,true,false));
                    assertFalse(tilt.lift(1,0,0,3.8,true,true));
                    assertFalse(tilt.lift(1,0,0,3.9,true,true));
                }
            }
        }
    }

    @Test public void incompleteDetectionsNearTheSightStayAmbiguous() {
        PointF[] partial={new PointF(.1f,.3f),new PointF(.2f,.6f),new PointF(.25f,.7f)};
        assertTrue(Sight.Detector.peripheral(partial));
        partial[1]=new PointF(.61f,.5f);
        assertFalse(Sight.Detector.peripheral(partial));
        partial[1]=null;
        assertFalse(Sight.Detector.peripheral(partial));
    }

    @Test public void hitZonesAndTracking() {
        PointF[] points = new PointF[33];
        points[0] = new PointF(.5f,.22f);
        points[11] = new PointF(.4f,.35f);
        points[12] = new PointF(.6f,.35f);
        points[13] = new PointF(.32f,.46f);
        points[15] = new PointF(.28f,.57f);
        points[23] = new PointF(.44f,.66f);
        points[24] = new PointF(.56f,.66f);
        points[25] = new PointF(.4f,.85f);
        Sight.Pose pose = new Sight.Pose(points,1.5f);
        assertEquals(Game.Zone.TORSO,pose.hit(.5f,.5f));
        assertEquals(Game.Zone.HEAD,pose.hit(.5f,.22f));
        assertEquals(Game.Zone.ARM,pose.hit(.36f,.4f));
        assertEquals(Game.Zone.LEG,pose.hit(.42f,.76f));
        assertEquals(Game.Zone.MISS,pose.hit(.8f,.8f));
        PointF[] partial = points.clone();
        partial[23] = null;
        assertEquals(Game.Zone.MISS,new Sight.Pose(partial,1.5f).hit(.5f,.5f));
        partial = points.clone();
        partial[0] = null;
        assertFalse(new Sight.Pose(partial,1.5f).valid());
        Sight.Candidate red = new Sight.Candidate(pose,new Sight.Clothing(new int[]{0xff0000}),true);
        Sight.Candidate blue = new Sight.Candidate(pose,new Sight.Clothing(new int[]{0x0000ff}),true);
        Sight tagged=Sight.freeAim(List.of(red),2);
        assertEquals(Game.Zone.TORSO,tagged.damageZone(2.1));
        assertEquals(Game.Zone.MISS,tagged.damageZone(2.3));
        assertEquals(0,tagged.color());
        assertEquals(1,Sight.freeAim(List.of(blue),2.1).color());
        assertTrue(Sight.freeAim(List.of(red,blue),2.1).crowded());
        Sight.ShotQueue shots=new Sight.ShotQueue();
        shots.tap(tagged,2.01,false);
        assertEquals(Game.Zone.MISS,shots.poll(Sight.freeAim(List.of(blue),2.1),true,2.11));
        shots.tap(tagged,2.01,true);
        assertEquals(Game.Zone.MISS,shots.poll(Sight.freeAim(List.of(blue),2.1),true,2.11));
        shots.tap(Sight.freeAim(List.of(blue),2.1),2.11,true);
        assertEquals(Game.Zone.TORSO,shots.poll(Sight.freeAim(List.of(blue),2.13),true,2.14));
        assertNull(Room.parse("https://example.org"));
        assertNull(Room.parse("popback/1/AAAA"));
    }

    @Test public void coverAndClothing() {
        PointF[] points = new PointF[33];
        points[0] = new PointF(.5f,.22f);
        points[11] = new PointF(.4f,.35f);
        points[12] = new PointF(.6f,.35f);
        points[23] = new PointF(.44f,.66f);
        points[24] = new PointF(.56f,.66f);
        Sight.Pose pose = new Sight.Pose(points,1.5f);
        Sight.Clothing yellow=new Sight.Clothing(new int[]{0xffdd00});
        assertEquals(2,yellow.color());
        assertEquals(3,new Sight.Clothing(new int[]{0x00ff00}).color());
        assertEquals(-1,new Sight.Clothing(new int[]{0x808080}).color());
        Sight.Candidate cover=new Sight.Candidate(pose,yellow,false);
        assertEquals(Game.Zone.MISS,Sight.freeAim(List.of(cover),1.1).damageZone(1.1));
        var mask = java.nio.FloatBuffer.allocate(25);
        mask.put(12,1f);
        assertFalse(Sight.Detector.coversCenter(mask,5,5));
        for (int i=0;i<25;i++) mask.put(i,1f);
        assertTrue(Sight.Detector.coversCenter(mask,5,5));
        mask.put(12,0);
        assertFalse(Sight.Detector.coversCenter(mask,5,5));
    }

    @Test public void flatAndLostTarget() {
        Sight.Grip grip = new Sight.Grip();
        assertFalse(grip.held(1));
        for (double at : new double[]{1,1.05,1.10}) grip.sample(1,0,0,at);
        assertTrue(grip.held(1.12));
        assertFalse(grip.held(1.4));
        grip.sample(0,0,1,1.15);
        assertFalse(grip.held(1.16));
        Sight.ShotQueue queue = new Sight.ShotQueue();
        Sight before = body(2,Game.Zone.TORSO);
        queue.tap(before,2.03,false);
        assertNull(queue.poll(before,true,2.05));
        Sight after = new Sight(Game.Zone.MISS,null,1,true,false,2.06);
        assertEquals(Game.Zone.MISS, queue.poll(after,true,2.1));
        queue.tap(body(2.1,Game.Zone.TORSO),2.12,false);
        queue.tap(body(2.1,Game.Zone.HEAD),2.13,false);
        Sight next = body(2.16,Game.Zone.TORSO);
        assertEquals(Game.Zone.TORSO,queue.poll(next,true,2.17));
        assertEquals(Game.Zone.TORSO,queue.poll(next,true,2.17));
        queue.tap(next,2.18,false);
        assertEquals(Game.Zone.MISS,queue.poll(next,true,2.68));
    }

    private Sight body(double at,Game.Zone zone) {
        return new Sight(zone,new PointF(.5f,.3f),1.5f,true,false,at,new PointF(.5f,.4f),.1f);
    }

    @Test public void slowInferenceUsesExposureTime() {
        Sight.ShotQueue queue = new Sight.ShotQueue();
        Sight before=body(9.96,Game.Zone.TORSO);
        Sight frame=body(10.20,Game.Zone.TORSO);
        queue.tap(before,10,false);
        assertNull(queue.poll(Sight.EMPTY,true,10.35));
        assertEquals(Game.Zone.TORSO,queue.poll(frame,true,10.38));
        queue.tap(body(9.9,Game.Zone.TORSO),9.93,false);
        assertEquals(Game.Zone.MISS,queue.poll(frame,true,10.38));
        queue.tap(before,10,false);
        assertEquals(Game.Zone.MISS,queue.poll(frame,true,10.46));
        queue.tap(before,10,false);
        assertEquals(Game.Zone.MISS,queue.poll(frame.miss(),true,10.38));
        queue.tap(before,10,false);
        assertEquals(Game.Zone.MISS,queue.poll(frame,false,10.38));
        queue.tap(before,10,false);
        queue.clear();
        assertNull(queue.poll(frame,true,10.38));
        queue.tap(Sight.EMPTY,10,false);
        assertNull(queue.poll(before,true,10.1));
        assertEquals(Game.Zone.TORSO,queue.poll(frame,true,10.38));
        queue.tap(before,10,false);
        assertNull(queue.poll(before.miss(),true,10.1)); // same exposure cannot replace the original
        assertNull(queue.poll(body(9.98,Game.Zone.MISS),true,10.12));
        assertEquals(Game.Zone.MISS,queue.poll(frame,true,10.38));
    }

    @Test public void rejectOtherPeopleAndAvoidUpgradingBoundaryDamage() {
        Sight.ShotQueue q=new Sight.ShotQueue();
        Sight before=body(5,Game.Zone.TORSO);
        Sight arm=body(5.10,Game.Zone.ARM);
        q.tap(before,5.05,false);
        assertEquals(Game.Zone.ARM,q.poll(arm,true,5.16));
        q.tap(body(5,Game.Zone.HEAD),5.05,false);
        assertEquals(Game.Zone.MISS,q.poll(arm,true,5.16));
        for(Sight bad:new Sight[]{
            new Sight(Game.Zone.TORSO,arm.label(),1.5f,true,false,5.10,new PointF(.7f,.3f),.1f),
            new Sight(Game.Zone.TORSO,arm.label(),1.5f,true,false,5.10,arm.shoulder(),.22f),
            new Sight(Game.Zone.TORSO,arm.label(),1.5f,true,true,5.10,arm.shoulder(),.1f),
            arm.miss()}) {
            q.tap(before,5.05,false);
            assertEquals(Game.Zone.MISS,q.poll(bad,true,5.16));
        }
    }

    @Test public void resumeNeedsNewExposuresAndRoom() {
        assertEquals(1,Lens.sampleStep(480,320));
        assertEquals(2,Lens.sampleStep(640,480));
        assertEquals(3,Lens.sampleStep(720,1280));
        Sight.Warmup gate=new Sight.Warmup();
        gate.restart(5);
        gate.observe(new Sight(Game.Zone.TORSO,new PointF(.5f,.3f),1.5f,true,false,4.99),5.03);
        gate.observe(new Sight(Game.Zone.MISS,null,1,false,false,5.01),5.33);
        for (double at : new double[]{5.15,5.15,5.3})
            gate.observe(new Sight(Game.Zone.MISS,null,1,false,false,at),at+.1);
        gate.activated();
        assertTrue(gate.waiting() && gate.blocksFire());
        gate.observe(new Sight(Game.Zone.MISS,null,1,false,false,5.45),5.55);
        assertFalse(gate.waiting());
        assertTrue(gate.blocksFire());
        gate.activated();
        assertFalse(gate.blocksFire());
        gate.restart(7);
        assertTrue(gate.waiting() && gate.blocksFire());
    }

    @Test public void space() throws Exception {
        RoomSpace space=new RoomSpace();
        var peer=new RoomSpace.Point(0,0,0,300,0,175);
        var fields=new org.json.JSONObject(peer.packet()).getJSONObject("position").getJSONObject("_0");
        assertEquals(6,fields.length());
        assertEquals(peer,RoomSpace.Point.parse(fields));
        assertFalse(new RoomSpace.Point(0,0,0,-1,0,20).valid());
        space.receive(peer,1);
        Sight s=new Sight(Game.Zone.TORSO,new PointF(.5f,.2f),2,true,false,1,new PointF(.5f,.4f),.1f);
        var scene=new RoomSpace.Frame(1,1,2,0,.75,0,3,3,true);
        var r=space.check(s,scene,1);
        assertEquals(Game.Zone.TORSO,r.sight().zone());
        assertEquals(300,r.publish().range());
        assertEquals(0,r.publish().z());
        for(int angle:new int[]{0,90,-90,180}) {
            space.check(s,new RoomSpace.Frame(1,1,2,Math.toRadians(angle),.75,0,3,3,true),1.01);
            assertEquals(0,RoomSpace.degrees(Math.toRadians(space.bearing(1.02)+angle)),.001);
            assertTrue(Double.isNaN(space.bearing(1.5)));
        }
        assertEquals(Game.Zone.MISS,space.check(s,new RoomSpace.Frame(1,1,2,0,.75,0,1,3,true),1.12).sight().zone());
        assertEquals(Game.Zone.MISS,space.check(s,new RoomSpace.Frame(1,1,2,1,.75,0,0,3,true),1.22).sight().zone());
        var moved=space.check(s,new RoomSpace.Frame(1,1,1.25,0,.75,0,0,0,true),1.4);
        assertEquals(75,moved.publish().z());
        assertEquals(Game.Zone.TORSO,moved.sight().zone());
        var lost=space.check(s,new RoomSpace.Frame(1,1,2,0,.75,0,0,0,false),1.41);
        assertNull(lost.publish());
        assertEquals(Game.Zone.MISS,lost.sight().zone());
        space.receive(new RoomSpace.Point(0,0,0,300,0,10),1.42);
        assertEquals(Game.Zone.MISS,space.check(s,scene,1.43).sight().zone());
        space.receive(new RoomSpace.Point(0,0,0,300,0,-1),1.44);
        assertEquals(Game.Zone.TORSO,space.check(s,scene,1.45).sight().zone());
        space.receive(new RoomSpace.Point(0,0,0,1200,0,-1),1.46);
        assertEquals(Game.Zone.TORSO,space.check(s,scene,1.47).sight().zone());
        assertEquals(Game.Zone.MISS,space.check(s,new RoomSpace.Frame(1,1,2,0,.75,0,3,0,true),1.48).sight().zone());
        var current=new Sight(Game.Zone.TORSO,s.label(),2,true,false,2.2,s.shoulder(),.1f);
        var stale=space.check(current,scene,2.2);
        assertEquals(Game.Zone.MISS,stale.sight().zone());
        assertNotNull(stale.publish());
        space.receive(peer,2.21);
        assertEquals(Game.Zone.TORSO,space.check(current,scene,2.22).sight().zone());
    }

    @Test public void fullBodyAcrossDistances() {
        Context context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        File sample=new File(context.getCacheDir(),"test-pose.jpg");
        org.junit.Assume.assumeTrue(sample.isFile());
        Bitmap pose=BitmapFactory.decodeFile(sample.getPath());
        try (Sight.Detector detector=new Sight.Detector(context)) {
            double time=Game.clock();
            for (int width : new int[]{320,480}) {
                int height=width*3/4;
                for (float fraction : new float[]{1f,.80f,.65f,.55f,.46f,.4f,.35f,.3f,.25f,.22f}) {
                    float h=height*fraction/2, w=h*pose.getWidth()/pose.getHeight();
                    Bitmap view=Bitmap.createBitmap(width,height,Bitmap.Config.ARGB_8888);
                    view.eraseColor(0xff666666);
                    new android.graphics.Canvas(view).drawBitmap(pose,null,new android.graphics.RectF(
                            width/2f-w,height/2f-h,width/2f+w,height/2f+h),new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG));
                    Sight first=detector.detect(view.copy(Bitmap.Config.ARGB_8888,false),time+=.10,false);
                    Sight next=detector.detect(view,time+=.10,false);
                    Sight.ShotQueue queue=new Sight.ShotQueue();
                    queue.tap(first,time-.04,false);
                    Game.Zone hit=queue.poll(next,true,time+.08);
                    if (fraction>=.3f) assertEquals(width+"px / "+fraction,Game.Zone.TORSO,hit);
                    if (fraction<.24f) assertEquals(Game.Zone.MISS,hit);
                }
            }
        } finally { pose.recycle(); }
    }

    // Shared by the local referee and the encrypted two-client replay.
    static Game.Zone classify(Sight.Detector detector,File source,double time) {
        Bitmap original=BitmapFactory.decodeFile(source.getPath());
        assertNotNull(original);
        Bitmap frame=Bitmap.createScaledBitmap(original,480,480*original.getHeight()/original.getWidth(),true);
        if (original!=frame) original.recycle();
        Bitmap before=frame.copy(Bitmap.Config.ARGB_8888,false);
        try {
            Sight.ShotQueue shots=new Sight.ShotQueue();
            shots.tap(detector.detect(before,time,false),time+.06,false);
            return shots.poll(detector.detect(frame,time+.1,false),true,time+.16);
        } finally {
            before.recycle();
            frame.recycle();
        }
    }

    @Test public void thousandDeskPairs() {
        org.junit.Assume.assumeTrue("yes".equals(InstrumentationRegistry.getArguments().getString("stressTable")));
        Context context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        File source=new File(context.getCacheDir(),"test-table.jpg");
        Bitmap desk=BitmapFactory.decodeFile(source.getPath());
        assertNotNull(desk);
        android.graphics.Paint paint=new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG);
        try(Sight.Detector detector=new Sight.Detector(context)) {
            Sight previous=Sight.EMPTY;
            Sight.ShotQueue queue=new Sight.ShotQueue();
            for(int i=0;i<=1000;i++) {
                Bitmap view=Bitmap.createBitmap(480,360,Bitmap.Config.ARGB_8888);
                try {
                    float scale=1.4f+i%37/50f;
                    float left=240-240*scale+(i%41-20)*3.5f;
                    float top=180-360*scale*(.40f+i%29/145f);
                    new android.graphics.Canvas(view).drawBitmap(desk,null,
                            new android.graphics.RectF(left,top,left+480*scale,top+360*scale),paint);
                    double time=50+i*.10;
                    Sight next=detector.detect(view,time,false);
                    assertEquals(time,next.capturedAt(),.00001);
                    if(i>0) {
                        queue.tap(previous,time-.05,false);
                        assertEquals("Desk pair "+i,Game.Zone.MISS,queue.poll(next,true,time+.04));
                    }
                    previous=next;
                } finally { if(!view.isRecycled()) view.recycle(); }
            }
        } finally { desk.recycle(); }
    }

    @Test public void deskAndPersonThroughReferee() throws Exception {
        Context context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        File desk=new File(context.getCacheDir(),"test-table.jpg");
        File person=new File(context.getCacheDir(),"test-pose.jpg");
        org.junit.Assume.assumeTrue(desk.isFile() && person.isFile());
        Referee room=new Referee();
        room.apply(true,Game.Action.READY,Game.Zone.MISS,0);
        room.apply(false,Game.Action.READY,Game.Zone.MISS,0);
        room.tick(5);
        int[] health={500,475,475,450,450};
        try (Sight.Detector detector=new Sight.Detector(context)) {
            for(int i=0;i<health.length;i++) {
                double time=6+i*.45;
                room.apply(true,Game.Action.HELD,Game.Zone.MISS,time);
                room.apply(false,Game.Action.HELD,Game.Zone.MISS,time);
                File source=i%2==0 ? desk:person;
                Game.Zone zone=classify(detector,source,time);
                assertEquals(i%2==0 ? Game.Zone.MISS:Game.Zone.TORSO,zone);
                room.apply(false,Game.Action.FIRE,zone,time+.16);
                room.tick(time+.33);
                var state=room.snapshot(time+.34);
                Game host=new Game(state,true),guest=new Game(state,false);
                assertEquals(health[i],host.me.hp());
                assertEquals(health[i],guest.friend.hp());
                assertEquals(16-i,guest.me.ammo());
                assertEquals(guest.me.ammo(),host.friend.ammo());
            }
        }
        assertArrayEquals(new int[]{25,25},new Game(room.snapshot(9),false).hits);
    }

    @Test public void offlineDetector() {
        Context context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        try (Sight.Detector detector = new Sight.Detector(context)) {
            Bitmap empty = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888);
            empty.eraseColor(0xff888888);
            Sight none = detector.detect(empty, Game.clock(),false);
            assertFalse(none.verified() || none.crowded());
            File sample = new File(context.getCacheDir(), "test-pose.jpg");
            if (sample.isFile()) {
                Bitmap pose = BitmapFactory.decodeFile(sample.getPath());
                double time=Game.clock();
                assertTrue(detector.detect(pose.copy(Bitmap.Config.ARGB_8888,false),time,false).verified());
                for (boolean drill:new boolean[]{false,true}) {
                    Sight torso=Sight.EMPTY;
                    for(int i=0;i<7;i++) {
                        time+=.13;
                        torso=detector.detect(pose.copy(Bitmap.Config.ARGB_8888,false),time,drill);
                        assertTrue(torso.verified());
                    }
                    assertTrue(torso.verified());
                    assertEquals("Expected torso without enrollment",Game.Zone.TORSO,torso.zone());
                }
                pose.recycle();
            }
        }
    }

    @Test public void upperBodyNeedsShouldersAndContinuousMask() {
        PointF[] points=new PointF[33];
        points[0]=new PointF(.5f,.22f);
        points[11]=new PointF(.4f,.35f);
        points[12]=new PointF(.6f,.35f);
        points[13]=new PointF(.32f,.46f);
        Sight.Pose chest=new Sight.Pose(points,1.5f);
        assertFalse(chest.valid());
        assertEquals(Game.Zone.MISS,chest.hit(.5f,.5f));
        assertTrue(chest.chestAtCenter());
        int w=121,h=91;
        float[] raw=new float[w*h];
        var mask=java.nio.FloatBuffer.wrap(raw);
        java.util.Arrays.fill(raw,1);
        assertTrue(Sight.Detector.coversChest(mask,w,h,chest));
        raw[h/2*w+w/2]=0;
        assertFalse(Sight.Detector.coversChest(mask,w,h,chest));
        raw[h/2*w+w/2]=.72f;
        assertFalse(Sight.Detector.coversChest(mask,w,h,chest));
        raw[h/2*w+w/2]=1;
        java.util.Arrays.fill(raw,0,w*39,0);
        assertFalse(Sight.Detector.coversChest(mask,w,h,chest));
        assertFalse(Sight.Detector.coversChest(mask,0,0,chest));
        assertFalse(Sight.Detector.coversChest(mask,w*2,h,chest));
        points[0]=null;
        assertFalse(new Sight.Pose(points,1.5f).chestAtCenter());
        points[14]=new PointF(.68f,.46f);
        assertTrue(new Sight.Pose(points,1.5f).chestAtCenter());
        points[23]=new PointF(.45f,.47f);
        assertFalse(new Sight.Pose(points,1.5f).chestAtCenter());
        points[23]=null;
        points[11]=new PointF(.22f,.35f);
        points[12]=new PointF(.42f,.35f);
        assertFalse(new Sight.Pose(points,1.5f).chestAtCenter());
        points[11]=new PointF(.4f,.08f);
        points[12]=new PointF(.6f,.08f);
        assertFalse(new Sight.Pose(points,1.5f).chestAtCenter());
    }

    // Use the same normalized aim points as Tests/VisionCheck.swift. The
    // crop is generated locally, with no camera or external model service.
    @Test public void closeAndObstructedTorso() {
        Context context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        File table=new File(context.getCacheDir(),"test-table.jpg");
        File sample=new File(context.getCacheDir(),"test-pose.jpg");
        org.junit.Assume.assumeTrue(table.isFile() && sample.isFile());
        Bitmap player=BitmapFactory.decodeFile(sample.getPath());
        Bitmap desk=BitmapFactory.decodeFile(table.getPath());
        final int w=480,h=360;
        android.graphics.Paint paint=new android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG);
        try (Sight.Detector detector=new Sight.Detector(context)) {
            double time=Game.clock();
            int centered=0,close=0;
            for(String scene:new String[]{"chest","off","desk","cover"}) {
                for(float scale:new float[]{.5f,1f,1.6f,2.5f,3f,3.5f,4.5f,5.5f}) {
                    Bitmap source=scene.equals("desk") ? desk:player;
                    float width=source.getWidth()*(scale*h/source.getHeight());
                    float left=w*.5f-width*(scene.equals("off") ? .62f:.5f);
                    float top=h*.5f-h*scale*switch (scene) {
                        case "desk" -> .5f;
                        case "off" -> .57f;
                        case "cover" -> .56f;
                        default -> .555f;
                    };
                    Bitmap view=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
                    try {
                        view.eraseColor(0xff666666);
                        android.graphics.Canvas canvas=new android.graphics.Canvas(view);
                        canvas.drawBitmap(source,null,new android.graphics.RectF(left,top,left+width,top+h*scale),paint);
                        if(scene.equals("cover")) {
                            canvas.clipRect(0,h*.44f,w,h);
                            canvas.drawBitmap(desk,null,new android.graphics.RectF(0,0,w,h),paint);
                        }
                        Sight a=detector.detect(view.copy(Bitmap.Config.ARGB_8888,false),time+=.1,false);
                        Sight b=detector.detect(view,time+=.1,false);
                        Sight.ShotQueue q=new Sight.ShotQueue();
                        q.tap(a,time-.05,false);
                        Game.Zone actual=q.poll(b,true,time+.075);
                        if (!scene.equals("chest")) assertEquals(scene+" "+scale,Game.Zone.MISS,actual);
                        else {
                            assertTrue(actual==Game.Zone.TORSO || actual==Game.Zone.MISS);
                            if (actual==Game.Zone.TORSO) {
                                centered++;
                                if (scale>=2.5f) close++;
                            }
                        }
                    } finally { if(!view.isRecycled()) view.recycle(); }
                }
            }
            assertTrue("Centered player missed during scale changes: "+centered,centered==8);
            assertTrue("Missing close torso: "+close,close==5);
            android.util.Log.i("PopbackCheck","Torso "+centered+"/8, close "+close+", 24 clear misses");
        } finally {player.recycle();desk.recycle();}
    }

    @Test public void noCarryoverBetweenPlayerAndTable() throws Exception {
        Context context=InstrumentationRegistry.getInstrumentation().getTargetContext();
        File desk=new File(context.getCacheDir(),"test-table.jpg");
        File person=new File(context.getCacheDir(),"test-pose.jpg");
        org.junit.Assume.assumeTrue(desk.isFile() && person.isFile());
        var room=new Referee();
        for (boolean side:new boolean[]{true,false}) {
            room.equip(side,Game.Weapon.MINI.ordinal(),0);
            room.apply(side,Game.Action.READY,Game.Zone.MISS,0);
        }
        room.tick(5);
        Bitmap[] frames={BitmapFactory.decodeFile(desk.getPath()),BitmapFactory.decodeFile(person.getPath())};
        try (Sight.Detector detector=new Sight.Detector(context)) {
            int[][] pairs={{0,0},{1,1},{1,0},{0,1},{0,0},{1,1},{0,0}};
            int hp=500;
            for (int i=0;i<pairs.length;i++) {
                double time=6+i*.45;
                var q=new Sight.ShotQueue();
                Sight a=detector.detect(frames[pairs[i][0]].copy(Bitmap.Config.ARGB_8888,false),time,false);
                q.tap(a,time+.06,false);
                Sight b=detector.detect(frames[pairs[i][1]].copy(Bitmap.Config.ARGB_8888,false),time+.1,false);
                Game.Zone zone=q.poll(b,true,time+.16);
                boolean both=pairs[i][0]==1 && pairs[i][1]==1;
                assertEquals("pair "+i,both ? Game.Zone.TORSO:Game.Zone.MISS,zone);
                if(both) hp-=19;
                for(boolean side:new boolean[]{true,false}) room.apply(side,Game.Action.HELD,Game.Zone.MISS,time);
                for(boolean side:new boolean[]{true,false}) room.apply(side,Game.Action.FIRE,zone,time+.16);
                room.tick(time+.36);
                var state=room.snapshot(time+.37);
                for(boolean side:new boolean[]{true,false}) {
                    var view=new Game(state,side);
                    assertEquals(hp,view.me.hp());
                    assertEquals(98-i,view.me.ammo());
                }
            }
        } finally { for(Bitmap frame:frames) frame.recycle(); }
    }
}
