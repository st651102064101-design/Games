package design.st651102064101.games.popback;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Rect;
import android.graphics.RectF;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Typeface;
import android.opengl.Matrix;
import java.util.Locale;

// Camera-relative projection of three independent world-space targets, anchored to the floor.
final class Practice {
    private static final int[] COLORS = {0xff5bffff,0xffffd336,0xffff568b};
    private final Bitmap aircraft;
    private final Rect rotorFrame = new Rect();
    private final RectF silhouette = new RectF(-73,-44,73,44);
    private final Paint filter = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    private final java.util.function.Supplier<FloorView.Sample> samples;
    private final Runnable placeAnchor;
    private final Paint paint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float[] projected = new float[4];
    private final float[][] bots = new float[3][4];
    private final float[] projectile = new float[4];
    private final MainActivity owner;
    private final Blaster blaster;
    private float[] start, end;
    private float yaw,hitX,hitY;
    private int target = -1;
    private double last, hurt = -10, flash = -10;
    private boolean tracked, canPlace;
    boolean paused;
    float zoom = 1;
    final CombatOverlay overlay = new CombatOverlay();
    boolean counting() { return playing() && round.elapsed < 0; }
    TrainingRound round;

    Practice(MainActivity owner, java.util.function.Supplier<FloorView.Sample> samples,
             Runnable placeAnchor, Blaster blaster) {
        this.owner = owner;
        this.samples = samples;
        this.placeAnchor = placeAnchor;
        this.blaster = blaster;
        aircraft = BitmapFactory.decodeResource(owner.getResources(),R.drawable.drone);
        paint.setTextAlign(Paint.Align.CENTER);
        paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setStrokeCap(Paint.Cap.ROUND);
    }

    boolean playing() { return round != null && !round.finished(); }
    boolean ready() { return round == null ? canPlace : tracked; }
    boolean canFire() { return playing() && !paused && !counting() && tracked && round.refill == 0; }

    void place() {
        if (!ready()) return;
        if (round == null) placeAnchor.run();
        else if (round.finished()) reset(samples.get());
    }

    private void reset(FloorView.Sample s) {
        if (s == null || !s.anchored()) return;
        round = new TrainingRound();
        round.elapsed = -TrainingRound.COUNTDOWN;
        blaster.select(true);
        hurt = flash = -10;
        paused = false;
        overlay.clear();
        yaw = (float)Math.atan2(s.eye()[0]-s.base()[0],s.eye()[2]-s.base()[2]);
        start = end = null;
        last = s.at();
        target = -1;
    }

    void trigger(boolean reload) {
        if (!canFire() || Game.clock()-last > .25) return;
        if (reload ? !round.reload() : !round.fire(target)) return;
        if (!reload && target >= 0) {
            overlay.hit(25,Game.clock(),hitX,hitY);
            owner.confirmed();
            if (round.health[target] == 0) target = -1;
        }
        boolean charge = reload || round.ammo == 0;
        if (!reload) flash = Game.clock();
        blaster.animate(charge,Game.clock());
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

    private void drone(Canvas c,float x,float y,float scale,int index) {
        c.save();
        c.translate(x,y);
        c.scale(scale,scale);
        int color = round.boss() ? Hud.ORANGE : COLORS[index];
        if (round.boss()) {
            ring(c,0,0,54,2,0x99ff623a);
            ring(c,0,0,58,1,0x77ff924c);
        }
        if (round.attacking == index) ring(c,0,0,64,3,Hud.ORANGE);
        fill(0xda03141c);
        c.drawRoundRect(-34,-45,34,-37,4,4,paint);
        fill(color);
        c.drawRoundRect(-32,-43,-32+64*round.health[index]/round.maxHealth(),-39,2,2,paint);
        int n = ((int)(round.elapsed*53) + index*5) % 16;
        int left = n%4*480, top = n/4*288;
        rotorFrame.set(left,top,left+480,top+288);
        c.rotate((float)(-4.3*Math.cos(round.elapsed*(.86+.12*index)+index-1)));
        c.drawBitmap(aircraft,rotorFrame,silhouette,filter);
        c.restore();
    }

    static float distance(float[] a, float[] b) {
        float x=a[0]-b[0], y=a[1]-b[1], z=a[2]-b[2];
        return (float)Math.sqrt(x*x+y*y+z*z);
    }

    private void position(FloorView.Sample s, int index) {
        float offset = index-1, t = (float)round.elapsed;
        float speed = (round.wave-1)*.22f+.86f + index*.12f + Math.min(.55f,t/75);
        double dx = offset*.68 + Math.sin(t*speed+offset)*.23;
        double dz = Math.cos(t*.75+offset*2)*.18;
        float[] p = bots[index];
        p[0] = s.base()[0] + (float)(dx*Math.cos(yaw)+dz*Math.sin(yaw));
        p[1] = s.base()[1] + .95f + (float)Math.sin(t*1.31+offset*2)*.14f + offset*.16f;
        p[2] = s.base()[2] + (float)(dz*Math.cos(yaw)-dx*Math.sin(yaw));
        p[3] = 1;
        if (round.attacking == index) {
            float d = distance(s.eye(),p);
            if (d > .75) {
                float step = round.approach()*Math.min(.55f,1-.75f/d);
                for (int i=0;i<3;i++) p[i] += (s.eye()[i]-p[i])*step;
            }
        }
    }

    void draw(Canvas c,float w,float h,double now) {
        float x=w/2, y=h/2;
        FloorView.Sample s = samples.get();
        tracked = s!=null && now-s.at() < .28 && s.tracked();
        if (round == null && tracked && s.anchored()) reset(s);
        if (round == null) {
            canPlace = tracked && s.range() > 0;
            label(c,canPlace ? String.format(Locale.ROOT,"พบพื้น • %.1f ม.",s.range()) :
                    "ค่อย ๆ ส่องพื้นห่างออกไป 1–4 เมตร",x,35,17,Color.WHITE);
            ring(c,x,y,22,3,canPlace ? Hud.MINT : Color.WHITE);
            fill(Color.WHITE);
            c.drawCircle(x,y,3,paint);
            return;
        }
        if (round.finished()) {
            overlay.effects(c,w,h,now,hurt,zoom);
            label(c,round.cleared() ? "ชนะบอส!" : round.score+" คะแนน",x,y-12,24,Hud.MINT);
            return;
        }
        target = -1;
        if (tracked && !paused) {
            int before = round.hp;
            round.advance(Math.min(.1,Math.max(0,now-last)),end != null && distance(end,s.eye()) > .35f);
            if (counting()) {
                last = now;
                overlay.count(c,x,y,-round.elapsed);
                return;
            }
            if (round.hp < before) {
                hurt = now;
                owner.feedback(true,false,false,true);
            }
            // Focal length in logical screen units from the vertical projection row.
            float focal = (float)Math.sqrt(s.matrix()[1]*s.matrix()[1]+s.matrix()[5]*s.matrix()[5]+
                    s.matrix()[9]*s.matrix()[9])*y;
            float nearest = Float.POSITIVE_INFINITY;
            boolean visible = false;
            for (int i=0;i<3;i++) {
                if (round.health[i] == 0) continue;
                position(s,i);
                Matrix.multiplyMV(projected,0,s.matrix(),0,bots[i],0);
                float depth = projected[3];
                if (depth <= .1f) continue;
                float dx = zoom*x*projected[0]/depth, dy = -zoom*y*projected[1]/depth;
                float scale = zoom*focal/depth;
                if (Math.abs(dx) < x && Math.abs(dy) < y) visible = true;
                if (depth < nearest && depth < s.obstacle()+.12f && Math.hypot(dx,dy) <= .155f*scale*round.size()) {
                    target = i;
                    hitX = (x+dx/zoom)/w; hitY = (y+dy/zoom)/h;
                    nearest = depth;
                }
                drone(c,x+dx,y+dy,scale*.0047f*round.size(),i);
            }
            if (!visible && !round.intermission() && !round.finished()) label(c,"หันกลับไปทางจุดวางโดรน",x,h-50,16,Color.WHITE);
            if (round.impact > 0) {
                if (start == null) {
                    start = bots[round.attacking].clone();
                    end = s.eye().clone();
                }
                float f = (float)(1-(round.impact-round.elapsed)/TrainingRound.FLIGHT);
                for (int j=0;j<3;j++) projectile[j] = start[j]+(end[j]-start[j])*f;
                projectile[3]=1;
                Matrix.multiplyMV(projected,0,s.matrix(),0,projectile,0);
                if (projected[3] > .075f) {
                    float px=x+zoom*x*projected[0]/projected[3], py=y-zoom*y*projected[1]/projected[3];
                    float r=Math.min(64,.027f*zoom*focal/projected[3]);
                    fill(0x77ff5800); c.drawCircle(px,py,1.6f*r,paint);
                    fill(Hud.ORANGE); c.drawCircle(px,py,r,paint);
                    fill(Color.WHITE); c.drawCircle(px,py,.58f*r,paint);
                }
            } else start=end=null;
        }
        last = now;
        blaster.draw(c,x,h,h/448f,now,zoom>1);
        overlay.effects(c,w,h,now,hurt,zoom);
        overlay.bars(c,w,h,round.hp,round.ammo,(int)Math.ceil(TrainingRound.LENGTH-round.elapsed),round.score);
        if (!paused) {
            String stage = round.intermission() ? (round.wave == 2 ? "บอสกำลังมา" : "ระลอก 2") :
                    round.boss() ? "BOSS" : round.wave+" / 3";
            label(c,stage,x,35,16,round.boss() ? Hud.ORANGE : Color.WHITE);
        }
        if (!tracked) label(c,"ส่องพื้นเดิม",x,h-50,16,Hud.MINT);
        else if (round.refill > 0) label(c,"กำลังเติม",x,y+66,16,Hud.MINT);
        int accent = target >= 0 ? Hud.MINT : Color.WHITE;
        ring(c,x,y,now-flash < .1 ? 19 : 15,2,accent);
        fill(accent);
        paint.setStrokeWidth(2);
        for (int i=0;i<4;i++) {
            c.drawLine(x+12,y,x+24,y,paint);
            c.rotate(90,x,y);
        }
        c.drawCircle(x,y,2,paint);
    }
}
