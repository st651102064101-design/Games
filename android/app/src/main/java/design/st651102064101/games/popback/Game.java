package design.st651102064101.games.popback;

import android.os.SystemClock;
import org.json.JSONException;
import org.json.JSONObject;
import java.util.Locale;

// Each client maps the authoritative snapshot to its own side.
final class Game {
    enum Phase { LOBBY, COUNTDOWN, LIVE, FINISHED }
    enum Action { EQUIP, TAG, VERIFIED, RESCAN, READY, HELD, FLAT, FIRE, RELOAD, PAUSE, RESUME, SEARCHING, VISIBLE, LOCKED }
    enum Zone {
        MISS("",0), HEAD("หัว",50), TORSO("ตัว",25), ARM("แขน",15), LEG("ขา",12);
        final String title;
        final int damage;
        Zone(String name, int amount) { title = name; damage = amount; }
    }
    static final int HEALTH=500, DURATION=180;
    enum Weapon {
        P17("P17",17,25,.9), P12("P12",12,32,.8), RIFLE("Rifle",24,40,1.4),
        M16("M16",30,36,1.5), SMG("SMG",32,21,1.15), SHOTGUN("Shotgun",8,72,1.6), GRENADE("ระเบิด",1,135,2.8);
        final String title;
        final int capacity, power;
        final double reload;
        Weapon(String name,int size,int damage,double seconds) {
            title=name; capacity=size; power=damage; reload=seconds;
        }
        int intervalMS() {
            return switch (this) {
                case P17 -> 220; case P12 -> 260; case RIFLE -> 100; case M16 -> 90;
                case SMG -> 75; case SHOTGUN -> 690; case GRENADE -> 0;
            };
        }
        int ammoBand(int rounds) {
            if (rounds<=1 || 100*rounds<=15*capacity) return 0;
            if (100*rounds<=30*capacity) return 1;
            return 100*rounds<=50*capacity ? 2:3;
        }
        boolean rifle() { return ordinal()>=2 && this!=GRENADE; }
        int damage(Zone zone) { return zone==Zone.MISS ? 0 : this==GRENADE ? power : zone.damage*power/25; }
        Weapon next() { return values()[(ordinal()+1)%values().length]; }
    }
    record Player(int hp, int ammo, boolean ready, boolean reloading, boolean verified, Weapon weapon) {
        private static Weapon weapon(JSONObject p) throws JSONException {
            int id=p.optInt("weapon",0);
            if (id<0 || id>=Weapon.values().length) throw new JSONException("Weapon range");
            return Weapon.values()[id];
        }
        Player(JSONObject p) throws JSONException {
            this(p.getInt("hp"), p.getInt("ammo"), p.getBoolean("ready"),
                 !p.isNull("refillAt"), p.getBoolean("verified"),weapon(p));
            if (hp < 0 || hp > HEALTH || ammo < 0 || ammo > weapon.capacity) throw new JSONException("Player range");
        }
    }
    record Effect(String type, boolean mine, Zone zone) {}
    final int revision, round, seat, connected;
    final Player[] roster;
    boolean teams() { return roster.length>2; }
    boolean enemy(int n) { return n>=0 && n<roster.length && (n%2!=seat%2) && roster[n].hp>0; }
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
        seat=duel.optInt("seat",host?0:1);
        connected=duel.optInt("connected",3);
        org.json.JSONArray players=duel.optJSONArray("roster");
        if (players==null) roster=new Player[0];
        else {
            if (players.length()<3 || players.length()>4 || seat<0 || seat>=players.length()) throw new JSONException("Roster");
            roster=new Player[players.length()];
            for(int j=0;j<roster.length;j++) roster[j]=new Player(players.getJSONObject(j));
        }
        org.json.JSONArray damage = duel.getJSONObject(host ? "b" : "a").optJSONArray("hits");
        hits = new int[damage == null ? 0 : damage.length()];
        for (int j=0; j<hits.length; j++) hits[j] = damage.getInt(j);
        won = (host ? "host" : "guest").equals(duel.optString("winner"));
        draw = phase == Phase.FINISHED && duel.isNull("winner");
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
    boolean canReload() { return trigger() != null && me.ammo() < me.weapon.capacity; }

    // Swift Codable encodes unlabeled associated values as "_0", "_1", ...
    String input(int serial, Action move, Zone zone) { return input(serial,move,zone,-1); }
    String input(int serial, Action move, Zone zone,int argument) {
        try {
            JSONObject args = new JSONObject();
            if (move==Action.EQUIP) args.put("weapon",argument);
            if (move==Action.TAG) args.put("target",argument);
            if (move == Action.FIRE || move==Action.TAG) args.put("zone", zone.name().toLowerCase(Locale.ROOT));
            JSONObject action = new JSONObject().put(move.name().toLowerCase(Locale.ROOT), args);
            JSONObject request = new JSONObject().put("round", round).put("serial", serial).put("move", action);
            return new JSONObject().put("input", new JSONObject().put("_0", request)).toString();
        } catch (JSONException impossible) {
            throw new AssertionError(impossible);
        }
    }
}
