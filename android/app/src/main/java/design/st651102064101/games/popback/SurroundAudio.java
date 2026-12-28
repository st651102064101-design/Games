package design.st651102064101.games.popback;

import android.content.Context;
import android.media.AudioAttributes;
import android.media.AudioDeviceInfo;
import android.media.AudioFormat;
import android.media.AudioManager;
import android.media.AudioTrack;
import android.os.Build;
import java.io.BufferedInputStream;
import java.io.DataInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.util.HashMap;
import java.util.Iterator;
import java.util.Map;

final class SurroundAudio {
    private static final int RATE=48000, MASK=AudioFormat.CHANNEL_OUT_7POINT1_SURROUND, BLOCK=240;
    // Android order is FL FR FC LFE BL BR SL SR. Game sources are full-range.
    private static final int[] SPEAKERS={4,6,0,2,1,7,5};
    private static final double[] ANGLES={-150,-90,-30,0,30,90,150};

    static float[] gains(double bearing,float volume) {
        if (!Double.isFinite(bearing)) bearing=0;
        bearing=Math.IEEEremainder(bearing,360);
        int i=ANGLES.length-1;
        for(int j=0;j<ANGLES.length-1;j++) {
            if(bearing>=ANGLES[j] && bearing<ANGLES[j+1]) { i=j; break; }
        }
        int next=(i+1)%ANGLES.length;
        double end=next==0 ? 210 : ANGLES[next];
        if(bearing<ANGLES[i]) bearing+=360;
        double t=(bearing-ANGLES[i])/(end-ANGLES[i])*Math.PI/2;
        float[] gains=new float[8];
        gains[SPEAKERS[i]]=volume*(float)Math.cos(t);
        gains[SPEAKERS[next]]=volume*(float)Math.sin(t);
        return gains;
    }

    private record Clip(short[] samples,int rate) {}
    private static final class Voice {
        Clip clip;
        double frame;
        float speed;
        float[] gains;
        boolean loop;
    }

    private final AudioManager manager;
    private final AudioAttributes attributes;
    private final Map<Integer,Clip> clips=new HashMap<>();
    private final Map<Integer,Voice> voices=new HashMap<>();
    private AudioTrack track;
    private volatile boolean failed;
    private long nextRouteCheck;
    private int serial;

    SurroundAudio(Context context,AudioAttributes attributes) {
        manager=context.getSystemService(AudioManager.class);
        this.attributes=attributes;
    }

    // Bundled game cues are mono PCM16 WAV. Parse chunks rather than assuming a 44-byte header.
    synchronized void load(int id,InputStream bytes) throws IOException {
        if(id==0) return;
        try (DataInputStream stream=new DataInputStream(new BufferedInputStream(bytes))) {
            if(stream.readInt()!=0x52494646) return;
            stream.readInt();
            if(stream.readInt()!=0x57415645) return;
            int rate=0;
            while(true) {
                int type=stream.readInt(), size=Integer.reverseBytes(stream.readInt());
                if(size<0 || size>2_000_000) return;
                if(type==0x666d7420 && size>=16) {
                    int format=Short.reverseBytes(stream.readShort()), channels=Short.reverseBytes(stream.readShort());
                    rate=Integer.reverseBytes(stream.readInt());
                    stream.skipBytes(6);
                    int depth=Short.reverseBytes(stream.readShort());
                    if(format!=1 || channels!=1 || depth!=16 || rate<=0) return;
                    stream.skipBytes(size-16+(size&1));
                } else if(type==0x64617461 && rate>0) {
                    short[] pcm=new short[size/2];
                    for(int i=0;i<pcm.length;i++) pcm[i]=Short.reverseBytes(stream.readShort());
                    if(pcm.length>1) clips.put(id,new Clip(pcm,rate));
                    return;
                } else if(stream.skipBytes(size+(size&1)) < size) return;
            }
        }
    }

    synchronized boolean available() {
        long now=android.os.SystemClock.elapsedRealtime();
        if(now<nextRouteCheck) return track!=null && !failed;
        nextRouteCheck=now+750;
        AudioFormat format=new AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(RATE).setChannelMask(MASK).build();
        boolean supported=false;
        if(Build.VERSION.SDK_INT>=33) {
            for(AudioDeviceInfo device:manager.getAudioDevicesForAttributes(attributes)) {
                for(int mask:device.getChannelMasks()) if((mask&MASK)==MASK) supported=true;

            }
            var spatializer=manager.getSpatializer();
            supported |= spatializer.isAvailable() && spatializer.isEnabled() &&
                    spatializer.canBeSpatialized(attributes,format);
        }
        if(!supported || failed) {
            drop();
            if(!supported) failed=false;
            return false;
        }
        if(track!=null) return true;
        try {
            int minimum=AudioTrack.getMinBufferSize(RATE,MASK,AudioFormat.ENCODING_PCM_16BIT);
            if(minimum<=0) return false;
            AudioTrack output=new AudioTrack.Builder().setAudioAttributes(attributes).setAudioFormat(format)
                    .setBufferSizeInBytes(Math.max(minimum,BLOCK*8*2*4)).setTransferMode(AudioTrack.MODE_STREAM).build();
            if(output.getState()!=AudioTrack.STATE_INITIALIZED) { output.release(); return false; }
            try { output.play(); } catch(IllegalStateException e) { output.release(); return false; }
            track=output;
            new Thread(() -> mix(output),"Popback surround").start();
            return true;
        } catch(IllegalArgumentException | UnsupportedOperationException e) { return false; }
    }

    synchronized int play(int sample,double bearing,float volume,boolean loop,float speed) {
        Clip clip=clips.get(sample);
        if(clip==null || !available()) return 0;
        Voice voice=new Voice();
        voice.clip=clip; voice.loop=loop; voice.speed=speed; voice.gains=gains(bearing,volume);
        if(voices.size()>=28) {
            Iterator<Map.Entry<Integer,Voice>> i=voices.entrySet().iterator();
            while(i.hasNext()) { if(!i.next().getValue().loop) { i.remove(); break; } }
            if(voices.size()>=28) return 0;
        }
        int id=--serial;
        voices.put(id,voice);
        return id;
    }

    synchronized void update(int id,double bearing,float volume,float rate) {
        Voice voice=voices.get(id);
        if(voice==null) return;
        voice.gains=gains(bearing,volume);
        voice.speed=rate;
    }

    synchronized void stop(int id) { voices.remove(id); }

    synchronized void drop() {
        voices.clear();
        AudioTrack old=track;
        track=null;
        if(old!=null) try { old.pause(); } catch(IllegalStateException ignored) {}
        nextRouteCheck=0;
    }

    private void mix(AudioTrack output) {
        float[] bus=new float[BLOCK*8];
        short[] buffer=new short[BLOCK*8];
        try {
            while(true) {
                synchronized(this) {
                    if(track!=output) return;
                    java.util.Arrays.fill(bus,0);
                    Iterator<Voice> active=voices.values().iterator();
                    while(active.hasNext()) {
                        Voice v=active.next();
                        short[] pcm=v.clip.samples();
                        for(int f=0;f<BLOCK;f++) {
                            int index=(int)v.frame;
                            if(index>=pcm.length) {
                                if(!v.loop) { active.remove(); break; }
                                v.frame%=pcm.length;
                                index=(int)v.frame;
                            }
                            int following=v.loop ? (index+1)%pcm.length : Math.min(index+1,pcm.length-1);
                            float value=pcm[index]+(pcm[following]-pcm[index])*(float)(v.frame-index);
                            for(int c=0;c<8;c++) bus[f*8+c]+=value*v.gains[c];
                            v.frame+=v.clip.rate()*v.speed/RATE;
                        }
                    }
                }
                for(int i=0;i<buffer.length;i++) buffer[i]=(short)Math.max(-32768,Math.min(32767,bus[i]));
                if(output.write(buffer,0,buffer.length)<0) {
                    synchronized(this) {
                        if(track==output) { failed=true; track=null; voices.clear(); }
                    }
                    return;
                }
            }
        } finally { output.release(); }
    }
}
