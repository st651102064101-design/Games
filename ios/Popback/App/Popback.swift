import SwiftUI
import UIKit

let ice = Color(red: 0.35, green: 1, blue: 0.93)
let ember = Color(red: 1, green: 0.56, blue: 0.33)
let ink = Color(red: 0.015, green: 0.055, blue: 0.08)

@main
struct Popback: App {
    @StateObject private var match = Match()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Root(match: match)
                .preferredColorScheme(.dark)
                .statusBarHidden()
                .onChange(of: phase) { _, value in
                    if value == .background { match.leave() }
                    if value == .inactive { match.setTorch(false); match.submit(.pause) }
                }
        }
    }
}

private struct Root: View {
    private enum Panel { case menu, tutorial, credits, training, solo }
    @AppStorage("seenDuelGuideV2") private var seenGuide = false
    @State private var panel: Panel = .menu

    @ObservedObject var match: Match

    var body: some View {
        ZStack {
            GeometryReader { size in
                RadialGradient(colors:[Color(red:0.07,green:0.40,blue:0.40),
                                       Color(red:0.03,green:0.20,blue:0.21),ink],
                               center:UnitPoint(x:0.746,y:0.52),startRadius:0,endRadius:size.size.width*0.64)
            }.ignoresSafeArea()
            if match.page == .scanning || (match.page == .arena && (!match.game.drill || match.isDrillCamera)) {
                CameraFeed(lens: match.camera, ready: match.cameraReady, duel:match.page == .arena)
                    .id(match.page == .arena)
                    .scaleEffect(match.zoom).ignoresSafeArea().allowsHitTesting(false)
                LinearGradient(stops: [.init(color:.black.opacity(0.66),location:0),
                                       .init(color:.clear,location:0.27),
                                       .init(color:.clear,location:0.68),
                                       .init(color:.black.opacity(0.58),location:1)],
                               startPoint:.top,endPoint:.bottom).ignoresSafeArea()
            }
            switch match.page {
            case .home:
                if !seenGuide || panel == .tutorial {
                    HowToPlay { seenGuide = true; panel = .menu }
                } else if panel == .credits {
                    Credits { panel = .menu }
                } else if panel == .training {
                    Training(match: match) { panel = .menu }
                } else if panel == .solo { solo }
                else { home }
            case .hosting: host
            case .scanning: scanner
            case .connecting: waiting
            case .arena: Arena(match: match)
            case .error: errorPage
            }
            if match.page != .home && !(match.page == .arena && match.game.phase == .live && match.game.scanning == nil && !match.game.drill) {
                VStack {
                    HStack {
                        Button {
                            if match.page == .arena && match.game.phase == .live && !match.game.drill {
                                match.confirmLeave = true
                            } else { match.leave() }
                        } label: { Symbol(name:"xmark") }
                        .accessibilityLabel("ออกจากห้อง")
                        Spacer()
                        if match.page == .arena {
                            Button { match.sound.toggle() } label: {
                                Symbol(name:match.sound ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            }.accessibilityLabel(match.sound ? "ปิดเสียง" : "เปิดเสียง")
                        }
                    }
                    Spacer()
                }.padding(.horizontal,10).padding(.top,8)
            }
        }
        .overlay {
            if match.recovering {
                ZStack {
                    Color.black.opacity(0.78).ignoresSafeArea()
                    VStack(spacing:18) {
                        ProgressView().tint(ice)
                        Text("กำลังเชื่อมต่ออีกครั้ง").font(.headline)
                        Button("ออกจากห้อง",action:match.leave).foregroundStyle(ice)
                    }
                }
            }
        }
        .fontDesign(.rounded)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .alert("ช่วยเทียบทิศกล้อง",isPresented:$match.explainCompass) {
            Button("ใช้ตำแหน่งโดยประมาณ") { match.chooseCompass(true) }
            Button("เล่นโดยไม่ใช้ตำแหน่ง") { match.chooseCompass(false) }
        } message: {
            Text("ใช้ตำแหน่งช่วยเทียบทิศกับเพื่อน ส่งเฉพาะข้อมูลเกมและการเคลื่อนที่ในห้อง ภาพและวิดีโออยู่ในเครื่อง ไม่ส่งพิกัด GPS")
        }
        .confirmationDialog("จำนวนผู้เล่น",isPresented:$match.chooseSize,titleVisibility:.visible) {
            Button("2 คน  •  ดวล") { match.create(2) }
            Button("3 คน  •  2 ต่อ 1") { match.create(3) }
            Button("4 คน  •  2 ต่อ 2") { match.create(4) }
        }
        .confirmationDialog("ออกจากห้อง?", isPresented:$match.confirmLeave, titleVisibility:.visible) {
            Button("ออกจากห้อง", role:.destructive) { match.leave() }
            Button("เล่นต่อ", role:.cancel) {}
        }
    }

    private var home: some View {
        HStack(spacing:28) {
            VStack(alignment:.leading,spacing:12) {
                Label("LASER TAG   /   AR",systemImage:"scope").font(.caption.bold()).tracking(2).foregroundStyle(ice)
                HStack(spacing:0) { Text("POP").foregroundStyle(ice); Text("BACK") }
                    .font(.system(size:65,weight:.black,design:.rounded).italic())
                    .lineLimit(1).minimumScaleFactor(0.5)
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(spacing:13) {
                Button { match.chooseSize = true } label: { Action(title:"สร้างห้อง",symbol:"",color:ice) }
                Button(action:match.scan) { Action(title:"สแกนเข้าห้อง",symbol:"",color:.white) }
                Button { panel = .solo } label: { Action(title:"เล่นคนเดียว",symbol:"",color:ember) }
            }.frame(maxWidth:268)
        }.padding(.horizontal,34)
    }

    private var solo: some View {
        VStack(spacing:12) {
            Text("เล่นคนเดียว").font(.title.bold())
            WeaponPicker(match:match)
            Button { panel = .training } label: { Action(title:"ฝึกยิงโดรน",symbol:"",color:ice) }
            Button { panel = .menu; match.hostDrill() } label: {
                Action(title:"ฝึกหลบด้วย 2 เครื่อง",symbol:"",color:ember)
            }
            HStack(spacing:32) {
                Button("วิธีเล่น") { panel = .tutorial }
                Button("ผู้สร้าง") { panel = .credits }
            }.font(.headline).frame(height:44)
        }.frame(width:270)
            .frame(maxWidth:.infinity,maxHeight:.infinity)
            .overlay(alignment:.topLeading) {
                Button { panel = .menu } label: { Symbol(name:"xmark") }.padding(10).accessibilityLabel("กลับ")
            }
    }

    private var host: some View {
        HStack(spacing:36) {
            if let qr = match.qr {
                Image(uiImage:qr).interpolation(.none).resizable().scaledToFit()
                    .padding(16).background(.white,in:RoundedRectangle(cornerRadius:20))
                    .frame(maxWidth:232,maxHeight:232)
            }
            VStack(alignment:.leading,spacing:12) {
                Text(match.game.drill ? "ฝึกหลบด้วย 2 เครื่อง" : "รอเพื่อนเข้าห้อง").font(.title.bold())
                if match.game.drill {
                    Text("ตั้งเครื่องที่สองแนวนอน หันกล้องหลังมาหาคุณ").font(.headline)
                    Text("แตะ “สแกนเข้าห้อง” บนอีกเครื่อง แล้วถอยมายืนกลางภาพ").foregroundStyle(ice)
                } else {
                    Text("ให้อีกเครื่องเลือก “สแกนเข้าห้อง”\nแล้วส่องรหัสนี้").font(.headline)
                }
                Text("อนุญาตให้ Popback ค้นหาอุปกรณ์เมื่อระบบถาม").font(.subheadline).foregroundStyle(.white.opacity(0.75))
            }.frame(maxWidth:320,alignment:.leading)
        }.padding(.vertical,20).padding(.horizontal,54)
    }

    private var scanner: some View {
        VStack(spacing:12) {
            Text("ส่อง QR จากเครื่องที่สร้างห้อง").font(.headline).shadow(radius:4)
            RoundedRectangle(cornerRadius:19).stroke(ice,lineWidth:3)
                .aspectRatio(1,contentMode:.fit).frame(maxHeight:225).shadow(radius:4)
            Text("ให้รหัสอยู่ในกรอบ").font(.subheadline)
        }.padding(.vertical,16)
    }

    private var waiting: some View {
        VStack(spacing:16) {
            ProgressView().tint(ice)
            Text("กำลังเชื่อมต่อกับเพื่อน").font(.title3.bold())
        }
    }

    private var errorPage: some View {
        VStack(spacing:18) {
            Image(systemName:"wifi.exclamationmark").font(.title).foregroundStyle(ember)
            Text(match.error).font(.headline).multilineTextAlignment(.center)
            HStack {
                Button { match.leave() } label: { Action(title:"หน้าหลัก",symbol:"house",color:ice) }
                Button {
                    if let url = URL(string:UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                } label: { Action(title:"ตั้งค่า",symbol:"gearshape",color:.white) }
            }.frame(maxWidth:420)
        }.padding(.horizontal,60)
    }
}

private struct Symbol: View {
    let name: String
    var body: some View {
        Image(systemName:name).font(.headline).frame(width:44,height:44)
            .background(.black.opacity(0.5),in:Circle())
    }
}
private struct Action: View {
    let title: String
    let symbol: String
    let color: Color
    var body: some View {
        Group {
            if symbol.isEmpty { Text(title) }
            else { Label(title,systemImage:symbol) }
        }.font(.headline.bold())
            .lineLimit(1).minimumScaleFactor(0.78)
            .frame(maxWidth:.infinity,minHeight:56)
            .background(color,in:RoundedRectangle(cornerRadius:17))
            .foregroundStyle(ink)
    }
}

struct TorchControl: View {
    @ObservedObject var match: Match
    var body: some View {
        let available=match.torchAvailable
        Button { match.setTorch(!match.torch) } label: {
            Image(systemName:match.torch ? "flashlight.on.fill" : "flashlight.off.fill")
                .font(.system(size:18,weight:.bold)).foregroundStyle(match.torch ? ice : .white)
                .frame(width:46,height:46).background(.black.opacity(0.32),in:Circle())
                .overlay(Circle().stroke(.white.opacity(0.88),lineWidth:1.5))
        }.accessibilityLabel(match.torch ? "ปิดไฟฉาย" : "เปิดไฟฉาย")
            .disabled(!available).opacity(available ? 0.5 : 0.2)
    }
}

struct TrackingWarning: View {
    var body: some View {
        Label("หาพื้นผิวที่มีลวดลาย แล้วขยับโทรศัพท์ช้า ๆ ไปทางซ้ายและขวา",systemImage:"arrow.left.and.right")
            .font(.subheadline.bold()).foregroundStyle(.white).multilineTextAlignment(.center)
            .padding(.horizontal,16).padding(.vertical,10).background(ink.opacity(0.92),in:RoundedRectangle(cornerRadius:15))
            .frame(maxWidth:480,maxHeight:.infinity,alignment:.top).padding(.top,65)
            .allowsHitTesting(false)
    }
}

struct DarkWarning: View {
    var body: some View {
        Label("มืดเกินไป • เปิดไฟหรือย้ายไปที่สว่าง",systemImage:"moon.fill")
            .font(.headline).foregroundStyle(.black).padding(.horizontal,16).padding(.vertical,9)
            .background(.yellow,in:Capsule()).frame(maxHeight:.infinity,alignment:.top).padding(.top,65)
            .allowsHitTesting(false)
    }
}

private struct Arena: View {
    @ObservedObject var match: Match
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var game: Duel { match.game }
    private var me: Player { game[match.side] }

    var body: some View {
        ZStack {
            if game.drill {
                drill
                if game.phase == .finished {
                    TimelineView(.animation(minimumInterval:1/30.0)) { _ in
                        DamageLayer(match:match,now:match.clock,hurt:match.clock-match.hurtTime)
                    }.allowsHitTesting(false)
                }
            } else if game.phase == .live || game.phase == .countdown {
                TimelineView(.animation(minimumInterval:Blaster.frameInterval,paused:game.paused)) { tick in
                    Blaster(ammo:me.ammo,event:match.effect,stamp:match.effectTime,side:match.side,
                            reducedMotion:reduced,carbine:match.weapon.long,aiming:match.aiming || game.paused,
                            weapon:match.weapon,walking:match.gait.moving(ProcessInfo.processInfo.systemUptime),
                            paused:game.paused,deviceRoll:match.weaponBankAngle.roll(at:ProcessInfo.processInfo.systemUptime),time:tick.date.timeIntervalSinceReferenceDate).id(match.weapon)
                }.ignoresSafeArea().allowsHitTesting(false)
                TimelineView(.animation(minimumInterval:1.0/30)) { _ in
                    if game.phase == .countdown {
                        StartCount(seconds:game.beginAt-match.time)
                    } else {
                        combat(match.clock)
                    }
                }
            } else {
                lobby
                if game.phase == .finished {
                    TimelineView(.animation(minimumInterval:1.0/30)) { _ in
                        DamageLayer(match:match,now:match.clock,hurt:match.clock-match.hurtTime)
                    }.allowsHitTesting(false)
                }
            }
        }
        .overlay {
            if match.analysisUnavailable && !game.paused && game.phase != .finished {
                Label("ระบบตรวจจับคนขัดข้อง • กำลังลองใหม่",systemImage:"person.crop.circle.badge.exclamationmark")
                    .font(.subheadline.bold()).foregroundStyle(.black)
                    .padding(.horizontal,16).padding(.vertical,9).background(.yellow,in:Capsule())
                    .frame(maxHeight:.infinity,alignment:.top).padding(.top,game.phase == .lobby ? 8:65)
                    .allowsHitTesting(false)
            } else if (game.phase == .live || game.phase == .countdown) && !game.paused {
                if match.dark { DarkWarning() }
                else if match.needsTracking { TrackingWarning() }
            }
        }
    }

    @ViewBuilder private var drill: some View {
        if match.isDrillCamera {
            if game.phase == .countdown {
                TimelineView(.animation(minimumInterval:0.1)) { _ in
                    StartCount(seconds:game.beginAt-match.time)
                }
            } else {
                let live = game.phase == .live
                let status = !live ? "รอผู้เล่นเริ่มฝึก" : game.paused ? "พักการฝึก" :
                    match.dark ? "มืดเกินไป • เปิดไฟเพิ่ม" : match.sight.crowded ? "ให้มีคนเดียวในภาพ" :
                    !game.active ? "ยกเครื่องขึ้นทั้งคู่" : game.tracking == .locked ? "อยู่ในเป้า" :
                    game.tracking == .visible ? "ขยับเข้ากลางภาพ" : "ถอยให้เห็นตั้งแต่หัวถึงเข่า"
                VStack {
                    Spacer()
                    Label(status,systemImage:"video.fill").font(.headline)
                        .padding(.horizontal,18).padding(.vertical,10)
                        .background(.black.opacity(0.64),in:Capsule())
                }.padding(.bottom,24)
                TimelineView(.animation(minimumInterval:1.0/30)) { _ in
                    DamageLayer(match:match,now:match.clock,hurt:100)
                }.allowsHitTesting(false)
            }
        } else if game.phase == .lobby || game.phase == .finished {
            let ended = game.phase == .finished
            VStack(spacing:16) {
                Image(systemName:ended ? "flag.checkered" : "checkmark.circle.fill")
                    .font(.system(size:48)).foregroundStyle(ice)
                Text(ended ? "จบรอบฝึก" : "กล้องฝึกพร้อมแล้ว").font(.largeTitle.bold())
                Text("เมื่อยืนกลางภาพ กล้องฝึกจะยิงอัตโนมัติ")
                Button { match.submit(.ready) } label: {
                    Action(title:ended ? "ฝึกอีกครั้ง" : "เริ่มฝึก",symbol:"play.fill",color:ice)
                }.frame(width:240)
            }
        } else if game.phase == .countdown {
            TimelineView(.animation(minimumInterval:0.1)) { _ in
                StartCount(seconds:game.beginAt-match.time)
            }
        } else {
            TimelineView(.animation(minimumInterval:1.0/20)) { _ in
                let hit = match.clock-match.hurtTime < 0.8
                let locked = game.active && game.tracking == .locked
                let accent = locked || hit ? ember : ice
                ZStack {
                    DamageLayer(match:match,now:match.clock,hurt:match.clock-match.hurtTime,hp:me.hp)
                    VStack(spacing:14) {
                        Label("ฝึกหลบ    •    รอบ \(game.round)",systemImage:"wifi")
                            .font(.headline).foregroundStyle(ice)
                        Label(drillStatus,systemImage:locked ? "scope" : "person.fill")
                            .font(.title.bold()).foregroundStyle(accent)
                            .onLongPressGesture(minimumDuration:0.7) { match.submit(.pause) }
                        if hit, let zone=match.lastHit {
                            Text("\(zone.title)  −\(zone.damage)").font(.title2.bold())
                        }
                        if game.paused {
                            Button { match.submit(.resume) } label: {
                                Action(title:"ฝึกต่อ",symbol:"play.fill",color:ice)
                            }.frame(width:220)
                        }
                    }
                }
            }
        }
    }

    private var drillStatus: String {
        if game.paused { return "พักการฝึก" }
        if !game.active { return "ยกเครื่องขึ้นทั้งคู่" }
        switch game.tracking {
        case .locked: return "หลบเลย!"
        case .visible: return "หลบพ้นแล้ว"
        case .searching: return "กำลังหาคุณ"
        }
    }

    private var lobby: some View {
        let ended = game.phase == .finished
        let result = game.winner == nil ? "เสมอ" : (game.winner == match.side ? "ชนะ" : "แพ้")
        let full = game.roster.map { game.connected == (1 << $0.count)-1 } ?? true
        return HStack(spacing:22) {
            if let roster = game.roster, let seat=game.seat {
                VStack(alignment:.leading,spacing:8) {
                    Text("ล็อบบี้  ·  \(roster.count) คน").font(.headline)
                    ForEach(roster.indices,id:\.self) { n in
                        let joined = ((game.connected ?? 0) & (1 << n)) != 0
                        HStack {
                            Circle().fill([Color.red,.blue,.yellow,.green][n]).frame(width:12,height:12)
                            Text("\(n%2==0 ? "A":"B")  เสื้อ\(Squad.colors[n])\(seat == n ? " • คุณ":"")")
                            Spacer()
                            Image(systemName: !joined ? "ellipsis" : roster[n].ready ? "checkmark.circle.fill":"person.fill")
                                .foregroundStyle(roster[n].ready ? ice:.white)
                        }.font(.subheadline.bold())
                    }
                    Text("สวมเสื้อสีตามที่นั่ง • ทีมเดียวกันยิงกันไม่ได้").font(.caption).foregroundStyle(ice)
                }.frame(width:204)
            }
            if let qr=match.qr, !full {
                Image(uiImage:qr).interpolation(.none).resizable().scaledToFit().padding(12)
                    .background(.white,in:RoundedRectangle(cornerRadius:14)).frame(width:148,height:148)
            }
            VStack(spacing:10) {
                Text(ended ? result : full ? "พร้อมเล่น" : "รอเพื่อน").font(.title2.bold()).foregroundStyle(ice)
                Text(full ? "03:00  •  ก้มเครื่องเพื่อพัก" : "สแกนทีละเครื่อง").font(.subheadline.bold())
                if full {
                    WeaponPicker(match:match).disabled(me.ready || !match.cameraReady)
                    Button { match.submit(.ready) } label: {
                        Action(title:me.ready ? "รอเพื่อน" : match.cameraReady ? (ended ? "เล่นอีก" : "พร้อม") : "เปิดกล้อง…",
                               symbol:me.ready ? "checkmark" : "play.fill",color:ice)
                    }.disabled(me.ready || !match.cameraReady || match.analysisUnavailable)
                }
            }.frame(width:full ? 220:134)
        }.padding(18).background(ink.opacity(0.94),in:RoundedRectangle(cornerRadius:24))
    }

    private func combat(_ now: Double) -> some View {
        let sight = match.sight
        let busy = me.refillAt != nil
        return ZStack {
            if !game.paused {
                FieldOverlay(field:match.field,now:now,age:match.supplyAge,player:me,choose:{ match.field.select($0) },swap:match.exchange)
            }
            PlayHUD(match:match,hp:me.hp,ammo:me.ammo,now:now,
                    seconds:max(0,Int(ceil(Duel.duration-((game.pausedAt ?? match.time)-game.beginAt)))),score:nil,
                    locked:game.active && !match.syncingAim && sight.damageZone(now) != .miss,busy:busy,paused:game.paused,
                    hurt:now-match.hurtTime,flash:now-match.effectTime,canShoot:game.paused ? match.cameraReady && !match.recovering : game.bothAlive && (match.triggerReady || match.pickupReady),
                    note:me.hp==0 ? "รอจบรอบ" : match.syncingAim || !sight.current(now) ? "กำลังเตรียมกล้อง" :
                        game.active ? nil : game.roster != nil ? "ยกเครื่องขึ้น" : "ยกเครื่องขึ้นทั้งคู่",
                    pause:{ match.submit(game.paused ? .resume : .pause) },
                    leave:{ match.confirmLeave = true },reload:{ match.submit(.reload) },fire:match.trigger)
        }
    }
}

struct DamageNumber: Identifiable {
    let id = UUID()
    let loss: Int
    let point: CGPoint
    let at: Double
    let lane: Int
}

struct StartCount: View {
    let seconds: Double
    var body: some View {
        ZStack {
            Circle().fill(.black.opacity(0.53))
            Circle().trim(from:0,to:min(1,max(0,seconds/5))).stroke(ice,lineWidth:4).rotationEffect(.degrees(-90))
            Text("\(min(5,max(1,Int(ceil(seconds)))))").font(.system(size:70,weight:.black)).monospacedDigit()
        }.frame(width:126,height:126).allowsHitTesting(false)
    }
}

// Damage lingers only at the edge. Stable droplets avoid shimmering as frames change.
private struct Wounds: View {
    let hp: Int
    let age, now: Double
    let reduce: Bool
    var body: some View {
        Canvas { context, size in
            let loss=max(0,min(1,1-Double(hp)/Double(Player.health)))
            let shock=(age>=0 && age<0.72) ? pow(1-age/0.72,2) : 0
            let pulse=hp<=125 && !reduce ? 0.055*(1+sin(now*6.4)) : 0
            let opacity=min(0.94,0.65*loss*loss+0.12*loss+pulse+shock*(reduce ? 0.45:0.85))
            guard opacity>0.001 else { return }
            let red=Color(red:0.64,green:0.008,blue:0.023)
            var edge=context
            edge.scaleBy(x:size.width,y:size.height)
            let gradient=Gradient(stops:[.init(color:.clear,location:0.38),
                .init(color:red.opacity(0.18*opacity),location:0.60),
                .init(color:red.opacity(opacity),location:0.84),
                .init(color:Color(red:0.22,green:0.005,blue:0.012).opacity(opacity),location:1)])
            edge.fill(Path(CGRect(x:0,y:0,width:1,height:1)),
                      with:.radialGradient(gradient,center:CGPoint(x:0.5,y:0.5),startRadius:0,endRadius:0.6))
            let amount=min(1,loss*loss+shock)
            let count=Int(54*amount)
            for i in 0..<count {
                let t=CGFloat((i*73+11)%101)/100
                let depth=CGFloat((i*41+13)%97)/96*0.095
                let dx=i%2==0 ? depth : t, dy=i%2==0 ? t : depth
                let x=(i%4<2 ? dx:1-dx)*size.width
                let y=(i%4<2 ? dy:1-dy)*size.height
                let r=(i%7==0 ? 0.023:0.003+CGFloat(i%5)*0.0015)*size.height
                let drop=CGRect(x:x-r,y:y-r,width:2*r,height:2.6*r)
                context.fill(Path(ellipseIn:drop),with:.color(red.opacity(opacity*0.64)))
            }
        }
    }
}

struct DamageLayer: View {
    @ObservedObject var match: Match
    let now: Double
    let hurt: Double
    var hp = Player.health
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Wounds(hp:hp,age:hurt,now:now,reduce:reduce)
            ForEach(match.numbers) { n in
                let age = now-n.at
                if age >= 0 && age < 0.85 {
                    let x = (0.5 + (n.point.x-0.5)*match.zoom)*size.width + [44,-44,68][n.lane]
                    let y = (0.5 + (n.point.y-0.5)*match.zoom)*size.height - 30 - (reduce ? 0 : CGFloat(age)*81) - CGFloat(n.lane)*13
                    Text("−\(n.loss)").font(.system(size:35,weight:.black,design:.rounded).italic())
                        .foregroundStyle(.white).shadow(color:.black,radius:1,x:1,y:2).shadow(color:.black,radius:3)
                        .scaleEffect(reduce ? 1 : 1+0.23*max(0,1-age*5))
                        .opacity(min(1,(0.85-age)*4))
                        .position(x:min(size.width-45,max(45,x)),y:max(38,y))
                }
            }
        }.ignoresSafeArea().allowsHitTesting(false)
    }
}

// SwiftUI's drag recognizer may coalesce a stationary press until lift on
// iPadOS. Start the trigger directly from the touch-down event. Use a fixed
// window coordinate space even though the button follows the finger.
private struct Contact: UIViewRepresentable {
    let enabled: Bool
    let intervalMS: Int
    let action: () -> Void
    let start: () -> Void
    let motion: (CGSize) -> Void
    let finish: (CGSize, Bool) -> Void
    let cancel: () -> Void

    final class Pad: UIView {
        var owner: Contact {
            didSet {
                if !owner.enabled || owner.intervalMS != oldValue.intervalMS { disarm() }
            }
        }
        private var origin: CGPoint?
        private weak var finger: UITouch?
        private var press = TriggerPress()
        private var timer: DispatchSourceTimer?
        private var dragging = false

        init(owner:Contact) {
            self.owner=owner
            super.init(frame:.zero)
            isAccessibilityElement=false
            isMultipleTouchEnabled=true
        }
        required init?(coder:NSCoder) { nil }

        // UITouch.timestamp and systemUptime use the same clock. Arm on the
        // input event instead of waiting for a SwiftUI refresh or a 3D frame.
        private func schedule() {
            guard let due = press.due else { return }
            if timer == nil {
                let source = DispatchSource.makeTimerSource(queue:.main)
                source.setEventHandler { [weak self] in self?.pulse() }
                timer = source
                source.activate()
            }
            let wait = max(0,due - ProcessInfo.processInfo.systemUptime)
            timer?.schedule(deadline:.now() + wait, leeway:.milliseconds(1))
        }
        private func pulse() {
            guard let finger, finger.phase != .ended, finger.phase != .cancelled,
                  (!dragging || owner.intervalMS > 0), owner.enabled, window?.windowScene?.activationState == .foregroundActive
            else { disarm(); return }
            let shoot = press.tick(at:ProcessInfo.processInfo.systemUptime)
            schedule()
            if shoot { owner.action() }
        }
        private func disarm() {
            timer?.cancel()
            timer = nil
            press.cancel()
        }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { disarm() }
        }
        deinit { timer?.cancel() }

        override func point(inside point:CGPoint, with event:UIEvent?) -> Bool {
            hypot(point.x-bounds.midX,point.y-bounds.midY)<=min(bounds.width,bounds.height)/2
        }
        override func touchesBegan(_ touches:Set<UITouch>,with event:UIEvent?) {
            guard origin==nil, touches.count==1, let input=touches.first else { abort(); return }
            finger=input
            origin=input.location(in:window)
            dragging=false
            if owner.enabled {
                press.begin(at:input.timestamp,intervalMS:owner.intervalMS)
                schedule()
            }
            owner.start()
        }
        private func delta(_ touches:Set<UITouch>) -> CGSize? {
            guard let input=finger, let origin, touches.contains(input) else { return nil }
            let p=input.location(in:window)
            return CGSize(width:p.x-origin.x,height:p.y-origin.y)
        }
        override func touchesMoved(_ touches:Set<UITouch>,with event:UIEvent?) {
            guard let d=delta(touches), dragging || hypot(d.width,d.height) >= 8 else { return }
            dragging=true
            if owner.intervalMS == 0 { disarm() }
            owner.motion(d)
        }
        override func touchesEnded(_ touches:Set<UITouch>,with event:UIEvent?) {
            guard let d=delta(touches), let input=finger else { abort(); return }
            let moved = dragging || hypot(d.width,d.height) >= 8
            let tapped = !moved && owner.enabled && press.end(at:input.timestamp)
            disarm()
            finger=nil
            origin=nil
            owner.finish(d,moved)
            if tapped { owner.action() }
        }
        override func touchesCancelled(_ touches:Set<UITouch>,with event:UIEvent?) { abort() }
        private func abort() {
            guard origin != nil else { return }
            disarm()
            finger=nil
            origin=nil
            owner.cancel()
        }
    }
    func makeUIView(context:Context) -> Pad { Pad(owner:self) }
    func updateUIView(_ pad:Pad, context:Context) { pad.owner=self }
}

private struct PlayControl<Face:View>: View {
    let key: ControlLayout.Key
    let size: CGSize
    @Binding var layout: ControlLayout
    let label: String
    var enabled = true
    var intervalMS = 0
    var release: (() -> Void)? = nil
    let action: () -> Void
    @ViewBuilder let face: () -> Face
    @State private var down = false
    @State private var offset: CGSize?

    var body: some View {
        face().contentShape(Circle())
            .opacity(down ? 0.46 : (enabled ? 0.25 : 0.16))
            .overlay {
                Contact(enabled:enabled,intervalMS:intervalMS,action:action,
                        start:{ down=true },motion:{ delta in
                    if offset == nil && key != .fire { release?() }
                    offset=delta
                },finish:{ _,_ in
                    reset()
                },cancel:reset)
            }
            .onDisappear { reset() }
            .accessibilityElement(children:.ignore).accessibilityLabel(label)
            .accessibilityHint(!enabled ? "ยังใช้ไม่ได้" : intervalMS > 0 ? "แตะยิงหนึ่งนัด กดค้างลากเพื่อยิงต่อเนื่อง ปล่อยเพื่อคืนตำแหน่ง" : "แตะเพื่อใช้ ปล่อยเพื่อคืนตำแหน่ง")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { if enabled { action() } }
            .position(layout.center(key,in:size,drag:offset ?? .zero))
            .zIndex(down ? 1:0)
    }

    private func reset() {
        if down { release?() }
        offset = nil
        down = false
    }
}

// Live matches and the offline armory share gesture routing, timing,
// target sizes and cancellation. Each owns its ammunition and layout.
struct WeaponControls: View {
    let size: CGSize
    @Binding var layout: ControlLayout
    @Binding var aiming: Bool
    let weapon: Weapon
    let ammo: Int
    let enabled: Bool
    let color: Color
    let reload, fire: () -> Void
    let release: () -> Void

    private func ring(_ icon:String, size:CGFloat) -> some View {
        Image(systemName:icon).font(.system(size:size*0.39,weight:.bold))
            .frame(width:size,height:size).background(.black.opacity(0.32),in:Circle())
            .overlay(Circle().stroke(.white.opacity(0.88),lineWidth:1.5))
    }
    var body: some View {
        ZStack {
            PlayControl(key:.aim,size:size,layout:$layout,
                        label:aiming ? "กลับมุมปกติ" : "เล็งขยาย 1.5 เท่า",
                        action:{ aiming.toggle() }) {
                Text(aiming ? "1.5×" : "เล็ง").font(.title3.bold())
                    .frame(width:76,height:76)
                    .foregroundStyle(aiming ? ink : .white)
                    .background(aiming ? ice : .black.opacity(0.32),in:Circle())
                    .overlay(Circle().stroke(.white.opacity(0.9),lineWidth:1.5))
            }
            PlayControl(key:.reload,size:size,layout:$layout,label:"รีโหลด",
                        enabled:enabled && ammo<weapon.capacity,action:reload) {
                ring("arrow.clockwise",size:52)
            }
            PlayControl(key:.fire,size:size,layout:$layout,
                        label:weapon.lob ? "ปา" : "ยิง",enabled:enabled,
                        intervalMS:weapon.intervalMS,release:weapon == .mini ? release:nil,action:fire) {
                Text(weapon.lob ? "ปา" : "ยิง").font(.title2.bold()).frame(width:90,height:90)
                    .background(.black.opacity(0.26),in:Circle()).overlay(Circle().stroke(color,lineWidth:2))
            }.accessibilityValue("\(ammo) "+(weapon.lob ? "ลูก" : "นัด"))
        }
    }
}

struct PlayHUD: View {
    @ObservedObject var match: Match
    let hp, ammo: Int
    let now: Double
    let seconds: Int
    let score: Int?
    let locked, busy, paused: Bool
    let hurt, flash: Double
    let canShoot: Bool
    let note: String?
    let pause, leave, reload, fire: () -> Void

    var body: some View {
        let color = locked ? ice : .white
        ZStack {
            if !paused {
                DamageLayer(match:match,now:now,hurt:hurt,hp:hp)
                HStack {
                    // Long press on the clock remains usable without motion hardware.
                    Text(String(format:"%02d:%02d",seconds/60,seconds%60)).monospacedDigit()
                        .frame(minWidth:62,minHeight:44).contentShape(Rectangle())
                        .onLongPressGesture(minimumDuration:0.7,perform:pause)
                        .accessibilityAction(named:"พักเกม",pause)
                    Text(match.weapon.title).font(.caption.bold())
                    if let score { Label("\(score)",systemImage:"star.fill").foregroundStyle(ice) }
                    Spacer()
                    TorchControl(match:match)
                }.font(.headline.bold()).shadow(radius:3).opacity(0.5)
                    .padding(.horizontal,14).padding(.top,11)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
                GeometryReader { proxy in
                    let size=proxy.size
                    if let text = busy ? "กำลังเติม" : note {
                        Text(text).padding(10).background(.black.opacity(0.52),in:Capsule())
                            .position(x:size.width/2,y:size.height-55).allowsHitTesting(false)
                    }
                    WeaponControls(size:size,layout:$match.controls,aiming:$match.aiming,
                                   weapon:match.weapon,ammo:ammo,enabled:canShoot && !busy,
                                   color:color,reload:reload,fire:fire,release:match.releaseTrigger)
                }
            } else {
                // In pause the weapon returns to the optical axis. Dock the
                // controls above its sight, with the live camera still visible.
                Color.black.opacity(0.32).ignoresSafeArea().contentShape(Rectangle()).onTapGesture {}
                GeometryReader { proxy in
                    let size=proxy.size
                    let width=min(size.width-24,390)
                    VStack(spacing:0) {
                        VStack(spacing:10) {
                            HStack {
                                Text("พักเกม").font(.headline)
                                Spacer()
                                Text(match.weapon.title).font(.caption.bold()).foregroundStyle(ice)
                            }
                            HStack(spacing:8) {
                                Button(action:pause) {
                                    Label("เล่นต่อ",systemImage:"play.fill")
                                        .font(.headline).frame(maxWidth:.infinity,minHeight:46)
                                        .background(ice,in:RoundedRectangle(cornerRadius:10))
                                        .foregroundStyle(ink)
                                }.disabled(!canShoot && score==nil)
                                Button { match.sound.toggle() } label: {
                                    Image(systemName:match.sound ? "speaker.wave.2.fill":"speaker.slash.fill")
                                        .frame(width:54,height:46)
                                        .background(.white.opacity(0.13),in:RoundedRectangle(cornerRadius:10))
                                }.accessibilityLabel(match.sound ? "ปิดเสียง":"เปิดเสียง")
                                Button("ออกจากเกม",action:leave).font(.subheadline.bold())
                                    .frame(width:96,height:46).foregroundStyle(ember)
                            }
                        }.padding(13).frame(width:width)
                            .background(ink.opacity(0.94),in:RoundedRectangle(cornerRadius:17))
                            .overlay(RoundedRectangle(cornerRadius:17).stroke(ice.opacity(0.65)))
                        Rectangle().fill(ice).frame(width:2,height:15)
                        Circle().fill(ice).frame(width:6,height:6)
                    }.position(x:size.width/2,y:max(67,size.height*0.45-64))
                }.ignoresSafeArea()
            }
        }
    }
}

// Short-lived effects share the game clock, independent of HUD refresh rate.
struct CombatField {
    struct Flight {
        let weapon: Weapon
        let time: Double
        let origin: CGPoint?
        let remote,hit: Bool
    }
    var flights=[Flight]()
    private var hurtEdge: CGFloat?
    private var hurtAt = -10.0
    mutating func damaged(at now:Double,bearing:Double?) {
        hurtAt=now
        if let angle=bearing {
            // -1 denotes the bottom edge, 0/0.5/1 left/front/right.
            hurtEdge = abs(angle)>135 ? -1 : abs(angle)<=45 ? 0.5 : angle<0 ? 0:1
            return
        }
        hurtEdge=flights.last { f in
            let lag=now-f.time-f.weapon.flight
            return f.remote && f.hit && (-0.1...0.25).contains(lag)
        }?.origin.map { min(1,max(0,$0.x)) }
    }
    func edge(at now:Double) -> (CGFloat,Double)? {
        guard let x=hurtEdge, (0..<0.48).contains(now-hurtAt) else { return nil }
        return (x,1-(now-hurtAt)/0.48)
    }
    private var selectedDrop = 0
    func selected(in choices:[Weapon]) -> Weapon { choices[min(selectedDrop,choices.count-1)] }
    mutating func select(_ index:Int) {
        guard hits == 0 && (0..<3).contains(index) else { return }
        selectedDrop=index
    }
    var lastSwap = -10.0
    private(set) var hits=0
    private(set) var struck = -10.0
    private var requested = -10.0
    private var strikeSerial:Int?
    mutating func requestStrike(_ now:Double, serial:Int?=nil) -> Bool {
        guard hits<3, now-requested>(strikeSerial == nil ? 0.65:8) else { return false }
        strikeSerial=serial
        requested=now
        return true
    }
    mutating func confirmStrike(_ now:Double, serial:Int?=nil) -> Bool {
        let timeout:Double
        if let expected=strikeSerial, let serial {
            guard expected == serial else { return false }
            timeout=8
        } else { timeout=0.65 } // Legacy host or local fire.
        guard (0...timeout).contains(now-requested) else { return false }
        strikeSerial=nil
        requested = -10
        strike(now)
        return true
    }
    mutating func strike(_ now:Double) { hits=min(3,hits+1); struck=now }
    private var down=0.0
    mutating func reset() { flights.removeAll(); selectedDrop=0; hits=0; strikeSerial=nil; requested = -10; struck = -10; hurtEdge=nil; lastSwap = -10 }
    mutating func lower(_ z:Double) { down += 0.35*(z-down) }
    func offset(_ age:Double) -> Double {
        max(-0.34,min(0.35,(0.38-down)*0.79))-0.48*pow(max(0,1-(age-8)/0.65),2)
    }
    func centered(_ age:Double) -> Bool { age>=8.65 && abs(offset(age))<=0.075 }
    mutating func record(_ weapon:Weapon,at now:Double,remote:Bool,point:CGPoint?=nil,zoom:CGFloat=1,hit:Bool) {
        guard remote || weapon.group>=6 else { return }
        flights.removeAll { now-$0.time>1.5 }
        if flights.count>=28 { flights.removeFirst() }
        let origin=point.map { CGPoint(x:0.5+($0.x-0.5)*zoom,y:0.5+($0.y-0.5)*zoom) }
        flights.append(Flight(weapon:weapon,time:now,origin:origin,remote:remote,hit:hit))
    }
}

struct FieldOverlay:View {
    let field:CombatField
    let now,age:Double
    let player:Player
    var choose: (Int)->Void = { _ in }
    let swap:()->Void
    @Environment(\.accessibilityReduceMotion) var reduced
    var body:some View {
        GeometryReader { geo in
            Canvas { ctx,size in
                if let (x,alpha)=field.edge(at:now) {
                    let rear=x<0, front=abs(x-0.5)<0.12 || x<0
                    let a=CGPoint(x:front ? size.width/2 : (x<0.5 ? 0:size.width),y:rear ? size.height : front ? 0:size.height/2)
                    let b=CGPoint(x:front ? a.x : a.x+(x<0.5 ? 1:-1)*size.width*0.13,y:rear ? size.height*0.78 : front ? size.height*0.22:a.y)
                    ctx.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(
                        Gradient(colors:[.red.opacity(0.82*alpha),.clear]),startPoint:a,endPoint:b))
                }
                for flight in field.flights {
                    Self.paint(&ctx,size,flight,CGFloat(now-flight.time),reduced:reduced)
                }
            }.allowsHitTesting(false)
            if player.hp>0, let next=player.reserve {
                Button(action:swap) {
                    Label(next.title,systemImage:"arrow.triangle.2.circlepath")
                        .font(.caption.bold()).padding(.horizontal,14).frame(height:44)
                        .background(.black.opacity(0.62),in:Capsule())
                }.foregroundStyle(.white).opacity(0.65).disabled(player.refillAt != nil)
                    .position(x:geo.size.width*0.5,y:geo.size.height-105)
            } else if age>=8 && player.hp>0 {
                let ready=field.centered(age)
                let selected = field.selected(in:player.supplyChoices)
                VStack(spacing:6) {
                    VStack(spacing:1) {
                        Image(uiImage:Plates.image(selected,detail:false))
                            .resizable().scaledToFit().frame(width:110,height:50)
                        Text(ready ? "ยิง \(field.hits)/3" : selected.title)
                            .font(.caption.bold())
                    }.foregroundStyle(.white)
                        .shadow(color:.black,radius:4)
                        .overlay(Capsule().stroke(.orange,lineWidth:2)
                            .opacity(max(0,1-(now-field.struck)/0.25)))
                        .allowsHitTesting(false)
                    if player.supplyChoices.count > 1 {
                        HStack(spacing:6) {
                            ForEach(Array(player.supplyChoices.enumerated()),id:\.offset) { index,item in
                                Button { choose(index) } label: {
                                    Image(uiImage:Plates.image(item,detail:false))
                                        .resizable().scaledToFit().frame(width:57,height:44)
                                        .background(.black.opacity(0.54),in:Capsule())
                                        .overlay(Capsule().stroke(item == selected ? ice : .clear,lineWidth:2))
                                }.buttonStyle(.plain).disabled(field.hits != 0).accessibilityLabel(item.title)
                            }
                        }.offset(y:16)
                    }
                }.position(x:geo.size.width/2,y:geo.size.height*(0.5+field.offset(age))+30)
            }
        }
    }

    static func paint(_ c:inout GraphicsContext,_ size:CGSize,_ f:CombatField.Flight,_ age:CGFloat,reduced:Bool) {
        let flight=CGFloat(f.weapon.flight), burst=f.weapon.group>=6
        guard age>=0,age<flight+(burst ? 0.76:0) else { return }
        let w=size.width,h=size.height
        let x=w*(f.remote && !f.hit ? 0.71:0.5), y=h*(f.remote && !f.hit ? 0.67:0.5)
        func disc(_ px:CGFloat,_ py:CGFloat,_ r:CGFloat,_ color:Color) {
            c.fill(Path(ellipseIn:CGRect(x:px-r,y:py-r,width:2*r,height:2*r)),with:.color(color))
        }
        if age<flight {
            guard f.remote else { return }
            let u=age/flight
            let a=(f.origin?.x ?? 0.5)*w,b=(f.origin?.y ?? 0.5)*h
            func point(_ t:CGFloat)->CGPoint {
                let arc:CGFloat=f.weapon.lob && !reduced ? 0.83*t*(1-t)*h:0
                return CGPoint(x:a+(x-a)*t,y:b+(y-b)*t-arc)
            }
            let head=point(u),r=(burst ? 2.5:0.95)*(1+4*u*u)
            if f.origin != nil && !reduced {
                var path=Path()
                path.move(to:point(max(0,u-0.26))); path.addLine(to:head)
                c.stroke(path,with:.color(.orange.opacity(0.36)),lineWidth:r*2)
                c.stroke(path,with:.color(.yellow),lineWidth:1.3)
                if u<0.34 { disc(a,b,9*(1-u),.orange.opacity(0.75)) }
            }
            disc(head.x,head.y,r,burst ? .black:.white)
            disc(head.x,head.y,r*0.53,burst ? .orange:.yellow)
            return
        }
        let t=(age-flight)/0.76
        let radius=h*(f.remote && f.hit ? 0.29:0.16)
        for i in 0..<14 {
            let a=CGFloat(i)*2.4,d=radius*(0.2+t)*CGFloat(3+i%5)/7
            let dx=cos(a)*d,dy=sin(a)*d
            disc(x+dx,y+dy-radius*t*0.56,radius*(0.18+t*0.28),.gray.opacity(0.24*(1-t)))
            if !reduced { disc(x+dx*2,y+dy*2+t*t*radius,2*(1-t),.yellow) }
        }
        let r=radius*(0.3+min(0.75,t*3))
        let area=CGRect(x:x-r,y:y-r,width:r*2,height:r*2)
        var glow=c
        glow.opacity=max(0,1-t*2)*(reduced ? 0.32:1)
        glow.fill(Path(ellipseIn:area),with:.radialGradient(Gradient(colors:[.white,.yellow,.orange,.red.opacity(0)]),center:CGPoint(x:x,y:y),startRadius:0,endRadius:r))
    }
}
