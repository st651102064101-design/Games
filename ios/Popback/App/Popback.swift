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
                    if value == .inactive && match.game.drill { match.submit(.pause) }
                }
        }
    }
}

private struct Root: View {
    private enum Panel { case menu, tutorial, credits, training }
    @AppStorage("seenDuelGuideV2") private var seenGuide = false
    @State private var panel: Panel = .menu

    @ObservedObject var match: Match

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.05,green:0.16,blue:0.18),ink,.black],
                           startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
            if match.page == .scanning || (match.page == .arena && !match.game.drill) {
                CameraFeed(lens: match.camera, ready: match.cameraReady).ignoresSafeArea()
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
                } else { home }
            case .hosting: host
            case .scanning: scanner
            case .connecting: waiting
            case .arena: Arena(match: match)
            case .error: errorPage
            }
            if match.page != .home {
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
        .fontDesign(.rounded)
        .foregroundStyle(.white)
        .buttonStyle(.plain)
        .confirmationDialog("ออกจากห้องทั้งสองเครื่อง?", isPresented:$match.confirmLeave, titleVisibility:.visible) {
            Button("ออกจากห้อง", role:.destructive) { match.leave() }
            Button("เล่นต่อ", role:.cancel) {}
        }
    }

    private var home: some View {
        HStack(spacing: 18) {
            VStack(alignment:.leading,spacing:10) {
                HStack(spacing:8) {
                    Image(systemName:"scope").foregroundStyle(ice)
                    Text("LASER TAG    /    1 V 1").tracking(2.2).font(.caption.bold())
                }
                HStack(spacing:0) {
                    Text("POP").foregroundStyle(ice)
                    Text("BACK")
                }
                .font(.system(size:64,weight:.black,design:.rounded).italic())
                .lineLimit(1).minimumScaleFactor(0.54)
                Text("แตะยิงได้พร้อมกัน  •  กระสุนเติมเอง").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Text("iPhone และ Android ใช้ Wi-Fi เดียวกัน\nเล่นในที่โล่ง ยืนอยู่กับที่ ไม่ต้องวิ่ง").font(.subheadline).foregroundStyle(.white.opacity(0.75))
                HStack(spacing: 9) {
                    Button { panel = .tutorial } label: {
                        Label("วิธีเล่น", systemImage: "play.circle.fill")
                            .padding(.horizontal, 13).frame(height: 46)
                            .background(ice.opacity(0.15),in: Capsule())
                    }.foregroundStyle(ice)
                    Button { panel = .credits } label: {
                        HStack(spacing: 7) {
                            Portrait().frame(width: 30,height: 30).clipShape(Circle())
                            Text("ผู้สร้าง")
                        }.padding(.horizontal, 11).frame(height: 46)
                            .background(.white.opacity(0.1),in: Capsule())
                    }.accessibilityLabel("ผู้สร้าง Kriangkrai Khongmueang")
                }.font(.subheadline.bold())
            }.frame(maxWidth:.infinity,alignment:.leading)
            VStack(spacing:10) {
                Button(action:match.host) { Action(title:"สร้างห้อง",symbol:"qrcode",color:ice) }
                Button(action:match.scan) { Action(title:"สแกนเข้าห้อง",symbol:"qrcode.viewfinder",color:.white) }
                Button { panel = .training } label: {
                    Action(title:"ฝึกเดี่ยว AR",symbol:"scope",color:Color(red:0.71,green:0.86,blue:1))
                }
                Button(action:match.hostDrill) {
                    Action(title:"ฝึกหลบกับ TC27",symbol:"figure.run",color:ember)
                }
                Text("ภาพจากกล้องอยู่ในเครื่องคุณ").font(.caption).foregroundStyle(.white.opacity(0.72))
            }.frame(maxWidth:270)
        }.padding(.horizontal,36)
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
        Label(title,systemImage:symbol).font(.headline.bold())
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
            } else if let scanner = game.scanning {
                pairing(scanner == match.side)
            } else if game.phase == .live || game.phase == .countdown {
                Blaster(ammo:me.ammo,event:match.effect,stamp:match.effectTime,side:match.side,reducedMotion:reduced)
                    .ignoresSafeArea().allowsHitTesting(false)
                TimelineView(.animation(minimumInterval:1.0/30)) { _ in
                    if game.phase == .countdown {
                        Text("\(max(1,Int(ceil(game.beginAt-match.time))))")
                            .font(.system(size:90,weight:.black)).foregroundStyle(ice).shadow(radius:8)
                    } else {
                        combat(match.clock)
                    }
                }
            } else { lobby }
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
                Text("\(max(1,Int(ceil(game.beginAt-match.time))))")
                    .font(.system(size:96,weight:.black)).foregroundStyle(ice)
            }
        } else {
            TimelineView(.animation(minimumInterval:1.0/20)) { _ in
                let hit = match.clock-match.hurtTime < 0.8
                let locked = game.active && game.tracking == .locked
                let accent = locked || hit ? ember : ice
                ZStack {
                    if hit {
                        RadialGradient(colors:[.clear,ember.opacity(0.4)],center:.center,startRadius:60,endRadius:400)
                            .ignoresSafeArea()
                    }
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
        let zone: HitZone = game.active ? sight.damageZone(now) : .miss
        let color = zone == .miss ? Color.white : ice
        let busy = me.refillAt != nil
        let age = now-match.effectTime
        let hurt = now-match.hurtTime
        return ZStack {
            GeometryReader { proxy in
                let size = proxy.size
                let center = CGPoint(x:size.width/2,y:size.height/2)
                if hurt < 0.65 {
                    RadialGradient(colors:[.clear, ember.opacity(0.62*(1-hurt/0.65))],
                                   center:.center,startRadius:50,endRadius:size.width/2)
                    Label("\(me.hp)%",systemImage:"heart.fill").font(.title3.bold())
                        .shadow(radius:4).position(x:center.x,y:center.y+70)
                }
                if game.active, sight.fresh(now), let anchor = sight.screenPoint(size) {
                    HStack(spacing:7) {
                        Capsule().fill(.white.opacity(0.25)).frame(width:82,height:8)
                            .overlay(alignment:.leading) {
                                Capsule().fill(foe.hp > 25 ? ice : ember).frame(width:0.82*CGFloat(foe.hp))
                                    .animation(.easeOut(duration:0.13),value:foe.hp)
                            }
                        Text("\(foe.hp)%").font(.caption.bold().monospacedDigit())
                    }.padding(.horizontal,9).padding(.vertical,5)
                        .background(.black.opacity(0.76),in:Capsule()).position(anchor)
                }
                if case .fire(_, let hit) = match.effect, age < 0.46 {
                    if age < 0.12 && !reduced {
                        Path { p in
                            p.move(to:CGPoint(x:center.x+size.height*0.12,y:center.y+size.height*0.126))
                            p.addLine(to:center)
                        }.stroke(ice,lineWidth:3).shadow(color:ice,radius:7)
                    }
                    if game.active && hit != .miss && age >= 0.14 {
                        Text("\(hit.title) −\(hit.damage)").font(.headline.bold()).foregroundStyle(ice)
                            .shadow(color:.black,radius:2).position(x:center.x+76,y:center.y-age*65)
                    }
                }
                Image(systemName:"scope").font(.system(size:40,weight:.medium)).foregroundStyle(color)
                    .shadow(color:.black.opacity(0.75),radius:2).position(center)
            }.ignoresSafeArea().allowsHitTesting(false)
            VStack {
                Spacer()
                HStack(alignment:.bottom) {
                    Button { match.submit(.reload) } label: {
                        VStack {
                            Text("\(me.ammo) / 6").font(.title3.bold().monospacedDigit())
                            Image(systemName:"arrow.clockwise").font(.title2)
                        }.frame(width:80,height:80).background(.black.opacity(0.66),in:Circle())
                    }.accessibilityLabel("รีโหลด").disabled(busy || me.ammo == 6)
                    Spacer()
                    if busy {
                        Label("กำลังเติม",systemImage:"arrow.clockwise").padding(12).background(.black.opacity(0.7),in:Capsule())
                    } else if !game.active {
                        Label("ยกมือถือขึ้นทั้งสองเครื่อง",systemImage:"iphone.landscape")
                            .padding(12).background(.black.opacity(0.7),in:Capsule())
                    } else if !sight.fresh(now) {
                        Button { match.submit(.rescan) } label: {
                            Label(sight.crowded ? "มีคนบัง • สแกนใหม่" : "สแกนเพื่อนใหม่",systemImage:"qrcode.viewfinder")
                                .padding(12).background(.black.opacity(0.7),in:Capsule())
                        }
                    }
                    Spacer()
                    Button(action:match.trigger) {
                        Text("ยิง").font(.title2.bold()).frame(width:92,height:92)
                            .foregroundStyle(color).background(.black.opacity(0.6),in:Circle())
                            .overlay(Circle().stroke(color,lineWidth:3))
                    }.disabled(!game.bothAlive || busy || !match.cameraReady).opacity(busy ? 0.48 : 1)
                }.padding(.horizontal,20).padding(.bottom,16)
            }
        }
    }
}
