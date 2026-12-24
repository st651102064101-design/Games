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
        host.connected = { send(referee.apply(.ready, from: .host, now: now)) }
        host.received = { packet in
            guard case let .input(request) = packet else { fatalError("Expected guest input") }
            now += 0.7
            let update = referee.receive(request, now: now)
            send(update)
            switch request.move {
            case .ready:
                if referee.duel.round == 2 {
                    complete = referee.duel.phase == .countdown
                } else {
                    now += 3.1
                    send(referee.tick(now))
                }
            case .reload:
                now += 1
                send(referee.tick(now))
                send(referee.apply(.fire(locked: true), from: .host, now: now))
            case .counter:
                precondition(referee.duel[.host].hp == 4)
            case .fire(let locked):
                if !locked { return }
                now += 1.4
                send(referee.tick(now))
                if referee.duel.phase == .finished {
                    precondition(referee.duel.winner == .guest)
                    send(referee.apply(.ready, from: .host, now: now))
                }
            }
        }
        host.host(room)
        DispatchQueue.main.asyncAfter(deadline: .now() + 48) { print("Host timed out"); exit(1) }
        dispatchMain()
    }
}
