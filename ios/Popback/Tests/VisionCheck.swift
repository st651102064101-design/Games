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
        func pixels(_ image: CIImage, fraction: CGFloat = 1, offset: CGFloat = 0) -> CVPixelBuffer {
            let scale = fraction*rect.height/image.extent.height
            let source = image.transformed(by:.init(translationX:-image.extent.midX,y:-image.extent.midY))
                .transformed(by:.init(scaleX:scale,y:scale))
                .transformed(by:.init(translationX:rect.midX+offset,y:rect.midY))
            let background = CIImage(color:CIColor(red:0.4,green:0.4,blue:0.4)).cropped(to:rect)
            var p: CVPixelBuffer?
            CVPixelBufferCreate(nil,960,720,kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary,&p)
            context.render(source.composited(over:background),to:p!)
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
        var time = 10.0
        func shot(_ pixels: CVPixelBuffer) -> HitZone {
            time += 0.4
            var queue = ShotQueue()
            let a = detector.detect(pixels,captured:time)
            let b = detector.detect(pixels,captured:time+0.10)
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
    }
}
