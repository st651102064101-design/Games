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
    @Test public void rules() {
        TrainingRound round = new TrainingRound();
        round.advance(2,false);
        assertEquals(0,round.attacking);
        assertTrue(round.fire(0));
        assertTrue(round.fire(0));
        assertEquals(-1,round.attacking);
        assertEquals(1,round.score);
        for (int i=0;i<4;i++) assertTrue(round.fire(-1));
        assertFalse(round.fire(-1));
        round.advance(2,false);
        assertEquals(6,round.ammo);
        assertEquals(1,round.attacking);
        round.advance(1.2,false);
        assertTrue(round.impact>0);
        round.fire(1);
        round.fire(1);
        round.advance(.7,false);
        assertEquals(80,round.hp);
        round.advance(2,false);
        round.advance(1.2,false);
        round.advance(.7,true);
        assertEquals(80,round.hp);
        round.advance(45,false);
        assertTrue(round.finished());
        assertFalse(round.fire(0));
    }

    @Test public void wavesAndBoss() {
        TrainingRound r = new TrainingRound();
        for (int n=1;n<=3;n++) {
            assertEquals(n,r.wave);
            for(int i=0;i<3;i++) {
                int hits=r.health[i]/25;
                for(int j=0;j<hits;j++) {
                    r.advance(r.ammo == 0 ? 1 : .05,false);
                    assertTrue(r.fire(i));
                }
            }
            if(n<3) assertTrue(r.intermission());
            r.advance(1.35,false);
        }
        assertTrue(r.cleared() && r.finished());
        assertEquals(7,r.score);
    }

    @Test public void projectAndShoot() {
        try (ActivityScenario<MainActivity> activity = ActivityScenario.launch(MainActivity.class)) {
            activity.onActivity(owner -> {
                float[] matrix = new float[16];
                Matrix.perspectiveM(matrix,0,62,2,.05f,50);
                float[] camera = {0,0,0}, floor = {0,-.95f,-2};
                Practice game = new Practice(owner,() -> new FloorView.Sample(Game.clock(),true,camera,
                        matrix,floor,2,true,Float.POSITIVE_INFINITY),() -> {},new Blaster(owner.getResources()));
                Bitmap rendered = Bitmap.createBitmap(1440,720,Bitmap.Config.ARGB_8888);
                Canvas canvas = new Canvas(rendered);
                canvas.scale(2,2);
                game.draw(canvas,720,360,Game.clock());
                assertTrue(game.counting());
                assertFalse(game.canFire());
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
                assertEquals(4,game.round.ammo);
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
                Hud hud = (Hud)layout.getChildAt(2);
                assertEquals(Hud.Screen.PRACTICE,hud.screen);
                boolean place=false;
                for (int i=0;i<hud.getChildCount();i++) {
                    View v=hud.getChildAt(i);
                    if (v instanceof Button b && b.getVisibility()==View.VISIBLE && b.getText().toString().equals("วางเป้า"))
                        place=true;
                }
                assertTrue(place);
                owner.back();
                assertEquals(Hud.Screen.HOME,hud.screen);
            });
        }
    }
}
