package design.st651102064101.games.popback;

import org.json.JSONException;
import org.json.JSONObject;

// Both devices establish a gravity-aligned local frame looking at the opponent.
// Only relative, quantized game coordinates ever go on the room connection.
final class RoomSpace {
    record Point(int x,int y,int z,int range,int yaw,int north) {
        boolean valid() {
            return x>=-3000 && x<=3000 && y>=-3000 && y<=3000 && z>=-3000 && z<=3000 &&
                    range>=55 && range<=1200 && yaw>=-180 && yaw<=180 && north>=-1 && north<=359;
        }
        static Point parse(JSONObject j) throws JSONException {
            return new Point(j.getInt("x"),j.getInt("y"),j.getInt("z"),j.getInt("range"),
                    j.getInt("yaw"),j.getInt("north"));
        }
        String packet() throws JSONException {
            JSONObject fields = new JSONObject().put("x",x).put("y",y).put("z",z).put("range",range)
                    .put("yaw",yaw).put("north",north);
            return new JSONObject().put("position",new JSONObject().put("_0",fields)).toString();
        }
    }

    record Frame(double x,double y,double z,double yaw,double focal,int north,double front,double torso,boolean tracked) {}
    record Result(Sight sight,Point publish) {}
    private Point peer,local;
    private double sampled;
    double bearing(double now) {
        if(local==null || peer==null || now<sampled || now-sampled>.25 ||
           now<received || now-received>.35) return Double.NaN;
        double forward=(local.range+peer.range)*.5-local.z-peer.z;
        double right=-local.x-peer.x;
        if(Math.hypot(right,forward)<=30) return Double.NaN;
        return degrees(Math.atan2(right,forward)-Math.toRadians(local.yaw));
    }
    private Frame origin;
    private double baseline, received, sent = -1;

    void receive(Point point,double t) {
        if (point.valid()) { peer=point; received=t; }
    }

    static double degrees(double angle) { return Math.toDegrees(Math.atan2(Math.sin(angle),Math.cos(angle))); }
    static boolean blocked(double front,double torso) {
        return Double.isFinite(torso) && torso>.4 && front>0 && front+Math.max(.32,torso*.16)<torso;
    }

    Result check(Sight sight,Frame frame,double now) {
        local=null;
        if (!frame.tracked || frame.focal<=0) {
            if (origin!=null) return new Result(sight.miss(),null);
            return new Result(sight,null);
        }
        if (sight.multiple() || sight.crowded() || blocked(frame.front,frame.torso)) sight=sight.miss();
        if (origin==null && sight.fresh(now) && sight.zone()==Game.Zone.TORSO && sight.span()>0) {
            origin=frame;
            baseline=Math.min(12,Math.max(.55,frame.torso>0 && Double.isFinite(frame.torso) ?
                    frame.torso : frame.focal*.4/sight.span()));
        }
        if (origin==null) return new Result(sight,null);
        if (origin.north<0 && frame.north>=0) {
            int start=(frame.north-(int)Math.round(degrees(frame.yaw-origin.yaw))+360)%360;
            origin=new Frame(origin.x,origin.y,origin.z,origin.yaw,origin.focal,start,origin.front,origin.torso,true);
        }
        double dx=frame.x-origin.x, dz=frame.z-origin.z;
        double x=dx*Math.cos(origin.yaw)+dz*Math.sin(origin.yaw);
        double z=dx*Math.sin(origin.yaw)-dz*Math.cos(origin.yaw);
        double yaw=frame.yaw-origin.yaw;
        Point own=new Point((int)Math.round(100*x),(int)Math.round(100*(frame.y-origin.y)),
                (int)Math.round(100*z),(int)Math.round(100*baseline),(int)Math.round(degrees(yaw)),origin.north);
        if (!own.valid()) return new Result(sight,null);
        local=own; sampled=now;
        // After the peer has a shared position, stale coordinates cannot
        // validate a new person. Continue publishing our own position.
        if (peer!=null && now-received>.55) sight=sight.miss();
        if (peer!=null && now-received<=.55 && sight.shoulder()!=null) {
            double forward=(baseline+peer.range/100.0)*.5-z-peer.z/100.0;
            double right=-x-peer.x/100.0;
            double estimate=Math.hypot(forward,right);
            double observed=yaw+Math.atan((sight.shoulder().x-.5)/frame.focal);
            double error=Math.abs(degrees(Math.atan2(right,forward)-observed));
            double facing=Math.abs(degrees(Math.toRadians(own.north-peer.north)));
            boolean mismatch=own.north>=0 && peer.north>=0 && facing<105;
            // Only fall back to the width-based estimate if no torso depth was measured.
            boolean hasDepth=Double.isFinite(frame.torso) && frame.torso>.4;
            if (error>Math.max(20,Math.toDegrees(Math.atan(.65/Math.max(.1,estimate)))) ||
                    mismatch || (!hasDepth && blocked(frame.front,estimate*.72))) sight=sight.miss();
        }
        if (now-sent<.095) return new Result(sight,null);
        sent=now;
        return new Result(sight,own);
    }
}
