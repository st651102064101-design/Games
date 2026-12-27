import AVFoundation
import Vision
import SwiftUI
import UIKit
import ARKit
import CoreImage

extension LowLight {
    static func luma(_ pixels:CVPixelBuffer) -> Double? {
        guard CVPixelBufferGetPlaneCount(pixels)>0,
              CVPixelBufferLockBaseAddress(pixels,.readOnly)==kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let base=CVPixelBufferGetBaseAddressOfPlane(pixels,0)?.assumingMemoryBound(to:UInt8.self) else { return nil }
        let w=CVPixelBufferGetWidthOfPlane(pixels,0), h=CVPixelBufferGetHeightOfPlane(pixels,0)
        let stride=CVPixelBufferGetBytesPerRowOfPlane(pixels,0)
        var sum=0
        for y in 1...6 {
            for x in 1...8 { sum+=Int(base[(y*h/7)*stride+x*w/9]) }
        }
        return Double(sum)/(48*255)
    }
}

final class Lens: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    enum Mode { case idle, scan, aim }
    var onError: (String) -> Void = { _ in }
    var onSight: (Sight, RoomPose?) -> Void = { _,_ in }
    var onScan: (Room) -> Void = { _ in }
    var onInterrupted: () -> Void = {}
    var onReady: () -> Void = {}
    var onLight: (Bool) -> Void = { _ in }
    private var light = LowLight()
    private func checkLight(_ pixels:CVPixelBuffer,_ now:Double) {
        guard CVPixelBufferLockBaseAddress(pixels,.readOnly) == kCVReturnSuccess else { return }
        defer { CVPixelBufferUnlockBaseAddress(pixels,.readOnly) }
        guard let base=CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to:UInt8.self) else { return }
        let w=CVPixelBufferGetWidth(pixels), h=CVPixelBufferGetHeight(pixels)
        var sum=0
        for row in 1...6 {
            for col in 1...8 {
                let p=base.advanced(by:row*h/7*CVPixelBufferGetBytesPerRow(pixels)+col*w/9*4)
                sum += Int(p[2])*3 + Int(p[1])*6 + Int(p[0])
            }
        }
        light.sample(Double(sum)/(255*480),at:now)
        let value=light.dark
        DispatchQueue.main.async { if self.requested { self.onLight(value) } }
    }

    weak var renderView: SCNView?
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "popback.frames", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    #if !targetEnvironment(simulator)
    let world = ARSession()
    private lazy var cover = CoverStream(owner:queue,refine:false)
    private let incoming = DispatchQueue(label:"popback.ar.frames",qos:.userInitiated)
    private let available = DispatchSemaphore(value:1)
    private let context = CIContext(options:[.cacheIntermediates:false])
    private var converted: CVPixelBuffer?
    private var flip = false
    private var interfaceFlipped = false
    func rotateWorld(_ reversed: Bool) { queue.async { self.interfaceFlipped = reversed } }
    #endif
    private var detector = PersonDetector()
    private var nextDetectorReset = 0.0
    private let barcode = VNDetectBarcodesRequest()
    private var mode = Mode.idle
    private var singlePlayer = false
    private var configured = false
    private var lastFrame = 0.0
    private var pressure = 0
    private var lightweight = false
    private var waitingForFrame = false
    private var generation = 0
    private var orientation: CGFloat = 0
    private var requested = false

    private var scanID = 0
    private var frameScanID = 0

    private var acceptAfter = -Double.infinity
    func resumeTracking() {
        scanID += 1
        let id = scanID, start = GameClock.now
        queue.async {
            self.frameScanID = id
            self.acceptAfter = start
            #if !targetEnvironment(simulator)
            self.cover.reset()
            #endif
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

    func start(_ next: Mode, singlePlayer: Bool = false) {
        requested = true
        generation += 1
        // stop() invalidates callbacks from the QR scanner. Start a fresh stream
        // immediately, including practice guests that never enter duel warm-up.
        resumeTracking()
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
                    self.singlePlayer = singlePlayer
                    self.light = LowLight()
                    self.waitingForFrame = true
                    self.lastFrame = 0
                    #if !targetEnvironment(simulator)
                    if next == .aim && ARWorldTrackingConfiguration.isSupported {
                        if self.session.isRunning { self.session.stopRunning() }
                        let config = ARWorldTrackingConfiguration()
                        config.planeDetection = [.horizontal,.vertical]
                        if ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) {
                            config.frameSemantics.insert(.sceneDepth)
                        }
                        self.world.delegateQueue = self.incoming
                        self.world.delegate = self
                        self.world.run(config,options:[.resetTracking,.removeExistingAnchors])
                        return
                    }
                    #endif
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
            #if !targetEnvironment(simulator)
            self.world.pause()
            self.world.delegate = nil
            self.cover.reset()
            self.converted = nil
            #endif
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
                DispatchQueue.main.async { self.onError("ไม่พบกล้องหลัง กรุณาใช้อุปกรณ์จริง") }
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
        let interval = (mode == .scan || thermal == .serious || thermal == .critical) ? 0.075 : 0.030
        guard mode != .idle, now - lastFrame >= interval,
              let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        let captured = now-max(0,CMClockGetTime(CMClockGetHostTimeClock()).seconds-pts)
        process(pixels,now:now,captured:captured,room:nil,depth:nil)
    }

    private func process(_ pixels: CVPixelBuffer, now: Double, captured: Double, room: RoomPose?, depth: CVPixelBuffer?, estimate: CoverEstimate? = nil) {
        guard mode != .aim || captured > acceptAfter else { return }
        guard CVPixelBufferGetPixelFormatType(pixels) == kCVPixelFormatType_32BGRA || mode == .scan else {
            let id = frameScanID
            DispatchQueue.main.async {
                if self.requested && id == self.scanID { self.onSight(.unavailable,nil) }
            }
            return
        }
        if waitingForFrame {
            if mode == .aim { detector.prepare(pixels) }
            waitingForFrame = false
            let id = frameScanID
            DispatchQueue.main.async {
                guard self.requested else { return }
                if self.scanID == id { self.onReady() }
                else { self.queue.async { self.waitingForFrame = true } }
            }
        }
        lastFrame = now
        autoreleasepool {
            if mode == .scan {
                let handler = VNImageRequestHandler(cvPixelBuffer:pixels,orientation:.up)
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
            checkLight(pixels,now)
            var pose = room
            let id = frameScanID
            var current = detector.detect(pixels,captured:captured,singlePlayer:singlePlayer)
            if let estimate, CACurrentMediaTime()-estimate.camera.time <= 0.18,
               estimate.coversPlayer(current) { current.zone = .miss }
            // Hysteresis avoids reallocating the input on every slow exposure.
            let age=GameClock.now-captured
            pressure=min(30,max(0,pressure+(age>0.145 ? 4 : age<0.085 ? -1 : 0)))
            if pressure>=24 { lightweight=true }
            if pressure==0 { lightweight=false }
            // Recreate a failed Vision session without disconnecting from the room.
            if current.analysisFailed && now >= nextDetectorReset {
                detector = PersonDetector()
                nextDetectorReset = now + 2
            }
            #if !targetEnvironment(simulator)
            if let point = current.shoulder, let depth {
                pose?.torso = RoomSpace.chestDepth(shoulder:point,span:current.span,aspect:current.aspect) { x,y in
                    DepthMap.read(depth,x:x,y:y,flip:flip)
                }
            }
            #endif
            let geometry = pose
            DispatchQueue.main.async {
                if id == self.scanID && self.requested { self.onSight(current,geometry) }
            }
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
    let duel: Bool
    func makeUIView(context: Context) -> UIView {
        #if !targetEnvironment(simulator)
        if duel && ARWorldTrackingConfiguration.isSupported {
            let view = WorldFeed(frame:.zero)
            lens.renderView = view
            view.session = lens.world
            view.lens = lens
            view.automaticallyUpdatesLighting = false
            return view
        }
        #endif
        let view = Feed()
        view.lens = lens
        view.preview.videoGravity = .resizeAspectFill
        view.preview.session = lens.session
        return view
    }
    func updateUIView(_ view: UIView, context: Context) {
        if ready { (view as? Feed)?.rotate() }
    }
}

#if !targetEnvironment(simulator)
private final class WorldFeed: ARSCNView {
    weak var lens: Lens?
    override func layoutSubviews() {
        super.layoutSubviews()
        if let orientation = window?.windowScene?.interfaceOrientation {
            lens?.rotateWorld(orientation == .landscapeLeft)
        }
    }
}

enum DepthMap {
    static func isFloat(_ map: CVPixelBuffer) -> Bool {
        let format = CVPixelBufferGetPixelFormatType(map)
        return format == kCVPixelFormatType_DepthFloat32 || format == kCVPixelFormatType_OneComponent32Float
    }

    // Reject holes and isolated edge pixels. Depth is measured along the camera axis.
    static func read(_ map: CVPixelBuffer?, x: CGFloat = 0.5, y: CGFloat = 0.5, flip: Bool = false) -> Double? {
        guard let map, isFloat(map),
              CVPixelBufferLockBaseAddress(map,.readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(map,.readOnly) }
        guard let bytes = CVPixelBufferGetBaseAddress(map)?.assumingMemoryBound(to:Float.self) else { return nil }
        let w = CVPixelBufferGetWidth(map), h = CVPixelBufferGetHeight(map)
        let u = Int((flip ? 1-x : x)*CGFloat(w)), v = Int((flip ? 1-y : y)*CGFloat(h))
        let stride = CVPixelBufferGetBytesPerRow(map)/4
        guard u>0, u<w-1, v>0, v<h-1 else { return nil }
        var samples = [Float]()
        for row in v-1...v+1 {
            for col in u-1...u+1 {
                let z = bytes[row*stride+col]
                if z.isFinite && z>0.05 && z<12 { samples.append(z) }
            }
        }
        return samples.count < 5 ? nil : Double(samples.sorted()[samples.count/2])
    }
}

extension Lens: ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        // ARKit needs its buffers back. Never queue a second frame behind Vision.
        guard available.wait(timeout:.now()) == .success else { return }
        queue.async { [self] in
            defer { available.signal() }
            worldFrame(session,frame)
        }
    }

    private func worldFrame(_ session: ARSession,_ frame: ARFrame) {
        guard mode == .aim else { return }
        let now = GameClock.now
        let thermal = ProcessInfo.processInfo.thermalState
        guard now-lastFrame >= ((thermal == .critical || thermal == .serious) ? 0.075 : 0.030) else { return }
        let captured = now - max(0,CACurrentMediaTime()-frame.timestamp)
        // Keep one downsampled BGRA buffer. No ARFrames are retained by the UI or network.
        flip = ExposureOrientation.inverted(upY:frame.camera.transform.columns.1.y,fallback:interfaceFlipped)
        let source = CIImage(cvPixelBuffer:frame.capturedImage).oriented(flip ? .down : .up)
        let edge:CGFloat = lightweight || thermal == .serious || thermal == .critical ? 720 : 960
        let scale = min(1,edge/source.extent.width)
        let w = Int(source.extent.width*scale), h = Int(source.extent.height*scale)
        if converted == nil || CVPixelBufferGetWidth(converted!) != w || CVPixelBufferGetHeight(converted!) != h {
            CVPixelBufferCreate(nil,w,h,kCVPixelFormatType_32BGRA,
                                [kCVPixelBufferIOSurfacePropertiesKey:[:] as NSDictionary] as CFDictionary,&converted)
        }
        guard let image = converted else { return }
        context.render(source.transformed(by:CGAffineTransform(scaleX:scale,y:scale)),to:image)
        let camera = frame.camera
        let eye = camera.transform.columns.3, back = camera.transform.columns.2
        let depth = frame.sceneDepth?.depthMap
        let tracked: Bool
        if case .normal = camera.trackingState { tracked = true } else { tracked = false }
        var front = DepthMap.read(depth)
        if front == nil && tracked {
            let query = ARRaycastQuery(origin:SIMD3(eye.x,eye.y,eye.z),direction:SIMD3(-back.x,-back.y,-back.z),
                                       allowing:.existingPlaneGeometry,alignment:.any)
            if let wall = session.raycast(query).first {
                front = Double(simd_distance(wall.worldTransform.columns.3,eye))
            }
        }
        let pose = RoomPose(x:Double(eye.x),y:Double(eye.y),z:Double(eye.z),
                            yaw:atan2(-Double(back.x),Double(back.z)),
                            focal:Double(camera.intrinsics.columns.0.x)/Double(camera.imageResolution.width),
                            front:front,tracked:tracked)
        let estimate: CoverEstimate?
        if tracked && pressure < 24 && depth == nil {
            estimate = cover.read(frame,playerFlip:flip)
        } else {
            cover.reset()
            estimate = nil
        }
        process(image,now:now,captured:captured,room:pose,depth:depth,estimate:estimate)
    }
    func sessionWasInterrupted(_ session: ARSession) {
        queue.async { self.waitingForFrame = true }
        DispatchQueue.main.async { if self.requested { self.onInterrupted() } }
    }
    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async { if self.requested { self.onError("เปิด AR ไม่ได้ ลองเข้าห้องใหม่") } }
    }
}
#endif


// Only an accepted miss can leave a mark. Capture the world transform at the
// trigger, before network latency or recoil changes the camera direction.
final class SurfaceMarks {
    struct Sample {
        var transform: simd_float4x4?
        var time: Double
    }
    private var pending=[Sample]()
    private var decals=[SCNNode]()

    func clear() {
        pending.removeAll()
        decals.forEach { $0.removeFromParentNode() }
        decals.removeAll()
    }

    func aim(_ view:SCNView?, clearSight:Bool, weapon:Weapon, remaining:Int, allowDepth:Bool=true) {
        let now=CACurrentMediaTime()
        pending.removeAll { now-$0.time>1 }
        guard pending.count<remaining else { return }
        var hit:simd_float4x4?
        #if !targetEnvironment(simulator)
        if let view=view as? ARSCNView, clearSight, weapon.group < 6, let frame=view.session.currentFrame,
           case .normal=frame.camera.trackingState, CACurrentMediaTime()-frame.timestamp<0.25 {
            let transform=frame.camera.transform
            let eye=transform.columns.3
            let center=CGPoint(x:view.bounds.midX,y:view.bounds.midY)
            if let ray=view.raycastQuery(from:center,allowing:.existingPlaneGeometry,alignment:.any),
               let surface=view.session.raycast(ray).first {
                hit=surface.worldTransform
            }
            if allowDepth, let distance=DepthMap.read(frame.sceneDepth?.depthMap), (0.22...12).contains(distance) {
                let depth=Float(distance)
                if hit == nil || simd_distance(hit!.columns.3,eye)>depth+0.06 {
                    // A nearer depth sample can be furniture or a small object.
                    var object=transform
                    object.columns.3=eye-transform.columns.2*depth
                    object.columns.1=transform.columns.2
                    object.columns.2 = -transform.columns.1
                    hit=object
                }
            }
            if let surface=hit {
                let range=simd_distance(surface.columns.3,eye)
                if !(0.22...12).contains(range) { hit=nil }
            }
        }
        #endif
        pending.append(Sample(transform:hit,time:now))
    }

    func confirm(_ view:SCNView?, miss:Bool, weapon:Weapon) {
        guard !pending.isEmpty else { return }
        let sample=pending.removeFirst()
        guard miss, weapon.group < 6, CACurrentMediaTime()-sample.time<1,
              let view, let pose=sample.transform else { return }
        let size:CGFloat = weapon.group == 3 ? 0.035 : weapon.long ? 0.024 : 0.021
        let quad=SCNPlane(width:size,height:size)
        let mat=SCNMaterial()
        mat.diffuse.contents=Self.texture
        mat.isDoubleSided=true
        mat.lightingModel = .constant
        mat.writesToDepthBuffer=false
        quad.materials=[mat]
        let mount=SCNNode()
        mount.simdTransform=pose
        let scar=SCNNode(geometry:quad)
        scar.eulerAngles.x = -.pi/2
        scar.eulerAngles.z = Float.random(in:0...(2 * .pi))
        mount.addChildNode(scar)
        mount.isHidden=true
        view.scene?.rootNode.addChildNode(mount)
        decals.removeAll { $0.parent == nil }
        if decals.count>=40 { decals.removeFirst().removeFromParentNode() }
        decals.append(mount)
        let spark=SCNNode(geometry:SCNSphere(radius:0.004))
        spark.geometry?.firstMaterial?.emission.contents=UIColor.orange
        mount.addChildNode(spark)
        mount.runAction(.sequence([.wait(duration:weapon.flight),.unhide(),.wait(duration:0.055),
            .run { _ in spark.removeFromParentNode() },.wait(duration:26),.fadeOut(duration:2),.removeFromParentNode()]))
    }

    private static let texture:UIImage = UIGraphicsImageRenderer(size:CGSize(width:96,height:96)).image { renderer in
        let ctx=renderer.cgContext
        ctx.translateBy(x:48,y:48)
        for (radius,shade,alpha) in [(40.0,0.04,0.14),(31,0.15,0.36),(24,0.72,0.65),(19,0.08,0.97),(12,0.02,1)] {
            ctx.setFillColor(UIColor(white:shade,alpha:alpha).cgColor)
            ctx.beginPath()
            for i in 0...36 {
                let angle=Double(i)*Double.pi/18
                let r=radius*(0.91+0.10*sin(angle*13)+0.08*cos(angle*7))
                let pt=CGPoint(x:cos(angle)*r,y:sin(angle)*r)
                if i==0 { ctx.move(to:pt) } else { ctx.addLine(to:pt) }
            }
            ctx.fillPath()
        }
    }
}
