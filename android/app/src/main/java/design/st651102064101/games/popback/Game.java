package design.st651102064101.games.popback;

import android.os.SystemClock;
import org.json.JSONException;
import org.json.JSONObject;
import java.util.Locale;

// iPhone owns the clock, ammo, damage and round transitions. Android is always side b.
final class Game {
    enum Phase { LOBBY, COUNTDOWN, LIVE, FINISHED }
    enum Action { READY, FIRE, COUNTER, RELOAD }
    record Player(int hp, int ammo, boolean ready, boolean reloading, double canFireAt) {
        Player(JSONObject p) throws JSONException {
            this(p.getInt("hp"), p.getInt("ammo"), p.getBoolean("ready"),
                 !p.isNull("refillAt"), p.getDouble("canFireAt"));
            if (hp < 0 || hp > 5 || ammo < 0 || ammo > 6) throw new JSONException("Player range");
        }
    }
    record Effect(String type, boolean mine, boolean locked) {}
    final int revision, round;
    final double time, beginAt, started;
    final Phase phase;
    final Player me, friend;
    final boolean defending, waiting, won;
    final Effect effect;

    Game(JSONObject state) throws JSONException {
        revision = state.getInt("revision");
        time = state.getDouble("time");
        JSONObject duel = state.getJSONObject("duel");
        round = duel.getInt("round");
        beginAt = duel.getDouble("beginAt");
        phase = Phase.valueOf(duel.getString("phase").toUpperCase(Locale.ROOT));
        me = new Player(duel.getJSONObject("b"));
        friend = new Player(duel.getJSONObject("a"));
        won = "guest".equals(duel.optString("winner"));
        JSONObject incoming = duel.optJSONObject("incoming");
        defending = incoming != null && "guest".equals(incoming.getString("target"));
        waiting = incoming != null && !defending;
        started = incoming == null ? 0 : incoming.getDouble("started");
        JSONObject event = state.optJSONObject("event");
        if (event != null) {
            String type = event.keys().next();
            JSONObject args = event.getJSONObject(type);
            effect = new Effect(type, "guest".equals(args.getString("_0")), args.optBoolean("_1"));
        } else {
            effect = null;
        }
    }

    static double clock() { return SystemClock.elapsedRealtimeNanos() / 1e9; }

    boolean canCounter(double now) {
        return defending && now >= started + .55 && now < started + 1.35 && !me.reloading();
    }

    Action trigger(double now) {
        if (phase != Phase.LIVE || me.reloading() || waiting) return null;
        if (defending) return canCounter(now) ? Action.COUNTER : null;
        if (now < me.canFireAt()) return null;
        return me.ammo() == 0 ? Action.RELOAD : Action.FIRE;
    }

    boolean canReload(double now) {
        return phase == Phase.LIVE && !me.reloading() && !defending && !waiting
            && me.ammo() < 6 && now >= me.canFireAt();
    }

    // Swift Codable encodes unlabeled associated values as "_0", "_1", ...
    String input(int serial, Action move, boolean locked) {
        try {
            JSONObject args = new JSONObject();
            if (move == Action.FIRE) args.put("locked", locked);
            JSONObject action = new JSONObject().put(move.name().toLowerCase(Locale.ROOT), args);
            JSONObject request = new JSONObject().put("round", round).put("serial", serial).put("move", action);
            return new JSONObject().put("input", new JSONObject().put("_0", request)).toString();
        } catch (JSONException impossible) {
            throw new AssertionError(impossible);
        }
    }
}
