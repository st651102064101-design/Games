import Foundation
import Network

@main
struct NetworkCheck {
    static let host = RoomLink()
    static let guest = RoomLink()
    static var judge = Referee()
    static var step = 0

    static func main() {
        let room = Room()
        let scanned = Room(code: room.code)!
        precondition(scanned == room)
        precondition(Room(code: "https://example.com") == nil)
        let fail: (String) -> Void = { reason in print("FAIL:", reason); exit(1) }
        host.failed = fail
        guest.failed = fail
        host.connected = {
            print("Connected over Bonjour + TLS")
            host.send(.state(judge.apply(.ready, from: .host, now: 5)!))
        }
        host.received = { packet in
            guard case .input(let request) = packet else { fatalError("Invalid direction") }
            let t: Double = request.serial == 1 ? 5 : 8.1
            guard let state = judge.receive(request, now: t) else { fatalError("Invalid move") }
            host.send(.state(state))
            if request.serial == 1 { host.send(.state(judge.tick(8)!)) }
            if request.serial == 2 {
                host.send(.state(judge.apply(.counter, from: .host, now: 8.9)!))
            }
        }
        guest.received = { packet in
            guard case .state(let state) = packet else { fatalError("Expected state") }
            step += 1
            precondition(state.revision == step)
            switch step {
            case 1:
                precondition(state.duel[.host].ready)
                guest.send(.input(Request(round: 1, serial: 1, move: .ready)))
            case 2: precondition(state.duel.phase == .countdown)
            case 3:
                precondition(state.duel.phase == .live)
                guest.send(.input(Request(round: 1, serial: 2, move: .fire(locked: true))))
            case 4: precondition(state.duel.incoming?.target == .host)
            case 5:
                precondition(state.duel[.guest].hp == 4 && state.duel[.guest].ammo == 5)
                precondition(state.duel == judge.duel)
                guest.stop()
                print("PASS: ready, countdown, locked shot, counter and matching results")
            default: fatalError("Extra state")
            }
        }
        host.failed = { message in
            if step == 5 { print("PASS: disconnect"); exit(0) }
            fail(message)
        }
        host.host(room)
        guest.join(scanned)
        DispatchQueue.main.asyncAfter(deadline: .now() + 28) { fail("network timeout") }
        dispatchMain()
    }
}
