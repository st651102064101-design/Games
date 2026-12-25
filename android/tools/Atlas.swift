// Run through render.sh so both platforms use Blaster.Rig and DroneModel.
let dir = URL(fileURLWithPath:CommandLine.arguments[1])
let renderer = SCNRenderer(device:MTLCreateSystemDefaultDevice(), options:nil)
let rig = Rig()
renderer.autoenablesDefaultLighting = false
for name in ["blaster"] {
    let weapon = rig
    weapon.scene.background.contents = NSColor.clear
    renderer.scene = weapon.scene
    renderer.pointOfView = weapon.camera
    // The offline first-run video uses this contact sheet only.
    for n in 0..<36 {
        autoreleasepool {
            let aimed = false
            weapon.stance(aimed)
            let index = n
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
