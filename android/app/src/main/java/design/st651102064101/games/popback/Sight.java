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
             PointF shoulder, float span,int color,Clothing shirt,boolean multiple) {
    Sight(Game.Zone zone,PointF label,float aspect,boolean verified,boolean crowded,double capturedAt,
          PointF shoulder,float span,int color) {
        this(zone,label,aspect,verified,crowded,capturedAt,shoulder,span,color,null,false);
    }
    Sight(Game.Zone zone, PointF label,float aspect,boolean verified,boolean crowded,double capturedAt,PointF shoulder,float span) {
        this(zone,label,aspect,verified,crowded,capturedAt,shoulder,span,-1);
    }
    Sight(Game.Zone zone,PointF label,float aspect,boolean verified,boolean crowded,double capturedAt) {
        this(zone,label,aspect,verified,crowded,capturedAt,null,0);
    }
    Sight miss() { return new Sight(Game.Zone.MISS,label,aspect,verified,crowded,capturedAt,shoulder,span,color,shirt,multiple); }
    // Bound both camera latency and the time separating the two exposures.
    // A partial person can veto a decal even if no hit zone was verified.
    private static final float PARTIAL_PERSON=-1;
    boolean personObserved() { return verified || crowded || span==PARTIAL_PERSON; }
    static final double FRAME_LIMIT = .25;
    // Bound motion by exposure time, independently of processing latency.
    static final double NEXT_EXPOSURE_LIMIT = .23;
    static final double CONFIRM_LIMIT = NEXT_EXPOSURE_LIMIT + FRAME_LIMIT;
    static final Sight EMPTY = new Sight(Game.Zone.MISS,null,1,false,false,Double.NEGATIVE_INFINITY);

    boolean fresh(double now) {
        return label != null && verified && !crowded && now >= capturedAt && now - capturedAt <= FRAME_LIMIT;
    }

    Game.Zone damageZone(double now) { return fresh(now) ? zone : Game.Zone.MISS; }

    // Require three fresh frames after resume. Count exposures, not UI ticks.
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

    // Same hysteresis for CameraX and the ARCore luma sample.
    static final class LowLight {
        private double since=-1;
        private boolean dark;
        boolean sample(double level,double now) {
            if (level<.15) {
                if (since<0) since=now;
                if (now-since>=.55) dark=true;
            } else if (level>.22) {
                since=-1;
                dark=false;
            }
            return dark;
        }
    }

    // Two spaced peaks reject taps. An expired or horizontal sample stops the carry.
    static final class Gait {
        private double peak=-1e9, last=-1e9, until=-1e9;
        private boolean high;
        void sample(double x,double y,double z,double at,boolean live) {
            double g=Math.sqrt(x*x+y*y+z*z);
            if (!live || at<=last || Math.abs(z)>=.8*g || !(g>=.55 && g<=1.65)) {
                peak=last=until=-1e9;
                high=false;
                return;
            }
            if (at-last>.25) { peak=until=-1e9; high=false; }
            last=at;
            if (g<1.025) high=false;
            if (g>1.075 && !high) {
                high=true;
                double gap=at-peak;
                if (gap<.24) return;
                if (gap<=.82) until=at+.83;
                peak=at;
            }
        }
        boolean moving(double at) { return at<=until && at>=last && at-last<=.25; }
    }

    // Mirror Core/Target.swift. Trigger once per raised-to-flat gesture.
    static final class TiltPause {
        private double last=Double.NEGATIVE_INFINITY, since=Double.NaN;
        private boolean armed, positive, fromTilt;
        private int upright;
        boolean lift(double x,double y,double z,double at,boolean paused,boolean enabled) {
            if(!enabled) {
                armed=fromTilt=false;
                upright=0;
                since=Double.NaN;
                return false;
            }
            if(!fromTilt || !paused) return false;
            double g=Math.sqrt(x*x+y*y+z*z);
            if(at<=last) return false;
            if(at-last>.25) upright=0;
            last=at;
            upright=g>=.75 && g<=1.25 && Math.abs(z)<.70*g ? upright+1:0;
            if(upright<2) return false;
            upright=0;
            fromTilt=false;
            return true;
        }

        boolean sample(double x,double y,double z,double time,boolean live) {
            if (!live || time<=last || time-last>.25) {
                armed=false;
                since=Double.NaN;
            }
            last=time;
            double magnitude=Math.sqrt(x*x+y*y+z*z);
            if (!live || !(magnitude>=.8 && magnitude<=1.2)) {
                since=Double.NaN;
                return false;
            }
            double vertical=Math.abs(z)/magnitude;
            if (vertical<.72) armed=true;
            if (!armed || vertical<.965) { since=Double.NaN; return false; }
            if (Double.isNaN(since) || positive!=(z>0)) {
                since=time;
                positive=z>0;
            }
            if (time-since<.45) return false;
            armed=false;
            since=Double.NaN;
            fromTilt=true;
            return true;
        }
    }

    static final class History {
        private Sight previous;
        private final float[] reference=new float[3];
        private int samples;
        Sight filter(Sight s,boolean team,double now) {
            if(s.crowded || (!team && s.multiple)) {
                previous=null;
                return new Sight(Game.Zone.MISS,null,s.aspect,false,true,s.capturedAt);
            }
            if(!s.fresh(now) || s.zone==Game.Zone.MISS) return s;
            Sight old=previous;
            if(old!=null && s.capturedAt<=old.capturedAt) return s.miss();
            previous=s;
            if(old!=null && s.capturedAt-old.capturedAt<.30 && old.confirmed(s,team)==Game.Zone.MISS)
                return s.miss();
            if(!team && s.shirt!=null) {
                if(samples>=3) {
                    if(s.shirt.differs(reference)) return s.miss();
                } else {
                    samples++;
                    for(int i=0;i<3;i++) reference[i]+=(s.shirt.shirt[i]-reference[i])/samples;
                }
            }
            return s;
        }
    }

    static final class Grip {
        private boolean flat;
        boolean flatSample(double now) { return flat && now>=last && now-last<=.25; }
        private double last = Double.NEGATIVE_INFINITY;
        private int count;
        void sample(double x, double y, double z, double now) {
            double g = Math.sqrt(x*x + y*y + z*z);
            flat=g>=.65 && g<=1.35 && Math.abs(z)>=g*.80;
            if (now-last > .25) count = 0;
            count = g >= .65 && g <= 1.35 && Math.abs(z) < g*.80 ? Math.min(3,count+1) : 0;
            last = now;
        }
        boolean held(double now) { return count >= 3 && now >= last && now-last <= .25; }
    }

    Game.Zone confirmed(Sight next,boolean team) {
        if(shirt!=null && next.shirt!=null && shirt.differs(next.shirt.shirt)) return Game.Zone.MISS;
        if (zone==Game.Zone.MISS || next.zone==Game.Zone.MISS || !verified || !next.verified ||
                crowded || next.crowded || (!team && (multiple || next.multiple)) || shoulder==null || next.shoulder==null ||
                !(span>0 && next.span>0 && aspect>0 && Math.abs(aspect-next.aspect)<.025) ||
                (team && (color<0 || color!=next.color)) ||
                (color>=0 && next.color>=0 && color!=next.color)) return Game.Zone.MISS;
        float width=Math.min(span,next.span);
        double motion=Math.hypot(shoulder.x-next.shoulder.x,(shoulder.y-next.shoulder.y)/aspect);
        if (!(Math.max(span,next.span)<=width*1.5 && motion<=width*.62)) return Game.Zone.MISS;
        if (zone==next.zone) return zone;
        if (motion>width*.32 || (zone!=Game.Zone.TORSO && next.zone!=Game.Zone.TORSO)) return Game.Zone.MISS;
        return zone.damage<next.zone.damage ? zone:next.zone;
    }

    // The most recent exposure before a tap may still be in the detector when
    // the player fires. Pair it with the first exposure after the tap.
    static final class ShotQueue {
        private static final class Tap {
            final double time;
            final boolean team;
            Sight before;
            Tap(Sight sight,double now,boolean team) {
                time=now;
                before=sight;
                this.team=team;
            }
        }
        private final java.util.ArrayDeque<Tap> pending = new java.util.ArrayDeque<>();
        void tap(Sight sight,double now,boolean team) {
            if (pending.size()<32) pending.add(new Tap(sight,now,team));
        }
        void clear() { pending.clear(); }
        Game.Zone poll(Sight sight, boolean active, double now) {
            Tap shot = pending.peek();
            if (shot == null) return null;
            for (Tap item:pending) {
                if (sight.capturedAt>item.before.capturedAt && sight.capturedAt<=item.time)
                    item.before=sight;
            }
            boolean eligible = active && now>=shot.time && now-shot.time<=CONFIRM_LIMIT;
            if (eligible && sight.capturedAt<=shot.time) return null;
            pending.remove();
            boolean valid=eligible && sight.capturedAt-shot.time<=NEXT_EXPOSURE_LIMIT &&
                    sight.capturedAt-shot.before.capturedAt<=.30 &&
                    shot.before.fresh(shot.time) && sight.fresh(now);
            return valid ? shot.before.confirmed(sight,shot.team) : Game.Zone.MISS;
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
            if (!(width>=.024f && Math.abs(points[11].y-points[12].y)<unit*.82f &&
                    visible(points[11]) && visible(points[12]) && visible(points[23]) && visible(points[24]) &&
                    Math.min(points[23].y,points[24].y)>shoulder.y+.05f)) return false;
            // Require both legs for distant people or a face hidden behind a phone.
            if (width<=.043f || face==null) {
                if (!leg(points[23],points[25]) || !leg(points[24],points[26])) return false;
            }
            return face==null ? width>.043f :
                    visible(face) && face.y<shoulder.y && Math.abs(face.x-shoulder.x)<width*.8f;
        }
        // Only for an incomplete, square-on torso. Never extrapolate limbs
        // or accept the rest of the person's bounding rectangle as a hit.
        boolean chestAtCenter() {
            if (valid() || !(aspect>0 && Float.isFinite(aspect) && width>=.075f && width<=.68f &&
                    visible(points[11]) && visible(points[12]) &&
                    Math.abs(points[11].y-points[12].y)<unit*.48f &&
                    Math.abs(shoulder.x-.5f)<=width*.34f)) return false;
            float along=(.5f-points[11].x)/(points[12].x-points[11].x);
            float line=points[11].y+along*(points[12].y-points[11].y);
            float offset=(.5f-line)/unit;
            if (!(offset>=-.035f && offset<=.84f)) return false;
            for(int i=23;i<=24;i++) {
                PointF hip=points[i];
                if(hip!=null && !(hip.y>line+unit*.36f && hip.y>.5f)) return false;
            }
            if(face!=null) {
                float rise=(shoulder.y-face.y)/unit;
                return visible(face) && Math.abs(face.x-shoulder.x)<width*.62f && rise>=.13f && rise<=1.10f;
            }
            int support=0;
            for(int i:new int[]{13,14,23,24}) {
                if(visible(points[i]) && points[i].y>line+unit*.10f) support++;
            }
            return support>=2;
        }

        private boolean leg(PointF hip,PointF knee) {
            if (!visible(knee) || knee.y<hip.y-unit*.15f) return false;
            double length=Math.hypot(hip.x-knee.x,(hip.y-knee.y)/aspect);
            return length>=width*.35 && length<=width*2.5;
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
            return new Clothing(java.util.Arrays.copyOf(shirt,count));
        }
    }

    static final class Clothing {
        private final float[] shirt=new float[3];
        Clothing(int[] pixels) {
            for (int pixel:pixels) for (int i=0;i<3;i++)
                shirt[i]+=((pixel>>(16-8*i))&255)/(255f*pixels.length);
        }
        boolean differs(float[] other) {
            for(int i=0;i<3;i++) if(Math.abs(other[i]-shirt[i])>.38f) return true;
            return false;
        }
        int color() {
            float r=shirt[0],g=shirt[1],b=shirt[2];
            double max=Math.max(r,Math.max(g,b));
            if(max<=.19 || max-Math.min(r,Math.min(g,b))<=.12) return -1;
            if(Math.min(r,g)>b*1.45 && Math.abs(r-g)<Math.max(r,g)*.32) return 2;
            if(r>Math.max(g,b)*1.32) return 0;
            if(b>Math.max(r,g)*1.18) return 1;
            if(g>Math.max(r,b)*1.18) return 3;
            return -1;
        }
    }

    record Candidate(Pose pose, Clothing clothing, boolean onPerson) {}

    static Sight freeAim(List<Candidate> people,double time) {
        Candidate target=null;
        for(Candidate person:people) {
            if(!person.pose.valid() || person.pose.hit(.5f,.5f)==Game.Zone.MISS) continue;
            if(target!=null) return new Sight(Game.Zone.MISS,null,1,false,true,time);
            target=person;
        }
        if(target==null || !target.onPerson) return new Sight(Game.Zone.MISS,null,1,false,false,time);
        Pose p=target.pose;
        int color=target.clothing.color();
        for(Candidate c:people) if(c!=target && c.clothing.color()==color) color=-1;
        return new Sight(p.hit(.5f,.5f),p.label(),p.aspect,true,false,time,p.shoulder,p.width,color,target.clothing,people.size()>1);
    }

    static final class Detector implements AutoCloseable {
        private final Context context;
        private PoseLandmarker model;
        private int width,height;
        private long lastTime;
        Detector(Context context) {
            this.context=context;
            createModel();
        }
        private void createModel() {
            BaseOptions base = BaseOptions.builder().setModelAssetPath("pose.task").build();
            model = PoseLandmarker.createFromOptions(context, PoseLandmarker.PoseLandmarkerOptions.builder()
                    .setBaseOptions(base).setNumPoses(3).setRunningMode(RunningMode.VIDEO)
                    // Associate the same player through a quick scale change. This
                    // sets the tracking overlap, not pose or mask confidence.
                    .setMinTrackingConfidence(.25f)
                    // Suppress weak duplicate detections when a cropped torso fills the frame.
                    .setMinPoseDetectionConfidence(.65f)
                    .setOutputSegmentationMasks(true).build());
        }

        Sight detect(Bitmap frame, double capturedAt, boolean singlePlayer) {
            // MediaPipe exposes float masks as packed buffers. Odd camera
            // widths can leave padding at the end of every native row.
            int w=frame.getWidth(), h=frame.getHeight(), aligned=(w+15)&~15;
            if(w==aligned) return detectPacked(frame,capturedAt,singlePlayer);
            Bitmap input=Bitmap.createScaledBitmap(frame,aligned,Math.round(h*(aligned/(float)w)),true);
            try { return detectPacked(input,capturedAt,singlePlayer); }
            finally { input.recycle(); }
        }

        private Sight detectPacked(Bitmap frame,double capturedAt,boolean singlePlayer) {
            // MediaPipe video tracking carries regions across frames. An old
            // region can duplicate a pose when the input size changes.
            if(width!=0 && (width!=frame.getWidth() || height!=frame.getHeight())) {
                model.close();
                createModel();
            }
            width=frame.getWidth();
            height=frame.getHeight();
            lastTime = Math.max(lastTime + 1, (long)(capturedAt * 1000));
            try (MPImage image = new BitmapImageBuilder(frame).build()) {
                var result = model.detectForVideo(image,lastTime);
                var masks = result.segmentationMasks().orElse(List.of());
                try {
                    if (!result.landmarks().isEmpty() && result.landmarks().size()!=masks.size())
                        throw new IllegalStateException("Missing segmentation result");
                    return track(frame,capturedAt,singlePlayer,result.landmarks(),masks);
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

        static boolean coversChest(FloatBuffer values,int w,int h,Pose pose) {
            if (!pose.chestAtCenter() || !coversCenter(values,w,h) || !(values.get(h/2*w+w/2)>=.82f)) return false;
            float cy=pose.shoulder.y+pose.unit*.12f;
            if (!(cy>=0 && cy<=1)) return false;
            for(int row=0;row<3;row++) {
                float t=row*.5f;
                int y=(int)((.5f+t*(cy-.5f))*h);
                if (y<0 || y>=h) return false;
                int votes=0;
                for(int col=-2;col<=2;col++) {
                    int x=(int)((.5f+t*(pose.shoulder.x-.5f)+col*.09f*pose.width)*w);
                    if (x<0 || x>=w) return false;
                    if (values.get(y*w+x)>=.70f) votes++;
                }
                if(votes<4) return false;
            }
            return true;
        }

        private static FloatBuffer confidence(MPImage mask) {
            if (mask.getContainedImageProperties().get(0).getImageFormat() != MPImage.IMAGE_FORMAT_VEC32F1)
                throw new IllegalStateException("Invalid segmentation format");
            return ByteBufferExtractor.extract(mask).order(ByteOrder.nativeOrder()).asFloatBuffer();
        }

        private static boolean strong(NormalizedLandmark joint) {
            return joint.presence().orElse(0f)>=.65f && joint.visibility().orElse(0f)>=.65f;
        }

        // A nearby shoulder may touch the model's detection crop. Require
        // a clear face, both visible shoulders and one high-confidence anchor
        // before using a weaker second shoulder. The center mask is mandatory.
        static boolean supportedShoulders(Pose pose,List<NormalizedLandmark> joints) {
            var a=joints.get(11);
            var b=joints.get(12);
            if (strong(a) && strong(b)) return true;
            if (pose.width<.25f || pose.face==null || !strong(joints.get(0)) ||
                    !(strong(a) || strong(b))) return false;
            var other=strong(a) ? b:a;
            return other.presence().orElse(0f)>=.55f && other.visibility().orElse(0f)>=.90f;
        }

        private Sight track(Bitmap frame,double capturedAt,boolean singlePlayer,
                            List<List<NormalizedLandmark>> people,List<MPImage> masks) {
            if (singlePlayer && people.size() > 1) {
                return new Sight(Game.Zone.MISS,null,1,false,true,capturedAt);
            }
            List<Candidate> candidates = new ArrayList<>();
            boolean uncertain=false;
            for (int index=0;index<people.size();index++) {
                var landmarks = people.get(index);
                PointF[] points = new PointF[landmarks.size()];
                for (int i=0; i<landmarks.size(); i++) {
                    NormalizedLandmark p = landmarks.get(i);
                    if (p.visibility().orElse(0f) >= .32f && p.presence().orElse(0f) >= .32f)
                        points[i] = new PointF(p.x(),p.y());
                }
                Pose pose=points[11]==null || points[12]==null ? null:
                        new Pose(points,(float)frame.getWidth()/frame.getHeight());
                MPImage mask=masks.get(index);
                if (pose==null || !pose.valid()) {
                    // The mask belongs to this exact skeleton and exposure. No
                    // color ID for a crop, so it cannot identify a team opponent.
                    if (!singlePlayer && people.size()==1 && pose!=null && pose.chestAtCenter() &&
                            supportedShoulders(pose,landmarks) &&
                            coversChest(confidence(mask),mask.getWidth(),mask.getHeight(),pose)) {
                        return new Sight(Game.Zone.TORSO,pose.label(),pose.aspect,true,false,
                                capturedAt,pose.shoulder,pose.width,-1);
                    }
                    if (people.size()>1 && !peripheral(points)) uncertain=true;
                    continue;
                }
                Clothing outfit = pose.clothing(frame);
                if (outfit == null) { uncertain=true; continue; }
                boolean onPerson = coversCenter(confidence(mask),mask.getWidth(),mask.getHeight());
                candidates.add(new Candidate(pose,outfit,onPerson));
            }
            if (uncertain) {
                return new Sight(Game.Zone.MISS,null,1,false,true,capturedAt);
            }
            if (singlePlayer && candidates.size()==1 && candidates.get(0).pose.hit(.5f,.5f)==Game.Zone.MISS) {
                Candidate person=candidates.get(0);
                Pose p=person.pose;
                return new Sight(Game.Zone.MISS,p.label(),p.aspect,true,false,capturedAt,p.shoulder,p.width,person.clothing.color());
            }
            Sight result=freeAim(candidates,capturedAt);
            if (!people.isEmpty() && !result.verified() && !result.crowded())
                return new Sight(Game.Zone.MISS,null,1,false,false,capturedAt,null,PARTIAL_PERSON,-1);
            return result;
        }

        // Only ignore a partial detection when its entire visible bounds
        // are clearly outside the aiming area. Never relax single-player drills.
        static boolean peripheral(PointF[] points) {
            int count=0;
            float minX=1,maxX=0,minY=1,maxY=0;
            for (PointF p:points) {
                if (p==null) continue;
                count++;
                minX=Math.min(minX,p.x); maxX=Math.max(maxX,p.x);
                minY=Math.min(minY,p.y); maxY=Math.max(maxY,p.y);
            }
            return count>=3 && (maxX<.30f || minX>.70f || maxY<.20f || minY>.80f);
        }

        @Override public void close() { model.close(); }
    }
}
