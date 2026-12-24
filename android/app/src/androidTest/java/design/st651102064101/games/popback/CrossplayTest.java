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

    public void update(Game state, double receivedAt) { events.add(state); }
    public void failed(String reason) { events.add(reason); }

    private void next() throws Exception {
        Object value = events.poll(26, TimeUnit.SECONDS);
        if (value instanceof String reason) fail(reason);
        assertNotNull("No snapshot", value);
        Game state = (Game)value;
        assertEquals(game == null ? 1 : game.revision + 1, state.revision);
        game = state;
    }

    private void act(Game.Action move, boolean lock) throws Exception {
        instrumentation.runOnMainSync(() -> link.send(game, move, lock));
        next();
    }

    @Test public void joinAppleHost() throws Exception {
        File qr = new File(instrumentation.getTargetContext().getCacheDir(), "test-room.png");
        assumeTrue("Use test/crossplay.sh for the Apple host", qr.exists());
        Room room = new Scanner().scan(BitmapFactory.decodeFile(qr.getPath()));
        assertNotNull(room);
        instrumentation.runOnMainSync(() -> {
            link = new RoomLink(instrumentation.getTargetContext(), room, this);
            link.join();
        });
        try {
            next();
            assertTrue(game.friend.ready());
            act(Game.Action.READY, false);
            assertEquals(Game.Phase.COUNTDOWN, game.phase);
            next();
            assertEquals(Game.Phase.LIVE, game.phase);
            act(Game.Action.FIRE, false);
            assertFalse(game.waiting);
            assertEquals(5, game.me.ammo());
            act(Game.Action.RELOAD, false);
            assertTrue(game.me.reloading());
            next();
            assertEquals(6, game.me.ammo());
            next();
            assertTrue(game.defending);
            assertNull(game.trigger(game.started + .4));
            assertEquals(Game.Action.COUNTER, game.trigger(game.started + .65));
            assertNull(game.trigger(game.started + 1.36));
            act(Game.Action.COUNTER, false);
            assertEquals("reflect", game.effect.type());
            assertEquals(4, game.friend.hp());
            for (int hp = 3; hp >= 0; hp--) {
                act(Game.Action.FIRE, true);
                assertTrue(game.waiting);
                assertTrue(game.effect.mine() && game.effect.locked());
                next();
                assertEquals(hp, game.friend.hp());
            }
            assertEquals(Game.Phase.FINISHED, game.phase);
            assertTrue(game.won);
            next();
            act(Game.Action.READY, false);
            assertEquals(2, game.round);
            assertEquals(Game.Phase.COUNTDOWN, game.phase);
            assertEquals(5, game.friend.hp());
            assertEquals(6, game.me.ammo());
        } finally {
            instrumentation.runOnMainSync(link::close);
        }
    }
}
