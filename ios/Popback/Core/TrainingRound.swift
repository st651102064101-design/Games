import Foundation

// A lost pose freezes all deadlines, including an in-progress defense window.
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

// Local practice with the duel's counter window, magazine and cooldown.
struct TrainingRound {
    static let length = 45.0
    private(set) var score = 0
    private(set) var hp = 5
    private(set) var ammo = 6
    private(set) var until = 0.0
    private(set) var nextShot = 0.0
    private(set) var refillAt: Double?
    private(set) var nextAttack = 0.0
    private(set) var attacking: Int?
    private(set) var incoming: Incoming?
    private(set) var respawn = Array(repeating: 0.0, count: 3)
    private var wave = 0

    init(start: Double) {
        until = start + Self.length
        nextAttack = start + 4
    }

    func finished(_ t: Double) -> Bool { t >= until || hp == 0 }

    mutating func tick(_ t: Double) -> Effect? {
        guard !finished(t) else { return nil }
        if let due = refillAt, t >= due { refillAt = nil; ammo = 6 }
        if let shot = incoming, t >= shot.expires {
            hp -= 1
            resetAttack(t)
            return .impact(.host)
        }
        // Do not open a new counter window during a reload.
        if incoming == nil && refillAt == nil && t >= nextAttack {
            for i in 0..<respawn.count {
                let index = (wave + i) % respawn.count
                if t >= respawn[index] {
                    attacking = index
                    incoming = Incoming(target: .host, started: t)
                    wave += 1
                    break
                }
            }
        }
        return nil
    }

    private mutating func resetAttack(_ t: Double) {
        attacking = nil
        incoming = nil
        nextAttack = t + max(2.1, 4.2 - Double(score) * 0.12)
    }

    mutating func reload(_ t: Double) -> Effect? {
        guard !finished(t), incoming == nil, ammo < 6, refillAt == nil, t >= nextShot else { return nil }
        refillAt = t + 0.9
        return .reload(.host)
    }

    mutating func fire(at target: Int?, now t: Double) -> Effect? {
        guard !finished(t), refillAt == nil else { return nil }
        if let shot = incoming, let attacker = attacking {
            guard shot.canReturn(t) else { return nil }
            respawn[attacker] = t + 1.6
            score += 1
            resetAttack(t)
            return .reflect(.host)
        }
        guard t >= nextShot else { return nil }
        guard ammo > 0 else { return reload(t) }
        nextShot = t + 0.36
        ammo -= 1
        if let index = target, respawn.indices.contains(index), t >= respawn[index] {
            respawn[index] = t + 1.6
            score += 1
            return .fire(.host, true)
        }
        return .fire(.host, false)
    }
}
