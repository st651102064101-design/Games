package design.st651102064101.games.popback;

import android.media.SoundPool;
import java.util.Map;

/** Three world-space rotor loops and one takeoff per wave. Updated on the HUD thread. */
final class DroneAudio {
    static final class Mix {
        float gain, pan, rate;
        double bearing;

        // lateral and depth are camera-space metres, independent of projection and zoom.
        void set(float lateral, float depth, float range, boolean covered, float approach, boolean boss, int index) {
            bearing=Math.toDegrees(Math.atan2(lateral,depth));
            float distance = Math.max(.1f, range);
            float rear = Math.max(0, -depth/distance);
            float reach = Math.min(1, 1.25f/distance);
            gain = (boss ? .39f : .235f) * reach * (1 - .32f*rear)
                    * (covered ? .34f : 1) * (1 + .35f*approach);
            pan = Math.min(.9f, Math.max(-.9f, 1.45f*lateral/distance));
            rate = (boss ? .72f : .97f + .032f*(index%3-1)) * (1 + .13f*approach);
        }

        float left() { return gain * (float)Math.cos((pan+1)*Math.PI/4); }
        float right() { return gain * (float)Math.sin((pan+1)*Math.PI/4); }
    }

    private final SoundPool pool;
    private final SurroundAudio surround;
    private final int[] samples = new int[TrainingRound.SLOTS], streams = new int[TrainingRound.SLOTS];
    private final Mix[] current = new Mix[TrainingRound.SLOTS];
    private final int liftoff, spindown;
    private final int[] tails = new int[TrainingRound.SLOTS];
    private int rise;
    private double next;

    DroneAudio(SoundPool pool, Map<String,Integer> cues) {
        this(pool,cues,null);
    }

    DroneAudio(SoundPool pool, Map<String,Integer> cues, SurroundAudio surround) {
        this.pool=pool;
        this.surround=surround;
        for (int i=0; i<samples.length; i++) {
            current[i] = new Mix();
            samples[i] = cues.getOrDefault("rotor"+(i%3), 0);
        }
        liftoff = cues.getOrDefault("liftoff", 0);
        spindown = cues.getOrDefault("spindown", 0);
    }

    void update(Mix[] cues, boolean takeoff, double now) {
        boolean spatial=surround!=null && surround.available();
        if (takeoff && liftoff != 0) {
            Mix launch = new Mix();
            int count = 0;
            for (Mix cue : cues) if (cue.gain > 0) {
                if(count==0) launch.bearing=cue.bearing;
                launch.gain += cue.gain;
                launch.pan += cue.pan;
                count++;
            }
            launch.gain = Math.min(.26f, launch.gain*.7f);
            launch.pan /= Math.max(1, count);
            if (count > 0) rise = play(liftoff,launch,2,false,1,1,spatial);
        }
        boolean adjust = now >= next;
        if (adjust) next = now + .032;
        for (int i=0; i<streams.length; i++) {
            if (i >= cues.length) { stop(i); continue; }
            Mix cue = cues[i], voice = current[i];
            if (streams[i]!=0 && (streams[i]<0)!=spatial) stop(i);
            if (!(cue.gain > 0) || samples[i] == 0) {
                stop(i);
                continue;
            }
            if (!adjust && streams[i] != 0) continue;
            if (streams[i] == 0) {
                voice.gain = 0;
                voice.pan = cue.pan;
                voice.rate = cue.rate;
            }
            voice.gain += (cue.gain - voice.gain) * .26f;
            voice.pan += (cue.pan - voice.pan) * .45f;
            voice.bearing=cue.bearing;
            voice.rate += (cue.rate - voice.rate) * .30f;
            if (streams[i] == 0) {
                // Permanent loops outrank short transients so a burst cannot evict them.
                streams[i] = play(samples[i],voice,5,true,voice.rate,1,spatial);
            } else if(streams[i]<0) {
                surround.update(streams[i],voice.bearing,voice.gain,voice.rate);
            } else {
                pool.setVolume(streams[i], voice.left(), voice.right());
                pool.setRate(streams[i], voice.rate);
            }
        }
    }

    private int play(int sample,Mix voice,int priority,boolean loop,float speed,float scale,boolean spatial) {
        if(spatial) return surround.play(sample,voice.bearing,voice.gain*scale,loop,speed);
        return pool.play(sample,voice.left()*scale,voice.right()*scale,priority,loop?-1:0,speed);
    }

    private void stopStream(int stream) {
        if(stream<0) surround.stop(stream);
        else if(stream>0) pool.stop(stream);
    }

    private void stop(int i) {
        if (streams[i] != 0) stopStream(streams[i]);
        streams[i] = 0;
    }

    int activeRotors() {
        int count = 0;
        for (int stream : streams) if (stream != 0) count++;
        return count;
    }

    void destroyed(int i) {
        if (streams[i] == 0) return;
        boolean spatial=streams[i]<0;
        stop(i);
        Mix voice = current[i];
        if (spindown != 0)
            tails[i] = play(spindown,voice,2,false,1,.85f,spatial);
    }

    void stopLoops() {
        for (int i=0; i<streams.length; i++) stop(i);
        if (rise != 0) stopStream(rise);
        rise = 0;
        next = 0;
    }

    void stop() {
        stopLoops();
        for (int i=0; i<tails.length; i++) {
            if (tails[i] != 0) stopStream(tails[i]);
            tails[i] = 0;
        }
    }
}
