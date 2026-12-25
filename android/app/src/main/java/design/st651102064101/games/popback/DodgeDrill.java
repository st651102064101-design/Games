package design.st651102064101.games.popback;

// One stationary camera, one visible player. Only camera samples can request a shot.
final class DodgeDrill {
    private static final double LOCK_SECONDS = .65;
    private static final double INTERVAL = 1.25;
    private static final double FRAME_GAP = .35;
    private double since = Double.NaN, previous = Double.NEGATIVE_INFINITY;
    private Sight last;
    private double next = 0;
    private double received = Double.NEGATIVE_INFINITY;
    private Game.Action status = Game.Action.SEARCHING;

    void reset() {
        status = Game.Action.SEARCHING;
        since = Double.NaN;
        previous = Double.NEGATIVE_INFINITY;
        last=null;
        next = 0;
        received = Double.NEGATIVE_INFINITY;
    }

    Game.Action status() { return status; }

    // A frame may age out while the camera is processing the next one. Use
    // delivery gaps for the watchdog, but always use exposure time for hits.
    boolean expired(double now) {
        return status != Game.Action.SEARCHING && now - received > FRAME_GAP;
    }

    boolean sample(Game game, Sight sight, boolean upright, double now) {
        received = now;
        if (!game.drill || !game.active || !upright || game.paused || game.scanning() ||
                game.phase != Game.Phase.LIVE || !sight.fresh(now)) {
            status = Game.Action.SEARCHING;
            since = Double.NaN;
            return false;
        }
        if (sight.zone() == Game.Zone.MISS) {
            status = Game.Action.VISIBLE;
            since = Double.NaN;
            return false;
        }
        status = Game.Action.LOCKED;
        if (sight.capturedAt() <= previous) return false;
        if (Double.isNaN(since) || sight.capturedAt()-previous > FRAME_GAP ||
                last==null || last.confirmed(sight,false)==Game.Zone.MISS) since = sight.capturedAt();
        last=sight;
        previous = sight.capturedAt();
        if (previous-since < LOCK_SECONDS || now < next || game.trigger() == null) return false;
        next = now + INTERVAL;
        return true;
    }
}
