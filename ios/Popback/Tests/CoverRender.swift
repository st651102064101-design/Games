// Run Tests/check-cover.sh on macOS. Optional person and hand fixture paths stay local.
import AppKit
import SceneKit
import Vision

@main struct CoverRender {
    @MainActor static func main() {
        let w=128, h=96, stride=w+5
        let size=CGSize(width:w,height:h)
        let scene=SCNScene()
        scene.background.contents=NSColor.black
        let camera=SCNNode()
        camera.camera=SCNCamera()
        camera.camera?.fieldOfView=90
        camera.camera?.projectionDirection = .vertical
        camera.camera?.zNear=0.01
        scene.rootNode.addChildNode(camera)
        let cover=RoomCover()
        scene.rootNode.addChildNode(cover.node)
        let target=SCNNode(geometry:SCNPlane(width:7,height:6))
        target.position.z = -2
        target.geometry!.firstMaterial!.lightingModel = .constant
        target.geometry!.firstMaterial!.diffuse.contents = NSColor.red
        scene.rootNode.addChildNode(target)
        let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene=scene
        renderer.pointOfView=camera
        let intrinsics=simd_float3x3(columns:(SIMD3(48,0,0),SIMD3(0,48,0),SIMD3(64,48,1)))
        func verify(_ label:String,_ sample:(Int)->Float) {
            var map=Array(repeating:Float.nan,count:stride*h)
            for row in 0..<h {
                for x in 0..<w { map[row*stride+x]=sample(x) }
            }
            cover.rebuild(map,width:w,height:h,row:stride,intrinsics:intrinsics,imageSize:size)
            let image=renderer.snapshot(atTime:0,with:size,antialiasingMode:.none)
            let pixels=NSBitmapImageRep(data:image.tiffRepresentation!)!
            for x in 3..<(w-3) {
                let expected = sample(x)
                guard sample(x-1)==expected && sample(x+1)==expected else { continue }
                let color=pixels.colorAt(x:x*pixels.pixelsWide/w,y:pixels.pixelsHigh/2)!.usingColorSpace(.deviceRGB)!
                let red=color.redComponent>0.6 && color.greenComponent<0.2
                precondition(red == (expected<=0.05 || expected+CoverDepth.bias>=2),
                             "\(label) at x=\(x) returned \(color)")
            }
            print("PASS: \(label)")
        }
        verify("unobstructed") { _ in 3 }
        verify("left half") { $0<64 ? 0.5:3 }
        verify("close edge") { $0>=100 ? 0.20:3 }
        verify("gap between two occluders") { (60...66).contains($0) ? 3:0.4 }
        verify("full cover") { _ in 0.8 }
        verify("removed cover") { _ in 0 }

        // Use the exact game model, including transparent rotors. Compare its
        // visible pixels before/after a moving obstruction at the same pose.
        target.removeFromParentNode()
        let drone=DroneModel.build()
        drone.simdPosition=SIMD3(0,0,-2)
        drone.simdScale=SIMD3(repeating:3.5)
        scene.rootNode.addChildNode(drone)
        renderer.autoenablesDefaultLighting=true
        func silhouette(_ map:[Float]) -> Set<Int> {
            cover.rebuild(map,width:w,height:h,row:w,intrinsics:intrinsics,imageSize:size)
            let image=renderer.snapshot(atTime:0,with:size,antialiasingMode:.none)
            let pixels=NSBitmapImageRep(data:image.tiffRepresentation!)!
            var result=Set<Int>()
            for y in 0..<h {
                for x in 0..<w {
                    let c=pixels.colorAt(x:x*pixels.pixelsWide/w,y:y*pixels.pixelsHigh/h)!.usingColorSpace(.deviceRGB)!
                    if max(c.redComponent,c.blueComponent,c.greenComponent)>0.04 { result.insert(y*w+x) }
                }
            }
            return result
        }
        let clear=[Float](repeating:4,count:w*h)
        let full=silhouette(clear)
        precondition(full.count>100)
        for cut in [0,32,48,64,80,96,128,80,64,32,0] {
            let z=clear.indices.map { $0%w<cut ? Float(0.5):4 }
            let visible=silhouette(z)
            precondition(visible.isSubset(of:full))
            for i in full where abs(i%w-cut)>1 {
                precondition(visible.contains(i)==(i%w>=cut),"cover edge at \(cut) pixel \(i)")
            }
        }
        print("PASS: production drone, moving cover and recovery over 11 frames (\(full.count) visible pixels)")

        // Feed real Vision silhouettes into *synthetic* near/far depth.
        // This checks image registration, not the accuracy of a phone's LiDAR.
        for (i,path) in CommandLine.arguments.dropFirst().enumerated() {
            let url=URL(fileURLWithPath:path)
            let handler=VNImageRequestHandler(url:url)
            let mask:CVPixelBuffer
            if i==0 {
                let request=PersonMask.request()
                try! handler.perform([request])
                mask=request.results!.first!.pixelBuffer
            } else {
                let request=VNGenerateForegroundInstanceMaskRequest()
                try! handler.perform([request])
                let observation=request.results!.first!
                mask=try! observation.generateMask(forInstances:observation.allInstances)
            }
            precondition(CVPixelBufferLockBaseAddress(mask,.readOnly)==kCVReturnSuccess)
            defer { CVPixelBufferUnlockBaseAddress(mask,.readOnly) }
            let stride=CVPixelBufferGetBytesPerRow(mask), mw=CVPixelBufferGetWidth(mask), mh=CVPixelBufferGetHeight(mask)
            let data=CVPixelBufferGetBaseAddress(mask)!
            let format=CVPixelBufferGetPixelFormatType(mask)
            precondition(format==kCVPixelFormatType_OneComponent8 || format==kCVPixelFormatType_OneComponent32Float)
            var hits=0, checks=0
            for shift in [-28,0,28] {
                var map=clear
                for y in 0..<h {
                    let line=data.advanced(by:y*mh/h*stride)
                    for x in 0..<w where (0..<w).contains(x-shift) {
                        let u=(x-shift)*mw/w
                        let foreground = format==kCVPixelFormatType_OneComponent8
                            ? line.assumingMemoryBound(to:UInt8.self)[u]>127
                            : line.assumingMemoryBound(to:Float.self)[u]>0.5
                        if foreground { map[y*w+x]=0.5 }
                    }
                }
                let visible=silhouette(map)
                for p in full where p>w && p<w*(h-1) {
                    let expected=map[p]
                    if [-w-1,-w,-w+1,-1,1,w-1,w,w+1].allSatisfy({map[p+$0]==expected}) {
                        checks+=1
                        if expected<2 { hits+=1 }
                        precondition(visible.contains(p)==(expected>2),"mask pixel mismatch at \(p)")
                    }
                }
            }
            precondition(hits>0 && hits<checks,"fixture must partially overlap the drone")
            print("PASS: Vision fixture \(i), \(hits) hidden of \(checks) stable interior pixels")
        }
    }
}
