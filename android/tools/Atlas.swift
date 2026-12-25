// Run through render.sh so both platforms use Blaster.Rig and DroneModel.
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(), options:nil)
let rig = Rig()
renderer.autoenablesDefaultLighting = false
for name in ["blaster","carbine"] {
    let weapon = name == "blaster" ? rig : Rig(carbine:true)
    weapon.scene.background.contents = NSColor.clear
    renderer.scene = weapon.scene
    renderer.pointOfView = weapon.camera
    // 36 normal frames, then nine aimed idle/recoil frames and a short sight transition.
    for n in 0..<48 {
        autoreleasepool {
            let aimed = (36...44).contains(n)
            weapon.stance(aimed)
            if n>=45 {
                let offset=Float(n-44)/4
                let t=offset*offset*(3-2*offset)
                let start=weapon.rack.simdPosition, angle=weapon.rack.simdEulerAngles
                weapon.stance(true)
                weapon.rack.simdPosition=start+(weapon.rack.simdPosition-start)*t
                weapon.rack.simdEulerAngles=angle+(weapon.rack.simdEulerAngles-angle)*t
            }
            let index = aimed ? n-36 : n>=45 ? 0 : n
            let loading = index>=9
            let time = Double(loading ? index-9 : index)/30
            weapon.pose(at:time,reload:loading)
            SCNTransaction.flush()
            let image=renderer.snapshot(atTime:Double(n),with:CGSize(width:896,height:448),antialiasingMode:.multisampling4X)
            let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
            let file=String(format:"%@%02d.png",name,n)
            try! rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(file))
        }
    }
}
renderer.scene = rig.scene
renderer.pointOfView = rig.camera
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
        DroneModel.spin(drone,Float(n)*Float.pi/16)
        let frame = renderer.snapshot(atTime:Double(n+48)/30,with:CGSize(width:width,height:height),antialiasingMode:.multisampling4X)
        let pix = frame.cgImage(forProposedRect:nil,context:nil,hints:nil)!
        rotors.draw(pix,in:CGRect(x:n%4*width,y:(3-n/4)*height,width:width,height:height))
    }
}
let dronePNG = NSBitmapImageRep(cgImage:rotors.makeImage()!).representation(using:.png,properties:[:])!
try dronePNG.write(to:dir.appendingPathComponent("drone.png"))
