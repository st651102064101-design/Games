package design.st651102064101.games.popback;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.opengl.Matrix;

// Camera-relative projection of three independent world-space targets, anchored in front of the initial camera.
final class Practice {
    private final java.util.function.Supplier<FloorView.Sample> samples;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float[] projected = new float[4];
    private final float[][] bots = new float[TrainingRound.SLOTS][4];
    private final DroneAudio.Mix[] rotors = new DroneAudio.Mix[TrainingRound.SLOTS];
    private final float[] arrows = new float[8];
    private final boolean[] threats = new boolean[8];
    private final float[] visibleMarkers = new float[TrainingRound.SLOTS*2];
    private final android.graphics.Path arrow = new android.graphics.Path();
    private int lastTakeoff;
    private final float[] projectile = new float[4];
    private final MainActivity owner;
    private final Blaster blaster;
    private float[] start, end;
    private boolean intercepted;
    private final float[] previous=new float[4];
    private float yaw,hitX,hitY,targetDepth;
    private int target = -1;
    private double last, hurt = -10, flash = -10;
    final CombatField field=new CombatField();
    void exchange() {
        double now=Game.clock();
        if(!canFire() || now-field.lastSwap<.45 || !round.exchange(field.selected(round.drops))) return;
        field.lastSwap=now;
        owner.stopShots();
        owner.weapon=round.weapon;
        blaster.select(round.weapon);
    }
    private boolean tracked;
    boolean paused;
    float zoom = 1;
    final CombatOverlay overlay = new CombatOverlay();
    boolean counting() { return playing() && round.elapsed < 0; }
    TrainingRound round;

    Practice(MainActivity owner, java.util.function.Supplier<FloorView.Sample> samples,
             Blaster blaster) {
        this.owner = owner;
        this.samples = samples;
        this.blaster = blaster;
        for (int i=0;i<rotors.length;i++) rotors[i] = new DroneAudio.Mix();
        arrow.moveTo(0,-9); arrow.lineTo(8,6); arrow.lineTo(0,2); arrow.lineTo(-8,6); arrow.close();
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setStrokeCap(Paint.Cap.ROUND);
    }

    boolean playing() { return round != null && !round.finished(); }
    boolean preparing() { return round==null || counting(); }
    boolean needsTracking() { return round==null || (!tracked && playing()); }
    boolean canFire() { return playing() && !paused && !counting() && tracked && round.refill == 0; }

    void replay() {
        if (round!=null && round.finished()) {
            owner.stopFlight();
            round=null;
            owner.marks.clear();
            owner.resetTilt();
        }
    }

    private void reset(FloorView.Sample s) {
        if (s == null || !s.anchored()) return;
        owner.marks.clear();
        field.reset();
        round = new TrainingRound(owner.weapon);
        lastTakeoff = 0;
        round.elapsed = -TrainingRound.COUNTDOWN;
        blaster.select(owner.weapon);
        hurt = flash = -10;
        paused = false;
        overlay.clear();
        yaw = (float)Math.atan2(-s.matrix()[3],-s.matrix()[11]);
        start = end = null;
        intercepted=false;
        last = s.at();
        target = -1;
    }

    void trigger(boolean reload) {
        if (!canFire() || Game.clock()-last > .25) return;
        if(!reload && round.reserve==null && field.centered(round.elapsed)) {
            if(field.hits<3 && round.fire(-1)) {
                flash=Game.clock();
                field.strike(flash);
                blaster.animate(round.ammo==0,true,flash);
                owner.feedback(false,true,round.ammo==0,true);
            }
            return;
        }
        // A foreground object can enter between the last HUD draw and touch-down.
        if (!reload && target>=0) {
            FloorView.Sample latest=samples.get();
            if(latest==null || !latest.tracked() || Game.clock()-latest.at()>.28) return;
            if(latest.obstacle()+CoverDepth.BIAS<targetDepth) target=-1;
        }
        int before=target<0 ? 0:round.health[target];
        if (reload ? !round.reload() : !round.fire(target)) return;
        if (!reload && target<0) {
            double now=Game.clock();
            owner.marks.aim(samples.get(),true,1,now);
            owner.marks.confirm(true,round.weapon,now);
        }
        if (!reload && target >= 0) {
            overlay.hit(before-round.health[target],Game.clock(),hitX,hitY);
            owner.confirmed(bearing(samples.get(),bots[target]));
            if (round.health[target] == 0) {
                owner.droneDestroyed(target);
                target = -1;
            }
        }
        boolean charge = reload || round.ammo == 0;
        if (!reload) {
            flash=Game.clock();
            field.record(round.weapon,flash,false,target>=0,null,zoom);
        }
        blaster.animate(charge,!reload,Game.clock());
        owner.feedback(false,!reload,charge,true);
    }

    private void fill(int color) {
        paint.setStyle(Paint.Style.FILL);
        paint.setColor(color);
    }

    private void label(Canvas c,String text,float x,float y,float size,int color) {
        fill(0xd005141f);
        paint.setTextSize(size);
        float half = paint.measureText(text)*.5f+18;
        c.drawRoundRect(x-half,y-19,x+half,y+19,19,19,paint);
        fill(color);
        c.drawText(text,x,y+size*.34f,paint);
    }

    private void ring(Canvas c,float x,float y,float r,float width,int color) {
        paint.setStyle(Paint.Style.STROKE);
        paint.setStrokeWidth(width);
        paint.setColor(color);
        c.drawCircle(x,y,r,paint);
    }

    private void drone(Canvas c,float x,float y,float scale,int index,float heading,float elevation,boolean covered) {
        c.save();
        c.translate(x,y);
        c.scale(scale,scale);
        if (!covered && round.boss()) {
            ring(c,0,0,54,2,0x99ff623a);
            ring(c,0,0,58,1,0x77ff924c);
        }
        if (!covered && round.attacking == index) ring(c,0,0,64,3,Hud.ORANGE);
        blaster.drone(index,x,y,scale,heading,elevation);
        c.restore();
    }

    static float distance(float[] a, float[] b) {
        float x=a[0]-b[0], y=a[1]-b[1], z=a[2]-b[2];
        return (float)Math.sqrt(x*x+y*y+z*z);
    }

    private void position(FloorView.Sample s, int index) {
        float[] point = bots[index];
        round.offset(index,point);
        float x=point[0], z=point[2];
        point[0] = s.base()[0] + (float)(x*Math.cos(yaw)+z*Math.sin(yaw));
        point[1] += s.base()[1];
        point[2] = s.base()[2] + (float)(z*Math.cos(yaw)-x*Math.sin(yaw));
    }

    private double bearing(FloorView.Sample sample,float[] point) {
        if (sample==null || point==null) return Double.NaN;
        float[] matrix=sample.matrix();
        float x=point[0]-sample.eye()[0], y=point[1]-sample.eye()[1], z=point[2]-sample.eye()[2];
        float depth=x*matrix[3]+y*matrix[7]+z*matrix[11];
        float shift=matrix[0]*matrix[3]+matrix[4]*matrix[7]+matrix[8]*matrix[11];
        float rx=matrix[0]-shift*matrix[3], ry=matrix[4]-shift*matrix[7], rz=matrix[8]-shift*matrix[11];
        float width=(float)Math.sqrt(rx*rx+ry*ry+rz*rz);
        return width>.001f ? Math.toDegrees(Math.atan2((x*rx+y*ry+z*rz)/width,depth)) : Double.NaN;
    }

    private void markDirection(float x,float y,boolean threat) {
        float angle = (float)Math.atan2(x,-y);
        int sector = (Math.round(angle/(float)(Math.PI/4))+8)%8;
        if (!Float.isFinite(arrows[sector]) || threat) {
            arrows[sector] = angle;
            threats[sector] = threat;
        }
    }

    private void drawDirections(Canvas canvas,float x,float y) {
        for (int i=0;i<arrows.length;i++) {
            if (!Float.isFinite(arrows[i])) continue;
            float dx=(float)Math.sin(arrows[i]), dy=-(float)Math.cos(arrows[i]);
            float scale=Math.max(Math.abs(dx)/(x*.90f),Math.abs(dy)/(y*.72f));
            canvas.save();
            canvas.translate(x+dx/scale,y+dy/scale);
            canvas.rotate((float)Math.toDegrees(arrows[i]));
            fill(0xb8000000);
            canvas.drawCircle(0,0,15,paint);
            fill(threats[i] ? Hud.ORANGE : Hud.MINT);
            canvas.drawPath(arrow,paint);
            canvas.restore();
        }
    }

    void draw(Canvas c,float w,float h,double now) {
        float x=w/2, y=h/2;
        FloorView.Sample s = samples.get();
        tracked = s!=null && now-s.at() < .28 && s.tracked();
        if (round == null && tracked && s.anchored() && !owner.dark) reset(s);
        if (!tracked || paused || !playing() || counting()) owner.stopFlight();
        if (round == null) return;
        if (round.finished()) {
            overlay.effects(c,w,h,now,hurt,zoom,round.hp);
            label(c,round.cleared() ? "ชนะบอส!" : round.score+" คะแนน",x,y-12,24,Hud.MINT);
            return;
        }
        target = -1;
        int before = round.hp;
        if (tracked && !paused) {
            if(field.hits==3 && round.reserve==null) exchange();
            double dt=Math.min(.1,Math.max(0,now-last));
            if (start!=null && round.impact>0 && !intercepted && s.cover()!=null) {
                Matrix.multiplyMV(previous,0,s.matrix(),0,projectile,0);
                float f=(float)Math.min(1,1-(round.impact-round.elapsed-dt)/TrainingRound.FLIGHT);
                for(int j=0;j<3;j++) projectile[j]=start[j]+(end[j]-start[j])*f;
                Matrix.multiplyMV(projected,0,s.matrix(),0,projectile,0);
                intercepted=s.cover().intercepted(previous,projected);
            }
            round.advance(dt,intercepted || (end!=null && distance(end,s.eye())>.35f));
        }
        if (counting()) {
            last = now;
            overlay.count(c,x,y,-round.elapsed);
            return;
        }
        if (tracked && !paused) {
            if (round.hp < before) {
                hurt = now;
                owner.feedback(true,false,false,true,bearing(s,start));
            }
            // Focal length in logical screen units from the vertical projection row.
            float focal = (float)Math.sqrt(s.matrix()[1]*s.matrix()[1]+s.matrix()[5]*s.matrix()[5]+
                    s.matrix()[9]*s.matrix()[9])*y;
            blaster.cover=s.cover();
            float nearest = Float.POSITIVE_INFINITY;
            java.util.Arrays.fill(arrows,Float.NaN);
            java.util.Arrays.fill(visibleMarkers,Float.NaN);
            float[] matrix = s.matrix();
            // ARCore's projection can have an off-centre principal point. Remove the
            // forward component of its horizontal row before computing stereo pan.
            float shift = matrix[0]*matrix[3] + matrix[4]*matrix[7] + matrix[8]*matrix[11];
            float rx = matrix[0]-shift*matrix[3], ry = matrix[4]-shift*matrix[7], rz = matrix[8]-shift*matrix[11];
            float horizontal = (float)Math.sqrt(rx*rx + ry*ry + rz*rz);
            for (int i=0;i<TrainingRound.SLOTS;i++) {
                rotors[i].gain = 0;
                if (round.health[i] == 0) continue;
                position(s,i);
                Matrix.multiplyMV(projected,0,s.matrix(),0,bots[i],0);
                float depth = projected[3];
                boolean covered = depth > .1f && s.cover()!=null &&
                        s.cover().hides(projected[0]/depth,projected[1]/depth,depth);
                // Recover camera-right metres before culling drones behind the player.
                float lateral = horizontal > .001f ? (projected[0]-shift*depth)/horizontal : 0;
                rotors[i].set(lateral, depth, distance(s.eye(),bots[i]),
                        covered, round.attacking == i ? round.approach() : 0, round.boss(), i);
                boolean threat = round.attacking == i || round.boss();
                if (depth <= .1f) {
                    float turn = (float)Math.atan2(lateral,depth);
                    markDirection((float)Math.sin(turn),Math.max(.15f,-(float)Math.cos(turn)),threat);
                    continue;
                }
                float dx = zoom*x*projected[0]/depth, dy = -zoom*y*projected[1]/depth;
                float scale = zoom*focal/depth;
                if (Math.abs(dx) >= .88f*x || Math.abs(dy) >= .76f*y) {
                    markDirection(dx/w,dy/h,threat);
                }
                if (Math.abs(dx)<.88f*x && Math.abs(dy)<.76f*y) {
                    visibleMarkers[2*i]=x+dx;
                    visibleMarkers[2*i+1]=y+dy;
                }
                if (covered && Math.abs(dx)<.88f*x && Math.abs(dy)<.76f*y) {
                    label(c,"◇",x+dx,y+dy,19,threat?Hud.ORANGE:Hud.MINT);
                }
                if (Math.abs(dx) >= x+70 || Math.abs(dy) >= y+70) continue;
                if (depth < nearest && depth <= s.obstacle()+CoverDepth.BIAS && Math.hypot(dx,dy) <= .155f*scale*round.size()) {
                    target = i;
                    hitX = (x+dx/zoom)/w; hitY = (y+dy/zoom)/h;
                    nearest = targetDepth = depth;
                }
                float[] p=bots[i];
                float ex=s.eye()[0]-p[0], ey=s.eye()[1]-p[1], ez=s.eye()[2]-p[2];
                float t=(float)round.elapsed;
                float speed=(round.wave-1)*.22f+.86f+i*.12f+Math.min(.55f,t/75);
                float heading=yaw-(float)Math.atan2(ex,ez)+.43f+.44f*(float)Math.sin(t*speed+i-1);
                float elevation=(float)Math.atan2(ey,Math.hypot(ex,ez));
                blaster.droneRange(i,depth,zoom);
                drone(c,x+dx,y+dy,scale*.0047f*round.size(),i,heading,elevation,covered);
            }
            if (round.finished() || round.intermission()) owner.stopFlight();
            else {
                owner.flightSound(rotors, lastTakeoff != round.wave, now);
                lastTakeoff = round.wave;
            }
            if (!round.intermission() && !round.finished()) drawDirections(c,x,y);
            if (round.impact > 0) {
                if (start == null) {
                    start = bots[round.attacking].clone();
                    end = s.eye().clone();
                    start[1]-=.081f*round.size();
                    float barrel=.046f*round.size()/Math.max(.2f,distance(end,start));
                    for(int k=0;k<3;k++) start[k]+=(end[k]-start[k])*barrel;
                    owner.droneFire(bearing(s,start));
                }
                float f = (float)(1-(round.impact-round.elapsed)/TrainingRound.FLIGHT);
                for (int j=0;j<3;j++) projectile[j] = start[j]+(end[j]-start[j])*f;
                projectile[3]=1;
                Matrix.multiplyMV(projected,0,s.matrix(),0,projectile,0);
                // Hide while behind cover, but stop the projectile permanently
                // only when its path actually reaches that surface.
                if (!intercepted && projected[3] > .075f && (s.cover()==null ||
                        !s.cover().hides(projected[0]/projected[3],projected[1]/projected[3],projected[3]))) {
                    float px=x+zoom*x*projected[0]/projected[3], py=y-zoom*y*projected[1]/projected[3];
                    float r=Math.min(64,.027f*zoom*focal/projected[3]);
                    fill(0x77ff5800); c.drawCircle(px,py,1.6f*r,paint);
                    fill(Hud.ORANGE); c.drawCircle(px,py,r,paint);
                    fill(Color.WHITE); c.drawCircle(px,py,.58f*r,paint);
                }
            } else { start=end=null; intercepted=false; }
        }
        if (!tracked && !paused && !round.intermission()) {
            for (int i=0;i<round.health.length;i++) {
                float px=visibleMarkers[2*i], py=visibleMarkers[2*i+1];
                if(round.health[i]>0 && px>0 && py>0) label(c,"◇",px,py,19,Hud.MINT);
            }
        }
        last = now;
        blaster.paused=paused;
        blaster.draw(w,h,now,zoom>1 || paused,round.ammo);
        if (paused) return;
        overlay.effects(c,w,h,now,hurt,zoom,round.hp);
        field.draw(owner,c,w,h,now,round.elapsed,round.reserve==null?field.selected(round.drops):null);
        overlay.clock(c,(int)Math.ceil(TrainingRound.LENGTH-round.elapsed),round.score,round.weapon);
        String stage = round.intermission() ? (round.wave+1 == TrainingRound.BOSS_WAVE ? "บอสกำลังมา" : "เตรียมระดับ "+(round.wave+1)) :
                    round.boss() ? "BOSS" : "ระดับ "+round.wave+" / "+TrainingRound.BOSS_WAVE;
        label(c,stage,x,35,16,round.boss() ? Hud.ORANGE : Color.WHITE);
        if (tracked && round.refill > 0) label(c,"กำลังเติม",x,y+66,16,Hud.MINT);
    }
}
