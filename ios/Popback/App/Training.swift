import ARKit
import CoreMotion
import SwiftUI
import AVFoundation
import SceneKit

// AR practice has its own camera lifetime. It never opens a network room or the duel camera.
@MainActor
private final class FlightDeck: NSObject, ObservableObject, ARSessionDelegate {
    enum Phase: Equatable { case preparing, playing, results, error(String) }
    var weapon = Weapon.pistol
    var field=CombatField()
    var changed: (Weapon)->Void = { _ in }
    func swap() {
        let p=round.loadout
        guard tracked, !paused, time-field.lastSwap>0.45,
              round.exchange(p.reserve ?? field.selected(in:p.supplyChoices),at:time) else { return }
        field.lastSwap=time
        lastEffect=nil
        weapon=round.loadout.weapon
        changed(weapon)
    }
    private var light = LowLight()
    private let marks=SurfaceMarks()
    @Published var dark = false
    @Published var phase = Phase.preparing
    @Published var round = TrainingRound(start: 0)
    @Published var lock: Int?
    @Published var lastEffect: Effect?
    @Published var stamp = -10.0
    struct Indicator: Equatable {
        let slot: Int
        let x, y, angle: CGFloat
        let attacking: Bool
        var covered = false
    }
    @Published var indicators: [Indicator] = []
    @Published var tracked = false
    @Published var paused = false
    @Published var hurtAt = -10.0
    var onHit: (Int, CGPoint, Double) -> Void = { _,_,_ in }
    func pause(_ value: Bool, gesture:Bool=false) {
        if !gesture { tilt=TiltPause() }
        #if !targetEnvironment(simulator)
        if value { cover.reset() }
        #endif
        paused = value
        clock.track(tracked && !paused, at:GameClock.now)
    }
    private var running = false
    private var tilt = TiltPause()
    var gait = Gait()
    var weaponBankAngle = WeaponBankAngle()
    private let motion = CMMotionManager()
    private var shotStart = SIMD3<Float>.zero
    private var destination = SIMD3<Float>.zero
    private var intercepted = false
    private var orb: SCNNode?
    private var lastLight = -1.0
    private var arena = SCNNode()
    #if !targetEnvironment(simulator)
    private var roomAnchor: ARAnchor?
    private func releaseAnchor() {
        if let roomAnchor { view.session.remove(anchor:roomAnchor) }
        roomAnchor = nil
    }
    #endif
    private var sentries: [SCNNode] = []
    private var timer: Timer?
    private var start = 0.0
    private var clock = PracticeClock()
    var time: Double { clock.reading(GameClock.now) }
    private var feedback: (Effect, Double?) -> Void = { _,_ in }
    var flightSound: ([RotorMix?], Bool) -> Void = { _,_ in }
    var zoom: () -> CGFloat = { 1 }
    var destroyed: (Int) -> Void = { _ in }
    private var audible = false
    private var lastTakeoff = 0
    private let scene = SCNScene()
    #if targetEnvironment(simulator)
    let view: SCNView = SCNView()
    #else
    private let cover = RoomCover()
    private let planes = PlaneCover()
    private var planeHit = Float.infinity
    let view = ARSCNView(frame: .zero)
    #endif

    func open(feedback: @escaping (Effect, Double?) -> Void) {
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
                let combined = config.frameSemantics.union(.personSegmentationWithDepth)
                if ARWorldTrackingConfiguration.supportsFrameSemantics(combined) {
                    config.frameSemantics = combined
                }
                self.scene.rootNode.addChildNode(self.cover.node)
                if !config.frameSemantics.contains(.sceneDepth) {
                    self.view.delegate = self.planes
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
            self.field.lower(-a.z)
            let active=self.phase == .playing && self.time>=self.start && UIApplication.shared.applicationState == .active
            guard ProcessInfo.processInfo.systemUptime-data.timestamp<0.25 else { return }
            // In landscape the long axis is screen-up. Its gravity sign
            // selects the handset orientation without a display rotation callback.
            self.weaponBankAngle.sample(landscapeX:a.x,y:a.y,at:data.timestamp)
            let live=active && !self.paused
            self.gait.sample(x:a.x,y:a.y,z:a.z,at:data.timestamp,live:live)
            if self.tilt.lift(x:a.x,y:a.y,z:a.z,at:data.timestamp,paused:self.paused,enabled:active) {
                self.pause(false)
            } else if live && self.tilt.sample(x:a.x,y:a.y,z:a.z,at:data.timestamp,live:true) {
                self.pause(true,gesture:true)
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0/30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    func stop() {
        silence()
        running = false
        motion.stopAccelerometerUpdates()
        weaponBankAngle = WeaponBankAngle()
        tilt = TiltPause()
        timer?.invalidate()
        timer = nil
        #if !targetEnvironment(simulator)
        cover.reset()
        releaseAnchor()
        view.delegate = nil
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

    func replay() {
        #if !targetEnvironment(simulator)
        cover.reset()
        releaseAnchor()
        #endif
        arena.removeFromParentNode()
        orb?.removeFromParentNode()
        marks.clear()
        phase = .preparing
    }

    // Start in camera space, then keep the swarm fixed in the room. Plane
    // detection is optional information for impacts and occlusion only.
    private func place() {
        guard let camera = view.pointOfView, tracked, !dark else { return }
        let eye=camera.presentation.simdWorldPosition
        let forward=camera.presentation.simdWorldFront
        guard let origin=DroneOrigin.position(eye:eye,forward:forward) else { return }
        let delta = -forward
        orb?.removeFromParentNode()
        orb = nil
        marks.clear()
        arena.removeFromParentNode()
        arena = SCNNode()
        arena.simdPosition = origin
        arena.eulerAngles.y = atan2(delta.x, delta.z)
        scene.rootNode.addChildNode(arena)
        #if !targetEnvironment(simulator)
        releaseAnchor()
        let anchor = ARAnchor(name:"practice",transform:arena.simdTransform)
        roomAnchor = anchor
        view.session.add(anchor:anchor)
        #endif
        sentries = (0..<TrainingRound.slots).map { i in
            let bot = makeDrone(i)
            arena.addChildNode(bot)
            return bot
        }
        clock = PracticeClock()
        tilt = TiltPause()
        paused = false
        hurtAt = -10
        start = time + Duel.countdown
        lastTakeoff = 0
        field.reset()
        round = TrainingRound(start:start,weapon:weapon)
        stamp = -10
        lastEffect = nil
        lock = nil
        indicators = []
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
            guard !node.isHidden else { continue }
            let point = round.offset(i,elapsed:t,approach:round.attacking == i ? round.approach(now) : 0)
            node.simdPosition = point
            if let hull = node.childNode(withName:"aircraft",recursively:false) {
                hull.eulerAngles.y = 0.43 + 0.44*sin(t*speed+offset)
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

    private func silence() {
        guard audible else { return }
        audible = false
        flightSound([], false)
    }

    private func updateFlightSound(_ now: Double) {
        guard !round.intermission, let camera = view.pointOfView?.presentation else {
            silence()
            return
        }
        #if !targetEnvironment(simulator)
        let frame = view.session.currentFrame
        #endif
        let cues = sentries.enumerated().map { i, node -> RotorMix? in
            guard round.health[i] > 0 else { return nil }
            let point = node.simdWorldPosition
            let local = camera.simdConvertPosition(point, from:nil)
            guard simd_length_squared(local).isFinite else { return nil }
            #if targetEnvironment(simulator)
            let covered = false
            #else
            let covered = frame.map { cover.coversDrone($0, target:point) } ?? false
            #endif
            return RotorMix(position:local, covered:covered,
                            approach:round.attacking == i ? round.approach(now) : 0,
                            boss:round.boss, index:i)
        }
        flightSound(cues, lastTakeoff != round.wave)
        lastTakeoff = round.wave
        audible = true
    }

    private func bearing(to world: SIMD3<Float>) -> Double? {
        guard let camera = view.pointOfView?.presentation else { return nil }
        let p = camera.simdConvertPosition(world,from:nil)
        return Double(atan2(p.x,-p.z)) * 180 / .pi
    }

    private func updateIndicators(zoom: CGFloat) {
        guard let camera = view.pointOfView?.presentation else { return }
        let bounds = view.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        #if !targetEnvironment(simulator)
        let frame = view.session.currentFrame
        #endif
        var shown = Set<Int>()
        var result: [Indicator] = []
        let active = sentries.indices.filter { !sentries[$0].isHidden }
        let order = active.filter { $0 == round.attacking } + active.filter { $0 != round.attacking }
        for i in order {
            let world = sentries[i].simdWorldPosition
            let local = camera.simdConvertPosition(world,from:nil)
            let point = view.projectPoint(SCNVector3(world))
            let dx = (CGFloat(point.x)/bounds.width-0.5)*zoom
            let dy = (CGFloat(point.y)/bounds.height-0.5)*zoom
            let turn = atan2(local.x,-local.z)
            let behind = local.z >= 0
            if !behind && abs(dx) < 0.44 && abs(dy) < 0.38 {
                #if !targetEnvironment(simulator)
                if !tracked || frame.map({ cover.coversDrone($0,target:world) }) == true {
                    result.append(Indicator(slot:i,x:0.5+dx,y:0.5+dy,angle:0,
                                            attacking:round.attacking == i || round.boss,covered:true))
                }
                #endif
                continue
            }
            // The bottom marker means turn around. Offscreen drones in front
            // use their projected direction, including targets above or below.
            let x = behind ? CGFloat(sin(turn)) : dx
            let y = behind ? CGFloat(max(0.15,-cos(turn))) : dy
            guard x.isFinite, y.isFinite else { continue }
            let angle = atan2(x,-y)
            let sector = Int((angle / (.pi/4)).rounded())
            guard shown.insert((sector+8)%8).inserted else { continue }
            let scale = max(abs(x)/0.45,abs(y)/0.36,0.001)
            result.append(Indicator(slot:i,x:0.5+x/scale,y:0.5+y/scale,angle:angle,
                                    attacking:round.attacking == i || round.boss))
        }
        if indicators != result { indicators = result }
    }

    private func target() -> Int? {
        guard tracked, let camera = view.pointOfView, view.bounds.width > 0 else { return nil }
        // Intersect an aim cone with the nearest active drone, rejecting geometry behind the camera.
        let eye = camera.presentation.simdWorldPosition
        let forward = camera.presentation.simdWorldFront
        var nearest = Float.infinity
        var hit: Int?
        for (index,node) in sentries.enumerated() where !node.isHidden {
            let delta = node.simdWorldPosition-eye
            let depth = simd_dot(forward,delta)
            guard depth > 0.1 else { continue }
            guard depth < nearest, simd_length(delta-forward*depth) <= 0.155*round.size else { continue }
            nearest = depth
            hit = index
        }
        #if !targetEnvironment(simulator)
        if hit != nil {
            guard let frame = view.session.currentFrame, RoomCover.fresh(frame),
                  !cover.blocksAim(frame,depth:nearest) else { return nil }
        }
        if hit != nil, let query = view.raycastQuery(from:center, allowing:.existingPlaneGeometry, alignment:.any),
           let surface = view.session.raycast(query).first {
            let p = surface.worldTransform.columns.3
            if simd_distance(eye, SIMD3(p.x,p.y,p.z)) + CoverDepth.bias < nearest { return nil }
        }
        #endif
        return hit
    }

    private var budgetWindow = 0.0
    private var updates = 0
    private func update() {
        let wall = GameClock.now
        updates += 1
        let elapsed = wall-budgetWindow
        if elapsed >= 1 {
            let fps = Double(updates)/elapsed
            let heat = ProcessInfo.processInfo.thermalState
            if heat != .nominal || (elapsed < 2 && fps < 22) {
                view.preferredFramesPerSecond = 30
            } else if fps > 28 && heat == .nominal {
                view.preferredFramesPerSecond = 60
            }
            budgetWindow = wall
            updates = 0
        }
        #if !targetEnvironment(simulator)
        // ARKit can have no light estimate precisely when the lens is covered.
        // Read a sparse grid from the luma plane without retaining the AR frame.
        if let frame=view.session.currentFrame, frame.timestamp-lastLight>0.1 {
            lastLight=frame.timestamp
            if let level=LowLight.luma(frame.capturedImage) ?? frame.lightEstimate.map({ Double($0.ambientIntensity)/1000 }) {
                light.sample(level,at:GameClock.now)
                if dark != light.dark { dark=light.dark }
            }
        }
        let exposure = view.session.currentFrame
        if phase == .playing && !paused { cover.update(exposure) }
        let normal = RoomCover.fresh(exposure)
        // Apply ARKit's room corrections without following the current camera.
        if normal, let roomAnchor,
           let anchor = exposure?.anchors.first(where: { $0.identifier == roomAnchor.identifier }) {
            arena.simdTransform = anchor.transform
        }
        if tracked != normal { tracked = normal }
        #endif
        if phase == .preparing { place(); return }
        guard phase == .playing else { return }
        clock.track(tracked && !paused, at: GameClock.now)
        guard tracked && !paused else {
            silence()
            if lock != nil { lock = nil }
            if !paused { updateIndicators(zoom:zoom()) }
            return
        }
        let now = time
        guard now >= start else { return }
        let eye = view.pointOfView?.simdWorldPosition ?? destination
        #if !targetEnvironment(simulator)
        if let orb, let due = round.impactAt, !intercepted, let exposure {
            let f = Float(max(0,min(1,1-(due-now)/TrainingRound.flight)))
            intercepted = f >= planeHit || cover.intercepted(exposure,from:orb.simdPosition,
                                                to:shotStart+(destination-shotStart)*f)
            orb.isHidden = intercepted
        }
        #endif
        let dodged = intercepted || simd_distance(eye, destination) > 0.35
        if let e = round.tick(now, dodged:dodged) { hurtAt = now; feedback(e,bearing(to:shotStart)) }
        if field.hits == 3 && round.loadout.reserve == nil { swap() }
        move(now)
        if let due = round.impactAt, let attacker = round.attacking {
            if orb == nil {
                intercepted = false
                let ball = SCNNode(geometry:SCNSphere(radius:0.027))
                ball.geometry?.firstMaterial?.lightingModel = .constant
                ball.geometry?.firstMaterial?.diffuse.contents = UIColor.systemOrange
                let muzzle=sentries[attacker].childNode(withName:"muzzle",recursively:true)
                shotStart = (muzzle ?? sentries[attacker]).simdWorldPosition
                feedback(.fire(.guest,.miss),bearing(to:shotStart))
                destination = eye
                #if !targetEnvironment(simulator)
                planeHit = RoomCover.planeFraction(view.session,from:shotStart,to:destination)
                #endif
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
            silence()
            phase = .results
            UIApplication.shared.isIdleTimerDisabled = false
            return
        }
        updateFlightSound(now)
        updateIndicators(zoom:zoom())
        let hit = target()
        if lock != hit { lock = hit }
    }

    func trigger(reload: Bool = false) {
        guard phase == .playing, !paused, time >= start, tracked else { return }
        let now = time
        if !reload && round.loadout.reserve == nil && field.centered(now-start) {
            if field.hits<3, let action=round.fire(at:nil,now:now) {
                field.strike(now)
                emit(action)
                if round.ammo == 0 && !weapon.lob { feedback(.reload(.host),nil) }
            }
            return
        }
        let index = target()
        let before = index.map { round.health[$0] } ?? 0
        let action = reload ? round.reload(now) : round.fire(at:index, now:now)
        guard let action else { return }
        #if !targetEnvironment(simulator)
        if !reload && index == nil {
            marks.aim(view,clearSight:true,weapon:weapon,remaining:1,allowDepth:false)
            marks.confirm(view,miss:true,weapon:weapon)
        }
        #endif
        if let index, case .fire(_, .torso) = action {
            let p = view.projectPoint(SCNVector3(sentries[index].simdWorldPosition))
            onHit(before-round.health[index],CGPoint(x:CGFloat(p.x)/max(1,view.bounds.width),y:CGFloat(p.y)/max(1,view.bounds.height)),now)
        }
        if let index, round.health[index] <= 0 {
            destroyed(index)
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
        if !reload { field.record(weapon,at:now,remote:false,hit:index != nil) }
        emit(action)
        if round.ammo == 0 && !weapon.lob { feedback(.reload(.host),nil) }
    }

    private func emit(_ effect: Effect) {
        lastEffect = effect
        stamp = time
        feedback(effect,nil)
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
            case .preparing:
                ProgressView().tint(.white).allowsHitTesting(false)
            case .playing:
                TimelineView(.animation(minimumInterval:1/60.0,paused:deck.paused)) { tick in
                    Blaster(ammo:deck.round.ammo,event:deck.lastEffect,stamp:deck.stamp,side:.host,
                            reducedMotion:reduced,carbine:match.weapon.long,aiming:match.aiming || deck.paused,
                            weapon:match.weapon,walking:deck.gait.moving(ProcessInfo.processInfo.systemUptime),
                            paused:deck.paused,deviceRoll:deck.weaponBankAngle.roll(at:ProcessInfo.processInfo.systemUptime),time:tick.date.timeIntervalSinceReferenceDate).id(match.weapon)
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
                    Button("เล่นอีก",action:deck.replay).font(.headline).padding().background(ice,in:Capsule())
                        .foregroundStyle(ink)
                }.padding(30).background(.black.opacity(0.8),in:RoundedRectangle(cornerRadius:24))
            case .error(let message):
                Text(message).padding().background(.black.opacity(0.76),in:Capsule())
            }
            if deck.phase != .playing { preparationControls }
        }
        .onAppear {
            match.solo = true
            deck.weapon=match.weapon
            deck.changed = match.changeTrainingWeapon
            deck.flightSound = match.flightSound
            deck.zoom = { match.zoom }
            deck.destroyed = match.droneDestroyed
            match.numbers = []
            deck.onHit = { loss, point, time in match.confirmed(loss,point:point,now:time) }
            deck.open { event, direction in match.feedback(event,bearing:direction) }
        }
        .overlay {
            if !deck.paused && (deck.phase == .preparing || deck.phase == .playing) {
                if deck.dark { DarkWarning() }
                else if deck.phase == .preparing || !deck.tracked { TrackingWarning() }
            }
        }
        .onChange(of:deck.paused) { _, paused in
            if paused { match.stopPreview(); match.aiming = false; match.setTorch(false) }
        }
        .onChange(of:deck.phase) { _, state in
            if state != .playing { match.aiming = false; match.setTorch(false) }
            if state == .playing { match.numbers = [] }
        }
        .onDisappear { match.stopPreview(); match.aiming = false; match.setTorch(false); match.solo = false; match.numbers = []; deck.stop() }
        .onChange(of: phase) { _, state in
            if state == .inactive && deck.phase == .playing { deck.pause(true); match.setTorch(false) }
            if state == .background { deck.stop(); close() }
        }
    }

    private var preparationControls: some View {
        HStack {
            Button(action:close) { Image(systemName:"xmark").frame(width:46,height:46) }
                .background(.black.opacity(0.55),in:Circle()).accessibilityLabel("ออกจากโหมดฝึก")
            Spacer()
            if deck.phase == .preparing || deck.phase == .playing { TorchControl(match:match) }
        }.padding(.horizontal,14).padding(.top,11)
            .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
    }

    @ViewBuilder private func controls(_ now: Double) -> some View {
        let round = deck.round
        if now < round.start && !deck.paused {
            StartCount(seconds:round.start-now)
            preparationControls
        } else {
            if !deck.paused {
                VStack {
                    Text(round.intermission ? (round.wave+1 == TrainingRound.bossWave ? "บอสกำลังมา" : "เตรียมระดับ \(round.wave+1)") :
                            round.boss ? "BOSS" : "ระดับ \(round.wave) / \(TrainingRound.bossWave)")
                        .font(.headline.bold()).foregroundStyle(round.boss ? ember : .white)
                        .padding(.horizontal,17).padding(.vertical,8).background(ink.opacity(0.8),in:Capsule())
                    Spacer()
                }.padding(.top,16).opacity(0.5).allowsHitTesting(false)
            }
            if !deck.paused {
                GeometryReader { proxy in
                    ForEach(deck.indicators,id:\.slot) { marker in
                        Image(systemName:marker.covered ? "eye.slash" : "arrow.up").font(.system(size:17,weight:.heavy))
                            .foregroundStyle(marker.attacking ? ember : ice)
                            .rotationEffect(.radians(marker.angle))
                            .frame(width:30,height:30)
                            .background(.black.opacity(0.72),in:Circle())
                            .position(x:marker.x*proxy.size.width,y:marker.y*proxy.size.height)
                    }
                }.allowsHitTesting(false).accessibilityHidden(true)
                FieldOverlay(field:deck.field,now:now,age:now-round.start,player:round.loadout,choose:{ deck.field.select($0) },swap:deck.swap)
            }
            PlayHUD(match:match, hp:round.hp, ammo:round.ammo, now:now,
                    seconds:max(0,min(Int(TrainingRound.length),Int(ceil(round.until-now)))), score:round.score,
                    locked:deck.lock != nil, busy:round.refillAt != nil, paused:deck.paused,
                    hurt:now-deck.hurtAt, flash:now-deck.stamp, canShoot:deck.tracked,
                    note:nil,
                    pause:{ deck.pause(!deck.paused) }, leave:close, reload:{ deck.trigger(reload:true) },
                    fire:{ deck.trigger() })
        }
    }
}
