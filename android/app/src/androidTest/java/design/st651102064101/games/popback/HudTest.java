package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.graphics.Canvas;
import android.view.View;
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
    private Game state(String phase) throws JSONException {
        JSONObject player = new JSONObject().put("hp", 75).put("ammo", 3).put("ready", false)
                .put("verified",true);
        JSONObject me = new JSONObject(player.toString()).put("hp",phase.equals("finished") ? 0 : 100);
        JSONObject duel = new JSONObject().put("a",player).put("b",me).put("phase",phase)
                .put("active",true).put("round",1).put("beginAt",12);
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
            if (b.getText().toString().equals(button)) {
                found = true;
                assertEquals(enabled,b.isEnabled());
            }
        }
        assertTrue(button,found);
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
                    referee.apply(false,Game.Action.FIRE,Game.Zone.LEG,6.02);
                    referee.apply(true,Game.Action.FIRE,Game.Zone.ARM,6.02);
                    hud.install(new Game(referee.tick(6.2)),Game.clock());
                    hud.sight = new Sight(Game.Zone.TORSO,new android.graphics.PointF(.5f,.23f),2f,true,false,Game.clock());
                    render(hud,"hit","ยิง",true);
                    aim.performClick();
                    hud.install(new Game(referee.apply(true,Game.Action.PAUSE,Game.Zone.MISS,6.21)),Game.clock());
                    render(hud,"paused","เล่นต่อ",true);
                    assertEquals(View.GONE,aim.getVisibility());
                    hud.connection(true);
                    render(hud,"reconnecting","×",true);
                    hud.connection(false);
                    render(hud,"restored","เล่นต่อ",true);
                    hud.cameraReady = false;
                    render(hud,"camera-wait","เล่นต่อ",false);
                    hud.cameraReady = true;
                    hud.install(state("finished"),Game.clock());
                    render(hud,"finished","เล่นอีก",true);
                    hud.show(Hud.Screen.HOME);
                } catch (IOException | JSONException e) {
                    throw new AssertionError(e);
                }
            });
        }
    }
}
