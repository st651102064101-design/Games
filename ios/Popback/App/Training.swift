import ARKit
import CoreMotion
import SwiftUI
import AVFoundation
import SceneKit

// AR practice has its own camera lifetime. It never opens a network room or the duel camera.
@MainActor
private final class FlightDeck: NSObject, ObservableObject, ARSessionDelegate {
    enum Phase: Equatable { case scanning, playing, results, error(String) }
    var weapon = Weapon.pistol
    private var light = LowLight()
    private let marks=SurfaceMarks()
    @Published var dark = false
    @Published var phase = Phase.scanning
    @Published var canPlace = false
    @Published var round = TrainingRound(start: 0)
    @Published var lock: Int?
    @Published var lastEffect: Effect?
    @Published var stamp = -10.0
    @Published var direction: String?
    @Published var tracked = false
    @Published var paused = false
    @Published var hurtAt = -10.0
    var onHit: (Int, CGPoint, Double) -> Void = { _,_,_ in }
    func pause(_ value: Bool) {
        paused = value
        clock.track(tracked && !paused, at:GameClock.now)
    }
    private var running = false
    private var tilt = TiltPause()
    var gait = Gait()
    private let motion = CMMotionManager()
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
                if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                    config.frameSemantics.insert(.sceneDepth)
                }
                self.view.session.delegate = self
                self.view.session.run(config, options: [.resetTracking, .removeExistingAnchors])
            }
        }
        #endif
        motion.accelerometerUpdateInterval = 0.05
        motion.startAccelerometerUpdates(to:.main) { [weak self] data, _ in
            guard let self, self.running, let data else { return }
            let a=data.acceleration
            let live=self.phase == .playing && !self.paused && self.time>=self.start &&
                ProcessInfo.processInfo.systemUptime-data.timestamp<0.25
            self.gait.sample(x:a.x,y:a.y,z:a.z,at:data.timestamp,live:live)
            if self.tilt.sample(x:a.x,y:a.y,z:a.z,at:data.timestamp,live:live) { self.pause(true) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0/30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    func stop() {
        running = false
        motion.stopAccelerometerUpdates()
        tilt = TiltPause()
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
        Task { @MainActor in
            guard self.running else { return }
            self.tracked = false
            if self.phase == .playing { self.pause(true) }
        }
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
        marks.clear()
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
        paused = false
        hurtAt = -10
        start = time + Duel.countdown
        round = TrainingRound(start:start,weapon:weapon)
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
        bot.addChildNode(DroneModel.build())
        let alert = part(SCNTorus(ringRadius:0.30,pipeRadius:0.008),.systemOrange,0,0,0,lit:true)
        alert.name = "alert"
        alert.eulerAngles.x = .pi/2
        alert.isHidden = true
        return bot
    }

    private func move(_ now: Double) {
        let t = Float(now-start)
        for (i,node) in sentries.enumerated() {
            let offset = Float(i-1)
            let speed = Float(round.wave-1)*0.22 + 0.86 + Float(i)*0.12 + min(0.55,t/75)
            node.isHidden = round.health[i] <= 0
            node.simdScale = SIMD3(repeating:round.size)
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
            if let camera = view.pointOfView {
                let eye=arena.simdConvertPosition(camera.simdWorldPosition,from:nil)
                node.simdEulerAngles.y = atan2(eye.x-point.x,eye.z-point.z)
            }
            if let hull = node.childNode(withName:"aircraft",recursively:false) {
                hull.eulerAngles.y = 0.43 + 0.16*sin(t*speed+offset)
                hull.eulerAngles.z = -0.04 + 0.065*cos(t*speed+offset)
                DroneModel.spin(hull,t*29+offset)
                if let gun=hull.childNode(withName:"turret",recursively:false), let eye=view.pointOfView?.simdWorldPosition {
                    let goal=round.attacking==i && orb != nil ? destination:eye
                    let vector=hull.simdConvertPosition(goal,from:nil)-gun.simdPosition
                    if simd_length(vector)>0.001 {
                        gun.simdOrientation=simd_quatf(from:SIMD3(-1,0,0),to:simd_normalize(vector))
                    }
                }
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
            guard depth < nearest, simd_length(delta-forward*depth) <= 0.155*round.size else { continue }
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
        if hit != nil, let z = DepthMap.read(view.session.currentFrame?.sceneDepth?.depthMap),
           z + 0.12 < Double(nearest) { return nil }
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
        if let estimate=view.session.currentFrame?.lightEstimate {
            light.sample(estimate.ambientIntensity/1000,at:GameClock.now)
            if dark != light.dark { dark=light.dark }
        }
        let normal: Bool
        if case .normal = view.session.currentFrame?.camera.trackingState { normal = true } else { normal = false }
        if tracked != normal { tracked = normal }
        if phase == .scanning { scan(); return }
        #endif
        guard phase == .playing else { return }
        clock.track(tracked && !paused, at: GameClock.now)
        guard tracked && !paused else {
            if lock != nil { lock = nil }
            return
        }
        let now = time
        guard now >= start else { return }
        let eye = view.pointOfView?.simdWorldPosition ?? destination
        let dodged = simd_distance(eye, destination) > 0.35
        if let e = round.tick(now, dodged:dodged) { hurtAt = now; feedback(e) }
        move(now)
        if let due = round.impactAt, let attacker = round.attacking {
            if orb == nil {
                let ball = SCNNode(geometry:SCNSphere(radius:0.027))
                ball.geometry?.firstMaterial?.lightingModel = .constant
                ball.geometry?.firstMaterial?.diffuse.contents = UIColor.systemOrange
                let muzzle=sentries[attacker].childNode(withName:"muzzle",recursively:true)
                shotStart = (muzzle ?? sentries[attacker]).simdWorldPosition
                feedback(.fire(.guest,.miss))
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
        guard phase == .playing, !paused, time >= start, tracked else { return }
        let now = time
        let index = target()
        let before = index.map { round.health[$0] } ?? 0
        let action = reload ? round.reload(now) : round.fire(at:index, now:now)
        guard let action else { return }
        #if !targetEnvironment(simulator)
        if !reload && index == nil {
            marks.aim(view,clearSight:true,weapon:weapon,remaining:1)
            marks.confirm(view,miss:true,weapon:weapon)
        }
        #endif
        if let index, case .fire(_, .torso) = action {
            let p = view.projectPoint(SCNVector3(sentries[index].simdWorldPosition))
            onHit(before-round.health[index],CGPoint(x:CGFloat(p.x)/max(1,view.bounds.width),y:CGFloat(p.y)/max(1,view.bounds.height)),now)
        }
        if let index, round.health[index] <= 0 {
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
        if round.ammo == 0 && weapon != .grenade { feedback(.reload(.host)) }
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
            RoomCamera(deck: deck).scaleEffect(match.zoom).ignoresSafeArea().allowsHitTesting(false)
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
                TimelineView(.animation(minimumInterval:1/60.0,paused:deck.paused || match.weapon.long || match.weapon == .grenade)) { tick in
                    Blaster(ammo:deck.round.ammo,event:deck.lastEffect,stamp:deck.stamp,side:.host,
                            reducedMotion:reduced,carbine:match.weapon.long,aiming:match.aiming || deck.paused,
                            weapon:match.weapon,walking:deck.gait.moving(ProcessInfo.processInfo.systemUptime),
                            paused:deck.paused,time:tick.date.timeIntervalSinceReferenceDate).id(match.weapon)
                }.ignoresSafeArea().allowsHitTesting(false)
                // The wave badge and controls share one full camera viewport.
                // TimelineView otherwise stacks the two flexible views vertically.
                TimelineView(.animation(minimumInterval:1/30.0)) { _ in
                    ZStack { controls(deck.time) }
                        .frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            case .results:
                TimelineView(.animation(minimumInterval:1/30.0)) { _ in
                    DamageLayer(match:match,now:deck.time,hurt:deck.time-deck.hurtAt)
                }.allowsHitTesting(false)
                VStack(spacing:16) {
                    Text(deck.round.cleared || deck.round.hp == 0 ? "จบการฝึก" : "ครบเวลา").font(.title.bold())
                    Text(deck.round.cleared ? "ชนะบอส!" : "\(deck.round.score) คะแนน").font(.largeTitle.bold()).foregroundStyle(ice)
                    Button("เล่นอีก",action:deck.place).font(.headline).padding().background(ice,in:Capsule())
                        .foregroundStyle(ink).disabled(!deck.tracked)
                }.padding(30).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:24))
            case .error(let message):
                Text(message).padding().background(.black.opacity(0.76),in:Capsule())
            }
            if deck.phase != .playing {
                VStack { HStack {
                    Button(action:close) { Image(systemName:"xmark").frame(width:46,height:46) }
                        .background(.black.opacity(0.55),in:Circle()).accessibilityLabel("ออกจากโหมดฝึก")
                    Spacer()
                }; Spacer() }.padding(10)
            }
        }
        .onAppear {
            match.solo = true
            deck.weapon=match.weapon
            match.numbers = []
            deck.onHit = { loss, point, time in match.confirmed(loss,point:point,now:time) }
            deck.open(feedback:match.feedback)
        }
        .overlay { if deck.dark && !deck.paused { DarkWarning() } }
        .onChange(of:deck.paused) { _, paused in
            if paused { match.aiming = false; match.setTorch(false) }
        }
        .onChange(of:deck.phase) { _, state in
            if state != .playing { match.aiming = false; match.setTorch(false) }
            if state == .playing { match.numbers = [] }
        }
        .onDisappear { match.aiming = false; match.setTorch(false); match.solo = false; match.numbers = []; deck.stop() }
        .onChange(of: phase) { _, state in
            if state == .inactive && deck.phase == .playing { deck.pause(true); match.setTorch(false) }
            if state == .background { deck.stop(); close() }
        }
    }

    @ViewBuilder private func controls(_ now: Double) -> some View {
        let round = deck.round
        if now < round.start && !deck.paused {
            StartCount(seconds:round.start-now)
        } else {
            if !deck.paused {
                VStack {
                    Text(round.intermission ? (round.wave == 2 ? "บอสกำลังมา" : "ระลอก 2") :
                            round.boss ? "BOSS" : "\(round.wave) / 3")
                        .font(.headline.bold()).foregroundStyle(round.boss ? ember : .white)
                        .padding(.horizontal,17).padding(.vertical,8).background(ink.opacity(0.8),in:Capsule())
                    Spacer()
                }.padding(.top,16).allowsHitTesting(false)
            }
            PlayHUD(match:match, hp:round.hp, ammo:round.ammo, now:now,
                    seconds:max(0,min(45,Int(ceil(round.until-now)))), score:round.score,
                    locked:deck.lock != nil, busy:round.refillAt != nil, paused:deck.paused,
                    hurt:now-deck.hurtAt, flash:now-deck.stamp, canShoot:deck.tracked,
                    note:!deck.tracked ? "ส่องพื้นเดิม" : (deck.direction == nil ? nil : "หันกลับไปทางเป้า"),
                    pause:{ deck.pause(!deck.paused) }, leave:close, reload:{ deck.trigger(reload:true) },
                    fire:{ deck.trigger() })
        }
    }
}
