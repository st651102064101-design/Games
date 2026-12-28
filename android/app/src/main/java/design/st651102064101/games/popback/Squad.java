package design.st651102064101.games.popback;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.util.ArrayList;
import java.util.Locale;

// Mirrors Squad in Core/Duel.swift. One separately authenticated connection per seat.
final class Squad {
    static final String[] COLORS={"แดง","น้ำเงิน","เหลือง","เขียว"};
    private static final class Member {
        Game.Weapon weapon=Game.Weapon.P17;
        Game.Weapon reserve;
        Game.Weapon[] drops;
        int reserveAmmo;
        int hp=Game.HEALTH, ammo=weapon.capacity, serial;
        boolean ready,active;
        double refill,held;
        final Game.FireClock cadence=new Game.FireClock();
        final ArrayList<Integer> hits=new ArrayList<>();
        JSONObject json() throws JSONException {
            return new JSONObject().put("weapon",weapon.ordinal()).put("drops",Game.Weapon.encodeDrops(drops)).put("reserve",reserve==null?null:reserve.ordinal()).put("reserveAmmo",reserve==null?null:reserveAmmo).put("hp",hp).put("ammo",ammo)
                .put("hits",new JSONArray()).put("ready",ready).put("verified",true).put("refillAt",refill>0?refill:null);
        }
    }
    private record Shot(int from,int target,int damage,double due) {}
    private final ArrayList<Shot> shots=new ArrayList<>();
    private final Member[] players;
    private Game.Phase phase=Game.Phase.LOBBY;
    int mask=1;
    private int revision, round=1, winner=-1, source=-1;
    private int target=-1;
    private Game.Zone effect;
    private double start,pause=-1;
    Squad(int size) {
        if (size<3 || size>4) throw new IllegalArgumentException();
        players=new Member[size];
        for(int i=0;i<size;i++) players[i]=new Member();
    }
    boolean full() { return mask==(1<<players.length)-1; }
    void connect(int seat,boolean online,double now) {
        if (online) {
            mask|=1<<seat;
            if (full() && phase==Game.Phase.COUNTDOWN && pause>=0) {
                start=now+5;
                pause=-1;
            }
        }
        else {
            mask&=~(1<<seat);
            if (phase==Game.Phase.LIVE || phase==Game.Phase.COUNTDOWN) freeze(now);
            else players[seat].ready=false;
        }
    }
    private void freeze(double now) {
        if (pause<0) pause=now;
        shots.clear();
        for(Member p:players) { p.held=0; p.active=false; }
    }
    boolean receive(int seat,JSONObject input,double now) throws JSONException {
        if (input.getInt("round")!=round || input.getInt("serial")<=players[seat].serial) return false;
        players[seat].serial=input.getInt("serial");
        var move=input.getJSONObject("move");
        String name=move.keys().next();
        var args=move.getJSONObject(name);
        try {
            return apply(seat,Game.Action.valueOf(name.toUpperCase(Locale.ROOT)),
                Game.Zone.valueOf(args.optString("zone","miss").toUpperCase(Locale.ROOT)),
                args.optInt(name.equals("equip")?"weapon":"target",-1),now);
        } catch(IllegalArgumentException e) { return false; }
    }
    boolean apply(int seat,Game.Action action,Game.Zone zone,int arg,double now) {
        boolean changed=tick(now);
        if ((mask&(1<<seat))==0) return changed;
        Member p=players[seat];
        if (phase==Game.Phase.LOBBY || phase==Game.Phase.FINISHED) {
            if (action==Game.Action.EQUIP && !p.ready && arg>=0 && arg<Game.Weapon.values().length) {
                p.reserve=null; p.weapon=Game.Weapon.values()[arg]; p.ammo=p.weapon.capacity;
                return true;
            }
            if (action!=Game.Action.READY || !full() || p.ready) return changed;
            p.ready=true;
            for(Member m:players) if(!m.ready) return true;
            if(phase==Game.Phase.FINISHED) round++;
            for(Member m:players) {
                m.reserve=null; m.drops=Game.Weapon.rollSupply(m.weapon); m.refill=0; m.hp=Game.HEALTH; m.ammo=m.weapon.capacity; m.hits.clear(); m.cadence.reset(); m.ready=false;
            }
            winner=-1;
            phase=Game.Phase.COUNTDOWN;
            start=now+5;
            return true;
        }
        if (action==Game.Action.RESUME && pause>=0 && full()) {
            start+=now-pause;
            for(Member m:players) if(m.refill>0) m.refill+=now-pause;
            pause=-1;
            return true;
        }
        if(phase!=Game.Phase.LIVE || pause>=0 || !full()) return changed;
        if(action==Game.Action.PAUSE) { freeze(now); return true; }
        if(p.hp<=0) return changed;
        switch(action) {
            case EQUIP -> {
                Game.Weapon next=p.reserve==null && Game.Weapon.isDrop(p.drops,p.weapon,arg) ? Game.Weapon.values()[arg] : p.reserve;
                if (!p.active || p.refill>0 || p.ammo<=0 || now-start<8 || (next==null || arg!=next.ordinal())) return changed;
                int count=p.reserve==null?next.capacity:p.reserveAmmo;
                p.reserve=p.weapon; p.reserveAmmo=p.ammo;
                p.weapon=next; p.ammo=count;
                return true;
            }
            case HELD, FLAT -> {
                if(action==Game.Action.FLAT) shots.removeIf(s->s.target==seat || s.from==seat);
                p.held=action==Game.Action.HELD ? now+.5:0;
                return tick(now) || changed;
            }
            case RELOAD -> {
                if(p.refill>0 || p.ammo==p.weapon.capacity) return changed;
                p.refill=now+p.weapon.reload;
                source=seat; effect=null;
            }
            case TAG -> {
                if(!p.active || p.refill>0 || p.ammo==0) return changed;
                if(!p.cadence.accept(p.weapon,now)) return changed;
                if(--p.ammo==0) p.refill=now+p.weapon.reload;
                boolean valid=arg>=0 && arg<players.length && seat%2!=arg%2 && players[arg].held>now
                        && players[arg].hp>0 && zone!=Game.Zone.MISS;
                if(valid) shots.add(new Shot(seat,arg,p.weapon.damage(zone),now+(p.weapon.lob()?.65:.14)));
                source=seat; target=valid?arg:-1; effect=valid?zone:Game.Zone.MISS;
            }
            default -> { return changed; }
        }
        return true;
    }
    boolean tick(double now) {
        if(pause>=0) return false;
        boolean changed=false;
        if(phase==Game.Phase.COUNTDOWN && now>=start) { phase=Game.Phase.LIVE; changed=true; }
        if(phase!=Game.Phase.LIVE) return changed;
        for(Member p:players) if(p.refill>0 && now>=p.refill) {
            p.ammo=p.weapon.capacity; p.refill=0; changed=true;
        }
        var iter=shots.iterator();
        while(iter.hasNext()) {
            Shot s=iter.next();
            Member victim=players[s.target];
            if(s.due>start+Game.DURATION) { iter.remove(); continue; }
            if(s.due>now) continue;
            iter.remove();
            int loss=Math.min(victim.hp,s.damage);
            if(loss>0) { players[s.from].hits.add(loss); victim.hp-=loss; changed=true; }
        }
        int[] hp={0,0};
        for(int i=0;i<players.length;i++) {
            Member p=players[i];
            hp[i%2]+=p.hp;
            boolean enemy=false;
            for(int j=1-i%2;j<players.length;j+=2)
                if(players[j].hp>0 && players[j].held>now) enemy=true;
            boolean armed=enemy && p.hp>0 && p.held>now;
            if(armed!=p.active) { p.active=armed;changed=true; }
        }
        if(((hp[0]==0 || hp[1]==0) && shots.isEmpty()) || now>=start+Game.DURATION) {
            phase=Game.Phase.FINISHED;
            freeze(now); pause=-1;
            int diff=hp[0]*(players.length/2)-hp[1]*((players.length+1)/2);
            winner=diff==0?-1:diff>0?0:1;
            for(Member p:players) { p.ready=false; p.refill=0; }
            changed=true;
        }
        return changed;
    }
    JSONObject[] frames(double now) throws JSONException {
        revision++;
        JSONArray roster=new JSONArray();
        for(Member p:players) roster.put(p.json());
        JSONObject[] result=new JSONObject[players.length];
        for(int i=0;i<players.length;i++) {
            String me=i==0?"host":"guest",other=i==0?"guest":"host";
            int foe=1-i%2;
            for(int j=foe;j<players.length;j+=2) if(players[j].hp>0) { foe=j;break; }
            var enemy=players[foe].json().put("hits",new JSONArray(players[i].hits));
            var duel=new JSONObject().put("round",round).put("phase",phase.name().toLowerCase(Locale.ROOT))
                .put(i==0?"a":"b",players[i].json()).put(i==0?"b":"a",enemy)
                .put("roster",roster).put("seat",i).put("connected",mask)
                .put("active",players[i].active).put("winner",winner<0?null:winner==i%2?me:other)
                .put("beginAt",start).put("drill",false).put("paused",pause>=0).put("pausedAt",pause>=0?pause:null)
                .put("bolts",new JSONArray()).put("tracking","searching").put("nextDrillShot",0);
            result[i]=new JSONObject().put("duel",duel).put("time",now).put("revision",revision);
            if(source>=0) {
                result[i].put("sourceSeat",source).put("targetSeat",target).put("sourceWeapon",players[source].weapon.ordinal());
                var args=new JSONObject().put("_0",i==source?me:other);
                if(effect!=null) args.put("_1",effect.name().toLowerCase(Locale.ROOT));
                result[i].put("event",new JSONObject().put(effect==null?"reload":"fire",args));
            }
        }
        source=-1; target=-1;
        return result;
    }
}
