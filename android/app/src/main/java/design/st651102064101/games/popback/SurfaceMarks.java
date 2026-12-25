package design.st651102064101.games.popback;

import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Path;
import android.opengl.Matrix;
import java.util.ArrayDeque;

// Coordinates stay local to this AR session. We retain only the surface geometry
// at trigger time, never camera pixels. The referee has to confirm a miss first.
final class SurfaceMarks {
    record Surface(float[] point, float[] tangent, float[] bitangent) {}
    private record Tap(double time, Surface surface) {}
    private record Mark(Surface surface, double due, float radius) {}
    private final ArrayDeque<Tap> pending=new ArrayDeque<>();
    private final ArrayDeque<Mark> marks=new ArrayDeque<>();
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final float[] center=new float[4], edge=new float[4], world={0,0,0,1};
    private final Path hole=new Path();

    SurfaceMarks() {
        for(int i=0;i<=36;i++) {
            double angle=i*Math.PI/18;
            double r=.91+.10*Math.sin(13*angle)+.08*Math.cos(7*angle);
            float x=(float)(r*Math.cos(angle)), y=(float)(r*Math.sin(angle));
            if(i==0) hole.moveTo(x,y); else hole.lineTo(x,y);
        }
        hole.close();
    }

    void clear() { pending.clear(); marks.clear(); }
    int size() { return marks.size(); }
    void aim(FloorView.Sample frame, boolean clear, int ammo, double now) {
        while(!pending.isEmpty() && now-pending.peek().time>1) pending.remove();
        if(pending.size()>=ammo) return;
        Surface hit=clear && frame!=null && frame.tracked() && now>=frame.at() &&
                now-frame.at()<.25 ? frame.surface():null;
        pending.add(new Tap(now,hit));
    }

    void confirm(boolean miss, Game.Weapon weapon, double now) {
        Tap tap=pending.poll();
        if(tap==null || tap.surface==null || !miss || weapon==Game.Weapon.GRENADE || now-tap.time>1) return;
        if(marks.size()==40) marks.remove();
        float radius=weapon==Game.Weapon.SHOTGUN?.044f:weapon.rifle()?.029f:.023f;
        marks.add(new Mark(tap.surface,now+.14,radius));
    }

    private void project(float[] result, float[] m, float[] point, float[] axis, float r) {
        for(int j=0;j<3;j++) world[j]=point[j]+(axis==null?0:r*axis[j]);
        Matrix.multiplyMV(result,0,m,0,world,0);
    }

    void draw(Canvas c,FloorView.Sample frame,float w,float h,float zoom,double now) {
        while(!marks.isEmpty() && now-marks.peek().due>28) marks.remove();
        if(marks.isEmpty() || frame==null || !frame.tracked() || now-frame.at()>.25) return;
        float sx=w*zoom/2,sy=h*zoom/2;
        for(Mark mark:marks) {
            double age=now-mark.due;
            if(age<0) continue;
            var surface=mark.surface;
            float[] m=frame.matrix();
            project(center,m,surface.point,null,0);
            if(center[3]<.1f) continue;
            float x=sx*center[0]/center[3],y=-sy*center[1]/center[3];
            if(Math.abs(x)>w*.52f || Math.abs(y)>h*.52f) continue;
            if(Math.hypot(x,y)<12 && frame.obstacle()+.12f<center[3]) continue;
            project(edge,m,surface.point,surface.tangent,mark.radius);
            float ux=sx*edge[0]/edge[3]-x,uy=-sy*edge[1]/edge[3]-y;
            project(edge,m,surface.point,surface.bitangent,mark.radius);
            float vx=sx*edge[0]/edge[3]-x,vy=-sy*edge[1]/edge[3]-y;
            float area=Math.abs(ux*vy-uy*vx);
            if(area<.12f) continue;
            float alpha=(float)Math.min(1,(28-age)*.5);
            c.save();
            c.translate(w/2+x,h/2+y);
            // Project both surface axes. Grazing shots leave foreshortened marks.
            float theta=.5f*(float)Math.atan2(2*(ux*uy+vx*vy),ux*ux+vx*vx-uy*uy-vy*vy);
            float radius=(float)Math.hypot(ux*Math.cos(theta)+uy*Math.sin(theta),
                    vx*Math.cos(theta)+vy*Math.sin(theta));
            c.rotate((float)Math.toDegrees(theta));
            c.scale(radius,area/radius);
            paint.setColor(Color.argb((int)(70*alpha),30,26,20));
            c.drawPath(hole,paint);
            c.scale(.63f,.63f);
            paint.setColor(Color.argb((int)(163*alpha),194,180,154));
            c.drawPath(hole,paint);
            c.scale(.72f,.72f);
            paint.setColor(Color.argb((int)(250*alpha),17,13,12));
            c.drawPath(hole,paint);
            if(age<.08) {
                paint.setColor(Color.argb((int)(255*(1-age/.08)),255,204,95));
                c.drawCircle(0,0,2,paint);
            }
            c.restore();
        }
    }
}
