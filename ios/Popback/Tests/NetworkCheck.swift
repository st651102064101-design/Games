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
            host.send(.state(judge.apply(.verified, from: .host, now: 5)!))
        }
        host.received = { packet in
            guard case .input(let request) = packet else { fatalError("Invalid direction") }
            let t: Double = request.serial <= 2 ? 5 : 8.1
            guard let state = judge.receive(request,now:t) else { fatalError("Invalid move") }
            host.send(.state(state))
            switch request.serial {
            case 1: host.send(.state(judge.apply(.ready,from:.host,now:t)!))
            case 2:
                host.send(.state(judge.tick(8)!))
                _ = judge.apply(.held,from:.host,now:8.01)
            case 3: precondition(state.duel.active)
            case 4:
                host.send(.state(judge.apply(.fire(zone:.arm),from:.host,now:t)!))
                host.send(.state(judge.tick(8.3)!))
            default: fatalError("Extra input")
            }
        }
        guest.received = { packet in
            guard case .state(let state) = packet else { fatalError("Expected state") }
            step += 1
            precondition(state.revision == step)
            switch step {
            case 1:
                precondition(state.duel.scanning == .guest)
                guest.send(.input(Request(round:1,serial:1,move:.verified)))
            case 2: precondition(state.duel.scanning == nil)
            case 3:
                precondition(state.duel[.host].ready)
                guest.send(.input(Request(round:1,serial:2,move:.ready)))
            case 4: precondition(state.duel.phase == .countdown)
            case 5:
                precondition(state.duel.phase == .live)
                guest.send(.input(Request(round:1,serial:3,move:.held)))
            case 6:
                precondition(state.duel.active)
                guest.send(.input(Request(round:1,serial:4,move:.fire(zone:.head))))
            case 7: precondition(state.event == .fire(.guest,.head))
            case 8: precondition(state.event == .fire(.host,.arm))
            case 9:
                precondition(state.duel[.guest].hp == 85 && state.duel[.host].hp == 50)
                precondition(state.duel == judge.duel)
                guest.stop()
                print("PASS: pairing, ready, countdown, simultaneous fire and matching HP")
            default: fatalError("Extra state")
            }
        }
        host.failed = { message in
            if step == 9 { print("PASS: disconnect"); exit(0) }
            fail(message)
        }
        host.host(room)
        guest.join(scanned)
        DispatchQueue.main.asyncAfter(deadline: .now() + 28) { fail("network timeout") }
        dispatchMain()
    }
}
