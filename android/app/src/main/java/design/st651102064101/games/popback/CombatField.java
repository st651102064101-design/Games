package design.st651102064101.games.popback;

import android.graphics.*;
import java.util.ArrayList;

final class CombatField {
    private record Flight(Game.Weapon gun,double at,boolean incoming,boolean hit,float x,float y,boolean located) {}
    private final ArrayList<Flight> flights=new ArrayList<>();
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Shader glow=new RadialGradient(0,0,1,new int[]{Color.WHITE,Color.YELLOW,0xffff8c17,0x00ff3300},null,Shader.TileMode.CLAMP);
    private double down, hurtAt=-10;
    private float hurtX=Float.NaN;
    void damaged(double now,double angle) {
        hurtAt=now;
        if(Double.isFinite(angle)) {
            hurtX=Math.abs(angle)>135?-1:Math.abs(angle)<=45?.5f:angle<0?0:1;
            return;
        }
        hurtX=Float.NaN;
        for(Flight f:flights) {
            double lag=now-f.at-(f.gun.lob()?.65:.14);
            if(f.incoming && f.hit && lag>=-.1 && lag<=.25)
                hurtX=f.located?Math.max(0,Math.min(1,f.x)):Float.NaN;
        }
    }
    double lastSwap=-10, struck=-10;
    private double requested=-10;
    int hits;
    private int drop;
    Game.Weapon selected(Game.Weapon[] choices) { return choices[Math.min(drop,choices.length-1)]; }
    void cycle(int choices) { if(hits==0 && choices>1) drop=(drop+1)%choices; }
    private int strikeSerial=-1;
    boolean requestStrike(double now) { return requestStrike(now,-1); }
    boolean requestStrike(double now,int serial) {
        if(hits>=3 || now-requested<=(strikeSerial<0?.65:8)) return false;
        strikeSerial=serial;
        requested=now;
        return true;
    }
    boolean confirmStrike(double now) { return confirmStrike(now,-1); }
    boolean confirmStrike(double now,int serial) {
        boolean tagged=serial>=0 && strikeSerial>=0;
        if(tagged && serial!=strikeSerial) return false;
        if(now<requested || now-requested>(tagged?8:.65)) return false;
        strikeSerial=-1;
        requested=-10;
        strike(now);
        return true;
    }
    void strike(double now) { hits=Math.min(3,hits+1); struck=now; }
    void reset() { flights.clear(); drop=0; hits=0; strikeSerial=-1; requested=struck=-10; hurtX=Float.NaN; lastSwap=-10; }
    void lower(double z) { down+=.35*(z-down); }
    double offset(double age) {
        return Math.max(-.34,Math.min(.35,(.38-down)*.79))-.48*Math.pow(Math.max(0,1-(age-8)/.65),2);
    }
    boolean centered(double age) { return age>=8.65 && Math.abs(offset(age))<=.075; }
    void record(Game.Weapon gun,double now,boolean incoming,boolean hit,PointF point,float zoom) {
        if(!incoming && gun.group<6) return;
        flights.removeIf(f->now-f.at>1.5);
        if(flights.size()>=28) flights.remove(0);
        flights.add(new Flight(gun,now,incoming,hit,point==null?.5f:.5f+(point.x-.5f)*zoom,
                point==null?.5f:.5f+(point.y-.5f)*zoom,point!=null));
    }
    void draw(android.content.Context context,Canvas c,float w,float h,double now,double elapsed,Game.Weapon supply) {
        if(!Float.isNaN(hurtX) && now>=hurtAt && now-hurtAt<.48) {
            boolean rear=hurtX<0,front=rear || Math.abs(hurtX-.5f)<.12f;
            float x=front?w/2:(hurtX<.5f?0:w),y=rear?h:front?0:h/2;
            paint.setColor(Color.WHITE);
            paint.setShader(new LinearGradient(x,y,front?x:x+(hurtX<.5f?1:-1)*w*.13f,rear?h*.78f:front?h*.22f:y,
                0xd1ff0000,0x00ff0000,Shader.TileMode.CLAMP));
            paint.setAlpha((int)(255*(1-(now-hurtAt)/.48)));
            c.drawRect(0,0,w,h,paint);
            paint.setShader(null);
            paint.setAlpha(255);
        }
        for(Flight f:flights) {
            float age=(float)(now-f.at),duration=f.gun.lob()?.65f:.14f;
            boolean explosive=f.gun.group>=6;
            if(age<0 || age>=duration+(explosive?.76f:0)) continue;
            float x=w*(f.incoming&&!f.hit?.71f:.5f),y=h*(f.incoming&&!f.hit?.67f:.5f);
            if(age<duration) {
                if(!f.incoming) continue;
                float a=w*f.x,b=h*f.y,t=age/duration,s=Math.max(0,t-.26f);
                float arc=f.gun.lob()?.83f*h:0;
                float px=a+(x-a)*t,py=b+(y-b)*t-arc*t*(1-t),r=(explosive?2.5f:.95f)*(1+4*t*t);
                if(f.located) {
                    paint.setStrokeWidth(r*2); paint.setColor(0x66ff9314);
                    c.drawLine(a+(x-a)*s,b+(y-b)*s-arc*s*(1-s),px,py,paint);
                    paint.setColor(Color.YELLOW); paint.setStrokeWidth(1.3f);
                    c.drawLine(a+(x-a)*s,b+(y-b)*s-arc*s*(1-s),px,py,paint);
                    if(t<.34f) c.drawCircle(a,b,9*(1-t),paint);
                }
                paint.setColor(explosive?Color.BLACK:Color.WHITE);
                c.drawCircle(px,py,r,paint);
                paint.setColor(explosive?0xffff9a16:Color.YELLOW);
                c.drawCircle(px,py,r*.53f,paint);
            } else {
                float t=(age-duration)/.76f,r=h*(f.incoming&&f.hit?.29f:.16f);
                for(int i=0;i<14;i++) {
                    float d=r*(.2f+t)*(3+i%5)/7,dx=(float)Math.cos(i*2.4)*d,dy=(float)Math.sin(i*2.4)*d;
                    paint.setColor(Color.argb((int)(62*(1-t)),112,105,99));
                    c.drawCircle(x+dx,y+dy-r*t*.56f,r*(.18f+t*.28f),paint);
                    paint.setColor(Color.YELLOW);
                    c.drawCircle(x+2*dx,y+2*dy+r*t*t,2*(1-t),paint);
                }
                float radius=r*(.3f+Math.min(.75f,t*3));
                c.save(); c.translate(x,y); c.scale(radius,radius);
                paint.setShader(glow); paint.setAlpha((int)(255*Math.max(0,1-t*2)));
                c.drawCircle(0,0,1,paint); paint.setShader(null); c.restore();
            }
        }
        if(elapsed<8 || supply==null) return;
        float x=w/2,y=h*(.5f+(float)offset(elapsed));
        boolean ready=centered(elapsed);
        if(now-struck<.25) {
            paint.setColor(0xffff9100);
            paint.setAlpha((int)(255*Math.max(0,1-(now-struck)/.25)));
            c.drawRoundRect(x-47,y-32,x+47,y+32,12,12,paint);
        }
        var plate=Armory.plate(context,supply,false);
        paint.setColor(Color.WHITE);
        if(plate!=null) c.drawBitmap(plate,null,new RectF(x-54,y-27,x+54,y+19),paint);
        paint.setTextAlign(Paint.Align.CENTER); paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setShadowLayer(3,0,1,Color.BLACK);
        paint.setTextSize(13);
        c.drawText(ready?"ยิง "+hits+"/3":supply.title,x,y+27,paint);
        paint.clearShadowLayer();
    }
}
