package design.st651102064101.games.popback;

import android.hardware.Sensor;
import android.hardware.SensorEvent;
import android.hardware.SensorEventListener;
import android.hardware.SensorManager;
import android.view.View;
import android.view.ViewGroup;
import androidx.camera.view.PreviewView;
import androidx.test.core.app.ActivityScenario;
import androidx.test.platform.app.InstrumentationRegistry;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import org.junit.Test;
import static org.junit.Assert.*;
import static org.junit.Assume.assumeTrue;

// Opt in with the device lying screen-up. No room, photos, replay frames or trigger events.
public class TabletopTest implements Lens.Listener, SensorEventListener {
    private final Sight.Grip grip = new Sight.Grip();
    private final CountDownLatch frames = new CountDownLatch(24);
    private int samples, flat, fresh;
    private boolean armed;
    private String error;
    private Lens lens;

    @Override public void scanned(Room code) { fail("Not scanning"); }
    @Override public void failed(String reason) { error = reason; }
    @Override public void sample(Sight sight) {
        double now = Game.clock();
        if (now >= sight.capturedAt() && now-sight.capturedAt() <= Sight.FRAME_LIMIT) fresh++;
        armed |= sight.verified() || sight.damageZone(now) != Game.Zone.MISS;
        frames.countDown();
    }

    @Override public void onSensorChanged(SensorEvent event) {
        float g = SensorManager.GRAVITY_EARTH;
        grip.sample(event.values[0]/g,event.values[1]/g,event.values[2]/g,event.timestamp/1e9);
        samples++;
        if (event.values[2] > g*.8 && !grip.held(Game.clock())) flat++;
    }

    @Override public void onAccuracyChanged(Sensor sensor,int accuracy) {}

    @Test public void screenUp() throws Exception {
        assumeTrue("yes".equals(InstrumentationRegistry.getArguments().getString("tabletop")));
        try (ActivityScenario<MainActivity> activity = ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(owner -> {
                ViewGroup root = owner.findViewById(android.R.id.content);
                PreviewView preview = (PreviewView)((ViewGroup)root.getChildAt(0)).getChildAt(0);
                preview.setVisibility(View.VISIBLE);
                SensorManager sensors = owner.getSystemService(SensorManager.class);
                assertTrue(sensors.registerListener(this,sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER),50_000));
                lens = new Lens(owner,preview,this);
                lens.aim();
                lens.start();
            });
            try {
                boolean arrived = frames.await(12,TimeUnit.SECONDS);
                activity.onActivity(owner -> {

                    android.util.Log.i("PopbackTable","frames fresh="+fresh+" flat="+flat+"/"+samples+" armed="+armed);
                    assertNull(error);
                    assertTrue("No camera frames",arrived);
                    assertTrue("Camera frames arriving too late",fresh >= 16);
                    assertTrue("Phone should be face up",flat >= 3 && flat >= samples*.9);
                    assertFalse(armed);
                });
                if ("yes".equals(InstrumentationRegistry.getArguments().getString("torch"))) {
                    activity.onActivity(owner -> {
                        assertTrue(lens.hasTorch());
                        assertFalse(lens.torchOn());
                        lens.torch(true);
                    });
                    Thread.sleep(450);
                    activity.onActivity(owner -> {
                        assertTrue(lens.torchOn());
                        lens.torch(false);
                    });
                    Thread.sleep(450);
                    activity.onActivity(owner -> assertFalse(lens.torchOn()));
                }
            } finally {
                activity.onActivity(owner -> {
                    lens.close();
                    owner.getSystemService(SensorManager.class).unregisterListener(this);
                });
            }
        }
    }
}
