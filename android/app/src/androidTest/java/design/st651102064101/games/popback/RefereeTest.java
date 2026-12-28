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

    @Test public void briefHeartbeatGap() throws Exception {
        for(boolean sender:new boolean[]{true,false}) for(int mode=0;mode<4;mode++) {
            Referee r=new Referee();
            for(boolean h:new boolean[]{true,false}) r.apply(h,Game.Action.READY,Game.Zone.MISS,0);
            for(boolean h:new boolean[]{true,false}) r.apply(h,Game.Action.HELD,Game.Zone.MISS,5);
            r.apply(sender,Game.Action.HELD,Game.Zone.MISS,5.4);
            r.cameraFire(sender,Game.Action.FIRE,Game.Zone.TORSO,5.52);
            if(mode==1) r.apply(!sender,Game.Action.FLAT,Game.Zone.MISS,5.53);
            if(mode==2) r.apply(sender,Game.Action.PAUSE,Game.Zone.MISS,5.53);
            r.apply(!sender,Game.Action.HELD,Game.Zone.MISS,mode==3?5.7:5.56);
            r.tick(6);
            Game g=new Game(r.snapshot(6),sender);
            assertEquals(mode==0?475:500,g.friend.hp());
            assertEquals(mode==0 || mode==3?16:17,g.me.ammo());
        }
    }

    @Test public void simulatedHourOfM134() throws Exception {
        var r=new Referee();
        boolean[] seats={true,false};
        for(boolean p:seats) r.equip(p,Game.Weapon.MINI.ordinal(),0);
        for(int round=0;round<20;round++) {
            double base=round*186;
            for(boolean p:seats) r.apply(p,Game.Action.READY,Game.Zone.MISS,base);
            for(int cycle=0;cycle<18;cycle++) {
                double t=base+5+cycle*10;
                for(int n=0;n<99;n++) {
                    double at=t+n*.055;
                    for(boolean p:seats) r.apply(p,Game.Action.HELD,Game.Zone.MISS,at);
                    for(boolean p:seats) {
                        JSONObject shot=r.apply(p,Game.Action.FIRE,Game.Zone.MISS,at);
                        assertNotNull(shot);
                        assertEquals(98-n,shot.getJSONObject("duel").getJSONObject(p?"a":"b").getInt("ammo"));
                    }
                }
                r.tick(t+9);
                var empty=new Game(r.snapshot(t+9),true);
                assertEquals(0,empty.me.ammo()+empty.friend.ammo());
                r.tick(t+9.5);
                var full=new Game(r.snapshot(t+9.5),true);
                assertEquals(99,full.me.ammo());
                assertEquals(99,full.friend.ammo());
                assertEquals(1000,full.me.hp()+full.friend.hp());
            }
            Game end=new Game(r.tick(base+185),true);
            assertEquals(Game.Phase.FINISHED,end.phase);
            assertEquals(round+1,end.round);
        }
    }

    @Test public void hostTimingAndSensorGaps() throws Exception {
        for(Game.Weapon gun:Game.Weapon.values()) {
            Referee r=new Referee();
            r.equip(true,gun.ordinal(),0);
            for(boolean h:new boolean[]{true,false}) r.apply(h,Game.Action.READY,Game.Zone.MISS,0);
            for(boolean h:new boolean[]{true,false}) r.apply(h,Game.Action.HELD,Game.Zone.MISS,5);
            assertNotNull(r.apply(true,Game.Action.FIRE,Game.Zone.TORSO,5.01));
            assertNull(r.apply(true,Game.Action.FIRE,Game.Zone.TORSO,5.011));
            r.tick(5.9);
            Game g=new Game(r.snapshot(5.9),true);
            assertEquals(gun.title,500-gun.damage(Game.Zone.TORSO),g.friend.hp());
            assertFalse(g.active);
        }
    }

    @Test public void ambiguousAndChangedTargets() {
        Sight.History history=new Sight.History();
        var p=new android.graphics.PointF(.5f,.4f);
        var black=new Sight.Clothing(new int[]{0xff101010});
        var white=new Sight.Clothing(new int[]{0xfff0f0f0});
        for(int i=0;i<1000;i++) {
            double t=i*.5;
            Sight a=new Sight(Game.Zone.TORSO,p,1.6f,true,false,t,p,.22f,-1,black,false);
            Sight b=new Sight(Game.Zone.TORSO,p,1.6f,true,false,t+.1,p,.22f,-1,white,false);
            assertEquals(Game.Zone.TORSO,history.filter(a,false,t).zone());
            assertEquals(Game.Zone.MISS,history.filter(b,false,t+.1).zone());
            assertEquals(Game.Zone.MISS,history.filter(new Sight(Game.Zone.TORSO,p,1.6f,true,false,t+.2,p,.22f,-1,black,true),false,t+.2).zone());
        }
    }

    @Test public void supplyRequiresThreeDistinctAcknowledgments() {
        CombatField f=new CombatField();
        for(int n=1;n<=3;n++) {
            assertTrue(f.requestStrike(n));
            assertFalse(f.requestStrike(n+.01));
            assertTrue(f.confirmStrike(n+.02));
            assertFalse(f.confirmStrike(n+.03));
            assertEquals(n,f.hits);
        }
        assertFalse(f.requestStrike(4));
        f.reset();
        assertEquals(0,f.hits);
        assertTrue(f.requestStrike(5));
        assertFalse(f.confirmStrike(6));
        f.reset();
        assertTrue(f.requestStrike(7,11));
        assertFalse(f.confirmStrike(7.1,10));
        assertFalse(f.requestStrike(8,12));
        assertTrue(f.confirmStrike(9,11));
        assertFalse(f.confirmStrike(9.1,11));
        assertEquals(1,f.hits);
    }

    @Test public void pickupAcrossTiltsAndSeats() throws Exception {
        for(int i=0;i<100;i++) {
            var r=new Referee();
            var field=new CombatField();
            boolean seat=i%2==0;
            double t=14+i;
            for(boolean p:new boolean[]{true,false}) r.apply(p,Game.Action.READY,Game.Zone.MISS,0);
            r.tick(5);
            var drops=new Game(r.snapshot(5),seat).drops;
            Game.Weapon drop=java.util.Arrays.stream(drops).filter(w->w.capacity>1).findFirst().orElse(drops[0]);
            for(boolean p:new boolean[]{true,false}) r.apply(p,Game.Action.HELD,Game.Zone.MISS,t);
            assertFalse(field.centered(t-5));
            for(int j=0;j<20;j++) field.lower(.30+i*.0016);
            assertTrue(field.centered(t-5));
            r.apply(seat,Game.Action.FIRE,Game.Zone.MISS,t+.01);
            Game g=new Game(r.equip(seat,drop.ordinal(),t+.02),seat);
            assertEquals(drop,g.me.weapon());
            assertEquals(drop.capacity,g.me.ammo());
            if(drop.capacity>1) r.apply(seat,Game.Action.FIRE,Game.Zone.MISS,t+.03);
            assertEquals(16,new Game(r.equip(seat,Game.Weapon.P17.ordinal(),t+.04),seat).me.ammo());
            assertEquals(Math.max(1,drop.capacity-1),new Game(r.equip(seat,drop.ordinal(),t+.05),seat).me.ammo());
        }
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
        var options=new Game(judge.snapshot(12.92),true).drops;
        assertEquals(3,options.length);
        assertEquals(3,java.util.Set.of(options).size());
        var drop=java.util.Arrays.stream(options).filter(w->w.capacity>1).findFirst().orElse(options[0]);
        var invalid=java.util.Arrays.stream(Game.Weapon.values())
                .filter(w->w!=Game.Weapon.P17 && !java.util.Arrays.asList(options).contains(w)).findFirst().orElseThrow();
        assertNull(judge.equip(true,drop.ordinal(),12.95));
        assertNull(judge.equip(true,invalid.ordinal(),13));
        Game supply=new Game(judge.equip(true,drop.ordinal(),13.01),true);
        assertEquals(Game.Weapon.P17,supply.reserve);
        assertEquals(drop.capacity,supply.me.ammo());
        if(drop.capacity>1) move(true,Game.Action.FIRE,13.02);
        assertEquals(16,new Game(judge.equip(true,0,13.03),true).me.ammo());
        assertEquals(Math.max(1,drop.capacity-1),new Game(judge.equip(true,drop.ordinal(),13.04),true).me.ammo());
        if(drop.capacity>1) {
            move(true,Game.Action.RELOAD,13.05);
            assertNull(judge.equip(true,0,13.06));
        }
        var solo=new TrainingRound(Game.Weapon.MGL);
        solo.elapsed=8;
        assertTrue(solo.exchange());
        assertEquals(solo.drops[0],solo.weapon);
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

    @Test public void confirmedShotsSurviveHeartbeatGap() throws Exception {
        raisedRoom();
        move(true,Game.Action.FIRE,5.05);
        move(true,Game.Action.FIRE,5.43);
        move(false,Game.Action.HELD,5.8);
        move(true,Game.Action.HELD,5.8);
        judge.tick(6);
        Game state = new Game(judge.snapshot(6),true);
        assertArrayEquals(new int[]{25,25},state.hits);
        assertEquals(15,state.me.ammo());
    }

    @Test public void flatBeforeImpactCancelsButFlatAfterImpactKeepsDamage() throws Exception {
        raisedRoom();
        move(true,Game.Action.FIRE,5.01);
        move(false,Game.Action.FLAT,5.08);
        move(false,Game.Action.HELD,5.12);
        move(true,Game.Action.FIRE,5.24);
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
        assertEquals(450,new Game(frames[1]).me.hp());
        assertArrayEquals(new int[]{25,25},new Game(frames[0],true).hits);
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
        move(true,Game.Action.FIRE,6.01);
        move(false,Game.Action.FIRE,6.04);
        move(true,Game.Action.FIRE,6.23);
        Game hit = new Game(judge.tick(6.39),true);
        assertArrayEquals(new int[]{25,25},hit.hits);
        assertEquals(450,hit.friend.hp());
        assertEquals(475,hit.me.hp());
        move(false,Game.Action.FIRE,6.40);
        assertTrue(move(false,Game.Action.PAUSE,6.42).paused);
        assertNull(move(true,Game.Action.FIRE,8));
        assertEquals(475,move(true,Game.Action.RESUME,10).me.hp());
        assertEquals(Game.Zone.MISS,move(false,Game.Action.FIRE,10.1).effect.zone());
        assertEquals(450,new Game(judge.snapshot(11),false).me.hp());
    }
}
