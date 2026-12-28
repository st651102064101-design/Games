import Foundation

// Normalized upright camera coordinates, top left origin on both platforms.
struct Pose {
    let left: CGPoint
    let right: CGPoint
    var nose, leftEye, rightEye, leftElbow, rightElbow, leftHand, rightHand: CGPoint?
    var leftHip, rightHip, leftKnee, rightKnee, leftFoot, rightFoot: CGPoint?
    let aspect: CGFloat

    var shoulder: CGPoint { CGPoint(x:(left.x+right.x)/2, y:(left.y+right.y)/2) }
    var width: CGFloat { abs(left.x-right.x) }
    var heightUnit: CGFloat { width * aspect }
    var hips: CGPoint {
        guard let a = leftHip, let b = rightHip else {
            return shoulder
        }
        return CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2)
    }
    var valid: Bool {
        func visible(_ p: CGPoint) -> Bool {
            (0...1).contains(p.x) && (0...1).contains(p.y)
        }
        guard let leftHip, let rightHip, width >= 0.024,
              abs(left.y-right.y) < heightUnit * 0.82,
              min(leftHip.y,rightHip.y) > shoulder.y + 0.05,
              [left,right,leftHip,rightHip].allSatisfy(visible) else { return false }
        // Small silhouettes and a phone obscuring the face need additional body evidence.
        if width <= 0.043 || face == nil {
            func leg(_ hip: CGPoint, _ knee: CGPoint?) -> Bool {
                guard let knee, visible(knee), knee.y >= hip.y-heightUnit*0.15 else { return false }
                let length = hypot(hip.x-knee.x,(hip.y-knee.y)/aspect)
                return (width*0.35...width*2.5).contains(length)
            }
            guard leg(leftHip,leftKnee), leg(rightHip,rightKnee) else { return false }
        }
        guard let face else { return width > 0.043 }
        return visible(face) && face.y < shoulder.y && abs(face.x-shoulder.x) < width*0.8
    }

    var face: CGPoint? {
        if let nose { return nose }
        if let a = leftEye, let b = rightEye {
            return CGPoint(x:(a.x+b.x)/2,y:(a.y+b.y)/2+heightUnit*0.075)
        }
        return nil
    }

    var label: CGPoint {
        let p = face ?? CGPoint(x:shoulder.x,y:shoulder.y-heightUnit*0.36)
        return CGPoint(x:p.x, y:p.y-heightUnit*0.39)
    }

    func hit(_ aim: CGPoint = CGPoint(x:0.5,y:0.5)) -> HitZone {
        guard valid else { return .miss }
        if let face, face.y < shoulder.y,
           hypot((aim.x-face.x)/(width*0.245),(aim.y-face.y)/(heightUnit*0.32)) <= 1 {
            return .head
        }
        let f = (aim.y-shoulder.y)/(hips.y-shoulder.y)
        if f >= -0.05 && f <= 1.04 &&
            abs(aim.x - (shoulder.x + f * (hips.x-shoulder.x))) <= width * (0.51-0.10*f) {
            return .torso
        }
        func near(_ start: CGPoint?, _ end: CGPoint?, _ radius: CGFloat) -> Bool {
            guard let a = start, let b = end else { return false }
            let dx = b.x-a.x, dy = (b.y-a.y)/aspect
            let x = aim.x-a.x, y = (aim.y-a.y)/aspect
            let t = max(0,min(1,(x*dx+y*dy)/max(0.000001,dx*dx+dy*dy)))
            return hypot(x-t*dx,y-t*dy) < width * radius
        }
        if near(left,leftElbow,0.14) || near(leftElbow,leftHand,0.12) ||
           near(right,rightElbow,0.14) || near(rightElbow,rightHand,0.12) { return .arm }
        if near(leftHip,leftKnee,0.18) || near(leftKnee,leftFoot,0.14) ||
           near(rightHip,rightKnee,0.18) || near(rightKnee,rightFoot,0.14) { return .leg }
        return .miss
    }

    // Missing knees, hips or a face can invalidate a close crop, even though
    // the chest is visible. Only the center of the measured upper torso can
    // be rescued, never an extrapolated head, limb or the whole rectangle.
    func chestAtCenter() -> Bool {
        guard !valid, aspect.isFinite, aspect > 0, (0.075...0.68).contains(width),
              [left,right].allSatisfy({ (0...1).contains($0.x) && (0...1).contains($0.y) }),
              abs(left.y-right.y) < heightUnit*0.48,
              abs(shoulder.x-0.5) <= width*0.34 else { return false }
        let along=(0.5-left.x)/(right.x-left.x)
        let line=left.y+along*(right.y-left.y)
        guard (-0.035...0.84).contains((0.5-line)/heightUnit) else { return false }
        for hip in [leftHip,rightHip].compactMap({$0}) {
            guard hip.y > line+heightUnit*0.36, hip.y > 0.5 else { return false }
        }
        if let face {
            return (0...1).contains(face.x) && (0...1).contains(face.y) &&
                abs(face.x-shoulder.x)<width*0.62 &&
                (0.13...1.10).contains((shoulder.y-face.y)/heightUnit)
        }
        // A phone may obscure the face. Both shoulders alone are insufficient.
        return [leftElbow,rightElbow,leftHip,rightHip].compactMap({$0}).filter {
            (0...1).contains($0.x) && (0...1).contains($0.y) && $0.y>line+heightUnit*0.10
        }.count >= 2
    }

    // Vision's upper-body rectangle is independent of the pose estimate.
    // Rectangles here use the same top-left origin as the joint observations.
    func supportedChest(in box: CGRect, confidence: Float) -> Bool {
        guard confidence >= 0.60, chestAtCenter(),
              (0.68...2.15).contains(box.width/width), box.height>0.65*heightUnit,
              abs(box.midX-shoulder.x)<0.36*width,
              box.contains(shoulder), box.insetBy(dx:box.width*0.12,dy:box.height*0.06)
                .contains(CGPoint(x:0.5,y:0.5)) else {return false}
        return true
    }

    // Sample either side of the phone, avoiding the center of the shirt.
    func clothing(_ read: (CGFloat, CGFloat) -> SIMD3<Float>?) -> Clothing? {
        var shirt: [SIMD3<Float>] = []
        for f: CGFloat in [0.43,0.54,0.65,0.76] {
            for offset: CGFloat in [-0.29,-0.15,0.15,0.29] {
                let x = shoulder.x + f*(hips.x-shoulder.x) + offset*width
                let y = shoulder.y + f*(hips.y-shoulder.y)
                if let color = read(x,y) { shirt.append(color) }
            }
        }
        guard shirt.count >= 8 else { return nil }
        return Clothing(shirt:shirt)
    }
}

// Classify a team color in this exposure only. No reference image is enrolled.
struct Clothing {
    let rgb: SIMD3<Float>
    init(shirt:[SIMD3<Float>]) {
        rgb=shirt.reduce(.zero,+)/Float(max(1,shirt.count))
    }
    var color: Int {
        let r=rgb.x, g=rgb.y, b=rgb.z
        guard max(r,g,b)>0.19, max(r,g,b)-min(r,g,b)>0.12 else { return -1 }
        if min(r,g)>b*1.45 && abs(r-g)<max(r,g)*0.32 { return 2 }
        if r>max(g,b)*1.32 { return 0 }
        if b>max(r,g)*1.18 { return 1 }
        if g>max(r,b)*1.18 { return 3 }
        return -1
    }
}

enum PersonMask {
    // Require the center and a majority of its neighborhood in this same frame.
    static func coversCenter(width: Int, height: Int, read: (Int,Int) -> Float) -> Bool {
        guard width >= 3, height >= 3, read(width/2,height/2) >= 0.65 else { return false }
        var votes = 0
        let step = max(1,min(width,height)/240)
        for x in -1...1 {
            for y in -1...1 where read(width/2+x*step,height/2+y*step) >= 0.65 { votes += 1 }
        }
        return votes >= 5
    }

    // An incomplete body needs additional silhouette evidence on the chest
    // and a continuous patch extending up to the shoulders. Never fill a
    // hole under the sight using neighbouring pixels.
    static func coversChest(_ pose:Pose, width:Int, height:Int, read:(Int,Int)->Float) -> Bool {
        guard pose.chestAtCenter(), coversCenter(width:width,height:height,read:read),
              read(width/2,height/2)>=0.82 else { return false }
        let cx=pose.shoulder.x, cy=pose.shoulder.y+pose.heightUnit*0.12
        guard (0...1).contains(cy) else { return false }
        for f:CGFloat in [0,0.5,1] {
            let y=Int((0.5+f*(cy-0.5))*CGFloat(height))
            var votes=0
            for dx:CGFloat in [-0.18,-0.09,0,0.09,0.18] {
                let x=Int((0.5+f*(cx-0.5)+dx*pose.width)*CGFloat(width))
                guard (0..<width).contains(x), (0..<height).contains(y) else { return false }
                if read(x,y)>=0.70 {votes+=1}
            }
            if votes < 4 { return false }
        }
        return true
    }
}

struct Candidate {
    let pose: Pose
    let clothing: Clothing
    let onPerson: Bool
}

struct Sight: Equatable {
    var zone = HitZone.miss
    var label: CGPoint?
    var aspect: CGFloat = 1
    var verified = false
    var crowded = false
    var capturedAt = -Double.infinity
    var shoulder: CGPoint?
    var span: CGFloat = 0
    var color = -1
    var shirt: SIMD3<Float>?
    var multiple = false
    // An unavailable detector is not an empty scene. No timestamp from
    // a failed exposure may unlock the trigger or confirm an earlier tap.
    static let unavailable = Sight(analysisFailed:true)
    var analysisFailed = false
    var personObserved = false

    func current(_ now: Double) -> Bool { !analysisFailed && (0...0.20).contains(now-capturedAt) }
    func fresh(_ now: Double) -> Bool {
        label != nil && verified && !crowded && current(now)
    }
    func damageZone(_ now: Double) -> HitZone { fresh(now) ? zone : .miss }

    // Compare the same person across two exposures. A zone boundary may move
    // slightly, but a different silhouette or a large pan cannot confirm a shot.
    func confirmed(by next: Sight, team: Bool) -> HitZone {
        guard zone != .miss, next.zone != .miss, verified, next.verified, !crowded, !next.crowded,
              team || (!multiple && !next.multiple),
              let a = shoulder, let b = next.shoulder, span > 0, next.span > 0,
              aspect > 0, abs(aspect-next.aspect) < 0.025,
              !team || (color >= 0 && color == next.color),
              color < 0 || next.color < 0 || color == next.color else { return .miss }
        if let a=shirt, let b=next.shirt, max(abs(a.x-b.x),abs(a.y-b.y),abs(a.z-b.z)) > 0.38 { return .miss }
        let width = min(span,next.span)
        let motion = hypot(a.x-b.x,(a.y-b.y)/aspect)
        guard max(span,next.span) <= width*1.5, motion <= width*0.62 else { return .miss }
        if zone == next.zone { return zone }
        guard motion <= width*0.32, zone == .torso || next.zone == .torso else { return .miss }
        return zone.damage < next.zone.damage ? zone : next.zone
    }

    func screenPoint(_ size: CGSize, zoom: CGFloat = 1) -> CGPoint? {
        guard let p = label else { return nil }
        let h = max(size.height,size.width/aspect) * zoom
        let x = size.width/2 + (p.x-0.5)*h*aspect
        let y = size.height/2 + (p.y-0.5)*h
        guard x >= 0, x <= size.width, y <= size.height else { return nil }
        return CGPoint(x:max(68,min(size.width-68,x)),y:max(24,y-15))
    }
}

// Wait for the tracker's three new samples, including when the camera sees only
// empty space. Only announce readiness after the local camera is current.
struct AimWarmup {
    private var last = 0.0
    private var remaining = 0
    var waiting: Bool { remaining > 0 }
    private(set) var blocksFire = false
    mutating func restart(at now: Double) { last = now; remaining = 3; blocksFire = true }
    mutating func activated() { if !waiting { blocksFire = false } }
    mutating func observe(_ sight: Sight, at now: Double) {
        guard waiting, sight.capturedAt > last, sight.current(now) else { return }
        if sight.capturedAt-last > 0.48 { remaining = 3 }
        last = sight.capturedAt
        remaining -= 1
    }
}

// A pair of acceleration peaks in walking cadence starts the raised carry.
// Use magnitude so rotating to aim or standing still cannot sustain a walk.
struct Gait {
    private var peak = -Double.infinity, last = -Double.infinity, until = -Double.infinity
    private var high=false
    mutating func sample(x:Double,y:Double,z:Double,at time:Double,live:Bool) {
        let g=sqrt(x*x+y*y+z*z)
        guard live, time>last, abs(z)<0.8*g, (0.55...1.65).contains(g) else { self=Gait(); return }
        if time-last>0.25 { self=Gait() }
        last=time
        if g<1.025 { high=false }
        if g>1.075 && !high {
            high=true
            let gap=time-peak
            if gap<0.24 { return }
            if gap<=0.82 { until=time+0.83 }
            peak=time
        }
    }
    func moving(_ time:Double) -> Bool { time<=until && (0...0.25).contains(time-last) }
}

// Arm only after the phone is raised. Both signs of gravity along the
// screen normal count, but a flip, brief dip or stale reading cannot pause.
struct TiltPause {
    private var fromTilt=false
    private var upright=0

    // Only the initiating phone may auto-resume its own tilt pause.
    mutating func lift(x:Double,y:Double,z:Double,at time:Double,paused:Bool,enabled:Bool) -> Bool {
        guard enabled else { self=TiltPause(); return false }
        guard fromTilt && paused else { return false }
        let g=sqrt(x*x+y*y+z*z)
        guard time>last else { return false }
        if time-last>0.25 { upright=0 }
        last=time
        upright = (0.75...1.25).contains(g) && abs(z)<0.70*g ? upright+1:0
        guard upright>=2 else { return false }
        self=TiltPause()
        return true
    }

    private var last = -Double.infinity
    private var armed = false
    private var since: Double?
    private var direction = false

    mutating func sample(x:Double, y:Double, z:Double, at time:Double, live:Bool) -> Bool {
        defer { last=time }
        if !live || time<=last || time-last>0.25 {
            armed=false
            since=nil
        }
        let magnitude=sqrt(x*x+y*y+z*z)
        guard live, (0.8...1.2).contains(magnitude) else { since=nil; return false }
        let vertical=abs(z)/magnitude
        if vertical < 0.72 { armed=true }
        guard armed, vertical>=0.965 else { since=nil; return false }
        if since == nil || direction != (z>0) {
            since=time
            direction=z>0
        }
        guard let begin=since, time-begin>=0.45 else { return false }
        armed=false
        since=nil
        fromTilt=true
        return true
    }
}

// The camera's local Y axis in gravity-aligned space follows the hardware
// even when the interface is locked, floating in a window or still rotating.
enum ExposureOrientation {
    static func inverted(upY: Float, fallback: Bool) -> Bool {
        if upY > 0.55 { return false }
        if upY < -0.55 { return true }
        return fallback
    }
}

// A horizontal phone (either face), stale sensor or violent movement disarms immediately.
struct Grip {
    private var flat = false
    func flatSample(_ now:Double) -> Bool { flat && (0...0.25).contains(now-last) }
    private var last = -Double.infinity
    private var count = 0
    mutating func sample(x: Double, y: Double, z: Double, at now: Double) {
        let g = sqrt(x*x + y*y + z*z)
        flat = (0.65...1.35).contains(g) && abs(z) >= g*0.80
        if now-last > 0.25 { count = 0 }
        count = (0.65...1.35).contains(g) && abs(z) < g*0.80 ? min(3,count+1) : 0
        last = now
    }
    func held(_ now: Double) -> Bool { count >= 3 && (0...0.25).contains(now-last) }
}

// Compare the last exposure before a tap and the first one after it. An
// inference that finishes late still belongs to the time the image was taken.
struct ShotQueue {
    private struct Tap {
        let time: Double
        var before: Sight
        let team: Bool
    }
    private var pending: [Tap] = []
    mutating func tap(_ sight: Sight, at now: Double, team: Bool = false) {
        guard pending.count < 32 else { return }
        pending.append(Tap(time:now,before:sight,team:team))
    }

    mutating func resolve(_ sight: Sight, active: Bool, now: Double) -> [HitZone] {
        var result: [HitZone] = []
        for i in pending.indices {
            let tap = pending[i].time
            if sight.capturedAt > pending[i].before.capturedAt && sight.capturedAt <= tap {
                pending[i].before = sight
            }
        }
        while let shot = pending.first {
            let eligible = active && (0...0.43).contains(now-shot.time)
            if eligible && sight.capturedAt <= shot.time { break }
            let valid = eligible && sight.capturedAt-shot.time <= 0.23 &&
                sight.capturedAt-shot.before.capturedAt <= 0.30 &&
                shot.before.fresh(shot.time) && sight.fresh(now)
            result.append(valid ? shot.before.confirmed(by:sight,team:shot.team) : .miss)
            pending.removeFirst()
        }
        return result
    }
}

// A stationary practice device fires only with one continuously visible player.
// The player holding the other device remains in control of start, pause and stop.
struct DodgeDrill {
    private var since: Double?
    private var previous: Sight?
    private var next = 0.0
    private var received = -Double.infinity
    private(set) var status: Move = .searching
    func expired(_ now: Double) -> Bool { status != .searching && now-received > 0.35 }

    mutating func sample(_ sight: Sight, active: Bool, ready: Bool, now: Double) -> Bool {
        received = now
        guard active, sight.fresh(now), sight.zone != .miss else {
            status = active && sight.fresh(now) ? .visible : .searching
            since = nil
            previous = nil
            return false
        }
        if let last = previous {
            guard sight.capturedAt > last.capturedAt else { return false }
            if sight.capturedAt-last.capturedAt > 0.35 || last.confirmed(by:sight,team:false) == .miss {
                since = nil
            }
        }
        status = .locked
        previous = sight
        if since == nil { since = sight.capturedAt }
        guard let start = since, sight.capturedAt-start >= 0.65, now >= next, ready else { return false }
        next = now+1.25
        return true
    }
}

// Local continuity check only. Never learn an identity from an ambiguous frame.
// No image or clothing sample leaves this device. A gap never supplies a hit.
struct TargetHistory {
    private var previous: Sight?
    private var reference: SIMD3<Float>?
    private var samples = 0
    mutating func filter(_ input:Sight, team:Bool, now:Double) -> Sight {
        var s=input
        if s.crowded || (!team && s.multiple) {
            s.zone = .miss
            s.crowded = true
            previous=nil
            return s
        }
        guard s.fresh(now), s.zone != .miss else { return s }
        if let p=previous {
            let dt=s.capturedAt-p.capturedAt
            guard dt>0 else { s.zone = .miss; return s }
            if dt<0.30 && p.confirmed(by:s,team:team) == .miss {
                previous=input
                s.zone = .miss
                return s
            }
        }
        previous=input
        if !team, let rgb=s.shirt {
            if let ref=reference, samples>=3 {
                let d=rgb-ref
                if max(abs(d.x),abs(d.y),abs(d.z))>0.38 { s.zone = .miss }
            } else {
                samples+=1
                reference=(reference ?? .zero)+(rgb-(reference ?? .zero))/Float(samples)
            }
        }
        return s
    }
}

enum FreeAim {
    static func sample(_ people:[Candidate],at time:Double) -> Sight {
        let center = people.filter { $0.pose.valid && $0.pose.hit() != .miss }
        guard center.count == 1, let p=center.first, p.onPerson else {
            return Sight(crowded:center.count>1,capturedAt:time)
        }
        let pose=p.pose
        return Sight(zone:pose.hit(),label:pose.label,aspect:pose.aspect,verified:true,capturedAt:time,
                     shoulder:pose.shoulder,span:pose.width,
                     color:people.filter { $0.clothing.color == p.clothing.color }.count == 1 ? p.clothing.color : -1,
                     shirt:p.clothing.rgb,multiple:people.count>1)
    }
}

// Store fractions of the playable area so controls stay on-screen after resizing.
struct ControlLayout {
    enum Key: CaseIterable {
        case aim, reload, fire
        var radius: CGFloat {
            switch self { case .aim: return 38; case .reload: return 26; case .fire: return 45 }
        }
    }
    func center(_ key:Key, in size:CGSize, drag:CGSize = .zero) -> CGPoint {
        let x: CGFloat
        switch key { case .aim: x=81; case .reload: x=size.width-88; case .fire: x=size.width-88 }
        let home=CGPoint(x:x,y:size.height-min(155,max(98,size.height*0.30)) - (key == .reload ? 79 : 0))
        let r=key.radius
        return CGPoint(x:max(r+6,min(size.width-r-6,home.x+drag.width)),
                       y:max(r+61,min(size.height-r-6,home.y+drag.height)))
    }


}

enum DroneOrigin {
    static func position(eye:SIMD3<Float>,forward:SIMD3<Float>) -> SIMD3<Float>? {
        // Anchor the flight ring at the eye position when the round begins.
        guard hypot(forward.x,forward.z)>0.35 else { return nil }
        return eye
    }
}

struct LowLight {
    private var since: Double?
    private(set) var dark = false
    mutating func sample(_ level:Double,at now:Double) {
        if level < 0.15 {
            if since == nil { since = now }
            if now-(since ?? now) >= 0.55 { dark = true }
        } else if level > 0.22 { dark = false; since = nil }
    }
}

#if canImport(Vision)
import Vision

// Single-camera, serial detector. Never retains a frame or transmits camera data.
final class PersonDetector {
    private let body = VNDetectHumanBodyPoseRequest()
    private let upperBody: VNDetectHumanRectanglesRequest = {
        let request=VNDetectHumanRectanglesRequest()
        request.upperBodyOnly=true
        return request
    }()
    private let mask = PersonMask.request()
    private let detailMask = PersonMask.request(detail:true)
    private var prepared = false

    // The first segmentation on a new device can take much longer than a shot.
    // Pay that cost before enabling play even when the room starts out empty.
    // Discard all warm-up results before judging a shot.
    func prepare(_ pixels: CVPixelBuffer) {
        guard !prepared else { return }
        let handler = VNImageRequestHandler(cvPixelBuffer:pixels,orientation:.up)
        do {
            try handler.perform([body])
            try handler.perform([mask])
            try handler.perform([detailMask])
            try handler.perform([upperBody])
            prepared = true
        } catch {
            // A later stream can retry. detect() always requires a successful mask.
        }
    }

    func detect(_ pixels: CVPixelBuffer, captured: Double, singlePlayer: Bool = false) -> Sight {
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA else {
            return .unavailable
        }
        let handler = VNImageRequestHandler(cvPixelBuffer:pixels,orientation:.up)
        guard (try? handler.perform([body])) != nil else { return .unavailable }
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        let observations = body.results ?? []
        if singlePlayer && observations.count > 1 {
            return Sight(crowded:true,capturedAt:captured)
        }
        let skeletons = observations.compactMap { Pose($0,aspect:CGFloat(width)/CGFloat(height)) }
        let poses = skeletons.filter { $0.valid }
        if poses.isEmpty, !singlePlayer, observations.count == 1,
           let pose=skeletons.first, pose.chestAtCenter() {
            // Only this path runs the extra detector. The two ordinary hit
            // samples must still agree, and the normal depth veto still applies.
            guard (try? handler.perform([upperBody])) != nil else {return .unavailable}
            let boxes=upperBody.results ?? []
            let uncertain=Sight(crowded:boxes.count>1,capturedAt:captured,personObserved:true)
            if boxes.count == 1, let body=boxes.first {
                let r=body.boundingBox
                let box=CGRect(x:r.minX,y:1-r.maxY,width:r.width,height:r.height)
                guard pose.supportedChest(in:box,confidence:body.confidence) else { return uncertain }
            } else {
                // Tight framing may clip the upper-body rectangle. Require
                // two agreeing pose estimates on this exposure, plus its mask.
                guard boxes.isEmpty, pose.width >= 0.20, let face=pose.face else { return uncertain }
                let reverse=VNDetectHumanBodyPoseRequest()
                let flipped=VNImageRequestHandler(cvPixelBuffer:pixels,orientation:.upMirrored)
                guard (try? flipped.perform([reverse])) != nil else { return .unavailable }
                guard let results=reverse.results, results.count==1, let first=results.first,
                      let mirror=Pose(first,aspect:pose.aspect), mirror.chestAtCenter(),
                      let second=mirror.face, abs(mirror.width-pose.width)<pose.width*0.20,
                      hypot(1-mirror.shoulder.x-pose.shoulder.x,
                            (mirror.shoulder.y-pose.shoulder.y)/pose.aspect)<pose.width*0.14,
                      hypot(1-second.x-face.x,(second.y-face.y)/pose.aspect)<pose.width*0.24
                      else { return uncertain }
            }
            guard (try? handler.perform([mask])) != nil, let silhouette=mask.results?.first?.pixelBuffer,
                  CVPixelBufferGetPixelFormatType(silhouette) == kCVPixelFormatType_OneComponent8 else {return .unavailable}
            guard PersonMask.coversCenter(silhouette,chest:pose) else {return Sight(capturedAt:captured,personObserved:true)}
            // Partial clothing is never enough to select a team member.
            return Sight(zone:.torso,label:pose.label,aspect:pose.aspect,verified:true,capturedAt:captured,
                         shoulder:pose.shoulder,span:pose.width,color:-1)
        }
        // Use the same image handler and the same exposure as the pose.
        // A segmentation failure can never turn an unconfirmed shot into a hit.
        var onPerson = false
        if let centered = poses.first(where: { $0.hit() != .miss }) {
            let request = centered.width < 0.085 ? detailMask : mask
            guard (try? handler.perform([request])) != nil,
                  let pixels = request.results?.first?.pixelBuffer,
                  CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_OneComponent8
            else { return .unavailable }
            onPerson = PersonMask.coversCenter(pixels)
        }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return .unavailable }
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return .unavailable }
        let people: [Candidate] = poses.compactMap { pose in
            guard let clothing = pose.clothing({ x,y in
                guard x >= 0, x < 1, y >= 0, y < 1 else { return nil }
                let i = Int(y*CGFloat(height))*stride + Int(x*CGFloat(width))*4
                return SIMD3(Float(base[i+2]),Float(base[i+1]),Float(base[i])) / 255
            }) else { return nil }
            return Candidate(pose:pose,clothing:clothing,onPerson:onPerson)
        }
        // An incomplete pose at the edge of the camera cannot cover the sight.
        // Keep the conservative veto if any of its joints approach the center,
        // the bounds are unknown, or another centered pose may overlap it.
        if people.count < observations.count && observations.count > 1 {
            for observation in observations {
                if let pose = Pose(observation,aspect:CGFloat(width)/CGFloat(height)), pose.valid { continue }
                let points = (try? observation.recognizedPoints(.all))?.values.filter { $0.confidence >= 0.32 } ?? []
                guard points.count >= 3,
                      points.allSatisfy({ $0.location.x < 0.30 }) ||
                      points.allSatisfy({ $0.location.x > 0.70 }) ||
                      points.allSatisfy({ $0.location.y < 0.20 }) ||
                      points.allSatisfy({ $0.location.y > 0.80 }) else {
                    return Sight(crowded:true,capturedAt:captured)
                }
            }
        }
        if singlePlayer, people.count == 1, let person=people.first, person.pose.hit() == .miss {
            // A visible, off-axis player can receive positioning hints, never damage.
            let pose=person.pose
            return Sight(label:pose.label,aspect:pose.aspect,verified:true,capturedAt:captured,
                         shoulder:pose.shoulder,span:pose.width,color:person.clothing.color)
        }
        var result=FreeAim.sample(people,at:captured)
        result.personObserved = !observations.isEmpty
        return result
    }
}

extension PersonMask {
    static func request(detail: Bool = false) -> VNGeneratePersonSegmentationRequest {
        let request = VNGeneratePersonSegmentationRequest()
        // The sight is always centered. Spend the mask resolution on this part of
        // the same exposure for distant players, without zooming the preview.
        if detail { request.regionOfInterest = CGRect(x:0.29,y:0.29,width:0.42,height:0.42) }
        // Full-frame fast masks can lose a dark shirt or include the desk in
        // front of it. Use the higher quality mask for near players.
        request.qualityLevel = detail ? .fast : .balanced
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return request
    }

    static func coversCenter(_ pixels: CVPixelBuffer?, chest:Pose? = nil) -> Bool {
        guard let pixels, CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to:UInt8.self) else { return false }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let w=CVPixelBufferGetWidth(pixels),h=CVPixelBufferGetHeight(pixels)
        func read(_ x:Int,_ y:Int) -> Float { Float(bytes[y*stride+x])/255 }
        if let chest { return coversChest(chest,width:w,height:h,read:read) }
        return coversCenter(width:w,height:h,read:read)
    }
}

extension Pose {
    init?(_ person: VNHumanBodyPoseObservation, aspect: CGFloat) {
        func point(_ joint: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            guard let p = try? person.recognizedPoint(joint), p.confidence >= 0.32 else { return nil }
            return CGPoint(x:p.location.x,y:1-p.location.y)
        }
        guard let a = point(.leftShoulder), let b = point(.rightShoulder) else { return nil }
        self.init(left:a, right:b, nose:point(.nose), leftEye:point(.leftEye), rightEye:point(.rightEye),
                  leftElbow:point(.leftElbow), rightElbow:point(.rightElbow), leftHand:point(.leftWrist),
                  rightHand:point(.rightWrist), leftHip:point(.leftHip), rightHip:point(.rightHip),
                  leftKnee:point(.leftKnee), rightKnee:point(.rightKnee), leftFoot:point(.leftAnkle),
                  rightFoot:point(.rightAnkle), aspect:aspect)
    }
}
#endif

// Relative motion in a private, gravity-aligned room. Centimeters and degrees,
// no absolute coordinates, handsets' camera images, body landmarks or clothing.
struct RoomPoint: Codable, Equatable {
    let x, y, z, range, yaw, north: Int
    var valid: Bool {
        [x,y,z].allSatisfy { (-3000...3000).contains($0) } &&
        (55...1200).contains(range) && (-180...180).contains(yaw) && (-1...359).contains(north)
    }
}

struct RoomPose {
    var x, y, z, yaw, focal: Double
    // focal is horizontal focal length divided by the full camera image width.
    var north = -1
    var front: Double?
    var torso: Double?
    var tracked = true
}

struct RoomSpace {
    private var origin: RoomPose?
    private var baseline = 0.0
    private var local: (point:RoomPoint,time:Double)?
    func bearing(_ now:Double) -> Double? {
        guard let local, let peer, (0...0.25).contains(now-local.time),
              (0...0.35).contains(now-received) else { return nil }
        let own=local.point
        let forward=Double(own.range+peer.range)*0.5-Double(own.z+peer.z)
        let right = -Double(own.x+peer.x)
        guard hypot(right,forward)>30 else { return nil }
        return Self.degrees(atan2(right,forward)-Double(own.yaw)*Double.pi/180)
    }
    private var peer: RoomPoint?
    private var received = -Double.infinity
    private var sent = -Double.infinity
    mutating func receive(_ point: RoomPoint, at time: Double) {
        if point.valid { peer = point; received = time }
    }

    static func degrees(_ angle: Double) -> Double {
        let full = angle * 180 / Double.pi
        return full - 360*(full/360).rounded()
    }
    // The chest centre can itself be covered. Only replace it when both
    // sides agree on a farther surface, never on a lone background pixel.
    static func chestDepth(shoulder: CGPoint, span: CGFloat, aspect: CGFloat,
                           read: (CGFloat, CGFloat) -> Double?) -> Double? {
        let mid = read(shoulder.x, shoulder.y+span*aspect*0.18)
        guard span >= 0.055, aspect > 0 else { return mid }
        var sums = [Double]()
        for side: CGFloat in [-0.27,0.27] {
            var depths = [Double]()
            for dy: CGFloat in [0.08,0.22,0.36] {
                let x = shoulder.x+side*span, y = shoulder.y+dy*span*aspect
                if (0...1).contains(x), (0...1).contains(y), let z=read(x,y), z>0.4, z<12 {
                    depths.append(z)
                }
            }
            guard depths.count==3 else { return mid }
            let z=depths.sorted()[1]
            guard depths.allSatisfy({abs($0-z) <= max(0.12,z*0.09)}) else { return mid }
            sums.append(z)
        }
        guard abs(sums[0]-sums[1]) <= max(0.16,min(sums[0],sums[1])*0.12) else { return mid }
        let torso=(sums[0]+sums[1])/2
        return mid == nil || blocked(front:mid,torso:torso) ? torso : mid
    }

    static func blocked(front: Double?, torso: Double?) -> Bool {
        guard let front, let torso, torso > 0.4, front > 0 else { return false }
        return front + max(0.32,torso*0.16) < torso
    }

    // The initial ray goes through the other player's torso. Both local frames
    // look inward, so the other player's forward and right axes are reversed.
    mutating func check(_ s: inout Sight, _ frame: RoomPose, at now: Double) -> RoomPoint? {
        local=nil
        guard frame.tracked, frame.focal > 0 else {
            if origin != nil { s.zone = .miss }
            return nil
        }
        if Self.blocked(front:frame.front,torso:frame.torso) { s.zone = .miss }
        if s.multiple || s.crowded { s.zone = .miss }
        if origin == nil && s.fresh(now) && s.zone == .torso && s.span > 0 {
            origin = frame
            baseline = min(12,max(0.55,frame.torso ?? frame.focal*0.40/Double(s.span)))
        }
        guard var o = origin else { return nil }
        if o.north < 0 && frame.north >= 0 {
            o.north = (frame.north-Int(Self.degrees(frame.yaw-o.yaw).rounded())+360)%360
            origin = o
        }
        let dx = frame.x-o.x, dz = frame.z-o.z
        let x = dx*cos(o.yaw)+dz*sin(o.yaw)
        let z = dx*sin(o.yaw)-dz*cos(o.yaw)
        let yaw = frame.yaw-o.yaw
        let own = RoomPoint(x:Int((100*x).rounded()),y:Int((100*(frame.y-o.y)).rounded()),
                            z:Int((100*z).rounded()),range:Int((100*baseline).rounded()),
                            yaw:Int(Self.degrees(yaw).rounded()),north:o.north)
        guard own.valid else { return nil }
        local=(own,now)
        // Once both AR spaces are linked, stale coordinates cannot validate
        // a different person. Keep publishing so both devices can recover.
        if peer != nil && now-received>0.55 { s.zone = .miss }
        if let p = peer, now-received <= 0.55, let shoulder = s.shoulder {
            let range = (baseline + Double(p.range)/100)*0.5
            let forward = range-z-Double(p.z)/100
            let right = -x-Double(p.x)/100
            let estimate = hypot(forward,right)
            let observed = yaw + atan((Double(shoulder.x)-0.5)/frame.focal)
            let error = abs(Self.degrees(atan2(right,forward)-observed))
            let facing = abs(Self.degrees(Double(own.north-p.north)*Double.pi/180))
            let mismatch = own.north >= 0 && p.north >= 0 && facing < 105
            // A measured torso depth above takes priority over a range inferred
            // from shoulder width. Side-on players can appear considerably smaller.
            let hasDepth = frame.torso.map { $0.isFinite && $0 > 0.4 } ?? false
            if error > max(20,atan(0.65/max(estimate,0.1))*180/Double.pi) || mismatch ||
                (!hasDepth && Self.blocked(front:frame.front,torso:estimate*0.72)) {
                s.zone = .miss
            }
        }
        if now-sent < 0.095 { return nil }
        sent = now
        return own
    }
}

// Screen-space gravity counterforce. Ignore roll when the screen is nearly flat.
struct WeaponBankAngle {
    private var angle: Double = 0
    private var landscapeSign = -1.0
    private var time = -Double.infinity
    mutating func sample(landscapeX x: Double, y: Double, at now: Double) {
        if abs(x) > 0.3 { landscapeSign = x > 0 ? 1 : -1 }
        sample(right:landscapeSign*y,up:landscapeSign*x,at:now)
    }

    mutating func sample(right: Double, up: Double, at now: Double) {
        guard now > time, right.isFinite, up.isFinite else { return }
        let dt = min(0.1,now-time)
        time = now
        let strength = max(0,min(1,(hypot(right,up)-0.22)/0.33))
        let lean = max(-0.48,min(0.48,-atan2(right,max(0.12,up))*0.75))
        angle += (lean*strength-angle)*(1-exp(-dt*13))
    }

    func roll(at now: Double) -> Float {
        guard now-time < 0.28 else { return 0 }
        return Float(angle)
    }
}

// Association in a gravity-aligned room frame. The camera layer supplies an
// observed body position in metres after alignment to a shared reference.
enum SharedBodyAssociation {
    // Each handset measures the same two stationary reference points in order.
    // Gravity already aligns the vertical axes of the AR coordinate systems.
    struct Alignment {
        let origin: SIMD3<Double>
        let right: SIMD2<Double>
        let forward: SIMD2<Double>

        init?(origin: SIMD3<Double>, reference: SIMD3<Double>) {
            let delta = reference - origin
            let length = hypot(delta.x,delta.z)
            guard origin.x.isFinite, origin.y.isFinite, origin.z.isFinite,
                  delta.y.isFinite, (0.55...5).contains(length), abs(delta.y)<0.20 else { return nil }
            self.origin = origin
            forward = SIMD2(delta.x/length,delta.z/length)
            right = SIMD2(-forward.y,forward.x)
        }

        func position(_ local: SIMD3<Double>) -> SIMD3<Double> {
            let p = local-origin
            return SIMD3(p.x*right.x+p.z*right.y,p.y,p.x*forward.x+p.z*forward.y)
        }
    }

    struct Seat {
        let id: Int
        let position: SIMD3<Double>
        let age: Double
        let aligned: Bool
    }

    static func identify(body: SIMD3<Double>, uncertainty: Double, seats: [Seat]) -> Int? {
        guard body.x.isFinite, body.y.isFinite, body.z.isFinite,
              (0...0.45).contains(uncertainty), !seats.isEmpty,
              Set(seats.map(\.id)).count == seats.count,
              seats.allSatisfy({ $0.aligned && (0...0.30).contains($0.age) &&
                  $0.position.x.isFinite && $0.position.y.isFinite && $0.position.z.isFinite }) else { return nil }
        // The phone can be held above or below the camera's observed torso.
        // Match horizontal distance and allow a bounded vertical offset.
        let scores = seats.compactMap { seat -> (Int, Double)? in
            let delta = seat.position - body
            guard abs(delta.y) <= 0.95 else { return nil }
            return (seat.id,hypot(delta.x,delta.z))
        }.sorted { $0.1 < $1.1 }
        guard let first = scores.first, first.1 <= 0.45+uncertainty else { return nil }
        if scores.count > 1, scores[1].1-first.1 <= 0.30+2*uncertainty { return nil }
        return first.0
    }
}
