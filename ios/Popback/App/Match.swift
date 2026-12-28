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

// Configure the session, decode samples and start the engine off the UI thread.
// One queue owns the bank, so even a shot during warm-up runs in input order.
private final class WeaponAudio {
    private let queue = DispatchQueue(label:"popback.audio", qos:.userInitiated)
    private var loaded:WeaponBank?
    private var bank:WeaponBank {
        if let loaded { return loaded }
        let result=WeaponBank(queue:queue)
        loaded=result
        return result
    }

    // A muted game must never start an audio session just to stop it.
    func prepare() { queue.async { [weak self] in _ = self?.bank } }

    func play(_ gun:Weapon, reloading:Bool = false, volume:Float,remote:Bool=false,preview:Bool=false,bearing:Double?=nil) {
        queue.async { [weak self] in
            self?.bank.play(gun,reloading:reloading,volume:volume,remote:remote,preview:preview,bearing:bearing)
        }
    }

    func release() { queue.async { [weak self] in self?.loaded?.release() } }

    func impact(received:Bool,bearing:Double?=nil) {
        queue.async { [weak self] in self?.bank.impact(received:received,bearing:bearing) }
    }

    func rotors(_ cues: [RotorMix?], takeoff: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if cues.isEmpty { self.loaded?.stopRotors() }
            else { self.bank.fly(cues, takeoff: takeoff) }
        }
    }

    func destroyed(_ i: Int) {
        queue.async { [weak self] in self?.loaded?.destroyed(i) }
    }

    func stop(keepFlight: Bool = false) {
        queue.async { [weak self] in self?.loaded?.stop(keepFlight: keepFlight) }
    }
}

// All clips are mono recordings at 44.1 kHz. Reserve three independent voices
// for reloading, landing a hit and taking damage so none cuts off a shot.
private final class WeaponBank {
    private let engine = AVAudioEngine()
    let drones: DroneAudio
    private let environment = AVAudioEnvironmentNode()
    private let surround = DiscreteSurround()
    private var discreteOutput: AVAudioSourceNode?
    private var routeObserver: NSObjectProtocol?
    private static let shotCount = 11
    // The last two voices isolate local and remote M134s. A new round
    // extends the loop deadline without stacking another burst on top.
    private let voices = (0..<(WeaponBank.shotCount + 5)).map { _ in AVAudioPlayerNode() }
    private let queue:DispatchQueue
    private var deadlines=[DispatchWorkItem?](repeating:nil,count:2)
    private var looping=[false,false]
    private var level:[Float]=[0,0]
    private var motorBearing: [Double?] = [nil,nil]
    private var clips = [String:AVAudioPCMBuffer]()
    private var variant = [String:Int]()
    private var cursor = 0
    private let format = AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!

    init(queue:DispatchQueue) {
        self.queue=queue
        try? AVAudioSession.sharedInstance().setCategory(.playback,options:[.mixWithOthers])
        let session = AVAudioSession.sharedInstance()
        try? session.setActive(true)
        engine.attach(environment)
        CombatSpatial.configure(environment)
        let useSurround = session.maximumOutputNumberOfChannels >= 8
        if useSurround { try? session.setPreferredOutputNumberOfChannels(8) }
        let surroundRate = session.sampleRate > 0 ? session.sampleRate : 48000
        let output = CombatSpatial.output(rate:surroundRate,surround:useSurround && session.outputNumberOfChannels == 8)
        engine.connect(environment,to:engine.mainMixerNode,format:CombatSpatial.output(rate:44100,surround:false))
        drones = DroneAudio(engine:engine,format:format,environment:environment)
        let reports = Set(Weapon.allCases.flatMap { gun in
            [gun.report+"0", gun.report+"1"] + (gun.lob ? [] : ["load_"+gun.handling])
        }).union(["liftoff", "spindown", "rotor0", "rotor1", "rotor2"])
        let directory = Bundle.main.bundleURL.appendingPathComponent("Sidearm/Sounds")
        let rotary:Set<String>=["spin","burst","brake"]
        for name in reports.union(["tag","hurt"]).union(rotary) {
            let root = rotary.contains(name) ? Bundle.main.bundleURL.appendingPathComponent("Sidearm/Minigun")
                : reports.contains(name) ? directory : Bundle.main.bundleURL
            let url = root.appendingPathComponent(name+".wav")
            guard let file = try? AVAudioFile(forReading:url),
                  let samples = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(file.length)),
                  (try? file.read(into:samples)) != nil else { continue }
            clips[name] = samples
        }
        for voice in voices {
            engine.attach(voice)
            engine.connect(voice,to:environment,format:format)
        }
        if output.channelCount == 8 { connectSurround(output) }
        engine.prepare()
        routeObserver = NotificationCenter.default.addObserver(forName:AVAudioSession.routeChangeNotification,
            object:nil,queue:nil) { [weak self] _ in
            self?.queue.async { [weak self] in self?.refreshRoute() }
        }
    }

    deinit {
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }

    private func connectSurround(_ output: AVAudioFormat) {
        let node = surround.node(format:output)
        engine.attach(node)
        engine.disconnectNodeOutput(engine.mainMixerNode)
        engine.connect(node,to:engine.outputNode,format:output)
        discreteOutput = node
    }

    private func refreshRoute() {
        let session = AVAudioSession.sharedInstance()
        let wantsSurround = session.maximumOutputNumberOfChannels >= 8
        if wantsSurround && session.outputNumberOfChannels != 8 {
            try? session.setPreferredOutputNumberOfChannels(8)
        }
        let surround = wantsSurround && session.outputNumberOfChannels == 8
        guard (discreteOutput != nil) != surround else { return }
        stop(keepFlight:false)
        engine.stop()
        if let node = discreteOutput { engine.detach(node); discreteOutput = nil }
        if surround {
            connectSurround(CombatSpatial.output(rate:session.sampleRate,surround:true))
        } else {
            engine.connect(engine.mainMixerNode,to:engine.outputNode,format:nil)
        }
        engine.prepare()
    }

    func destroyed(_ i: Int) {
        if discreteOutput != nil {
            surround.stop(100+i)
            if let clip = clips["spindown"], let cue = rotorCues[i] {
                surround.play(120+i,clip,bearing:cue.bearing,volume:cue.gain*0.85,loop:false)
            }
        } else { drones.destroyed(i, clip:clips["spindown"]) }
    }

    private var rotorCues = Array<RotorMix?>(repeating:nil,count:6)

    func stopRotors() {
        drones.stop(keepTails:true)
        for i in 100...106 { surround.stop(i) }
    }

    func fly(_ cues: [RotorMix?], takeoff: Bool) {
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        guard discreteOutput != nil else {
            drones.update(cues, takeoff: takeoff, clips: clips)
            return
        }
        for i in rotorCues.indices {
            let cue = cues.indices.contains(i) ? cues[i] : nil
            rotorCues[i] = cue
            guard let cue, let clip = clips["rotor"+String(i%3)] else {
                surround.stop(100+i)
                continue
            }
            if surround.playing(100+i) {
                surround.update(100+i,bearing:cue.bearing,volume:cue.gain,speed:cue.rate)
            } else {
                surround.play(100+i,clip,bearing:cue.bearing,volume:cue.gain,loop:true,speed:cue.rate)
            }
        }
        if takeoff, let cue = cues.compactMap({$0}).first, let clip = clips["liftoff"] {
            surround.play(106,clip,bearing:cue.bearing,volume:0.21,loop:false)
        }
    }

    func stop(keepFlight: Bool) {
        for i in deadlines.indices {
            deadlines[i]?.cancel()
            deadlines[i]=nil
            looping[i]=false
        }
        for (id,voice) in voices.enumerated() { voice.stop(); surround.stop(id) }
        if keepFlight { return }
        drones.stop()
        surround.clear()
        engine.pause()
    }

    func impact(received:Bool,bearing:Double?=nil) {
        schedule(received ? "hurt" : "tag", voice:voices[Self.shotCount + (received ? 2 : 1)],
                 volume:received ? 0.93 : 0.65,bearing:bearing)
    }

    func release(_ i:Int=0) {
        guard deadlines[i] != nil else { return }
        deadlines[i]?.cancel()
        deadlines[i]=nil
        let sustained=looping[i]
        looping[i]=false
        // The initial attack is finite. Only a sustained stream needs braking.
        if sustained {
            let voice=voices[Self.shotCount+3+i]
            voice.stop()
            surround.stop(Self.shotCount+3+i)
            schedule("brake",voice:voice,volume:level[i],bearing:motorBearing[i])
        }
    }

    private func spin(_ i:Int,_ volume:Float,_ preview:Bool,_ bearing:Double?) {
        let voice=voices[Self.shotCount+3+i]
        level[i]=volume
        motorBearing[i] = bearing
        if deadlines[i] != nil {
            surround.update(Self.shotCount+3+i,bearing:bearing,volume:volume)
            CombatSpatial.place(voice,at:CombatSpatial.position(bearing),in:environment)
            voice.volume = volume * ShotDirection.gain(bearing)
        }
        if deadlines[i] == nil {
            schedule("spin",voice:voice,volume:volume,bearing:bearing)
            if preview, let loop=clips["burst"] {
                if discreteOutput != nil {
                    schedule("burst",voice:voice,volume:volume,loop:true,bearing:bearing)
                } else { voice.scheduleBuffer(loop,at:nil,options:.loops) }
                looping[i]=true
            }
        } else if !looping[i] {
            schedule("burst",voice:voice,volume:volume,loop:true,bearing:bearing)
            looping[i]=true
        }
        deadlines[i]?.cancel()
        let job=DispatchWorkItem { [weak self] in self?.release(i) }
        deadlines[i]=job
        queue.asyncAfter(deadline:.now()+(preview ? 0.87:0.13),execute:job)
    }

    func play(_ gun:Weapon, reloading:Bool, volume:Float,remote:Bool,preview:Bool,bearing:Double?) {
        if gun.lob && reloading { return }
        let i=remote ? 1:0
        if gun == .mini && !reloading && clips["burst"] != nil {
            spin(i,volume,preview,bearing)
            return
        }
        release(i)
        let n = variant[gun.report, default:0]
        let name = reloading ? "load_"+gun.handling : gun.report+String(n)
        schedule(name, voice:voices[reloading ? Self.shotCount : cursor], volume:volume,bearing:bearing)
        if !reloading {
            variant[gun.report] = 1-n
            cursor = (cursor+1) % Self.shotCount
        }
    }

    private func schedule(_ name:String, voice:AVAudioPlayerNode, volume:Float,loop:Bool=false,bearing:Double?=nil) {
        guard let samples = clips[name] else { return }
        if !engine.isRunning {
            do { try engine.start() } catch { return }
        }
        if discreteOutput != nil, let id = voices.firstIndex(where:{$0 === voice}) {
            surround.play(id,samples,bearing:bearing,volume:volume,loop:loop)
            return
        }
        CombatSpatial.place(voice,at:CombatSpatial.position(bearing),in:environment)
        voice.volume = volume * ShotDirection.gain(bearing)
        voice.scheduleBuffer(samples, at:nil, options:loop ? [.interrupts,.loops]:.interrupts)
        if !voice.isPlaying { voice.play() }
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
    @Published var sound = true {
        didSet {
            if !sound { arsenal.stop() }
        }
    }
    @Published var recovering = false
    @Published var torch = false
    @Published var aiming = false
    @Published var controls = ControlLayout()
    var zoom: CGFloat { aiming ? 1.5 : 1 }
    @Published var numbers: [DamageNumber] = []
    var solo = false
    private let arsenal = WeaponAudio()
    @Published var confirmLeave = false
    let camera = Lens()
    let link = RoomLink()
    @Published var weapon = Weapon.pistol
    @Published var chooseSize = false
    @Published var dark = false
    @Published var needsTracking = false
    @Published private(set) var analysisUnavailable = false
    private var analysisFailedAt: Double?
    @Published private(set) var qr: UIImage?
    private var size = 2
    private var team: Squad?
    private var channels = [RoomLink]()
    private var offline = Set<Int>()
    private var teamRoom: Bool { game.roster != nil }
    func create(_ count:Int) { size = count; host() }
    private func teamUpdate() {
        guard let frames = team?.frames(clock) else { return }
        for (index,channel) in channels.enumerated() where channel.online {
            channel.send(.state(frames[index+1]))
        }
        install(frames[0])
    }
    private func arrived(_ seat:Int, new:Bool) {
        team?.connect(seat,true,at:clock)
        offline.remove(seat)
        recovering = !offline.isEmpty
        if new {
            qr = nil
            if seat+1<size {
                let next=RoomLink(), invite=Room()
                channels.append(next)
                qr = makeQR(invite.code)
                next.connected = { [weak self] in self?.arrived(seat+1,new:true) }
                next.restored = { [weak self] in self?.arrived(seat+1,new:false) }
                next.interrupted = { [weak self] in self?.lostSeat(seat+1) }
                next.received = { [weak self] packet in
                    guard let self, case .input(let request) = packet else { return }
                    if self.team?.receive(request,from:seat+1,at:self.clock) == true { self.teamUpdate() }
                }
                next.failed = { [weak self] reason in self?.fail(reason) }
                next.host(invite)
            }
        }
        teamUpdate()
    }
    private func lostSeat(_ seat:Int) {
        tilt=TiltPause()
        offline.insert(seat)
        recovering = true
        sight = Sight()
        held = false
        setTorch(false)
        shots = ShotQueue()
        team?.connect(seat,false,at:clock)
        teamUpdate()
    }
    private var resumeAfterLoss=false
    private var judge = Referee()
    private var serial = 0
    private var revision = 0
    private var offset: Double?
    private var timer: Timer?
    private let motion = CMMotionManager()
    private var grip = Grip()
    private var tilt = TiltPause()
    var gait = Gait()
    var weaponBankAngle = WeaponBankAngle()
    private let compass = CompassAccess()
    private var history=TargetHistory()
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
    private var drillCamera = DodgeDrill()
    var isDrillCamera: Bool { side == .guest && room?.drill == true }
    private let marks = SurfaceMarks()
    private var lastPerson = -Double.infinity
    private var clearSurface:Bool {
        sight.current(clock) && clock-lastPerson > 0.45 && !sight.verified && !sight.crowded && !sight.personObserved
    }
    var field = CombatField()
    var supplyAge: Double { time-game.beginAt }
    // A heavy model upload can delay a grip heartbeat. Keep only the intended
    // weapon, never a toggle or a deferred shot. The host still checks presence.
    private var pendingSwap: (target: Weapon, expiry: Double, retry: Double)?
    private var peerLoadUntil = -Double.infinity
    private var canExchange: Bool {
        let player=game[side]
        return page == .arena && link.online && cameraReady && !recovering &&
            game.phase == .live && !game.paused && !game.drill && game.scanning == nil &&
            player.refillAt == nil && player.hp>0 && player.ammo>0 && supplyAge>=8
    }
    var pickupReady: Bool {
        canExchange && game[side].reserve == nil && field.centered(supplyAge)
    }
    func exchange() {
        let player=game[side], now=clock
        guard canExchange, player.reserve != nil || field.hits == 3,
              pendingSwap == nil, now-field.lastSwap>0.45 else { return }
        shots=ShotQueue()
        releaseTrigger()
        pendingSwap=(player.reserve ?? field.selected(in:player.supplyChoices),max(now+1.5,peerLoadUntil),now)
        flushSwap()
    }
    private func flushSwap() {
        guard let pending=pendingSwap else { return }
        let now=clock
        guard canExchange, !grip.flatSample(now), now<=pending.expiry, game[side].weapon != pending.target else {
            pendingSwap=nil
            return
        }
        guard game.active, grip.held(now), now>=pending.retry else { return }
        pendingSwap?.retry=now+0.25
        updateGrip(beforeInput:true)
        submit(.equip(weapon:pending.target))
    }
    @Published private var warmup = AimWarmup()
    var syncingAim: Bool { !game.drill && warmup.waiting }
    var triggerReady: Bool {
        cameraReady && !recovering && !warmup.blocksFire && game.active && sight.current(clock)
    }
    private(set) var side: Side = .host
    private var room: Room?
    private(set) var hurtTime = -10.0
    private(set) var lastHit: HitZone?
    var clock: Double { GameClock.now }
    var time: Double { clock + (offset ?? 0) }

    init() {
        link.connected = { [weak self] in
            guard let self else { return }
            self.page = .arena
            if self.sound { self.arsenal.prepare() }
            self.qr = nil

            self.cameraReady = self.room?.drill == true && self.side == .host
            if !self.cameraReady { self.camera.start(.aim,singlePlayer:self.isDrillCamera) }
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
                self.field.lower(-a.z)
                self.grip.sample(x:a.x,y:a.y,z:a.z,at:self.clock-age)
                self.updateGrip()
                guard age<0.25 else { return }
                // In landscape the long axis is screen-up. Its gravity sign
                // selects the handset orientation without a display rotation callback.
                self.weaponBankAngle.sample(landscapeX:a.x,y:a.y,at:data.timestamp)
                let active=self.game.phase == .live && self.game.scanning == nil && self.game.bothAlive &&
                    !self.recovering && self.cameraReady && self.link.online && UIApplication.shared.applicationState == .active
                guard !self.isDrillCamera else { return }
                let live=active && !self.game.paused
                self.gait.sample(x:a.x,y:a.y,z:a.z,at:data.timestamp,live:live)
                if self.tilt.lift(x:a.x,y:a.y,z:a.z,at:data.timestamp,paused:self.game.paused,enabled:active) {
                    self.submit(.resume)
                } else if live && self.tilt.sample(x:a.x,y:a.y,z:a.z,at:data.timestamp,live:true) {
                    self.submit(.pause,gesture:true)
                }
            }
            self.timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 40, repeats: true) { [weak self] _ in
                self?.tick()
            }
            if self.side == .host {
                if self.team != nil { self.arrived(1,new:true) }
                else { self.publish(self.judge.snapshot(now: self.clock)) }
            }
        }
        link.interrupted = { [weak self] in
            guard let self else { return }
            if self.team != nil { self.lostSeat(1); return }
            self.aiming = false
            self.tilt=TiltPause()
            self.history=TargetHistory()
            self.space=RoomSpace()
            self.pendingSwap=nil
            self.recovering = true
            self.sight = Sight()
            self.shots = ShotQueue()
            self.drillCamera = DodgeDrill()
            self.held = false
            self.setTorch(false)
            if self.side == .host {
                let loss=self.judge.interrupt(now:self.clock)
                self.resumeAfterLoss=loss.resume
                if let state=loss.state { self.install(state) }
            }
        }
        link.restored = { [weak self] in
            guard let self else { return }
            // Guests wait for the authoritative snapshot, which may be paused.
            guard self.side == .host else { return }
            if self.team != nil { self.arrived(1,new:false); return }
            self.recovering = false
            // Deliver the paused state first. Both cameras must reacquire after
            // resume. Never resume a manual pause or an unavailable host camera.
            self.publish(self.judge.snapshot(now:self.clock))
            if self.resumeAfterLoss && self.cameraReady && UIApplication.shared.applicationState == .active {
                self.submit(.resume)
            }
            self.resumeAfterLoss=false
        }
        link.failed = { [weak self] message in self?.fail(message) }
        link.received = { [weak self] packet in self?.receive(packet) }
        camera.onError = { [weak self] message in self?.fail(message) }
        camera.onInterrupted = { [weak self] in
            guard let self else { return }
            self.resumeAfterLoss=false
            self.setTorch(false)
            self.aiming = false
            self.submit(.pause)
            self.shots = ShotQueue()
            self.drillCamera = DodgeDrill()
            self.held = false
            self.sight = Sight()
            self.cameraReady = false
        }
        camera.onLight = { [weak self] value in if self?.dark != value { self?.dark = value } }
        camera.onReady = { [weak self] in self?.cameraReady = true }
        camera.onSight = { [weak self] sample, pose in
            guard let self, self.page == .arena else { return }
            guard !self.recovering else { return }
            if sample.analysisFailed {
                if self.analysisFailedAt == nil { self.analysisFailedAt = self.clock }
                if !self.analysisUnavailable, let first = self.analysisFailedAt, self.clock-first >= 0.5 {
                    self.analysisUnavailable = true
                }
                self.sight = .unavailable
                self.shots = ShotQueue()
                if self.isDrillCamera { self.updateDrill(.unavailable) }
                return
            }
            self.analysisFailedAt = nil
            if self.analysisUnavailable { self.analysisUnavailable = false }
            let limited = pose?.tracked == false
            if self.needsTracking != limited { self.needsTracking=limited }
            if sample.personObserved || sample.verified || sample.crowded {
                self.lastPerson=self.clock
                self.marks.clear()
            }
            var current = sample
            if self.teamRoom || self.isDrillCamera {
                if let frame=pose, RoomSpace.blocked(front:frame.front,torso:frame.torso) { current.zone = .miss }
                if self.teamRoom && !self.game.enemy(current.color) { current.zone = .miss; current.label = nil }
            } else if var frame = pose, !self.game.paused, self.game.phase != .finished {
                frame.north = self.trueBearing()
                if let p = self.space.check(&current,frame,at:self.clock), self.link.online {
                    self.link.send(.position(p))
                }
            }
            if self.syncingAim && !self.game.paused && self.game.phase == .live {
                self.warmup.observe(current,at:self.clock)
            }
            if !self.game.drill && self.game.phase == .live && !self.game.paused && !self.recovering {
                current=self.history.filter(current,team:self.teamRoom,now:self.clock)
            }
            self.sight = current
            if self.isDrillCamera { self.updateDrill(current) }
            self.resolveShots()
        }
        camera.onScan = { [weak self] room in
            guard let self, self.page == .scanning else { return }
            self.page = .connecting
            self.camera.stop()
            self.cameraReady = false
            self.room = room
            self.link.join(room)
        }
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
        if sound { arsenal.impact(received:false,bearing:ShotDirection.screen(Double(point.x))) }
    }

    func host() { multiplayer(host:true) }
    func hostDrill() { startRoom(drill:true) }

    private func startRoom(drill: Bool) {
        leave()
        judge = Referee(drill:drill)
        if !drill && size>2 { team = Squad(count:size); channels = [link] }
        game = judge.duel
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
        resumeAfterLoss=false
        pendingSwap=nil
        arsenal.stop()
        setTorch(false)
        recovering = false
        aiming = false
        numbers = []
        solo = false
        confirmLeave = false
        timer?.invalidate()
        timer = nil
        motion.stopAccelerometerUpdates()
        weaponBankAngle = WeaponBankAngle()
        motion.stopDeviceMotionUpdates()
        history=TargetHistory()
        space = RoomSpace()
        grip = Grip()
        tilt = TiltPause()
        warmup = AimWarmup()
        held = false
        lastSent = -Double.infinity
        shots = ShotQueue()
        drillCamera = DodgeDrill()
        marks.clear()
        camera.stop()
        channels.dropFirst().forEach { $0.stop() }
        channels = []
        team = nil
        offline.removeAll()
        dark = false
        needsTracking = false
        analysisFailedAt = nil
        analysisUnavailable = false
        link.stop()
        qr = nil
        serial = 0
        room = nil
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
            // The main timer can run after the socket callback on a busy frame.
            // Recheck our own sensor only. Never infer the peer's grip from a shot.
            switch request.move {
            case .fire, .tag, .equip: updateGrip()
            default: break
            }
            if team != nil {
                if team?.receive(request,from:1,at:clock) == true { teamUpdate() }
            } else if let next = judge.receive(request, now: clock) { publish(next) }
        case (.guest, .state(let state)):
            guard state.revision > revision else { return }
            guard state.duel.drill == isDrillCamera else { fail("โหมดห้องไม่ตรงกัน โปรดสแกนใหม่"); return }
            // Use monotonic clocks. Favor the sample with the shortest delivery delay.
            let delta = state.time - clock
            offset = max(offset ?? delta, delta)
            install(state)
            recovering = false
        default: break
        }
    }

    private func updateGrip(beforeInput:Bool=false) {
        guard link.online, !recovering, !syncingAim, cameraReady, game.phase == .live, !game.paused, game.scanning == nil else { return }
        let now = clock
        let up = grip.held(now) && !analysisUnavailable
        // A missing sample is not proof that the phone was put down.
        if !up && !grip.flatSample(now) { held=false; lastSent = -.infinity; return }
        if up != held || now-lastSent >= (beforeInput && up ? 0.08 : 0.16) {
            held = up
            lastSent = now
            submit(up ? .held : .flat)
        }
    }

    private func updateDrill(_ sample: Sight) {
        let now = clock
        let before = drillCamera.status
        let active = game.drill && game.active && !game.paused && game.phase == .live &&
            game.bothAlive && grip.held(now) && !recovering && cameraReady && !dark
        let me = game[side]
        let fire = drillCamera.sample(sample,active:active,ready:me.refillAt == nil && me.ammo>0,now:now)
        if before != drillCamera.status { submit(drillCamera.status) }
        if drillCamera.status != .locked { shots = ShotQueue() }
        if fire { shots.tap(sample,at:now) }
    }

    private func tick() {
        updateGrip()
        if field.hits == 3 && game[side].reserve == nil { exchange() }
        flushSwap()
        if isDrillCamera && drillCamera.expired(clock) { updateDrill(Sight()) }
        resolveShots()
        guard side == .host, link.online else { return }
        if team != nil {
            if team?.tick(clock) == true { teamUpdate() }
            return
        }
        if let next = judge.tick(clock) { publish(next) }
    }

    private func publish(_ state: Snapshot) {
        link.send(.state(state))
        install(state)
    }

    private func install(_ state: Snapshot) {
        revision = state.revision
        if state.duel.round != game.round || state.duel.paused { marks.clear() }
        if state.duel.paused && !game.paused { arsenal.stop() }
        if game.paused && !state.duel.paused || state.duel.round != game.round { tilt=TiltPause() }
        if state.duel.round != game.round {
            numbers = []
            effect = nil
            hurtTime = -10
            lastHit = nil
        }
        if state.duel.round != game.round || (game.paused && !state.duel.paused) ||
           (game.phase == .countdown && state.duel.phase == .live) {
            history=TargetHistory()
            space = RoomSpace()
        }
        if isDrillCamera && (!state.duel.active || state.duel.paused || state.duel.phase != .live) {
            drillCamera = DodgeDrill()
            shots = ShotQueue()
        }
        if (!state.duel.drill || isDrillCamera) && ((state.duel.phase == .live && game.phase == .countdown) ||
            (game.paused && !state.duel.paused)) {
            sight = Sight()
            shots = ShotQueue()
            if !state.duel.drill && state.duel.phase == .live {
                warmup.restart(at:clock)
                held = false
            }
            camera.resumeTracking()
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
            field.damaged(at:clock,bearing:teamRoom || game.drill ? nil:space.bearing(clock))
            feedback(.impact(side),bearing: remoteBearing(state.sourceSeat))
        }
        // The last shot must reach the motor before the automatic reload stops it.
        let autoReload = state.duel[side].ammo == 0 && game[side].ammo > 0 && !state.duel[side].weapon.lob
        defer { if autoReload { feedback(.reload(side)) } }
        if state.duel.round != game.round || state.duel.paused || state.duel.phase != .live {
            field.reset()
            pendingSwap=nil
            peerLoadUntil = -.infinity
        } else if game[side.other].weapon != state.duel[side.other].weapon {
            // A simultaneous pickup can arrive while the other rig is loading.
            // Retry only the same item and only after both grips are fresh.
            peerLoadUntil = clock + 8
            pendingSwap?.expiry = peerLoadUntil
        }
        if weapon != state.duel[side].weapon {
            pendingSwap=nil
            field.lastSwap=clock
            marks.clear(); shots=ShotQueue(); arsenal.stop(); effect=nil
        }
        game = state.duel
        weapon = game[side].weapon
        if game.active && warmup.blocksFire { warmup.activated() }
        if game.scanning != nil || game.phase != .live || game.paused {
            shots = ShotQueue()
            held = false
        } else if !game.active {
            effect = nil
        }
        guard let e = state.event else { return }
        if case .fire(let shooter, _) = e, shooter != side {
            if state.sourceSeat.map({ game.enemy($0) }) ?? true {
                let origin = sight.fresh(clock) && (state.sourceSeat == nil || sight.color == state.sourceSeat) ? sight.shoulder : nil
                field.record(state.sourceWeapon ?? game[shooter].weapon,at:clock,remote:true,point:origin,zoom:zoom,
                             hit:state.targetSeat.map { $0 == game.seat } ?? (e != .fire(shooter,.miss)))
            }
            feedback(e,source:state.sourceWeapon,bearing:remoteBearing(state.sourceSeat))
            return
        }
        if case .reload(let shooter) = e, shooter != side { return }
        if case .fire(let who,let zone) = e, who == side {
            let crate = zone == .miss && field.confirmStrike(clock,serial:state.inputSerial)
            marks.confirm(camera.renderView,miss:!crate && zone == .miss && clearSurface,weapon:weapon)
            field.record(weapon,at:clock,remote:false,hit:zone != .miss)
        }
        effectTime = clock
        effect = e
        feedback(e)
    }

    func preview(_ item:Weapon,listen:Bool=false) {
        if sound { arsenal.play(item,volume:0.62,preview:listen) }
    }

    func releaseTrigger() { arsenal.release() }

    func previewReload(_ item:Weapon) {
        if sound { arsenal.play(item,reloading:true,volume:0.62) }
    }

    func stopPreview() { arsenal.stop() }

    func changeTrainingWeapon(_ item: Weapon) {
        arsenal.stop(keepFlight: true)
        weapon = item
    }

    func flightSound(_ cues: [RotorMix?], takeoff: Bool) {
        if sound { arsenal.rotors(cues, takeoff: takeoff) }
    }

    func droneDestroyed(_ i: Int) {
        if sound { arsenal.destroyed(i) }
    }

    private func remoteBearing(_ seat: Int?) -> Double? {
        guard !game.drill else { return nil }
        if !teamRoom, let angle = space.bearing(clock) { return angle }
        guard sight.fresh(clock), !sight.crowded, (!teamRoom || seat == sight.color),
              let center = sight.shoulder else { return nil }
        return ShotDirection.screen(Double(center.x))
    }

    func feedback(_ e: Effect,source:Weapon? = nil,bearing:Double? = nil) {
        let kind: UIImpactFeedbackGenerator.FeedbackStyle
        switch e {
        case .reload(let who):
            if sound && who == side { arsenal.play(weapon,reloading:true,volume:0.76) }
            return
        case .fire(let who, _):
            if sound {
                let gun:Weapon = who == side ? weapon : (solo ? .m16 : source ?? game[who].weapon)
                arsenal.play(gun,volume: who == side ? 0.72:0.34,remote:who != side,bearing:who == side ? nil : bearing)
            }
            kind = who == side ? .medium : .light
        case .impact(let victim):
            if sound { arsenal.impact(received:true,bearing:bearing) }
            kind = victim == side ? .heavy : .light
        }
        UIImpactFeedbackGenerator(style: kind).impactOccurred()
    }

    func submit(_ action: Move,gesture:Bool=false) {
        if action == .pause { resumeAfterLoss=false }
        if !gesture && (action == .pause || action == .resume) { tilt=TiltPause() }
        guard page == .arena, link.online, !recovering, cameraReady else { return }
        if side == .host {
            if team != nil {
                if team?.apply(action,from:0,at:clock) == true { teamUpdate() }
            } else if let next = judge.cameraFire(action, from: .host, now: clock) { publish(next) }
        } else {
            serial += 1
            link.send(.input(Request(round: game.round, serial: serial, move: action)))
        }
    }

    func trigger() {
        if pickupReady {
            let now=clock
            if game.active && grip.held(now) && field.requestStrike(now,serial:side == .guest && !teamRoom ? serial+1:nil) {
                shots=ShotQueue()
                submit(teamRoom ? .tag(zone:.miss,target:-1) : .fire(zone:.miss))
            }
            return
        }
        guard pendingSwap == nil else { return }
        guard triggerReady, !game.paused, !game.drill, game.phase == .live, game.bothAlive, game.scanning == nil,
              game[side].refillAt == nil else { return }
        let now = clock
        guard grip.held(now) else { return }
        marks.aim(camera.renderView,clearSight:clearSurface,
                  weapon:weapon,remaining:game[side].ammo)
        shots.tap(sight,at:now,team:teamRoom)
        resolveShots()
    }

    private func resolveShots() {
        let now = clock
        for zone in shots.resolve(sight,active:game.active && grip.held(now),now:now) {
            if !isDrillCamera || zone != .miss {
                if zone != .miss { updateGrip(beforeInput:true) }
                submit(teamRoom ? .tag(zone:zone,target:sight.color) : .fire(zone:zone))
            }
        }
    }

}
