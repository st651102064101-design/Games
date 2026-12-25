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
        assertFalse(tracker.sample(List.of(red),null,1).verified());
        assertFalse(tracker.sample(List.of(red,blue),pose.shoulder,1).verified());
        Sight tagged = tracker.sample(List.of(red),pose.shoulder,2);
        assertEquals(Game.Zone.TORSO,tagged.damageZone(2.1));
        assertEquals(Game.Zone.MISS,tagged.damageZone(2.3));
        assertFalse(tracker.sample(List.of(blue),null,2.1).fresh(2.1));
        assertFalse(tracker.sample(List.of(blue,red),null,2.2).fresh(2.2));
        for (int i=0;i<4;i++) assertFalse(tracker.sample(List.of(red),null,5).fresh(5));
        tracker.resume(6);
        for (int i=1;i<=3;i++) assertEquals(i==3, tracker.sample(List.of(red),null,6.1).fresh(6.1));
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
        assertEquals(Game.Zone.TORSO, tracker.sample(List.of(tag),pose.shoulder,1).zone());
        Sight.Candidate cover = new Sight.Candidate(pose,uniform,false);
        Sight behind = tracker.sample(List.of(cover),null,1.1);
        assertTrue(behind.verified());
        assertEquals(Game.Zone.MISS,behind.damageZone(1.1));
        for (Sight.Clothing clothes:List.of(new Sight.Clothing(new int[]{0x808080},blue),
                new Sight.Clothing(stripe,new int[]{0xff0000}))) {
            Sight.Candidate passer = new Sight.Candidate(pose,clothes,true);
            for (int i=1;i<=3;i++)
                assertEquals(Game.Zone.MISS,tracker.sample(List.of(passer),null,1.1+.1*i).zone());
        }
        tracker.resume(2);
        for (int i=1;i<=3;i++)
            assertEquals(i==3,tracker.sample(List.of(tag),null,2+i*.1).fresh(2+i*.1));
        Sight.Candidate cropped = new Sight.Candidate(pose,new Sight.Clothing(stripe,null),true);
        assertEquals(Game.Zone.TORSO,tracker.sample(List.of(cropped),null,2.4).zone());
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
        assertEquals(Game.Zone.MISS,queue.poll(next,true,2.55));
    }

    @Test public void badgeScan() {
        Room room = Room.parse("popback/3/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=");
        assertNotNull(room);
        Scanner scanner = new Scanner();
        Bitmap qr = Scanner.badge(room.badge(true));
        assertNull(scanner.find(qr,room.badge(false)));
        PointF center = scanner.find(qr,room.badge(true));
        assertNotNull(center);
        assertEquals(.5f,center.x,.02f);
        assertEquals(.5f,center.y,.02f);
    }

    @Test public void offlineDetector() {
        Context context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        try (Sight.Detector detector = new Sight.Detector(context)) {
            Bitmap empty = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888);
            empty.eraseColor(0xff888888);
            Sight none = detector.detect(empty, Game.clock(),null);
            assertFalse(none.verified() || none.crowded());
            File sample = new File(context.getCacheDir(), "test-pose.jpg");
            if (sample.isFile()) {
                Bitmap pose = BitmapFactory.decodeFile(sample.getPath());
                assertFalse(detector.detect(pose.copy(Bitmap.Config.ARGB_8888,false),Game.clock(),null).verified());
                Sight torso = detector.detect(pose,Game.clock(),new PointF(.5f,.46f));
                assertEquals("Expected an enrolled torso",Game.Zone.TORSO,torso.zone());
                detector.reset();
                Bitmap scene = BitmapFactory.decodeFile(sample.getPath()).copy(Bitmap.Config.ARGB_8888,true);
                Bitmap tag = Scanner.badge("PB0123456789");
                int x = scene.getWidth()/2, y = (int)(scene.getHeight()*.46);
                android.graphics.Rect rect = new android.graphics.Rect(x-27,y-27,x+27,y+27);
                new android.graphics.Canvas(scene).drawBitmap(tag,null,rect,new android.graphics.Paint(
                        android.graphics.Paint.FILTER_BITMAP_FLAG));
                Scanner scanner = new Scanner();
                assertNull(scanner.find(scene,"PB9876543210"));
                PointF badge = scanner.find(scene,"PB0123456789");
                assertNotNull("Small chest badge",badge);
                Sight enrolled = detector.detect(scene,Game.clock(),badge,true);
                assertTrue(enrolled.verified());
                assertEquals(Game.Zone.TORSO,enrolled.zone());
                tag.recycle();
            }
        }
    }
}
