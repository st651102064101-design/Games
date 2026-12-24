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
                }
        }
    }
}

private struct Root: View {
    private enum Panel { case menu, tutorial, credits, training }
    @AppStorage("seenDuelGuide") private var seenGuide = false
    @State private var panel: Panel = .menu

    @ObservedObject var match: Match

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red:0.05,green:0.16,blue:0.18),ink,.black],
                           startPoint:.topLeading,endPoint:.bottomTrailing).ignoresSafeArea()
            if match.page == .scanning || match.page == .arena {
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
                            if match.page == .arena && match.game.phase == .live {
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
                Text("เล็งตรงลำตัว  •  รับแล้วสวนกลับ").font(.headline).lineLimit(1).minimumScaleFactor(0.7)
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
                Text("รอเพื่อนเข้าห้อง").font(.title.bold())
                Text("ให้อีกเครื่องเลือก “สแกนเข้าห้อง”\nแล้วส่องรหัสนี้").font(.headline)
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
            if game.phase == .live || game.phase == .countdown {
                Blaster(ammo:me.ammo,event:match.effect,stamp:match.effectTime,side:match.side,reducedMotion:reduced)
                    .ignoresSafeArea().allowsHitTesting(false)
                TimelineView(.animation(minimumInterval:1.0/30)) { _ in
                    let now = match.time
                    if game.phase == .countdown {
                        Text("\(max(1, Int(ceil(game.beginAt - now))))")
                            .font(.system(size:90,weight:.black)).foregroundStyle(ice).shadow(radius:8)
                    } else {
                        combat(now)
                    }
                }
            } else {
                lobby
            }
        }
    }

    private var lobby: some View {
        let ended = game.phase == .finished
        return VStack(spacing:12) {
            Text(ended ? (game.winner == match.side ? "คุณชนะ!" : "เพื่อนชนะ") : "จับคู่แล้ว")
                .font(.largeTitle.bold()).foregroundStyle(ice)
            if ended {
                Text("คุณ \(me.hp)  ·  เพื่อน \(foe.hp)").font(.title3.bold())
            } else {
                Text("เล็งให้เป้าเป็นสีฟ้าแล้วกดยิง\nถ้าถูกยิง ให้รอปุ่ม “สวน” เปลี่ยนเป็นสีฟ้า")
                    .multilineTextAlignment(.center).font(.subheadline)
            }
            Text(foe.ready ? "เพื่อนพร้อมแล้ว" : "กำลังรอเพื่อน").foregroundStyle(foe.ready ? ice : .white)
            Button { match.submit(.ready) } label: {
                Action(title:me.ready ? "รออีกเครื่อง" : (match.cameraReady ? (ended ? "เล่นอีก" : "พร้อม") : "เปิดกล้อง…"),
                       symbol:me.ready ? "checkmark" : "play.fill", color:ice)
            }.disabled(me.ready || !match.cameraReady).opacity(me.ready ? 0.6 : 1)
        }.padding(18).frame(width:330)
            .background(.black.opacity(0.74),in:RoundedRectangle(cornerRadius:24))
    }

    private func health(_ label: String, _ hp: Int, _ color: Color) -> some View {
        HStack(spacing:6) {
            Text(label).font(.subheadline.bold())
            ForEach(0..<5,id:\.self) { i in
                Capsule().fill(i < hp ? color : .black.opacity(0.6)).frame(maxWidth:24).frame(height:8)
            }
        }.padding(.horizontal,12).frame(height:36)
            .background(.black.opacity(0.48),in:Capsule())
    }

    private func combat(_ now: Double) -> some View {
        let lock = match.sight.valid(match.clock)
        let incoming = game.incoming
        let defending = incoming?.target == match.side
        let waiting = incoming?.target == match.side.other
        let open = defending && (incoming?.canReturn(now) == true)
        let color = defending ? (open ? ice : ember) : (lock ? ice : Color.white)
        let busy = me.refillAt != nil
        let progress = incoming.map { max(0,min(1,($0.expires-now)/1.35)) } ?? 0
        let label = waiting ? "รอ" : (defending ? (open ? "สวน" : "รอ") : (me.ammo == 0 ? "เติม" : "ยิง"))
        let age = match.clock - match.effectTime
        return ZStack {
            effects(age)
            ZStack {
                if defending {
                    Circle().stroke(.white.opacity(0.66),lineWidth:1.5).frame(width:68,height:68)
                    Circle().trim(from:0,to:progress).stroke(color,style:StrokeStyle(lineWidth:4,lineCap:.round))
                        .rotationEffect(.degrees(-90)).frame(width:108,height:108)
                }
                Image(systemName:"scope").font(.system(size:40,weight:.medium)).foregroundStyle(color)
                    .shadow(color:.black.opacity(0.75),radius:2)
            }
            .frame(maxWidth:.infinity, maxHeight:.infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            VStack {
                HStack(spacing:12) {
                    health("คุณ",me.hp,ice)
                    Spacer()
                    Text("R\(game.round)").font(.subheadline.bold()).shadow(radius:4)
                    Spacer()
                    health("เพื่อน",foe.hp,ember)
                }.padding(.horizontal,65).padding(.top,12)
                Spacer()
                HStack(alignment:.bottom) {
                    VStack(alignment:.leading,spacing:6) {
                        Text("\(me.ammo) / 6").font(.title2.bold().monospacedDigit()).shadow(radius:3)
                        Button { match.submit(.reload) } label: {
                            if busy { ProgressView().tint(ice).frame(width:52,height:52) }
                            else { Symbol(name:"arrow.clockwise") }
                        }.accessibilityLabel("รีโหลด").disabled(busy || me.ammo == 6 || incoming != nil)
                    }.frame(width:90)
                    Spacer()
                    if defending || waiting || match.sight.crowded || busy {
                        Text(defending ? (open ? "กดสวนเลย" : "รอสีฟ้า") : (waiting ? "รอผล" : (busy ? "รีโหลด" : "ให้เหลือคนเดียวในภาพ")))
                            .font(.headline).padding(.horizontal,14).padding(.vertical,7)
                            .background(.black.opacity(0.67),in:Capsule())
                    }
                    Spacer()
                    Button(action:match.trigger) {
                        VStack(spacing:2) {
                            Image(systemName:defending ? "shield.fill" : "scope").font(.title2)
                            Text(label).bold()
                        }
                        .frame(width:86,height:86)
                        .foregroundStyle(open ? ink : color)
                        .background(open ? ice : .black.opacity(0.6),in:Circle())
                        .overlay(Circle().stroke(color,lineWidth:3))
                    }.disabled(waiting || (defending && !open) || busy || !match.cameraReady)
                }.padding(.horizontal,20).padding(.bottom,16)
            }
        }
    }

    @ViewBuilder private func effects(_ age: Double) -> some View {
        let event = match.effect
        let mine = match.side
        if age < 0.38 {
            switch event {
            case .fire(let who, _), .reflect(let who):
                if age < 0.15 {
                    GeometryReader { proxy in
                        let size = proxy.size
                        let center = CGPoint(x:size.width/2,y:size.height/2)
                        let tip = CGPoint(x:center.x+size.height*0.12,y:center.y+size.height*0.126)
                        Path { p in
                            p.move(to:who == mine ? tip : CGPoint(x:center.x,y:center.y-size.height*0.12))
                            p.addLine(to:center)
                        }.stroke(who == mine ? ice : ember,lineWidth:3).shadow(color:ice,radius:7)
                    }.ignoresSafeArea().allowsHitTesting(false)
                }
                if event == .reflect(mine.other) {
                    Color.orange.opacity(0.22).ignoresSafeArea().allowsHitTesting(false)
                }
            case .impact(let victim):
                if victim == mine {
                    Color.orange.opacity(0.27*(1-age/0.38)).ignoresSafeArea().allowsHitTesting(false)
                } else {
                    Image(systemName:"checkmark.circle.fill").font(.largeTitle).foregroundStyle(ice).offset(y:-60)
                }
            default: EmptyView()
            }
        }
    }
}
