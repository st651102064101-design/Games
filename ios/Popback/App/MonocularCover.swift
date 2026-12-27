import CoreML
import Vision
import simd
#if os(iOS) && !targetEnvironment(simulator)
import ARKit
#endif

// Camera coordinates are always those of the original (uncropped) exposure.
// Running Vision upright must not rotate the mesh relative to ARKit.
struct CoverCamera {
    let time: Double
    let transform: simd_float4x4
    let intrinsics: simd_float3x3
    let size: CGSize
    var flipped: Bool { transform.columns.1.y < 0 }

    func accepts(time now: Double, pose: simd_float4x4) -> Bool {
        guard (0...0.22).contains(now-time),
              simd_distance(transform.columns.3,pose.columns.3) < 0.09 else { return false }
        return simd_dot(transform.columns.2,pose.columns.2) > 0.985 &&
               simd_dot(transform.columns.1,pose.columns.1) > 0.985
    }

    // Multiplayer compares image landmarks directly. Be stricter than for
    // the world-anchored mesh, which gets reprojected by SceneKit.
    func matchesPlayer(time now: Double, pose: simd_float4x4, inverted: Bool) -> Bool {
        guard inverted == flipped, (0...0.15).contains(now-time),
              simd_distance(transform.columns.3,pose.columns.3) < 0.025 else { return false }
        return simd_dot(transform.columns.2,pose.columns.2) > 0.9994 &&
               simd_dot(transform.columns.1,pose.columns.1) > 0.9994
    }

    func project(_ p: SIMD4<Float>) -> SIMD2<Float>? {
        guard -p.z > 0.05 else { return nil }
        let u = (intrinsics[2].x-intrinsics[0].x*p.x/p.z)/Float(size.width)
        let v = (intrinsics[2].y+intrinsics[1].y*p.y/p.z)/Float(size.height)
        guard (0..<1).contains(u), (0..<1).contains(v) else { return nil }
        return SIMD2(u,v)
    }
}

// Sample a small central patch from the Y plane. This invalidates a previous
// cover result if a hand moves away while the phone itself stays still.
struct CoverAppearance {
    let samples: [Int]
    init?(_ pixels: CVPixelBuffer) {
        guard CVPixelBufferIsPlanar(pixels),
              CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(pixels,0)?.assumingMemoryBound(to:UInt8.self) else { return nil }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels,0)
        let w = CVPixelBufferGetWidthOfPlane(pixels,0), h = CVPixelBufferGetHeightOfPlane(pixels,0)
        var values = [Int]()
        for row in 6...10 {
            for col in 6...10 { values.append(Int(y[(row*h/16)*stride+col*w/16])) }
        }
        samples = values
    }

    func agrees(_ current: CoverAppearance) -> Bool {
        let changes = zip(samples,current.samples).map { abs($0-$1) }
        return changes[12] <= 24 && changes.reduce(0,+) <= 15*changes.count
    }
}

struct CoverEstimate {
    static let w = 192, h = 144
    let camera: CoverCamera
    let surfaces: [Float]
    let disparity: [Float]
    var appearance: CoverAppearance?

    func stillPresent(in pixels: CVPixelBuffer) -> Bool {
        guard let appearance, let current = CoverAppearance(pixels) else { return false }
        return appearance.agrees(current)
    }

    static func index(_ uv: SIMD2<Float>) -> Int {
        // A flipped edge sample can be exactly 1 even for a valid landmark.
        let x = Int(min(1,max(0,uv.x))*Float(w))
        let y = Int(min(1,max(0,uv.y))*Float(h))
        return min(h-1,y)*w+min(w-1,x)
    }

    // Keep this ray in the camera space of the capture, even as the AR view moves.
    func blocked(origin: SIMD3<Float>, target: SIMD3<Float>) -> Bool {
        let inverse = camera.transform.inverse
        let a = inverse * SIMD4(origin,1), b = inverse * SIMD4(target,1)
        guard a.z-b.z > 0.05 else { return false }
        // Sample along the short epipolar line as well as the target pixel.
        // Only a surface whose reprojected intersection is covered counts.
        for f:Float in [1,0.5,0.25,0.125] {
            guard let uv = camera.project(a+(b-a)*f) else { continue }
            let z = surfaces[Self.index(uv)]
            guard z > 0.05, z+CoverDepth.bias < -b.z, z > -a.z,
                  let ray = camera.project(a+(b-a)*((z+a.z)/(a.z-b.z))) else { continue }
            let depth = surfaces[Self.index(ray)]
            if depth > 0.05 && depth+CoverDepth.bias < -b.z && abs(depth-z) < 0.10 { return true }
        }
        return false
    }

    func intercepted(from: SIMD3<Float>, to: SIMD3<Float>) -> Bool {
        let inverse = camera.transform.inverse
        let a = inverse * SIMD4(from,1), b = inverse * SIMD4(to,1)
        let n = min(32,max(1,Int(ceil(simd_distance(a,b)/0.05))))
        for i in 0..<n {
            let first = a+(b-a)*(Float(i)/Float(n))
            let last = a+(b-a)*(Float(i+1)/Float(n))
            guard let uv = camera.project((first+last)*0.5) else { continue }
            if CoverDepth.crossed(surfaces[Self.index(uv)],from:-first.z,to:-last.z) { return true }
        }
        return false
    }

    // A player's body is itself foreground. Require a separate, closer layer
    // across the sight, plus agreement between both visible sides of the chest.
    // Never publish monocular distances as measured player positions.
    func coversPlayer(_ sight: Sight) -> Bool {
        guard sight.zone == .torso, let p = sight.shoulder, sight.span >= 0.09 else { return false }
        func sample(_ x: CGFloat,_ y: CGFloat) -> Float? {
            guard (0..<1).contains(x), (0..<1).contains(y) else { return nil }
            let uv = SIMD2(Float(x),Float(y))
            return disparity[Self.index(camera.flipped ? 1-uv : uv)]
        }
        var sides = [Float]()
        for side: CGFloat in [-0.29,0.29] {
            var values = [Float]()
            for offset: CGFloat in [0.08,0.20,0.32] {
                guard let v = sample(p.x+sight.span*side,p.y+sight.span*sight.aspect*offset) else { return false }
                values.append(v)
            }
            sides.append(values.sorted()[1])
        }
        guard abs(sides[0]-sides[1]) < 0.13, min(sides[0],sides[1]) > 0.08 else { return false }
        let center = Self.index(SIMD2(0.5,0.5))
        let near = max(sides[0],sides[1])+0.24
        return [0,-1,1,-Self.w,Self.w].allSatisfy {
            surfaces[center+$0] > 0 && disparity[center+$0] > near
        }
    }
}

// The packaged model reports relative inverse depth, not metres. Fit z^-1
// against the same exposure's tracked AR features when they span two depths.
struct CoverScale {
    let slope: Float, offset: Float
    static func fit(_ pairs: [SIMD2<Float>]) -> CoverScale? {
        guard pairs.count >= 12 else { return nil }
        let sorted = pairs.sorted { $0.x < $1.x }
        let n = sorted.count/3
        func median(_ a: ArraySlice<SIMD2<Float>>) -> SIMD2<Float> {
            SIMD2(a[a.startIndex+n/2].x,a.map(\.y).sorted()[n/2])
        }
        let far = median(sorted.prefix(n)), near = median(sorted.suffix(n))
        guard near.x-far.x > 0.20, near.y-far.y > 0.10 else { return nil }
        let m = (near.y-far.y)/(near.x-far.x), b = far.y-m*far.x
        guard (0.15...6).contains(m), pairs.filter({
            abs(m*$0.x+b-$0.y) < max(0.045,0.18*$0.y)
        }).count*4 >= pairs.count*3 else { return nil }
        return CoverScale(slope:m,offset:b)
    }
    func metres(_ value: Float) -> Float {
        let inverse = slope*value+offset
        return inverse > 0.1 ? max(0.15,1/inverse) : 0
    }
}

final class MonocularCover {
    private var previous: CoverEstimate?
    private var streamID = -1
    // Stabilize matching pixels only. Never carry an old silhouette into clear space.
    private func stabilize(_ raw: CoverEstimate, stream: Int, unscaled: Bool) -> CoverEstimate {
        defer { previous = raw; streamID = stream }
        let c = raw.camera
        guard streamID == stream, let old = previous, old.camera.time < c.time,
              old.camera.matchesPlayer(time:c.time,pose:c.transform,inverted:c.flipped) else { return raw }
        var z = raw.surfaces
        for j in z.indices where z[j] > 0 && old.surfaces[j] > 0 &&
            abs(raw.disparity[j]-old.disparity[j]) < 0.06 &&
            abs(z[j]-old.surfaces[j]) < min(0.12,z[j]*0.1) {
            z[j] += (old.surfaces[j]-z[j])*0.3
        }
        // A broad plane may occupy the entire local window. Require a coherent
        // approach across exposures or a receding surface next to a depth edge.
        // Never override measured depths or extend a mask across a depth jump.
        if unscaled {
            let w = CoverEstimate.w, d = raw.disparity
            for j in z.indices where z[j] == 0 && d[j] >= 0.24 && j%w >= 16 &&
                j%w < w-16 && j >= 3*w && j < d.count-3*w {
                let v = d[j], prior = old.disparity[j]
                guard abs(v-prior) < 0.16, prior >= 0.15,
                      abs(d[j-3]-v)<0.06, abs(d[j+3]-v)<0.06,
                      abs(d[j-3*w]-v)<0.06, abs(d[j+3*w]-v)<0.06 else { continue }
                let rising = v-prior > 0.065 && d[j-3]-old.disparity[j-3] > 0.055 &&
                    d[j+3]-old.disparity[j+3] > 0.055
                let receding = prior >= v && v >= 0.38 && d[j] - min(d[j-15],d[j+15]) > 0.07
                if rising || receding { z[j] = max(0.45,1.85-1.35*v) }
            }
        }
        return CoverEstimate(camera:c,surfaces:z,disparity:raw.disparity,appearance:raw.appearance)
    }

    static func interval(_ heat: ProcessInfo.ThermalState) -> Double {
        switch heat {
        case .nominal: return 0.10
        case .fair: return 0.115
        default: return 0.18
        }
    }

    static let modelName = "DepthAnythingV2SmallF16"
    private let depth: VNCoreMLRequest
    init(url: URL) throws {
        let model = try MLModel(contentsOf:url)
        depth = VNCoreMLRequest(model:try VNCoreMLModel(for:model))
        depth.imageCropAndScaleOption = .scaleFill
    }

    func predict(_ pixels: CVPixelBuffer, camera: CoverCamera, features: [SIMD3<Float>] = [],
                 refine: Bool = true, stream: Int = 0) throws -> CoverEstimate? {
        // The network normalises each image. On a blank or covered lens even
        // small sensor noise can otherwise appear as a full-range depth step.
        if !Self.hasContrast(pixels) { return nil }
        let handler = VNImageRequestHandler(cvPixelBuffer:pixels,orientation:camera.flipped ? .down : .up)
        try handler.perform([depth])
        guard let output = (depth.results?.first as? VNPixelBufferObservation)?.pixelBuffer,
              let values = Self.grid(output,flipped:camera.flipped,labels:false) else { return nil }
        var labels: [Float]?
        if refine {
            let foreground = VNGenerateForegroundInstanceMaskRequest()
            if (try? handler.perform([foreground])) != nil, let mask = foreground.results?.first?.instanceMask {
                labels = Self.grid(mask,flipped:camera.flipped,labels:true)
            }
        }
        let inverse = camera.transform.inverse
        var pairs = [SIMD2<Float>]()
        for point in features {
            let p = inverse * SIMD4(point,1)
            if (0.20...10).contains(-p.z), let uv = camera.project(p) {
                pairs.append(SIMD2(values[CoverEstimate.index(uv)],-1/p.z))
            }
        }
        let scale = CoverScale.fit(pairs)
        let surfaces = Self.surfaces(values,labels:labels,scale:scale)
        return stabilize(CoverEstimate(camera:camera,surfaces:surfaces,disparity:values,appearance:CoverAppearance(pixels)),stream:stream,unscaled:scale == nil)
    }

    private static func hasContrast(_ pixels: CVPixelBuffer) -> Bool {
        guard CVPixelBufferIsPlanar(pixels) else { return true }
        guard CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else { return false }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let y = CVPixelBufferGetBaseAddressOfPlane(pixels,0)?.assumingMemoryBound(to:UInt8.self) else { return false }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels,0)
        let w = CVPixelBufferGetWidthOfPlane(pixels,0), h = CVPixelBufferGetHeightOfPlane(pixels,0)
        var samples = [UInt8]()
        for j in 0..<16 {
            for i in 0..<24 { samples.append(y[(2*j+1)*h/32*stride+(2*i+1)*w/48]) }
        }
        samples.sort()
        return samples[375] >= 32 && samples[375]-samples[8] >= 15
    }

    private static func grid(_ buffer: CVPixelBuffer, flipped: Bool, labels: Bool) -> [Float]? {
        let format = CVPixelBufferGetPixelFormatType(buffer)
        guard format == (labels ? kCVPixelFormatType_OneComponent8 : kCVPixelFormatType_OneComponent16Half),
              CVPixelBufferLockBaseAddress(buffer,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer,.readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let w = CoverEstimate.w, h = CoverEstimate.h
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        var result = [Float](repeating:0,count:w*h)
        for y in 0..<h {
            let row = (2*y+1)*height/(2*h)
            let line = base.advanced(by:row*CVPixelBufferGetBytesPerRow(buffer))
            for x in 0..<w {
                let col = (2*x+1)*width/(2*w)
                let v = labels ? Float(line.assumingMemoryBound(to:UInt8.self)[col])
                               : Float(line.assumingMemoryBound(to:Float16.self)[col])
                guard v.isFinite else { return nil }
                result[flipped ? w*h-1-(y*w+x) : y*w+x] = v
            }
        }
        return result
    }

    static func surfaces(_ d: [Float], labels: [Float]?, scale: CoverScale?) -> [Float] {
        let w = CoverEstimate.w, h = CoverEstimate.h
        var z = [Float](repeating:0,count:w*h)
        // Only accept a prominent instance or the near side of a depth step.
        // A smooth wall/floor gradient alone is not evidence for a close object.
        var edges = [Int](repeating:0,count:(w+1)*(h+1))
        for y in 0..<h {
            var count = 0
            for x in 0..<w {
                let i = y*w+x
                if x>=3 && y>=3 && x<w-3 && y<h-3 &&
                    d[i]-min(d[i-3],d[i+3],d[i-w*3],d[i+w*3]) > 0.15 { count += 1 }
                edges[(y+1)*(w+1)+x+1] = edges[y*(w+1)+x+1]+count
            }
        }
        for i in d.indices where d[i] >= 0.35 {
            let instance = (labels?[i] ?? 0) > 0
            let threshold:Float = instance ? 0.35 : 0.49
            guard d[i] >= threshold else { continue }
            let x = i%w, y = i/w
            let radius = labels == nil ? 33 : 14
            let x0 = max(0,x-radius), x1 = min(w,x+radius+1)
            let y0 = max(0,y-radius)*(w+1), y1 = min(h,y+radius+1)*(w+1)
            let nearby = edges[y1+x1]-edges[y1+x0]-edges[y0+x1]+edges[y0+x0]
            guard instance || nearby >= 6 else { continue }
            // Uncalibrated cover is a gameplay proxy. Keep it behind very
            // close drones and never feed it to network pose/range estimation.
            z[i] = scale?.metres(d[i]) ?? max(0.45,1.85-1.35*d[i])
        }
        // An instance boundary can run through one continuous near surface
        // (e.g. a cushion touching the seat). Grow only through similar
        // neighbours, never across a depth gap or into the background.
        var queue = z.indices.filter { z[$0] > 0 && d[$0] > 0.65 }
        var head = 0
        while head < queue.count {
            let i = queue[head]
            head += 1
            for j in [i-1,i+1,i-w,i+w] where j >= 0 && j < d.count && abs(i%w-j%w) <= 1 {
                guard z[j] == 0, d[j] > 0.65, abs(d[j]-d[i]) < 0.055 else { continue }
                let value = scale?.metres(d[j]) ?? max(0.45,1.85-1.35*d[j])
                if value > 0 { z[j] = value; queue.append(j) }
            }
        }
        return z
    }
}

#if os(iOS) && !targetEnvironment(simulator)
// One owner queue per stream (main in practice, Lens.queue in multiplayer).
// No queued ARFrames, and results from before a pause cannot re-enter play.
final class CoverStream {
    private let worker = DispatchQueue(label:"popback.local.depth",qos:.userInitiated)
    private let owner: DispatchQueue
    private let refine: Bool
    private var model: MonocularCover? // only accessed on worker
    private var ready = false
    private var coarseUntil = 0.0
    private var pending = false
    private var generation = 0
    private var next = 0.0
    private var result: CoverEstimate?

    init(owner: DispatchQueue = .main, refine: Bool = true) {
        self.owner = owner
        self.refine = refine
    }

    func reset() {
        result = nil
        generation &+= 1
        next = 0
    }

    func read(_ frame: ARFrame, playerFlip: Bool? = nil) -> CoverEstimate? {
        guard case .normal = frame.camera.trackingState, frame.sceneDepth == nil,
              !ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth),
              ProcessInfo.processInfo.thermalState != .critical else {
            reset()
            return nil
        }
        let camera = CoverCamera(time:frame.timestamp,transform:frame.camera.transform,
                                 intrinsics:frame.camera.intrinsics,size:frame.camera.imageResolution)
        // First-use compilation can take seconds. No capture buffer is held
        // during warm-up. The next call supplies a fresh exposure.
        if !ready {
            if !pending && camera.time >= next {
                pending = true
                next = camera.time+5
                worker.async { [self] in
                    if let url = Bundle.main.url(forResource:MonocularCover.modelName,withExtension:"mlmodelc") {
                        model = try? MonocularCover(url:url)
                    }
                    let loaded = model != nil
                    owner.async { [self] in
                        pending = false
                        ready = loaded
                        if loaded { next = 0 }
                    }
                }
            }
            return nil
        }
        if !pending && camera.time >= next {
            pending = true
            let token = generation
            let heat = ProcessInfo.processInfo.thermalState
            let hot = heat == .serious
            let detailed = refine && !hot && camera.time >= coarseUntil
            next = camera.time + MonocularCover.interval(heat)
            let pixels = frame.capturedImage
            let points = refine ? Array((frame.rawFeaturePoints?.points ?? []).prefix(500)) : []
            worker.async { [self] in
                let prediction: CoverEstimate? = autoreleasepool {
                    guard CACurrentMediaTime()-camera.time < 0.18 else { return nil }
                    return try? model?.predict(pixels,camera:camera,features:points,refine:detailed,stream:token)
                }
                owner.async { [self] in
                    pending = false
                    guard token == generation else { return }
                    if detailed && prediction != nil && CACurrentMediaTime()-camera.time > 0.16 {
                        coarseUntil = camera.time+3
                    }
                    result = prediction
                    if prediction == nil { next = max(next,camera.time+0.5) }
                }
            }
        }
        guard let result, result.camera.accepts(time:CACurrentMediaTime(),pose:camera.transform) else {
            self.result = nil
            return nil
        }
        if let playerFlip, !result.camera.matchesPlayer(time:CACurrentMediaTime(),pose:camera.transform,
                                                       inverted:playerFlip) { return nil }
        if playerFlip != nil || result.surfaces[CoverEstimate.index(SIMD2(0.5,0.5))] > 0 {
            guard result.stillPresent(in:frame.capturedImage) else {
                self.result = nil
                next = 0
                return nil
            }
        }
        return result
    }
}
#endif
