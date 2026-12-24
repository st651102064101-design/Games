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
        Sight.Tracker tracker = new Sight.Tracker();
        Sight.Candidate red = new Sight.Candidate(pose,new float[]{1,0,0});
        Sight.Candidate blue = new Sight.Candidate(pose,new float[]{0,0,1});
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

    @Test public void badgeScan() {
        Room room = Room.parse("popback/2/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=");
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
            }
        }
    }
}
