package design.st651102064101.games.popback;

import java.util.ArrayList;
import java.util.Locale;
import org.json.JSONException;
import org.json.JSONObject;

// Android-hosted manual duel. Times and Codable keys follow Core/Duel.swift.
final class Referee {
    private static final class Player {
        Game.Weapon weapon=Game.Weapon.P17;
        Game.Weapon reserve;
        Game.Weapon[] drops;
        int reserveAmmo;
        int hp = Game.HEALTH, ammo = weapon.capacity;
        double reload, held;
        final Game.FireClock cadence=new Game.FireClock();
        boolean verified=true, ready;
        final ArrayList<Integer> hits = new ArrayList<>();
        JSONObject json() throws JSONException {
            return new JSONObject().put("weapon",weapon.ordinal()).put("drops",Game.Weapon.encodeDrops(drops)).put("reserve",reserve==null?null:reserve.ordinal()).put("reserveAmmo",reserve==null?null:reserveAmmo).put("hp",hp).put("ammo",ammo).put("verified",verified)
                    .put("hits",new org.json.JSONArray(hits)).put("ready",ready)
                    .put("refillAt",reload > 0 ? reload : null);
        }
    }
    private record Bolt(Player target,int amount,double due) {}
    private final java.util.PriorityQueue<Bolt> bolts = new java.util.PriorityQueue<>(java.util.Comparator.comparingDouble(Bolt::due));
    private Player a = new Player(), b = new Player();
    private int revision, round = 1, serial;
    private boolean active, paused;
    private Game.Phase phase = Game.Phase.LOBBY;
    private double begin, pause;
    private JSONObject effect;
    private record Pending(boolean host, Game.Zone zone, double until) {}
    private Pending pending;

    JSONObject cameraFire(boolean host,Game.Action move,Game.Zone zone,double now) throws JSONException {
        Player me=host?a:b, other=host?b:a;
        if(move==Game.Action.FIRE && zone!=Game.Zone.MISS && pending==null && playing() &&
                me.ammo>0 && me.reload==0 && me.hp>0 && other.hp>0 && me.held>now &&
                other.held>0 && now>=other.held && now-other.held<=.12) {
            pending=new Pending(host,zone,Math.min(now+.12,me.held));
            return tick(now);
        }
        return apply(host,move,zone,now);
    }
    private JSONObject finishPending(double now) throws JSONException {
        Pending shot=pending;
        pending=null;
        return apply(shot.host,Game.Action.FIRE,now<=shot.until?shot.zone:Game.Zone.MISS,now);
    }

    private boolean scanning() { return !a.verified || !b.verified; }
    private boolean playing() { return phase == Game.Phase.LIVE && !scanning() && !paused; }
    private void disarm() {
        pending=null;
        a.held = b.held = 0;
        active = false;
        bolts.clear();
    }

    private boolean advance(double now) {
        if (paused) return false;
        boolean dirty = false;
        if (phase == Game.Phase.COUNTDOWN && now >= begin) {
            phase = Game.Phase.LIVE;
            dirty = true;
        }
        if (!playing()) return dirty;
        for (Player p : new Player[]{a,b}) {
            if (p.reload > 0 && p.reload <= now) {
                p.ammo = p.weapon.capacity;
                p.reload = 0;
                dirty = true;
            }
        }
        // Resolve by impact time before expiring the heartbeat on a late frame.
        double heldDeadline = Math.min(a.held,b.held);
        while (!bolts.isEmpty() && bolts.peek().due <= Math.min(now,begin+Game.DURATION)) {
            Bolt hit = bolts.remove();
            int loss = Math.min(hit.target.hp,hit.amount);
            if (loss > 0) hit.target.hits.add(loss);
            hit.target.hp -= loss;
            dirty = true;
        }
        if (active && heldDeadline <= now) {
            active = false;
            dirty = true;
        }
        if ((bolts.isEmpty() && Math.min(a.hp,b.hp) == 0) || now>=begin+Game.DURATION) {
            phase = Game.Phase.FINISHED;
            disarm();
            a.ready = b.ready = false;
            a.reload = b.reload = 0;
            dirty = true;
        }
        return dirty;
    }

    JSONObject snapshot(double now) throws JSONException {
        String winner = phase != Game.Phase.FINISHED || a.hp == b.hp ? null : a.hp > b.hp ? "host" : "guest";
        JSONObject duel = new JSONObject().put("round",round).put("phase",phase.name().toLowerCase(Locale.ROOT))
                .put("a",a.json()).put("b",b.json()).put("active",active).put("winner",winner)
                .put("beginAt",begin).put("drill",false).put("paused",paused).put("pausedAt",paused ? pause : null)
                .put("bolts",new org.json.JSONArray()).put("tracking","searching").put("nextDrillShot",0);
        JSONObject state = new JSONObject().put("duel",duel).put("time",now).put("revision",++revision).put("event",effect);
        effect = null;
        return state;
    }

    JSONObject receive(JSONObject input,double now) throws JSONException {
        if (input.getInt("round") != round || input.getInt("serial") <= serial) return null;
        serial = input.getInt("serial");
        JSONObject move = input.getJSONObject("move");
        if (move.length() != 1) throw new JSONException("Expected one move");
        String name = move.keys().next();
        try {
            if (name.equals("equip")) return equip(false,move.getJSONObject(name).getInt("weapon"),now);
            JSONObject result=cameraFire(false,Game.Action.valueOf(name.toUpperCase(Locale.ROOT)),
                    Game.Zone.valueOf(move.getJSONObject(name).optString("zone","miss").toUpperCase(Locale.ROOT)),now);
            return result==null?null:result.put("inputSerial",serial);
        } catch (IllegalArgumentException invalid) { throw new JSONException("Unknown move"); }
    }

    JSONObject equip(boolean host,int index,double now) throws JSONException {
        if(pending!=null && pending.host==host) pending=null;
        Player p=host?a:b;
        if (phase==Game.Phase.LIVE) {
            boolean dirty=advance(now);
            Game.Weapon next=p.reserve==null && Game.Weapon.isDrop(p.drops,p.weapon,index) ? Game.Weapon.values()[index] : p.reserve;
            if (phase!=Game.Phase.LIVE || paused || !active || a.hp<=0 || b.hp<=0 ||
                    p.reload>0 || p.ammo<=0 || now-begin<8 || (next==null || index!=next.ordinal()))
                return dirty?snapshot(now):null;
            int count=p.reserve==null?next.capacity:p.reserveAmmo;
            p.reserve=p.weapon; p.reserveAmmo=p.ammo;
            p.weapon=next; p.ammo=count;
            return snapshot(now);
        }
        if (p.ready || (phase!=Game.Phase.LOBBY && phase!=Game.Phase.FINISHED) ||
                index<0 || index>=Game.Weapon.values().length) return null;
        p.reserve=null; p.weapon=Game.Weapon.values()[index];
        p.ammo=p.weapon.capacity;
        return snapshot(now);
    }

    JSONObject tick(double now) throws JSONException {
        boolean dirty=advance(now);
        if(pending!=null && now>pending.until) {
            JSONObject result=finishPending(now);
            if(result!=null) return result;
        }
        return dirty?snapshot(now):null;
    }

    JSONObject apply(boolean host, Game.Action move, Game.Zone zone, double now) throws JSONException {
        boolean dirty = advance(now);
        if(move==Game.Action.FLAT || (pending!=null && pending.host==host && move!=Game.Action.HELD)) pending=null;
        Player me = host ? a : b, other = host ? b : a;
        if (move == Game.Action.VERIFIED && scanning() && host == !a.verified && !me.verified) {
            me.verified = true;
            dirty = true;
        } else if (move == Game.Action.READY && !scanning() && !me.ready &&
                (phase == Game.Phase.LOBBY || phase == Game.Phase.FINISHED)) {
            me.ready = true;
            if (a.ready && b.ready) {
                if (phase == Game.Phase.FINISHED) round++;
                Game.Weapon left=a.weapon,right=b.weapon;
                a = new Player(); b = new Player();
                a.weapon=left; b.weapon=right;
                a.drops=Game.Weapon.rollSupply(left); b.drops=Game.Weapon.rollSupply(right);
                a.ammo=left.capacity; b.ammo=right.capacity;
                a.verified = b.verified = true;
                phase = Game.Phase.COUNTDOWN;
                begin = now + 5;
            }
            dirty = true;
        } else if (move == Game.Action.RESUME && paused) {
            paused = false;
            begin += now-pause;
            if (a.reload > 0) a.reload += now-pause;
            if (b.reload > 0) b.reload += now-pause;
            dirty = true;
        } else if (playing() && Math.min(a.hp,b.hp) > 0) {
            switch (move) {
                case PAUSE -> {
                    paused = true;
                    pause = now;
                    disarm();
                    dirty = true;
                }
                case HELD, FLAT -> {
                    me.held = move == Game.Action.HELD ? now+.5 : 0;
                    boolean armed = Math.min(a.held,b.held) > now;
                    dirty |= active != armed;
                    active = armed;
                    if (move == Game.Action.FLAT) bolts.clear();
                    if(pending!=null && (active || now>pending.until)) {
                        JSONObject result=finishPending(now);
                        if(result!=null) return result;
                    }
                }
                case RELOAD, FIRE -> {
                    boolean fire = move == Game.Action.FIRE;
                    if (me.reload > 0 || (fire ? me.ammo == 0 : me.ammo == me.weapon.capacity)) break;
                    JSONObject args = new JSONObject().put("_0",host ? "host" : "guest");
                    if (fire) {
                        if (!me.cadence.accept(me.weapon,now)) break;
                        me.ammo--;
                        if (!active) zone = Game.Zone.MISS;
                        args.put("_1",zone.name().toLowerCase(Locale.ROOT));
                        if (zone != Game.Zone.MISS) bolts.add(new Bolt(other,me.weapon.damage(zone),now+(me.weapon.lob()?.65:.14)));
                    }
                    if (!fire || me.ammo == 0) me.reload = now+me.weapon.reload;
                    effect = new JSONObject().put(fire ? "fire" : "reload",args);
                    dirty = true;
                }
                default -> { }
            }
        }
        return dirty ? snapshot(now) : null;
    }
}
