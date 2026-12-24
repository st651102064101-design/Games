package design.st651102064101.games.popback;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import java.io.File;
import static org.junit.Assert.*;

public class SightTest {
    @Test public void hitZone() {
        assertTrue(Sight.centered(.38f, .35f, .62f, .36f, .50f, .70f, 1.5f));
        assertTrue(Sight.centered(.38f, .35f, .62f, .36f, 0, Float.NaN, 1.5f));
        assertFalse(Sight.centered(.38f, .60f, .62f, .60f, .50f, .85f, 1.5f));
        assertFalse(Sight.centered(.68f, .35f, .92f, .36f, .80f, .70f, 1.5f));
        assertFalse(new Sight(true, true, 1).valid(1.05));
        assertFalse(new Sight(true, false, 1).valid(1.29));
        assertTrue(new Sight(true, false, 1).valid(1.15));
        assertNull(Room.parse("https://example.org"));
        assertNull(Room.parse("popback/1/AAAA"));
    }

    @Test public void offlineDetector() {
        Context context = InstrumentationRegistry.getInstrumentation().getTargetContext();
        try (Sight.Detector detector = new Sight.Detector(context)) {
            Bitmap empty = Bitmap.createBitmap(640, 480, Bitmap.Config.ARGB_8888);
            empty.eraseColor(0xff888888);
            Sight none = detector.detect(empty, Game.clock());
            assertFalse(none.locked() || none.crowded());
            File sample = new File(context.getCacheDir(), "test-pose.jpg");
            if (sample.isFile()) {
                Bitmap pose = BitmapFactory.decodeFile(sample.getPath());
                Sight torso = detector.detect(pose, Game.clock());
                assertTrue("Expected a centered torso", torso.locked());
            }
        }
    }
}
