import SwiftUI
import ImageIO

// Product images are rendered from the meshes used in play. Keep the 40
// full-size plates on disk and cache only presentation-sized decodes.
private enum Plates {
    static let cache: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 9 * 1024 * 1024
        return cache
    }()
    static func image(_ item: Weapon, detail: Bool) -> UIImage {
        let key = "\(item.rawValue)-\(detail)" as NSString
        if let image = cache.object(forKey:key) { return image }
        let url = Bundle.main.bundleURL.appendingPathComponent("Sidearm/Armory/\(item.rawValue).png")
        guard let source = CGImageSourceCreateWithURL(url as CFURL,nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source,0,[
                kCGImageSourceCreateThumbnailFromImageAlways:true,
                kCGImageSourceThumbnailMaxPixelSize:detail ? 760 : 380,
                kCGImageSourceShouldCacheImmediately:true
              ] as CFDictionary) else { return UIImage() }
        let image = UIImage(cgImage:cg)
        cache.setObject(image,forKey:key,cost:cg.bytesPerRow*cg.height)
        return image
    }
}

struct WeaponPicker: View {
    @ObservedObject var match: Match
    @State private var showing = false

    var body: some View {
        Button { showing = true } label: {
            HStack(spacing:8) {
                Image(uiImage:Plates.image(match.weapon,detail:false))
                    .resizable().scaledToFit().frame(width:67,height:38)
                Text(match.weapon.title).font(.headline.bold())
                Text("\(match.weapon.capacity) "+(match.weapon.lob ? "ลูก":"นัด")).foregroundStyle(.white.opacity(0.7)).font(.subheadline)
                Spacer(minLength:0)
                Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(ice)
            }.lineLimit(1).minimumScaleFactor(0.68)
                .padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:48)
                .foregroundStyle(.white).background(.white.opacity(0.12),in:RoundedRectangle(cornerRadius:14))
                .overlay(RoundedRectangle(cornerRadius:14).stroke(ice.opacity(0.36)))
        }
        .accessibilityLabel("เลือกอาวุธ \(match.weapon.title) \(match.weapon.capacity) "+(match.weapon.lob ? "ลูก" : "นัด"))
        .fullScreenCover(isPresented:$showing) {
            Armory(match:match, close:{ showing=false }) { item in
                if match.page == .arena { match.submit(.equip(weapon:item)) }
                else { match.weapon=item }
                showing=false
            }.preferredColorScheme(.dark).statusBarHidden()
        }
    }
}

struct Armory: View {
    private let groups = ["ทั้งหมด","ปืนพก","ปืนกลมือ","ไรเฟิล","ลูกซอง","สไนเปอร์","ปืนกลหนัก","เครื่องยิง","ระเบิด"]
    @State private var selected: Weapon
    @State private var filter = 0
    @State private var trying = false
    private let match: Match
    private var soundOn: Bool { match.sound }
    private let close: () -> Void
    private let equip: (Weapon) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(match:Match,close:@escaping ()->Void,equip:@escaping (Weapon)->Void) {
        _selected=State(initialValue:match.weapon)
        self.match=match
        self.close=close
        self.equip=equip
    }

    private var choices:[Weapon] {
        Weapon.allCases.filter { filter == 0 || $0.group == filter-1 }
    }

    var body: some View {
        GeometryReader { g in
            let small=g.size.height < 360
            let pad:CGFloat=small ? 10:16
            let left=max(0,g.size.width-3*pad)*0.42
            VStack(spacing:small ? 6:11) {
                HStack(spacing:12) {
                    Button(action:close) {
                        Image(systemName:"xmark").font(.headline).frame(width:42,height:42)
                            .background(.white.opacity(0.1),in:Circle())
                    }.accessibilityLabel("ปิดคลังอาวุธ")
                    Text("คลังอาวุธ").font(.system(size:small ? 21:25,weight:.bold))
                    Text("\(choices.count)").font(.headline.monospacedDigit())
                        .foregroundStyle(ice).padding(.horizontal,11).padding(.vertical,4)
                        .background(ice.opacity(0.12),in:Capsule())
                    Spacer()
                    Button { trying=true } label: {
                        Label("ลองยิง",systemImage:"play.fill")
                            .font(.subheadline.bold()).foregroundStyle(ink)
                            .padding(.horizontal,small ? 11:17).frame(height:40)
                            .background(ice,in:Capsule())
                    }.accessibilityLabel("ลองยิง")
                    Button { match.preview(selected,listen:true) } label: {
                        Label(soundOn ? "ฟังเสียง" : "ปิดเสียงอยู่",systemImage:soundOn ? "waveform" : "speaker.slash")
                            .font(.subheadline.bold()).foregroundStyle(soundOn ? ice : .gray)
                            .padding(.horizontal,small ? 11:17).frame(height:40)
                            .background(.white.opacity(0.07),in:Capsule())
                    }.disabled(!soundOn)
                }.lineLimit(1).minimumScaleFactor(0.72).frame(height:small ? 39:46)
                HStack(alignment:.top,spacing:pad) {
                    VStack(spacing:small ? 7:11) {
                        feature(compact:small)
                        Button { equip(selected) } label: {
                            Label("ใช้อาวุธนี้",systemImage:"checkmark")
                                .font(.headline.bold()).foregroundStyle(ink)
                                .frame(maxWidth:.infinity,minHeight:small ? 43:51)
                                .background(ice,in:RoundedRectangle(cornerRadius:15))
                        }.accessibilityLabel("ใช้อาวุธ \(selected.title)")
                    }.frame(width:left)
                    VStack(spacing:8) {
                        filters
                        grid(width:g.size.width-left-3*pad,available:g.size.height-(small ? 103:127))
                    }.frame(maxWidth:.infinity)
                }
            }.padding(.horizontal,pad).padding(.vertical,small ? 6:12)
        }
        .background(LinearGradient(colors:[Color(red:0.045,green:0.093,blue:0.121),ink],
                                   startPoint:.top,endPoint:.bottom).ignoresSafeArea())
        .buttonStyle(.plain).foregroundStyle(.white)
        .onDisappear { match.stopPreview() }
        .onChange(of:selected) { _,_ in match.stopPreview() }
        .fullScreenCover(isPresented:$trying) {
            WeaponRange(match:match,item:selected).preferredColorScheme(.dark).statusBarHidden()
        }
    }

    private func feature(compact:Bool) -> some View {
        let font:CGFloat = compact ? 24:32
        return VStack(spacing:0) {
            HStack(alignment:.firstTextBaseline) {
                Text(selected.title).font(.system(size:font,weight:.black,design:.rounded))
                Spacer(minLength:6)
                Text(groups[selected.group+1]).foregroundStyle(ice).font(.subheadline.bold())
            }.lineLimit(1).minimumScaleFactor(0.6)
            GeometryReader { geo in
                ZStack {
                    let plateHeight=min(geo.size.height,geo.size.width*328/760)
                    Ellipse().fill(.black.opacity(0.48)).blur(radius:10)
                        .frame(width:geo.size.width*0.78,height:plateHeight*0.11)
                        .offset(y:plateHeight*0.38)
                    Image(uiImage:Plates.image(selected,detail:true))
                        .resizable().scaledToFit()
                        .shadow(color:.black.opacity(0.6),radius:6,y:8)
                        .id(selected).transition(.opacity.combined(with:.scale(scale:0.95)))
                }.frame(width:geo.size.width,height:geo.size.height)
            }
            HStack(spacing:1) {
                stat(String(selected.capacity),selected.lob ? "จำนวน" : "กระสุน")
                divider
                stat(String(selected.power),"พลัง")
                divider
                stat(selected.lob ? "ปา" : String(Int((60000.0/Double(selected.intervalMS)).rounded())),
                     selected.lob ? "ทีละลูก" : "นัด/นาที")
            }.frame(height:compact ? 42:53)
            .padding(.vertical,compact ? 4:8)
            .background(.black.opacity(0.25),in:RoundedRectangle(cornerRadius:12))
        }.padding(compact ? 11:16)
            .background(GeometryReader { geo in
                RadialGradient(colors:[Color(red:0.29,green:0.38,blue:0.42),
                                       Color(red:0.113,green:0.19,blue:0.23),
                                       Color(red:0.057,green:0.114,blue:0.15)],
                               center:UnitPoint(x:0.48,y:0.39),startRadius:0,
                               endRadius:max(geo.size.width,geo.size.height)*0.63)
            })
            .clipShape(RoundedRectangle(cornerRadius:19))
            .overlay(RoundedRectangle(cornerRadius:19).stroke(.white.opacity(0.14)))
    }

    private var divider:some View { Rectangle().fill(.white.opacity(0.16)).frame(width:1,height:28) }
    private func stat(_ value:String,_ label:String) -> some View {
        VStack(spacing:0) {
            Text(value).font(.system(size:20,weight:.heavy,design:.rounded).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.74))
        }.lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity)
    }

    private var filters:some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal,showsIndicators:false) {
                HStack(spacing:7) {
                    ForEach(groups.indices,id:\.self) { j in
                        Button {
                            filter=j
                            if j>0, selected.group != j-1, let first=choices.first { selected=first }
                            withAnimation(reduced ? nil : .easeOut(duration:0.18)) { reader.scrollTo(j,anchor:.center) }
                        } label: {
                            Text(groups[j]).font(.subheadline.bold()).foregroundStyle(filter==j ? ink:.white)
                                .padding(.horizontal,15).frame(height:36)
                                .background(filter==j ? ice:.white.opacity(0.09),in:Capsule())
                        }.id(j).accessibilityAddTraits(filter==j ? .isSelected : [])
                    }
                }
            }.frame(height:38)
        }
    }

    private func grid(width:CGFloat,available:CGFloat) -> some View {
        let count=width>=525 ? 3:2
        let columns=Array(repeating:GridItem(.flexible(),spacing:9),count:count)
        // Keep two complete rows visible, including the selection mark.
        let height=max(83,min(161,(width/CGFloat(count))*0.65,(available-17)/2))
        return ScrollViewReader { reader in
            ScrollView {
                LazyVGrid(columns:columns,spacing:9) {
                    ForEach(choices,id:\.self) { gun in
                        let active = selected == gun
                        Button {
                            withAnimation(reduced ? nil:.easeOut(duration:0.15)) { selected=gun }
                        } label: {
                            VStack(spacing:1) {
                                Image(uiImage:Plates.image(gun,detail:false)).resizable().scaledToFit()
                                    .frame(maxWidth:.infinity,maxHeight:.infinity)
                                HStack(spacing:4) {
                                    Text(gun.title).bold()
                                    Spacer(minLength:1)
                                    if active { Image(systemName:"checkmark.circle.fill").foregroundStyle(ice) }
                                    else { Text("\(gun.capacity)").foregroundStyle(.white.opacity(0.62)) }
                                }.font(.subheadline).lineLimit(1).minimumScaleFactor(0.72)
                            }.padding(.horizontal,11).padding(.vertical,8).frame(height:height)
                                .background(active ? ice.opacity(0.12) : .white.opacity(0.075),in:RoundedRectangle(cornerRadius:14))
                                .overlay(RoundedRectangle(cornerRadius:14).strokeBorder(active ? ice:.white.opacity(0.1),
                                                                                       lineWidth:active ? 2:1))
                        }.id(gun).accessibilityLabel(gun.title).accessibilityAddTraits(active ? .isSelected : [])
                    }
                }.padding(.bottom,8)
            }
            .onAppear { reader.scrollTo(selected,anchor:.top) }
            .onChange(of:filter) { _,_ in if let first=choices.first { reader.scrollTo(first,anchor:.top) } }
        }
    }
}

// This is a separate local magazine. There is no Action/Request path here,
// even when the catalog was opened from a multiplayer lobby.
private struct WeaponRange: View {
    let match: Match
    let item: Weapon
    private let background: UIImage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var player: Player
    @State private var layout = ControlLayout()
    @State private var aiming = false
    @State private var walking = false
    @State private var sprint = false
    @State private var inspect = 0
    @State private var effect: Effect?
    @State private var stamp: Double = 0
    @State private var shots = 0
    @State private var field=CombatField()

    init(match: Match,item: Weapon) {
        self.match=match
        self.item=item
        _player=State(initialValue:Player(weapon:item,ammo:item.capacity))
        let url=Bundle.main.bundleURL.appendingPathComponent("Sidearm/range.jpg")
        background=UIImage(contentsOfFile:url.path) ?? UIImage()
    }

    var body: some View {
        ZStack {
            TimelineView(.animation(minimumInterval:1.0/60,paused:phase != .active)) { _ in
                let now=GameClock.now
                ZStack {
                    GeometryReader { proxy in
                        let size=proxy.size
                        Image(uiImage:background)
                            .resizable().scaledToFill().frame(width:size.width,height:size.height)
                            .clipped().overlay { impacts(now) }
                            .scaleEffect(aiming ? 1.5:1)
                            .animation(reduced ? nil:.easeOut(duration:0.16),value:aiming)
                    }
                    Blaster(ammo:player.ammo,event:effect,stamp:stamp,side:.host,
                            reducedMotion:reduced,carbine:item.long,aiming:aiming,weapon:item,
                            walking:walking,inspect:inspect,sprint:sprint,paused:phase != .active,time:now)
                }
            }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
            GeometryReader { proxy in
                WeaponControls(size:proxy.size,layout:$layout,aiming:$aiming,
                               weapon:item,ammo:player.ammo,
                               enabled:phase == .active && player.refillAt == nil,
                               color:.white,reload:reload,fire:fire,release:match.releaseTrigger)
            }
            VStack {
                HStack(spacing:10) {
                    Button { dismiss() } label: {
                        Image(systemName:"xmark").frame(width:44,height:44)
                            .background(.black.opacity(0.66),in:Circle())
                    }.accessibilityLabel("ปิดการลองยิง")
                    HStack(spacing:10) {
                        Text("ลองยิง").foregroundStyle(ice)
                        Text(item.title)
                    }.padding(.horizontal,16).frame(height:44).background(.black.opacity(0.66),in:Capsule())
                    Spacer()
                    if item == .mini && !reduced {
                        Button {
                            walking=false
                            sprint=false
                            aiming=false
                            inspect+=1
                        } label: {
                            Label("ดูปืน",systemImage:"rotate.3d")
                                .padding(.horizontal,14).frame(height:44)
                                .background(.black.opacity(0.66),in:Capsule())
                        }.disabled(player.refillAt != nil)
                    }
                    Button {
                        if item == .mini && walking && !sprint && !reduced { sprint=true }
                        else { walking.toggle(); sprint=false }
                        if walking { aiming=false }
                    } label: {
                        Label(!walking ? "เดิน":sprint ? "หยุดวิ่ง":item == .mini && !reduced ? "วิ่ง":"หยุดเดิน",
                              systemImage:!walking ? "figure.walk":item == .mini && !sprint && !reduced ? "figure.run":"figure.stand")
                            .padding(.horizontal,17).frame(height:44)
                            .foregroundStyle(walking ? ink:.white)
                            .background(walking ? ice:.black.opacity(0.66),in:Capsule())
                    }
                }.font(.headline.bold()).lineLimit(1).minimumScaleFactor(0.7).opacity(0.5)
                Spacer()
                if player.refillAt != nil && !item.lob {
                    Text("กำลังเติม").font(.subheadline.bold()).padding(10)
                        .background(.black.opacity(0.65),in:Capsule()).padding(.bottom,26)
                        .allowsHitTesting(false)
                }
            }.padding(12)
        }
        .background(Color.black).foregroundStyle(.white).buttonStyle(.plain)
        .task(id:player.refillAt) {
            guard let due=player.refillAt else { return }
            do { try await Task.sleep(for:.seconds(max(0,due-GameClock.now))) }
            catch { return }
            if !Task.isCancelled && player.refillAt == due { player.advance(GameClock.now) }
        }
        .onChange(of:phase) { _,value in
            if value != .active { match.stopPreview() }
        }
        .onDisappear { match.stopPreview() }
    }

    private func fire() {
        let now=GameClock.now
        guard phase == .active, player.shoot(now) else { return }
        stamp=now
        effect = .fire(.host,.miss)
        shots += 1
        field.record(item,at:now,remote:false,hit:true)
        match.preview(item)
        if player.ammo == 0 { match.previewReload(item) }
    }

    private func reload() {
        let now=GameClock.now
        guard phase == .active, player.reload(now) else { return }
        stamp=now
        effect = .reload(.host)
        match.previewReload(item)
    }

    // Keep marks attached to the target, including on zoom and iPad letterbox changes.
    private func impacts(_ now:Double) -> some View {
        Canvas { ctx,size in
            if item.group>=6 {
                for flight in field.flights {
                    FieldOverlay.paint(&ctx,size,flight,CGFloat(now-flight.time),reduced:reduced)
                }
                return
            }
            let unit=max(size.width*0.6,size.height)
            for index in max(0,shots-18)..<shots {
                let angle=Double(index)*2.4
                let distance=unit*0.004*Double(index%7)
                let point=CGPoint(x:size.width/2+cos(angle)*distance,y:size.height/2+sin(angle)*distance)
                let radius=max(0.9,unit*0.0022)
                let mark=Path(ellipseIn:CGRect(x:point.x-radius,y:point.y-radius,width:radius*2,height:radius*2))
                ctx.fill(mark,with:.color(.black.opacity(0.91)))
                ctx.stroke(mark,with:.color(.white.opacity(0.67)),lineWidth:0.7)
            }
            let t=(now-stamp)/0.19
            if !reduced, case .fire = effect, t>=0 && t<1 {
                let r=unit*(0.014+t*0.064)
                let wave=Path(ellipseIn:CGRect(x:size.width/2-r,y:size.height/2-r,width:r*2,height:r*2))
                ctx.stroke(wave,with:.color(.white.opacity(1-t)),lineWidth:2.4)
            }
        }
    }
}
