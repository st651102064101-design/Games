package design.st651102064101.games.popback;

// All times use active play seconds. Tracking loss freezes both combat and movement.
final class TrainingRound {
    static final double FLIGHT = .65, LENGTH = 45;
    Game.Weapon weapon,reserve;
    private int reserveAmmo;
    boolean exchange() {
        if(elapsed<8 || finished() || refill>0 || ammo<=0) return false;
        Game.Weapon next=reserve==null?weapon.supply():reserve;
        int count=reserve==null?next.capacity:reserveAmmo;
        reserve=weapon; reserveAmmo=ammo;
        weapon=next; ammo=count;
        return true;
    }
    TrainingRound() { this(Game.Weapon.P17); }
    TrainingRound(Game.Weapon weapon) { this.weapon=weapon; ammo=weapon.capacity; }
    int hp = Game.HEALTH, ammo, score, attacking = -1;
    final int[] health = {50,50,50};
    private double nextWave;
    int wave = 1;
    boolean boss() { return wave == 3; }
    boolean cleared() { return boss() && health[1] == 0; }
    int maxHealth() { return boss() ? 200 : wave == 2 ? 75 : 50; }
    float size() { return boss() ? 1.65f : 1; }
    double windup() { return boss() ? .82 : wave == 2 ? .97 : 1.1; }
    boolean intermission() { return nextWave > 0; }
    private double nextAttack = 2;
    private int cursor;
    double elapsed, launch, impact, refill;
    static final double COUNTDOWN = 5;
    boolean finished() { return hp == 0 || elapsed >= LENGTH || cleared(); }

    float approach() {
        if (attacking < 0) return 0;
        double f = elapsed < launch ? 1+(elapsed-launch)/windup() : 1-(elapsed-launch)/FLIGHT;
        double x = Math.max(0,Math.min(1,f));
        return (float)(x*x*(3-2*x));
    }

    private void resetAttack() {
        attacking = -1;
        nextAttack = elapsed + Math.max(.65,1.6-score*.08);
    }

    void advance(double dt, boolean dodged) {
        if (finished()) return;
        elapsed += dt;
        if (elapsed < 0) return;
        if (finished()) return;
        if (refill > 0 && elapsed >= refill) { ammo = weapon.capacity; refill = 0; }
        if (nextWave > 0 && elapsed >= nextWave && impact == 0) {
            nextWave = 0;
            wave++;
            for (int i=0;i<3;i++) health[i] = boss() && i!=1 ? 0 : maxHealth();
            nextAttack = elapsed+1;
            cursor = 1;
        }
        if (impact > 0 && elapsed >= impact) {
            impact = 0;
            resetAttack();
            if (!dodged) hp = Math.max(0,hp-(boss() ? 30 : 20));
        }
        if (attacking < 0 && elapsed >= nextAttack) {
            for (int i=0;i<3;i++) {
                int index = (cursor+i)%3;
                if (health[index] == 0) continue;
                attacking = index;
                launch = elapsed+windup();
                cursor = index+1;
                break;
            }
        }
        if (attacking >= 0 && impact == 0 && elapsed >= launch) impact = elapsed + FLIGHT;
    }

    boolean reload() {
        if (elapsed < 0 || finished() || ammo == weapon.capacity || refill > 0) return false;
        refill = elapsed+weapon.reload;
        return true;
    }

    boolean fire(int target) {
        if (elapsed < 0 || finished() || refill > 0 || ammo == 0) return false;
        if (--ammo == 0) reload();
        if (target >= 0 && target < health.length && health[target] > 0) {
            health[target] = Math.max(0,health[target]-weapon.damage(Game.Zone.TORSO));
            if (health[target] == 0) {
                if (!boss() && health[0]+health[1]+health[2] == 0) nextWave = elapsed+1.2;
                score++;
                if (attacking == target && impact == 0) resetAttack();
            }
        }
        return true;
    }
}
