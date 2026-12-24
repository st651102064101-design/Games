package design.st651102064101.games.popback;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.PointF;
import com.google.mediapipe.framework.image.BitmapImageBuilder;
import com.google.mediapipe.framework.image.MPImage;
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark;
import com.google.mediapipe.tasks.core.BaseOptions;
import com.google.mediapipe.tasks.vision.core.RunningMode;
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker;
import java.util.ArrayList;
import java.util.List;

record Sight(Game.Zone zone, PointF label, float aspect, boolean verified, boolean crowded, double capturedAt) {
    // Include CameraX exposure and MediaPipe latency. A newer exposure must still
    // confirm the exact zone before the tap can become a hit.
    static final double FRAME_LIMIT = .25;
    static final double CONFIRM_LIMIT = .34;
    static final Sight EMPTY = new Sight(Game.Zone.MISS,null,1,false,false,Double.NEGATIVE_INFINITY);

    boolean fresh(double now) {
        return label != null && verified && !crowded && now >= capturedAt && now - capturedAt <= FRAME_LIMIT;
    }

    Game.Zone damageZone(double now) { return fresh(now) ? zone : Game.Zone.MISS; }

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
            return eligible && sight.damageZone(now) == shot.zone ? shot.zone : Game.Zone.MISS;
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
        boolean accepts(PointF badge) {
            return Math.abs(badge.x-shoulder.x) < width*.82 &&
                    badge.y > shoulder.y-unit*.68 && badge.y < shoulder.y+unit*.89;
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
        float[] shirt(Bitmap frame) {
            float[] rgb = new float[3];
            int count = 0;
            for (float f : new float[]{.43f,.54f,.65f,.76f}) {
                for (float offset : new float[]{-.29f,-.15f,.15f,.29f}) {
                    float x = shoulder.x+f*(hips.x-shoulder.x)+offset*width;
                    float y = shoulder.y+f*(hips.y-shoulder.y);
                    if (x < 0 || y < 0 || x >= 1 || y >= 1) continue;
                    int pixel = frame.getPixel((int)(x*frame.getWidth()), (int)(y*frame.getHeight()));
                    for (int i=0; i<3; i++) rgb[i] += (pixel >> (16-i*8)) & 255;
                    count++;
                }
            }
            if (count < 8) return null;
            for (int i=0; i<3; i++) rgb[i] /= count*255f;
            return rgb;
        }
    }

    record Candidate(Pose pose, float[] color) {}

    static final class Tracker {
        private float[] color;
        private Pose last;
        private double seen;
        private int streak;
        private boolean reacquiring;
        void resume(double time) {
            if (color == null) return;
            seen = time;
            reacquiring = true;
            streak = 0;
        }

        Sight sample(List<Candidate> people, PointF badge, double time) {
            double age = time-seen;
            Candidate best = null;
            int matches = 0;
            for (Candidate candidate : people) {
                Pose p = candidate.pose;
                if (!p.valid()) continue;
                if (badge != null) {
                    if (!p.accepts(badge)) continue;
                } else {
                    if (last == null || age > (reacquiring ? 5 : 2)) continue;
                    double distance = 0;
                    for (int i=0; i<3; i++) distance += Math.pow(color[i]-candidate.color[i],2);
                    distance = Math.sqrt(distance);
                    double travel = Math.hypot(p.shoulder.x-last.shoulder.x,(p.shoulder.y-last.shoulder.y)/p.aspect);
                    boolean recent = age < .48;
                    if (reacquiring) {
                        if (people.size() != 1 || distance >= .18) continue;
                    } else if (distance >= (recent ? .21 : .105) || p.width/last.width < .52 ||
                            p.width/last.width > 1.90 ||
                            travel >= Math.max(recent ? .13 : .24,last.width*(recent ? 1.1 : 1.5))) continue;
                }
                best = candidate;
                matches++;
            }
            boolean crowded = people.size() > 1;
            if (matches != 1) {
                streak = 0;
                return new Sight(Game.Zone.MISS,null,1,color!=null,crowded,time);
            }
            for (Candidate other : people) {
                Pose p = other.pose;
                if (other != best && (p.hit(.5f,.5f) != Game.Zone.MISS ||
                        Math.abs(p.shoulder.x-best.pose.shoulder.x) < Math.max(p.width,best.pose.width)*.95)) {
                    streak = 0;
                    return new Sight(Game.Zone.MISS,null,1,color!=null,true,time);
                }
            }
            if (badge != null) { color = best.color; streak = 3; }
            else if (age > .48) streak = 0;
            seen = time;
            streak++;
            last = best.pose;
            if (streak < 3) return new Sight(Game.Zone.MISS,null,1,true,crowded,time);
            reacquiring = false;
            return new Sight(last.hit(.5f,.5f),last.label(),last.aspect,true,false,time);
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
                    .setBaseOptions(base).setNumPoses(3).setRunningMode(RunningMode.VIDEO).build());
        }

        Sight detect(Bitmap frame, double capturedAt, PointF badge) {
            return detect(frame,capturedAt,badge,false);
        }

        Sight detect(Bitmap frame, double capturedAt, PointF badge, boolean singlePlayer) {
            lastTime = Math.max(lastTime + 1, (long)(capturedAt * 1000));
            try (MPImage image = new BitmapImageBuilder(frame).build()) {
                List<List<NormalizedLandmark>> people = model.detectForVideo(image, lastTime).landmarks();
                if (singlePlayer && people.size() > 1) {
                    tracker.sample(List.of(),null,capturedAt);
                    return new Sight(Game.Zone.MISS,null,1,false,true,capturedAt);
                }
                List<Candidate> candidates = new ArrayList<>();
                for (List<NormalizedLandmark> landmarks : people) {
                    PointF[] points = new PointF[landmarks.size()];
                    for (int i=0; i<landmarks.size(); i++) {
                        NormalizedLandmark p = landmarks.get(i);
                        if (p.visibility().orElse(0f) >= .32f && p.presence().orElse(0f) >= .32f)
                            points[i] = new PointF(p.x(),p.y());
                    }
                    if (points[11] == null || points[12] == null) continue;
                    Pose pose = new Pose(points,(float)frame.getWidth()/frame.getHeight());
                    if (!pose.valid()) continue;
                    float[] color = pose.shirt(frame);
                    if (color != null) candidates.add(new Candidate(pose,color));
                }
                if (people.size() > 1 && people.size() != candidates.size())
                    return new Sight(Game.Zone.MISS,null,1,false,true,capturedAt);
                return tracker.sample(candidates,badge,capturedAt);
            }
        }

        @Override public void close() { model.close(); }
    }
}
