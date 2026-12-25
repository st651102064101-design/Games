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

    // Avoid the phone in the middle of the chest. Use the upper legs only if
    // the camera can see both thighs. Do not infer their colors from a crop.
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
        var legs: [SIMD3<Float>] = []
        if let leftHip, let leftKnee, let rightHip, let rightKnee {
            for (hip,knee) in [(leftHip,leftKnee),(rightHip,rightKnee)] {
                for f: CGFloat in [0.16,0.25,0.34] {
                    let y = hip.y + f*(knee.y-hip.y)
                    for offset: CGFloat in [-0.04,0.04] {
                        let x = hip.x + f*(knee.x-hip.x) + offset*width
                        if let color = read(x,y) { legs.append(color) }
                    }
                }
            }
        }
        return Clothing(shirt:shirt,legs:legs.count >= 10 ? legs : [])
    }
}

// Only compact color statistics survive the frame. Mean plus channel spread
// distinguishes solid fabric from two-tone fabric with the same average.
struct Clothing {
    private struct Region {
        let mean, spread: SIMD3<Float>
        init(_ samples: [SIMD3<Float>]) {
            let rgb = samples.reduce(SIMD3<Float>.zero,+) / Float(samples.count)
            mean = rgb
            var variance = SIMD3<Float>.zero
            for sample in samples { variance += (sample-rgb)*(sample-rgb) }
            spread = (variance / Float(samples.count)).squareRoot()
        }
        func matches(_ other: Region, limit: Float) -> Bool {
            let delta = mean - other.mean, variation = spread - other.spread
            return (delta*delta).sum() < limit*limit && (variation*variation).sum() < 0.28*0.28
        }
    }
    private let shirt: Region
    private let legs: Region?
    init(shirt: [SIMD3<Float>], legs: [SIMD3<Float>] = []) {
        self.shirt = Region(shirt)
        self.legs = legs.isEmpty ? nil : Region(legs)
    }
    func matches(_ other: Clothing, limit: Float) -> Bool {
        guard shirt.matches(other.shirt,limit:limit) else { return false }
        if let legs, let second = other.legs { return legs.matches(second,limit:0.30) }
        return true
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

    func fresh(_ now: Double) -> Bool {
        label != nil && verified && !crowded && (0...0.20).contains(now-capturedAt)
    }
    func damageZone(_ now: Double) -> HitZone { fresh(now) ? zone : .miss }

    func screenPoint(_ size: CGSize, zoom: CGFloat = 1) -> CGPoint? {
        guard let p = label else { return nil }
        let h = max(size.height,size.width/aspect) * zoom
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
    private var outfit: Clothing?
    private var last: Pose?
    private var seen = -Double.infinity
    private var streak = 0
    private var reacquiring = false

    // When showing our own QR, the rear camera points away from the other player.
    // Allow a fresh position after turning the phone back, but keep the enrolled shirt.
    mutating func resume(at time: Double) {
        guard outfit != nil else { return }
        seen = time
        reacquiring = true
        streak = 0
    }

    mutating func sample(_ people: [Candidate], badge: CGPoint?, at time: Double) -> Sight {
        let candidates = people.filter { $0.pose.valid }
        var sight = Sight(verified:outfit != nil, crowded:people.count > 1, capturedAt:time)
        var best: Int?
        if let badge {
            let matches = candidates.indices.filter { candidates[$0].pose.acceptsBadge(badge) }
            if matches.count == 1 {
                best = matches[0]
            }
        } else if let outfit, let last {
            let age = time - seen
            guard age <= (reacquiring ? 5 : 2) else { streak = 0; return sight }
            let matches = candidates.indices.filter { i in
                let candidate = candidates[i]
                let p = candidate.pose
                let recent = age < 0.48
                let limit: Float = reacquiring ? 0.18 : (recent ? 0.21 : 0.105)
                guard outfit.matches(candidate.clothing,limit:limit) else { return false }
                let travel = hypot(p.shoulder.x-last.shoulder.x,(p.shoulder.y-last.shoulder.y)/p.aspect)
                if reacquiring { return candidates.count == 1 }
                return travel < max(recent ? 0.13 : 0.24, last.width*(recent ? 1.1 : 1.5)) &&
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
            streak = 0
            return sight
        }
        if badge != nil {
            outfit = candidates[best].clothing
            streak = 3
        } else if time-seen > 0.48 { streak = 0 }
        seen = time
        last = p
        streak += 1
        sight.verified = true
        guard streak >= 3 else { return sight }
        reacquiring = false
        sight.crowded = false
        sight.label = p.label
        sight.aspect = p.aspect
        sight.zone = candidates[best].onPerson ? p.hit() : .miss
        return sight
    }
}

#if canImport(Vision)
import Vision

extension PersonMask {
    static func request() -> VNGeneratePersonSegmentationRequest {
        let request = VNGeneratePersonSegmentationRequest()
        request.qualityLevel = .fast
        request.outputPixelFormat = kCVPixelFormatType_OneComponent8
        return request
    }

    static func coversCenter(_ pixels: CVPixelBuffer?) -> Bool {
        guard let pixels, CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to:UInt8.self) else { return false }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        return coversCenter(width:CVPixelBufferGetWidth(pixels),height:CVPixelBufferGetHeight(pixels)) {
            x,y in Float(bytes[y*stride+x])/255
        }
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
