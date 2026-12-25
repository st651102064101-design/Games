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
            assertTrue(game.myScan());
            var local = new RoomSpace.Point(-12,8,53,288,22,-1);
            instrumentation.runOnMainSync(() -> link.position(local));
            assertEquals(new RoomSpace.Point(3,7,-16,290,-18,180),positions.poll(4,TimeUnit.SECONDS));
            act(Game.Action.VERIFIED, Game.Zone.MISS);
            next();
            assertTrue(game.friend.ready());
            act(Game.Action.READY, Game.Zone.MISS);
            assertEquals(Game.Phase.COUNTDOWN, game.phase);
            next();
            assertEquals(Game.Phase.LIVE, game.phase);
            for (int ammo = 5; ammo >= 0; ammo--) {
                assertFalse(game.active);
                act(Game.Action.FIRE, Game.Zone.HEAD);
                assertEquals(Game.Zone.MISS, game.effect.zone());
                assertEquals(100,game.friend.hp());
                assertEquals(ammo,game.me.ammo());
            }
            assertTrue(game.me.reloading());
            next();
            assertEquals(6,game.me.ammo());
            act(Game.Action.HELD,Game.Zone.MISS);
            assertTrue(game.active);
            act(Game.Action.FLAT,Game.Zone.MISS);
            assertFalse(game.active);
            act(Game.Action.HELD,Game.Zone.MISS);
            assertTrue(game.active);
            int hp = 100;
            for (Game.Zone zone : new Game.Zone[]{Game.Zone.HEAD,Game.Zone.ARM,Game.Zone.LEG,Game.Zone.TORSO}) {
                instrumentation.runOnMainSync(() -> link.send(game,Game.Action.HELD,Game.Zone.MISS));
                act(Game.Action.FIRE,zone);
                assertEquals(zone,game.effect.zone());
                if (zone == Game.Zone.HEAD) {
                    next();
                    assertEquals(Game.Zone.LEG,game.effect.zone());
                    assertEquals(Game.Action.FIRE,game.trigger());
                }
                next();
                hp = Math.max(0,hp-zone.damage);
                assertEquals(hp,game.friend.hp());
                assertEquals(88,game.me.hp());
                if (zone == Game.Zone.HEAD) {
                    // Drop the test connection after both hit reports arrived. The
                    // host advances once for the pause, once for the new snapshot.
                    var socket = RoomLink.class.getDeclaredField("socket");
                    socket.setAccessible(true);
                    ((java.net.Socket)socket.get(link)).close();
                    next(2);
                    assertTrue(game.paused);
                    assertFalse(game.active);
                    assertEquals(50,game.friend.hp());
                    assertEquals(88,game.me.hp());
                    assertEquals(5,game.me.ammo());
                    assertEquals(5,game.friend.ammo());
                    act(Game.Action.RESUME,Game.Zone.MISS);
                    assertFalse(game.paused);
                    assertFalse(game.active);
                    act(Game.Action.HELD,Game.Zone.MISS);
                    assertTrue(game.active);
                }
            }
            assertEquals(Game.Phase.FINISHED,game.phase);
            assertTrue(game.won);
            next();
            act(Game.Action.READY,Game.Zone.MISS);
            assertEquals(2,game.round);
            assertEquals(Game.Phase.COUNTDOWN,game.phase);
            assertEquals(100,game.friend.hp());
            assertEquals(6,game.me.ammo());
        } finally {
            instrumentation.runOnMainSync(link::close);
        }
    }
}
