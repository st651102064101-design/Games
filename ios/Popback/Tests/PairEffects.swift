import SwiftUI
import AppKit

// Run with check-pair.sh. Both endpoints use real RoomLink packets.
// Sight coordinates and tilt are fixtures. Never access the camera.
@main
struct PairEffects {
    static let host=RoomLink(), guest=RoomLink()
    static var judge=Referee()
    static var sent=[Snapshot]()
    static var received=0
    static var fields=[CombatField(),CombatField()]
    static let moves:[Move]=[.equip(weapon:.mini),.ready,.held,.fire(zone:.torso),
        .equip(weapon:.mgl),.fire(zone:.torso),.equip(weapon:.mini),.equip(weapon:.mgl)]
    static let times:[Double]=[0,0,5.01,5.02,14,14.02,14.24,14.27]
    static func publish(_ state:Snapshot?) {
        guard let state else {return}
        sent.append(state)
        host.send(.state(state))
    }
    static func request(_ index:Int) {
        guest.send(.input(Request(round:1,serial:index+1,move:moves[index])))
    }
    static func run(_ request:Request) {
        let index=request.serial-1, t=times[index]
        if index==2 || index==4 {
            for side:Side in [.host,.guest] { _=judge.apply(.held,from:side,now:t-0.01) }
        }
        if index==4 {
            for i in fields.indices {
                precondition(!fields[i].centered(9))
                for _ in 0..<20 {fields[i].lower(0.38)}
                precondition(!fields[i].centered(7) && fields[i].centered(9))
            }
        }
        publish(judge.apply(request.move,from:.host,now:t))
        publish(judge.receive(request,now:t))
        if index==1 {publish(judge.tick(5))}
        if index==3 || index==5 {publish(judge.tick(t+0.17))}
        // A heartbeat may not modify state. Always send a barrier.
        publish(judge.snapshot(now:t+((index==3 || index==5) ? 0.17:0)))
        // The last snapshot carries no event. Advance only once it has arrived.
        barrier=sent.count
    }
    static var barrier=0, step=0, renders=0
    static var startX=[0,0], blasts=[0,0]
    @MainActor static func draw(_ f:CombatField.Flight,_ id:Int,_ age:CGFloat) {
        let layer=Canvas { ctx,size in
            FieldOverlay.paint(&ctx,size,f,age,reduced:false)
        }.frame(width:720,height:360)
        let renderer=ImageRenderer(content:layer)
        renderer.scale=1
        let bitmap=NSBitmapImageRep(cgImage:renderer.cgImage!)
        let filename="peer-\(id)-\(f.weapon)-\(f.remote ? "in":"out")-\(Int(age*1000)).png"
        if let path=ProcessInfo.processInfo.environment["PAIR_OUT"] {
            try! bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:path).appendingPathComponent(filename))
        }
        var count=0, sum=0
        for y in 0..<360 { for x in 0..<720 where bitmap.bitmapData![y*bitmap.bytesPerRow+x*4+3]>40 {
            count+=1;sum+=x
        }}
        if age>1 {precondition(count==0)}
        else if age>0.14 {
            precondition(count>1000 && abs(sum/count-360)<8)
            blasts[id]+=1
        }
        else {
            precondition(count>0)
            let x=sum/count
            precondition(id==0 ? x<360 : x>360)
            if age<0.05 {startX[id]=x}
            else {precondition(abs(x-360)<abs(startX[id]-360))}
        }
        print(filename,count,"pixels",sum/max(1,count))
        renders+=1
    }
    @MainActor static func accept(_ state:Snapshot) {
        precondition(state == sent[received])
        received+=1
        if case .fire(let source,let zone)=state.event {
            precondition(zone == .torso)
            for (i,side) in [Side.host,.guest].enumerated() {
                let gun=state.duel[source].weapon
                fields[i].record(gun,at:state.time,remote:source != side,
                    point:CGPoint(x:i==0 ? 0.21:0.79,y:0.37),hit:true)
                if gun == .mini && side == source {continue}
                let f=fields[i].flights.last!
                for t:CGFloat in gun == .mini ? [0.035,0.105]:[0.25,1.1] {draw(f,i,t)}
            }
        }
        guard received==barrier else {return}
        if step>=3 {
            let expected:[(Weapon,Int,Int)]=[(.mini,98,481),(.mgl,6,481),(.mgl,5,363),(.mini,98,363),(.mgl,5,363)]
            let (weapon,ammo,hp)=expected[step-3]
            for side:Side in [.host,.guest] {
                let me=state.duel[side]
                precondition(me.weapon==weapon && me.ammo==ammo && me.hp==hp)
            }
            print("both",weapon,ammo,hp)
        }
        step+=1
        if step==moves.count {
            precondition(renders==12 && blasts==[2,2])
            print("PASS",received,"identical snapshots and",renders,"rendered frames")
            exit(0)
        }
        request(step)
    }
    // Vary the simulated tilt, drop age and player. Exercise both directions
    // of the swap and verify both magazine counts after a complete cycle.
    static func supplies() {
        for i in 0..<100 {
            var r=Referee(), field=CombatField()
            let side:Side=i%2==0 ? .host:.guest
            let t=14+Double(i)
            for p:Side in [.host,.guest] { _=r.apply(.ready,from:p,now:0) }
            _=r.tick(5)
            for p:Side in [.host,.guest] { _=r.apply(.held,from:p,now:t) }
            precondition(!field.centered(t-5))
            for _ in 0..<20 { field.lower(0.30+Double(i)*0.0016) }
            precondition(field.centered(t-5))
            _=r.apply(.fire(zone:.miss),from:side,now:t+0.01)
            _=r.apply(.equip(weapon:.mgl),from:side,now:t+0.02)
            precondition(r.duel[side].weapon == .mgl && r.duel[side].ammo==6)
            _=r.apply(.fire(zone:.miss),from:side,now:t+0.03)
            _=r.apply(.equip(weapon:.pistol),from:side,now:t+0.04)
            precondition(r.duel[side].ammo==16 && r.duel[side].reserveAmmo==5)
            _=r.apply(.equip(weapon:.mgl),from:side,now:t+0.05)
            precondition(r.duel[side].ammo==5 && r.duel[side].reserveAmmo==16)
        }
        print("PASS 100 simulated pickups and round trips")
    }

    @MainActor static func main() {
        SwapReplay.run()
        supplies()
        let room=Room()
        host.failed={fatalError($0)}
        guest.failed={fatalError($0)}
        guest.connected={request(0)}
        host.received={if case .input(let r)=$0 {run(r)}}
        guest.received={if case .state(let s)=$0 {accept(s)}}
        host.host(room)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.2) { guest.join(room) }
        DispatchQueue.main.asyncAfter(deadline:.now()+40){fatalError("Pair test timeout")}
        RunLoop.main.run()
    }
}
