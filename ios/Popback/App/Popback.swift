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
            if match.page == .scanning || (match.page == .arena && !match.game.drill) {
                CameraFeed(lens: match.camera, ready: match.cameraReady)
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
        .confirmationDialog("ออกจากห้องทั้งสองเครื่อง?", isPresented:$match.confirmLeave, titleVisibility:.visible) {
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
                Text("ต่อ Wi-Fi เดียวกันเพื่อเล่นกับเพื่อน").font(.subheadline).foregroundStyle(.white.opacity(0.76))
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(spacing:13) {
                Button(action:match.host) { Action(title:"สร้างห้อง",symbol:"",color:ice) }
                Button(action:match.scan) { Action(title:"สแกนเข้าห้อง",symbol:"",color:.white) }
                Button { panel = .solo } label: { Action(title:"เล่นคนเดียว",symbol:"",color:ember) }
            }.frame(maxWidth:268)
        }.padding(.horizontal,34)
    }

    private var solo: some View {
        VStack(spacing:12) {
            Text("เล่นคนเดียว").font(.title.bold())
            Button { panel = .training } label: { Action(title:"ฝึกยิงโดรน",symbol:"",color:ice) }
            Button { panel = .menu; match.hostDrill() } label: {
                Action(title:"ฝึกหลบกับ TC27",symbol:"",color:ember)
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
                Text(match.game.drill ? "ฝึกหลบกับ TC27" : "รอเพื่อนเข้าห้อง").font(.title.bold())
                if match.game.drill {
                    Text("ตั้ง TC27 แนวนอน หันกล้องหลังมาหาคุณ").font(.headline)
                    Text("แตะ “สแกนเข้าห้อง” บน TC27 ให้กล้องอ่านรหัสนี้ แล้วถอยมาถือจอระดับอกจนเครื่องสั่น").foregroundStyle(ice)
                } else {
                    Text("ให้อีกเครื่องเลือก “สแกนเข้าห้อง”\nแล้วส่องรหัสนี้").font(.headline)
                }
                Text("ใช้ Wi-Fi เดียวกัน และอนุญาตให้แอปค้นหาอุปกรณ์ในเครือข่ายภายใน").font(.subheadline).foregroundStyle(.white.opacity(0.75))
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

private struct Arena: View {
    @ObservedObject var match: Match
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var game: Duel { match.game }
    private var me: Player { game[match.side] }
    private var foe: Player { game[match.side.other] }

    var body: some View {
        ZStack {
            if game.drill {
                drill
                if game.phase == .finished {
                    TimelineView(.animation(minimumInterval:1/30.0)) { _ in
                        DamageLayer(match:match,now:match.clock,hurt:match.clock-match.hurtTime)
                    }.allowsHitTesting(false)
                }
            } else if let scanner = game.scanning {
                pairing(scanner == match.side)
            } else if game.phase == .live || game.phase == .countdown {
                Blaster(ammo:me.ammo,event:match.effect,stamp:match.effectTime,side:match.side,reducedMotion:reduced)
                    .ignoresSafeArea().allowsHitTesting(false)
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
    }

    @ViewBuilder private var drill: some View {
        if game.scanning != nil, let badge = match.badge {
            HStack(spacing:24) {
                Image(uiImage:badge).interpolation(.none).resizable().scaledToFit()
                    .padding(6).background(.white,in:RoundedRectangle(cornerRadius:14))
                VStack(alignment:.leading,spacing:12) {
                    Text("ยืนยันผู้เล่น").font(.title.bold()).foregroundStyle(ice)
                    Text("หันรหัสนี้เข้าหากล้อง TC27\nถือระดับอก ให้เห็นหัวถึงสะโพก").font(.headline)
                    Text("เมื่อเครื่องสั่น ให้หันจอกลับ").foregroundStyle(.secondary)
                }.fixedSize()
            }.padding(.horizontal,58).padding(.vertical,8)
        } else if game.phase == .lobby || game.phase == .finished {
            let ended = game.phase == .finished
            VStack(spacing:16) {
                Image(systemName:ended ? "flag.checkered" : "checkmark.circle.fill")
                    .font(.system(size:48)).foregroundStyle(ice)
                Text(ended ? "จบรอบฝึก" : "TC27 เห็นคุณแล้ว").font(.largeTitle.bold())
                Text("หลบออกจากกลางภาพ • TC27 ยิงเมื่อคุณอยู่ในเป้า")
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
                    DamageLayer(match:match,now:match.clock,hurt:match.clock-match.hurtTime)
                    VStack(spacing:14) {
                        Label("TC27    •    รอบ \(game.round)",systemImage:"wifi")
                            .font(.headline).foregroundStyle(ice)
                        HStack(spacing:34) {
                            ZStack {
                                Circle().stroke(.white.opacity(0.13),lineWidth:12)
                                Circle().trim(from:0,to:CGFloat(me.hp)/100)
                                    .stroke(accent,style:StrokeStyle(lineWidth:12,lineCap:.round))
                                    .rotationEffect(.degrees(-90))
                                VStack(spacing:3) {
                                    Image(systemName:"heart.fill").foregroundStyle(accent)
                                    Text("\(me.hp)%").font(.system(size:36,weight:.black)).monospacedDigit()
                                }
                            }.frame(width:132,height:132)
                            VStack(alignment:.leading,spacing:8) {
                                Label(drillStatus,systemImage:game.paused ? "pause.circle.fill" : locked ? "scope" : "person.fill")
                                    .font(.title.bold()).foregroundStyle(accent)
                                if hit, let zone = match.lastHit {
                                    Text("\(zone.title)  −\(zone.damage)").foregroundStyle(ember).font(.title2.bold())
                                } else {
                                    Text("กระสุน TC27   \(foe.ammo) / 6").font(.headline).foregroundStyle(.white.opacity(0.75))
                                }
                            }.frame(width:310,alignment:.leading)
                        }
                        HStack(spacing:14) {
                            Button { match.submit(game.paused ? .resume : .pause) } label: {
                                Action(title:game.paused ? "ฝึกต่อ" : "พัก",symbol:game.paused ? "play.fill" : "pause.fill",color:ice)
                            }
                            Button { match.submit(.rescan) } label: {
                                Action(title:"สแกนใหม่",symbol:"qrcode.viewfinder",color:.white)
                            }
                        }.frame(maxWidth:430)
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

    @ViewBuilder private func pairing(_ scanning: Bool) -> some View {
        if scanning {
            VStack(spacing:10) {
                Text("ให้เห็น QR และเพื่อนตั้งแต่หัวถึงสะโพก").font(.headline)
                Image(systemName:"person.crop.rectangle").font(.system(size:98,weight:.ultraLight))
                    .foregroundStyle(ice).opacity(0.78)
                Text("ขยับเข้าใกล้จนอ่านรหัสได้").font(.subheadline)
            }.shadow(color:.black,radius:3)
        } else if let qr = match.badge {
            HStack(spacing:18) {
                Image(uiImage:qr).interpolation(.none).resizable().scaledToFit()
                    .padding(24).background(.white,in:RoundedRectangle(cornerRadius:16))
                VStack(alignment:.leading,spacing:10) {
                    Text("หันจอให้เพื่อน").font(.title2.bold()).foregroundStyle(ice)
                    Text("ถือไว้ระดับอก\nจนรหัสหายไป").font(.headline)
                }.fixedSize()
            }.padding(.vertical,14).padding(.horizontal,72).frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(ink.ignoresSafeArea())
        }
    }

    private var lobby: some View {
        let ended = game.phase == .finished
        let result = game.winner == nil ? "เสมอ!" : (game.winner == match.side ? "คุณชนะ!" : "เพื่อนชนะ")
        return VStack(spacing:12) {
            Text(ended ? result : "จับคู่แล้ว").font(.largeTitle.bold()).foregroundStyle(ice)
            if ended {
                Text("คุณ \(me.hp)%  ·  เพื่อน \(foe.hp)%").font(.title3.bold())
            } else {
                Text("หันกล้องหาเพื่อน • แตะหนึ่งครั้งยิงหนึ่งนัด\nหัว 50   ตัว 25   แขน 15   ขา 12")
                    .multilineTextAlignment(.center).font(.subheadline)
            }
            Text(foe.ready ? "เพื่อนพร้อมแล้ว" : "กำลังรอเพื่อน").foregroundStyle(foe.ready ? ice : .white)
            Button { match.submit(.ready) } label: {
                Action(title:me.ready ? "รออีกเครื่อง" : (match.cameraReady ? (ended ? "เล่นอีก" : "พร้อม") : "เปิดกล้อง…"),
                       symbol:me.ready ? "checkmark" : "play.fill", color:ice)
            }.disabled(me.ready || !match.cameraReady).opacity(me.ready ? 0.6 : 1)
        }.padding(18).frame(width:350)
            .background(.black.opacity(0.74),in:RoundedRectangle(cornerRadius:24))
    }

    private func combat(_ now: Double) -> some View {
        let sight = match.sight
        let fresh = sight.fresh(now)
        let busy = me.refillAt != nil
        return ZStack {
            GeometryReader { proxy in
                if game.active, fresh, let anchor = sight.screenPoint(proxy.size,zoom:match.zoom) {
                    HStack(spacing:6) {
                        Capsule().fill(.white.opacity(0.25)).frame(width:80,height:7)
                            .overlay(alignment:.leading) {
                                Capsule().fill(foe.hp > 25 ? ice : ember).frame(width:0.8*CGFloat(foe.hp))
                            }
                        Text("\(foe.hp)%").font(.caption.bold().monospacedDigit())
                    }.padding(7).background(.black.opacity(0.65),in:Capsule()).position(anchor)
                }
            }.ignoresSafeArea().allowsHitTesting(false)
            PlayHUD(match:match,hp:me.hp,ammo:me.ammo,now:now,
                    seconds:max(0,Int((game.pausedAt ?? match.time)-game.beginAt)),score:nil,
                    locked:game.active && sight.damageZone(now) != .miss,busy:busy,paused:game.paused,
                    hurt:now-match.hurtTime,flash:now-match.effectTime,canShoot:match.cameraReady && game.bothAlive,
                    note:game.active ? nil : "ยกเครื่องขึ้นทั้งคู่",
                    pause:{ match.submit(game.paused ? .resume : .pause) },
                    leave:{ match.confirmLeave = true },reload:{ match.submit(.reload) },fire:match.trigger,
                    rescan:game.active && !busy && !fresh ? { match.submit(.rescan) } : nil)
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

struct DamageLayer: View {
    @ObservedObject var match: Match
    let now: Double
    let hurt: Double
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if hurt >= 0 && hurt < 0.68 {
                RadialGradient(colors:[Color.red.opacity(0.12),Color.red.opacity(0.26),Color.red.opacity(0.84)],
                               center:.center,startRadius:16,endRadius:size.height*0.66)
                    .opacity((1-hurt/0.68)*(reduce ? 0.52 : 1))
            }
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
    var rescan: (() -> Void)? = nil

    private func ring(_ icon:String, size:CGFloat = 46) -> some View {
        Image(systemName:icon).font(.system(size:size*0.39,weight:.bold))
            .frame(width:size,height:size).background(.black.opacity(0.32),in:Circle())
            .overlay(Circle().stroke(.white.opacity(0.88),lineWidth:1.5))
    }
    private func gauge(_ value:Int, _ maximum:Int, _ tint:Color) -> some View {
        Capsule().fill(.black.opacity(0.48)).frame(width:10,height:98)
            .overlay(alignment:.bottom) { Capsule().fill(tint).frame(width:6,height:94*CGFloat(value)/CGFloat(maximum)).padding(2) }
            .overlay(Capsule().stroke(.white.opacity(0.68)))
    }
    var body: some View {
        let color = locked ? ice : .white
        ZStack {
            DamageLayer(match:match,now:now,hurt:hurt)
            if match.aiming {
                Circle().stroke(color.opacity(0.7),lineWidth:1.5).frame(width:78,height:78)
                    .shadow(radius:3).allowsHitTesting(false)
            }
            Image(systemName:"scope").font(.system(size:match.aiming ? 27 : 35)).foregroundStyle(color).shadow(radius:2)
                .scaleEffect(flash >= 0 && flash < 0.10 && !busy ? 1.22 : 1)
            VStack(spacing:0) {
                HStack {
                    Button { match.setTorch(false); pause() } label: { ring("pause.fill") }.accessibilityLabel("พักเกม")
                    Text(String(format:"%02d:%02d",seconds/60,seconds%60)).monospacedDigit()
                    if let score { Label("\(score)",systemImage:"star.fill").foregroundStyle(ice) }
                    Spacer()
                    Button { match.setTorch(!match.torch) } label: {
                        ring(match.torch ? "flashlight.on.fill" : "flashlight.off.fill").foregroundStyle(match.torch ? ice : .white)
                    }.accessibilityLabel(match.torch ? "ปิดไฟฉาย" : "เปิดไฟฉาย")
                        .disabled(!match.torchAvailable).opacity(match.torchAvailable ? 1 : 0.4)
                }.font(.headline.bold()).shadow(radius:3)
                HStack(alignment:.top) {
                    VStack(spacing:6) {
                        Text("\(hp)%").monospacedDigit()
                        gauge(hp,100,hp > 25 ? ice : .red)
                    }.frame(width:46)
                    Spacer()
                    VStack(spacing:6) {
                        Text("\(ammo)/6").monospacedDigit()
                        gauge(ammo,6,busy ? ember : .white)
                    }.frame(width:46)
                }.font(.system(size:16,weight:.black)).shadow(color:.black,radius:2).padding(.top,12)
                Spacer()
            }.padding(.horizontal,14).padding(.top,11)
            VStack {
                Spacer()
                HStack(spacing:10) {
                    Button { match.aiming.toggle() } label: {
                        Text(match.aiming ? "1.5×" : "เล็ง").font(.title3.bold())
                            .frame(width:76,height:76)
                            .foregroundStyle(match.aiming ? ink : .white)
                            .background(match.aiming ? ice : .black.opacity(0.32),in:Circle())
                            .overlay(Circle().stroke(.white.opacity(0.9),lineWidth:1.5))
                    }.accessibilityLabel(match.aiming ? "กลับมุมปกติ" : "เล็งขยาย 1.5 เท่า")
                    Button(action:reload) { ring("arrow.clockwise",size:52) }
                        .accessibilityLabel("รีโหลด").disabled(busy || ammo == 6 || !canShoot)
                    Spacer()
                    if let rescan {
                        Button("สแกนเพื่อนใหม่",action:rescan).padding(10).background(.black.opacity(0.52),in:Capsule())
                    } else if let text = busy ? "กำลังเติม" : note {
                        Text(text).padding(10).background(.black.opacity(0.52),in:Capsule())
                    }
                    Spacer()
                    Button(action:fire) {
                        Text("ยิง").font(.title2.bold()).frame(width:90,height:90)
                            .background(.black.opacity(0.26),in:Circle()).overlay(Circle().stroke(color,lineWidth:2))
                    }.disabled(!canShoot || busy).opacity(busy ? 0.46 : 1)
                }.padding(.horizontal,43).padding(.bottom,26)
            }
            if paused {
                Color.black.opacity(0.8).ignoresSafeArea().contentShape(Rectangle()).onTapGesture {}
                VStack(spacing:12) {
                    Text("พักเกม").font(.title.bold())
                    Button(action:pause) { Action(title:"เล่นต่อ",symbol:"",color:ice) }.disabled(!canShoot && score == nil)
                    Button { match.sound.toggle() } label: {
                        Action(title:match.sound ? "ปิดเสียง" : "เปิดเสียง",symbol:match.sound ? "speaker.slash.fill" : "speaker.wave.2.fill",color:.white)
                    }
                    Button("ออกจากเกม",action:leave).frame(height:44).foregroundStyle(ember)
                }.frame(width:240)
            }
        }
    }
}
