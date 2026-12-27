package design.st651102064101.games.popback;

import android.app.Instrumentation;
import android.graphics.BitmapFactory;
import androidx.test.platform.app.InstrumentationRegistry;
import org.junit.Test;
import java.io.File;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import static org.junit.Assert.*;
import static org.junit.Assume.assumeTrue;

public class CrossplayTest implements RoomLink.Listener {
    private final Instrumentation instrumentation = InstrumentationRegistry.getInstrumentation();
    private final LinkedBlockingQueue<Object> events = new LinkedBlockingQueue<>();
    private RoomLink link;
    private Game game;
    private final LinkedBlockingQueue<RoomSpace.Point> positions = new LinkedBlockingQueue<>();
    @Override public void position(RoomSpace.Point point,double at) { positions.add(point); }

    public void update(Game state, double receivedAt) { events.add(state); }
    public void failed(String reason) { events.add(reason); }

    private void next() throws Exception { next(1); }

    private void next(int revisions) throws Exception {
        Object value = events.poll(26, TimeUnit.SECONDS);
        if (value instanceof String reason) fail(reason);
        assertNotNull("No snapshot", value);
        Game state = (Game)value;
        assertEquals(game == null ? 1 : game.revision + revisions, state.revision);
        game = state;
    }

    private void act(Game.Action move, Game.Zone zone) throws Exception {
        instrumentation.runOnMainSync(() -> link.send(game, move, zone));
        next();
    }

    private void interruptRoom() throws Exception {
        // Drop only the test socket. The production listener must restore
        // the same room and advance once for pause and once for the snapshot.
        var socket = RoomLink.class.getDeclaredField("socket");
        socket.setAccessible(true);
        long start=android.os.SystemClock.elapsedRealtime();
        ((java.net.Socket)socket.get(link)).close();
        next(2);
        long delay=android.os.SystemClock.elapsedRealtime()-start;
        android.util.Log.i("PopbackTest","Reconnect ms "+delay);
        assertTrue("Reconnect "+delay+" ms",delay<3000);
        assertTrue(game.paused);
        assertFalse(game.active);
    }

    private void photoExchange() throws Exception {
        var context=instrumentation.getTargetContext();
        File desk=new File(context.getCacheDir(),"test-table.jpg");
        File person=new File(context.getCacheDir(),"test-pose.jpg");
        assertTrue(desk.isFile() && person.isFile());
        File[] frames={desk,person,person,desk,person,desk};
        boolean heavy="1".equals(InstrumentationRegistry.getArguments().getString("minigun"));
        var weapon=heavy ? Game.Weapon.MINI:Game.Weapon.P17;
        int capacity=heavy ? 99:17;
        int[] health=heavy ? new int[]{500,481,462,462,443,443}:new int[]{500,475,450,450,425,425};
        next();
        if (heavy) {
            assertEquals(weapon,game.friend.weapon());
            instrumentation.runOnMainSync(() -> link.send(game,Game.Action.EQUIP,Game.Zone.MISS,weapon.ordinal()));
            next();
            next();
        }
        assertEquals(weapon,game.me.weapon());
        assertEquals(weapon,game.friend.weapon());
        assertTrue(game.friend.ready());
        act(Game.Action.READY,Game.Zone.MISS);
        assertEquals(Game.Phase.COUNTDOWN,game.phase);
        next();
        assertEquals(Game.Phase.LIVE,game.phase);
        try (var detector=new Sight.Detector(context)) {
            for (int i=0;i<frames.length;i++) {
                if (i==2) {
                    interruptRoom();
                    assertEquals(health[i-1],game.friend.hp());
                    assertEquals(health[i-1],game.me.hp());
                    assertEquals(capacity-i,game.me.ammo());
                    assertEquals(capacity-i,game.friend.ammo());
                    act(Game.Action.RESUME,Game.Zone.MISS);
                    assertFalse(game.paused);
                    assertFalse(game.active);
                }
                Game.Zone shot=SightTest.classify(detector,frames[i],10+i*.4);
                assertEquals(frames[i]==desk ? Game.Zone.MISS:Game.Zone.TORSO,shot);
                if (!game.active) act(Game.Action.HELD,Game.Zone.MISS);
                else instrumentation.runOnMainSync(() -> link.send(game,Game.Action.HELD,Game.Zone.MISS));
                assertTrue(game.active);
                act(Game.Action.FIRE,shot);
                assertTrue(game.effect.mine());
                assertEquals(shot,game.effect.zone());
                next();
                assertFalse(game.effect.mine());
                assertEquals(shot,game.effect.zone());
                next();
                assertEquals(health[i],game.friend.hp());
                assertEquals(health[i],game.me.hp());
                assertEquals(capacity-1-i,game.me.ammo());
                assertEquals(capacity-1-i,game.friend.ammo());
            }
            assertArrayEquals(heavy ? new int[]{19,19,19}:new int[]{25,25,25},game.hits);
        }
    }

    @Test public void joinAppleHost() throws Exception {
        File qr = new File(instrumentation.getTargetContext().getCacheDir(), "test-room.png");
        assumeTrue("Use test/crossplay.sh for the Apple host", qr.exists());
        Room room = new Scanner().scan(BitmapFactory.decodeFile(qr.getPath()));
        assertNotNull(room);
        instrumentation.runOnMainSync(() -> {
            link = new RoomLink(instrumentation.getTargetContext(), room, this);
            String port = InstrumentationRegistry.getArguments().getString("emulatorPort");
            if (port == null) link.join();
            else new Thread(() -> {
                try {
                    link.connect(java.util.List.of(java.net.InetAddress.getByName("10.0.2.2")),Integer.parseInt(port));
                } catch (Exception error) { failed(error.toString()); }
            }).start();
        });
        try {
            next();
            assertFalse(game.myScan());
            if ("yes".equals(InstrumentationRegistry.getArguments().getString("photoExchange"))) {
                photoExchange();
                return;
            }
            var local = new RoomSpace.Point(-12,8,53,288,22,-1);
            instrumentation.runOnMainSync(() -> link.position(local));
            assertEquals(new RoomSpace.Point(3,7,-16,290,-18,180),positions.poll(4,TimeUnit.SECONDS));
            instrumentation.runOnMainSync(() -> link.send(game,Game.Action.EQUIP,Game.Zone.MISS,1));
            next();
            next();
            assertTrue(game.friend.ready());
            act(Game.Action.READY, Game.Zone.MISS);
            assertEquals(Game.Phase.COUNTDOWN, game.phase);
            next();
            assertEquals(Game.Phase.LIVE, game.phase);
            for (int ammo = 11; ammo >= 0; ammo--) {
                assertFalse(game.active);
                act(Game.Action.FIRE, Game.Zone.HEAD);
                assertEquals(Game.Zone.MISS, game.effect.zone());
                assertEquals(500,game.friend.hp());
                assertEquals(ammo,game.me.ammo());
            }
            assertTrue(game.me.reloading());
            next();
            assertEquals(12,game.me.ammo());
            act(Game.Action.HELD,Game.Zone.MISS);
            assertTrue(game.active);
            act(Game.Action.FLAT,Game.Zone.MISS);
            assertFalse(game.active);
            act(Game.Action.HELD,Game.Zone.MISS);
            assertTrue(game.active);
            int hp = 500;
            for (Game.Zone zone : new Game.Zone[]{Game.Zone.HEAD,Game.Zone.ARM,Game.Zone.LEG,Game.Zone.TORSO,
                    Game.Zone.HEAD,Game.Zone.HEAD,Game.Zone.HEAD,Game.Zone.HEAD,Game.Zone.HEAD,Game.Zone.HEAD}) {
                instrumentation.runOnMainSync(() -> link.send(game,Game.Action.HELD,Game.Zone.MISS));
                act(Game.Action.FIRE,zone);
                assertEquals(zone,game.effect.zone());
                if (hp==500) {
                    next();
                    assertEquals(Game.Zone.LEG,game.effect.zone());
                    assertEquals(Game.Action.FIRE,game.trigger());
                }
                next();
                hp = Math.max(0,hp-game.me.weapon().damage(zone));
                assertEquals(hp,game.friend.hp());
                assertEquals(488,game.me.hp());
                if (hp==436) {
                    int attempts=Integer.parseInt(InstrumentationRegistry.getArguments().getString("reconnects","1"));
                    assertTrue(attempts>=1 && attempts<=100);
                    for (int attempt=0;attempt<attempts;attempt++) {
                        interruptRoom();
                        assertEquals(436,game.friend.hp());
                        assertEquals(488,game.me.hp());
                        assertEquals(11,game.me.ammo());
                        assertEquals(16,game.friend.ammo());
                        act(Game.Action.RESUME,Game.Zone.MISS);
                        assertFalse(game.paused);
                        assertFalse(game.active);
                        act(Game.Action.HELD,Game.Zone.MISS);
                        assertTrue(game.active);
                    }
                }
            }
            assertEquals(Game.Phase.FINISHED,game.phase);
            assertTrue(game.won);
            next();
            act(Game.Action.READY,Game.Zone.MISS);
            assertEquals(2,game.round);
            assertEquals(Game.Phase.COUNTDOWN,game.phase);
            assertEquals(500,game.friend.hp());
            assertEquals(12,game.me.ammo());
        } finally {
            instrumentation.runOnMainSync(link::close);
        }
    }
}
