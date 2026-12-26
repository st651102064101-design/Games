import CoreImage
import CoreImage.CIFilterBuiltins
import ImageIO
import Vision
import Foundation

@main
struct VisionCheck {
    static func main() throws {
        let room = Room()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(room.code.utf8)
        filter.correctionLevel = "M"
        let qr = filter.outputImage!.transformed(by: CGAffineTransform(scaleX: 9, y: 9))
        let border = qr.extent.insetBy(dx: -40, dy: -40)
        let image = qr.composited(over: CIImage(color: .white).cropped(to: border))
        let code = CIContext().createCGImage(image, from: border)!
        let reader = VNDetectBarcodesRequest()
        reader.symbologies = [.qr]
        try VNImageRequestHandler(cgImage: code, orientation: .up).perform([reader])
        guard let raw = reader.results?.first?.payloadStringValue, Room(code: raw) == room else {
            fatalError("QR round-trip failed")
        }
        print("PASS: Vision scanned the generated QR for the correct room")

        guard let path = CommandLine.arguments.dropFirst().first else { return }
        let file = URL(fileURLWithPath: path)
        let source = CGImageSourceCreateWithURL(file as CFURL, nil)!
        let frame = CGImageSourceCreateImageAtIndex(source, 0, nil)!
        let poses = VNDetectHumanBodyPoseRequest()
        let handler = VNImageRequestHandler(cgImage:frame,orientation:.up)
        let mask = PersonMask.request()
        try handler.perform([poses])
        try handler.perform([mask])
        precondition(PersonMask.coversCenter(mask.results?.first?.pixelBuffer))
        print("PASS: Vision person segmentation agrees with center of test image")
        guard poses.results?.count == 1, let pose = poses.results?.first else {
            fatalError("Expect one centered test player")
        }
        let body = Pose(pose, aspect:CGFloat(frame.width)/CGFloat(frame.height))!
        precondition(body.hit() == .torso)
        print("PASS: Vision detected the centered player's torso")
        let detector = PersonDetector()
        let context = CIContext()
        let rect = CGRect(x:0,y:0,width:960,height:720)
        func pixels(_ image: CIImage, fraction: CGFloat = 1, offset: CGFloat = 0,
                    focusY: CGFloat = 0.5, occluder: CIImage? = nil) -> CVPixelBuffer {
            let scale = fraction*rect.height/image.extent.height
            let source = image.transformed(by:.init(translationX:-image.extent.midX,y:-image.extent.height*(1-focusY)-image.extent.minY))
                .transformed(by:.init(scaleX:scale,y:scale))
                .transformed(by:.init(translationX:rect.midX+offset,y:rect.midY))
            let background = CIImage(color:CIColor(red:0.4,green:0.4,blue:0.4)).cropped(to:rect)
            var p: CVPixelBuffer?
            CVPixelBufferCreate(nil,960,720,kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary,&p)
            let full=source.composited(over:background).cropped(to:rect)
            let visible=occluder.map { image in
                let scale=max(rect.width/image.extent.width,rect.height/image.extent.height)
                return image.transformed(by:.init(translationX:-image.extent.minX,y:-image.extent.minY))
                    .transformed(by:.init(scaleX:scale,y:scale))
                    .cropped(to:CGRect(x:0,y:0,width:rect.width,height:rect.height*0.56))
            }
            context.render(visible?.composited(over:full) ?? full,to:p!)
            return p!
        }
        let black = pixels(CIImage(color:.black).cropped(to:rect))
        detector.prepare(black)
        var invalid: CVPixelBuffer?
        CVPixelBufferCreate(nil,32,32,kCVPixelFormatType_OneComponent8,nil,&invalid)
        let failure = detector.detect(invalid!,captured:1)
        precondition(failure.analysisFailed && !failure.current(1.01) && failure.damageZone(1.01) == .miss)
        let empty = detector.detect(black,captured:1.2)
        precondition(!empty.analysisFailed && empty.current(1.21) && empty.damageZone(1.21) == .miss)
        print("PASS: analysis error blocks firing, next valid empty scene is a real miss")
        let person = CIImage(cgImage:frame)
        var history=TargetHistory()
        var time = 10.0
        func shot(_ pixels: CVPixelBuffer, then after: CVPixelBuffer? = nil) -> HitZone {
            time += 0.4
            var queue = ShotQueue()
            let a = history.filter(detector.detect(pixels,captured:time),team:false,now:time)
            let b = history.filter(detector.detect(after ?? pixels,captured:time+0.10),team:false,now:time+0.10)
            queue.tap(a,at:time+0.06)
            return queue.resolve(b,active:true,now:time+0.16).first!
        }
        for fraction: CGFloat in [1,0.8,0.65,0.55,0.46,0.4,0.35,0.3] {
            let hit = shot(pixels(person,fraction:fraction))
            precondition(hit == .torso,"Expected torso at scale \(fraction), got \(hit)")
        }
        for offset: CGFloat in [-240,240] {
            precondition(shot(pixels(person,fraction:0.5,offset:offset)) == .miss)
        }
        print("PASS: camera detector, both exposures and hit zones at 8 scales, no off-center hit")
        guard CommandLine.arguments.count > 2 else { return }
        let desk = CIImage(contentsOf:URL(fileURLWithPath:CommandLine.arguments[2]))!
        if ProcessInfo.processInfo.environment["STRESS_TABLE"] == "1" {
            // 1,000 crops of the same local desk. Overlap consecutive frame pairs.
            var last=Sight()
            for i in 0...1000 {
                autoreleasepool {
                    let t=50+Double(i)*0.10
                    let image=pixels(desk,fraction:1.4+CGFloat(i%37)/50,
                                     offset:CGFloat(i%41-20)*7,focusY:0.40+CGFloat(i%29)/145)
                    let next=detector.detect(image,captured:t)
                    precondition(next.current(t) && !next.analysisFailed)
                    if i>0 {
                        var q=ShotQueue()
                        q.tap(last,at:t-0.05)
                        precondition(q.resolve(next,active:true,now:t+0.04)==[.miss])
                    }
                    last=next
                }
            }
            print("PASS 1000 table pairs from one fixture")
            time=151
        }
        // Close framing of the same test player. Keep the point under
        // the sight fixed while the hips leave the camera field of view.
        var closeHits=0
        for fraction: CGFloat in [2.5,3.0] {
            let close=shot(pixels(person,fraction:fraction,focusY:0.555))
            if close == .torso { closeHits+=1 }
            precondition(close == .torso || close == .miss)
        }
        precondition(closeHits==2,"The test player's visible chest must remain hittable")
        for scale:CGFloat in [0.5,1,1.6,2.5,3,3.5,4.5,5.5] {
            let dx = -person.extent.width*0.12*scale*rect.height/person.extent.height
            precondition(shot(pixels(person,fraction:scale,offset:dx,focusY:0.57)) == .miss)
            precondition(shot(pixels(person,fraction:scale,focusY:0.56,occluder:desk)) == .miss)
            precondition(shot(pixels(desk,fraction:scale)) == .miss)
        }
        print("PASS: close torso at \(closeHits)/2 scales, 24 off-body, desk and covered exposures miss")
        var game = Referee()
        _ = game.apply(.ready,from:.host,now:0)
        _ = game.apply(.ready,from:.guest,now:0)
        _ = game.tick(5)
        for (scene,expected) in [(desk,500),(person,475),(desk,475),(person,450),(desk,450)] {
            let zone = shot(pixels(scene))
            _ = game.apply(.held,from:.host,now:time)
            _ = game.apply(.held,from:.guest,now:time)
            _ = game.apply(.fire(zone:zone),from:.guest,now:time+0.02)
            _ = game.tick(time+0.2)
            precondition(game.duel[.host].hp == expected,"Unexpected damage on \(zone)")
        }
        precondition(game.duel[.guest].ammo==12 && game.duel[.host].hits==[25,25])
        print("PASS: P17 desk / person / desk / person / desk, HP 500 / 475 / 475 / 450 / 450")
        var mini=Referee()
        for side:Side in [.host,.guest] {
            _=mini.apply(.equip(weapon:.mini),from:side,now:0)
            _=mini.apply(.ready,from:side,now:0)
        }
        _=mini.tick(5)
        let pairs = [(desk,desk,500),(person,person,481),(person,desk,481),(desk,person,481),
                     (desk,desk,481),(person,person,462),(desk,desk,462)]
        for (before,after,expected) in pairs {
            let zone=shot(pixels(before),then:pixels(after))
            for side:Side in [.host,.guest] { _=mini.apply(.held,from:side,now:time) }
            for side:Side in [.host,.guest] { _=mini.apply(.fire(zone:zone),from:side,now:time+0.02) }
            _=mini.tick(time+0.20)
            precondition(mini.duel[.host].hp==expected && mini.duel[.guest].hp==expected)
        }
        precondition(mini.duel[.host].hits==[19,19] && mini.duel[.guest].hits==[19,19])
        precondition(mini.duel[.host].ammo==92 && mini.duel[.guest].ammo==92)
        print("PASS: M134 ignores transitions in both directions, 7 shots each, 500 → 481 → 462")
    }
}
