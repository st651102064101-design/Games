import AVFoundation

// Exercise the actual player, varispeed and pan nodes without opening a speaker.
@main
struct DroneAudioCheck {
    static func main() throws {
        let engine = AVAudioEngine()
        let mono = AVAudioFormat(standardFormatWithSampleRate:44100,channels:1)!
        let stereo = AVAudioFormat(standardFormatWithSampleRate:44100,channels:2)!
        let drones = DroneAudio(engine:engine, format:mono)
        var clips = [String:AVAudioPCMBuffer]()
        for key in ["liftoff","spindown","rotor0","rotor1","rotor2"] {
            let file = try AVAudioFile(forReading:URL(fileURLWithPath:"Resources/Sidearm/Sounds/"+key+".wav"))
            let buffer = AVAudioPCMBuffer(pcmFormat:mono,frameCapacity:AVAudioFrameCount(file.length))!
            try file.read(into:buffer)
            clips[key] = buffer
        }
        let block = AVAudioPCMBuffer(pcmFormat:stereo,frameCapacity:1470)!
        try engine.enableManualRenderingMode(.offline,format:stereo,maximumFrameCount:block.frameCapacity)
        try engine.start()
        func render() throws -> SIMD2<Float> {
            let status = try engine.renderOffline(block.frameCapacity,to:block)
            precondition(status == .success)
            var power = SIMD2<Float>.zero
            for ch in 0...1 {
                let data = block.floatChannelData![ch]
                for i in 0..<Int(block.frameLength) {
                    precondition(abs(data[i]) < 1)
                    power[ch] += data[i]*data[i]
                }
            }
            return power / Float(block.frameLength)
        }
        func cue(_ x:Float, _ z:Float, _ covered:Bool = false, _ approach:Float = 0,
                 _ boss:Bool = false, _ i:Int = 1) -> RotorMix {
            RotorMix(position:SIMD3(x,0,z),covered:covered,approach:approach,boss:boss,index:i)
        }
        let hover = cue(0,-2)
        precondition(cue(0,-1).gain > hover.gain && hover.gain > cue(0,-5).gain)
        precondition(cue(0,2).gain > 0 && cue(0,2).gain < hover.gain)
        precondition(cue(0,-2,true).gain < 0.4 * hover.gain)
        precondition(cue(0,-2,false,1).rate > hover.rate && cue(0,-2,false,0,true).rate < hover.rate)
        for side:Float in [-1,1] {
            var power = SIMD2<Float>.zero
            for i in 0..<240 {
                drones.update([nil,cue(side,-1),nil],takeoff:false,clips:clips)
                let sample = try render()
                if i >= 15 {
                    precondition(sample.sum() > 0.00001)
                    power += sample
                }
            }
            let x = side < 0 ? 0 : 1
            precondition(power[x] > 10*power[1-x])
        }
        drones.destroyed(1,clip:clips["spindown"])
        drones.stop(keepTails:true)
        _ = try render()
        let tail = try render()
        precondition(tail.sum() > 0.00001 && tail.y > tail.x)
        drones.stop()
        _ = try render()
        let silence = try render()
        precondition(silence.sum() < 1e-10)
        print("PASS: offline stereo mixer, distance, cover, attack, boss, continuous loops, coast-down and stop")

        // Optional short listening example with three drones, cover and a boss.
        if let path = CommandLine.arguments.dropFirst().first {
            let pcm = AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:44100,channels:2,interleaved:true)!
            let file = try AVAudioFile(forWriting:URL(fileURLWithPath:path),settings:pcm.settings)
            for frame in 0..<480 {
                let t = Float(frame)/30
                let dive = max(0,1-abs(t-3.3)/1.2)
                let swarm: [RotorMix?] = [t < 4 ? cue(-0.9,-2,false,0,false,0) : nil,
                    t < 5 ? cue(0,-2+dive,false,dive) : nil,
                    t < 9 ? cue(cos((t-5)*0.95),-1.6,t > 6 && t < 7.4,0,false,2) : nil]
                let boss: [RotorMix?] = [nil, t < 14.7 ? cue(0,-2,false,max(0,1-abs(t-13)),true) : nil, nil]
                if frame == 120 { drones.destroyed(0,clip:clips["spindown"]) }
                if frame == 150 || frame == 441 { drones.destroyed(1,clip:clips["spindown"]) }
                if frame == 270 { drones.destroyed(2,clip:clips["spindown"]) }
                if (270..<300).contains(frame) || frame >= 441 {
                    drones.stop(keepTails:true)
                } else {
                    drones.update(t < 10 ? swarm : boss,takeoff:frame == 0 || frame == 300,clips:clips)
                }
                _ = try render()
                try file.write(from:block)
            }
        }
    }
}
