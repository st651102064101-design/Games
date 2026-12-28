import SceneKit
#if os(iOS) && !targetEnvironment(simulator)
import ARKit
#endif

// Real surfaces write depth before the drone pass, leaving the live camera colour intact.
final class RoomCover {
    let node = SCNNode()
    private let material = RoomCover.depthMaterial()
    private var points = [SCNVector3]()
    private var indices = [UInt32]()
    private var stamp = -1.0

    init() { node.renderingOrder = -100 }

    static func depthMaterial() -> SCNMaterial {
        let material = SCNMaterial()
        material.colorBufferWriteMask = []
        material.writesToDepthBuffer = true
        material.isDoubleSided = true
        material.lightingModel = .constant
        return material
    }

    // Reuse staging arrays. CVPixelBuffer rows may have padding.
    func rebuild(_ pixels: UnsafePointer<Float>, width w:Int, height h:Int, row:Int,
                 intrinsics k:simd_float3x3, imageSize:CGSize) {
        let sx = Float(imageSize.width)/Float(w), sy = Float(imageSize.height)/Float(h)
        points.removeAll(keepingCapacity:true)
        indices.removeAll(keepingCapacity:true)
        points.reserveCapacity(w*h)
        indices.reserveCapacity(w*h*6)
        for y in 0..<h {
            let ry = (k[2].y-(Float(y)+0.5)*sy)/k[1].y
            for x in 0..<w {
                let z = pixels[y*row+x]
                let rx = ((Float(x)+0.5)*sx-k[2].x)/k[0].x
                // Bias along the *ray* so close objects keep their projected silhouette.
                let depth = z+CoverDepth.bias
                points.append(z > 0.05 && z < 12 ? SCNVector3(rx*depth,ry*depth,-depth) : SCNVector3Zero)
                if x == 0 || y == 0 { continue }
                let d = points.count-1, c = d-1, b = d-w, a = b-1
                appendFace(a,b,c)
                appendFace(d,b,c)
            }
        }
        guard !indices.isEmpty else { node.geometry = nil; return }
        let geometry = SCNGeometry(sources:[SCNGeometrySource(vertices:points)],
                                  elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
        geometry.materials = [material]
        node.geometry = geometry
    }

    private func appendFace(_ a:Int, _ b:Int, _ c:Int) {
        if CoverDepth.triangle(-Float(points[a].z),-Float(points[b].z),-Float(points[c].z)) {
            indices.append(UInt32(a))
            indices.append(UInt32(b))
            indices.append(UInt32(c))
        }
    }

    #if os(iOS) && !targetEnvironment(simulator)
    private let stream = CoverStream()
    private var estimate: CoverEstimate?

    func reset() {
        stream.reset()
        estimate = nil
        node.geometry = nil
        stamp = -1
    }

    static func fresh(_ frame: ARFrame?) -> Bool {
        guard let frame, case .normal = frame.camera.trackingState else { return false }
        return CACurrentMediaTime()-frame.timestamp < 0.18
    }

    func update(_ frame: ARFrame?) {
        guard let frame, Self.fresh(frame) else { reset(); return }
        guard let map = frame.sceneDepth?.depthMap, DepthMap.isFloat(map) else {
            guard let display = stream.read(frame) else {
                node.geometry = nil
                estimate = nil
                return
            }
            let camera = display.camera
            guard estimate?.camera.time != camera.time else { return }
            estimate = display
            node.simdTransform = camera.transform
            rebuild(display.surfaces,width:CoverEstimate.w,height:CoverEstimate.h,row:CoverEstimate.w,
                    intrinsics:camera.intrinsics,imageSize:camera.size)
            return
        }
        estimate = nil
        guard frame.timestamp-stamp >= 0.032 else { return }
        stamp = frame.timestamp
        guard CVPixelBufferLockBaseAddress(map,.readOnly) == kCVReturnSuccess else { node.geometry=nil; return }
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard let pixels = CVPixelBufferGetBaseAddress(map)?.assumingMemoryBound(to:Float.self) else {
            node.geometry=nil
            return
        }
        node.simdTransform = frame.camera.transform
        rebuild(pixels,width:CVPixelBufferGetWidth(map),height:CVPixelBufferGetHeight(map),
                row:CVPixelBufferGetBytesPerRow(map)/MemoryLayout<Float>.stride,
                intrinsics:frame.camera.intrinsics,imageSize:frame.camera.imageResolution)
    }
    // Estimated depth outside the AI person mask is not a measured surface.
    static func distance(_ frame: ARFrame, x: CGFloat = 0.5, y: CGFloat = 0.5) -> Double? {
        let room = DepthMap.read(frame.sceneDepth?.depthMap,x:x,y:y)
        guard let mask = frame.segmentationBuffer,
              CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(mask,.readOnly) == kCVReturnSuccess else { return room }
        defer { CVPixelBufferUnlockBaseAddress(mask,.readOnly) }
        let w = CVPixelBufferGetWidth(mask), h = CVPixelBufferGetHeight(mask)
        let col = min(w-1,Int(x*CGFloat(w))), row = min(h-1,Int(y*CGFloat(h)))
        guard let bytes = CVPixelBufferGetBaseAddress(mask)?.assumingMemoryBound(to:UInt8.self),
              bytes[row*CVPixelBufferGetBytesPerRow(mask)+col] >= 128,
              let person = DepthMap.read(frame.estimatedDepthData,x:x,y:y) else { return room }
        return min(room ?? person,person)
    }

    private func active(_ frame: ARFrame) -> CoverEstimate? {
        guard let estimate, frame.sceneDepth == nil,
              estimate.camera.accepts(time:CACurrentMediaTime(),pose:frame.camera.transform) else { return nil }
        return estimate
    }

    // One sample at the drone centre, using the same depth map as visual cover.
    func coversDrone(_ frame: ARFrame, target: SIMD3<Float>) -> Bool {
        let eye = frame.camera.transform.columns.3
        let origin = SIMD3(eye.x,eye.y,eye.z)
        if active(frame)?.blocked(origin:origin, target:target) == true { return true }
        let p = frame.camera.transform.inverse * SIMD4<Float>(target,1)
        guard -p.z > 0.05 else { return false }
        let k = frame.camera.intrinsics, size = frame.camera.imageResolution
        let u = CGFloat(k[2].x-k[0].x*p.x/p.z)/size.width
        let v = CGFloat(k[2].y+k[1].y*p.y/p.z)/size.height
        guard (0...1).contains(u), (0...1).contains(v),
              let z = Self.distance(frame,x:u,y:v) else { return false }
        return Float(z)+CoverDepth.bias < -p.z
    }

    func blocksAim(_ frame: ARFrame, depth: Float) -> Bool {
        let eye = frame.camera.transform.columns.3, back = frame.camera.transform.columns.2
        let origin = SIMD3(eye.x,eye.y,eye.z)
        if active(frame)?.blocked(origin:origin,target:origin-SIMD3(back.x,back.y,back.z)*depth) == true {
            return true
        }
        let k = frame.camera.intrinsics, size = frame.camera.imageResolution
        guard let z = Self.distance(frame,x:CGFloat(k[2].x)/size.width,y:CGFloat(k[2].y)/size.height) else { return false }
        return Float(z)+CoverDepth.bias < depth
    }

    func intercepted(_ frame: ARFrame, from: SIMD3<Float>, to: SIMD3<Float>) -> Bool {
        if active(frame)?.intercepted(from:from,to:to) == true { return true }
        let inverse = frame.camera.transform.inverse
        let a = inverse * SIMD4<Float>(from,1), b = inverse * SIMD4<Float>(to,1)
        let k = frame.camera.intrinsics, size = frame.camera.imageResolution
        let steps = min(10,max(1,Int(ceil(simd_distance(a,b)/0.05))))
        for i in 0..<steps {
            let first = a+(b-a)*(Float(i)/Float(steps))
            let last = a+(b-a)*(Float(i+1)/Float(steps))
            let p = (first+last)*0.5
            guard -p.z > 0.05 else { continue }
            let u = CGFloat(k[2].x-k[0].x*p.x/p.z)/size.width
            let v = CGFloat(k[2].y+k[1].y*p.y/p.z)/size.height
            guard (0...1).contains(u), (0...1).contains(v),
                  let z = Self.distance(frame,x:u,y:v) else { continue }
            if CoverDepth.crossed(Float(z),from:-first.z,to:-last.z) { return true }
        }
        return false
    }

    // Static cover can still stop an incoming shot after the player turns away.
    static func planeFraction(_ session: ARSession, from: SIMD3<Float>, to: SIMD3<Float>) -> Float {
        let length = simd_distance(from,to)
        guard length > 0.05 else { return .infinity }
        let query = ARRaycastQuery(origin:to,direction:(from-to)/length,allowing:.existingPlaneGeometry,alignment:.any)
        guard let surface = session.raycast(query).first else { return .infinity }
        let p = surface.worldTransform.columns.3
        let z = simd_distance(to,SIMD3(p.x,p.y,p.z))
        return z > 0.05 && z+CoverDepth.bias < length ? 1-z/length : .infinity
    }
    #endif
}

#if os(iOS) && !targetEnvironment(simulator)
// On devices without scene depth, ARSCNView handles plane transforms/removal.
// Use the observed boundary, not a rectangular extent spanning open space.
final class PlaneCover: NSObject, ARSCNViewDelegate {
    func renderer(_ renderer: SCNSceneRenderer, didAdd node: SCNNode, for anchor: ARAnchor) {
        guard let plane = anchor as? ARPlaneAnchor, let device = renderer.device,
              let surface = ARSCNPlaneGeometry(device:device) else { return }
        surface.materials = [RoomCover.depthMaterial()]
        surface.update(from:plane.geometry)
        node.renderingOrder = -100
        node.geometry = surface
    }

    func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
        guard let plane = anchor as? ARPlaneAnchor else { return }
        (node.geometry as? ARSCNPlaneGeometry)?.update(from:plane.geometry)
    }
}
#endif
