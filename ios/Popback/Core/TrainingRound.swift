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
    static let length = 45.0
    static let flight = 0.65
    private var player = Player()
    private(set) var score = 0
    var hp: Int { player.hp }
    var ammo: Int { player.ammo }
    var refillAt: Double? { player.refillAt }
    let start: Double
    let until: Double
    private var nextAttack: Double
    private(set) var attacking: Int?
    private(set) var launchAt = 0.0
    private(set) var impactAt: Double?
    private(set) var respawn = Array(repeating: 0.0, count: 3)
    private(set) var health = [50,50,50]
    private var wave = 0

    init(start: Double) {
        self.start = start
        until = start + Self.length
        nextAttack = start + 2
    }

    func finished(_ t: Double) -> Bool { t >= until || hp == 0 }

    func approach(_ t: Double) -> Float {
        guard attacking != nil else { return 0 }
        let f = t < launchAt ? 1 + (t-launchAt)/1.1 : 1 - (t-launchAt)/Self.flight
        let x = max(0,min(1,f))
        return Float(x*x*(3-2*x))
    }

    mutating func tick(_ t: Double, dodged: Bool = false) -> Effect? {
        guard t >= start, !finished(t) else { return nil }
        player.advance(t)
        for i in health.indices where health[i] == 0 && t >= respawn[i] { health[i] = 50 }
        if let due = impactAt, t >= due {
            impactAt = nil
            resetAttack(t)
            if !dodged {
                player.hp = max(0,player.hp-20)
                return .impact(.host)
            }
        }
        if attacking == nil && t >= nextAttack {
            for i in 0..<respawn.count {
                let index = (wave + i) % respawn.count
                if health[index] > 0 {
                    attacking = index
                    launchAt = t + 1.1
                    wave = index + 1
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
        health[index] -= HitZone.torso.damage
        if health[index] <= 0 {
            respawn[index] = t + 1.6
            score += 1
            if attacking == index && impactAt == nil { resetAttack(t) }
        }
        return .fire(.host, .torso)
    }
}
