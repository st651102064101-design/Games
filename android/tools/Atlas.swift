// Appended to the shared Rig by render.sh. One rest frame, eight recoil frames, 27 reload frames.
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let rig = Rig()
let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
renderer.scene = rig.scene
renderer.pointOfView = rig.camera
let w = 608, h = 416, sceneHeight = 640
let full = CGSize(width: sceneHeight * 2, height: sceneHeight)
let origin = CGPoint(x: sceneHeight, y: sceneHeight - h)
let atlas = CGContext(data: nil, width: w*6, height: h*6, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
for frame in 0..<36 {
    autoreleasepool {
        let shoot = CGFloat(frame)/30
        let t = max(0, CGFloat(frame-8)/30)
        let recoil = max(0, min(shoot/0.052, (0.18-shoot)/0.128))
        let settle = max(0, min((shoot-0.14)/0.04, (0.27-shoot)/0.09))
        let tilt = max(0, min(t/0.24, 1, (0.88-t)/0.30))
        let cell = max(0, min(t/0.25, 1, (0.60-t)/0.20))
        rig.model.eulerAngles = SCNVector3(0.088*recoil+0.06*tilt-0.01*settle, 0.48*tilt, 0.014*recoil+0.38*tilt)
        rig.model.position = SCNVector3(0.22*tilt,0.19*tilt,-0.37*tilt)
        rig.slide.position.z = 0.085*recoil
        rig.cell.position = SCNVector3(0,-0.26*cell,0.078*cell)
        let snapshot = renderer.snapshot(atTime: Double(frame)/30, with: full, antialiasingMode: .multisampling4X)
        let image = snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let piece = image.cropping(to: CGRect(origin: origin, size: CGSize(width:w,height:h)))!
        atlas.draw(piece, in: CGRect(x: frame%6*w, y: (5-frame/6)*h, width: w, height: h))
    }
}
let png = NSBitmapImageRep(cgImage: atlas.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: dir.appendingPathComponent("atlas.png"))

// Isolate the aircraft from the camera-space pistol and reuse the same studio lights.
rig.rack.isHidden = true
let drone = DroneModel.build()
rig.scene.rootNode.addChildNode(drone)
drone.position.z = -1.25
rig.camera.camera?.usesOrthographicProjection = true
rig.camera.camera?.orthographicScale = 0.206
let width = 480, height = 288
let rotors = CGContext(data:nil,width:width*4,height:height*4,bitsPerComponent:8,bytesPerRow:0,
                       space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
for n in 0..<16 {
    autoreleasepool {
        DroneModel.spin(drone,CGFloat(n)*CGFloat.pi/16)
        let frame = renderer.snapshot(atTime:Double(n+36)/30,with:CGSize(width:width,height:height),antialiasingMode:.multisampling4X)
        let pix = frame.cgImage(forProposedRect:nil,context:nil,hints:nil)!
        rotors.draw(pix,in:CGRect(x:n%4*width,y:(3-n/4)*height,width:width,height:height))
    }
}
let dronePNG = NSBitmapImageRep(cgImage:rotors.makeImage()!).representation(using:.png,properties:[:])!
try dronePNG.write(to:dir.appendingPathComponent("drone.png"))
