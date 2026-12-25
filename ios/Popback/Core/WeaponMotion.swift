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
            let bank=Weapon.allCases.map { _ in
                Clip.allCases.map { _ -> Track in
                    let frames=Int(word()), seconds=Double(Float(bitPattern:word()))
                    let bytes=frames*width*4
                    let values=Array(UnsafeRawBufferPointer(rebasing: raw[cursor..<(cursor+bytes)]).bindMemory(to:Float.self))
                    cursor+=bytes
                    return Track(seconds:seconds,frames:frames,channels:values)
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
