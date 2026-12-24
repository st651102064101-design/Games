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
        guard let face, let leftHip, let rightHip, width > 0.043,
              abs(left.y-right.y) < heightUnit * 0.82 else { return false }
        return face.y < shoulder.y && abs(face.x-shoulder.x) < width*0.8 &&
            min(leftHip.y,rightHip.y) > shoulder.y + 0.05 &&
            [face,left,right,leftHip,rightHip].allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) }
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

    func acceptsBadge(_ p: CGPoint) -> Bool {
        abs(p.x-shoulder.x) < width*0.82 && p.y > shoulder.y-heightUnit*0.68
            && p.y < shoulder.y+heightUnit*0.89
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

    // Sample clothing only, away from the hands and the phone at chest height.
    func shirt(_ read: (CGFloat, CGFloat) -> SIMD3<Float>?) -> SIMD3<Float>? {
        var total = SIMD3<Float>.zero
        var count: Float = 0
        for f: CGFloat in [0.43,0.54,0.65,0.76] {
            for offset: CGFloat in [-0.29,-0.15,0.15,0.29] {
                let x = shoulder.x + f*(hips.x-shoulder.x) + offset*width
                let y = shoulder.y + f*(hips.y-shoulder.y)
                if let color = read(x,y) { total += color; count += 1 }
            }
        }
        return count >= 8 ? total/count : nil
    }
}

struct Candidate {
    let pose: Pose
    let color: SIMD3<Float>
}

struct Sight: Equatable {
    var zone = HitZone.miss
    var label: CGPoint?
    var aspect: CGFloat = 1
    var verified = false
    var crowded = false
    var capturedAt = -Double.infinity

    func fresh(_ now: Double) -> Bool {
        label != nil && verified && !crowded && (0...0.20).contains(now-capturedAt)
    }
    func damageZone(_ now: Double) -> HitZone { fresh(now) ? zone : .miss }

    func screenPoint(_ size: CGSize) -> CGPoint? {
        guard let p = label else { return nil }
        let h = max(size.height,size.width/aspect)
        let x = size.width/2 + (p.x-0.5)*h*aspect
        let y = size.height/2 + (p.y-0.5)*h
        guard x >= 0, x <= size.width, y <= size.height else { return nil }
        return CGPoint(x:max(68,min(size.width-68,x)),y:max(24,y-15))
    }
}

// A horizontal phone (either face), stale sensor or violent movement disarms immediately.
struct Grip {
    private var last = -Double.infinity
    private var count = 0
    mutating func sample(x: Double, y: Double, z: Double, at now: Double) {
        let g = sqrt(x*x + y*y + z*z)
        if now-last > 0.25 { count = 0 }
        count = (0.65...1.35).contains(g) && abs(z) < g*0.80 ? min(3,count+1) : 0
        last = now
    }
    func held(_ now: Double) -> Bool { count >= 3 && (0...0.25).contains(now-last) }
}

// A tap can only keep its original hit if the first frame after it agrees.
// Preserve tap order, including rapid shots, and fail closed when frames stop.
struct ShotQueue {
    private var pending: [(time: Double, zone: HitZone)] = []
    mutating func tap(_ zone: HitZone, at now: Double) {
        if pending.count < Player.capacity { pending.append((now,zone)) }
    }
    mutating func resolve(_ sight: Sight, active: Bool, now: Double) -> [HitZone] {
        var result: [HitZone] = []
        while let shot = pending.first {
            let eligible = active && shot.zone != .miss && now-shot.time <= 0.24
            if eligible && sight.capturedAt <= shot.time { break }
            result.append(eligible && sight.damageZone(now) == shot.zone ? shot.zone : .miss)
            pending.removeFirst()
        }
        return result
    }
}

// A room-specific badge enrolls a pose. No face templates or camera frames leave the phone.
struct RivalTracker {
    private var color: SIMD3<Float>?
    private var last: Pose?
    private var seen = -Double.infinity
    private var streak = 0
    private var reacquiring = false

    // When showing our own QR, the rear camera points away from the other player.
    // Allow a fresh position after turning the phone back, but keep the enrolled shirt.
    mutating func resume(at time: Double) {
        guard color != nil else { return }
        seen = time
        reacquiring = true
        streak = 0
    }

    mutating func sample(_ people: [Candidate], badge: CGPoint?, at time: Double) -> Sight {
        let candidates = people.filter { $0.pose.valid }
        var sight = Sight(verified:color != nil, crowded:people.count > 1, capturedAt:time)
        var best: Int?
        if let badge {
            let matches = candidates.indices.filter { candidates[$0].pose.acceptsBadge(badge) }
            if matches.count == 1 {
                best = matches[0]
                color = candidates[matches[0]].color
                streak = 3
            }
        } else if let color, let last {
            let age = time - seen
            guard age <= (reacquiring ? 5 : 2) else { streak = 0; return sight }
            let matches = candidates.indices.filter { i in
                let candidate = candidates[i]
                let p = candidate.pose
                let delta = candidate.color-color
                let colorDistance = sqrt(delta.x*delta.x+delta.y*delta.y+delta.z*delta.z)
                let travel = hypot(p.shoulder.x-last.shoulder.x,(p.shoulder.y-last.shoulder.y)/p.aspect)
                if reacquiring {
                    return candidates.count == 1 && colorDistance < 0.18
                }
                let recent = age < 0.48
                return colorDistance < (recent ? 0.21 : 0.105) &&
                    travel < max(recent ? 0.13 : 0.24, last.width*(recent ? 1.1 : 1.5)) &&
                    (0.52...1.90).contains(p.width/last.width)
            }
            if matches.count == 1 { best = matches[0] }
        }
        guard let best else { streak = 0; return sight }
        let p = candidates[best].pose
        if candidates.indices.contains(where: { i in
            let other = candidates[i].pose
            return i != best && (other.hit() != .miss ||
                abs(other.shoulder.x-p.shoulder.x) < max(p.width, other.width)*0.95)
        }) {
            if badge != nil { color = nil }
            streak = 0
            return sight
        }
        if badge == nil && time-seen > 0.48 { streak = 0 }
        seen = time
        last = p
        streak += 1
        sight.verified = true
        guard streak >= 3 else { return sight }
        reacquiring = false
        sight.crowded = false
        sight.label = p.label
        sight.aspect = p.aspect
        sight.zone = p.hit()
        return sight
    }
}

#if canImport(Vision)
import Vision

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
