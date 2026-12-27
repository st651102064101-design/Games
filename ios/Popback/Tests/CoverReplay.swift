import CoreImage
import SceneKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// Run the same prediction and depth-only geometry as the game. The input is a
// photo and labelled rays. There is no supplied depth map or camera access.
struct CoverReplay {
    enum Failure: Error { case missingInput, inference, render }
    struct Points: Decodable { let cover, clear: [[Float]] }

    static func run(folder: URL, points: URL, model: URL, log: (String)->Void) throws -> Bool {
        let scenes = try JSONDecoder().decode([String:Points].self,from:Data(contentsOf:points))
        let network = try MonocularCover(url:model)
        let context = CIContext(options:[.cacheIntermediates:false])
        let size = CGSize(width:384,height:288)
        let k = simd_float3x3(columns:(SIMD3(144,0,0),SIMD3(0,144,0),SIMD3(192,144,1)))
        let scene = SCNScene()
        scene.background.contents = CGColor(gray:0,alpha:1)
        let eye = SCNNode()
        eye.camera = SCNCamera()
        eye.camera?.fieldOfView = 90
        eye.camera?.projectionDirection = .vertical
        eye.camera?.zNear = 0.01
        scene.rootNode.addChildNode(eye)
        let cover = RoomCover()
        scene.rootNode.addChildNode(cover.node)
        let target = SCNNode(geometry:SCNPlane(width:8,height:6))
        target.position.z = -2
        target.geometry!.firstMaterial!.lightingModel = .constant
        target.geometry!.firstMaterial!.diffuse.contents = CGColor(gray:1,alpha:1)
        scene.rootNode.addChildNode(target)
        let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
        renderer.scene = scene
        renderer.pointOfView = eye
        var checks = 0, passed = 0, times = [Int]()
        func check(_ success:Bool,_ message:@autoclosure ()->String) {
            checks += 1
            if success { passed += 1 } else { log("FAIL \(message())") }
        }
        var previousHand: CoverEstimate?
        var appearanceMatches = true, handChanged = false
        var freshFrames = 0
        for name in scenes.keys.sorted() {
            let labels = scenes[name]!
            guard let input = CIImage(contentsOf:folder.appendingPathComponent(name)) else { throw Failure.missingInput }
            for flipped in [false,true] {
                try autoreleasepool {
                    let image = input.oriented(flipped ? .down : .up)
                    let resized = image.transformed(by:CGAffineTransform(scaleX:960/image.extent.width,
                                                                        y:720/image.extent.height))
                    var buffer:CVPixelBuffer?
                    CVPixelBufferCreate(nil,960,720,kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                                        [kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary,&buffer)
                    guard let buffer else { throw Failure.missingInput }
                    context.render(resized,to:buffer,bounds:resized.extent,colorSpace:CGColorSpaceCreateDeviceRGB())
                    var pose = matrix_identity_float4x4
                    if flipped { pose[0].x = -1; pose[1].y = -1 }
                    let camera = CoverCamera(time:1,transform:pose,intrinsics:k,size:size)
                    let t = CACurrentMediaTime()
                    guard let map = try network.predict(buffer,camera:camera) else { throw Failure.inference }
                    times.append(Int((CACurrentMediaTime()-t)*1000))
                    if times.last! <= 180 { freshFrames += 1 }
                    appearanceMatches = appearanceMatches && map.stillPresent(in:buffer)
                    if name == "fist.jpg" && !flipped { previousHand = map }
                    if name == "pointing_up.jpg" && !flipped {
                        handChanged = previousHand?.stillPresent(in:buffer) == false
                    }
                    cover.node.simdTransform = pose
                    cover.rebuild(map.surfaces,width:CoverEstimate.w,height:CoverEstimate.h,row:CoverEstimate.w,
                                  intrinsics:k,imageSize:size)
                    let output = renderer.snapshot(atTime:0,with:size,antialiasingMode:.none)
                    #if os(macOS)
                    let cg = output.cgImage(forProposedRect:nil,context:nil,hints:nil)
                    #else
                    let cg = output.cgImage
                    #endif
                    guard let cg, let pixels = CGContext(data:nil,width:384,height:288,bitsPerComponent:8,
                        bytesPerRow:384,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)
                        else { throw Failure.render }
                    pixels.draw(cg,in:CGRect(origin:.zero,size:size))
                    let data = pixels.data!.assumingMemoryBound(to:UInt8.self)
                    for expected in [true,false] {
                        for uv in expected ? labels.cover : labels.clear {
                            let ray = SIMD3((uv[0]*384-192)/144,(144-uv[1]*288)/144,-1)
                            let aim = map.blocked(origin:.zero,target:ray*2)
                            let incoming = map.intercepted(from:ray*2,to:.zero)
                            let x = Int(uv[0]*384), y = Int(uv[1]*288)
                            let hidden = data[y*384+x] < 128
                            let near = map.blocked(origin:.zero,target:ray*0.20)
                            check(aim == expected && incoming == expected && hidden == expected && !near,
                                  "\(name) \(uv) flipped=\(flipped) expected=\(expected) aim=\(aim) incoming=\(incoming) hidden=\(hidden) near=\(near)")
                        }
                    }
                    log("\(name) flip=\(flipped) inference=\(times.last!)ms")
                }
            }
        }
        log("Predictions within 180ms including first pass: \(freshFrames)/\(times.count)")
        log("Photo rays \(passed)/\(checks), median inference \(times.sorted()[times.count/2])ms")
        check(appearanceMatches,"source appearance")
        check(handChanged,"hand changed with static camera")
        let camera = CoverCamera(time:1,transform:matrix_identity_float4x4,intrinsics:k,size:size)
        var empty: CVPixelBuffer?
        CVPixelBufferCreate(nil,960,720,kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
                            [kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary,&empty)
        guard let blank = empty else { throw Failure.missingInput }
        context.render(CIImage(color:.black),to:blank,bounds:CGRect(x:0,y:0,width:960,height:720),
                       colorSpace:CGColorSpaceCreateDeviceRGB())
        check(try network.predict(blank,camera:camera) == nil,"covered lens rejection")
        check(previousHand?.stillPresent(in:blank) == false,"no ghost cover")
        check(camera.accepts(time:1.07,pose:camera.transform),"fresh")
        check(!camera.accepts(time:1.3,pose:camera.transform),"stale")
        var moved = camera.transform
        moved[3].x = 0.12
        check(!camera.accepts(time:1.07,pose:moved),"translation")
        check(!camera.accepts(time:1.07,pose:simd_float4x4(simd_quatf(angle:0.25,axis:SIMD3(0,1,0)))),"pan")
        check(CoverEstimate.index(SIMD2(1,1)) == CoverEstimate.w*CoverEstimate.h-1,"flipped edge")
        check(CoverEstimate.index(SIMD2(1,0)) == CoverEstimate.w-1,"last column")
        let smallPan = simd_float4x4(simd_quatf(angle:.pi/36,axis:SIMD3(0,1,0)))
        check(!camera.matchesPlayer(time:1.07,pose:smallPan,inverted:false),"stale player after pan")
        check(!camera.matchesPlayer(time:1.07,pose:camera.transform,inverted:true),"inverted player")
        check(camera.matchesPlayer(time:1.07,pose:camera.transform,inverted:false),"current player")
        var flat = [Float](repeating:0.75,count:CoverEstimate.w*CoverEstimate.h)
        check(!MonocularCover.surfaces(flat,labels:nil,scale:nil).contains(where:{$0 > 0}),"flat")
        let pairs = (1...20).map { i -> SIMD2<Float> in
            let d = Float(i)/20
            return SIMD2(d,0.15+0.9*d)
        }
        let scale = CoverScale.fit(pairs)
        check(abs((scale?.metres(0.5) ?? 0)-1/0.6)<0.01,"metric fit")
        check(CoverScale.fit(pairs.map { SIMD2($0.x,1-$0.y) }) == nil,"reject bad fit")
        let body = Sight(zone:.torso,aspect:1.33,shoulder:CGPoint(x:0.5,y:0.40),span:0.30)
        func player() -> Bool {
            CoverEstimate(camera:camera,surfaces:MonocularCover.surfaces(flat,labels:nil,scale:nil),
                          disparity:flat).coversPlayer(body)
        }
        check(!player(),"exposed player")
        for y in 0..<CoverEstimate.h {
            for x in 0..<CoverEstimate.w { flat[y*CoverEstimate.w+x] = (90...102).contains(x) ? 0.95:0.35 }
        }
        check(player(),"foreground in front of player")
        for y in 0..<CoverEstimate.h {
            for x in 0..<95 { flat[y*CoverEstimate.w+x] = 0.95 }
        }
        check(!player(),"ambiguous shoulder depth")
        check(scenes.count == 9 && times.count == 18,"missing photos")
        log("\(passed == checks ? "PASS" : "FAIL") \(passed)/\(checks)")
        return passed == checks
    }
}

#if os(macOS)
@main struct RunCoverReplay {
    static func main() throws {
        let urls = CommandLine.arguments.dropFirst().map { URL(fileURLWithPath:$0) }
        if try !CoverReplay.run(folder:urls[0],points:urls[1],model:urls[2],log:{ print($0) }) { exit(1) }
    }
}
#endif
