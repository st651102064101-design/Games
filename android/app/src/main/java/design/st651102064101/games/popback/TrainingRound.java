package design.st651102064101.games.popback;

// All times use active play seconds. Tracking loss freezes both combat and movement.
final class TrainingRound {
    static final double FLIGHT = .65, LENGTH = 45;
    int hp = 100, ammo = 6, score, attacking = -1;
    final int[] health = {50,50,50};
    private final double[] respawn = new double[3];
    private double nextAttack = 2;
    private int wave;
    double elapsed, launch, impact, refill;
    static final double COUNTDOWN = 5;
    boolean finished() { return hp == 0 || elapsed >= LENGTH; }

    float approach() {
        if (attacking < 0) return 0;
        double f = elapsed < launch ? 1+(elapsed-launch)/1.1 : 1-(elapsed-launch)/FLIGHT;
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
        if (refill > 0 && elapsed >= refill) { ammo = 6; refill = 0; }
        for (int i=0;i<3;i++) if (health[i] == 0 && elapsed >= respawn[i]) health[i] = 50;
        if (impact > 0 && elapsed >= impact) {
            impact = 0;
            resetAttack();
            if (!dodged) hp = Math.max(0,hp-20);
        }
        if (attacking < 0 && elapsed >= nextAttack) {
            for (int i=0;i<3;i++) {
                int index = (wave+i)%3;
                if (health[index] == 0) continue;
                attacking = index;
                launch = elapsed+1.1;
                wave = index+1;
                break;
            }
        }
        if (attacking >= 0 && impact == 0 && elapsed >= launch) impact = elapsed + FLIGHT;
    }

    boolean reload() {
        if (elapsed < 0 || finished() || ammo == 6 || refill > 0) return false;
        refill = elapsed+.9;
        return true;
    }

    boolean fire(int target) {
        if (elapsed < 0 || finished() || refill > 0 || ammo == 0) return false;
        if (--ammo == 0) reload();
        if (target >= 0 && target < health.length && health[target] > 0) {
            health[target] -= Game.Zone.TORSO.damage;
            if (health[target] == 0) {
                respawn[target] = elapsed+1.6;
                score++;
                if (attacking == target && impact == 0) resetAttack();
            }
        }
        return true;
    }
}
