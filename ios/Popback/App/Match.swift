import SwiftUI
import AVFoundation
import CoreImage.CIFilterBuiltins
import UIKit
import CoreMotion
import CoreLocation

private final class CompassAccess: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: (() -> Void)?
    var enabled: Bool { manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways }

    func request(_ done: @escaping () -> Void) {
        guard manager.authorizationStatus == .notDetermined else { done(); return }
        continuation = done
        manager.delegate = self
        manager.requestWhenInUseAuthorization()
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager.authorizationStatus != .notDetermined else { return }
        let start = continuation
        continuation = nil
        start?()
    }
}

final class Match: ObservableObject {
    enum Page { case home, hosting, scanning, connecting, arena, error }

    @Published private(set) var page = Page.home
    @Published private(set) var game = Duel()
    @Published private(set) var cameraReady = false
    @Published private(set) var sight = Sight()
    @Published private(set) var effect: Effect?
    @Published private(set) var effectTime: Double = 0
    @Published private(set) var error = ""
    @Published var sound = true
    @Published var recovering = false
    @Published var torch = false
    @Published var aiming = false
    var zoom: CGFloat { aiming ? 1.5 : 1 }
    @Published var numbers: [DamageNumber] = []
    var solo = false
    private var tag: AVAudioPlayer?
    private var hurt: AVAudioPlayer?
    private var rifle: AVAudioPlayer?
    private var bolt: AVAudioPlayer?
    @Published var confirmLeave = false
    let camera = Lens()
    let link = RoomLink()
    private var judge = Referee()
    private var serial = 0
    private var revision = 0
    private var offset: Double?
    private var timer: Timer?
    private let motion = CMMotionManager()
    private var grip = Grip()
    private let compass = CompassAccess()
    private var space = RoomSpace()
    @Published var explainCompass = false
    private var pendingHost = false

    private func multiplayer(host: Bool) {
        pendingHost = host
        if UserDefaults.standard.object(forKey:"roomCompass") == nil { explainCompass = true }
        else { enterRoom() }
    }

    func chooseCompass(_ allow: Bool) {
        UserDefaults.standard.set(allow,forKey:"roomCompass")
        if allow { compass.request { [weak self] in self?.enterRoom() } }
        else { enterRoom() }
    }
    private func enterRoom() {
        if pendingHost { startRoom(drill:false) } else { scanRoom() }
    }

    private func trueBearing() -> Int {
        guard motion.isDeviceMotionActive, let data = motion.deviceMotion,
              ProcessInfo.processInfo.systemUptime - data.timestamp < 0.45,
              data.magneticField.accuracy.rawValue >= 1 else { return -1 }
        let m = data.attitude.rotationMatrix
        guard hypot(m.m31,m.m32) > 0.5 else { return -1 }
        return (Int((atan2(m.m32,-m.m31)*180/Double.pi).rounded())+360)%360
    }

    private var held = false
    private var lastSent = -Double.infinity
    private var shots = ShotQueue()
    @Published private var warmup = AimWarmup()
    var syncingAim: Bool { !game.drill && warmup.waiting }
    var triggerReady: Bool { cameraReady && !recovering && !warmup.blocksFire }
    private var pulse: AVAudioPlayer?
    private var charge: AVAudioPlayer?
    private(set) var side: Side = .host
    private(set) var qr: UIImage?
    private var room: Room?
    private(set) var hurtTime = -10.0
    private(set) var lastHit: HitZone?
    private var verifying = false
    var clock: Double { GameClock.now }
    var time: Double { clock + (offset ?? 0) }

    init() {
        link.connected = { [weak self] in
            guard let self else { return }
            self.page = .arena
            self.qr = nil
            if self.side == .host && self.room?.drill == false { self.camera.identify() }
            self.cameraReady = self.room?.drill == true
            if !self.cameraReady { self.camera.start(.aim) }
            if self.room?.drill == false && UserDefaults.standard.bool(forKey:"roomCompass") &&
                self.compass.enabled &&
                CMMotionManager.availableAttitudeReferenceFrames().contains(.xTrueNorthZVertical) {
                self.motion.deviceMotionUpdateInterval = 0.1
                self.motion.startDeviceMotionUpdates(using:.xTrueNorthZVertical)
            }
            self.motion.accelerometerUpdateInterval = 0.05
            self.motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self, self.page == .arena, let data else { return }
                let a = data.acceleration
                let age = max(0,ProcessInfo.processInfo.systemUptime-data.timestamp)
                self.grip.sample(x:a.x,y:a.y,z:a.z,at:self.clock-age)
                self.updateGrip()
            }
            self.timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 40, repeats: true) { [weak self] _ in
                self?.tick()
            }
            if self.side == .host {
                self.publish(self.judge.snapshot(now: self.clock))
            }
        }
        link.interrupted = { [weak self] in
            guard let self else { return }
            self.aiming = false
            self.recovering = true
            self.sight = Sight()
            self.shots = ShotQueue()
            self.held = false
            self.setTorch(false)
            if self.side == .host, let state = self.judge.apply(.pause,from:.host,now:self.clock) {
                self.install(state)
            }
        }
        link.restored = { [weak self] in
            guard let self else { return }
            // Guests wait for the authoritative snapshot, which may be paused.
            guard self.side == .host else { return }
            self.recovering = false
            if self.game.scanning == self.side {
                self.verifying = false
                self.camera.identify()
            }
            self.publish(self.judge.snapshot(now:self.clock))
        }
        link.failed = { [weak self] message in self?.fail(message) }
        link.received = { [weak self] packet in self?.receive(packet) }
        camera.onError = { [weak self] message in self?.fail(message) }
        camera.onInterrupted = { [weak self] in
            guard let self else { return }
            self.setTorch(false)
            self.aiming = false
            self.submit(.pause)
            self.shots = ShotQueue()
            self.held = false
            self.sight = Sight()
            self.cameraReady = false
        }
        camera.onReady = { [weak self] in self?.cameraReady = true }
        camera.onSight = { [weak self] sample, pose in
            guard let self, self.page == .arena else { return }
            guard !self.recovering else { return }
            var current = sample
            if var frame = pose, !self.recovering, !self.game.paused, self.game.phase != .finished {
                frame.north = self.trueBearing()
                if let p = self.space.check(&current,frame,at:self.clock), self.link.online {
                    self.link.send(.position(p))
                }
            }
            if self.syncingAim && !self.game.paused && self.game.phase == .live {
                self.warmup.observe(current,at:self.clock)
            }
            self.sight = current
            self.resolveShots()
            if !self.recovering && current.fresh(self.clock) && current.zone == .torso && self.grip.held(self.clock) && self.game.scanning == self.side && !self.verifying {
                self.verifying = true
                self.submit(.verified)
            }
        }
        camera.onScan = { [weak self] room in
            guard let self, self.page == .scanning else { return }
            self.page = .connecting
            self.camera.stop()
            self.cameraReady = false
            self.room = room
            self.link.join(room)
        }
        pulse = load("pulse")
        charge = load("charge")
        rifle = load("carbine")
        bolt = load("bolt")
        tag = load("tag")
        hurt = load("hurt")
    }

    var torchAvailable: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back)?.hasTorch == true
    }

    func setTorch(_ enabled: Bool) {
        guard enabled != torch else { return }
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera,for:.video,position:.back),
              device.hasTorch else { torch = false; return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if enabled { try device.setTorchModeOn(level:0.5) }
            else { device.torchMode = .off }
            torch = enabled
        } catch { torch = device.isTorchActive }
    }

    func confirmed(_ loss: Int, point: CGPoint = CGPoint(x:0.5,y:0.5), now: Double) {
        numbers.removeAll { now - $0.at > 0.85 }
        numbers.append(DamageNumber(loss:loss,point:point,at:now,lane:numbers.count%3))
        play(tag,volume:0.65)
    }

    func host() { multiplayer(host:true) }
    func hostDrill() { startRoom(drill:true) }

    private func startRoom(drill: Bool) {
        leave()
        judge = Referee(drill:drill)
        game = judge.duel
        // Pairing requires both players to aim their phones without touching the screens.
        UIApplication.shared.isIdleTimerDisabled = true
        page = .hosting
        let room = Room(drill:drill)
        self.room = room
        guard let image = makeQR(room.code) else { fail("สร้าง QR ไม่สำเร็จ"); return }
        qr = image
        side = .host
        link.host(room)
    }

    private func makeQR(_ value: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(value.utf8)
        filter.correctionLevel = "M"
        guard let image = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 9, y: 9)),
              let cg = CIContext().createCGImage(image, from: image.extent) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    func scan() { multiplayer(host:false) }
    private func scanRoom() {
        leave()
        side = .guest
        UIApplication.shared.isIdleTimerDisabled = true
        page = .scanning
        camera.start(.scan)
    }

    func leave() {
        setTorch(false)
        recovering = false
        aiming = false
        numbers = []
        solo = false
        confirmLeave = false
        timer?.invalidate()
        timer = nil
        motion.stopAccelerometerUpdates()
        motion.stopDeviceMotionUpdates()
        space = RoomSpace()
        grip = Grip()
        warmup = AimWarmup()
        held = false
        lastSent = -Double.infinity
        shots = ShotQueue()
        camera.stop()
        link.stop()
        qr = nil
        serial = 0
        room = nil
        verifying = false
        hurtTime = -10
        lastHit = nil
        revision = 0
        offset = nil
        judge = Referee()
        effect = nil
        game = Duel()
        effectTime = 0
        cameraReady = false
        sight = Sight()
        page = .home
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func fail(_ message: String) {
        guard page != .home else { return }
        leave()
        error = message
        page = .error
    }

    private func receive(_ packet: Packet) {
        guard page == .arena else { return }
        switch (side, packet) {
        case (_, .position(let point)):
            if !game.drill && !recovering { space.receive(point,at:clock) }
        case (.host, .input(let request)):
            if let next = judge.receive(request, now: clock) { publish(next) }
        case (.guest, .state(let state)):
            guard state.revision > revision else { return }
            // Use monotonic clocks. Favor the sample with the shortest delivery delay.
            let delta = state.time - clock
            offset = max(offset ?? delta, delta)
            let retryPairing = recovering && game.scanning == side && state.duel.scanning == side
            install(state)
            recovering = false
            if retryPairing {
                verifying = false
                camera.identify()
            }
        default: break
        }
    }

    private func updateGrip() {
        guard link.online, !recovering, !syncingAim, cameraReady, game.phase == .live, !game.paused, game.scanning == nil else { return }
        let now = clock
        let up = grip.held(now)
        if up != held || (up && now-lastSent >= 0.16) {
            held = up
            lastSent = now
            submit(up ? .held : .flat)
        }
    }

    private func tick() {
        updateGrip()
        resolveShots()
        guard side == .host, link.online else { return }
        if let next = judge.tick(clock) { publish(next) }
    }

    private func publish(_ state: Snapshot) {
        link.send(.state(state))
        install(state)
    }

    private func install(_ state: Snapshot) {
        revision = state.revision
        if state.duel.round != game.round {
            numbers = []
            effect = nil
            hurtTime = -10
            lastHit = nil
        }
        if state.duel.scanning != nil && game.scanning == nil { space = RoomSpace() }
        if state.duel.scanning == side && game.scanning != side {
            verifying = false
            sight = Sight()
            camera.identify()
        }
        if !state.duel.drill && ((state.duel.scanning == nil && game.scanning == side.other) ||
            (state.duel.phase == .live && game.phase == .countdown) ||
            (game.paused && !state.duel.paused)) {
            sight = Sight()
            shots = ShotQueue()
            if state.duel.phase == .live {
                warmup.restart(at:clock)
                held = false
            }
            camera.resumeTracking()
        }
        if state.duel.drill && game.scanning != nil && state.duel.scanning == nil {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        if state.duel.paused || state.duel.phase != .live || state.duel.scanning != nil {
            aiming = false
            setTorch(false)
        }
        if state.duel.round == game.round {
            let count = game[side.other].hits.count
            for loss in state.duel[side.other].hits.dropFirst(count) {
                confirmed(loss,now:clock)
            }
        }
        if state.duel[side].hp < game[side].hp {
            let damage = game[side].hp - state.duel[side].hp
            lastHit = [HitZone.head,.torso,.arm,.leg].first { $0.damage == damage }
            hurtTime = clock
            feedback(.impact(side))
        }
        if state.duel[side].ammo == 0 && game[side].ammo > 0 { feedback(.reload(side)) }
        game = state.duel
        if game.active && warmup.blocksFire { warmup.activated() }
        if game.scanning != nil || game.phase != .live || game.paused {
            shots = ShotQueue()
            held = false
        } else if !game.active {
            effect = nil
        }
        guard let e = state.event else { return }
        if case .fire(let shooter, _) = e, shooter != side {
            feedback(e)
            return
        }
        if case .reload(let shooter) = e, shooter != side { return }
        effectTime = clock
        effect = e
        feedback(e)
    }

    func feedback(_ e: Effect) {
        let kind: UIImpactFeedbackGenerator.FeedbackStyle
        switch e {
        case .reload(let who):
            if who == side { play(solo ? bolt : charge, volume: 0.86) }
            return
        case .fire(let who, _):
            play(solo ? rifle : pulse, volume: who == side ? 0.8 : 0.38)
            kind = who == side ? .medium : .light
        case .impact(let victim):
            play(hurt,volume:0.93)
            kind = victim == side ? .heavy : .light
        }
        UIImpactFeedbackGenerator(style: kind).impactOccurred()
    }

    func submit(_ action: Move) {
        guard page == .arena, link.online, !recovering, cameraReady else { return }
        if side == .host {
            if let next = judge.apply(action, from: .host, now: clock) { publish(next) }
        } else {
            serial += 1
            link.send(.input(Request(round: game.round, serial: serial, move: action)))
        }
    }

    func trigger() {
        guard triggerReady, !game.paused, !game.drill, game.phase == .live, game.bothAlive, game.scanning == nil,
              game[side].refillAt == nil else { return }
        let now = clock
        shots.tap(game.active && grip.held(now) ? sight.damageZone(now) : .miss, at:now)
        resolveShots()
    }

    private func resolveShots() {
        let now = clock
        for zone in shots.resolve(sight,active:game.active && grip.held(now),now:now) {
            submit(.fire(zone:zone))
        }
    }

    private func load(_ name: String) -> AVAudioPlayer? {
        guard let path = Bundle.main.url(forResource: name, withExtension: "wav"),
              let player = try? AVAudioPlayer(contentsOf: path) else { return nil }
        player.prepareToPlay()
        return player
    }

    private func play(_ player: AVAudioPlayer?, volume: Float) {
        guard sound, let player else { return }
        player.volume = volume
        player.currentTime = 0
        player.play()
    }
}
