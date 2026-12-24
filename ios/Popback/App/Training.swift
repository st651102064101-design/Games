import ARKit
import SwiftUI
import AVFoundation
import SceneKit

// AR practice has its own camera lifetime. It never opens a network room or the duel camera.
@MainActor
private final class FlightDeck: NSObject, ObservableObject, ARSessionDelegate {
    enum Phase: Equatable { case scanning, playing, results, error(String) }
    @Published var phase = Phase.scanning
    @Published var canPlace = false
    @Published var round = TrainingRound(start: 0)
    @Published var lock: Int?
    @Published var lastEffect: Effect?
    @Published var stamp = -10.0
    @Published var direction: String?
    @Published var tracked = false
    private var running = false
    @Published private(set) var meters = 0.0
    private var shotStart = SIMD3<Float>.zero
    private var destination = SIMD3<Float>.zero
    private var orb: SCNNode?
    private var floorPoint: SIMD3<Float>?
    private var arena = SCNNode()
    private var sentries: [SCNNode] = []
    private var timer: Timer?
    private var start = 0.0
    private var clock = PracticeClock()
    var time: Double { clock.reading(GameClock.now) }
    private var feedback: (Effect) -> Void = { _ in }
    private let scene = SCNScene()
    #if targetEnvironment(simulator)
    let view: SCNView = SCNView()
    #else
    let view = ARSCNView(frame: .zero)
    #endif

    func open(feedback: @escaping (Effect) -> Void) {
        guard !running else { return }
        running = true
        self.feedback = feedback
        view.scene = scene
        view.backgroundColor = UIColor(red:0.03, green:0.12, blue:0.16, alpha:1)
        view.autoenablesDefaultLighting = true
        view.preferredFramesPerSecond = 60
        view.isPlaying = true
        #if targetEnvironment(simulator)
        let cam = SCNNode()
        cam.camera = SCNCamera()
        cam.camera?.fieldOfView = 62
        cam.camera?.projectionDirection = .vertical
        scene.rootNode.addChildNode(cam)
        view.pointOfView = cam
        tracked = true
        floorPoint = [0,-1.0,-1.9]
        meters = 1.9
        canPlace = true
        #else
        guard ARWorldTrackingConfiguration.isSupported else {
            phase = .error("เครื่องนี้ไม่รองรับการติดตามห้องด้วย AR")
            return
        }
        AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
            DispatchQueue.main.async {
                guard let self, self.running else { return }
                guard granted else {
                    self.phase = .error("เปิดสิทธิ์กล้องของ Popback ในการตั้งค่า")
                    return
                }
                let config = ARWorldTrackingConfiguration()
                config.planeDetection = [.horizontal, .vertical]
                self.view.session.delegate = self
                self.view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            }
        }
        #endif
        timer = Timer.scheduledTimer(withTimeInterval: 1.0/30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    func stop() {
        running = false
        timer?.invalidate()
        timer = nil
        #if !targetEnvironment(simulator)
        view.session.delegate = nil
        view.session.pause()
        #endif
        view.isPlaying = false
        UIApplication.shared.isIdleTimerDisabled = false
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        Task { @MainActor in self.interrupted() }
    }

    nonisolated func sessionWasInterrupted(_ session: ARSession) {
        Task { @MainActor in self.interrupted() }
    }

    private func interrupted() {
        guard running else { return }
        stop()
        phase = .error("กล้องถูกขัดจังหวะ กรุณาเปิดโหมดฝึกอีกครั้ง")
    }

    private var center: CGPoint { CGPoint(x: view.bounds.midX, y: view.bounds.midY) }

    #if !targetEnvironment(simulator)
    private func scan() {
        floorPoint = nil
        if tracked, let camera = view.session.currentFrame?.camera,
           let ray = view.raycastQuery(from: center, allowing: .existingPlaneGeometry, alignment: .horizontal),
           let result = view.session.raycast(ray).first {
            let v = result.worldTransform.columns.3
            let eye = camera.transform.columns.3
            let distance = hypot(v.x-eye.x, v.z-eye.z)
            let surface = (result.anchor as? ARPlaneAnchor)?.classification
            if surface != .table && surface != .seat && eye.y-v.y > 0.4 && (1.0...4.5).contains(distance) {
                meters = (Double(distance)*10).rounded()/10
                floorPoint = [v.x, v.y, v.z]
            }
        }
        if canPlace != (floorPoint != nil) { canPlace = floorPoint != nil }
    }
    #endif

    func place() {
        guard let floorPoint, let camera = view.pointOfView, tracked else { return }
        let eye = camera.simdWorldPosition
        let delta = eye - floorPoint
        orb?.removeFromParentNode()
        orb = nil
        arena.removeFromParentNode()
        arena = SCNNode()
        arena.simdPosition = floorPoint
        arena.eulerAngles.y = atan2(delta.x, delta.z)
        scene.rootNode.addChildNode(arena)
        let base = SCNTorus(ringRadius: 0.38, pipeRadius: 0.005)
        base.firstMaterial?.emission.contents = UIColor.cyan
        let marker = SCNNode(geometry: base)
        marker.position.y = 0.01
        arena.addChildNode(marker)
        sentries = (0..<3).map { i in
            let bot = makeDrone(i)
            arena.addChildNode(bot)
            return bot
        }
        clock = PracticeClock()
        start = time
        round = TrainingRound(start: start)
        stamp = -10
        lastEffect = nil
        lock = nil
        direction = nil
        phase = .playing
        UIApplication.shared.isIdleTimerDisabled = true
        move(start)
    }

    private func makeDrone(_ index: Int) -> SCNNode {
        let bot = SCNNode()
        let look = SCNBillboardConstraint()
        look.freeAxes = .Y
        bot.constraints = [look]
        let dark = UIColor(red:0.04, green:0.09, blue:0.16, alpha:1)
        let glow = [UIColor.cyan, .systemYellow, .systemPink][index]
        func part(_ shape: SCNGeometry, _ color: UIColor, _ x: Float, _ y: Float, _ z: Float, lit: Bool = false) -> SCNNode {
            let node = SCNNode(geometry: shape)
            node.position = SCNVector3(x,y,z)
            let paint = SCNMaterial()
            paint.diffuse.contents = color
            paint.specular.contents = UIColor.white
            if lit { paint.lightingModel = .constant }
            shape.materials = [paint]
            bot.addChildNode(node)
            return node
        }
        _ = part(SCNBox(width:0.245,height:0.19,length:0.17,chamferRadius:0.066), .white,0,0,0)
        _ = part(SCNBox(width:0.218,height:0.107,length:0.065,chamferRadius:0.032),dark,0,0,0.064)
        for side: Float in [-1,1] {
            let eye = part(SCNSphere(radius:0.023),glow,side*0.048,0,0.095,lit:true)
            eye.scale = SCNVector3(0.65,1,0.36)
            _ = part(SCNCylinder(radius:0.053,height:0.067),dark,side*0.155,0,0)
            _ = part(SCNTorus(ringRadius:0.059,pipeRadius:0.009),glow,side*0.155,0.033,0,lit:true)
            let rotor = part(SCNBox(width:0.089,height:0.007,length:0.014,chamferRadius:0.003),.white,side*0.155,0.041,0)
            rotor.runAction(.repeatForever(.rotateBy(x:0,y:Double(side)*2*Double.pi,z:0,duration:0.16)))
        }
        let alert = part(SCNTorus(ringRadius:0.26,pipeRadius:0.008),.systemOrange,0,0,0,lit:true)
        alert.name = "alert"
        alert.eulerAngles.x = .pi/2
        alert.isHidden = true
        _ = part(SCNBox(width:0.32,height:0.032,length:0.009,chamferRadius:0.005),dark,0,0.19,0,lit:true)
        let bar = part(SCNBox(width:0.30,height:0.018,length:0.01,chamferRadius:0.004),glow,0,0.19,0.008,lit:true)
        bar.name = "hp"
        return bot
    }

    private func move(_ now: Double) {
        let t = Float(now-start)
        for (i,node) in sentries.enumerated() {
            let offset = Float(i-1)
            let speed = 0.86 + Float(i)*0.12 + min(0.55,t/75)
            node.isHidden = now < round.respawn[i]
            var point = SIMD3<Float>(offset*0.68 + sin(t*speed+offset)*0.23,
                                       0.95 + sin(t*1.31+offset*2)*0.14 + offset*0.16,
                                       cos(t*0.75+offset*2)*0.18)
            if round.attacking == i, let camera = view.pointOfView {
                let delta = arena.simdConvertPosition(camera.simdWorldPosition, from:nil) - point
                let distance = simd_length(delta)
                if distance > 0.75 {
                    point += delta * (round.approach(now)*min(0.55,1-0.75/distance))
                }
            }
            node.simdPosition = point
            if let bar = node.childNode(withName:"hp",recursively:false) {
                let fraction = Float(round.health[i])/50
                bar.scale.x = fraction
                bar.position.x = (fraction-1)*0.15
            }
            node.childNode(withName:"alert",recursively:false)?.isHidden = round.attacking != i
        }
    }

    private func target() -> Int? {
        guard tracked, let camera = view.pointOfView, view.bounds.width > 0 else { return nil }
        // Intersect an aim cone with the nearest active drone, rejecting geometry behind the camera.
        let eye = camera.presentation.simdWorldPosition
        let forward = camera.presentation.simdWorldFront
        var nearest = Float.infinity
        var hit: Int?
        var visible = false
        for (index,node) in sentries.enumerated() where !node.isHidden {
            let delta = node.simdWorldPosition-eye
            let depth = simd_dot(forward,delta)
            guard depth > 0.1 else { continue }
            if view.isNode(node, insideFrustumOf: camera) { visible = true }
            guard depth < nearest, simd_length(delta-forward*depth) <= 0.155 else { continue }
            nearest = depth
            hit = index
        }
        var arrow: String?
        if !visible && sentries.contains(where: { !$0.isHidden }) {
            let local = camera.convertPosition(SCNVector3(0,0.95,0), from: arena)
            if local.z >= 0 || abs(local.x) > abs(local.y) {
                arrow = local.x < 0 ? "arrow.left" : "arrow.right"
            } else { arrow = local.y < 0 ? "arrow.down" : "arrow.up" }
        }
        if direction != arrow { direction = arrow }
        #if !targetEnvironment(simulator)
        if hit != nil, let query = view.raycastQuery(from:center, allowing:.existingPlaneGeometry, alignment:.any),
           let surface = view.session.raycast(query).first {
            let p = surface.worldTransform.columns.3
            if simd_distance(eye, SIMD3(p.x,p.y,p.z)) + 0.12 < nearest { return nil }
        }
        #endif
        return hit
    }

    private func update() {
        #if !targetEnvironment(simulator)
        let normal: Bool
        if case .normal = view.session.currentFrame?.camera.trackingState { normal = true } else { normal = false }
        if tracked != normal { tracked = normal }
        if phase == .scanning { scan(); return }
        #endif
        guard phase == .playing else { return }
        clock.track(tracked, at: GameClock.now)
        guard tracked else {
            if lock != nil { lock = nil }
            return
        }
        let now = time
        let eye = view.pointOfView?.simdWorldPosition ?? destination
        let dodged = simd_distance(eye, destination) > 0.35
        if let e = round.tick(now, dodged:dodged) { emit(e) }
        move(now)
        if let due = round.impactAt, let attacker = round.attacking {
            if orb == nil {
                let ball = SCNNode(geometry:SCNSphere(radius:0.027))
                ball.geometry?.firstMaterial?.lightingModel = .constant
                ball.geometry?.firstMaterial?.diffuse.contents = UIColor.systemOrange
                shotStart = sentries[attacker].simdWorldPosition
                destination = eye
                scene.rootNode.addChildNode(ball)
                orb = ball
            }
            let f = Float(max(0,1-(due-now)/TrainingRound.flight))
            orb?.simdPosition = shotStart + (destination-shotStart)*f
        } else {
            orb?.removeFromParentNode()
            orb = nil
        }
        if round.finished(now) {
            phase = .results
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }
        let hit = target()
        if lock != hit { lock = hit }
    }

    func trigger(reload: Bool = false) {
        guard phase == .playing, tracked else { return }
        let now = time
        let index = target()
        let action = reload ? round.reload(now) : round.fire(at:index, now:now)
        guard let action else { return }
        if let index, round.respawn[index] > now {
            let center = sentries[index].position
            sentries[index].isHidden = true
            lock = nil
            for i in 0..<12 {
                let a = Float(i) * .pi/6
                let spark = SCNNode(geometry: SCNSphere(radius:0.021))
                spark.geometry?.firstMaterial?.lightingModel = .constant
                spark.geometry?.firstMaterial?.diffuse.contents = i.isMultiple(of: 2) ? UIColor.cyan : .white
                spark.position = center
                arena.addChildNode(spark)
                let spread = SCNAction.moveBy(x:CGFloat(cos(a)*0.31),y:CGFloat(sin(a)*0.31),z:0.095,duration:0.27)
                spread.timingMode = .easeOut
                spark.runAction(.sequence([.group([spread,.scale(to:0,duration:0.29)]),.removeFromParentNode()]))
            }
        }
        emit(action)
        if round.ammo == 0 { feedback(.reload(.host)) }
    }

    private func emit(_ effect: Effect) {
        lastEffect = effect
        stamp = time
        feedback(effect)
    }
}

private struct RoomCamera: UIViewRepresentable {
    let deck: FlightDeck
    func makeUIView(context: Context) -> SCNView { deck.view }
    func updateUIView(_ view: SCNView, context: Context) {}
}

struct Training: View {
    @ObservedObject var match: Match
    let close: () -> Void
    @StateObject private var deck = FlightDeck()
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ZStack {
            RoomCamera(deck: deck).ignoresSafeArea().allowsHitTesting(false)
            switch deck.phase {
            case .scanning:
                Image(systemName:"scope").font(.system(size:54)).foregroundStyle(deck.canPlace ? ice : .white)
                    .shadow(radius: 4).ignoresSafeArea()
                VStack {
                    Text(deck.canPlace ? String(format:"พบพื้น • %.1f ม.",deck.meters) : "ค่อย ๆ ส่องพื้นห่างออกไป 1–4 เมตร")
                        .padding(12).background(.black.opacity(0.7), in: Capsule())
                    Spacer()
                    Button(action:deck.place) {
                        Label("วางเป้า",systemImage:"viewfinder").font(.title3.bold()).padding()
                            .background(ice,in:Capsule()).foregroundStyle(ink)
                    }.disabled(!deck.canPlace).opacity(deck.canPlace ? 1 : 0.5)
                }.padding(.vertical, 14)
            case .playing:
                Blaster(ammo:deck.round.ammo,event:deck.lastEffect,stamp:deck.stamp,side:.host,reducedMotion:reduced)
                    .ignoresSafeArea().allowsHitTesting(false)
                TimelineView(.animation(minimumInterval:1/30.0)) { _ in controls(deck.time) }
            case .results:
                VStack(spacing:16) {
                    Text(deck.round.hp == 0 ? "จบการฝึก" : "ครบเวลา").font(.title.bold())
                    Text("\(deck.round.score) คะแนน").font(.largeTitle.bold()).foregroundStyle(ice)
                    Button("เล่นอีก",action:deck.place).font(.headline).padding().background(ice,in:Capsule())
                        .foregroundStyle(ink).disabled(!deck.tracked)
                }.padding(30).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:24))
            case .error(let message):
                Text(message).padding().background(.black.opacity(0.76),in:Capsule())
            }
            VStack {
                HStack {
                    Button(action:close) { Image(systemName:"xmark").frame(width:48,height:48) }
                        .background(.black.opacity(0.68),in:Circle()).accessibilityLabel("ออกจากโหมดฝึก")
                    Spacer()
                    Button { match.sound.toggle() } label: {
                        Image(systemName: match.sound ? "speaker.wave.2.fill" : "speaker.slash.fill").frame(width:48,height:48)
                    }.background(.black.opacity(0.68),in:Circle()).accessibilityLabel(match.sound ? "ปิดเสียง" : "เปิดเสียง")
                }
                Spacer()
            }.padding(10)
        }
        .onAppear { deck.open(feedback:match.feedback) }
        .onDisappear { deck.stop() }
        .onChange(of: phase) { _, state in if state == .background { deck.stop(); close() } }
    }

    private func controls(_ now: Double) -> some View {
        let round = deck.round
        let busy = round.refillAt != nil
        let color = deck.lock == nil ? Color.white : ice
        let age = max(0, now - deck.stamp)
        return ZStack {
            if age < 0.25 {
                if deck.lastEffect == .impact(.host) {
                    ember.opacity(0.35 * (1-age/0.25)).ignoresSafeArea().allowsHitTesting(false)
                } else if deck.lastEffect != .reload(.host) {
                    Circle().stroke(ice.opacity(1-age/0.25),lineWidth:3).frame(width:40+age*290)
                    if !reduced {
                        Path { path in
                            path.move(to: CGPoint(x: 45, y: 29))
                            path.addLine(to: .zero)
                        }
                        .stroke(ice.opacity(1-age/0.25),style:StrokeStyle(lineWidth: 5,lineCap: .round))
                        .frame(width:0,height:0).shadow(color:ice,radius:6)
                    }
                }
            }
            Image(systemName:"scope").font(.system(size:40)).foregroundStyle(color).shadow(radius:3)
            VStack {
                HStack(spacing:20) {
                    Label("\(round.hp)%", systemImage:"heart.fill").foregroundStyle(ember)
                    Text("\(max(0,Int(ceil(round.until-now)))) s").monospacedDigit()
                    Label("\(round.score)",systemImage:"star.fill").foregroundStyle(ice)
                }.font(.title3.bold()).padding(.horizontal,20).padding(.vertical,9)
                    .background(.black.opacity(0.76), in:Capsule())
                Spacer()
                HStack(alignment:.bottom) {
                    Button { deck.trigger(reload:true) } label: {
                        VStack {
                            Text("\(round.ammo) / 6").font(.headline)
                            Image(systemName:"arrow.clockwise").font(.title2)
                        }.frame(width:80,height:80).background(.black.opacity(0.66),in:Circle())
                    }.accessibilityLabel("เติมกระสุน").disabled(busy || round.ammo == 6)
                    Spacer()
                    if !deck.tracked || busy || deck.direction != nil {
                        HStack {
                            if !deck.tracked { Text("หยุดเวลา • ส่องพื้นเดิม") }
                            else if busy { Text("กำลังเติม") }
                            else if let arrow = deck.direction { Image(systemName:arrow); Text("เป้า") }
                        }.padding(12).background(.black.opacity(0.7),in:Capsule())
                    }
                    Spacer()
                    Button { deck.trigger() } label: {
                        Text("ยิง")
                            .font(.title2.bold()).frame(width:88,height:88)
                            .foregroundStyle(color)
                            .background(Color.black.opacity(0.65),in:Circle())
                            .overlay(Circle().stroke(color,lineWidth:3))
                    }.disabled(!deck.tracked || busy)
                }
            }.padding(.horizontal,70).padding(.vertical,14)
        }.ignoresSafeArea()
    }
}
