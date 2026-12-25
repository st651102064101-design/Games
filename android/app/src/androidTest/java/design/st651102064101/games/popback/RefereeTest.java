package design.st651102064101.games.popback;

import org.junit.Test;
import org.json.JSONObject;
import static org.junit.Assert.*;

public class RefereeTest {
    private final Referee judge = new Referee();

    private Game move(boolean host,Game.Action action,double time) throws Exception {
        JSONObject snapshot = judge.apply(host,action,Game.Zone.TORSO,time);
        return snapshot == null ? null : new Game(snapshot,host);
    }

    @Test public void roomAndDuel() throws Exception {
        Room created = Room.create();
        Room scanned = new Scanner().scan(Scanner.badge(created.code()));
        assertTrue(scanned.androidOwner);
        assertFalse(scanned.drill);
        assertEquals(created.name,scanned.name);
        assertEquals(created.code(),scanned.code());
        assertTrue(new Game(judge.snapshot(0),true).myScan());
        assertNull(move(false,Game.Action.VERIFIED,0));
        move(true,Game.Action.VERIFIED,0);
        move(false,Game.Action.VERIFIED,0);
        move(false,Game.Action.READY,0);
        assertEquals(6,move(true,Game.Action.READY,1).beginAt,0);
        assertNull(move(true,Game.Action.FIRE,5.99));
        assertEquals(Game.Phase.LIVE,new Game(judge.tick(6)).phase);
        move(true,Game.Action.HELD,6);
        assertTrue(move(false,Game.Action.HELD,6).active);
        for (int i=0;i<2;i++) move(true,Game.Action.FIRE,6.01+i*.01);
        move(false,Game.Action.FIRE,6.04);
        Game hit = new Game(judge.tick(6.2),true);
        assertArrayEquals(new int[]{25,25},hit.hits);
        assertEquals(50,hit.friend.hp());
        assertEquals(75,hit.me.hp());
        move(false,Game.Action.FIRE,6.21);
        assertTrue(move(false,Game.Action.PAUSE,6.23).paused);
        assertNull(move(true,Game.Action.FIRE,8));
        assertEquals(75,move(true,Game.Action.RESUME,10).me.hp());
        assertEquals(Game.Zone.MISS,move(false,Game.Action.FIRE,10.1).effect.zone());
        assertEquals(50,new Game(judge.snapshot(11),false).me.hp());
    }
}
