import AVFoundation
import simd

// Camera coordinates in metres. Keep the motor audible outside the field of view.
struct RotorMix {
    let gain, pan, rate: Float
    let position: AVAudio3DPoint
    var bearing: Double { Double(atan2(position.x,-position.z))*180 / .pi }

    init(position p: SIMD3<Float>, covered: Bool, approach: Float, boss: Bool, index: Int) {
        position = AVAudio3DPoint(x:p.x,y:p.y,z:p.z)
        let distance = max(0.1, simd_length(p))
        let rear = max(0, p.z / distance)
        let reach = min(1, 1.25 / distance)
        gain = (boss ? 0.39 : 0.235) * reach * (1 - 0.32 * rear)
            * (covered ? 0.34 : 1) * (1 + 0.35 * approach)
        pan = min(0.9, max(-0.9, 1.45 * p.x / distance))
        rate = (boss ? 0.72 : 0.97 + 0.032 * Float(index % 3 - 1)) * (1 + 0.13 * approach)
    }
}

// Installed before the shared engine is prepared. Only the audio queue touches these nodes.
final class DroneAudio {
    private let players = (0..<6).map { _ in AVAudioPlayerNode() }
    private let motors = (0..<6).map { _ in AVAudioUnitVarispeed() }
    private let spatialVoices = (0..<6).map { _ in AVAudioMixerNode() }
    private let rise = AVAudioPlayerNode()
    private let tails = (0..<6).map { _ in AVAudioPlayerNode() }

    private let environment: AVAudioEnvironmentNode?
    private var positions = Array(repeating:AVAudio3DPoint(x:0,y:0,z:-1),count:6)

    init(engine: AVAudioEngine, format: AVAudioFormat, environment: AVAudioEnvironmentNode? = nil) {
        self.environment = environment
        let mixer: AVAudioNode = environment.map { $0 as AVAudioNode } ?? engine.mainMixerNode
        engine.attach(rise)
        engine.connect(rise, to: mixer, format: format)
        for i in players.indices {
            engine.attach(tails[i])
            engine.connect(tails[i], to: mixer, format: format)
            engine.attach(players[i])
            engine.attach(motors[i])
            engine.connect(players[i], to: motors[i], format: format)
            if environment == nil {
                engine.connect(motors[i], to: mixer, format: format)
            } else {
                engine.attach(spatialVoices[i])
                engine.connect(motors[i], to: spatialVoices[i], format: format)
                engine.connect(spatialVoices[i], to: mixer, format: format)
            }
        }
    }

    // Trigger only for a confirmed destruction. Losing tracking must be silent.
    func destroyed(_ i: Int, clip: AVAudioPCMBuffer?) {
        let voice = players[i]
        guard voice.isPlaying, let clip else { return }
        let tail = tails[i]
        if let environment { CombatSpatial.place(tail, at:positions[i], in:environment) }
        else { tail.pan = voice.pan }
        tail.volume = voice.volume * 0.85
        voice.stop()
        tail.scheduleBuffer(clip, at:nil, options:.interrupts)
        tail.play()
    }

    func stop(keepTails: Bool = false) {
        for voice in players where voice.isPlaying { voice.stop() }
        if !keepTails { for tail in tails { tail.stop() } }
        rise.stop()
    }

    func update(_ cues: [RotorMix?], takeoff: Bool, clips: [String:AVAudioPCMBuffer]) {
        guard cues.contains(where: { $0 != nil }) else { stop(); return }
        if takeoff, let clip = clips["liftoff"] {
            let active = cues.compactMap { $0 }
            rise.volume = min(0.26, active.reduce(0) { $0 + $1.gain } * 0.7)
            if let environment {
                let position = active[0].position
                CombatSpatial.place(rise,at:position,in:environment)
            } else { rise.pan = active.reduce(0) { $0 + $1.pan } / Float(active.count) }
            rise.scheduleBuffer(clip, at: nil, options: .interrupts)
            rise.play()
        }
        for i in players.indices {
            let player = players[i]
            guard cues.indices.contains(i), let cue = cues[i] else {
                if player.isPlaying { player.stop() }
                continue
            }
            if !player.isPlaying {
                guard let clip = clips["rotor"+String(i % 3)] else { continue }
                player.volume = 0
                player.pan = cue.pan
                motors[i].rate = cue.rate
                player.scheduleBuffer(clip, at: nil, options: .loops)
                player.play()
            }
            if let environment {
                positions[i] = cue.position
                CombatSpatial.place(spatialVoices[i],at:cue.position,in:environment)
            }
            // Smooth abrupt changes at cover edges and during AR pose corrections.
            player.volume += (cue.gain - player.volume) * 0.26
            if environment == nil { player.pan += (cue.pan - player.pan) * 0.45 }
            motors[i].rate += (cue.rate - motors[i].rate) * 0.30
        }
    }
}

enum CombatSpatial {
    static func output(rate: Double, surround: Bool) -> AVAudioFormat {
        let tag = surround ? kAudioChannelLayoutTag_MPEG_7_1_C : kAudioChannelLayoutTag_Stereo
        return AVAudioFormat(standardFormatWithSampleRate:rate,
                             channelLayout:AVAudioChannelLayout(layoutTag:tag)!)
    }

    static func configure(_ environment: AVAudioEnvironmentNode) {
        // Distance and cover are already applied by the game.
        environment.distanceAttenuationParameters.rolloffFactor = 0
    }

    static func place(_ source: AVAudio3DMixing, at p: AVAudio3DPoint, in environment: AVAudioEnvironmentNode) {
        let length = max(0.1,sqrt(p.x*p.x+p.y*p.y+p.z*p.z))
        source.position = AVAudio3DPoint(x:p.x/length,y:p.y/length,z:p.z/length)
        source.renderingAlgorithm = .auto
    }

    static func position(_ bearing: Double?) -> AVAudio3DPoint {
        let angle = (bearing ?? 0) * .pi/180
        return AVAudio3DPoint(x:Float(sin(angle)),y:0,z:Float(-cos(angle)))
    }
}

// Direct PCM routing avoids platform-dependent environment-node downmixing.
final class DiscreteSurround: @unchecked Sendable {
    private struct Voice {
        let buffer: AVAudioPCMBuffer
        let loop: Bool
        var frame: Double = 0
        var speed: Float
        var gains: [Float]
    }
    private let lock = NSLock()
    private var voices = [Int:Voice]()
    private static let speakers = [6,4,0,2,1,5,7]
    private static let angles: [Double] = [-150,-90,-30,0,30,90,150]

    static func gains(_ bearing: Double?, volume: Float) -> [Float] {
        var angle = (bearing ?? 0).remainder(dividingBy:360)
        let i = (0..<6).first { angle >= angles[$0] && angle < angles[$0+1] } ?? 6
        let next = (i+1)%7
        if angle < angles[i] { angle += 360 }
        let t = (angle-angles[i])/((next == 0 ? 210 : angles[next])-angles[i]) * .pi/2
        var gains = Array(repeating:Float(0),count:8)
        gains[speakers[i]] = volume*Float(cos(t))
        gains[speakers[next]] = volume*Float(sin(t))
        return gains
    }

    func node(format: AVAudioFormat) -> AVAudioSourceNode {
        AVAudioSourceNode(format:format) { [self] _,_,count,list in
            let output = UnsafeMutableAudioBufferListPointer(list)
            lock.lock()
            defer { lock.unlock() }
            for channel in output {
                channel.mData?.assumingMemoryBound(to:Float.self).initialize(repeating:0,count:Int(count))
            }
            for id in Array(voices.keys) {
                guard var voice = voices[id], let source = voice.buffer.floatChannelData?[0] else { continue }
                let length = Int(voice.buffer.frameLength)
                let step = voice.buffer.format.sampleRate/format.sampleRate*Double(voice.speed)
                for f in 0..<Int(count) {
                    if voice.frame >= Double(length) {
                        if !voice.loop { break }
                        voice.frame.formTruncatingRemainder(dividingBy:Double(length))
                    }
                    let i = Int(voice.frame)
                    let next = voice.loop ? (i+1)%length : min(i+1,length-1)
                    let sample = source[i]+(source[next]-source[i])*Float(voice.frame-Double(i))
                    for ch in 0..<min(output.count,8) {
                        output[ch].mData?.assumingMemoryBound(to:Float.self)[f] += sample*voice.gains[ch]
                    }
                    voice.frame += step
                }
                voices[id] = voice.loop || voice.frame < Double(length) ? voice : nil
            }
            for channel in output {
                guard let data = channel.mData?.assumingMemoryBound(to:Float.self) else { continue }
                for f in 0..<Int(count) { data[f] = min(1,max(-1,data[f])) }
            }
            return 0
        }
    }

    func play(_ id:Int, _ buffer:AVAudioPCMBuffer, bearing:Double?, volume:Float, loop:Bool, speed:Float = 1) {
        guard buffer.frameLength > 0 else { return }
        lock.lock()
        defer { lock.unlock() }
        voices[id] = Voice(buffer:buffer,loop:loop,speed:speed,gains:Self.gains(bearing,volume:volume))
    }

    func playing(_ id:Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return voices[id] != nil
    }

    func update(_ id:Int, bearing:Double?, volume:Float, speed:Float = 1) {
        lock.lock()
        defer { lock.unlock() }
        voices[id]?.gains = Self.gains(bearing,volume:volume)
        voices[id]?.speed = speed
    }

    func stop(_ id:Int) {
        lock.lock()
        defer { lock.unlock() }
        voices[id] = nil
    }

    func clear() {
        lock.lock()
        defer { lock.unlock() }
        voices.removeAll(keepingCapacity:true)
    }
}
