import Foundation

// All wire deadlines are seconds elapsed since the app created its clock.
enum GameClock {
    private static let origin = ContinuousClock.now
    static var now: Double {
        let d = origin.duration(to: .now).components
        return Double(d.seconds) + Double(d.attoseconds) / 1e18
    }
}

enum Side: String, Codable {
    case host, guest
    var other: Self { self == .host ? .guest : .host }
}

enum HitZone: String, Codable {
    case miss, head, torso, arm, leg
    var damage: Int {
        switch self {
        case .miss: return 0
        case .head: return 50
        case .torso: return 25
        case .arm: return 15
        case .leg: return 12
        }
    }
    var title: String {
        switch self {
        case .miss: return ""
        case .head: return "หัว"
        case .torso: return "ตัว"
        case .arm: return "แขน"
        case .leg: return "ขา"
        }
    }
}

struct Player: Equatable, Codable {
    static let capacity = 6
    static let reloadTime = 0.9
    var hp = 100
    var ammo = capacity
    var hits: [Int] = []
    var verified = false
    var ready = false
    var refillAt: Double?

    mutating func reload(_ now: Double) -> Bool {
        guard ammo < Self.capacity && refillAt == nil else { return false }
        refillAt = now + Self.reloadTime
        return true
    }

    mutating func advance(_ now: Double) {
        if let due = refillAt, now >= due {
            refillAt = nil
            ammo = Self.capacity
        }
    }

    mutating func shoot(_ now: Double) -> Bool {
        advance(now)
        guard refillAt == nil && ammo > 0 else { return false }
        ammo -= 1
        if ammo == 0 { _ = reload(now) }
        return true
    }
}

enum Move: Equatable, Codable {
    case verified, rescan, ready, held, flat, fire(zone: HitZone), reload
    case pause, resume, searching, visible, locked
}

struct Request: Codable, Equatable {
    let round: Int
    let serial: Int
    let move: Move
}

enum Effect: Equatable, Codable {
    case fire(Side, HitZone), reload(Side), impact(Side)
}

struct Duel: Equatable, Codable {
    enum Phase: String, Codable { case lobby, countdown, live, finished }
    private(set) var round = 1
    private(set) var phase = Phase.lobby
    private(set) var beginAt: Double = 0
    private(set) var winner: Side?
    private var a = Player()
    private var b = Player()
    private struct Bolt: Equatable, Codable {
        let target: Side
        let damage: Int
        let due: Double
    }
    private var bolts: [Bolt] = []
    private(set) var active = false
    let drill: Bool
    private(set) var paused = false
    enum Tracking: String, Codable { case searching, visible, locked }
    private(set) var tracking = Tracking.searching
    static let countdown = 5.0
    private(set) var pausedAt: Double?
    private var nextDrillShot = 0.0

    init(drill: Bool = false) {
        self.drill = drill
        // No human stands behind the Android camera. Only its player scan is required.
        a.verified = drill
    }

    mutating func setActive(_ enabled: Bool) {
        active = enabled && phase == .live && scanning == nil && !paused
        if !active {
            tracking = .searching
            bolts.removeAll()
        }
    }

    subscript(side: Side) -> Player {
        get { side == .host ? a : b }
        set { if side == .host { a = newValue } else { b = newValue } }
    }

    var bothAlive: Bool { a.hp > 0 && b.hp > 0 }
    var scanning: Side? { !a.verified ? .host : !b.verified ? .guest : nil }

    // The referee resolves all previously fired bolts, including shots already
    // in flight when the shooter is eliminated. A double knockout is a draw.
    mutating func advance(_ time: Double) {
        guard !paused else { return }
        if phase == .countdown && time >= beginAt { phase = .live }
        guard phase == .live else { return }
        a.advance(time)
        b.advance(time)
        while let hit = bolts.first, time >= hit.due {
            bolts.removeFirst()
            let loss = min(self[hit.target].hp,hit.damage)
            if loss > 0 {
                self[hit.target].hp -= loss
                self[hit.target].hits.append(loss)
            }
        }
        if !bothAlive && bolts.isEmpty {
            phase = .finished
            setActive(false)
            winner = a.hp == b.hp ? nil : a.hp > b.hp ? .host : .guest
            a.ready = false
            b.ready = false
            a.refillAt = nil
            b.refillAt = nil
        }
    }

    mutating func apply(_ move: Move, from side: Side, now: Double) -> Effect? {
        advance(now)
        if phase == .live, scanning == nil, bothAlive, !drill || side == .host {
            if move == .pause || (drill && move == .rescan) {
                if !paused { pausedAt = now }
                paused = true
                setActive(false)
                if move == .rescan { b.verified = false }
                return nil
            }
            if move == .resume && paused {
                let delay = max(0,now-(pausedAt ?? now))
                beginAt += delay
                if let t = a.refillAt { a.refillAt = t + delay }
                if let t = b.refillAt { b.refillAt = t + delay }
                paused = false
                pausedAt = nil
                if drill { nextDrillShot = now + 0.6 }
                return nil
            }
        }
        if paused && move != .verified { return nil }
        if drill {
            if side == .guest, active {
                switch move {
                case .locked: tracking = .locked
                case .visible: tracking = .visible
                case .searching: tracking = .searching
                default: break
                }
                if tracking != .locked { bolts.removeAll() }
            }
            if move == .rescan || (side == .guest && move == .ready) { return nil }
        }
        if move == .rescan, phase == .live, scanning == nil, bothAlive, bolts.isEmpty {
            self[side].verified = false
            setActive(false)
            return nil
        }
        if move == .verified, phase == .lobby || phase == .live, side == scanning {
            self[side].verified = true
            return nil
        }
        if move == .ready, scanning == nil, phase == .lobby || phase == .finished {
            self[side].ready = true
            if drill { b.ready = true }
            if a.ready && b.ready {
                if phase == .finished { round += 1 }
                a = Player(verified:true)
                b = Player(verified:true)
                winner = nil
                phase = .countdown
                beginAt = now + Self.countdown
                if drill { nextDrillShot = beginAt + 0.6 }
            }
            return nil
        }
        guard phase == .live, bothAlive, scanning == nil, !paused else { return nil }
        if drill && side == .host { return nil }
        switch move {
        case .reload:
            return self[side].reload(now) ? .reload(side) : nil
        case .fire(let requested):
            if drill && (!active || tracking != .locked || requested == .miss || now < nextDrillShot) {
                return nil
            }
            guard self[side].shoot(now) else { return nil }
            if drill { nextDrillShot = now + 1.0 }
            let zone: HitZone = active ? requested : .miss
            if zone != .miss {
                bolts.append(Bolt(target:side.other, damage:zone.damage, due:now+0.14))
            }
            return .fire(side, zone)
        default: return nil
        }
    }
}

struct Snapshot: Codable, Equatable {
    let revision: Int
    let time: Double
    let duel: Duel
    let event: Effect?
}

struct Referee {
    private(set) var duel: Duel
    init(drill: Bool = false) { duel = Duel(drill:drill) }
    private var lastGuestSerial = 0
    private var revision = 0
    // Only the host clock is authoritative. Neither phone has to aim back.
    private var heldUntil: [Side: Double] = [:]

    private mutating func checkPresence(_ now: Double) {
        if duel.phase != .live || duel.scanning != nil || duel.paused { heldUntil.removeAll() }
        duel.setActive(heldUntil[.host, default: 0] > now && heldUntil[.guest, default: 0] > now)
    }

    mutating func snapshot(now: Double, event: Effect? = nil) -> Snapshot {
        revision += 1
        return Snapshot(revision: revision, time: now, duel: duel, event: event)
    }

    mutating func tick(_ now: Double) -> Snapshot? {
        let before = duel
        checkPresence(now)
        duel.advance(now)
        guard before != duel else { return nil }
        return snapshot(now: now)
    }

    mutating func apply(_ move: Move, from side: Side, now: Double) -> Snapshot? {
        let before = duel
        checkPresence(now)
        if move == .held || move == .flat {
            heldUntil[side] = move == .held ? now + 0.5 : nil
            checkPresence(now)
        }
        let event = duel.apply(move, from: side, now: now)
        if duel.scanning != nil || duel.phase != .live || duel.paused { heldUntil.removeAll() }
        guard before != duel else { return nil }
        return snapshot(now: now, event: event)
    }

    mutating func receive(_ input: Request, now: Double) -> Snapshot? {
        guard input.round == duel.round, input.serial > lastGuestSerial else { return nil }
        lastGuestSerial = input.serial
        return apply(input.move, from: .guest, now: now)
    }
}

enum Packet: Codable, Equatable {
    case position(RoomPoint)
    case input(Request)
    case state(Snapshot)
    case ping, leave
}

// Newline-delimited JSON. A single TCP read can contain any fraction of any number of messages.
struct PacketBuffer {
    enum Problem: Error { case oversized }
    private var pending = Data()
    mutating func append(_ bytes: Data) throws -> [Packet] {
        pending.append(bytes)
        var messages: [Packet] = []
        while let end = pending.firstIndex(of: 10) {
            let data = pending[..<end]
            guard data.count <= 8192 else { throw Problem.oversized }
            messages.append(try JSONDecoder().decode(Packet.self, from: data))
            pending.removeSubrange(...end)
        }
        guard pending.count <= 8192 else { throw Problem.oversized }
        return messages
    }
}
