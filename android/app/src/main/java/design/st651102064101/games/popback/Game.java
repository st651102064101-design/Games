package design.st651102064101.games.popback;

import android.os.SystemClock;
import org.json.JSONException;
import org.json.JSONObject;
import java.util.Locale;

// Each client maps the authoritative snapshot to its own side.
final class Game {
    enum Phase { LOBBY, COUNTDOWN, LIVE, FINISHED }
    enum Action { VERIFIED, RESCAN, READY, HELD, FLAT, FIRE, RELOAD, PAUSE, RESUME, SEARCHING, VISIBLE, LOCKED }
    enum Zone {
        MISS("",0), HEAD("หัว",50), TORSO("ตัว",25), ARM("แขน",15), LEG("ขา",12);
        final String title;
        final int damage;
        Zone(String name, int amount) { title = name; damage = amount; }
    }
    record Player(int hp, int ammo, boolean ready, boolean reloading, boolean verified) {
        Player(JSONObject p) throws JSONException {
            this(p.getInt("hp"), p.getInt("ammo"), p.getBoolean("ready"),
                 !p.isNull("refillAt"), p.getBoolean("verified"));
            if (hp < 0 || hp > 100 || ammo < 0 || ammo > 6) throw new JSONException("Player range");
        }
    }
    record Effect(String type, boolean mine, Zone zone) {}
    final int revision, round;
    final double time, beginAt, pausedAt;
    final boolean host;
    final Phase phase;
    final Player me, friend;
    final int[] hits;
    final boolean won, draw, active, drill, paused;
    final Effect effect;

    Game(JSONObject state) throws JSONException { this(state,false); }
    Game(JSONObject state, boolean host) throws JSONException {
        this.host = host;
        revision = state.getInt("revision");
        time = state.getDouble("time");
        JSONObject duel = state.getJSONObject("duel");
        drill = duel.optBoolean("drill",false);
        pausedAt = duel.optDouble("pausedAt",time);
        paused = duel.optBoolean("paused",false);
        active = duel.optBoolean("active",false);
        round = duel.getInt("round");
        beginAt = duel.getDouble("beginAt");
        phase = Phase.valueOf(duel.getString("phase").toUpperCase(Locale.ROOT));
        me = new Player(duel.getJSONObject(host ? "a" : "b"));
        friend = new Player(duel.getJSONObject(host ? "b" : "a"));
        org.json.JSONArray damage = duel.getJSONObject(host ? "b" : "a").optJSONArray("hits");
        hits = new int[damage == null ? 0 : damage.length()];
        for (int j=0; j<hits.length; j++) hits[j] = damage.getInt(j);
        won = (host ? "host" : "guest").equals(duel.optString("winner"));
        draw = phase == Phase.FINISHED && me.hp() == 0 && friend.hp() == 0;
        JSONObject event = state.optJSONObject("event");
        if (event != null) {
            if (event.length() != 1) throw new JSONException("Expected one event");
            String type = event.keys().next();
            JSONObject args = event.getJSONObject(type);
            effect = new Effect(type, (host ? "host" : "guest").equals(args.getString("_0")), Zone.valueOf(args.optString("_1","miss").toUpperCase(Locale.ROOT)));
        } else {
            effect = null;
        }
    }

    static double clock() { return SystemClock.elapsedRealtimeNanos() / 1e9; }

    boolean scanning() { return !me.verified() || !friend.verified(); }
    boolean myScan() { return !me.verified() && (host || friend.verified()); }

    Action trigger() {
        if (paused || phase != Phase.LIVE || scanning() || me.hp() == 0 || friend.hp() == 0 ||
                me.reloading() || me.ammo() == 0) return null;
        return Action.FIRE;
    }
    boolean canReload() { return trigger() != null && me.ammo() < 6; }

    // Swift Codable encodes unlabeled associated values as "_0", "_1", ...
    String input(int serial, Action move, Zone zone) {
        try {
            JSONObject args = new JSONObject();
            if (move == Action.FIRE) args.put("zone", zone.name().toLowerCase(Locale.ROOT));
            JSONObject action = new JSONObject().put(move.name().toLowerCase(Locale.ROOT), args);
            JSONObject request = new JSONObject().put("round", round).put("serial", serial).put("move", action);
            return new JSONObject().put("input", new JSONObject().put("_0", request)).toString();
        } catch (JSONException impossible) {
            throw new AssertionError(impossible);
        }
    }
}
