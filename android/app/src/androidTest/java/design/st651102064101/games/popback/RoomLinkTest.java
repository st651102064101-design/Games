package design.st651102064101.games.popback;

import androidx.test.platform.app.InstrumentationRegistry;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.Test;
import static org.junit.Assert.*;
import static org.junit.Assume.assumeTrue;

public class RoomLinkTest {
    static final class Client implements RoomLink.Listener {
        final LinkedBlockingQueue<Object> events = new LinkedBlockingQueue<>();
        RoomLink link;
        final LinkedBlockingQueue<Room> invites = new LinkedBlockingQueue<>();
        public void invite(Room room,int seat) { if (room!=null) invites.add(room); }
        Game full() throws Exception {
            Game state;
            do { state=next(); } while (state.connected!=15);
            return state;
        }
        final LinkedBlockingQueue<RoomSpace.Point> points = new LinkedBlockingQueue<>();
        public void position(RoomSpace.Point point,double at) { points.add(point); }
        volatile int interruptions;
        public void connection(boolean recovering) { if(recovering) interruptions++; }
        void disconnect() throws Exception {
            var field=RoomLink.class.getDeclaredField("socket");
            field.setAccessible(true);
            ((java.net.Socket)field.get(link)).close();
        }
        Game latest;
        public void update(Game state, double at) { latest=state; events.add(state); }
        public void failed(String reason) { events.add(reason); }
        Game next() throws Exception {
            Object item = events.poll(24,TimeUnit.SECONDS);
            if (item instanceof String error) fail(error);
            assertNotNull("No snapshot from Android owner",item);
            return (Game)item;
        }
    }

    @Test public void fourSeats() throws Exception {
        assumeTrue("yes".equals(InstrumentationRegistry.getArguments().getString("localRoom")));
        var runner=InstrumentationRegistry.getInstrumentation();
        Client[] seats={new Client(),new Client(),new Client(),new Client()};
        Room first=Room.create();
        runner.runOnMainSync(() -> {
            seats[0].link=new RoomLink(runner.getTargetContext(),first,seats[0]);
            seats[0].link.hostTeam(4);
        });
        try {
            for (int n=1;n<4;n++) {
                Room room=n==1?first:seats[0].invites.poll(12,TimeUnit.SECONDS);
                assertNotNull("Missing invitation "+n,room);
                Client player=seats[n];
                runner.runOnMainSync(() -> {
                    player.link=new RoomLink(runner.getTargetContext(),Room.parse(room.code()),player);
                    player.link.join();
                });
            }
            for (int n=0;n<4;n++) {
                Client player=seats[n];
                Game full=player.full();
                assertEquals(n,full.seat);
                assertEquals(4,full.roster.length);
                runner.runOnMainSync(() -> player.link.send(player.latest,Game.Action.READY,Game.Zone.MISS));
            }
            for (Client player:seats) {
                Game state;
                do { state=player.next(); } while (state.phase==Game.Phase.LOBBY);
                assertEquals(Game.Phase.COUNTDOWN,state.phase);
            }
            Thread.sleep(5050);
            runner.runOnMainSync(seats[0].link::tick);
            for(Client player:seats) {
                Game state;
                do { state=player.next(); } while (state.phase!=Game.Phase.LIVE);
            }
            runner.runOnMainSync(() -> {
                for(Client p:seats) p.link.send(p.latest,Game.Action.HELD,Game.Zone.MISS);
            });
            Client shooter=seats[3];
            while (!shooter.next().active) { /* wait for the room to arm */ }
            runner.runOnMainSync(() -> {
                shooter.link.send(shooter.latest,Game.Action.TAG,Game.Zone.HEAD,1); // ally
            });
            Thread.sleep(240);
            runner.runOnMainSync(() -> {
                for(Client p:seats) p.link.send(p.latest,Game.Action.HELD,Game.Zone.MISS);
                shooter.link.send(shooter.latest,Game.Action.TAG,Game.Zone.ARM,2);
            });
            long deadline=android.os.SystemClock.elapsedRealtime()+350;
            while(android.os.SystemClock.elapsedRealtime()<deadline) {
                runner.runOnMainSync(seats[0].link::tick);
                Thread.sleep(20);
            }
            runner.runOnMainSync(() -> {
                assertEquals(500,seats[1].latest.me.hp());
                assertEquals(485,seats[2].latest.me.hp());
                assertArrayEquals(new int[]{15},shooter.latest.hits);
            });
        } finally {
            runner.runOnMainSync(() -> { for(Client p:seats) if (p.link!=null) p.link.close(); });
        }
    }

    @Test public void teamDamageAndReconnect() throws Exception {
        Squad squad=new Squad(4);
        Game.Zone miss=Game.Zone.MISS;
        assertFalse(squad.apply(0,Game.Action.READY,miss,-1,0));
        for(int i=1;i<4;i++) squad.connect(i,true,0);
        assertTrue(squad.apply(0,Game.Action.EQUIP,miss,1,0));
        for(int i=0;i<4;i++) assertTrue(squad.apply(i,Game.Action.READY,miss,-1,0));
        squad.connect(1,false,2);
        squad.connect(1,true,3);
        assertEquals(8,new Game(squad.frames(3)[0],true).beginAt,0);
        for(int i=0;i<4;i++) squad.apply(i,Game.Action.HELD,miss,-1,8);
        assertTrue(squad.apply(0,Game.Action.TAG,Game.Zone.HEAD,2,8.01));
        assertTrue(squad.apply(0,Game.Action.TAG,Game.Zone.TORSO,3,8.28));
        squad.tick(8.45);
        var frames=squad.frames(8.45);
        assertEquals(500,new Game(frames[2]).me.hp());
        assertEquals(468,new Game(frames[3]).me.hp());
        assertEquals(10,new Game(frames[0],true).me.ammo());
        assertArrayEquals(new int[]{32},new Game(frames[0],true).hits);
        squad.connect(1,false,8.48);
        squad.connect(1,true,9);
        assertTrue(squad.apply(1,Game.Action.RESUME,miss,-1,9));
        assertFalse(new Game(squad.frames(9)[0],true).active);
        squad.tick(190);
        assertTrue(new Game(squad.frames(190)[2]).won);
    }

    // Opt in on a device with Wi-Fi and local service discovery.
    @Test public void androidOwnerAndGuest() throws Exception {
        assumeTrue("yes".equals(InstrumentationRegistry.getArguments().getString("localRoom")));
        var runner = InstrumentationRegistry.getInstrumentation();
        Room room = Room.create();
        Client owner = new Client(), guest = new Client();
        runner.runOnMainSync(() -> {
            owner.link = new RoomLink(runner.getTargetContext(),room,owner);
            guest.link = new RoomLink(runner.getTargetContext(),Room.parse(room.code()),guest);
            owner.link.host();
            guest.link.join();
        });
        try {
            Game first = owner.next();
            assertFalse(first.myScan());
            assertFalse(guest.next().myScan());
            var point=new RoomSpace.Point(4,-9,2,280,30,-1);
            runner.runOnMainSync(() -> { owner.link.position(point); guest.link.position(point); });
            assertEquals(point,owner.points.poll(3,TimeUnit.SECONDS));
            assertEquals(point,guest.points.poll(3,TimeUnit.SECONDS));
            runner.runOnMainSync(() -> owner.link.send(first,Game.Action.EQUIP,Game.Zone.MISS,1));
            Game second = guest.next();
            assertFalse(second.myScan());
            assertEquals(12,second.friend.ammo());
            assertFalse(owner.next().scanning());
            runner.runOnMainSync(() -> guest.link.send(second,Game.Action.READY,Game.Zone.MISS));
            assertFalse(owner.next().scanning());
            assertFalse(guest.next().scanning());
            runner.runOnMainSync(() -> owner.link.send(owner.latest,Game.Action.READY,Game.Zone.MISS));
            assertEquals(Game.Phase.COUNTDOWN,owner.next().phase);
            assertEquals(Game.Phase.COUNTDOWN,guest.next().phase);
            // Past both connection and weapon warm-up windows, block the UI
            // longer than the read timeout. The writer must still send pings.
            Thread.sleep(13000);
            runner.runOnMainSync(owner.link::tick);
            assertEquals(Game.Phase.LIVE,owner.next().phase);
            assertEquals(Game.Phase.LIVE,guest.next().phase);
            runner.runOnMainSync(() -> android.os.SystemClock.sleep(3200));
            runner.waitForIdleSync();
            assertEquals(0,owner.interruptions+guest.interruptions);

            guest.disconnect();
            assertTrue(owner.next().paused);
            assertTrue(owner.next().paused);
            assertTrue(guest.next().paused);
            Game resumed=owner.next(), replica=guest.next();
            assertFalse(resumed.paused || replica.paused || resumed.active || replica.active);
            assertEquals(resumed.revision,replica.revision);
            assertEquals(12,replica.friend.ammo());
            assertEquals(1,owner.interruptions);
            assertEquals(1,guest.interruptions);

            runner.runOnMainSync(() -> owner.link.send(owner.latest,Game.Action.PAUSE,Game.Zone.MISS));
            assertTrue(owner.next().paused);
            assertTrue(guest.next().paused);
            guest.disconnect();
            assertTrue(owner.next().paused);
            assertTrue(guest.next().paused);
            runner.runOnMainSync(() -> assertTrue(owner.latest.paused));
            assertEquals(2,owner.interruptions);
            runner.runOnMainSync(() -> owner.link.send(owner.latest,Game.Action.RESUME,Game.Zone.MISS));
            assertFalse(owner.next().paused);
            assertFalse(guest.next().paused);
            // Expire the actual round without sleeping for the three-minute match.
            var field=RoomLink.class.getDeclaredField("judge");
            field.setAccessible(true);
            Referee referee=(Referee)field.get(owner.link);
            var start=Referee.class.getDeclaredField("begin");
            start.setAccessible(true);
            start.setDouble(referee,Game.clock()-Game.DURATION-1);
            runner.runOnMainSync(owner.link::tick);
            assertEquals(Game.Phase.FINISHED,owner.next().phase);
            assertEquals(Game.Phase.FINISHED,guest.next().phase);
            runner.runOnMainSync(() -> android.os.SystemClock.sleep(3200));
            runner.runOnMainSync(() -> owner.link.send(owner.latest,Game.Action.READY,Game.Zone.MISS));
            owner.next();
            guest.next();
            runner.runOnMainSync(() -> guest.link.send(guest.latest,Game.Action.READY,Game.Zone.MISS));
            assertEquals(Game.Phase.COUNTDOWN,owner.next().phase);
            assertEquals(2,guest.next().round);
            Thread.sleep(5200);
            runner.runOnMainSync(owner.link::tick);
            assertEquals(Game.Phase.LIVE,owner.next().phase);
            assertEquals(Game.Phase.LIVE,guest.next().phase);
            assertEquals(2,owner.interruptions);
            assertEquals(2,guest.interruptions);

        } finally {
            runner.runOnMainSync(() -> { guest.link.close(); owner.link.close(); });
        }
    }
}
