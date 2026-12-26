package design.st651102064101.games.popback;

// Matches Core/WeaponMotion.swift. Shot events extend one burst, while
// the barrel angle survives a release, a restart or a reload transition.
final class RotaryMotion {
    enum Clip {
        IDLE(199./60), EQUIP(.92), WALK(1.30), SPRINT(134./60),
        SPIN_UP(.32), FIRE(16./60), BRAKE(.54), RELOAD(Game.Weapon.MINI.reload),
        INSPECT(9.65), STOW(.54);
        final double seconds;
        Clip(double seconds) { this.seconds=seconds; }
        boolean firing() { return this==SPIN_UP || this==FIRE; }
        boolean cycling() { return this==IDLE || this==WALK || this==SPRINT || this==FIRE; }
    }
    Clip clip=Clip.IDLE;
    double phase,spin;
    float blend=1,aim;
    private double last=Double.NaN,elapsed,fade,speed,sinceShot=10,sinceLoad=10;
    private int inspectID;
    private float raised;
    private boolean automated;

    boolean advance(double now,boolean walking,boolean aimed,boolean paused,boolean reduced,
                    boolean shot,boolean reload,int inspect,boolean sprint) {
        boolean fresh=Double.isNaN(last);
        double dt=fresh ? 0:Math.min(.25,Math.max(0,now-last));
        last=now;
        if (paused || reduced) {
            clip=Clip.IDLE;
            sinceShot=sinceLoad=10;
            elapsed=phase=speed=spin=fade=0;
            blend=1;
            inspectID=inspect;
            raised=aim=(paused || aimed) ? 1:0;
            return false;
        }
        elapsed+=dt;
        sinceShot=shot ? 0:sinceShot+dt;
        sinceLoad=reload ? 0:sinceLoad+dt;
        if (reload) automated=shot;
        if (shot && !reload) sinceLoad=10;
        if (fresh) raised=aimed ? 1:0;
        boolean moving=walking && !aimed;
        Clip rest=moving ? (sprint ? Clip.SPRINT:Clip.WALK):Clip.IDLE;
        double delay=automated ? .10:0;
        boolean loading=sinceLoad>=delay && sinceLoad<Clip.RELOAD.seconds;
        Clip next=clip;
        if (loading) next=Clip.RELOAD;
        else if (sinceShot<.13) {
            if (!clip.firing()) next=Clip.SPIN_UP;
            else if (elapsed>=Clip.SPIN_UP.seconds && clip==Clip.SPIN_UP) next=Clip.FIRE;
        } else if (clip.firing()) next=Clip.BRAKE;
        else if (inspectID!=inspect && !aimed) next=Clip.INSPECT;
        else if (fresh && !aimed) next=Clip.EQUIP;
        else if (clip==Clip.INSPECT && elapsed>=clip.seconds && !aimed && !moving) next=Clip.STOW;
        else if (clip==Clip.STOW && elapsed>=clip.seconds && !aimed && !moving) next=Clip.EQUIP;
        else if (clip.cycling() || clip==Clip.RELOAD || elapsed>=clip.seconds ||
                ((clip==Clip.EQUIP || clip==Clip.INSPECT || clip==Clip.STOW) && (aimed || moving))) next=rest;
        inspectID=inspect;
        boolean changed=next!=clip;
        if (changed) {
            fade=fresh || next==Clip.FIRE ? 0:next==Clip.SPIN_UP ? .055:next==Clip.BRAKE ? .072:.14;
            elapsed=next==Clip.FIRE ? elapsed-Clip.SPIN_UP.seconds:0;
            clip=next;
        }
        blend=fade>0 ? (float)Math.min(1,elapsed/fade):1;
        if (loading) phase=(sinceLoad-delay)/(clip.seconds-delay);
        else {
            phase=elapsed/clip.seconds;
            if (clip.cycling()) phase%=1;
        }
        phase=Math.min(1,Math.max(0,phase));
        raised=Math.min(1,Math.max(0,raised+(float)dt*(aimed && !loading ? 6:-6)));
        aim=raised*raised*(3-2*raised);
        double old=speed;
        speed=Math.min(1,Math.max(0,speed+dt*(clip.firing() ? 7.5:-2.8)));
        spin=(spin+.5*(old+speed)*dt*2*Math.PI/(6*Game.Weapon.MINI.intervalMS*.001))%(2*Math.PI);
        return changed;
    }
}
