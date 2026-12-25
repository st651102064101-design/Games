package design.st651102064101.games.popback;

import android.graphics.PointF;
import android.graphics.Bitmap;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.Test;
import static org.junit.Assert.*;

public class DodgeDrillTest {
    private Game state(boolean drill, boolean active, boolean paused) throws JSONException {
        JSONObject player = new JSONObject().put("hp",100).put("ammo",6)
                .put("ready",false).put("verified",true);
        JSONObject duel = new JSONObject().put("a",player).put("b",player).put("phase","live")
                .put("drill",drill).put("active",active).put("paused",paused).put("round",1).put("beginAt",1);
        return new Game(new JSONObject().put("revision",1).put("time",2).put("duel",duel));
    }

    private Sight frame(double time, Game.Zone zone) {
        return new Sight(zone,new PointF(.5f,.3f),1.5f,true,false,time,new PointF(.5f,.4f),.1f);
    }

    @Test public void separateRoom() {
        String secret = "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
        assertNull(Room.parse("popback/4/"+secret));
        assertFalse(Room.parse("popback/5/"+secret).drill);
        assertNull(Room.parse("popback/drill/0/"+secret));
        Bitmap image = Scanner.badge("popback/drill/3/"+secret);
        assertTrue(new Scanner().scan(image).drill);
        image.recycle();
    }

    @Test public void sustainedLockAndConfirmation() throws JSONException {
        Game live = state(true,true,false);
        DodgeDrill drill = new DodgeDrill();
        Sight.ShotQueue shots = new Sight.ShotQueue();
        int taps = 0, hits = 0;
        for (int i=0; i<24; i++) {
            double exposure = 2+i*.10, now = exposure+.18;
            Sight sight = frame(exposure,Game.Zone.TORSO);
            assertFalse(drill.expired(now));
            if (drill.sample(live,sight,true,now)) {
                assertEquals(taps == 0 ? 7 : 20,i);
                taps++;
                shots.tap(sight,now,false);
            }
            Game.Zone hit = shots.poll(sight,true,now);
            if (hit != null) {
                assertEquals(Game.Zone.TORSO,hit);
                hits++;
            }
        }
        assertEquals(2,taps);
        assertEquals(2,hits);
        assertTrue(drill.expired(5));
        assertFalse(drill.sample(live,frame(5,Game.Zone.TORSO),true,5.1));
    }

    @Test public void noUnconfirmedShots() throws JSONException {
        DodgeDrill drill = new DodgeDrill();
        Game live = state(true,true,false);
        for (Game blocked : new Game[]{state(false,true,false),state(true,false,false),state(true,true,true)}) {
            for (int i=0; i<10; i++)
                assertFalse(drill.sample(blocked,frame(i*.1,Game.Zone.HEAD),true,i*.1));
        }
        for (int i=0; i<6; i++) {
            double start = 2+i;
            for (int j=0; j<6; j++) {
                double t = start+j*.1;
                assertFalse(drill.sample(live,frame(t,Game.Zone.HEAD),true,t));
            }
            double at = start+.7;
            Sight unsafe = switch (i) {
                case 0 -> Sight.EMPTY;
                case 1 -> frame(at,Game.Zone.MISS);
                case 2 -> new Sight(Game.Zone.HEAD,new PointF(),1,true,true,at);
                case 3 -> new Sight(Game.Zone.HEAD,new PointF(),1,false,false,at);
                case 4 -> frame(at-.3,Game.Zone.HEAD);
                default -> frame(at,Game.Zone.HEAD);
            };
            assertFalse(drill.sample(live,unsafe,i != 5,at));
            assertEquals(i == 1 ? Game.Action.VISIBLE : Game.Action.SEARCHING,drill.status());
        }
    }
}
