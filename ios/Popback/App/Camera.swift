import AVFoundation
import Vision
import SwiftUI
import UIKit

final class Lens: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Mode { case idle, scan, aim }
    var onError: (String) -> Void = { _ in }
    var onSight: (Sight) -> Void = { _ in }
    var onScan: (Room) -> Void = { _ in }
    var onReady: () -> Void = {}

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "popback.frames", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private let body = VNDetectHumanBodyPoseRequest()
    private let barcode = VNDetectBarcodesRequest()
    private var mode = Mode.idle
    private var configured = false
    private var lastFrame = 0.0
    private var waitingForFrame = false
    private var generation = 0
    private var orientation: CGFloat = 0
    private var requested = false

    override init() {
        super.init()
        barcode.symbologies = [.qr]
        for name in [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(lost), name: name, object: session)
        }
    }

    @objc private func lost(_ notification: Notification) {
        DispatchQueue.main.async {
            if self.requested { self.onError("กล้องหยุดทำงาน กรุณาเปิดห้องใหม่") }
        }
    }

    func start(_ next: Mode) {
        requested = true
        generation += 1
        let id = generation
        func allow(_ granted: Bool) {
            DispatchQueue.main.async {
                guard self.requested, id == self.generation else { return }
                guard granted else {
                    self.onError("เปิดสิทธิ์กล้องให้ Popback ในการตั้งค่า")
                    return
                }
                self.queue.async {
                    self.mode = next
                    self.waitingForFrame = true
                    self.lastFrame = 0
                    self.setup()
                }
            }
        }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: allow(true)
        case .notDetermined: AVCaptureDevice.requestAccess(for: .video, completionHandler: allow)
        default: allow(false)
        }
    }

    func stop() {
        requested = false
        generation += 1
        queue.async {
            self.mode = .idle
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    // Rotate the pixel buffer and the preview identically. Vision always receives upright pixels.
    func orient(_ direction: CGFloat) {
        queue.async {
            guard self.orientation != direction else { return }
            self.orientation = direction
            if let c = self.output.connection(with: .video), c.isVideoRotationAngleSupported(direction) {
                c.videoRotationAngle = direction
            }
        }
    }

    private func setup() {
        if !configured {
            guard let back = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
                  let input = try? AVCaptureDeviceInput(device: back) else {
                DispatchQueue.main.async { self.onError("ไม่พบกล้องหลัง กรุณาใช้ iPhone จริง") }
                return
            }
            session.beginConfiguration()
            if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
            guard session.canAddInput(input), session.canAddOutput(output) else {
                session.commitConfiguration()
                DispatchQueue.main.async { self.onError("เปิดกล้องไม่ได้ ลองปิดแอปอื่นที่ใช้กล้อง") }
                return
            }
            session.addInput(input)
            session.addOutput(output)
            output.alwaysDiscardsLateVideoFrames = true
            output.setSampleBufferDelegate(self, queue: queue)
            if let c = output.connection(with: .video), c.isVideoRotationAngleSupported(orientation) {
                c.videoRotationAngle = orientation
            }
            session.commitConfiguration()
            configured = true
        }
        if !session.isRunning { session.startRunning() }
        if !session.isRunning {
            DispatchQueue.main.async { self.onError("กล้องไม่พร้อม ลองอีกครั้ง") }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = GameClock.now
        guard mode != .idle, now - lastFrame >= 0.075,
              let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
        if waitingForFrame {
            waitingForFrame = false
            DispatchQueue.main.async { if self.requested { self.onReady() } }
        }
        lastFrame = now
        autoreleasepool {
            let handler = VNImageRequestHandler(cvPixelBuffer: pixels, orientation: .up)
            if mode == .scan {
                guard (try? handler.perform([barcode])) != nil else { return }
                for result in barcode.results ?? [] {
                    if let code = result.payloadStringValue, let room = Room(code: code) {
                        mode = .idle
                        DispatchQueue.main.async { self.onScan(room) }
                        return
                    }
                }
                return
            }
            var sight = Sight(capturedAt: now)
            if (try? handler.perform([body])) != nil {
                let observations = body.results ?? []
                sight.crowded = observations.count > 1
                if observations.count == 1, let person = observations.first {
                    func point(_ joint: VNHumanBodyPoseObservation.JointName) -> CGPoint? {
                        guard let p = try? person.recognizedPoint(joint), p.confidence >= 0.32 else { return nil }
                        return p.location
                    }
                    if let a = point(.leftShoulder), let b = point(.rightShoulder) {
                        let torso = Torso(left: a, right: b, hips: point(.root))
                        sight.locked = torso.centered(aspect: CGFloat(CVPixelBufferGetWidth(pixels)) / CGFloat(CVPixelBufferGetHeight(pixels)))
                    }
                }
            }
            let current = sight
            DispatchQueue.main.async { self.onSight(current) }
        }
    }
}

final class Feed: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    weak var lens: Lens?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var observations: [NSKeyValueObservation] = []
    override func didMoveToWindow() {
        super.didMoveToWindow()
        rotate()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        rotate()
    }

    func rotate() {
        guard window != nil, let connection = preview.connection else { return }
        if rotation == nil, let device = (preview.session?.inputs.first as? AVCaptureDeviceInput)?.device {
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            rotation = coordinator
            observations = [
                coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
                    DispatchQueue.main.async { self?.rotate() }
                },
                coordinator.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.new]) { [weak self] _, _ in
                    DispatchQueue.main.async { self?.rotate() }
                }
            ]
        }
        guard let rotation else { return }
        let angle = rotation.videoRotationAngleForHorizonLevelPreview
        if connection.isVideoRotationAngleSupported(angle) && connection.videoRotationAngle != angle {
            connection.videoRotationAngle = angle
        }
        lens?.orient(rotation.videoRotationAngleForHorizonLevelCapture)
    }
}

struct CameraFeed: UIViewRepresentable {
    let lens: Lens
    let ready: Bool
    func makeUIView(context: Context) -> Feed {
        let view = Feed()
        view.lens = lens
        view.preview.videoGravity = .resizeAspectFill
        view.preview.session = lens.session
        return view
    }
    func updateUIView(_ view: Feed, context: Context) {
        if ready { view.rotate() }
    }
}
