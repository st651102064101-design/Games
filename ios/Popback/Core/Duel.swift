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

struct Player: Equatable, Codable {
    var hp = 5
    var ammo = 6
    var ready = false
    var refillAt: Double?
    var canFireAt: Double = 0
}

struct Incoming: Equatable, Codable {
    let target: Side
    let started: Double
    var opens: Double { started + 0.55 }
    var expires: Double { started + 1.35 }
    func canReturn(_ time: Double) -> Bool { time >= opens && time < expires }
}

enum Move: Equatable, Codable {
    case ready, fire(locked: Bool), reload, counter
}

struct Request: Codable, Equatable {
    let round: Int
    let serial: Int
    let move: Move
}

enum Effect: Equatable, Codable {
    case fire(Side, Bool), reload(Side), impact(Side), reflect(Side)
}

struct Duel: Equatable, Codable {
    enum Phase: String, Codable { case lobby, countdown, live, finished }
    private(set) var round = 1
    private(set) var phase = Phase.lobby
    private(set) var beginAt: Double = 0
    private(set) var incoming: Incoming?
    private(set) var winner: Side?
    private var a = Player()
    private var b = Player()

    subscript(side: Side) -> Player {
        get { side == .host ? a : b }
        set { if side == .host { a = newValue } else { b = newValue } }
    }

    private mutating func damage(_ victim: Side) {
        self[victim].hp -= 1
        incoming = nil
        if self[victim].hp == 0 {
            phase = .finished
            winner = victim.other
            a.ready = false
            b.ready = false
            a.refillAt = nil
            b.refillAt = nil
        }
    }

    // Only the room owner advances timers and resolves simultaneous input.
    mutating func advance(_ time: Double) -> Effect? {
        if phase == .countdown && time >= beginAt { phase = .live }
        guard phase == .live else { return nil }
        for side in [Side.host, .guest] {
            if let due = self[side].refillAt, time >= due {
                self[side].refillAt = nil
                self[side].ammo = 6
            }
        }
        if let pending = incoming, time >= pending.expires {
            damage(pending.target)
            return .impact(pending.target)
        }
        return nil
    }

    mutating func apply(_ move: Move, from side: Side, now: Double) -> Effect? {
        if let event = advance(now) { return event }
        if move == .ready && (phase == .lobby || phase == .finished) {
            self[side].ready = true
            if a.ready && b.ready {
                if phase == .finished { round += 1 }
                a = Player()
                b = Player()
                winner = nil
                phase = .countdown
                beginAt = now + 3
            }
            return nil
        }
        guard phase == .live, self[side].refillAt == nil else { return nil }
        if move == .counter {
            guard let shot = incoming, shot.target == side else { return nil }
            if shot.canReturn(now) {
                damage(side.other)
                return .reflect(side)
            }
            damage(side)
            return .impact(side)
        }
        guard incoming == nil, now >= self[side].canFireAt else { return nil }
        switch move {
        case .reload:
            guard self[side].ammo < 6 else { return nil }
            self[side].refillAt = now + 0.9
            return .reload(side)
        case .fire(let locked):
            guard self[side].ammo > 0 else { return nil }
            self[side].ammo -= 1
            self[side].canFireAt = now + 0.36
            if locked { incoming = Incoming(target: side.other, started: now) }
            return .fire(side, locked)
        default:
            return nil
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
    private(set) var duel = Duel()
    private var lastGuestSerial = 0
    private var revision = 0

    mutating func snapshot(now: Double, event: Effect? = nil) -> Snapshot {
        revision += 1
        return Snapshot(revision: revision, time: now, duel: duel, event: event)
    }

    mutating func tick(_ now: Double) -> Snapshot? {
        let before = duel
        let event = duel.advance(now)
        guard before != duel else { return nil }
        return snapshot(now: now, event: event)
    }

    mutating func apply(_ move: Move, from side: Side, now: Double) -> Snapshot? {
        let before = duel
        let event = duel.apply(move, from: side, now: now)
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
    case input(Request)
    case state(Snapshot)
    case ping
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
