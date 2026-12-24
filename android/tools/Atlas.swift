// Appended to the shared Rig by render.sh. One rest frame, eight recoil frames, 27 reload frames.
let dir = URL(fileURLWithPath: CommandLine.arguments[1])
let rig = Rig()
let renderer = SCNRenderer(device: MTLCreateSystemDefaultDevice(), options: nil)
renderer.scene = rig.scene
renderer.pointOfView = rig.camera
rig.lamps.forEach { $0.isHidden = true }
let w = 608, h = 416, sceneHeight = 640
let full = CGSize(width: sceneHeight * 2, height: sceneHeight)
let origin = CGPoint(x: sceneHeight, y: sceneHeight - h)
let atlas = CGContext(data: nil, width: w*6, height: h*6, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
var display: [[Int]] = []
for frame in 0..<36 {
    autoreleasepool {
        let shoot = CGFloat(frame)/30
        let t = max(0, CGFloat(frame-8)/30)
        let recoil = max(0, min(shoot/0.052, (0.18-shoot)/0.128))
        let settle = max(0, min((shoot-0.14)/0.04, (0.27-shoot)/0.09))
        let tilt = max(0, min(t/0.24, 1, (0.88-t)/0.30))
        let cell = max(0, min(t/0.25, 1, (0.60-t)/0.20))
        rig.model.eulerAngles = SCNVector3(0.088*recoil-0.16*tilt-0.01*settle, 0, 0.014*recoil+0.78*tilt)
        rig.slide.position.z = 0.085*recoil
        rig.cell.position.y = -0.26*cell
        let snapshot = renderer.snapshot(atTime: Double(frame)/30, with: full, antialiasingMode: .multisampling4X)
        let image = snapshot.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        let piece = image.cropping(to: CGRect(origin: origin, size: CGSize(width:w,height:h)))!
        atlas.draw(piece, in: CGRect(x: frame%6*w, y: (5-frame/6)*h, width: w, height: h))
        // Project the four corners of the ammo display into the cropped frame.
        var corners: [Int] = []
        for (x,y) in [(-0.08,0.092),(0.08,0.092),(0.08,-0.031),(-0.08,-0.031)] {
            let world = rig.model.convertPosition(SCNVector3(x,y,0.414), to: nil)
            let p = renderer.projectPoint(world)
            corners += [Int((p.x-origin.x).rounded()),Int((CGFloat(h)-p.y).rounded())]
        }
        display.append(corners)
    }
}
let png = NSBitmapImageRep(cgImage: atlas.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: dir.appendingPathComponent("atlas.png"))
try JSONEncoder().encode(display).write(to: dir.appendingPathComponent("display.json"))
