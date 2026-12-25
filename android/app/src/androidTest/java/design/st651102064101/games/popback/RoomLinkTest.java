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
        public void update(Game state, double at) { events.add(state); }
        public void failed(String reason) { events.add(reason); }
        Game next() throws Exception {
            Object item = events.poll(24,TimeUnit.SECONDS);
            if (item instanceof String error) fail(error);
            assertNotNull("No snapshot from Android owner",item);
            return (Game)item;
        }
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
            assertTrue(first.myScan());
            assertFalse(guest.next().myScan());
            runner.runOnMainSync(() -> owner.link.send(first,Game.Action.VERIFIED,Game.Zone.MISS));
            Game second = guest.next();
            assertTrue(second.myScan());
            assertTrue(owner.next().scanning());
            runner.runOnMainSync(() -> guest.link.send(second,Game.Action.VERIFIED,Game.Zone.MISS));
            assertFalse(owner.next().scanning());
            assertFalse(guest.next().scanning());
        } finally {
            runner.runOnMainSync(() -> { guest.link.close(); owner.link.close(); });
        }
    }
}
