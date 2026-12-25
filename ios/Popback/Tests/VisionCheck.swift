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
    }
}
