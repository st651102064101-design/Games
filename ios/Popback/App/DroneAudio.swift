import AVFoundation
import simd

// Camera coordinates in metres. Keep the motor audible outside the field of view.
struct RotorMix {
    let gain, pan, rate: Float

    init(position p: SIMD3<Float>, covered: Bool, approach: Float, boss: Bool, index: Int) {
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
    private let rise = AVAudioPlayerNode()
    private let tails = (0..<6).map { _ in AVAudioPlayerNode() }

    init(engine: AVAudioEngine, format: AVAudioFormat) {
        engine.attach(rise)
        engine.connect(rise, to: engine.mainMixerNode, format: format)
        for i in players.indices {
            engine.attach(tails[i])
            engine.connect(tails[i], to: engine.mainMixerNode, format: format)
            engine.attach(players[i])
            engine.attach(motors[i])
            engine.connect(players[i], to: motors[i], format: format)
            engine.connect(motors[i], to: engine.mainMixerNode, format: format)
        }
    }

    // Trigger only for a confirmed destruction. Losing tracking must be silent.
    func destroyed(_ i: Int, clip: AVAudioPCMBuffer?) {
        let voice = players[i]
        guard voice.isPlaying, let clip else { return }
        let tail = tails[i]
        tail.pan = voice.pan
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
            rise.pan = active.reduce(0) { $0 + $1.pan } / Float(active.count)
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
            // Smooth abrupt changes at cover edges and during AR pose corrections.
            player.volume += (cue.gain - player.volume) * 0.26
            player.pan += (cue.pan - player.pan) * 0.45
            motors[i].rate += (cue.rate - motors[i].rate) * 0.30
        }
    }
}
