import CoreImage
import QuartzCore
import simd

enum MotionReplay {
    enum Failure: Error { case missing }
    static func run(folder:URL, model:URL, log:(String)->Void, duration:Double = 0,
                    activity:()->(Bool,Int) = { (true,0) }) throws {
        let network = try MonocularCover(url:model)
        let context = CIContext(options:[.cacheIntermediates:false])
        let size = CGSize(width:640,height:480)
        let k = simd_float3x3(columns:(SIMD3(445,0,0),SIMD3(0,445,0),SIMD3(320,240,1)))
        let count = try (JSONSerialization.jsonObject(with:Data(contentsOf:folder.appendingPathComponent("labels.json"))) as! [Any]).count
        var begin = CACurrentMediaTime()
        var phase = activity().1, restarts = 0
        var last = begin, frames = 0, peak = 0, worst = 0.0, misses = 0
        repeat {
          for i in 0..<count {
            let now = CACurrentMediaTime()
            if duration > 0 {
                let heat = ProcessInfo.processInfo.thermalState
                peak = max(peak,heat.rawValue)
                if heat == .critical || heat == .serious { log("ABORT thermal at \(now-begin)"); return }
                let state = activity()
                if !state.0 {
                    Thread.sleep(forTimeInterval:0.25)
                    continue
                }
                if state.1 != phase || worst > 3 {
                    restarts += 1
                    log("RESET seconds=\(now-begin) phase=\(state.1) previous=\(phase) maxGap=\(worst)")
                    if restarts > 4 { log("ABORT repeated interruptions"); return }
                    phase = state.1
                    frames = 0
                    misses = 0
                    worst = 0
                    last = now
                    begin = now
                    break
                }
                if frames >= count && now-begin >= duration {
                    log("COMPLETE seconds=\(now-begin) frames=\(frames) peak=\(peak) maxGap=\(worst) noMap=\(misses)")
                    return
                }
                if now-last >= 15 || frames == 0 {
                    log("HEAT seconds=\(now-begin) frames=\(frames) thermal=\(heat.rawValue) peak=\(peak) maxGap=\(worst) noMap=\(misses)")
                    last = now
                }
            }
            try autoreleasepool {
                let url = folder.appendingPathComponent(String(format:"%04d.png",i))
                guard let image = CIImage(contentsOf:url) else { throw Failure.missing }
                var buffer: CVPixelBuffer?
                CVPixelBufferCreate(nil,640,480,kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                    [kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary,&buffer)
                guard let buffer else { throw Failure.missing }
                context.render(image,to:buffer,bounds:image.extent,colorSpace:CGColorSpaceCreateDeviceRGB())
                let camera = CoverCamera(time:Double(i)/10,transform:matrix_identity_float4x4,intrinsics:k,size:size)
                let t = CACurrentMediaTime()
                let map = try network.predict(buffer,camera:camera)
                let ms = Int(1000*(CACurrentMediaTime()-t))
                let target = SIMD3<Float>(0,0,-2)
                let blocked = map?.blocked(origin:.zero,target:target) ?? false
                let incoming = map?.intercepted(from:target,to:.zero) ?? false
                if map == nil { misses += 1 }
                if frames < count {
                    log("FRAME \(i) \(blocked ? 1:0) \(incoming ? 1:0) \(ms) \(map == nil ? 0:1)")
                }
            }
            frames += 1
            if duration > 0 {
                Thread.sleep(forTimeInterval:max(0,MonocularCover.interval(ProcessInfo.processInfo.thermalState)-(CACurrentMediaTime()-now)))
                worst = max(worst,CACurrentMediaTime()-now)
            }
          }
        } while duration > 0
        log("DONE \(count)")
    }
}

#if os(macOS)
@main struct MotionMain {
    static func main() throws {
        try MotionReplay.run(folder:URL(fileURLWithPath:CommandLine.arguments[1]),
            model:URL(fileURLWithPath:CommandLine.arguments[2]),log:{print($0)})
    }
}
#endif
