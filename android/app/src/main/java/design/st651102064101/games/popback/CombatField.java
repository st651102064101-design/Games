package design.st651102064101.games.popback;

import android.graphics.*;
import java.util.ArrayList;

final class CombatField {
    private record Flight(Game.Weapon gun,double at,boolean incoming,boolean hit,float x,float y,boolean located) {}
    private final ArrayList<Flight> flights=new ArrayList<>();
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Shader glow=new RadialGradient(0,0,1,new int[]{Color.WHITE,Color.YELLOW,0xffff8c17,0x00ff3300},null,Shader.TileMode.CLAMP);
    private double down;
    double lastSwap=-10;
    void reset() { flights.clear(); lastSwap=-10; }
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
    void draw(Canvas c,float w,float h,double now,double elapsed,Game.Weapon supply) {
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
        paint.setColor(ready?Hud.MINT:0xb0000000);
        c.drawRoundRect(x-43,y-28,x+43,y+28,10,10,paint);
        paint.setColor(ready?Color.BLACK:Color.WHITE);
        paint.setTextAlign(Paint.Align.CENTER); paint.setTypeface(Typeface.DEFAULT_BOLD);
        paint.setTextSize(19);
        c.drawText("◈",x,y-4,paint);
        paint.setTextSize(13);
        c.drawText(ready?"ยิงเพื่อเก็บ":supply.title+" ↓",x,y+17,paint);
    }
}
