import Foundation

@main
struct Rules {
    static func dodgeDrill() {
        let room = Room(drill:true)
        precondition(room.code.hasPrefix("popback/drill/2/") && Room(code:room.code) == nil)
        var game = Referee(drill:true)
        @discardableResult func act(_ move: Move, _ side: Side, _ now: Double) -> Snapshot? {
            game.apply(move,from:side,now:now)
        }
        func raised(_ now: Double) {
            act(.held,.guest,now)
            act(.held,.host,now)
            precondition(game.duel.active)
        }
        let fire = Move.fire(zone:.torso)
        precondition(game.duel.scanning == .guest && act(.ready,.host,0) == nil)
        act(.verified,.guest,0.1)
        precondition(act(.ready,.guest,0.2) == nil)
        precondition(act(.ready,.host,1)?.duel.phase == .countdown)
        precondition(act(fire,.guest,5.9) == nil)
        _ = game.tick(6)
        precondition(act(fire,.guest,6.1) == nil)
        raised(6.2)
        act(.locked,.guest,6.21)
        precondition(act(fire,.guest,6.22) == nil)
        raised(6.61)
        precondition(act(fire,.host,6.62) == nil && act(.fire(zone:.miss),.guest,6.63) == nil)
        precondition(act(fire,.guest,6.64)?.event == .fire(.guest,.torso))
        precondition(game.tick(6.8)?.duel[.host].hp == 75 && act(fire,.guest,6.9) == nil)
        raised(8.0)
        precondition(act(fire,.guest,8.0) == nil)
        act(.locked,.guest,8.01)
        act(fire,.guest,8.02)
        act(.visible,.guest,8.03)
        _ = game.tick(8.2)
        precondition(game.duel[.host].hp == 75 && game.duel[.guest].ammo == 4)
        raised(9.2)
        act(.locked,.guest,9.2)
        act(fire,.guest,9.21)
        act(.pause,.host,9.22)
        precondition(game.duel.paused && !game.duel.active && act(.resume,.guest,9.3) == nil)
        precondition(act(fire,.guest,9.5) == nil && game.duel[.host].hp == 75)
        act(.resume,.host,10.0)
        precondition(!game.duel.paused && !game.duel.active)
        raised(10.1)
        act(.rescan,.host,10.2)
        precondition(game.duel.scanning == .guest && game.duel.paused)
        precondition(act(.resume,.host,10.3) == nil)
        act(.verified,.guest,10.4)
        act(.resume,.host,10.5)
        for time in [11.3,12.6] {
            raised(time)
            act(.locked,.guest,time)
            act(.fire(zone:.head),.guest,time)
            _ = game.tick(time+0.16)
        }
        precondition(game.duel.phase == .finished && game.duel[.host].hp == 0)
        precondition(act(.ready,.host,13)?.duel.round == 2 && game.duel[.host].hp == 100)
        print("PASS: opt-in drill, single enrollment, rate, dodge, pause, rescan and rematch")
    }

    static func main() throws {
        dodgeDrill()
        var clock = PracticeClock()
        clock.track(false, at: 4.2)
        clock.track(false, at: 7.0)
        precondition(clock.reading(9.4) == 4.2)
        clock.track(true, at: 10.2)
        precondition(abs(clock.reading(10.6) - 4.6) < 0.001)
        var waves = TrainingRound(start:0)
        var stamp = 0.0
        for (wave,count) in [2,3,8].enumerated() {
            precondition(waves.wave == wave+1)
            let targets = wave == 2 ? [1] : [0,1,2]
            for id in targets {
                for _ in 0..<count {
                    stamp += waves.ammo == 0 ? 1 : 0.05
                    _ = waves.tick(stamp)
                    precondition(waves.fire(at:id,now:stamp) == .fire(.host,.torso))
                }
            }
            if wave < 2 { precondition(waves.intermission) }
            stamp += 1.35
            _ = waves.tick(stamp)
        }
        precondition(waves.cleared && waves.score == 7 && waves.finished(stamp))
        print("PASS: two drone waves, boss and early victory")
        let peer = RoomPoint(x:0,y:0,z:0,range:300,yaw:0,north:185)
        var decoder = PacketBuffer()
        var data = try JSONEncoder().encode(Packet.position(peer))
        data.append(10)
        let position = try decoder.append(data)
        precondition(position == [.position(peer)])
        var space = RoomSpace()
        var scene = RoomPose(x:1,y:1,z:2,yaw:0,focal:0.75,north:5,front:3,torso:3)
        var s = Sight(zone:.torso,label:.zero,verified:true,capturedAt:1,shoulder:.init(x:0.5,y:0.4),span:0.1)
        space.receive(peer,at:1)
        let point = space.check(&s,scene,at:1)
        precondition(point?.range == 300 && point?.z == 0 && s.zone == .torso)
        scene.front = 1.4
        _ = space.check(&s,scene,at:1.1)
        precondition(s.zone == .miss)
        scene.front = nil
        s.zone = .head
        scene.yaw = .pi/2
        _ = space.check(&s,scene,at:1.2)
        precondition(s.zone == .miss)
        scene.yaw = 0
        scene.z = 1.25
        s.zone = .torso
        let moved = space.check(&s,scene,at:1.4)
        precondition(moved?.z == 75 && s.zone == .torso)
        scene.tracked = false
        let lost = space.check(&s,scene,at:1.41)
        precondition(lost == nil && s.zone == .miss)
        scene.tracked = true
        s.zone = .torso
        space.receive(RoomPoint(x:0,y:0,z:0,range:300,yaw:0,north:10),at:1.42)
        _ = space.check(&s,scene,at:1.43)
        precondition(s.zone == .miss)
        s.zone = .torso
        space.receive(RoomPoint(x:0,y:0,z:0,range:300,yaw:0,north:-1),at:1.44)
        _ = space.check(&s,scene,at:1.45)
        precondition(s.zone == .torso)
        print("PASS: room axes, motion, depth, tracking loss and optional compass")
        var practice = TrainingRound(start: 0)
        precondition(practice.tick(2) == nil && practice.attacking == 0)
        precondition(practice.approach(2.7) > 0.5)
        precondition(practice.fire(at:nil, now:2.2) == .fire(.host,.miss))
        precondition(practice.fire(at:0, now:2.21) == .fire(.host,.torso))
        precondition(practice.fire(at:0, now:2.22) == .fire(.host,.torso))
        precondition(practice.attacking == nil && practice.score == 1)
        for _ in 0..<3 { _ = practice.fire(at:nil,now:3.2) }
        precondition(practice.ammo == 0 && practice.refillAt != nil)
        precondition(practice.tick(3.9) == nil && practice.attacking == 1)
        precondition(practice.tick(5.1) == nil && practice.ammo == 6 && practice.impactAt != nil)
        for _ in 0..<2 { _ = practice.fire(at:1, now:5.2) }
        precondition(practice.tick(5.8) == .impact(.host) && practice.hp == 80 && practice.score == 2)
        _ = practice.tick(8)
        _ = practice.tick(9.2)
        precondition(practice.tick(10,dodged:true) == nil && practice.hp == 80)
        precondition(practice.finished(45) && practice.fire(at:1,now:45) == nil)
        print("PASS: drone flight, pre-launch destruction, live projectiles, dodge, reload and timeout")

        var game = Referee()
        func act(_ move: Move, _ side: Side, _ time: Double) -> Snapshot? {
            game.apply(move, from:side, now:time)
        }
        precondition(act(.ready,.host,0) == nil && act(.verified,.guest,0) == nil)
        precondition(act(.verified,.host,0)?.duel.scanning == .guest)
        precondition(act(.verified,.guest,0)?.duel.scanning == nil)
        precondition(act(.ready,.host,0)?.duel.phase == .lobby)
        precondition(act(.ready,.guest,0)?.duel.beginAt == 5)
        precondition(act(.fire(zone:.head),.host,4.99) == nil)
        precondition(game.tick(5)?.duel.phase == .live)
        let first = Request(round:1,serial:1,move:.fire(zone:.miss))
        let shot = game.receive(first, now:5.1)!
        precondition(game.receive(first,now:5.1) == nil)
        for _ in 0..<5 { precondition(act(.fire(zone:.miss),.guest,5.1) != nil) }
        precondition(game.duel[.guest].ammo == 0 && act(.fire(zone:.head),.guest,5.8) == nil)
        precondition(game.tick(6.01)?.duel[.guest].ammo == 6)
        precondition(act(.rescan,.guest,6.1)?.duel.scanning == .guest)
        precondition(act(.fire(zone:.head),.host,6.1) == nil)
        precondition(act(.verified,.guest,6.2)?.duel.scanning == nil)
        var paused = game
        _ = paused.apply(.reload,from:.guest,now:6.21)
        _ = paused.apply(.pause,from:.guest,now:6.22)
        precondition(paused.duel.paused && !paused.duel.active)
        precondition(paused.apply(.fire(zone:.torso),from:.host,now:9) == nil)
        precondition(paused.apply(.resume,from:.host,now:12)?.duel.paused == false)
        precondition(paused.duel.beginAt > 10 && !paused.duel.active)
        print("PASS: 5 second start and synchronized pause")
        var table = game
        _ = table.apply(.held,from:.host,now:6.21)
        precondition(table.apply(.fire(zone:.head),from:.host,now:6.22)?.event == .fire(.host,.miss))
        precondition(table.apply(.held,from:.guest,now:6.23)?.duel.active == true)
        _ = table.apply(.fire(zone:.head),from:.host,now:6.24)
        precondition(table.apply(.flat,from:.guest,now:6.25)?.duel.active == false)
        _ = table.tick(6.4)
        precondition(table.duel[.guest].hp == 100 && table.duel[.host].ammo == 4)
        _ = table.apply(.held,from:.guest,now:6.41)
        precondition(table.tick(6.75)?.duel.active == false)
        precondition(table.apply(.fire(zone:.torso),from:.guest,now:6.76)?.event == .fire(.guest,.miss))
        var grip = Grip()
        for at in [1.0,1.05,1.10] { grip.sample(x:1,y:0,z:0,at:at) }
        precondition(grip.held(1.12) && !grip.held(1.4))
        for z in [1.0,-1.0] {
            grip.sample(x:0,y:0,z:z,at:1.15)
            precondition(!grip.held(1.16))
        }
        print("PASS: both screens must be raised, dropped phone cancels in-flight hit, heartbeat timeout")
        _ = act(.held,.host,6.28)
        _ = act(.held,.guest,6.29)
        for zone: HitZone in [.arm,.leg,.torso] {
            precondition(act(.fire(zone:zone),.host,6.3)?.event == .fire(.host,zone))
        }
        precondition(game.tick(6.5)?.duel[.guest].hp == 48)
        _ = act(.held,.host,6.99)
        _ = act(.held,.guest,6.99)
        precondition(act(.fire(zone:.head),.guest,7) != nil)
        precondition(act(.fire(zone:.head),.host,7) != nil)
        precondition(act(.fire(zone:.head),.guest,7.1) != nil)
        precondition(game.tick(7.16)?.duel.phase == .live)
        precondition(act(.fire(zone:.arm),.guest,7.2) == nil)
        precondition(game.tick(7.25)?.duel.phase == .finished)
        precondition(game.duel.winner == nil && game.duel[.host].hp == 0 && game.duel[.guest].hp == 0)
        precondition(act(.ready,.guest,8)?.duel.phase == .finished)
        precondition(act(.ready,.host,8)?.duel.round == 2)
        precondition(game.tick(13)?.duel[.guest].hp == 100)
        precondition(game.receive(Request(round:1,serial:2,move:.reload),now:13) == nil)
        precondition(!game.duel.active)
        _ = act(.held,.host,13)
        _ = act(.held,.guest,13)
        for _ in 0..<2 { _ = act(.fire(zone:.head),.guest,13) }
        precondition(game.tick(13.2)?.duel.winner == .guest)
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

        let pose = Pose(left:.init(x:0.4,y:0.35),right:.init(x:0.6,y:0.35),nose:.init(x:0.5,y:0.22),
                        leftElbow:.init(x:0.32,y:0.46),leftHand:.init(x:0.28,y:0.57),
                        leftHip:.init(x:0.44,y:0.66),rightHip:.init(x:0.56,y:0.66),
                        leftKnee:.init(x:0.4,y:0.85),aspect:1.5)
        precondition(pose.hit() == .torso && pose.hit(.init(x:0.5,y:0.22)) == .head)
        precondition(pose.hit(.init(x:0.36,y:0.40)) == .arm && pose.hit(.init(x:0.42,y:0.76)) == .leg)
        precondition(pose.hit(.init(x:0.8,y:0.8)) == .miss)
        var partialPose = pose
        partialPose.leftHip = nil
        precondition(partialPose.hit() == .miss)
        partialPose = pose
        partialPose.nose = nil
        precondition(partialPose.hit() == .miss)
        var tracker = RivalTracker()
        let rival = Candidate(pose:pose,clothing:Clothing(shirt:[[1,0,0]]),onPerson:true)
        let stranger = Candidate(pose:pose,clothing:Clothing(shirt:[[0,0,1]]),onPerson:true)
        let uniform = Clothing(shirt:[[0,0,0],[1,1,1]],legs:[[0,0,1]])
        let grey = Clothing(shirt:[[0.5,0.5,0.5]],legs:[[0,0,1]])
        let otherLegs = Clothing(shirt:[[1,1,1],[0,0,0]],legs:[[1,0,0]])
        let match = Candidate(pose:pose,clothing:uniform,onPerson:true)
        var cover = RivalTracker()
        for t in [0.40,0.55,0.70,0.82] {
            precondition(!cover.sample([match],pairing:true,at:t).verified)
        }
        precondition(cover.sample([match],pairing:true,at:1).zone == .torso)
        let blocked = Candidate(pose:pose,clothing:uniform,onPerson:false)
        let behind = cover.sample([blocked],pairing:false,at:1.1)
        precondition(behind.verified && behind.damageZone(1.1) == .miss)
        for look in [grey, otherLegs] {
            let passer = Candidate(pose:pose,clothing:look,onPerson:true)
            for at in [1.2,1.3,1.4] {
                precondition(cover.sample([passer],pairing:false,at:at).zone == .miss)
            }
        }
        cover.resume(at:2)
        for t in [2.1,2.2,2.3] {
            precondition(cover.sample([match],pairing:false,at:t).fresh(t) == (t == 2.3))
        }
        let partialOutfit = Clothing(shirt:[[1,1,1],[0,0,0]])
        let cropped = Candidate(pose:pose,clothing:partialOutfit,onPerson:true)
        precondition(cover.sample([cropped],pairing:false,at:2.4).zone == .torso)
        precondition(!PersonMask.coversCenter(width:5,height:5) { x,y in (x == 2 && y == 2) ? 0 : 1 })
        precondition(!PersonMask.coversCenter(width:5,height:5) { x,y in (x == 2 && y == 2) ? 1 : 0 })
        precondition(PersonMask.coversCenter(width:5,height:5) { _,_ in 1 })
        print("PASS: foreground at reticle, same mean shirt, leg mismatch and cropped reacquisition")
        precondition(!tracker.sample([rival],pairing:false,at:0).verified)
        precondition(!tracker.sample([rival],pairing:true,at:0).verified)
        precondition(!tracker.sample([rival,stranger],pairing:true,at:0).verified)
        for t in [0.41,0.60,0.77] { precondition(!tracker.sample([rival],pairing:true,at:t).verified) }
        let enrolled = tracker.sample([rival],pairing:true,at:1)
        precondition(enrolled.damageZone(1.1) == .torso && enrolled.damageZone(1.3) == .miss)
        var gate = AimWarmup()
        gate.restart(at:1.01)
        gate.observe(enrolled,at:1.04)
        gate.observe(Sight(capturedAt:1.02),at:1.25)
        for time in [1.30,1.30,1.45] { gate.observe(Sight(capturedAt:time),at:time+0.05) }
        gate.activated()
        precondition(gate.waiting && gate.blocksFire)
        gate.observe(Sight(capturedAt:1.60),at:1.65)
        precondition(!gate.waiting && gate.blocksFire)
        gate.activated()
        precondition(!gate.blocksFire)
        gate.restart(at:3)
        precondition(gate.waiting && gate.blocksFire)
        print("PASS: resume requires new exposures and active room before firing")
        var shots = ShotQueue()
        shots.tap(.torso,at:1.05)
        precondition(shots.resolve(enrolled,active:true,now:1.06).isEmpty)
        precondition(shots.resolve(Sight(capturedAt:1.07),active:true,now:1.1) == [.miss])
        shots.tap(.torso,at:1.11)
        shots.tap(.head,at:1.12)
        let fresh = tracker.sample([rival],pairing:false,at:1.13)
        precondition(shots.resolve(fresh,active:true,now:1.14) == [.torso,.miss])
        shots.tap(.torso,at:1.15)
        precondition(shots.resolve(fresh,active:true,now:1.41) == [.miss])
        print("PASS: no inferred torso, reject stale aim and missing post-tap frame, preserve rapid shots")
        precondition(tracker.sample([stranger],pairing:false,at:1.2).damageZone(1.2) == .miss)
        precondition(tracker.sample([rival,stranger],pairing:false,at:1.3).damageZone(1.3) == .miss)
        for time in [4.0,4.1,4.2] { precondition(!tracker.sample([rival],pairing:false,at:time).fresh(time)) }
        tracker.resume(at:5)
        for time in [5.1,5.2,5.3] {
            precondition(tracker.sample([rival],pairing:false,at:time).fresh(time) == (time == 5.3))
        }
        precondition(enrolled.screenPoint(.init(width:800,height:400))?.x == 400)
        let offCenter = Sight(label:.init(x:0.6,y:0.5),aspect:2)
        let size = CGSize(width:800,height:400)
        precondition(offCenter.screenPoint(size)?.x == 480 && offCenter.screenPoint(size,zoom:1.5)?.x == 520)
        precondition(enrolled.screenPoint(size,zoom:1.5)?.x == 400)
        print("PASS: player tag, aim regions, bystanders, magazine, replay, framing, double KO and rematch")
    }
}
