import Foundation

/// The same camera-space tracks are sampled by SceneKit, GLES and the export
/// tools. All displacements are relative to the grip. The lens stays still
/// while aiming. The handheld sway is additive and only visible at the hip.
struct WeaponMotion {
    enum Clip: Int, CaseIterable { case draw, idle, walk, fire, reload }
    struct Track {
        let seconds: Double
        let frames: Int
        let channels: [Float]
    }

    private static let width = 21
    private static let bank: [[Track]] = {
        #if os(macOS)
        let candidates = ["Resources/Sidearm", "../ios/Popback/Resources/Sidearm", "ios/Popback/Resources/Sidearm"]
        let url = candidates.map { URL(fileURLWithPath:$0+"/motion.pba") }.first { FileManager.default.fileExists(atPath:$0.path) }!
        #else
        let url = Bundle.main.bundleURL.appendingPathComponent("Sidearm/motion.pba")
        #endif
        let data = try! Data(contentsOf:url,options:.mappedIfSafe)
        return data.withUnsafeBytes { (raw:UnsafeRawBufferPointer) -> [[Track]] in
            var cursor=0
            func word() -> UInt32 {
                defer { cursor+=4 }
                return raw.loadUnaligned(fromByteOffset:cursor,as:UInt32.self)
            }
            precondition(word()==0x31414250 && word()==width)
            precondition(word()==Weapon.allCases.count && word()==Clip.allCases.count)
            let bank=Weapon.allCases.map { gun in
                Clip.allCases.map { clip -> Track in
                    let frames=Int(word()), seconds=Double(Float(bitPattern:word()))
                    let bytes=frames*width*4
                    let values=Array(UnsafeRawBufferPointer(rebasing: raw[cursor..<(cursor+bytes)]).bindMemory(to:Float.self))
                    cursor+=bytes
                    return Track(seconds:clip == .reload ? gun.reload : seconds,frames:frames,channels:values)
                }
            }
            precondition(cursor==raw.count)
            return bank
        }
    }()

    private let tracks: [Track]
    private(set) var values=[Float](repeating:0,count:width)
    private var previous:Double?
    private var elapsed=0.0, gait=0.0
    private var fireTime = -10.0, loadTime = -10.0
    private var stride:Float=0, speed:Float=0, aim:Float=0
    private(set) var spin:Float=0
    private(set) var sight:Float=0
    private(set) var shotAge=10.0
    private(set) var loadAge=10.0

    init(_ item:Weapon) { tracks=Self.bank[item.rawValue] }
    func length(_ clip:Clip) -> Double { tracks[clip.rawValue].seconds }
    private mutating func reset() {
        for i in values.indices { values[i]=0 }
    }
    private mutating func mix(_ clip:Clip,_ time:Double,_ weight:Float) {
        guard weight>0 else { return }
        let track=tracks[clip.rawValue]
        guard time>=0, time<track.seconds else { return }
        let k=time/track.seconds*Double(track.frames-1)
        let first=Int(k), f=Float(k-Double(first))
        let a=first*Self.width,b=min(first+1,track.frames-1)*Self.width
        for i in values.indices {
            let x=track.channels[a+i]
            values[i]+=(x+(track.channels[b+i]-x)*f)*weight
        }
    }
    mutating func sample(_ clip:Clip,at t:Double) {
        reset()
        mix(clip,t,1)
    }
    mutating func update(now:Double,walking:Bool,aimed:Bool,paused:Bool,
                         reduced:Bool,shot:Bool,reload:Bool) {
        let first=previous==nil
        let dt=paused ? 0:min(0.25,max(0,now-(previous ?? now)))
        previous=now
        if first { aim=aimed ? 1:0 }
        elapsed+=dt
        if shot { fireTime=elapsed }
        if reload { loadTime=elapsed }
        shotAge=elapsed-fireTime
        loadAge=elapsed-loadTime
        reset()
        if reduced || paused {
            aim=(paused || aimed) ? 1:0
            sight=aim
            speed=0
            stride=0
            return
        }
        let loading=loadAge<length(.reload)
        let firing=shotAge<length(.fire)
        aim=min(1,max(0,aim+Float(dt)*(aimed && !loading ? 7:-7)))
        sight=aim*aim*(3-2*aim)
        let move=walking && !aimed && !loading && !firing
        stride=min(1,max(0,stride+Float(dt)*(move ? 4.8:-8)))
        gait += dt*Double(stride)
        let hip=1-sight
        if !loading && !firing {
            mix(.draw,elapsed,hip)
        }
        mix(.idle,elapsed.truncatingRemainder(dividingBy:length(.idle)),hip*(1-stride))
        mix(.walk,gait.truncatingRemainder(dividingBy:length(.walk)),hip*stride)
        mix(.fire,shotAge,1)
        mix(.reload,loadAge,1)
        speed=min(1,max(0,speed+Float(dt)*(shotAge<0.10 ? 13:-3.8)))
        spin=(spin+speed*Float(min(dt,0.065))*17.4).truncatingRemainder(dividingBy:2*Float.pi)
    }
}

// A trigger pull is a continuous motion, even though damage is resolved one
// round at a time. The rotary assembly retains its phase across interruptions.
struct RotaryMotion {
    enum Clip:Int, CaseIterable {
        case idle, equip, walk, sprint, spinUp, fire, brake, reload, inspect, stow
        var firing:Bool { self == .spinUp || self == .fire }
        var cycling:Bool { self == .idle || self == .walk || self == .sprint || self == .fire }
        var seconds:Double {
            switch self {
            case .idle: return 199/60
            case .equip: return 0.92
            case .walk: return 1.30
            case .sprint: return 134/60
            case .spinUp: return 0.32
            case .fire: return 16/60
            case .brake: return 0.54
            case .reload: return Weapon.mini.reload
            case .inspect: return 9.65
            case .stow: return 0.54
            }
        }
    }
    private(set) var clip=Clip.idle
    private(set) var phase=0.0, spin=0.0
    private(set) var blend:Float=1, aim:Float=0
    private var last:Double?, elapsed=0.0, fade=0.0, speed=0.0
    private var sinceShot=10.0, sinceLoad=10.0
    private var inspectID=0
    private var raised:Float=0
    private var automated=false

    // Return true once per crossfade so the renderer only snapshots a pose
    // when the destination changes. Dropped frames never create extra shots.
    mutating func advance(now:Double,walking:Bool,aimed:Bool,paused:Bool,reduced:Bool,
                          shot:Bool,reload:Bool,inspect:Int=0,sprint:Bool=false) -> Bool {
        let fresh=last == nil
        let dt=min(0.25,max(0,now-(last ?? now)))
        last=now
        if paused || reduced {
            self=RotaryMotion()
            last=now
            inspectID=inspect
            raised=paused || aimed ? 1:0
            aim=raised
            return false
        }
        elapsed+=dt
        sinceShot=shot ? 0:sinceShot+dt
        sinceLoad=reload ? 0:sinceLoad+dt
        if reload { automated=shot }
        if shot && !reload { sinceLoad=10 }
        if fresh { raised=aimed ? 1:0 }
        let moving=walking && !aimed
        let rest:Clip=moving ? (sprint ? .sprint:.walk):.idle
        let delay=automated ? 0.10:0
        let loading=sinceLoad>=delay && sinceLoad<Clip.reload.seconds
        var next=clip
        if loading { next = .reload }
        else if sinceShot < 0.13 {
            if !clip.firing { next = .spinUp }
            else if elapsed>=Clip.spinUp.seconds && clip == .spinUp { next = .fire }
        } else if clip.firing { next = .brake }
        else if inspectID != inspect && !aimed { next = .inspect }
        else if fresh && !aimed { next = .equip }
        else if clip == .inspect && elapsed>=clip.seconds && !aimed && !moving { next = .stow }
        else if clip == .stow && elapsed>=clip.seconds && !aimed && !moving { next = .equip }
        else if clip.cycling || clip == .reload || elapsed>=clip.seconds ||
                    ((clip == .equip || clip == .inspect || clip == .stow) && (aimed || moving)) {
            next=rest
        }
        inspectID=inspect
        let changed=next != clip
        if changed {
            fade=fresh || next == .fire ? 0:next == .spinUp ? 0.055:next == .brake ? 0.072:0.14
            elapsed=next == .fire ? elapsed-Clip.spinUp.seconds:0
            clip=next
        }
        blend=fade>0 ? Float(min(1,elapsed/fade)):1
        if loading { phase=(sinceLoad-delay)/(clip.seconds-delay) }
        else {
            phase=elapsed/clip.seconds
            if clip.cycling { phase.formTruncatingRemainder(dividingBy:1) }
        }
        phase=min(1,max(0,phase))
        raised=min(1,max(0,raised+Float(dt)*(aimed && !loading ? 6:-6)))
        aim=raised*raised*(3-2*raised)
        // Smooth acceleration through the six-fold symmetry, including a
        // short tap, a restart during braking and the magazine's final shot.
        let old=speed
        speed=min(1,max(0,speed+dt*(clip.firing ? 7.5:-2.8)))
        spin=(spin+0.5*(old+speed)*dt*2*Double.pi/(6*Double(Weapon.mini.intervalMS)*0.001))
            .truncatingRemainder(dividingBy:2*Double.pi)
        return changed
    }
}
