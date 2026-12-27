import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import CoreVideo

// Run the Apple listener and referee with a deterministic clock for Android crossplay.
@main
struct AppleHost {
    static let host = RoomLink()
    static var referee = Referee()
    static var now = 0.0
    static var complete = false
    static var samples = [HitZone]()
    static let fixtureWeapon:Weapon = ProcessInfo.processInfo.environment["TEST_MINIGUN"]=="1" ? .mini:.pistol
    static var step = 0

    // Fixture mode keeps both camera files local. Only game events cross the
    // room connection. Use the same detector and pre/post tap gate as the app.
    static func classify(_ paths: [String]) -> [HitZone] {
        let context=CIContext()
        let detector=PersonDetector()
        let rect=CGRect(x:0,y:0,width:960,height:720)
        var buffer:CVPixelBuffer?
        let options=[kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary
        CVPixelBufferCreate(nil,960,720,kCVPixelFormatType_32BGRA,options,&buffer)
        let pixels=buffer!
        let background=CIImage(color:.black).cropped(to:rect)
        context.render(background,to:pixels)
        detector.prepare(pixels)
        return paths.enumerated().map { i,path in
            let image=CIImage(contentsOf:URL(fileURLWithPath:path))!
            let scale=rect.height/image.extent.height
            let scene=image.transformed(by:.init(translationX:-image.extent.midX,y:-image.extent.midY))
                .transformed(by:.init(scaleX:scale,y:scale))
                .transformed(by:.init(translationX:rect.midX,y:rect.midY))
            context.render(scene.composited(over:background),to:pixels)
            let time=10+Double(i)*0.4
            var queue=ShotQueue()
            queue.tap(detector.detect(pixels,captured:time),at:time+0.06)
            let after=detector.detect(pixels,captured:time+0.1)
            return queue.resolve(after,active:true,now:time+0.16).first!
        }
    }

    static func exchange(_ guest:HitZone) {
        let heavy=fixtureWeapon == .mini
        let health=heavy ? [500,481,462,462,443,443]:[500,475,450,450,425,425]
        let remaining=(heavy ? 98:16)-step
        let impacts=heavy ? [19,19,19]:[25,25,25]
        let expected:[HitZone]=[.miss,.torso,.torso,.miss,.torso,.miss]
        precondition(step<samples.count && referee.duel.active)
        let apple=samples[step]
        precondition(guest==expected[step] && apple==expected[step])
        send(referee.apply(.fire(zone:apple),from:.host,now:now))
        now+=0.16
        let result=referee.tick(now) ?? referee.snapshot(now:now)
        send(result)
        for side in [Side.host,.guest] {
            precondition(result.duel[side].hp==health[step])
            precondition(result.duel[side].weapon==fixtureWeapon)
            precondition(result.duel[side].ammo==remaining)
        }
        print("PASS photo",step+1,fixtureWeapon.title,"Apple",apple,"Android",guest,"HP",health[step],"ammo",remaining)
        step+=1
        if step==samples.count {
            precondition(result.duel[.host].hits == impacts && result.duel[.guest].hits == impacts)
            complete=true
        }
    }

    static func send(_ snapshot: Snapshot?) {
        guard let snapshot else { fatalError("Unexpected move") }
        host.send(.state(snapshot))
    }

    static func main() throws {
        if CommandLine.arguments.count==4 {
            let person=CommandLine.arguments[2], desk=CommandLine.arguments[3]
            samples=classify([desk,person,person,desk,person,desk])
        }
        let room = Room()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(room.code.utf8)
        filter.correctionLevel = "M"
        let qr = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let image = qr.composited(over: CIImage(color: .white).cropped(to: qr.extent.insetBy(dx: -40, dy: -40)))
        let path = URL(fileURLWithPath: CommandLine.arguments[1])
        try CIContext().writePNGRepresentation(of: image, to: path, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
        host.failed = { _ in
            if complete { print("PASS Apple host completed the round and disconnected"); exit(0) }
            print("Connection dropped before round 2")
            exit(1)
        }
        host.connected = {
            send(referee.snapshot(now:now))
            if !samples.isEmpty {
                if fixtureWeapon == .mini { send(referee.apply(.equip(weapon:.mini),from:.host,now:now)) }
                else { send(referee.apply(.ready,from:.host,now:now)) }
            }
        }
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
            // Virtual clock must respect the selected weapon cadence.
            if case .fire = request.move { now += Double(referee.duel[.guest].weapon.intervalMS)/1000 }
            else { now += 0.01 }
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
                if !samples.isEmpty {
                    exchange(zone)
                    return
                }
                if zone == .miss || !referee.duel.active {
                    if referee.duel[.guest].ammo == 0 {
                        now += referee.duel[.guest].weapon.reload + 0.01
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
                print("PASS: Android resumed original Apple room after interruption")
            case .verified, .tag, .held, .rescan, .reload, .pause, .searching, .visible, .locked: fatalError("unexpected request")
            }
        }
        host.host(room)
        let reconnects = Int(ProcessInfo.processInfo.environment["RECONNECTS"] ?? "1") ?? 1
        DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(48+3*min(100,max(0,reconnects-1)))) { print("Host timed out"); exit(1) }
        dispatchMain()
    }
}
