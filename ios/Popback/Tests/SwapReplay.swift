// check-pair.sh inserts the actual Match exchange and flush methods below.
// Only the clock, camera availability, grip stream and packet sink are simulated.
final class SwapReplay {
    enum Page { case arena }
    var page=Page.arena
    var link=(online:true,revision:0)
    var cameraReady=true, recovering=false
    var shots=ShotQueue(), grip=Grip(), side=Side.guest
    var clock=14.0
    var time:Double { clock }
    var referee=Referee()
    var game:Duel { referee.duel }
    var sent=[Move]()
    func releaseTrigger() {}
    func updateGrip(beforeInput:Bool) {
        if grip.held(clock) { _=referee.apply(.held,from:side,now:clock) }
    }
    func submit(_ move:Move) {
        sent.append(move)
        _=referee.apply(move,from:side,now:clock)
    }
    // MATCH_SWAP

    func raise() {
        for age in [0.08,0.04,0.0] { grip.sample(x:1,y:0,z:0,at:clock-age) }
        for p:Side in [.host,.guest] { _=referee.apply(.held,from:p,now:clock) }
    }
    func prepare(_ player:Side) {
        side=player
        for p:Side in [.host,.guest] {
            _=referee.apply(.equip(weapon:.mini),from:p,now:0)
            _=referee.apply(.ready,from:p,now:0)
        }
        _=referee.tick(5)
        raise()
        _=referee.apply(.fire(zone:.miss),from:side,now:clock)
        for _ in 0..<20 { field.lower(0.38) }
        precondition(pickupReady)
        for index in 1...3 {
            exchange()
            precondition(sent.isEmpty && pendingSwap == nil)
            clock += 0.09
            raise()
            precondition(field.requestStrike(clock))
            precondition(!field.requestStrike(clock))
            let state=referee.apply(.fire(zone:.miss),from:side,now:clock)
            precondition(state?.event == .fire(side,.miss))
            precondition(field.confirmStrike(clock) && !field.confirmStrike(clock))
            precondition(field.hits==index && game[side.other].hp==500)
        }
        grip=Grip()
        exchange()
        precondition(sent.isEmpty)
    }
    static func run() {
        var delayed=CombatField()
        precondition(delayed.requestStrike(1,serial:9))
        precondition(!delayed.confirmStrike(1.1,serial:8))
        precondition(!delayed.requestStrike(2,serial:10))
        precondition(delayed.confirmStrike(3,serial:9))
        precondition(!delayed.confirmStrike(3.01,serial:9) && delayed.hits==1)
        delayed.reset()
        precondition(!delayed.confirmStrike(3.02,serial:9))
        for i in 0..<100 {
            let r=SwapReplay()
            r.prepare(i%2==0 ? .guest:.host)
            r.clock += 0.12
            if i%4>=2 {
                // A peer swap arrives while our local request is waiting.
                let state=r.referee.apply(.equip(weapon:.mgl),from:r.side.other,now:r.clock)!
                precondition(state.duel[r.side.other].weapon == .mgl)
                r.peerChanged()
                r.clock += 5.9
                _=r.referee.tick(r.clock)
            }
            r.flushSwap()
            precondition(r.sent.isEmpty)
            r.raise()
            r.flushSwap()
            r.clock += 0.6
            r.flushSwap()
            precondition(r.sent == [.equip(weapon:.mgl)])
            precondition(r.game[r.side].ammo==6 && r.game[r.side].reserveAmmo==95)
            r.raise()
            r.exchange()
            precondition(r.game[r.side].weapon == .mini && r.game[r.side].ammo==95)
        }
        for reason in 0...3 {
            let r=SwapReplay()
            r.prepare(.guest)
            switch reason {
            case 0: r.grip.sample(x:0,y:0,z:1,at:r.clock)
            case 1: r.clock+=1.6
            case 2: r.recovering=true
            default: _=r.referee.apply(.pause,from:.host,now:r.clock)
            }
            r.flushSwap()
            r.recovering=false
            _=r.referee.apply(.resume,from:.host,now:r.clock)
            r.clock+=0.2
            r.raise()
            r.flushSwap()
            precondition(r.sent.isEmpty && r.pendingSwap==nil)
        }
        print("PASS 100 interrupted pickups, 50 simultaneous peer swaps, flat/expired/reconnect/pause cancellation")
    }
}
