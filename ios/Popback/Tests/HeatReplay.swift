// Test target only. Render the production M134 while replaying camera fixtures.
import SwiftUI
import QuartzCore

final class ReplayActivity: @unchecked Sendable {
    private let lock = NSLock()
    private var live = false
    private var changes = 0
    func set(_ enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        if live != enabled { changes += 1 }
        live = enabled
    }
    func snapshot() -> (Bool, Int) {
        lock.lock()
        defer { lock.unlock() }
        return (live,changes)
    }
}

struct HeatReplay: View {
    @Environment(\.scenePhase) private var phase
    @State private var activity = ReplayActivity()
    @State private var active = false
    @State private var start = Date()
    var body: some View {
        Group {
            if active {
                TimelineView(.animation(minimumInterval:1/30)) { tick in
                    let t = tick.date.timeIntervalSince(start)
                    let cycle = t.truncatingRemainder(dividingBy: 9.35)
                    let n = min(99,Int(max(0,cycle)/0.055))
                    Blaster(ammo:99-n,event:n==99 ? .reload(.host) : .fire(.host,.miss),
                            stamp:t-cycle+Double(n)*0.055,side:.host,reducedMotion:false,
                            aiming:cycle<3,weapon:.mini,walking:true,time:t)
                }
            } else { Text("Replay finished") }
        }.onChange(of:phase) { _, value in
            activity.set(value == .active)
            if active && value == .active { UIApplication.shared.isIdleTimerDisabled = true }
        }.task {
            activity.set(phase == .active)
            let monitor = activity
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false; active = false }
            let deadline = CACurrentMediaTime()+600
            while ProcessInfo.processInfo.thermalState.rawValue >= ProcessInfo.ThermalState.serious.rawValue {
                if Task.isCancelled || CACurrentMediaTime()>deadline { return }
                try? await Task.sleep(nanoseconds: 5_000_000_000)
            }
            start = Date()
            active = true
            await Task.detached(priority:.userInitiated) {
                let log = URL.documentsDirectory.appendingPathComponent("occlusion-test.log")
                do {
                    try Data("HEAT1\n".utf8).write(to:log,options:.atomic)
                    let handle = try FileHandle(forWritingTo:log)
                    defer { try? handle.close() }
                    try handle.seekToEnd()
                    func write(_ line:String) { handle.write(Data((line+"\n").utf8)) }
                    let folder = Bundle.main.bundleURL.appendingPathComponent("Sidearm")
                    let model = Bundle.main.bundleURL.appendingPathComponent(MonocularCover.modelName+".mlmodelc")
                    try MotionReplay.run(folder:folder,model:model,log:write,duration:3600,activity:monitor.snapshot)
                } catch { print(error) }
            }.value
        }
    }
}
