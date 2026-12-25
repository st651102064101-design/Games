package design.st651102064101.games.popback;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.PointF;
import com.google.mediapipe.framework.image.BitmapImageBuilder;
import com.google.mediapipe.framework.image.ByteBufferExtractor;
import com.google.mediapipe.framework.image.MPImage;
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark;
import com.google.mediapipe.tasks.core.BaseOptions;
import com.google.mediapipe.tasks.vision.core.RunningMode;
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker;
import java.nio.ByteOrder;
import java.nio.FloatBuffer;
import java.util.ArrayList;
import java.util.List;

record Sight(Game.Zone zone, PointF label, float aspect, boolean verified, boolean crowded, double capturedAt,
             PointF shoulder, float span) {
    Sight(Game.Zone zone,PointF label,float aspect,boolean verified,boolean crowded,double capturedAt) {
        this(zone,label,aspect,verified,crowded,capturedAt,null,0);
    }
    Sight miss() { return new Sight(Game.Zone.MISS,label,aspect,verified,crowded,capturedAt,shoulder,span); }
    // Include CameraX exposure and MediaPipe latency. A newer exposure must still
    // confirm the exact zone before the tap can become a hit.
    static final double FRAME_LIMIT = .25;
    // Bound motion by exposure time, independently of processing latency.
    static final double NEXT_EXPOSURE_LIMIT = .23;
    static final double CONFIRM_LIMIT = NEXT_EXPOSURE_LIMIT + FRAME_LIMIT;
    static final Sight EMPTY = new Sight(Game.Zone.MISS,null,1,false,false,Double.NEGATIVE_INFINITY);

    boolean fresh(double now) {
        return label != null && verified && !crowded && now >= capturedAt && now - capturedAt <= FRAME_LIMIT;
    }

    Game.Zone damageZone(double now) { return fresh(now) ? zone : Game.Zone.MISS; }

    // Match the tracker's three-frame reacquisition. Count exposures, not UI ticks.
    // Empty scenes must also unlock the trigger so a real miss can still be fired.
    static final class Warmup {
        private double last;
        private int remaining;
        private boolean awaitingRoom;
        void restart(double now) { last=now; remaining=3; awaitingRoom=true; }
        void activated() { if (!waiting()) awaitingRoom=false; }
        boolean blocksFire() { return awaitingRoom; }
        boolean waiting() { return remaining>0; }
        void observe(Sight sight,double now) {
            if (!waiting() || sight.capturedAt<=last || sight.capturedAt>now ||
                    now-sight.capturedAt>FRAME_LIMIT) return;
            if (sight.capturedAt-last>.48) remaining=3;
            last=sight.capturedAt;
            remaining--;
        }
    }

    static final class Grip {
        private double last = Double.NEGATIVE_INFINITY;
        private int count;
        void sample(double x, double y, double z, double now) {
            double g = Math.sqrt(x*x + y*y + z*z);
            if (now-last > .25) count = 0;
            count = g >= .65 && g <= 1.35 && Math.abs(z) < g*.80 ? Math.min(3,count+1) : 0;
            last = now;
        }
        boolean held(double now) { return count >= 3 && now >= last && now-last <= .25; }
    }

    // Preserve tap order while the next camera frame confirms or rejects each hit.
    static final class ShotQueue {
        private record Tap(double time, Game.Zone zone) {}
        private final java.util.ArrayDeque<Tap> pending = new java.util.ArrayDeque<>();
        void tap(Game.Zone zone, double now) {
            if (pending.size() < 6) pending.add(new Tap(now,zone));
        }
        void clear() { pending.clear(); }
        Game.Zone poll(Sight sight, boolean active, double now) {
            Tap shot = pending.peek();
            if (shot == null) return null;
            boolean eligible = active && shot.zone != Game.Zone.MISS && now-shot.time <= CONFIRM_LIMIT;
            if (eligible && sight.capturedAt <= shot.time) return null;
            pending.remove();
            return eligible && sight.capturedAt-shot.time <= NEXT_EXPOSURE_LIMIT &&
                    sight.damageZone(now) == shot.zone ? shot.zone : Game.Zone.MISS;
        }
    }

    // MediaPipe landmarks in upright camera space. Divide vertical distances by the
    // aspect ratio to express every radius in units of image width, as in Target.swift.
    static final class Pose {
        final PointF[] points;
        final PointF shoulder, hips, face;
        final float aspect, width, unit;

        Pose(PointF[] p, float aspect) {
            points = p;
            this.aspect = aspect;
            shoulder = middle(p[11],p[12]);
            width = Math.abs(p[11].x-p[12].x);
            unit = aspect*width;
            hips = p[23] != null && p[24] != null ? middle(p[23],p[24]) :
                    shoulder;
            if (p[0] == null && p[2] != null && p[5] != null) {
                face = middle(p[2],p[5]);
                face.y += unit*.075f;
            } else face = p[0];
        }
        private static PointF middle(PointF a, PointF b) {
            return new PointF((a.x+b.x)/2,(a.y+b.y)/2);
        }
        boolean valid() {
            return width > .043 && Math.abs(points[11].y-points[12].y) < unit*.82 &&
                    visible(face) && visible(points[11]) && visible(points[12]) &&
                    visible(points[23]) && visible(points[24]) &&
                    face.y < shoulder.y && Math.abs(face.x-shoulder.x) < width*.8 &&
                    Math.min(points[23].y,points[24].y) > shoulder.y+.05;
        }
        private boolean visible(PointF p) {
            return p != null && p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1;
        }
        PointF label() {
            return face == null ? new PointF(shoulder.x, shoulder.y-unit*.75f) :
                    new PointF(face.x, face.y-unit*.39f);
        }
        private boolean near(float x, float y, int a, int b, double radius) {
            PointF start = points[a], end = points[b];
            if (start == null || end == null) return false;
            float dx = end.x-start.x, dy = (end.y-start.y)/aspect;
            x -= start.x;
            y = (y-start.y)/aspect;
            float t = Math.max(0, Math.min(1, (x*dx+y*dy)/Math.max(1e-6f,dx*dx+dy*dy)));
            return Math.hypot(x-dx*t,y-dy*t) < width*radius;
        }
        Game.Zone hit(float x, float y) {
            if (!valid()) return Game.Zone.MISS;
            if (face != null && face.y < shoulder.y &&
                    Math.hypot((x-face.x)/(width*.245),(y-face.y)/(unit*.32)) <= 1) return Game.Zone.HEAD;
            float f = (y-shoulder.y)/(hips.y-shoulder.y);
            if (f >= -.05 && f <= 1.04 &&
                    Math.abs(x-(shoulder.x+f*(hips.x-shoulder.x))) <= width*(.51-.1*f))
                return Game.Zone.TORSO;
            for (int i=0; i<=1; i++) {
                if (near(x,y,11+i,13+i,.14) || near(x,y,13+i,15+i,.12)) return Game.Zone.ARM;
                if (near(x,y,23+i,25+i,.18) || near(x,y,25+i,27+i,.14)) return Game.Zone.LEG;
            }
            return Game.Zone.MISS;
        }
        Clothing clothing(Bitmap frame) {
            int[] shirt = new int[16];
            int count = 0;
            for (float f : new float[]{.43f,.54f,.65f,.76f}) {
                for (float offset : new float[]{-.29f,-.15f,.15f,.29f}) {
                    float x = shoulder.x+f*(hips.x-shoulder.x)+offset*width;
                    float y = shoulder.y+f*(hips.y-shoulder.y);
                    if (x < 0 || x >= 1 || y < 0 || y >= 1) continue;
                    shirt[count++] = frame.getPixel((int)(x*frame.getWidth()), (int)(y*frame.getHeight()));
                }
            }
            if (count < 8) return null;
            int[] legs = new int[12];
            int n = 0;
            if (points[25] != null && points[26] != null) {
                for (int i=0;i<2;i++) {
                    PointF hip = points[23+i], knee = points[25+i];
                    for (float f : new float[]{.16f,.25f,.34f}) {
                        for (float offset : new float[]{-.04f,.04f}) {
                            float x = hip.x+f*(knee.x-hip.x)+offset*width;
                            float y = hip.y+f*(knee.y-hip.y);
                            if (x < 0 || x >= 1 || y < 0 || y >= 1) continue;
                            legs[n++] = frame.getPixel((int)(x*frame.getWidth()),(int)(y*frame.getHeight()));
                        }
                    }
                }
            }
            return new Clothing(java.util.Arrays.copyOf(shirt,count),n>=10 ? java.util.Arrays.copyOf(legs,n) : null);
        }
    }

    // Keep the mean and spread per RGB channel, never the pixels.
    static final class Clothing {
        private final float[] shirt, legs;
        Clothing(int[] shirt, int[] legs) {
            this.shirt = region(shirt);
            this.legs = legs == null ? null : region(legs);
        }
        private static float[] region(int[] pixels) {
            float[] result = new float[6];
            for (int i=0;i<3;i++) {
                double sum=0, squares=0;
                for (int pixel : pixels) {
                    double value = ((pixel >> (16-8*i)) & 255)/255.0;
                    sum += value;
                    squares += value*value;
                }
                double mean = sum/pixels.length;
                result[i] = (float)mean;
                result[3+i] = (float)Math.sqrt(Math.max(0,squares/pixels.length-mean*mean));
            }
            return result;
        }
        private static boolean close(float[] a,float[] b,double limit) {
            double color=0, spread=0;
            for (int i=0;i<3;i++) {
                color += Math.pow(a[i]-b[i],2);
                spread += Math.pow(a[i+3]-b[i+3],2);
            }
            return color < limit*limit && spread < .28*.28;
        }
        boolean matches(Clothing other, double limit) {
            return close(shirt,other.shirt,limit) &&
                    (legs == null || other.legs == null || close(legs,other.legs,.30));
        }
    }

    record Candidate(Pose pose, Clothing clothing, boolean onPerson) {}

    static final class Tracker {
        private Clothing outfit;
        private Pose last;
        private double seen;
        private int streak;
        private boolean reacquiring;
        private Candidate pending;
        private double previous, since;
        private int count;

        private boolean enroll(List<Candidate> people,double now) {
            if (people.size()!=1 || !people.get(0).onPerson || people.get(0).pose.hit(.5f,.5f)!=Game.Zone.TORSO) {
                pending = null;
                return false;
            }
            Candidate current = people.get(0);
            Pose p = current.pose;
            double gap = now-previous;
            previous = now;
            if (pending==null || gap<=0 || gap>.36 ||
                    Math.abs(p.shoulder.x-pending.pose.shoulder.x)>=.075 ||
                    Math.abs(p.shoulder.y-pending.pose.shoulder.y)>=.10 ||
                    p.width/pending.pose.width < .70 || p.width/pending.pose.width > 1.35 ||
                    !pending.clothing.matches(current.clothing,.16)) {
                pending = current;
                since = now;
                count = 1;
                return false;
            }
            return ++count>=4 && now-since>=.45;
        }
        void resume(double time) {
            if (outfit == null) return;
            seen = time;
            reacquiring = true;
            streak = 0;
        }

        Sight sample(List<Candidate> people, boolean pairing, double time) {
            boolean joining = pairing && outfit==null;
            if (joining && !enroll(people,time)) return new Sight(Game.Zone.MISS,null,1,false,people.size()>1,time);
            double age = time-seen;
            Candidate best = null;
            int matches = 0;
            for (Candidate candidate : people) {
                Pose p = candidate.pose;
                if (!p.valid()) continue;
                if (!joining) {
                    if (last == null || age > (reacquiring ? 5 : 2)) continue;
                    double limit = reacquiring ? .18 : (age < .48 ? .21 : .105);
                    if (!outfit.matches(candidate.clothing,limit)) continue;
                    double travel = Math.hypot(p.shoulder.x-last.shoulder.x,(p.shoulder.y-last.shoulder.y)/p.aspect);
                    boolean recent = age < .48;
                    if (reacquiring) {
                        if (people.size() != 1) continue;
                    } else if (p.width/last.width < .52 ||
                            p.width/last.width > 1.90 ||
                            travel >= Math.max(recent ? .13 : .24,last.width*(recent ? 1.1 : 1.5))) continue;
                }
                best = candidate;
                matches++;
            }
            boolean crowded = people.size() > 1;
            if (matches != 1) {
                streak = 0;
                return new Sight(Game.Zone.MISS,null,1,outfit!=null,crowded,time);
            }
            for (Candidate other : people) {
                Pose p = other.pose;
                if (other != best && (p.hit(.5f,.5f) != Game.Zone.MISS ||
                        Math.abs(p.shoulder.x-best.pose.shoulder.x) < Math.max(p.width,best.pose.width)*.95)) {
                    streak = 0;
                    return new Sight(Game.Zone.MISS,null,1,outfit!=null,true,time);
                }
            }
            if (joining) { pending=null; outfit = best.clothing; streak = 3; }
            else if (age > .48) streak = 0;
            seen = time;
            streak++;
            last = best.pose;
            if (streak < 3) return new Sight(Game.Zone.MISS,null,1,true,crowded,time);
            reacquiring = false;
            return new Sight(best.onPerson ? last.hit(.5f,.5f) : Game.Zone.MISS,last.label(),last.aspect,true,false,time,last.shoulder,last.width);
        }
    }

    static final class Detector implements AutoCloseable {
        private final PoseLandmarker model;
        private long lastTime;
        private Tracker tracker = new Tracker();
        void reset() { tracker = new Tracker(); }
        void resume() { tracker.resume(Game.clock()); }

        Detector(Context context) {
            BaseOptions base = BaseOptions.builder().setModelAssetPath("pose.task").build();
            model = PoseLandmarker.createFromOptions(context, PoseLandmarker.PoseLandmarkerOptions.builder()
                    .setBaseOptions(base).setNumPoses(3).setRunningMode(RunningMode.VIDEO)
                    .setOutputSegmentationMasks(true).build());
        }

        Sight detect(Bitmap frame, double capturedAt, boolean pairing, boolean singlePlayer) {
            lastTime = Math.max(lastTime + 1, (long)(capturedAt * 1000));
            try (MPImage image = new BitmapImageBuilder(frame).build()) {
                var result = model.detectForVideo(image,lastTime);
                var masks = result.segmentationMasks().orElse(List.of());
                try {
                    return track(frame,capturedAt,pairing,singlePlayer,result.landmarks(),masks);
                } finally {
                    for (MPImage mask:masks) mask.close();
                }
            }
        }

        // PoseLandmarker gives one float mask for each pose, in detection order.
        static boolean coversCenter(FloatBuffer values, int w, int h) {
            if (w < 3 || h < 3 || (long)w*h > values.limit()) return false;
            int center = h/2*w+w/2;
            if (!(values.get(center) >= .65f)) return false;
            int step = Math.max(1,Math.min(w,h)/240), votes = 0;
            for (int x=-1; x<=1; x++) {
                for (int y=-1; y<=1; y++) {
                    if (values.get(center+(x+y*w)*step) >= .65f) votes++;
                }
            }
            return votes >= 5;
        }

        private static boolean coversCenter(MPImage mask) {
            if (mask.getContainedImageProperties().get(0).getImageFormat() != MPImage.IMAGE_FORMAT_VEC32F1)
                return false;
            var values = ByteBufferExtractor.extract(mask).order(ByteOrder.nativeOrder()).asFloatBuffer();
            return coversCenter(values,mask.getWidth(),mask.getHeight());
        }

        private Sight track(Bitmap frame,double capturedAt,boolean pairing,boolean singlePlayer,
                            List<List<NormalizedLandmark>> people,List<MPImage> masks) {
            if (singlePlayer && people.size() > 1) {
                tracker.sample(List.of(),pairing,capturedAt);
                return new Sight(Game.Zone.MISS,null,1,false,true,capturedAt);
            }
            List<Candidate> candidates = new ArrayList<>();
            for (int index=0;index<people.size();index++) {
                var landmarks = people.get(index);
                PointF[] points = new PointF[landmarks.size()];
                for (int i=0; i<landmarks.size(); i++) {
                    NormalizedLandmark p = landmarks.get(i);
                    if (p.visibility().orElse(0f) >= .32f && p.presence().orElse(0f) >= .32f)
                        points[i] = new PointF(p.x(),p.y());
                }
                if (points[11] == null || points[12] == null) continue;
                Pose pose = new Pose(points,(float)frame.getWidth()/frame.getHeight());
                if (!pose.valid()) continue;
                Clothing outfit = pose.clothing(frame);
                if (outfit == null) continue;
                boolean onPerson = people.size() == masks.size() && coversCenter(masks.get(index));
                candidates.add(new Candidate(pose,outfit,onPerson));
            }
            if (people.size() > 1 && people.size() != candidates.size()) {
                tracker.sample(List.of(),pairing,capturedAt);
                return new Sight(Game.Zone.MISS,null,1,false,true,capturedAt);
            }
            return tracker.sample(candidates,pairing,capturedAt);
        }

        @Override public void close() { model.close(); }
    }
}
