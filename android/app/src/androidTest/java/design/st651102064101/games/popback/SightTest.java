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
        Sight.Tracker tracker = new Sight.Tracker();
        Sight.Candidate red = new Sight.Candidate(pose,new Sight.Clothing(new int[]{0xff0000},null),true);
        Sight.Candidate blue = new Sight.Candidate(pose,new Sight.Clothing(new int[]{0x0000ff},null),true);
        assertFalse(tracker.sample(List.of(red),false,1).verified());
        assertFalse(tracker.sample(List.of(red,blue),true,1).verified());
        for (double n:new double[]{1.4,1.56,1.72})
            assertFalse(tracker.sample(List.of(red),true,n).verified());
        Sight tagged = tracker.sample(List.of(red),true,2);
        assertEquals(Game.Zone.TORSO,tagged.damageZone(2.1));
        assertEquals(Game.Zone.MISS,tagged.damageZone(2.3));
        assertFalse(tracker.sample(List.of(blue),false,2.1).fresh(2.1));
        assertFalse(tracker.sample(List.of(blue,red),false,2.2).fresh(2.2));
        for (int i=0;i<4;i++) assertFalse(tracker.sample(List.of(red),false,5).fresh(5));
        tracker.resume(6);
        for (int i=1;i<=3;i++) assertEquals(i==3, tracker.sample(List.of(red),false,6.1).fresh(6.1));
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
        Sight.Tracker tracker = new Sight.Tracker();
        int[] stripe = {0,0xffffff}, blue = {0xff};
        Sight.Clothing uniform = new Sight.Clothing(stripe,blue);
        Sight.Candidate tag = new Sight.Candidate(pose,uniform,true);
        for (double n:new double[]{.4,.56,.72})
            assertFalse(tracker.sample(List.of(tag),true,n).verified());
        assertEquals(Game.Zone.TORSO, tracker.sample(List.of(tag),true,1).zone());
        Sight.Candidate cover = new Sight.Candidate(pose,uniform,false);
        Sight behind = tracker.sample(List.of(cover),false,1.1);
        assertTrue(behind.verified());
        assertEquals(Game.Zone.MISS,behind.damageZone(1.1));
        for (Sight.Clothing clothes:List.of(new Sight.Clothing(new int[]{0x808080},blue),
                new Sight.Clothing(stripe,new int[]{0xff0000}))) {
            Sight.Candidate passer = new Sight.Candidate(pose,clothes,true);
            for (int i=1;i<=3;i++)
                assertEquals(Game.Zone.MISS,tracker.sample(List.of(passer),false,1.1+.1*i).zone());
        }
        tracker.resume(2);
        for (int i=1;i<=3;i++)
            assertEquals(i==3,tracker.sample(List.of(tag),false,2+i*.1).fresh(2+i*.1));
        Sight.Candidate cropped = new Sight.Candidate(pose,new Sight.Clothing(stripe,null),true);
        assertEquals(Game.Zone.TORSO,tracker.sample(List.of(cropped),false,2.4).zone());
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
        Sight before = new Sight(Game.Zone.TORSO,new PointF(.5f,.3f),1.5f,true,false,2);
        queue.tap(Game.Zone.TORSO,2.03);
        assertNull(queue.poll(before,true,2.05));
        Sight after = new Sight(Game.Zone.MISS,null,1,true,false,2.06);
        assertEquals(Game.Zone.MISS, queue.poll(after,true,2.1));
        queue.tap(Game.Zone.TORSO,2.12);
        queue.tap(Game.Zone.HEAD,2.13);
        Sight next = new Sight(Game.Zone.TORSO,before.label(),1.5f,true,false,2.16);
        assertEquals(Game.Zone.TORSO,queue.poll(next,true,2.17));
        assertEquals(Game.Zone.MISS,queue.poll(next,true,2.17));
        queue.tap(Game.Zone.TORSO,2.18);
        assertEquals(Game.Zone.MISS,queue.poll(next,true,2.68));
    }

    @Test public void slowInferenceUsesExposureTime() {
        Sight.ShotQueue queue = new Sight.ShotQueue();
        Sight frame = new Sight(Game.Zone.TORSO,new PointF(.5f,.3f),1.5f,true,false,10.20);
        queue.tap(Game.Zone.TORSO,10);
        assertNull(queue.poll(Sight.EMPTY,true,10.35));
        assertEquals(Game.Zone.TORSO,queue.poll(frame,true,10.38));
        queue.tap(Game.Zone.TORSO,9.93); // exposure too far after the tap
        assertEquals(Game.Zone.MISS,queue.poll(frame,true,10.38));
        queue.tap(Game.Zone.TORSO,10);
        assertEquals(Game.Zone.MISS,queue.poll(frame,true,10.46)); // stale result
        queue.tap(Game.Zone.TORSO,10);
        assertEquals(Game.Zone.MISS,queue.poll(frame.miss(),true,10.38));
        queue.tap(Game.Zone.TORSO,10);
        assertEquals(Game.Zone.MISS,queue.poll(frame,false,10.38));
        queue.tap(Game.Zone.TORSO,10);
        queue.clear();
        assertNull(queue.poll(frame,true,10.38));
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
    }

    @Test public void offlineDetector() {
        Context context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        try (Sight.Detector detector = new Sight.Detector(context)) {
            Bitmap empty = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888);
            empty.eraseColor(0xff888888);
            Sight none = detector.detect(empty, Game.clock(),true,false);
            assertFalse(none.verified() || none.crowded());
            File sample = new File(context.getCacheDir(), "test-pose.jpg");
            if (sample.isFile()) {
                Bitmap pose = BitmapFactory.decodeFile(sample.getPath());
                double time=Game.clock();
                assertFalse(detector.detect(pose.copy(Bitmap.Config.ARGB_8888,false),time,false,false).verified());
                for (boolean drill:new boolean[]{false,true}) {
                    detector.reset();
                    Sight torso=Sight.EMPTY;
                    for(int i=0;i<7;i++) {
                        time+=.13;
                        torso=detector.detect(pose.copy(Bitmap.Config.ARGB_8888,false),time,true,drill);
                        if(i<3) assertFalse(torso.verified());
                    }
                    assertTrue(torso.verified());
                    assertEquals("Expected an enrolled torso without QR",Game.Zone.TORSO,torso.zone());
                }
                pose.recycle();
            }
        }
    }
}
