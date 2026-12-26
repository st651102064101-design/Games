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

    private void raisedRoom() throws Exception {
        move(true,Game.Action.READY,0);
        move(false,Game.Action.READY,0);
        judge.tick(5);
        move(true,Game.Action.HELD,5);
        move(false,Game.Action.HELD,5);
    }

    @Test public void supplyAndReserve() throws Exception {
        raisedRoom();
        move(true,Game.Action.HELD,12.9);
        move(false,Game.Action.HELD,12.9);
        move(true,Game.Action.FIRE,12.91);
        assertNull(judge.equip(true,35,12.95));
        assertNull(judge.equip(true,36,13));
        Game supply=new Game(judge.equip(true,35,13.01),true);
        assertEquals(Game.Weapon.P17,supply.reserve);
        assertEquals(6,supply.me.ammo());
        move(true,Game.Action.FIRE,13.02);
        assertEquals(16,new Game(judge.equip(true,0,13.03),true).me.ammo());
        assertEquals(5,new Game(judge.equip(true,35,13.04),true).me.ammo());
        move(true,Game.Action.RELOAD,13.05);
        assertNull(judge.equip(true,0,13.06));
        var solo=new TrainingRound(Game.Weapon.MGL);
        solo.elapsed=8;
        assertTrue(solo.exchange());
        assertEquals(Game.Weapon.GRENADE,solo.weapon);
        assertTrue(solo.exchange());
        var field=new CombatField();
        for(int i=0;i<12;i++) field.lower(.38);
        assertFalse(field.centered(7));
        assertTrue(field.centered(9));
    }

    @Test public void delayedFrameKeepsBothImpactsExactlyOnce() throws Exception {
        raisedRoom();
        move(false,Game.Action.FIRE,5.01);
        move(true,Game.Action.FIRE,5.09);
        Game first = new Game(judge.tick(5.18),true);
        assertEquals(475,first.me.hp());
        assertEquals(500,first.friend.hp());
        Game next = new Game(judge.tick(6.72),true);
        assertFalse(next.active);
        assertEquals(475,next.friend.hp());
        move(true,Game.Action.HELD,6.80);
        move(false,Game.Action.HELD,6.80);
        judge.tick(6.94);
        for (boolean host : new boolean[]{true,false}) {
            Game finalState = new Game(judge.snapshot(6.94),host);
            assertArrayEquals(new int[]{25},finalState.hits);
            assertEquals(16,finalState.me.ammo());
        }
    }

    @Test public void lateHeartbeatDoesNotReviveExpiredShots() throws Exception {
        raisedRoom();
        move(true,Game.Action.FIRE,5.05);
        move(true,Game.Action.FIRE,5.43);
        move(false,Game.Action.HELD,5.8);
        move(true,Game.Action.HELD,5.8);
        judge.tick(6);
        Game state = new Game(judge.snapshot(6),true);
        assertArrayEquals(new int[]{25},state.hits);
        assertEquals(15,state.me.ammo());
    }

    @Test public void flatBeforeImpactCancelsButFlatAfterImpactKeepsDamage() throws Exception {
        raisedRoom();
        move(true,Game.Action.FIRE,5.01);
        move(false,Game.Action.FLAT,5.08);
        move(false,Game.Action.HELD,5.12);
        move(true,Game.Action.FIRE,5.15);
        move(false,Game.Action.FLAT,5.40);
        judge.tick(6);
        Game state = new Game(judge.snapshot(6),true);
        assertFalse(state.active);
        assertArrayEquals(new int[]{25},state.hits);
    }

    @Test public void delayedTeamFrameHonorsTargetPresenceAtImpact() throws Exception {
        Squad squad=new Squad(3);
        for (int i=1;i<3;i++) squad.connect(i,true,0);
        for (int i=0;i<3;i++) squad.apply(i,Game.Action.READY,Game.Zone.MISS,-1,0);
        for (int i=0;i<3;i++) squad.apply(i,Game.Action.HELD,Game.Zone.MISS,-1,5);
        for (double t : new double[]{5.1,5.41}) squad.apply(0,Game.Action.TAG,Game.Zone.TORSO,1,t);
        squad.tick(6);
        var frames=squad.frames(6);
        assertEquals(475,new Game(frames[1]).me.hp());
        assertArrayEquals(new int[]{25},new Game(frames[0],true).hits);
    }

    @Test public void straightRoomBadgeWithAmbiguousAlignmentPattern() {
        // Fixed synthetic QR that fails ZXing's default perspective pass.
        var sequence=new java.util.Random(500);
        byte[] example=new byte[32];
        for (int i=0;i<=83;i++) sequence.nextBytes(example);
        String text="popback/android/3/"+java.util.Base64.getEncoder().encodeToString(example);
        var image=Scanner.badge(text);
        try {
            var scanned=new Scanner().scan(image);
            assertNotNull(scanned);
            assertEquals(text,scanned.code());
        } finally { image.recycle(); }
    }

    @Test public void roomAndDuel() throws Exception {
        Room created = Room.create();
        Room scanned = new Scanner().scan(Scanner.badge(created.code()));
        assertNotNull(scanned);
        assertTrue(scanned.androidOwner);
        assertFalse(scanned.drill);
        assertEquals(created.name,scanned.name);
        assertEquals(created.code(),scanned.code());
        assertFalse(new Game(judge.snapshot(0),true).myScan());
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
        assertEquals(450,hit.friend.hp());
        assertEquals(475,hit.me.hp());
        move(false,Game.Action.FIRE,6.21);
        assertTrue(move(false,Game.Action.PAUSE,6.23).paused);
        assertNull(move(true,Game.Action.FIRE,8));
        assertEquals(475,move(true,Game.Action.RESUME,10).me.hp());
        assertEquals(Game.Zone.MISS,move(false,Game.Action.FIRE,10.1).effect.zone());
        assertEquals(450,new Game(judge.snapshot(11),false).me.hp());
    }
}
