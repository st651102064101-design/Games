import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation

// Run the production Apple listener and referee with a deterministic clock for the TC27 test.
@main
struct AppleHost {
    static let host = RoomLink()
    static var referee = Referee()
    static var now = 0.0
    static var complete = false

    static func send(_ snapshot: Snapshot?) {
        guard let snapshot else { fatalError("Unexpected move") }
        host.send(.state(snapshot))
    }

    static func main() throws {
        let room = Room()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(room.code.utf8)
        filter.correctionLevel = "M"
        let qr = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let image = qr.composited(over: CIImage(color: .white).cropped(to: qr.extent.insetBy(dx: -40, dy: -40)))
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        try CIContext().writePNGRepresentation(of: image, to: path, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        host.failed = { _ in
            if complete { print("PASS Apple host received rematch and disconnect"); exit(0) }
            print("Connection dropped before round 2")
            exit(1)
        }
        host.connected = { send(referee.snapshot(now:now)) }
        host.interrupted = {
            _ = referee.apply(.pause,from:.host,now:now)
        }
        host.restored = {
            precondition(referee.duel.paused && !referee.duel.active)
            send(referee.snapshot(now:now))
        }
        host.received = { packet in
            if case let .position(point) = packet {
                precondition(point == RoomPoint(x:-12,y:8,z:53,range:288,yaw:22,north:-1))
                host.send(.position(RoomPoint(x:3,y:7,z:-16,range:290,yaw:-18,north:180)))
                print("PASS: Android and Swift exchanged local room coordinates")
                return
            }
            guard case let .input(request) = packet else { fatalError("Expected guest input") }
            now += 0.01
            if request.move == .held {
                if let state = referee.apply(.held,from:.host,now:now) { send(state) }
                if let state = referee.receive(request,now:now) { send(state) }
                return
            }
            send(referee.receive(request, now:now))
            switch request.move {
            case .equip:
                send(referee.apply(.ready,from:.host,now:now))
            case .ready:
                if referee.duel.round == 2 {
                    complete = referee.duel.phase == .countdown
                } else {
                    now += 5.1
                    send(referee.tick(now))
                }
            case .fire(let zone):
                if zone == .miss || !referee.duel.active {
                    if referee.duel[.guest].ammo == 0 {
                        now += 1
                        send(referee.tick(now))
                    }
                } else {
                    if zone == .head && referee.duel[.host].hp==500 { send(referee.apply(.fire(zone:.leg),from:.host,now:now)) }
                    now += 0.15
                    send(referee.tick(now))
                    if referee.duel.phase == .finished {
                        precondition(referee.duel.winner == .guest)
                        send(referee.apply(.ready,from:.host,now:now))
                    }
                }
            case .flat: precondition(!referee.duel.active)
            case .resume:
                precondition(!referee.duel.paused && !referee.duel.active)
                print("PASS: TC27 resumed original Apple room after interruption")
            case .verified, .tag, .held, .rescan, .reload, .pause, .searching, .visible, .locked: fatalError("unexpected request")
            }
        }
        host.host(room)
        DispatchQueue.main.asyncAfter(deadline: .now() + 48) { print("Host timed out"); exit(1) }
        dispatchMain()
    }
}
