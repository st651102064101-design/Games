import Foundation

// A lost pose freezes all deadlines, including drone flight and magazine refill.
struct PracticeClock {
    private var pausedAt: Double?
    private var pausedFor = 0.0
    mutating func track(_ available: Bool, at time: Double) {
        if available, let pausedAt {
            pausedFor += time - pausedAt
            self.pausedAt = nil
        } else if !available && pausedAt == nil {
            pausedAt = time
        }
    }
    func reading(_ time: Double) -> Double { (pausedAt ?? time) - pausedFor }
}

// A drone can be shot down during approach. Once fired, its projectile is independent.
struct TrainingRound {
    static let length = 180.0
    static let bossWave = 5
    static let slots = 6
    static let flight = 0.65
    private var player = Player()
    private(set) var score = 0
    var loadout: Player { player }
    mutating func exchange(_ item: Weapon, at t:Double) -> Bool {
        !finished(t) && player.exchange(item,elapsed:t-start)
    }
    var hp: Int { player.hp }
    var ammo: Int { player.ammo }
    var refillAt: Double? { player.refillAt }
    let start: Double
    let until: Double
    private var nextAttack: Double
    private(set) var attacking: Int?
    private(set) var launchAt = 0.0
    private(set) var impactAt: Double?
    private(set) var health = [50,50,50,0,0,0]
    private(set) var heading: Float
    private var cursor = 0
    private(set) var wave = 1
    private var nextWave: Double?
    var boss: Bool { wave == Self.bossWave }
    var cleared: Bool { boss && health[1] == 0 }
    var maxHealth: Int { boss ? 325 : 50 + (wave-1)*15 }
    var size: Float { boss ? 1.65 : 1 }
    var windup: Double { boss ? 0.82 : 1.1 - Double(wave-1)*0.08 }
    var intermission: Bool { nextWave != nil }

    init(start: Double, weapon: Weapon = .pistol, heading: Float = .random(in: -0.2...0.2)) {
        self.heading = heading
        player = Player(weapon:weapon,ammo:weapon.capacity,drops:Player.rollSupply(weapon))
        self.start = start
        until = start + Self.length
        nextAttack = start + 2
    }

    func finished(_ t: Double) -> Bool { t >= until || hp == 0 || cleared }

    func approach(_ t: Double) -> Float {
        guard attacking != nil else { return 0 }
        let f = t < launchAt ? 1 + (t-launchAt)/windup : 1 - (t-launchAt)/Self.flight
        let x = max(0,min(1,f))
        return Float(x*x*(3-2*x))
    }

    // Orbit around the starting position in room coordinates. Turning only changes the camera.
    func offset(_ i: Int, elapsed: Float, approach: Float) -> SIMD3<Float> {
        let lane = Float(i - 1)
        let angle = heading + lane * 2 * .pi / Float(wave + 2)
        let swing = 0.12 * sin(elapsed * 0.85 + lane)
        let radius = (boss ? 3.15 : 2.5 + 0.16 * Float(i % 3)) +
            0.28 * sin(elapsed * 0.74 + lane) - 0.70 * approach
        return SIMD3(sin(angle+swing)*radius,
                     0.24*sin(lane) + 0.15*sin(elapsed*1.3+lane),
                     -cos(angle+swing)*radius)
    }

    mutating func tick(_ t: Double, dodged: Bool = false) -> Effect? {
        guard t >= start, !finished(t) else { return nil }
        player.advance(t)
        // Let a projectile already in flight resolve before spawning the next wave.
        if let due = nextWave, t >= due, impactAt == nil {
            nextWave = nil
            wave += 1
            heading = .random(in: 0..<(2 * .pi))
            health = (0..<Self.slots).map { (boss ? $0 == 1 : $0 < wave + 2) ? maxHealth : 0 }
            nextAttack = t + 1
            cursor = 1
        }
        if let due = impactAt, t >= due {
            impactAt = nil
            resetAttack(t)
            if !dodged {
                player.hp = max(0,player.hp-(boss ? 30 : 20))
                return .impact(.host)
            }
        }
        if attacking == nil && t >= nextAttack {
            for i in 0..<health.count {
                let index = (cursor + i) % health.count
                if health[index] > 0 {
                    attacking = index
                    launchAt = t + windup
                    cursor = index + 1
                    break
                }
            }
        }
        if attacking != nil && impactAt == nil && t >= launchAt {
            impactAt = t + Self.flight
        }
        return nil
    }

    private mutating func resetAttack(_ t: Double) {
        attacking = nil
        nextAttack = t + max(0.65, 1.6 - Double(score) * 0.08)
    }

    mutating func reload(_ t: Double) -> Effect? {
        guard t >= start, !finished(t), player.reload(t) else { return nil }
        return .reload(.host)
    }

    mutating func fire(at target: Int?, now t: Double) -> Effect? {
        guard t >= start, !finished(t), player.shoot(t) else { return nil }
        guard let index = target, health.indices.contains(index), health[index] > 0 else {
            return .fire(.host, .miss)
        }
        health[index] = max(0,health[index]-player.weapon.damage(.torso))
        if health[index] <= 0 {
            if !boss && health.allSatisfy({$0 == 0}) { nextWave = t + 1.2 }
            score += 1
            if attacking == index && impactAt == nil { resetAttack(t) }
        }
        return .fire(.host, .torso)
    }
}

// Optical-axis distances in metres. Reject missing depth and jumps between
// foreground and background rather than stretching a triangle across the gap.
enum CoverDepth {
    static let bias: Float = 0.04
    static func triangle(_ a: Float, _ b: Float, _ c: Float) -> Bool {
        let near = min(a,b,c)
        return near > 0.05 && max(a,b,c)-near < max(0.09,near*0.09)
    }
    static func crossed(_ surface: Float, from: Float, to: Float) -> Bool {
        surface > 0.05 && surface <= max(from,to) + 0.025 && surface >= min(from,to) - 0.025
    }
}

// Heading in camera-relative degrees. A rear source is quieter; pan is
// projected onto both headphone channels without moving the local weapon.
enum ShotDirection {
    static func screen(_ x: Double) -> Double { max(-65,min(65,(x-0.5)*130)) }
    static func pan(_ bearing: Double?) -> Float {
        Float(max(-0.92,min(0.92,1.28*sin((bearing ?? 0) * .pi / 180))))
    }
    static func gain(_ bearing: Double?) -> Float {
        Float(1 - 0.4*max(0,-cos((bearing ?? 0) * .pi / 180)))
    }
}
