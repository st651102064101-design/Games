// Appended to Match.swift only in an isolated test build. Observe the production
// output mixer, never the microphone. No audio or camera frames are stored.
import SwiftUI
import QuartzCore

private final class FlightMeter: @unchecked Sendable {
    private let lock = NSLock()
    private var energy = SIMD2<Double>.zero
    private var frames = 0
    private var peak: Float = 0
    private var invalid = false

    func measure(_ buffer: AVAudioPCMBuffer, _ time: AVAudioTime) {
        guard let samples = buffer.floatChannelData, buffer.format.channelCount >= 2,
              !buffer.format.isInterleaved else {
            lock.lock(); invalid = true; lock.unlock()
            return
        }
        var total = SIMD2<Double>.zero
        var highest: Float = 0
        let count = Int(buffer.frameLength)
        for channel in 0...1 {
            let data = samples[channel]
            for i in 0..<count {
                let value = data[i]
                highest = max(highest,abs(value))
                total[channel] += Double(value * value)
            }
        }
        lock.lock()
        energy += total
        frames += count
        peak = max(peak,highest)
        lock.unlock()
    }

    func read() -> (Int, SIMD2<Double>, Float, Bool) {
        lock.lock()
        defer { lock.unlock() }
        let result = (frames, energy / Double(max(1,frames)), peak, invalid)
        energy = .zero
        frames = 0
        peak = 0
        return result
    }
}

private extension Match {
    func monitor(_ meter: FlightMeter) async -> Bool {
        await withCheckedContinuation { done in
            arsenal.queue.async { [arsenal] in
                let bank = arsenal.bank
                let ready = ["liftoff","spindown","rotor0","rotor1","rotor2"].allSatisfy {
                    (bank.clips[$0]?.frameLength ?? 0) > 0
                }
                let mixer = bank.engine.mainMixerNode
                mixer.installTap(onBus:0,bufferSize:4800,format:nil,block:meter.measure)
                done.resume(returning:ready)
            }
        }
    }

    func endMonitor() {
        arsenal.queue.async { [arsenal] in
            arsenal.bank.engine.mainMixerNode.removeTap(onBus:0)
            arsenal.bank.stop(keepFlight:false)
        }
    }
}

struct DroneDeviceReplay: View {
    let match: Match
    @State private var status = "เตรียมทดสอบเสียงโดรน"

    var body: some View {
        Text(status).font(.title2).task { await replay() }
    }

    @MainActor private func replay() async {
        let app = UIApplication.shared
        let id = ProcessInfo.processInfo.environment["POPBACK_AUDIO_TEST"] ?? "manual"
        let url = URL.documentsDirectory.appendingPathComponent("drone-audio.log")
        var report = "DRONE1 " + id + "\n"
        func log(_ line: String) {
            report += line + "\n"
            try? Data(report.utf8).write(to:url,options:.atomic)
        }
        app.isIdleTimerDisabled = true
        defer {
            match.endMonitor()
            app.isIdleTimerDisabled = false
        }
        let meter = FlightMeter()
        let ready = await match.monitor(meter)
        log("clips=\(ready) device=\(UIDevice.current.model) os=\(UIDevice.current.systemVersion)")
        let session = AVAudioSession.sharedInstance()
        var passed = ready
        func cue(_ x:Float, _ z:Float, _ blocked:Bool = false, _ dive:Float = 0,
                 _ boss:Bool = false, _ i:Int = 1) -> RotorMix {
            RotorMix(position:SIMD3(x,0,z),covered:blocked,approach:dive,boss:boss,index:i)
        }
        func wait(_ ms: Int) async {
            try? await Task.sleep(nanoseconds:UInt64(ms)*1_000_000)
        }
        func record(_ label: String, silent:Bool = false, minimum: Int = 5000) -> SIMD2<Double> {
            let (frames,power,peak,invalid) = meter.read()
            let ok = !invalid && frames >= minimum && peak < 1 && power.sum().isFinite &&
                     (silent ? power.sum() < 1e-10 : power.sum() > 1e-7)
            passed = passed && ok && app.applicationState == .active
            log("\(label) frames=\(frames) L=\(power.x) R=\(power.y) peak=\(peak) ok=\(ok)")
            return power
        }
        @discardableResult func play(_ label:String, _ cues:[RotorMix?], takeoff:Bool = false,
                                     ticks:Int = 32) async -> SIMD2<Double> {
            status = "ทดสอบเสียงโดรน · " + label
            for tick in 0..<ticks {
                match.flightSound(cues,takeoff:takeoff && tick == 0)
                if tick == 15 { _ = meter.read() }
                await wait(33)
            }
            return record(label)
        }
        await play("swarm",[cue(-1,-2,false,0,false,0),cue(0,-2),cue(1,-2,false,0,false,2)],
                   takeoff:true,ticks:60)
        let route = session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator:",")
        log("route=\(route) rate=\(session.sampleRate) volume=\(session.outputVolume)")
        let left = await play("left",[nil,cue(-1,-1),nil])
        let right = await play("right",[nil,cue(1,-1),nil])
        let near = await play("near",[nil,cue(0,-1),nil])
        let far = await play("far",[nil,cue(0,-5),nil])
        let blocked = await play("cover",[nil,cue(0,-1,true),nil])
        let rear = await play("rear",[nil,cue(0,1),nil])
        let dive = await play("approach",[nil,cue(0,-1,false,1),nil])
        let spatial = left.x > 8*left.y && right.y > 8*right.x &&
                      near.sum() > 4*far.sum() && near.sum() > 3*blocked.sum() &&
                      rear.sum() < near.sum() && dive.sum() > near.sum()
        log("spatial=\(spatial)")
        match.droneDestroyed(1)
        match.flightSound([],takeoff:false)
        await wait(160)
        _ = meter.read()
        await wait(385)
        _ = record("coast")
        await wait(620)
        _ = meter.read()
        await wait(435)
        _ = record("idle",silent:true)
        match.stopPreview()
        await wait(300)
        await play("boss-resume",[nil,cue(0,-2,false,0,true),nil])
        match.sound = false
        await wait(400)
        _ = meter.read()
        await wait(435)
        _ = record("muted",silent:true,minimum:0)
        match.sound = true
        await play("unmute",[nil,cue(0,-2),nil])
        let ok = passed && spatial && !route.isEmpty && session.sampleRate > 0
        status = ok ? "ทดสอบสัญญาณเสียงผ่าน" : "ตรวจสอบผลการทดสอบเสียง"
        log("RESULT \(ok ? "PASS" : "FAIL") \(id)")
    }
}
