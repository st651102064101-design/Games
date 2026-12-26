package design.st651102064101.games.popback;

import android.graphics.*;
import java.util.ArrayList;
import java.util.Locale;

final class CombatOverlay {
    private record Number(int loss,double at,float x,float y,int lane) {}
    private final ArrayList<Number> numbers = new ArrayList<>();
    private final Paint p = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Typeface heavy = Typeface.create("sans-serif-black",Typeface.ITALIC);
    private int tick = -1;
    private String time;
    CombatOverlay() { p.setTextAlign(Paint.Align.CENTER); }

    void hit(int loss,double now,float x,float y) {
        numbers.removeIf(n -> now-n.at > .85);
        numbers.add(new Number(loss,now,x,y,numbers.size()%3));
    }
    void clear() { numbers.clear(); }

    private final Shader wound=new RadialGradient(.5f,.5f,.6f,
            new int[]{0x00a30206,0x2ea30206,0xffa30206,0xff380103},
            new float[]{.38f,.60f,.84f,1f},Shader.TileMode.CLAMP);

    void effects(Canvas c,float w,float h,double now,double hurtAt,float zoom,int hp) {
        double age=now-hurtAt;
        double shock=age>=0 && age<.72 ? Math.pow(1-age/.72,2):0;
        double loss=1-Math.min(1,Math.max(0,(double)hp/Game.HEALTH));
        boolean motion=android.animation.ValueAnimator.areAnimatorsEnabled();
        double pulse=hp<=125 && motion ? .055*(1+Math.sin(now*6.4)) : 0;
        double opacity=Math.min(.94,.65*loss*loss+.12*loss+pulse+shock*(motion?.85:.45));
        if (opacity>.001) {
            c.save();
            c.scale(w,h);
            p.setStyle(Paint.Style.FILL);
            p.setShader(wound);
            p.setAlpha((int)(255*opacity));
            c.drawRect(0,0,1,1,p);
            p.setShader(null);
            c.restore();
            // Stable positions keep the droplets still as the vignette fades.
            int count=(int)(54*Math.min(1,loss*loss+shock));
            p.setColor(0xffa30206);
            p.setAlpha((int)(163*opacity));
            for (int i=0;i<count;i++) {
                float t=((i*73+11)%101)/100f, depth=((i*41+13)%97)/96f*.095f;
                float dx=i%2==0 ? depth:t, dy=i%2==0 ? t:depth;
                float x=(i%4<2 ? dx:1-dx)*w, y=(i%4<2 ? dy:1-dy)*h;
                float r=(i%7==0 ? .023f:.003f+(i%5)*.0015f)*h;
                c.drawOval(x-r,y-r,x+r,y+1.6f*r,p);
            }
        }
        p.setAlpha(255);
        p.setTypeface(heavy);
        for (Number n:numbers) {
            float elapsed = (float)(now-n.at);
            if (elapsed < 0 || elapsed >= .85) continue;
            float x = Math.max(45,Math.min(w-45,(.5f+(n.x-.5f)*zoom)*w+(n.lane==0 ? 44 : n.lane==1 ? -44 : 68)));
            float y = Math.max(38,(.5f+(n.y-.5f)*zoom)*h-24-81*elapsed-n.lane*13);
            int alpha = Math.min(255,(int)((.85f-elapsed)*1020));
            p.setTextSize(34*(1+.23f*Math.max(0,1-elapsed*5)));
            p.setColor(Color.BLACK);
            p.setAlpha(alpha);
            p.setStyle(Paint.Style.STROKE);
            p.setStrokeWidth(4);
            c.drawText("−"+n.loss,x,y+1,p);
            p.setColor(Color.WHITE);
            p.setAlpha(alpha);
            p.setStyle(Paint.Style.FILL);
            c.drawText("−"+n.loss,x,y,p);
        }
        p.setTypeface(Typeface.DEFAULT_BOLD);
    }

    void count(Canvas c,float x,float y,double seconds) {
        p.setStyle(Paint.Style.FILL); p.setColor(0x90000000);
        c.drawCircle(x,y,58,p);
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(4); p.setColor(Hud.MINT);
        c.drawArc(x-58,y-58,x+58,y+58,-90,Math.min(360,(float)seconds*72),false,p);
        p.setStyle(Paint.Style.FILL); p.setColor(Color.WHITE); p.setTextSize(64);
        p.setTypeface(Typeface.DEFAULT_BOLD);
        c.drawText(""+Math.min(5,Math.max(1,(int)Math.ceil(seconds))),x,y+22,p);
    }

    void clock(Canvas c,int seconds,int score,Game.Weapon weapon) {
        p.setStyle(Paint.Style.FILL);
        p.setColor(Color.WHITE); p.setTextSize(16); p.setTypeface(Typeface.DEFAULT_BOLD);
        p.setShadowLayer(3,0,1,Color.BLACK);
        if (tick!=seconds) {
            tick=seconds;
            time=String.format(Locale.ROOT,"%02d:%02d",seconds/60,seconds%60);
        }
        p.setAlpha(128);
        c.drawText(time,49,40,p);
        p.setTextSize(14);
        c.drawText(weapon.title,116,40,p);
        if (score >= 0) { p.setColor(Hud.MINT); p.setAlpha(128); c.drawText("★ "+score,181,40,p); }
        p.setAlpha(255); p.clearShadowLayer();
    }
}
