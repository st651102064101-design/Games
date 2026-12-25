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

enum Weapon: Int, CaseIterable, Codable {
    case pistol, compact, rifle, m16, smg, shotgun, grenade
    var title: String { ["P17","P12","Rifle","M16","SMG","Shotgun","ระเบิด"][rawValue] }
    var capacity: Int { [17,12,24,30,32,8,1][rawValue] }
    var reload: Double { [0.9,0.8,1.4,1.5,1.15,1.6,2.8][rawValue] }
    var long: Bool { self != .pistol && self != .compact && self != .grenade }
    var intervalMS: Int { [220,260,100,90,75,690,0][rawValue] }
    func ammoBand(_ rounds:Int) -> Int {
        let percent=100*rounds
        if rounds<=1 || percent<=15*capacity { return 0 }
        if percent<=30*capacity { return 1 }
        return percent<=50*capacity ? 2:3
    }
    var flight: Double { self == .grenade ? 0.65 : 0.14 }
    func damage(_ zone: HitZone) -> Int {
        guard zone != .miss else { return 0 }
        if self == .grenade { return 135 }
        return zone.damage * [25,32,40,36,21,72,0][rawValue] / 25
    }
}

// Allow a drag to win before repeating. Delayed UI frames may cost a shot,
// never replay a backlog of input into a resumed or newly loaded game.
struct TriggerPress {
    private(set) var started: Double?
    private(set) var due: Double?
    private var interval = 0.0
    private var repeated = false

    mutating func begin(at now: Double, intervalMS: Int) {
        started = now
        interval = Double(intervalMS) / 1000
        due = intervalMS > 0 ? now + 0.145 : nil
        repeated = false
    }

    mutating func tick(at now: Double) -> Bool {
        guard let next = due, now >= next else { return false }
        due = max(next + interval, now + interval * 0.95)
        repeated = true
        return true
    }

    mutating func end(at now: Double) -> Bool {
        defer { cancel() }
        guard let started else { return false }
        return !repeated && now - started < 0.4
    }

    mutating func cancel() { self = Self() }
}

struct Player: Equatable, Codable {
    static let capacity = 17
    static let health = 500
    var weapon = Weapon.pistol
    var hp = health
    var ammo = capacity
    var hits: [Int] = []
    var verified = true
    var ready = false
    var refillAt: Double?

    mutating func reload(_ now: Double) -> Bool {
        guard ammo < weapon.capacity && refillAt == nil else { return false }
        refillAt = now + weapon.reload
        return true
    }

    mutating func advance(_ now: Double) {
        if let due = refillAt, now >= due {
            refillAt = nil
            ammo = weapon.capacity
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
    case equip(weapon: Weapon), tag(zone: HitZone, target: Int)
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
    fileprivate(set) var round = 1
    fileprivate(set) var phase = Phase.lobby
    fileprivate(set) var beginAt: Double = 0
    fileprivate(set) var winner: Side?
    fileprivate var a = Player()
    fileprivate var b = Player()
    private struct Bolt: Equatable, Codable {
        let target: Side
        let damage: Int
        let due: Double
    }
    private var bolts: [Bolt] = []
    fileprivate(set) var active = false
    let drill: Bool
    fileprivate(set) var paused = false
    enum Tracking: String, Codable { case searching, visible, locked }
    fileprivate(set) var tracking = Tracking.searching
    static let countdown = 5.0
    fileprivate(set) var pausedAt: Double?
    private var nextDrillShot = 0.0

    init(drill: Bool = false) {
        self.drill = drill
    }

    static let duration = 180.0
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

    // Team packets present the local player in the same HUD slot as a duel.
    var roster: [Player]?
    var seat: Int?
    var connected: Int?
    func enemy(_ target:Int) -> Bool {
        guard let roster, let seat, roster.indices.contains(target) else { return false }
        return seat%2 != target%2 && roster[target].hp>0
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
        if (!bothAlive && bolts.isEmpty) || time >= beginAt + Self.duration {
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
        if case .equip(let item) = move, !drill, !self[side].ready, phase == .lobby || phase == .finished {
            self[side].weapon = item
            self[side].ammo = item.capacity
            return nil
        }
        if move == .ready, scanning == nil, phase == .lobby || phase == .finished {
            self[side].ready = true
            if drill { b.ready = true }
            if a.ready && b.ready {
                if phase == .finished { round += 1 }
                a = Player(weapon:a.weapon,ammo:a.weapon.capacity)
                b = Player(weapon:b.weapon,ammo:b.weapon.capacity)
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
                bolts.append(Bolt(target:side.other, damage:self[side].weapon.damage(zone), due:now+self[side].weapon.flight))
                bolts.sort { $0.due < $1.due }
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


// Each QR belongs to one seat. Even seats play against odd seats. The shooter
// reports only the shirt class and hit zone. The host owns every HP change.
struct Squad {
    static let colors = ["แดง","น้ำเงิน","เหลือง","เขียว"]
    private(set) var players: [Player]
    private(set) var mask = 1
    private var serial = [0,0,0,0]
    private var until = [0.0,0.0,0.0,0.0]
    private var phase = Duel.Phase.lobby
    private var start = 0.0
    private var pause: Double?
    private var round = 1
    private var revision = 0
    private var credit = [[Int]](repeating:[],count:4)
    private struct Shot { let from, target, damage: Int; let due: Double }
    private var shots = [Shot]()
    private var event: (Int,HitZone?)?
    private var winner: Int?
    private var active = [false,false,false,false]
    init(count: Int) {
        precondition((3...4).contains(count))
        players = Array(repeating:Player(),count:count)
    }
    var full: Bool { mask == (1 << players.count)-1 }
    mutating func connect(_ seat:Int,_ value:Bool,at now:Double) {
        if value {
            mask |= 1 << seat
            if full, phase == .countdown, pause != nil {
                start = now + 5
                pause = nil
            }
        }
        else {
            mask &= ~(1 << seat)
            if phase == .live || phase == .countdown { freeze(now) }
            else { players[seat].ready = false }
        }
    }
    private mutating func freeze(_ now:Double) {
        if pause == nil { pause = now }
        shots.removeAll()
        until = [0,0,0,0]
        active = [false,false,false,false]
    }
    mutating func receive(_ request:Request,from seat:Int,at now:Double) -> Bool {
        guard request.round == round, request.serial > serial[seat] else { return false }
        serial[seat] = request.serial
        return apply(request.move,from:seat,at:now)
    }
    mutating func apply(_ action:Move,from seat:Int,at now:Double) -> Bool {
        let changed = tick(now)
        guard mask & (1 << seat) != 0 else { return changed }
        if phase == .lobby || phase == .finished {
            if case .equip(let w) = action, !players[seat].ready {
                players[seat].weapon = w
                players[seat].ammo = w.capacity
                return true
            }
            guard action == .ready, !players[seat].ready, full else { return changed }
            players[seat].ready = true
            if players.allSatisfy(\.ready) {
                if phase == .finished { round += 1 }
                players = players.map { Player(weapon:$0.weapon,ammo:$0.weapon.capacity) }
                credit = [[Int]](repeating:[],count:4)
                winner = nil
                phase = .countdown
                start = now+5
            }
            return true
        }
        if action == .resume, let paused = pause, full {
            start += now-paused
            for i in players.indices {
                if let due = players[i].refillAt { players[i].refillAt = due+now-paused }
            }
            pause = nil
            return true
        }
        guard phase == .live, pause == nil, full else { return changed }
        if action == .pause { freeze(now); return true }
        guard players[seat].hp > 0 else { return changed }
        switch action {
        case .held,.flat:
            until[seat] = action == .held ? now+0.5 : 0
            return tick(now) || changed
        case .reload:
            guard players[seat].reload(now) else { return changed }
            event = (seat,nil)
        case .tag(let zone,let target):
            guard active[seat], players[seat].shoot(now) else { return changed }
            let valid = players.indices.contains(target) && target%2 != seat%2 &&
                until[target]>now && players[target].hp>0 && zone != .miss
            if valid {
                let w = players[seat].weapon
                shots.append(Shot(from:seat,target:target,damage:w.damage(zone),due:now+w.flight))
            }
            event = (seat,valid ? zone : HitZone.miss)
        default: return changed
        }
        return true
    }
    mutating func tick(_ now:Double) -> Bool {
        guard pause == nil else { return false }
        var changed = false
        if phase == .countdown && now >= start { phase = .live; changed = true }
        guard phase == .live else { return changed }
        for i in players.indices {
            let old = players[i].refillAt
            players[i].advance(now)
            if old != players[i].refillAt { changed = true }
        }
        let pending = shots
        shots.removeAll(keepingCapacity:true)
        for s in pending {
            guard until[s.target]>now else { continue }
            if s.due>now { shots.append(s); continue }
            let damage = min(players[s.target].hp,s.damage)
            if damage>0 {
                players[s.target].hp -= damage
                credit[s.from].append(damage)
                changed = true
            }
        }
        var total = [0,0]
        for i in players.indices {
            total[i%2] += players[i].hp
            let armed = players[i].hp>0 && until[i]>now && players.indices.contains {
                $0%2 != i%2 && players[$0].hp>0 && until[$0]>now
            }
            if armed != active[i] { active[i] = armed; changed = true }
        }
        if (total.contains(0) && shots.isEmpty) || now >= start+Duel.duration {
            phase = .finished
            freeze(now)
            pause = nil
            let left = total[0]*(players.count/2), right = total[1]*((players.count+1)/2)
            winner = left == right ? nil : (left>right ? 0:1)
            for i in players.indices { players[i].ready = false; players[i].refillAt = nil }
            changed = true
        }
        return changed
    }
    mutating func frames(_ now:Double) -> [Snapshot] {
        revision += 1
        defer { event = nil }
        return players.indices.map { i in
            let me: Side = i == 0 ? .host : .guest
            var d = Duel()
            d.phase = phase
            d.round = round
            d.beginAt = start
            d.pausedAt = pause
            d.paused = pause != nil
            d.roster = players
            d.seat = i
            d.connected = mask
            d[me] = players[i]
            d[me.other] = players[players.indices.first { $0%2 != i%2 && players[$0].hp > 0 } ?? (1-i%2)]
            d[me.other].hits = credit[i]
            d.winner = winner.map { $0 == i%2 ? me : me.other }
            d.setActive(active[i])
            var effect: Effect?
            if let (seat,zone) = event {
                let source = seat == i ? me : me.other
                effect = zone.map { .fire(source,$0) } ?? .reload(source)
            }
            return Snapshot(revision:revision,time:now,duel:d,event:effect)
        }
    }
}
