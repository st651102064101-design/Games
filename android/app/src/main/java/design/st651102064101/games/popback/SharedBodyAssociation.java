package design.st651102064101.games.popback;

import java.util.HashSet;
import java.util.List;

/** Association for camera body positions expressed in a calibrated shared room frame. */
final class SharedBodyAssociation {
    record Position(double x,double y,double z) {
        boolean finite() { return Double.isFinite(x) && Double.isFinite(y) && Double.isFinite(z); }
    }

    record Alignment(Position origin,double forwardX,double forwardZ) {
        static Alignment from(Position origin,Position reference) {
            if(!origin.finite() || !reference.finite()) return null;
            double x=reference.x()-origin.x(), z=reference.z()-origin.z();
            double length=Math.hypot(x,z);
            if(!(length>=.55 && length<=5) || Math.abs(reference.y()-origin.y())>=.20) return null;
            return new Alignment(origin,x/length,z/length);
        }

        Position position(Position local) {
            double x=local.x()-origin.x(), z=local.z()-origin.z();
            return new Position(-x*forwardZ+z*forwardX,local.y()-origin.y(),x*forwardX+z*forwardZ);
        }
    }

    record Seat(int id,Position position,double age,boolean aligned) {}

    static int identify(Position body,double uncertainty,List<Seat> seats) {
        if(!body.finite() || !(uncertainty>=0 && uncertainty<=.45) || seats.isEmpty()) return -1;
        var ids=new HashSet<Integer>();
        int nearest=-1;
        double best=Double.POSITIVE_INFINITY, second=Double.POSITIVE_INFINITY;
        for(Seat seat:seats) {
            Position point=seat.position();
            if(!ids.add(seat.id()) || !seat.aligned() || !(seat.age()>=0 && seat.age()<=.30) ||
                    !point.finite()) return -1;
            if(Math.abs(point.y()-body.y())>.95) continue;
            double distance=Math.hypot(point.x()-body.x(),point.z()-body.z());
            if(distance<best) { second=best; best=distance; nearest=seat.id(); }
            else if(distance<second) second=distance;
        }
        return best<=.45+uncertainty && second-best>.30+2*uncertainty ? nearest : -1;
    }

    private SharedBodyAssociation() {}
}
