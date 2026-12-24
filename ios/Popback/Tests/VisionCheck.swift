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
        try VNImageRequestHandler(cgImage: frame, orientation: .up).perform([poses])
        guard poses.results?.count == 1, let pose = poses.results?.first else {
            fatalError("Expect one centered test player")
        }
        func joint(_ name: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
            guard let p = try? pose.recognizedPoint(name), p.confidence >= 0.32 else { return nil }
            return p.location
        }
        guard let left = joint(.leftShoulder), let right = joint(.rightShoulder) else {
            fatalError("Shoulders not found")
        }
        let body = Torso(left: left, right: right, hips: joint(.root))
        precondition(body.centered(aspect: CGFloat(frame.width)/CGFloat(frame.height)))
        print("PASS: Vision detected the centered player's torso")
    }
}
