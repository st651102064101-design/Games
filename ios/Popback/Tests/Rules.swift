import Foundation

@main
struct Rules {
    static func main() throws {
        var clock = PracticeClock()
        clock.track(false, at: 4.2)
        clock.track(false, at: 7.0)
        precondition(clock.reading(9.4) == 4.2)
        clock.track(true, at: 10.2)
        precondition(abs(clock.reading(10.6) - 4.6) < 0.001)
        var practice = TrainingRound(start: 0)
        precondition(practice.fire(at: 1, now: 0) == .fire(.host,true))
        precondition(practice.fire(at: 0, now: 0.2) == nil)
        precondition(practice.fire(at: 1, now: 0.41) == .fire(.host,false))
        precondition(practice.ammo == 4 && practice.score == 1)
        precondition(practice.reload(0.9) == .reload(.host))
        precondition(practice.fire(at: 2, now: 1.6) == nil)
        precondition(practice.tick(1.85) == nil && practice.ammo == 6)
        precondition(practice.tick(4) == nil && practice.attacking != nil)
        precondition(practice.fire(at:nil, now:4.54) == nil)
        precondition(practice.fire(at:nil, now:4.56) == .reflect(.host))
        precondition(practice.ammo == 6 && practice.hp == 5 && practice.score == 2)
        let attack = practice.nextAttack
        precondition(practice.tick(attack) == nil)
        precondition(practice.tick(attack+1.36) == .impact(.host))
        precondition(practice.hp == 4 && practice.score == 2)
        precondition(practice.finished(45) && practice.fire(at:1, now:45) == nil)
        print("PASS: practice scoring, cooldown, respawn, ammo, timed counter, damage and timeout")
        var game = Referee()
        func act(_ move: Move, _ side: Side, _ time: Double) -> Snapshot? {
            game.apply(move, from: side, now: time)
        }
        precondition(act(.fire(locked: true), .host, 0) == nil)
        precondition(act(.ready, .host, 1)?.duel.phase == .lobby)
        precondition(act(.ready, .guest, 2)?.duel.phase == .countdown)
        precondition(act(.fire(locked: true), .host, 4.99) == nil)
        precondition(game.tick(5)?.duel.phase == .live)
        let first = Request(round: 1, serial: 1, move: .fire(locked: false))
        let shot = game.receive(first, now: 5.1)!
        precondition(shot.duel[.guest].ammo == 5 && shot.duel.incoming == nil)
        precondition(game.receive(first, now: 5.6) == nil)
        precondition(act(.reload, .guest, 5.6)?.event == .reload(.guest))
        precondition(act(.fire(locked: true), .guest, 6.1) == nil)
        precondition(game.tick(6.6)?.duel[.guest].ammo == 6)
        for i in 0..<6 {
            precondition(act(.fire(locked: false), .host, Double(7 + i)) != nil)
        }
        precondition(act(.fire(locked: true), .host, 13) == nil)
        precondition(act(.reload, .host, 13) != nil)
        precondition(game.tick(14) != nil)
        precondition(act(.fire(locked: true), .host, 15) != nil)
        precondition(act(.fire(locked: true), .guest, 15) == nil)
        precondition(act(.counter, .host, 15.1) == nil)
        precondition(act(.counter, .guest, 15.2)?.event == .impact(.guest))
        precondition(act(.fire(locked: true), .guest, 16) != nil)
        precondition(act(.counter, .host, 16.6)?.event == .reflect(.host))
        for t in [18.0, 20, 22] {
            precondition(act(.fire(locked: true), .host, t) != nil)
            precondition(game.tick(t+1.36)?.event == .impact(.guest))
        }
        precondition(game.duel.winner == .host && game.duel[.guest].hp == 0)
        precondition(act(.fire(locked: true), .host, 25) == nil)
        precondition(act(.ready, .guest, 26)?.duel.phase == .finished)
        precondition(act(.ready, .host, 26)?.duel.round == 2)
        precondition(game.tick(29)?.duel[.guest].hp == 5)
        precondition(game.receive(Request(round: 1, serial: 2, move: .reload), now: 30) == nil)
        var parser = PacketBuffer()
        var bytes = try JSONEncoder().encode(Packet.state(shot))
        bytes.append(10)
        let partial = try parser.append(bytes.prefix(12))
        let batch = try parser.append(bytes.dropFirst(12) + bytes)
        precondition(partial.isEmpty && batch == [.state(shot),.state(shot)])
        do {
            _ = try parser.append(Data(repeating: 1, count: 8193))
            fatalError("Oversized packet accepted")
        } catch PacketBuffer.Problem.oversized {}
        let body = Torso(left: .init(x: 0.41, y: 0.66), right: .init(x: 0.59, y: 0.64), hips: nil)
        precondition(body.centered(aspect: 16/9))
        let off = Torso(left: .init(x: 0.2, y: 0.61), right: .init(x: 0.32, y: 0.61), hips: nil)
        let head = Torso(left: .init(x: 0.4, y: 0.45), right: .init(x: 0.6, y: 0.45), hips: nil)
        precondition(!off.centered(aspect: 16/9) && !head.centered(aspect: 16/9))
        let sight = Sight(locked: true, crowded: false, capturedAt: 30)
        precondition(sight.valid(30.1) && !sight.valid(30.4))
        precondition(!Sight(locked: true, crowded: true, capturedAt: 10).valid(10.1))
        print("PASS: rounds, timing, input replay, ammo, block, score, rematch, framing and torso lock")
    }
}
