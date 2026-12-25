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
    for n in 0..<84 {
        autoreleasepool {
            // Six nine-frame shot sequences, one reload, then full magazine.
            let loading=(54..<81).contains(n)
            let index=n<54 ? n%9 : loading ? n-54 : 0
            weapon.stance(n != 82)
            weapon.showAmmo(n<54 ? 16-n/9 : loading ? 11 : 17)
            weapon.pose(at:Double(index)/30,reload:loading)
            SCNTransaction.flush()
            let image=renderer.snapshot(atTime:Double(n),with:CGSize(width:896,height:448),antialiasingMode:.multisampling4X)
            let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
            let file=String(format:"%@%02d.png",name,n)
            try! rep.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(file))
        }
    }
}
