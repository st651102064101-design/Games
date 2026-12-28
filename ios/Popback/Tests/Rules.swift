import Foundation

@main
struct Rules {
    static func interruptedCountdown() {
        var judge=Referee()
        for side:Side in [.host,.guest] { _=judge.apply(.ready,from:side,now:0) }
        precondition(!judge.interrupt(now:4.9).resume)
        precondition(judge.duel.phase == .countdown)
        let loss=judge.interrupt(now:7)
        precondition(loss.resume && loss.state?.duel.paused == true)
        let resumed=judge.apply(.resume,from:.host,now:9)!
        precondition(resumed.duel.phase == .live && !resumed.duel.paused && !resumed.duel.active)
        precondition(resumed.duel.beginAt==7)
        _=judge.apply(.pause,from:.guest,now:10)
        precondition(!judge.interrupt(now:11).resume && judge.duel.paused)
        print("PASS: delayed countdown reconnect resumes only a network pause")
    }
    static func delayedHost() {
        func room() -> Referee {
            var room = Referee()
            for side:Side in [.host,.guest] { _ = room.apply(.ready,from:side,now:0) }
            _ = room.tick(5)
            for side:Side in [.host,.guest] { _ = room.apply(.held,from:side,now:5) }
            return room
        }
        let shot = Move.fire(zone:.torso)
        // A delayed frame may refresh only its own side. No heartbeat from
        // the shooter can enable damage against a flat or absent peer.
        for raised in [false,true] {
            var duel = room()
            _ = duel.apply(raised ? .held : .flat,from:.host,now:5.65)
            _ = duel.receive(Request(round:1,serial:1,move:.held),now:5.66)
            let action = Request(round:1,serial:2,move:shot)
            _ = duel.receive(action,now:5.67)
            _ = duel.receive(action,now:5.68)
            _ = duel.tick(6)
            precondition(duel.duel[.host].hp == (raised ? 475:500))
            precondition(duel.duel[.guest].ammo == 16)
        }
        for sender:Side in [.host,.guest] {
            for mode in 0...3 {
                var r=room()
                _=r.apply(.held,from:sender,now:5.4)
                _=r.cameraFire(shot,from:sender,now:5.52)
                if mode==1 { _=r.apply(.flat,from:sender.other,now:5.53) }
                if mode==2 { _=r.apply(.pause,from:sender,now:5.53) }
                _=r.apply(.held,from:sender.other,now:mode==3 ? 5.7:5.56)
                _=r.tick(6)
                precondition(r.duel[sender.other].hp == (mode==0 ? 475:500))
                precondition(r.duel[sender].ammo == (mode==0 || mode==3 ? 16:17))
            }
        }
        print("PASS short receiver heartbeat gap, flat, pause and expiry on both seats")
        var delayed = room()
        _ = delayed.apply(shot,from:.guest,now:5.01)
        _ = delayed.apply(shot,from:.host,now:5.09)
        _ = delayed.tick(5.18)
        precondition(delayed.duel[.host].hp==475 && delayed.duel[.guest].hp==500)
        _ = delayed.tick(6.72) // Rendering stalled after the first impact.
        precondition(!delayed.duel.active && delayed.duel[.guest].hp==475)
        for side:Side in [.host,.guest] { _ = delayed.apply(.held,from:side,now:6.80) }
        _ = delayed.tick(6.94)
        for side:Side in [.host,.guest] {
            precondition(delayed.duel[side].hits==[25] && delayed.duel[side].ammo==16)
        }
        var late = room()
        _ = late.apply(shot,from:.host,now:5.05)
        _ = late.apply(shot,from:.host,now:5.43)
        _ = late.apply(.held,from:.guest,now:5.8)
        _ = late.apply(.held,from:.host,now:5.8)
        _ = late.tick(6)
        precondition(late.duel[.guest].hits==[25,25] && late.duel[.host].ammo==15)
        for (flatAt,hp) in [(5.08,500),(5.30,475)] {
            var flat = room()
            _ = flat.apply(shot,from:.host,now:5.01)
            _ = flat.apply(.flat,from:.guest,now:flatAt)
            _ = flat.tick(6)
            precondition(flat.duel[.guest].hp==hp && !flat.duel.active)
        }
        var squad = Squad(count:3)
        for s in 1...2 { squad.connect(s,true,at:0) }
        for s in 0...2 { _ = squad.apply(.ready,from:s,at:0) }
        for s in 0...2 { _ = squad.apply(.held,from:s,at:5) }
        for at in [5.1,5.41] { _ = squad.apply(.tag(zone:.torso,target:1),from:0,at:at) }
        _ = squad.tick(6)
        let frames=squad.frames(6)
        precondition(frames[1].duel[.guest].hp==450 && frames[0].duel[.guest].hits==[25,25])
        print("PASS: late host frame preserves both timely hits exactly once, keeps confirmed flights through sensor gaps and cancels flat shots in duels and teams")
    }

    static func dodgeDrill() {
        let room = Room(drill:true)
        precondition(room.code.hasPrefix("popback/drill/3/") && Room(code:room.code) == room)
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
        precondition(game.duel.scanning == nil)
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
        precondition(game.tick(6.8)?.duel[.host].hp == 475 && act(fire,.guest,6.9) == nil)
        raised(8.0)
        precondition(act(fire,.guest,8.0) == nil)
        act(.locked,.guest,8.01)
        act(fire,.guest,8.02)
        act(.visible,.guest,8.03)
        _ = game.tick(8.2)
        precondition(game.duel[.host].hp == 475 && game.duel[.guest].ammo == 15)
        raised(9.2)
        act(.locked,.guest,9.2)
        act(fire,.guest,9.21)
        act(.pause,.host,9.22)
        precondition(game.duel.paused && !game.duel.active && act(.resume,.guest,9.3) == nil)
        precondition(act(fire,.guest,9.5) == nil && game.duel[.host].hp == 475)
        act(.resume,.host,10.0)
        precondition(!game.duel.paused && !game.duel.active)
        raised(10.1)
        for index in 0..<10 {
            let time=11.3+Double(index)*1.3
            raised(time)
            act(.locked,.guest,time)
            act(.fire(zone:.head),.guest,time)
            _ = game.tick(time+0.16)
        }
        precondition(game.duel.phase == .finished && game.duel[.host].hp == 0)
        precondition(act(.ready,.host,25)?.duel.round == 2 && game.duel[.host].hp == 500)
        print("PASS: opt-in drill, free aim, rate, dodge, pause and rematch")
    }

    static func tiltGesture() {
        for z:Double in [-1,1] {
            var detector=TiltPause()
            func check(_ t:Double,_ vertical:Double,_ live:Bool=true) -> Bool {
                detector.sample(x:sqrt(1-vertical*vertical),y:0,z:vertical,at:t,live:live)
            }
            for i in 0...15 { precondition(!check(Double(i)/20,z)) } // starts flat
            precondition(!check(0.8,0))
            for i in 17...35 { precondition(!check(Double(i)/20,0.88*z)) } // aim down
            for i in 36...40 { precondition(!check(Double(i)/20,z)) }
            precondition(!check(2.1,0)) // brief dip
            for i in 43...48 { precondition(!check(Double(i)/20,z)) }
            precondition(!check(2.51,z,false)) // countdown or paused
            for i in 52...66 { precondition(!check(Double(i)/20,z)) }
            precondition(!check(3.35,0))
            for i in 68...73 { precondition(!check(Double(i)/20,z)) }
            precondition(!check(4.1,z)) // stale motion
            precondition(!check(4.2,0))
            for i in 43...47 { precondition(!check(Double(i)/10,z)) }
            precondition(check(4.8,z))
            for i in 49...61 { precondition(!check(Double(i)/10,z)) } // stays down
        }
        print("PASS: pause on sustained tilt in both directions")
    }

    static func playControls() {
        for z:Double in [-1,1] {
            var tilt=TiltPause()
            func raise(_ time:Double,enabled:Bool=true) -> Bool {
                tilt.lift(x:1,y:0,z:0,at:time,paused:true,enabled:enabled)
            }
            func lower(_ start:Double) {
                precondition(!tilt.sample(x:1,y:0,z:0,at:start,live:true))
                for i in 1...6 {
                    let paused=tilt.sample(x:0,y:0,z:z,at:start+Double(i)/10,live:true)
                    precondition(paused == (i==6))
                }
            }
            precondition(!raise(0) && !raise(0.05)) // clock or other player's pause
            lower(1)
            precondition(!raise(1.65) && !raise(1.65)) // duplicate
            precondition(!raise(2.1) && raise(2.15) && !raise(2.2))
            lower(3)
            precondition(!raise(3.7,enabled:false) && !raise(3.8) && !raise(3.9))
        }
        print("PASS: raising the phone resumes a local tilt, never a manual or interrupted pause")
        let eye=SIMD3<Float>(1,2,3)
        precondition(DroneOrigin.position(eye:eye,forward:SIMD3(0,-1,0))==nil)
        precondition(DroneOrigin.position(eye:eye,forward:SIMD3(0,0,-1))==eye)
        precondition(DroneOrigin.position(eye:eye,forward:SIMD3(1,0,0))==eye)
        print("PASS: spawn centred on the starting position without a floor plane")
        let amounts = [17,9,8,6,5,3,2,1,0]
        precondition(amounts.map(Weapon.pistol.ammoBand)==[3,3,2,2,1,1,0,0,0])
        precondition([30,15,9,4,0].map(Weapon.m16.ammoBand)==[3,2,1,0,0])
        precondition(Weapon.shotgun.ammoBand(1)==0 && Weapon.compact.ammoBand(7)==3)
        print("PASS: ammo colours scale with magazine capacity")
        let size=CGSize(width:720,height:360)
        var bank = WeaponBankAngle()
        for i in 0..<14 { bank.sample(right:0.5,up:0.866,at:Double(i)*0.05) }
        precondition(bank.roll(at:0.65) < -0.35)
        for i in 14..<28 { bank.sample(right:-0.5,up:0.866,at:Double(i)*0.05) }
        precondition(bank.roll(at:1.35) > 0.35)
        for i in 28..<42 { bank.sample(right:0.04,up:0.1,at:Double(i)*0.05) }
        precondition(abs(bank.roll(at:2.05)) < 0.01 && bank.roll(at:3) == 0)
        var landscapeLeft = WeaponBankAngle(), landscapeRight = WeaponBankAngle()
        for i in 0..<14 {
            let time = Double(i)*0.05
            landscapeLeft.sample(landscapeX:0.866,y:0.5,at:time)
            landscapeRight.sample(landscapeX:-0.866,y:-0.5,at:time)
        }
        precondition(landscapeLeft.roll(at:0.65) < -0.35)
        precondition(landscapeLeft.roll(at:0.65) == landscapeRight.roll(at:0.65))
        let hud=ControlLayout()
        for key in ControlLayout.Key.allCases {
            let home=hud.center(key,in:size)
            precondition(home.y == (key == .reload ? 173 : 252))
            let moved=hud.center(key,in:size,drag:CGSize(width:-900,height:-500))
            precondition(moved.x==key.radius+6 && moved.y==key.radius+61)
            precondition(hud.center(key,in:size)==home)
            precondition(hud.center(key,in:CGSize(width:1440,height:720)).y == (key == .reload ? 486 : 565))
        }
        print("PASS: transient thumb controls, header limits and resizing")
    }

    static func weaponTracks() {
        precondition(Weapon.allCases.count==40 && Set(Weapon.allCases.map(\.group)).count==8)
        for gun in Weapon.allCases {
            var motion=WeaponMotion(gun)
            precondition(gun.ammoBand(gun.capacity)==3 && gun.ammoBand(0)==0)
            precondition(abs(motion.length(.reload)-gun.reload)<0.0001)
            for clip in WeaponMotion.Clip.allCases {
                let span=motion.length(clip)
                precondition(span>0)
                for index in 0...60 {
                    motion.sample(clip,at:span*Double(index)/60)
                    precondition(motion.values.allSatisfy { $0.isFinite && abs($0)<7 })
                }
                precondition(motion.values.allSatisfy { abs($0)<0.00001 })
            }
            motion.sample(.fire,at:0.04)
            if !gun.lob { precondition(motion.values[16]>0 && motion.values[3]>0) }
            if gun.action=="bolt" {
                motion.sample(.fire,at:0.47)
                precondition(motion.values[15]>0.14 && motion.values[20]>0.55)
            }
            if gun == .shotgun {
                motion.sample(.fire,at:0.31)
                precondition(motion.values[17]>0.19 && motion.values[8]==motion.values[17])
            }
            motion.sample(.reload,at:gun.reload*0.45)
            if gun == .coach { precondition(motion.values[18] < -0.52) }
            if gun.action=="wheel" { precondition(motion.values[19]>0.5 && motion.values[12] < -0.1) }
            for frame in 0...40 {
                motion.update(now:Double(frame)/60,walking:true,aimed:frame>=20,
                              paused:false,reduced:false,shot:false,reload:false)
            }
            precondition(motion.sight==1 && motion.values.allSatisfy { $0==0 })
            motion.update(now:0.7,walking:false,aimed:true,paused:false,reduced:false,shot:true,reload:false)
            motion.update(now:0.74,walking:false,aimed:true,paused:false,reduced:false,shot:false,reload:false)
            precondition(motion.spin>0 && motion.values[3]>0)
            let age=motion.shotAge
            motion.update(now:1,walking:false,aimed:false,paused:true,reduced:false,shot:false,reload:false)
            precondition(age==motion.shotAge && motion.values.allSatisfy { $0==0 })
        }
        print("PASS: motion library, grip contacts, bolt, wheel, slide, pause, aligned sights and full magazines")
    }

    static func rotary() {
        let weapon=Weapon.mini
        precondition(weapon.rawValue==33 && weapon.capacity==99 && weapon.rigged)
        precondition(weapon.intervalMS==55 && weapon.damage(.torso)==19 && weapon.damage(.miss)==0)
        var drive=RotaryMotion()
        var player=Player(weapon:weapon,ammo:weapon.capacity)
        var t=0.0, transitions=[RotaryMotion.Clip]()
        func step(_ delta:Double=0.055,walking:Bool=false,aimed:Bool=false,paused:Bool=false,
                  reduced:Bool=false,shot:Bool=false,load:Bool=false,inspect:Int=0,sprint:Bool=false) {
            t+=delta
            if drive.advance(now:t,walking:walking,aimed:aimed,paused:paused,reduced:reduced,
                             shot:shot,reload:load,inspect:inspect,sprint:sprint) { transitions.append(drive.clip) }
            precondition((0...1).contains(drive.phase) && (0...1).contains(drive.blend))
            precondition((0...1).contains(drive.aim) && (0..<(2*Double.pi)).contains(drive.spin))
        }
        step()
        for _ in 0..<20 { step() }
        step(walking:true)
        step(walking:true,sprint:true)
        step()
        precondition(transitions == [.equip,.idle,.walk,.sprint,.idle])
        step(inspect:1)
        precondition(drive.clip == .inspect)
        for _ in 0..<5 { step(aimed:true,inspect:1) }
        precondition(drive.clip == .idle && drive.aim == 1)
        transitions=[]
        for count in (1...99).reversed() {
            precondition(player.shoot(t+0.055) && player.ammo == count-1)
            step(shot:true,load:count==1,inspect:1)
        }
        precondition(transitions == [.spinUp,.fire])
        precondition(!player.shoot(t+0.15))
        for _ in 0..<70 { step(inspect:1) }
        precondition(drive.clip == .reload && drive.phase>0.96 && !player.shoot(t))
        step(inspect:1)
        player.advance(t)
        precondition(drive.clip == .idle && player.ammo==99)
        step(shot:true,inspect:1)
        step(0.15,inspect:1)
        precondition(drive.clip == .brake)
        let spin=drive.spin
        step(shot:true,inspect:1)
        precondition(drive.clip == .spinUp && spin != drive.spin)
        step(paused:true,inspect:1)
        precondition(drive.clip == .idle && drive.spin==0)
        step(reduced:true,shot:true,inspect:1)
        precondition(drive.clip == .idle && drive.spin==0)
        step(load:true,inspect:1)
        precondition(drive.clip == .reload)
        print("PASS: M134 burst, 99 shots, inspection, movement, aim, coast, pause and full reload")
    }

    static func heldFire() {
        var press = TriggerPress()
        for gun in Weapon.allCases {
            press.begin(at:1,intervalMS:gun.intervalMS)
            precondition(press.end(at:1.09) && !press.end(at:1.12))
            press.begin(at:2,intervalMS:gun.intervalMS)
            precondition(!press.tick(at:2.049))
            if gun.intervalMS > 0 {
                let gap = Double(gun.intervalMS)/1000
                precondition(press.tick(at:2.0501))
                precondition(!press.tick(at:2.049+gap))
                precondition(press.tick(at:2.0501+gap))
                precondition(!press.end(at:2.051+gap))
                press.begin(at:4,intervalMS:gun.intervalMS)
                precondition(press.tick(at:8) && !press.tick(at:8.001))
            } else { precondition(!press.tick(at:3)) }
            press.cancel()
            precondition(!press.tick(at:10) && !press.end(at:10))
        }
        precondition(Weapon.smg.intervalMS < Weapon.pistol.intervalMS &&
                     Weapon.pistol.intervalMS < Weapon.shotgun.intervalMS)
        // A late frame must not permanently move the next M16 beat. The
        // following tick is still at least 85% of an interval from the last.
        let gap = Double(Weapon.m16.intervalMS)/1000
        let first = 10.0501
        press.begin(at:10,intervalMS:Weapon.m16.intervalMS)
        precondition(press.tick(at:first))
        precondition(press.tick(at:first+1.12*gap))
        precondition(!press.tick(at:first+1.94*gap))
        precondition(press.tick(at:first+2*gap))
        precondition(press.tick(at:first+8.6*gap))
        precondition(!press.tick(at:first+9*gap))
        precondition(!press.end(at:first+9.1*gap) && !press.tick(at:first+12*gap))
        print("PASS: phase after a late frame, no backlog after a stall or lift")
        print("PASS: tap once, held cadence by weapon, no extra shot after drag, cancel or stalls")
    }

    static func supplies() throws {
        var room=Referee()
        for s:Side in [.host,.guest] { _=room.apply(.ready,from:s,now:0) }
        let choices=room.duel[.host].supplyChoices
        precondition(choices.count == 3 && Set(choices).count == 3 && !choices.contains(.pistol))
        let drop=choices.first { $0.capacity > 1 } ?? choices[0]
        let rejected=Weapon.allCases.first { $0 != .pistol && !choices.contains($0) }!
        _=room.tick(5)
        for s:Side in [.host,.guest] { _=room.apply(.held,from:s,now:12.9) }
        _=room.apply(.fire(zone:.miss),from:.host,now:12.91)
        _=room.apply(.equip(weapon:drop),from:.host,now:12.95)
        precondition(room.duel[.host].weapon == .pistol)
        _=room.apply(.equip(weapon:rejected),from:.host,now:13)
        precondition(room.duel[.host].weapon == .pistol)
        let pickup=room.apply(.equip(weapon:drop),from:.host,now:13.01)!
        let data=try JSONEncoder().encode(pickup)
        let copy=try JSONDecoder().decode(Snapshot.self,from:data)
        precondition(copy.duel[.host].reserveAmmo==16 && copy.duel[.host].ammo==drop.capacity)
        if drop.capacity > 1 { _=room.apply(.fire(zone:.miss),from:.host,now:13.02) }
        _=room.apply(.equip(weapon:.pistol),from:.host,now:13.03)
        precondition(room.duel[.host].ammo==16 && room.duel[.host].reserveAmmo==max(1,drop.capacity-1))
        _=room.apply(.reload,from:.host,now:13.04)
        _=room.apply(.equip(weapon:drop),from:.host,now:13.05)
        precondition(room.duel[.host].weapon == .pistol)
        var solo=TrainingRound(start:0,weapon:.mgl)
        precondition(solo.exchange(solo.loadout.supplyChoices[0],at:8))
        precondition(solo.exchange(.mgl,at:9))
        print("PASS supply, reserve persistence, reload and rejected swaps")
    }
    static func sustainedFire() {
        // Simulated game time only. Exercise repeated empty magazines, restarts
        // and both seats without requiring an hour of real camera capture.
        var room=Referee()
        let weapon=Weapon.mini
        for side:Side in [.host,.guest] { _=room.apply(.equip(weapon:weapon),from:side,now:0) }
        for round in 0..<20 {
            let base=Double(round)*186
            for side:Side in [.host,.guest] { _=room.apply(.ready,from:side,now:base) }
            for cycle in 0..<18 {
                let t=base+5+Double(cycle)*10
                for n in 0..<99 {
                    let at=t+Double(n)*0.055
                    for side:Side in [.host,.guest] { _=room.apply(.held,from:side,now:at) }
                    for side:Side in [.host,.guest] {
                        precondition(room.apply(.fire(zone:.miss),from:side,now:at)?.event == .fire(side,.miss))
                        precondition(room.duel[side].ammo==98-n)
                    }
                }
                _=room.tick(t+9)
                precondition(room.duel[.host].ammo==0 && room.duel[.guest].ammo==0)
                _=room.tick(t+9.5)
                for side:Side in [.host,.guest] {
                    precondition(room.duel[side].ammo==99 && room.duel[side].hp==500)
                }
            }
            _=room.tick(base+185)
            precondition(room.duel.phase == .finished && room.duel.round==round+1)
        }
        print("PASS 60 simulated minutes, 720 M134 magazines, auto-refill on both seats")
    }
    static func regression() {
        for gun in Weapon.allCases {
            var r=Referee()
            _=r.apply(.equip(weapon:gun),from:.host,now:0)
            for side:Side in [.host,.guest] { _=r.apply(.ready,from:side,now:0) }
            for side:Side in [.host,.guest] { _=r.apply(.held,from:side,now:5) }
            precondition(r.apply(.fire(zone:.torso),from:.host,now:5.01)?.event == .fire(.host,.torso))
            precondition(r.apply(.fire(zone:.torso),from:.host,now:5.011) == nil)
            _=r.tick(5.9)
            precondition(r.duel[.guest].hp == 500-gun.damage(.torso) && !r.duel.active)
        }
        var history=TargetHistory()
        let p=CGPoint(x:0.5,y:0.4)
        for i in 0..<1000 {
            let t=Double(i)*0.5
            var a=Sight(zone:.torso,label:p,aspect:1.6,verified:true,capturedAt:t,shoulder:p,span:0.22,shirt:.init(repeating:0.06))
            precondition(history.filter(a,team:false,now:t).zone == .torso)
            a.shirt = .init(repeating:0.94)
            a.capturedAt=t+0.1
            precondition(history.filter(a,team:false,now:t+0.1).zone == .miss)
            a.multiple=true
            a.capturedAt=t+0.2
            precondition(history.filter(a,team:false,now:t+0.2).crowded)
        }
        print("PASS: all weapon cooldowns, sensor gaps and 1000 synthetic target changes")
    }
    static func coverTests() {
        for span:CGFloat in [0.08,0.16,0.32] {
            let shoulder=CGPoint(x:0.5,y:0.5-span*1.6*0.18)
            func reference(_ left: Double?, _ middle: Double?, _ right: Double?) -> Double? {
                RoomSpace.chestDepth(shoulder:shoulder,span:span,aspect:1.6) { x,_ in
                    x<0.49 ? left : x>0.51 ? right : middle
                }
            }
            precondition(RoomSpace.blocked(front:0.5,torso:reference(2,0.5,2.1)))
            precondition(!RoomSpace.blocked(front:2,torso:reference(2,2,2.1)))
            precondition(reference(3,0.5,0.5)==0.5 && reference(nil,0.5,2)==0.5)
            precondition(reference(2,nil,2)==2)
        }
        print("PASS: chest cover, clear chest and inconsistent side depths")
        precondition(CoverDepth.triangle(0.51,0.5,0.49))
        precondition(!CoverDepth.triangle(0.51,0.5,3))
        precondition(!CoverDepth.triangle(0,0.5,0.5))
        for fps in [15,30,60,120] {
            for z:Float in [0,0.5,3] {
                var round = TrainingRound(start:0)
                var stopped = false
                var previous:Float = 2
                for i in 0...4*fps {
                    let now = Double(i)/Double(fps)
                    if let due = round.impactAt {
                        let next = Float(max(0,(due-now)*2/TrainingRound.flight))
                        stopped = stopped || CoverDepth.crossed(z,from:previous,to:next)
                        previous = next
                    }
                    _ = round.tick(now,dodged:stopped)
                }
                precondition(round.hp == (z == 0.5 ? 500 : 480))
            }
        }
        precondition(!CoverDepth.crossed(0.5,from:1,to:0.8))
        precondition(!CoverDepth.crossed(0,from:0.6,to:0.4))
        print("PASS: cover edges, missing depth, retreating cover and incoming hits at 15-120 Hz")
    }

    static func sharedBodyAssociation() {
        let first = SharedBodyAssociation.Alignment(origin:SIMD3(0,0,0),reference:SIMD3(0,0,-1))!
        let second = SharedBodyAssociation.Alignment(origin:SIMD3(4,0,7),reference:SIMD3(5,0,7))!
        precondition(first.position(SIMD3(1,1,-2)) == second.position(SIMD3(6,1,8)))
        precondition(SharedBodyAssociation.Alignment(origin:.zero,reference:SIMD3(0,0,0.1)) == nil)
        let body = SIMD3<Double>(1,1.45,2)
        func seat(_ id: Int,_ x: Double,_ z: Double,age: Double = 0.1,aligned: Bool = true) -> SharedBodyAssociation.Seat {
            .init(id:id,position:SIMD3(x,1,z),age:age,aligned:aligned)
        }
        let far = seat(3,2,3)
        precondition(SharedBodyAssociation.identify(body:body,uncertainty:0.1,seats:[seat(1,1.12,2),seat(2,0,2),far]) == 1)
        // IDs belong to devices, so exchanging their locations exchanges the result.
        precondition(SharedBodyAssociation.identify(body:body,uncertainty:0.1,seats:[seat(2,1.12,2),seat(1,0,2),far]) == 2)
        precondition(SharedBodyAssociation.identify(body:body,uncertainty:0.1,seats:[seat(1,1.12,2),seat(2,1.2,2),far]) == nil)
        precondition(SharedBodyAssociation.identify(body:body,uncertainty:0.1,seats:[seat(1,1.12,2),seat(2,0,2,age:0.5),far]) == nil)
        precondition(SharedBodyAssociation.identify(body:body,uncertainty:0.1,seats:[seat(1,1.12,2),seat(2,0,2,aligned:false),far]) == nil)
        print("PASS: shared room body association, device swap, ambiguous and stale positions")
    }

    static func main() throws {
        sharedBodyAssociation()
        // One hour of simulated play at 30 updates per second.
        for n in 0..<20 {
            let start = Double(n)*45
            var round = TrainingRound(start:start,weapon:.mini)
            var shots = 0
            for f in 0..<Int(TrainingRound.length*30) {
                let now = start + Double(f)/30
                _ = round.tick(now,dodged:true)
                if round.fire(at:nil,now:now) != nil { shots += 1 }
                precondition((0...Weapon.mini.capacity).contains(round.ammo))
            }
            precondition(shots > Weapon.mini.capacity && round.finished(start+TrainingRound.length) && round.hp > 0)
        }
        print("PASS: simulated hour, 80 rounds and automatic reloads")
        coverTests()
        interruptedCountdown()
        regression()
        sustainedFire()
        try supplies()
        delayedHost()
        heldFire()
        weaponTracks()
        rotary()
        tiltGesture()
        playControls()
        var gait=Gait()
        for i in 0...40 {
            let t=Double(i)*0.05
            gait.sample(x:i==6 || i==16 ? -1.12:-1,y:0,z:0,at:t,live:true)
            precondition(gait.moving(t) == (i>=16 && i<=32))
        }
        gait.sample(x:1.1,y:0,z:0,at:2.05,live:true)
        gait.sample(x:1,y:0,z:0,at:2.15,live:true)
        gait.sample(x:1.1,y:0,z:0,at:2.35,live:true)
        precondition(gait.moving(2.36) && !gait.moving(2.7))
        gait.sample(x:0,y:0,z:-1,at:2.4,live:true)
        precondition(!gait.moving(2.4))
        print("PASS: walking requires repeated peaks, stops on rest, stale samples and tilt")
        dodgeDrill()
        var team=Squad(count:4)
        precondition(!team.apply(.ready,from:0,at:0))
        for seat in 1...3 { team.connect(seat,true,at:0) }
        precondition(team.apply(.equip(weapon:.compact),from:0,at:0))
        for seat in 0...3 { precondition(team.apply(.ready,from:seat,at:0)) }
        team.connect(2,false,at:2)
        team.connect(2,true,at:3)
        precondition(team.frames(3)[0].duel.beginAt==8)
        _ = team.tick(8)
        for seat in 0...3 { _ = team.apply(.held,from:seat,at:8) }
        precondition(team.apply(.tag(zone:.head,target:2),from:0,at:8))
        precondition(team.apply(.tag(zone:.torso,target:3),from:0,at:8.27))
        _ = team.tick(8.45)
        let state=team.frames(8.45)
        precondition(state[2].duel[.guest].hp==500 && state[3].duel[.guest].hp==468)
        precondition(state[0].duel[.host].ammo==10 && state[0].duel[.guest].hits==[32])
        team.connect(1,false,at:8.47)
        team.connect(1,true,at:9)
        precondition(team.apply(.resume,from:1,at:9))
        precondition(!team.frames(9)[0].duel.active)
        _ = team.tick(190)
        precondition(team.frames(190)[2].duel.winner == .guest)
        print("PASS: lobby, countdown reconnect, friendly fire, targeted damage, resume and timed result")
        var clock = PracticeClock()
        clock.track(false, at: 4.2)
        clock.track(false, at: 7.0)
        precondition(clock.reading(9.4) == 4.2)
        clock.track(true, at: 10.2)
        precondition(abs(clock.reading(10.6) - 4.6) < 0.001)
        precondition(ShotDirection.pan(-90) < -0.9 && ShotDirection.pan(90) > 0.9)
        precondition(ShotDirection.gain(180) < ShotDirection.gain(0))
        precondition(ShotDirection.pan(nil) == 0)
        var waves = TrainingRound(start:0)
        var stamp = 0.0
        for (level,expected) in [3,4,5,6,1].enumerated() {
            precondition(waves.wave == level+1)
            let targets = waves.health.indices.filter { waves.health[$0] > 0 }
            precondition(targets.count == expected)
            if !waves.boss {
                let offsets = targets.map { waves.offset($0,elapsed:0,approach:0) }
                precondition(offsets.contains { $0.z > 0 } && offsets.contains { $0.z < 0 })
                precondition(offsets.contains { $0.x > 0 } && offsets.contains { $0.x < 0 })
            }
            for id in targets {
                while waves.health[id] > 0 {
                    stamp += waves.ammo == 0 ? Weapon.pistol.reload + 0.01 : 0.05
                    _ = waves.tick(stamp,dodged:true)
                    precondition(waves.fire(at:id,now:stamp) == .fire(.host,.torso))
                }
            }
            if !waves.boss {
                precondition(waves.intermission)
                stamp += 1.35
                _ = waves.tick(stamp,dodged:true)
                stamp += 0.05
                _ = waves.tick(stamp,dodged:true)
            }
        }
        precondition(waves.cleared && waves.score == 19 && waves.finished(stamp))
        print("PASS: 360-degree spawn, four escalating waves and boss victory")
        let peer = RoomPoint(x:0,y:0,z:0,range:300,yaw:0,north:185)
        var decoder = PacketBuffer()
        var data = try JSONEncoder().encode(Packet.position(peer))
        data.append(10)
        let position = try decoder.append(data)
        precondition(position == [.position(peer)])
        for fallback in [false,true] {
            precondition(!ExposureOrientation.inverted(upY:0.9,fallback:fallback))
            precondition(ExposureOrientation.inverted(upY:-0.92,fallback:fallback))
            precondition(ExposureOrientation.inverted(upY:0.12,fallback:fallback) == fallback)
        }
        var space = RoomSpace()
        var scene = RoomPose(x:1,y:1,z:2,yaw:0,focal:0.75,north:5,front:3,torso:3)
        var s = Sight(zone:.torso,label:.zero,verified:true,capturedAt:1,shoulder:.init(x:0.5,y:0.4),span:0.1)
        space.receive(peer,at:1)
        let point = space.check(&s,scene,at:1)
        precondition(point?.range == 300 && point?.z == 0 && s.zone == .torso)
        for angle in [0,90,-90,180] {
            var rotated=scene
            rotated.yaw=Double(angle)*Double.pi/180
            var copy=s
            _ = space.check(&copy,rotated,at:1.01)
            precondition(abs(RoomSpace.degrees((space.bearing(1.02)!+Double(angle))*Double.pi/180))<0.001)
            precondition(space.bearing(1.5)==nil)
        }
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
        scene.front = 3
        space.receive(RoomPoint(x:0,y:0,z:0,range:1200,yaw:0,north:-1),at:1.46)
        _ = space.check(&s,scene,at:1.47)
        precondition(s.zone == .torso)
        scene.torso = nil
        _ = space.check(&s,scene,at:1.48)
        precondition(s.zone == .miss)
        scene.front=nil
        s.zone = .torso
        s.capturedAt=2.2
        precondition(space.check(&s,scene,at:2.2) != nil && s.zone == .miss)
        space.receive(peer,at:2.21)
        s.zone = .torso
        _=space.check(&s,scene,at:2.22)
        precondition(s.zone == .torso)
        print("PASS: room axes, motion, measured vs estimated depth, tracking loss and optional compass")
        var practice = TrainingRound(start: 0)
        precondition(practice.tick(2) == nil && practice.attacking == 0)
        precondition(practice.approach(2.7) > 0.5)
        precondition(practice.fire(at:nil, now:2.2) == .fire(.host,.miss))
        precondition(practice.fire(at:0, now:2.21) == .fire(.host,.torso))
        precondition(practice.fire(at:0, now:2.22) == .fire(.host,.torso))
        precondition(practice.attacking == nil && practice.score == 1)
        for _ in 0..<14 { _ = practice.fire(at:nil,now:3.2) }
        precondition(practice.ammo == 0 && practice.refillAt != nil)
        precondition(practice.tick(3.9) == nil && practice.attacking == 1)
        precondition(practice.tick(5.1) == nil && practice.ammo == 17 && practice.impactAt != nil)
        for _ in 0..<2 { _ = practice.fire(at:1, now:5.2) }
        precondition(practice.tick(5.8) == .impact(.host) && practice.hp == 480 && practice.score == 2)
        _ = practice.tick(8)
        _ = practice.tick(9.2)
        precondition(practice.tick(10,dodged:true) == nil && practice.hp == 480)
        precondition(practice.finished(TrainingRound.length) && practice.fire(at:1,now:TrainingRound.length) == nil)
        print("PASS: drone flight, pre-launch destruction, live projectiles, dodge, reload and timeout")

        var game = Referee()
        func act(_ move: Move, _ side: Side, _ time: Double) -> Snapshot? {
            game.apply(move, from:side, now:time)
        }
        precondition(game.duel.scanning == nil)
        precondition(act(.ready,.host,0)?.duel.phase == .lobby)
        precondition(act(.ready,.guest,0)?.duel.beginAt == 5)
        precondition(act(.fire(zone:.head),.host,4.99) == nil)
        precondition(game.tick(5)?.duel.phase == .live)
        let first = Request(round:1,serial:1,move:.fire(zone:.miss))
        let shot = game.receive(first, now:5.1)!
        precondition(game.receive(first,now:5.1) == nil)
        var magazine=game
        for i in 1...16 { precondition(magazine.apply(.fire(zone:.miss),from:.guest,now:5.1+Double(i)*0.22) != nil) }
        precondition(magazine.duel[.guest].ammo == 0 && magazine.apply(.fire(zone:.head),from:.guest,now:8.8) == nil)
        _ = magazine.tick(10.26)
        precondition(magazine.duel[.guest].ammo == 0)
        precondition(magazine.tick(10.28)?.duel[.guest].ammo == 17)
        precondition(act(.rescan,.guest,6.1) == nil && game.duel.scanning == nil)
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
        _ = table.apply(.fire(zone:.head),from:.host,now:6.45)
        precondition(table.apply(.flat,from:.guest,now:6.46)?.duel.active == false)
        _ = table.tick(6.5)
        precondition(table.duel[.guest].hp == 500 && table.duel[.host].ammo == 15)
        _ = table.apply(.held,from:.guest,now:6.51)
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
        for (i,zone) in [HitZone.arm,.leg,.torso].enumerated() {
            let t = 6.3+Double(i)*0.23
            _ = act(.held,.host,t)
            _ = act(.held,.guest,t)
            precondition(act(.fire(zone:zone),.host,t)?.event == .fire(.host,zone))
        }
        precondition(game.tick(6.95)?.duel[.guest].hp == 448)
        for i in 0..<9 {
            let t = 7.1+Double(i)*0.23
            _ = act(.held,.host,t)
            _ = act(.held,.guest,t)
            precondition(act(.fire(zone:.head),.guest,t) != nil)
            precondition(act(.fire(zone:.head),.host,t) != nil)
        }
        // Only the previously wounded player falls in nine hits.
        _ = game.tick(9.15)
        precondition(game.duel.winner == .host)
        var tie=Referee()
        for s:Side in [.host,.guest] { _=tie.apply(.ready,from:s,now:0) }
        for i in 0..<10 {
            let t=5.1+Double(i)*0.23
            for s:Side in [.host,.guest] { _=tie.apply(.held,from:s,now:t) }
            _=tie.apply(.fire(zone:.head),from:.host,now:t)
            _=tie.apply(.fire(zone:.head),from:.guest,now:t+0.05)
        }
        game=tie
        precondition(game.tick(7.33)?.duel.phase == .live)
        precondition(act(.fire(zone:.arm),.guest,7.34) == nil)
        precondition(game.tick(7.4)?.duel.phase == .finished)
        precondition(game.duel.winner == nil && game.duel[.host].hp == 0 && game.duel[.guest].hp == 0)
        precondition(act(.ready,.guest,8)?.duel.phase == .finished)
        precondition(act(.ready,.host,8)?.duel.round == 2)
        precondition(game.tick(13)?.duel[.guest].hp == 500)
        precondition(game.receive(Request(round:1,serial:2,move:.reload),now:13) == nil)
        precondition(!game.duel.active)
        for i in 0..<10 {
            let t=13+Double(i)*0.23
            _ = act(.held,.host,t)
            _ = act(.held,.guest,t)
            _ = act(.fire(zone:.head),.guest,t)
        }
        precondition(game.tick(15.25)?.duel.winner == .guest)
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
        // A crop may retain a plausible upper body while losing the hips.
        // It must not relax the ordinary pose or become a whole-box hit.
        var chest=pose
        chest.leftHip=nil
        chest.rightHip=nil
        let rect=CGRect(x:0.35,y:0.12,width:0.30,height:0.55)
        precondition(!chest.valid && chest.hit() == .miss)
        precondition(chest.supportedChest(in:rect,confidence:0.82))
        precondition(!chest.supportedChest(in:rect,confidence:0.51))
        precondition(!chest.supportedChest(in:rect.offsetBy(dx:0.11,dy:0),confidence:0.9))
        precondition(!chest.supportedChest(in:CGRect(x:0.36,y:0.1,width:0.28,height:0.39),confidence:1))
        precondition(!pose.chestAtCenter())
        precondition(PersonMask.coversChest(chest,width:121,height:91) { _,_ in 1 })
        precondition(!PersonMask.coversChest(chest,width:121,height:91) { x,y in x==60 && y==45 ? 0:1 })
        precondition(!PersonMask.coversChest(chest,width:121,height:91) { x,y in
            abs(x-60)<2 && abs(y-45)<2 ? 1:0
        })
        precondition(!PersonMask.coversChest(chest,width:121,height:91) { _,y in y<39 ? 0:1 })
        chest.nose=nil
        precondition(!chest.chestAtCenter())
        chest.rightElbow=CGPoint(x:0.68,y:0.46)
        precondition(chest.chestAtCenter())
        let edges=Pose(left:.init(x:0.22,y:0.35),right:.init(x:0.42,y:0.35),
                       nose:.init(x:0.32,y:0.22),aspect:1.5)
        precondition(!edges.chestAtCenter())
        let tooLow=Pose(left:.init(x:0.4,y:0.08),right:.init(x:0.6,y:0.08),
                        leftElbow:.init(x:0.41,y:0.31),rightElbow:.init(x:0.59,y:0.31),aspect:1.5)
        precondition(!tooLow.chestAtCenter())
        print("PASS: cropped chest needs body geometry, upper-body detection and continuous mask")
        let rival = Candidate(pose:pose,clothing:Clothing(shirt:[[1,0,0]]),onPerson:true)
        let stranger = Candidate(pose:pose,clothing:Clothing(shirt:[[0,0,1]]),onPerson:true)
        let blocked=Candidate(pose:pose,clothing:rival.clothing,onPerson:false)
        precondition(FreeAim.sample([blocked],at:1).zone == .miss)
        precondition(FreeAim.sample([rival,stranger],at:1).crowded)
        precondition(FreeAim.sample([stranger],at:1).color==1)
        precondition(FreeAim.sample([rival],at:1).color==0)
        precondition(Clothing(shirt:[[1,1,0]]).color==2 && Clothing(shirt:[[0,1,0]]).color==3)
        precondition(Clothing(shirt:[[0.5,0.5,0.5]]).color == -1)
        var dim=LowLight()
        dim.sample(0.1,at:1)
        dim.sample(0.1,at:1.4)
        precondition(!dim.dark)
        dim.sample(0.11,at:1.56)
        precondition(dim.dark)
        dim.sample(0.24,at:2)
        precondition(!dim.dark)
        precondition(!PersonMask.coversCenter(width:5,height:5) { x,y in (x == 2 && y == 2) ? 0 : 1 })
        precondition(!PersonMask.coversCenter(width:5,height:5) { x,y in (x == 2 && y == 2) ? 1 : 0 })
        precondition(PersonMask.coversCenter(width:5,height:5) { _,_ in 1 })
        print("PASS: unambiguous free aim, team colors, blocked sights and dark warning")
        let centered=FreeAim.sample([rival],at:1)
        precondition(centered.damageZone(1.1) == .torso && centered.damageZone(1.3) == .miss)
        var gate = AimWarmup()
        gate.restart(at:1.01)
        gate.observe(centered,at:1.04)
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
        func frame(_ t: Double, _ zone: HitZone = .torso) -> Sight {
            var s = centered
            s.capturedAt = t
            s.zone = zone
            return s
        }
        shots.tap(centered,at:1.05)
        precondition(shots.resolve(centered,active:true,now:1.06).isEmpty)
        precondition(shots.resolve(Sight(capturedAt:1.07),active:true,now:1.1) == [.miss])
        shots.tap(frame(1.1),at:1.11)
        shots.tap(frame(1.1,.head),at:1.12)
        let fresh = FreeAim.sample([rival],at:1.13)
        precondition(shots.resolve(fresh,active:true,now:1.14) == [.torso,.torso])
        shots.tap(fresh,at:1.15)
        precondition(shots.resolve(fresh,active:true,now:1.60) == [.miss])
        shots.tap(frame(1.35),at:1.4)
        precondition(shots.resolve(FreeAim.sample([stranger],at:1.45),active:true,now:1.47) == [.miss])
        shots.tap(frame(1.45),at:1.5,team:true)
        precondition(shots.resolve(FreeAim.sample([stranger],at:1.55),active:true,now:1.57) == [.miss])
        shots.tap(FreeAim.sample([stranger],at:1.56),at:1.6,team:true)
        precondition(shots.resolve(FreeAim.sample([stranger],at:1.65),active:true,now:1.66) == [.torso])
        // The detector was processing an exposure when the tap arrived.
        shots.tap(Sight(capturedAt:2.0),at:2.18)
        precondition(shots.resolve(frame(2.14),active:true,now:2.24).isEmpty)
        precondition(shots.resolve(frame(2.27),active:true,now:2.41) == [.torso])
        shots.tap(frame(2.5),at:2.61)
        precondition(shots.resolve(Sight(capturedAt:2.6),active:true,now:2.65).isEmpty)
        precondition(shots.resolve(frame(2.69),active:true,now:2.72) == [.miss])
        for zone: HitZone in [.head,.torso,.arm,.leg] {
            let b = frame(3.03,zone)
            shots.tap(b,at:3.05)
            precondition(shots.resolve(frame(3.1,zone),active:true,now:3.18) == [zone])
        }
        var changed = frame(3.1)
        changed.shoulder = CGPoint(x:0.75,y:0.4)
        var crowded = frame(3.1)
        crowded.crowded = true
        var near = frame(3.1)
        near.span *= 2
        var multiple = frame(3.1)
        multiple.multiple = true
        for bad in [changed,crowded,multiple,near,frame(3.1,.miss),Sight(capturedAt:3.1),frame(3.32)] {
            shots.tap(frame(3.01),at:3.05)
            precondition(shots.resolve(bad,active:true,now:bad.capturedAt+0.06) == [.miss])
        }
        shots.tap(frame(3.43,.torso),at:3.50)
        precondition(shots.resolve(frame(3.54,.arm),active:true,now:3.58) == [.arm])
        shots.tap(frame(3.60,.head),at:3.64)
        precondition(shots.resolve(frame(3.68,.leg),active:true,now:3.70) == [.miss])
        print("PASS: exposure order, zone edges, held shots, stale or missing frames and target changes")

        var practiceCamera = DodgeDrill()
        var count = 0
        for i in 0..<24 {
            let t=4+Double(i)*0.1
            if practiceCamera.sample(frame(t),active:true,ready:true,now:t+0.08) { count += 1 }
        }
        precondition(count == 2 && practiceCamera.status == .locked && practiceCamera.expired(6.9))
        precondition(!practiceCamera.sample(Sight(),active:true,ready:true,now:7))
        precondition(practiceCamera.status == .searching)
        precondition(!practiceCamera.sample(frame(7.1),active:false,ready:true,now:7.11))
        precondition(!practiceCamera.sample(frame(7.2),active:true,ready:true,now:7.21))
        precondition(!practiceCamera.sample(frame(7.3,.miss),active:true,ready:true,now:7.31))
        precondition(practiceCamera.status == .visible)
        print("PASS: iPad practice camera requires sustained tracking, honors cooldown and disarms")
        precondition(centered.screenPoint(.init(width:800,height:400))?.x == 400)
        let offCenter = Sight(label:.init(x:0.6,y:0.5),aspect:2)
        let size = CGSize(width:800,height:400)
        precondition(offCenter.screenPoint(size)?.x == 480 && offCenter.screenPoint(size,zoom:1.5)?.x == 520)
        precondition(centered.screenPoint(size,zoom:1.5)?.x == 400)
        print("PASS: target switch, aim regions, ambiguous shots, magazine, replay, framing, double KO and rematch")
    }
}
