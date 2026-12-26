extension Match {
    func logTest(_ text:String) {
        let url=URL.documentsDirectory.appendingPathComponent("test.txt")
        let line=Data((text+"\n").utf8)
        if let file=try? FileHandle(forWritingTo:url) {
            defer { try? file.close() }
            _ = try? file.seekToEnd()
            try? file.write(contentsOf:line)
        } else { try? line.write(to:url) }
    }
    func testPair() {
        guard trial==nil else {return}
        try? FileManager.default.removeItem(at:URL.documentsDirectory.appendingPathComponent("test.txt"))
        let r=Room(code:"popback/5/ROOMKEY")!
        room=r
        sound=false
        page = .connecting
        side=ProcessInfo.processInfo.arguments.contains("host") ? .host:.guest
        logTest("begin \(side)")
        if side == .host {link.host(r)} else {link.join(r)}
        trial=Timer.scheduledTimer(withTimeInterval:0.035,repeats:true){[weak self] _ in Task { @MainActor in self?.advanceTest() }}
    }
    @MainActor func advanceTest(){
        let now=clock
        // A blocked display cycle does not constitute a steady aiming interval.
        if now-lastSample>0.20 { stableSince=nil }
        lastSample=now
        guard page == .arena,link.online else {return}
        grip.sample(x:1,y:0,z:0,at:now)
        let t=time-game.beginAt
        let mine=side == .host
        let x:CGFloat=mine ? 0.21:0.79
        let me=game[side], peer=game[side.other]
        let aimDrop=stage==2 && me.reserve==nil && me.hp==481 && peer.hp==481
        let firing=(stage==1 && (mine || me.hp==481)) || (stage==3 && (mine || me.hp==363)) || now-lastAction<0.35
        let p=CGPoint(x:firing ? 0.5:x,y:0.37)
        camera.onSight(Sight(zone:firing ? .torso:.miss,label:p,aspect:1.6,verified:true,capturedAt:now,shoulder:p,span:0.22),nil)
        field.lower(aimDrop ? 0.38:0)
        if stage==0 && game.phase == .lobby {
            stage=1;submit(.equip(weapon:.mini));submit(.ready);return
        }
        if stage>=8 {
            if stage==8 && mine && peerDone {
                guard let end=judge.tick(game.beginAt+Duel.duration+1) else {return}
                // Publish at the real clock so the next round has a valid offset.
                guard end.duel.phase == .finished else {return}
                publish(judge.snapshot(now:now))
            }
            if stage==8 && game.phase == .finished {
                logTest("results")
                stage=9; lastAction=now
                if mine { Thread.sleep(forTimeInterval:3.2) }
            } else if stage==9 && now-lastAction>5 {
                submit(.ready); stage=10
            } else if stage==10 && game.round==2 && game.phase == .live && triggerReady {
                guard me.hp==500 && peer.hp==500 else {return}
                logTest("rematch")
                logTest("PASS")
                stage=11
            }
            return
        }
        guard game.phase == .live else{return}
        if lastRev != revision {
            lastRev=revision
            logTest(String(format:"%.2f",t)+" me=\(me.weapon)/\(me.ammo)/\(me.hp) other=\(peer.weapon)/\(peer.ammo)/\(peer.hp) active=\(game.active)")
        }
        if !triggerReady || !grip.held(now) || (stage==3 && (me.weapon != .mgl || peer.weapon != .mgl)) { stableSince=nil; return }
        if stableSince==nil {stableSince=now}
        if (stage==1 || stage==3) && now-(stableSince ?? now)<2 {return}
        guard stage<8, triggerReady, grip.held(now), now-lastAction>1.5 else {return}
        if stage==1 && stress {
            // Wait out the initial model load allowance. A frame stall must
            // not disconnect us, but a subsequent socket cut must recover.
            guard t>8 else {return}
            if mine && !didStall {
                didStall=true
                logTest("stall")
                Thread.sleep(forTimeInterval:3.2)
                stableSince=nil
                return
            }
            if mine && !didForce {
                didForce=true
                logTest("force")
                link.disconnectForTest()
                return
            }
            guard didResume else {return}
        }
        switch stage {
        case 1: guard mine ? t>1 : me.hp==481 else{return}
        case 2: if me.reserve != nil {stage=3; return}; guard aimDrop && pickupReady else{return}
        case 3: guard me.weapon == .mgl && peer.weapon == .mgl && (mine || me.hp==363) else{return}
        case 4: guard me.hp==363 && peer.hp==363 && me.ammo==5 else{return}
        case 5,7: guard me.weapon == .mini && me.ammo==95 else{return}
        case 6: guard me.weapon == .mgl && me.ammo==5 else{return}
        default: return
        }
        // During a model upload the previous request can take longer than the tap interval.
        // Wait for the same cooldown enforced by Match.exchange().
        if (4...6).contains(stage) && now-field.lastSwap<=0.45 {return}
        if (stage==1 || stage==3) && !mine && now-effectTime<0.8 {return}
        if stage==2 && stress && !lostGripOnce { lostGripOnce=true; grip=Grip() }
        logTest("step \(stage) center=\(field.centered(t)) grip=\(grip.held(clock))")
        lastAction=now
        if stage<=3 {trigger()} else if stage<7 {exchange()} else {
            for f in captures { captureTest(f) }
            if !mine { link.send(.input(Request(round:game.round,serial:-1,move:.held))) }
        }
        if stage != 2 { stage+=1 }
    }
}
