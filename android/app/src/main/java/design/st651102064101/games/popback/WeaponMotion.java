package design.st651102064101.games.popback;

import android.content.res.AssetManager;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;
import java.util.Arrays;

// Camera-space tracks matching Core/WeaponMotion.swift. Loaded once per renderer.
final class WeaponMotion {
    static final int DRAW=0,IDLE=1,WALK=2,FIRE=3,RELOAD=4;
    private static final int WIDTH=21;
    private record Track(float seconds,int frames,float[] channels) {}
    private final Track[][] bank=new Track[Game.Weapon.values().length][5];
    private Track[] tracks;
    final float[] values=new float[WIDTH];
    private double elapsed,gait,previous,fireTime,loadTime,lastShot,lastLoad;
    private float stride,speed,aim;
    private int generation=-1;
    float spin,sight;
    double shotAge,loadAge;

    WeaponMotion(AssetManager assets) {
        try (var stream=assets.open("Sidearm/motion.pba"); var bytes=new ByteArrayOutputStream()) {
            byte[] tmp=new byte[16384];
            int n;
            while ((n=stream.read(tmp))>0) bytes.write(tmp,0,n);
            ByteBuffer data=ByteBuffer.wrap(bytes.toByteArray()).order(ByteOrder.LITTLE_ENDIAN);
            if (data.getInt()!=0x31414250 || data.getInt()!=WIDTH || data.getInt()!=bank.length || data.getInt()!=5)
                throw new IOException("Invalid motion library");
            for (Game.Weapon gun:Game.Weapon.values()) for (int clip=0;clip<5;clip++) {
                Track[] row=bank[gun.ordinal()];
                int frames=data.getInt();
                float seconds=data.getFloat();
                float[] channels=new float[frames*WIDTH];
                data.asFloatBuffer().get(channels);
                data.position(data.position()+channels.length*4);
                row[clip]=new Track(clip==RELOAD?(float)gun.reload:seconds,frames,channels);
            }
            if (data.hasRemaining()) throw new IOException("Unexpected data after tracks");
        } catch (IOException ex) { throw new IllegalStateException("Weapon animation",ex); }
    }

    void select(Game.Weapon item) {
        tracks=bank[item.ordinal()];
        elapsed=gait=stride=speed=spin=0;
        lastShot=lastLoad=fireTime=loadTime=-10;
    }
    double length(int clip) { return tracks[clip].seconds; }
    private void mix(int clip,double t,float weight) {
        Track track=tracks[clip];
        if (weight<=0 || t<0 || t>=track.seconds) return;
        double k=t/track.seconds*(track.frames-1);
        int frame=(int)k;
        float f=(float)(k-frame);
        int a=frame*WIDTH,b=Math.min(frame+1,track.frames-1)*WIDTH;
        for (int i=0;i<WIDTH;i++) {
            float x=track.channels[a+i];
            values[i]+=(x+(track.channels[b+i]-x)*f)*weight;
        }
    }
    void sample(int clip,double t) {
        Arrays.fill(values,0);
        mix(clip,t,1);
    }
    void update(Blaster.Frame f) {
        boolean fresh=generation!=f.generation() || tracks!=bank[f.weapon().ordinal()];
        double dt=fresh || f.paused()?0:Math.min(.25,Math.max(0,f.now()-previous));
        previous=f.now();
        if (fresh) {
            generation=f.generation();
            select(f.weapon());
            aim=f.aimed()?1:0;
        }
        elapsed+=dt;
        double shotAt=f.now()-f.kick(),loadAt=f.now()-f.reload();
        if(shotAt>lastShot+.0001 && f.kick()<length(FIRE)) {
            lastShot=shotAt;
            fireTime=elapsed-f.kick();
        }
        if(loadAt>lastLoad+.0001 && f.reload()<length(RELOAD)) {
            lastLoad=loadAt;
            loadTime=elapsed-f.reload();
        }
        shotAge=elapsed-fireTime;
        loadAge=elapsed-loadTime;
        Arrays.fill(values,0);
        if (f.paused() || f.reduced()) {
            aim=sight=f.paused() || f.aimed()?1:0;
            speed=stride=0;
            return;
        }
        boolean loading=loadAge<length(RELOAD),firing=shotAge<length(FIRE);
        aim=clamp(aim+(float)dt*(f.aimed() && !loading?7:-7));
        sight=aim*aim*(3-2*aim);
        boolean move=f.walking() && !f.aimed() && !loading && !firing;
        stride=clamp(stride+(float)dt*(move?4.8f:-8));
        gait+=dt*stride;
        float hip=1-sight;
        if (!loading && !firing) mix(DRAW,elapsed,hip);
        mix(IDLE,elapsed%length(IDLE),hip*(1-stride));
        mix(WALK,gait%length(WALK),hip*stride);
        mix(FIRE,shotAge,1);
        mix(RELOAD,loadAge,1);
        speed=clamp(speed+(float)dt*(shotAge<.10?13:-3.8f));
        spin=(spin+speed*(float)Math.min(dt,.065)*17.4f)%(float)(2*Math.PI);
    }
    private float clamp(float f) { return Math.min(1,Math.max(0,f)); }
}
