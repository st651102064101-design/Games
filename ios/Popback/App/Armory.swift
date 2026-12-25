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
            Armory(initial:match.weapon, soundOn:match.sound,
                   preview:match.preview, close:{ showing=false }) { item in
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
    private let soundOn: Bool
    private let preview: (Weapon) -> Void
    private let close: () -> Void
    private let equip: (Weapon) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduced

    init(initial:Weapon,soundOn:Bool,preview:@escaping (Weapon)->Void,
         close:@escaping ()->Void,equip:@escaping (Weapon)->Void) {
        _selected=State(initialValue:initial)
        self.soundOn=soundOn
        self.preview=preview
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
                    Button { preview(selected) } label: {
                        Label(soundOn ? "ฟังเสียง" : "ปิดเสียงอยู่",systemImage:soundOn ? "waveform" : "speaker.slash")
                            .font(.subheadline.bold()).foregroundStyle(soundOn ? ice : .gray)
                            .padding(.horizontal,17).frame(height:39)
                            .background(.white.opacity(0.07),in:Capsule())
                    }.disabled(!soundOn)
                }.frame(height:small ? 39:46)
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
                        grid(width:g.size.width-left-3*pad)
                    }.frame(maxWidth:.infinity)
                }
            }.padding(.horizontal,pad).padding(.vertical,small ? 6:12)
        }
        .background(LinearGradient(colors:[Color(red:0.045,green:0.093,blue:0.121),ink],
                                   startPoint:.top,endPoint:.bottom).ignoresSafeArea())
        .buttonStyle(.plain).foregroundStyle(.white)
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

    private func grid(width:CGFloat) -> some View {
        let count=width>=525 ? 3:2
        let columns=Array(repeating:GridItem(.flexible(),spacing:9),count:count)
        let height=max(83,min(161,(width/CGFloat(count))*0.65))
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
