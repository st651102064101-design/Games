import Foundation
import Network

@main
struct NetworkCheck {
    static let host = RoomLink()
    static let guest = RoomLink()
    static var judge = Referee()
    static var step = 0
    static var latency=[Double]()
    static var probeAt=0.0
    static func probe() {
        probeAt=GameClock.now
        guest.send(.input(Request(round:1,serial:100+latency.count,move:.held)))
    }
    static var lostAt = 0.0

    static func main() {
        let room = Room()
        let scanned = Room(code: room.code)!
        precondition(scanned == room && !scanned.androidOwner)
        let android = Room(code:"popback/android/3/" + room.key.base64EncodedString())!
        precondition(android.androidOwner && !android.drill && android.name == room.name)
        precondition(Room(code:android.code) == android)
        precondition(Room(code:"popback/android/3/x") == nil)
        precondition(Room(code:"popback/4/" + room.key.base64EncodedString()) == nil)
        precondition(Room(code: "https://example.com") == nil)
        let fail: (String) -> Void = { reason in print("FAIL:", reason); exit(1) }
        host.failed = fail
        guest.failed = fail
        host.connected = {
            print("Connected over Bonjour + TLS")
            host.send(.state(judge.apply(.equip(weapon:.compact), from: .host, now: 5)!))
        }
        host.received = { packet in
            guard case .input(let request) = packet else { fatalError("Invalid direction") }
            if request.serial>=100 {
                precondition(request.serial==100+latency.count)
                host.send(.state(judge.snapshot(now:11)))
                return
            }
            let t: Double = request.serial <= 2 ? 5 : (request.serial <= 4 ? 10.1 : 10.6 + Double(request.serial - 5) * 0.1)
            guard let state = judge.receive(request,now:t) else { fatalError("Invalid move") }
            host.send(.state(state))
            switch request.serial {
            case 1: host.send(.state(judge.apply(.ready,from:.host,now:t)!))
            case 2:
                host.send(.state(judge.tick(10)!))
                _ = judge.apply(.held,from:.host,now:10.01)
            case 3: precondition(state.duel.active)
            case 4:
                host.send(.state(judge.apply(.fire(zone:.arm),from:.host,now:t)!))
                host.send(.state(judge.tick(10.3)!))
            case 5:
                precondition(!state.duel.paused && !state.duel.active)
                precondition(judge.apply(.held,from:.host,now:10.65) == nil)
            case 6: precondition(state.duel.active)
            case 7:
                host.send(.state(judge.apply(.fire(zone:.torso),from:.host,now:t)!))
                host.send(.state(judge.tick(11.0)!))
            default: fatalError("Extra input")
            }
        }
        guest.received = { packet in
            guard case .state(let state) = packet else { fatalError("Expected state") }
            if step==15 {
                let ms=(GameClock.now-probeAt)*1000
                precondition(state.duel==judge.duel)
                latency.append(ms)
                if latency.count<100 { probe(); return }
                let p95=latency.sorted()[94]
                print("100 local input + snapshot round trips, P95 ms",p95)
                precondition(p95<150)
                guest.stop()
                return
            }
            step += 1
            precondition(state.revision == (step >= 10 ? step+1 : step))
            switch step {
            case 1:
                precondition(state.duel.scanning == nil)
                guest.send(.input(Request(round:1,serial:1,move:.equip(weapon:.compact))))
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
                precondition(state.duel[.guest].hp == 481 && state.duel[.host].hp == 436)
                precondition(state.duel == judge.duel)
                print("PASS: pairing, ready, countdown, simultaneous fire and matching HP")
                // Drop only this test socket. The listener and both room keys remain live.
                let peer = Mirror(reflecting:guest).children.first { $0.label == "peer" }!.value as! NWConnection
                lostAt=GameClock.now
                peer.cancel()
            case 10:
                let elapsed=GameClock.now-lostAt
                print("Reconnect ms",Int(elapsed*1000))
                precondition(elapsed<3)
                precondition(state.duel.paused && !state.duel.active)
                precondition(state.duel[.guest].hp == 481 && state.duel[.host].hp == 436)
                precondition(state.duel[.guest].ammo == 11 && state.duel[.host].ammo == 11)
                print("PASS: rejoined original room after socket loss with HP and ammo intact")
                guest.send(.input(Request(round:1,serial:5,move:.resume)))
            case 11:
                precondition(!state.duel.paused && !state.duel.active)
                guest.send(.input(Request(round:1,serial:6,move:.held)))
            case 12:
                precondition(state.duel.active)
                guest.send(.input(Request(round:1,serial:7,move:.fire(zone:.torso))))
            case 13: precondition(state.event == .fire(.guest,.torso))
            case 14: precondition(state.event == .fire(.host,.torso))
            case 15:
                precondition(state.duel[.guest].hp == 449 && state.duel[.host].hp == 404)
                precondition(state.duel[.guest].ammo == 10 && state.duel[.host].ammo == 10)
                precondition(state.duel == judge.duel)
                print("PASS: both first shots after resume land exactly once")
                probe()
            default: fatalError("Extra state")
            }
        }
        host.interrupted = { _ = judge.apply(.pause,from:.host,now:10.31) }
        host.restored = { host.send(.state(judge.snapshot(now:10.5))) }
        host.failed = { message in
            if step == 15 { print("PASS: disconnect"); exit(0) }
            fail(message)
        }
        host.host(room)
        guest.join(scanned)
        DispatchQueue.main.asyncAfter(deadline: .now() + 28) { fail("network timeout") }
        dispatchMain()
    }
}
