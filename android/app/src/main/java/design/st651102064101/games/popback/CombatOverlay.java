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

    void effects(Canvas c,float w,float h,double now,double hurtAt,float zoom) {
        double age = now-hurtAt;
        if (age >= 0 && age < .68) {
            p.setStyle(Paint.Style.FILL);
            p.setShader(new RadialGradient(w/2,h/2,h*.66f,new int[]{0x20ff0000,0x44ff0000,0xd6ff0000},
                    new float[]{0,.5f,1},Shader.TileMode.CLAMP));
            p.setAlpha((int)(255*(1-age/.68)));
            c.drawRect(0,0,w,h,p);
            p.setShader(null);
        }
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

    private void gauge(Canvas c,float x,float value,int color) {
        p.setStyle(Paint.Style.FILL); p.setColor(0x88000000);
        c.drawRoundRect(x-5,91,x+5,181,5,5,p);
        p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(1); p.setColor(0xbaffffff);
        c.drawRoundRect(x-5,91,x+5,181,5,5,p);
        p.setStyle(Paint.Style.FILL); p.setColor(color);
        if (value>0) c.drawRoundRect(x-3,179-value*86,x+3,179,3,3,p);
    }

    void bars(Canvas c,float w,float h,int hp,int ammo,int seconds,int score,Game.Weapon weapon) {
        gauge(c,36,hp/500f,hp>125 ? Hud.MINT : Color.RED);
        gauge(c,w-36,(float)ammo/weapon.capacity,ammo==0 ? Hud.ORANGE : Color.WHITE);
        p.setColor(Color.WHITE); p.setTextSize(16); p.setTypeface(Typeface.DEFAULT_BOLD);
        p.setShadowLayer(3,0,1,Color.BLACK);
        c.drawText(""+hp,36,82,p);
        c.drawText(ammo+"/"+weapon.capacity,w-36,82,p);
        if (tick!=seconds) {
            tick=seconds;
            time=String.format(Locale.ROOT,"%02d:%02d",seconds/60,seconds%60);
        }
        c.drawText(time,93,40,p);
        if(score<0) c.drawText(weapon.title,158,40,p);
        if (score >= 0) { p.setColor(Hud.MINT); c.drawText("★ "+score,151,40,p); }
        p.clearShadowLayer();
    }
}
