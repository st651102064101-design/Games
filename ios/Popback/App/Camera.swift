import AVFoundation
import Vision
import SwiftUI
import UIKit

final class Lens: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Mode { case idle, scan, aim }
    var onError: (String) -> Void = { _ in }
    var onSight: (Sight) -> Void = { _ in }
    var onScan: (Room) -> Void = { _ in }
    var onInterrupted: () -> Void = {}
    var onReady: () -> Void = {}

    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "popback.frames", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private let body = VNDetectHumanBodyPoseRequest()
    private let mask = PersonMask.request()
    private let barcode = VNDetectBarcodesRequest()
    private var mode = Mode.idle
    private var configured = false
    private var lastFrame = 0.0
    private var waitingForFrame = false
    private var generation = 0
    private var orientation: CGFloat = 0
    private var requested = false

    private var tracker = RivalTracker()
    private var expectedBadge: String?
    private var scanID = 0
    private var frameScanID = 0

    func resumeTracking() {
        queue.async { self.tracker.resume(at:GameClock.now) }
    }

    func identify(_ code: String?) {
        scanID += 1
        let id = scanID
        queue.async {
            self.frameScanID = id
            self.tracker = RivalTracker()
            self.expectedBadge = code
        }
    }

    override init() {
        super.init()
        barcode.symbologies = [.qr]
        let center = NotificationCenter.default
        center.addObserver(self, selector:#selector(lost), name:AVCaptureSession.runtimeErrorNotification, object:session)
        center.addObserver(self, selector:#selector(suspendCapture), name:AVCaptureSession.wasInterruptedNotification, object:session)
    }

    // Capture resumes automatically after a temporary interruption. Wait for a new
    // video frame before allowing any more shots from this camera.
    @objc private func suspendCapture(_ notification: Notification) {
        DispatchQueue.main.async {
            guard self.requested else { return }
            self.onInterrupted()
            self.queue.async { self.waitingForFrame = true }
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
        scanID += 1
        generation += 1
        queue.async {
            self.mode = .idle
            self.tracker = RivalTracker()
            self.expectedBadge = nil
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
            output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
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
        let thermal = ProcessInfo.processInfo.thermalState
        let interval = (mode == .scan || thermal == .serious || thermal == .critical) ? 0.075 : 0.049
        guard mode != .idle, now - lastFrame >= interval,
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
            // Use exposure time, so a frame already queued at tap time cannot confirm a hit.
            let age = CMClockGetTime(CMClockGetHostTimeClock()).seconds - CMSampleBufferGetPresentationTimeStamp(sample).seconds
            let captured = now - max(0,age)
            let id = frameScanID
            var result: Sight?
            defer {
                let current = result ?? tracker.sample([],badge:nil,at:captured)
                DispatchQueue.main.async {
                    if id == self.scanID && self.requested { self.onSight(current) }
                }
            }
            let requests: [VNRequest] = expectedBadge == nil ? [body] : [body, barcode]
            guard (try? handler.perform(requests)) != nil else { return }
            var badge: CGPoint?
            if let expectedBadge, let box = barcode.results?.first(where: {
                $0.payloadStringValue == expectedBadge
            })?.boundingBox {
                badge = CGPoint(x:box.midX, y:1-box.midY)
            }
            let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
            let observations = body.results ?? []
            let poses = observations.compactMap { Pose($0,aspect:CGFloat(width)/CGFloat(height)) }.filter { $0.valid }
            // Use the same image handler and the same exposure as the pose.
            // A segmentation failure can never turn an unconfirmed shot into a hit.
            var onPerson = false
            if poses.contains(where: { $0.hit() != .miss }),
               (try? handler.perform([mask])) != nil {
                onPerson = PersonMask.coversCenter(mask.results?.first?.pixelBuffer)
            }
            let stride = CVPixelBufferGetBytesPerRow(pixels)
            guard CVPixelBufferLockBaseAddress(pixels, .readOnly) == kCVReturnSuccess else { return }
            defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
            guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return }
            let people: [Candidate] = poses.compactMap { pose in
                guard let clothing = pose.clothing({ x,y in
                    guard x >= 0, x < 1, y >= 0, y < 1 else { return nil }
                    let i = Int(y*CGFloat(height))*stride + Int(x*CGFloat(width))*4
                    return SIMD3(Float(base[i+2]),Float(base[i+1]),Float(base[i])) / 255
                }) else { return nil }
                return Candidate(pose:pose,clothing:clothing,onPerson:onPerson)
            }
            if people.count < observations.count && observations.count > 1 {
                _ = tracker.sample([],badge:nil,at:captured)
                result = Sight(crowded:true, capturedAt:captured)
            } else {
                result = tracker.sample(people, badge:badge, at:captured)
            }
            if result?.verified == true { expectedBadge = nil }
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
