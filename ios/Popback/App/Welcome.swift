import SwiftUI
import AVFoundation

private final class MovieSurface: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var screen: AVPlayerLayer { layer as! AVPlayerLayer }
}

private struct Movie: UIViewRepresentable {
    let player: AVPlayer
    func makeUIView(context: Context) -> MovieSurface {
        let view = MovieSurface()
        view.screen.player = player
        view.screen.videoGravity = .resizeAspect
        return view
    }
    func updateUIView(_ view: MovieSurface, context: Context) {}
    static func dismantleUIView(_ view: MovieSurface, coordinator: ()) {
        view.screen.player?.pause()
        view.screen.player = nil
    }
}

struct HowToPlay: View {
    let finish: () -> Void
    @Environment(\.scenePhase) private var phase
    @State private var player = AVPlayer()
    @State private var paused = false

    var body: some View {
        ZStack(alignment: .bottom) {
            Color(red: 0.024, green: 0.086, blue: 0.118).ignoresSafeArea()
            Movie(player: player)
                .ignoresSafeArea()
                .accessibilityLabel("ใช้ Wi-Fi เดียวกัน สแกนเข้าห้อง เลือกอาวุธ กดพร้อม รอห้าวินาที ยกมือถือ เล็งผ่านศูนย์ปืน แตะยิงได้พร้อมกัน กดค้างแล้วลากเพื่อย้ายปุ่ม ดูกระสุนที่ท้ายปืน กระสุนหมดเติมเอง ก้มเครื่องค้างครึ่งวินาทีเพื่อพัก ยกเครื่องขึ้นเพื่อเล่นต่อ")
            HStack {
                Button {
                    paused.toggle()
                    if paused { player.pause() } else { player.play() }
                } label: {
                    Image(systemName: paused ? "play.fill" : "pause.fill")
                        .font(.title3).frame(width: 48, height: 48)
                        .background(.black.opacity(0.64), in: Circle())
                }.accessibilityLabel(paused ? "เล่นต่อ" : "หยุดชั่วคราว")
                Spacer()
                Button(action: finish) {
                    Label("ข้าม", systemImage: "forward.end.fill").font(.headline)
                        .padding(.horizontal, 18).frame(height: 46)
                        .background(.black.opacity(0.73), in: Capsule())
                }
            }.padding(.horizontal, 15).padding(.bottom, 5)
        }
        .onAppear {
            guard let url = Bundle.main.url(forResource: "tutorial", withExtension: "mp4") else {
                finish()
                return
            }
            player.isMuted = true
            player.replaceCurrentItem(with: AVPlayerItem(url: url))
            if !paused { player.play() }
        }
        .onChange(of: phase) { _, current in
            if current != .active { player.pause() }
            else if !paused { player.play() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { event in
            if let item = event.object as? AVPlayerItem, item === player.currentItem { finish() }
        }
        .onDisappear { player.pause() }
    }
}

struct Portrait: View {
    var body: some View {
        if let image = UIImage(named: "Creator") {
            Image(uiImage: image).resizable().scaledToFill()
        } else {
            Color(red: 0.08, green: 0.23, blue: 0.24)
                .overlay(Text("KK").font(.system(.headline, design: .rounded, weight: .black)))
        }
    }
}

struct Credits: View {
    @State private var soundNotes = false
    let close: () -> Void
    var body: some View {
        GeometryReader { g in
            let side = min(g.size.width * 0.3, g.size.height * 0.61, 226)
            ZStack(alignment: .topTrailing) {
                HStack(spacing: 32) {
                    Portrait().frame(width: side, height: side * 1.07)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.32)))
                        .accessibilityLabel("ภาพผู้สร้าง")
                    VStack(alignment: .leading, spacing: 9) {
                        Text("POPBACK").font(.caption.bold()).tracking(3).foregroundStyle(ice)
                        Text("ผู้สร้างและพัฒนาเกม").font(.callout)
                        Text("Kriangkrai Khongmueang")
                            .font(.system(size: 31, weight: .bold)).lineLimit(1).minimumScaleFactor(0.58)
                        Text("Game Creator & Developer").font(.headline).foregroundStyle(ice)
                        Divider().overlay(.white.opacity(0.24)).padding(.vertical, 3)
                        Text("© 2026 Kriangkrai Khongmueang. All rights reserved.")
                            .font(.caption).foregroundStyle(.white.opacity(0.74))
                            .lineLimit(2).minimumScaleFactor(0.8)
                        HStack {
                            Link("AnimatedPistol · JUST",destination:URL(string:"https://sketchfab.com/3d-models/animatedpistol-d52bd01ee951440294a73c40c830a541")!)
                            Link("CC BY 4.0",destination:URL(string:"https://creativecommons.org/licenses/by/4.0/")!)
                            Text("ดัดแปลงสำหรับเกม")
                        }.font(.caption).tint(ice)
                        Button("เครดิตเสียงและสิทธิ์การใช้งาน") { soundNotes=true }
                            .font(.footnote.bold()).tint(ice)
                            .sheet(isPresented:$soundNotes) {
                                NavigationStack {
                                    ScrollView {
                                        let file=Bundle.main.bundleURL.appendingPathComponent("Sidearm/SOUND_CREDITS.txt")
                                        Text((try? String(contentsOf:file,encoding:.utf8)) ?? "")
                                            .font(.system(.footnote,design:.monospaced))
                                            .textSelection(.enabled).padding(24)
                                    }
                                    .navigationTitle("เครดิตเสียง")
                                    .navigationBarTitleDisplayMode(.inline)
                                    .toolbar { Button("ปิด") { soundNotes=false } }
                                }
                            }
                    }.frame(maxWidth: 414, alignment: .leading)
                }
                .padding(.horizontal, 34)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                Button(action: close) {
                    Image(systemName: "xmark").font(.headline).frame(width: 48,height: 48)
                        .background(.black.opacity(0.48), in: Circle())
                }.accessibilityLabel("ปิดเครดิต").padding(10)
            }
        }
    }
}
