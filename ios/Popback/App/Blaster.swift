import SceneKit
import SwiftUI

// Camera-space model with an independently animated slide and magazine.
struct Blaster: UIViewRepresentable {
    var ammo: Int
    var event: Effect?
    var stamp: Double
    var side: Side
    var reducedMotion: Bool
    var carbine = false
    var aiming = false
    var weapon = Weapon.pistol
    var walking=false
    var inspect=0
    var sprint=false
    var paused=false
    var deviceRoll: Float = 0
    var time:Double=0

    // Two simulators share a GPU. Leave time for the camera sample after a tap.
    #if targetEnvironment(simulator)
    static let frameInterval=1.0/20
    #else
    static let frameInterval=1.0/60
    #endif
    final class Rig {
        let model = SCNNode()
        let cell = SCNNode()
        let slide = SCNNode()
        let scene = SCNScene()
        let camera = SCNNode()
        let rack = SCNNode()
        let bank = SCNNode()
        var lastEvent: Double = 0
        #if canImport(UIKit)
        private var lastFrame:Double?
        private var budgetPressure=0
        private var scaled=false
        var nextPose = -Double.infinity
        // SwiftUI creates a new rig on each weapon change. Carry recent
        // pressure across swaps instead of repeatedly allocating MSAA buffers.
        private static var scaledUntil: Double = 0
        func configureQuality(_ view: SCNView) {
            #if targetEnvironment(simulator)
            // Two full SceneKit scenes share the Mac GPU during local play.
            scaled = true
            view.preferredFramesPerSecond = 20
            view.contentScaleFactor = 0.75
            view.antialiasingMode = .none
            #else
            // The transparent full-screen layer is expensive on tablet GPUs.
            // Limit its fill rate independently from tracking and input.
            scaled = GameClock.now < Self.scaledUntil || UIDevice.current.userInterfaceIdiom == .pad ||
                ProcessInfo.processInfo.thermalState != .nominal
            view.preferredFramesPerSecond = scaled ? 30 : 60
            view.antialiasingMode = scaled ? .none : .multisampling2X
            if scaled { view.contentScaleFactor=max(1,view.contentScaleFactor*0.65) }
            #endif
        }

        // Preserve the full geometry, camera and controls. Reduce only the
        // model layer after repeated late frames, once per equipped rig.
        func checkFrameBudget(_ view:SCNView, now:Double, paused:Bool) {
            guard !scaled else { return }
            defer { lastFrame=paused ? nil:now }
            guard !paused, let previous=lastFrame, now>previous else { return }
            let dt=now-previous
            budgetPressure=max(0,budgetPressure+(dt>0.12 ? 3 : dt>0.042 ? 1 : -1))
            guard budgetPressure>=8 || ProcessInfo.processInfo.thermalState != .nominal else { return }
            Self.scaledUntil = GameClock.now + 60
            configureQuality(view)
        }
        #endif
        var sidearm: Sidearm?

        let support = SCNNode()
        let finger = SCNNode()
        let thrown = SCNNode()
        let rotor = SCNNode()
        let pump = SCNNode()
        let hinge = SCNNode()
        let wheel = SCNNode()
        let weapon: Weapon
        let rifle: Bool
        var aimed = false
        private var motion:WeaponMotion
        private(set) var segments=[SCNNode]()
        private var displayed = -1

        func showAmmo(_ value:Int) {
            guard !segments.isEmpty, displayed != value else { return }
            displayed=value
            let amount=max(0,min(value,99))
            let mask=FieldKit.masks[amount/10] | (FieldKit.masks[amount%10]<<7)
            let color:UIColor
            switch weapon.ammoBand(amount) {
            case 0: color=UIColor(red:1,green:0.19,blue:0.16,alpha:1)
            case 1: color=UIColor(red:1,green:0.52,blue:0.08,alpha:1)
            case 2: color=UIColor(red:1,green:0.89,blue:0.19,alpha:1)
            default: color=UIColor(red:0.28,green:1,blue:0.57,alpha:1)
            }
            SCNTransaction.begin()
            SCNTransaction.disableActions=true
            segments.first?.geometry?.firstMaterial?.diffuse.contents=color
            for (index,segment) in segments.enumerated() {
                segment.isHidden=(mask & (1<<index)) == 0
            }
            SCNTransaction.commit()
        }

        // Deterministic weave, pebble leather and brushed finish, tiled in UV space.
        // Materials and actual geometry are shared by both rendering paths.
        private static let textures: NSCache<NSString,CGImage> = {
            let cache=NSCache<NSString,CGImage>()
            cache.totalCostLimit=8*1024*1024
            return cache
        }()

        private static func surface(_ mat:SCNMaterial, _ color: SIMD3<Float>, _ pattern:Int, _ repeatU:Float = 1) {
            mat.name = "\(color.x),\(color.y),\(color.z)"
            let key="\(pattern)/\(color)" as NSString
            if let image=textures.object(forKey:key) {
                mat.diffuse.contents=image
            } else {
                let image=makeTexture(color,pattern)
                textures.setObject(image,forKey:key,cost:image.bytesPerRow*image.height)
                mat.diffuse.contents=image
            }
            mat.diffuse.wrapS = .repeat
            mat.diffuse.wrapT = .repeat
            mat.diffuse.mipFilter = .linear
            mat.diffuse.contentsTransform = SCNMatrix4MakeScale(.init(repeatU),1,1)
        }

        private static func makeTexture(_ color:SIMD3<Float>,_ pattern:Int) -> CGImage {
            let w = 256
            var buffer = [UInt8](repeating:255,count:w*w*4)
            var seed = UInt32(1729)
            for y in 0..<w {
                var grain:Float = 0
                for x in 0..<w {
                    seed = seed &* 1664525 &+ 1013904223
                    let noise = Float((seed>>17)&32767)/32767-0.5
                    grain = grain*0.83+noise*0.17
                    let a = Float(x), b = Float(y)
                    let diagonal = cos((a+b)*Float.pi/4) * sin((a-b)*Float.pi/4)
                    var tone:Float
                    if pattern == 0 {
                        tone = 1+0.32*noise+0.15*diagonal+0.2*grain
                        if y%24 < 2 && x%24 < 2 { tone *= 0.42 }
                    } else if pattern == 1 {
                        tone = 1+0.21*noise+0.24*diagonal+0.09*cos(a*Float.pi/8)
                        if x%32 == 0 || y%32 == 0 { tone *= 0.73 }
                    } else {
                        tone = 1+0.11*noise+0.32*grain+0.065*cos(2.45*b)
                    }
                    if pattern == 3 {
                        let ring = sin(b*0.72+sin(a*0.06+b*0.124)*1.15+sin(a*0.009)*4.1)
                        tone = 0.97+0.21*noise+0.16*grain+0.12*ring+0.07*cos(2.1*b+ring)
                    }
                    if pattern == 2 {
                        let streak = (x+7*y+19*(y/12))%181
                        if streak < 2 && y%47 < 11 { tone += 0.55 }
                    }
                    let index = (y*w+x)*4
                    for k in 0...2 { buffer[index+k] = UInt8(clamping:Int(color[k]*tone*255)) }
                }
            }
            let provider = CGDataProvider(data:Data(buffer) as CFData)!
            let image = CGImage(width:w,height:w,bitsPerComponent:8,bitsPerPixel:32,bytesPerRow:w*4,
                                space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGBitmapInfo(rawValue:CGImageAlphaInfo.noneSkipLast.rawValue),
                                provider:provider,decode:nil,shouldInterpolate:true,intent:.defaultIntent)!
            return image
        }

        func stance(_ aim:Bool) { align(aim ? 1:0) }
        private func align(_ fraction:Float) {
            let hip=1-fraction
            let sighted=fraction>=0.94
            if aimed != sighted {
                model.childNode(withName:"front",recursively:true)?.isHidden = !sighted
                aimed=sighted
            }
            if weapon.lob {
                rack.simdPosition = V(0.29,-0.24,-1.41)
                rack.simdEulerAngles = V(0,0.18,-0.22)
            } else if rifle {
                rack.simdPosition = V(0.45*hip,-0.222-0.051*hip,-1.60+0.10*hip)
                rack.simdEulerAngles = V(0.074,0.265,0.049)*hip
            } else {
                rack.simdPosition = V(0.302*hip,-0.17-0.03*hip,-1.36-0.045*hip)
                rack.simdEulerAngles = V(0.077,0.337,0.055)*hip
            }
        }
        init(carbine: Bool = false, item:Weapon? = nil, kitOnly:Bool = false) {
            weapon = item ?? (carbine ? .rifle : .pistol)
            motion = WeaponMotion(weapon)
            rifle = carbine
            let base = scene.rootNode
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 52
            camera.camera?.projectionDirection = .vertical
            camera.camera?.zNear = 0.04
            base.addChildNode(camera)
            base.addChildNode(bank)
            bank.addChildNode(rack)
            if weapon.rigged {
                let pistol=Sidearm(compact:weapon == .compact,rotary:weapon == .mini)
                sidearm=pistol
                segments=pistol.segments
                bank.addChildNode(pistol.root)
            } else {
                makeLongGunOrGrenade(carbine,kitOnly:kitOnly)
            }
            showAmmo(weapon.capacity)
            addLights(base)
            // Allocate the projectile ring and light before the first shot.
            // No file reads or mesh cloning on the hot input path.
            if !kitOnly { prepareShots() }
        }
        private func makeLongGunOrGrenade(_ carbine:Bool,kitOnly:Bool) {
            stance(false)
            rack.addChildNode(model)
            model.addChildNode(cell)
            model.addChildNode(slide)
            func paint(_ color: UIColor, gloss: CGFloat = 0.3) -> SCNMaterial {
                let material = SCNMaterial()
                material.lightingModel = .blinn
                material.diffuse.contents = color
                material.specular.contents = UIColor(white: gloss, alpha: 1)
                material.shininess = 0.48
                return material
            }
            // Sleeves and gloves are part of the moving rig. Each tapered section
            // has an independent axis, so the wrist follows the magazine on reload.
            let leather = paint(UIColor(red:0.092,green:0.105,blue:0.124,alpha:1),gloss:0.29)
            let pad = paint(UIColor(red:0.153,green:0.167,blue:0.18,alpha:1),gloss:0.2)
            Self.surface(leather,SIMD3(0.165,0.175,0.198),0,2.0)
            Self.surface(pad,SIMD3(0.26,0.268,0.28),1,1.6)
            model.addChildNode(support)
            typealias V = SIMD3<Float>
            func limb(_ parent:SCNNode, _ mat:SCNMaterial, _ start:V, _ end:V, _ r:Float, _ tip:Float) {
                let delta = end-start
                let geo = SCNCone(topRadius:CGFloat(tip),bottomRadius:CGFloat(r),height:CGFloat(simd_length(delta)))
                geo.radialSegmentCount = 28
                geo.materials = [mat]
                let node = SCNNode(geometry:geo)
                node.simdOrientation = simd_quatf(from:V(0,1,0),to:simd_normalize(delta))
                node.simdPosition = (start+end)/2
                parent.addChildNode(node)
            }
            func rounded(_ parent:SCNNode, _ mat:SCNMaterial, _ at:V, _ size:V, _ lean:Float = 0) {
                let geo = SCNSphere(radius:1)
                geo.segmentCount = 24
                geo.materials = [mat]
                let n = SCNNode(geometry:geo)
                n.simdScale = size
                n.simdPosition = at
                n.simdEulerAngles.z = lean
                parent.addChildNode(n)
            }
            FieldKit.firingHand(model)
            if !weapon.lob {
                FieldKit.leftGrip(support,long:carbine)
            }
            for j in 0..<3 {
                let f=Float(j)
                rounded(model,leather,V(0.079,-0.221-f*0.074,0.149+f*0.019),V(0.069,0.043,0.132),0.09)
            }
            if !weapon.lob { FieldKit.rightThumb(model) }
            model.addChildNode(finger)
            rounded(finger,leather,V(0.101,-0.153,0.040),V(0.041,0.039,0.124))
            limb(finger,leather,V(0.102,-0.152,-0.048),V(0.046,-0.163,-0.082),0.039,0.035)
            limb(finger,pad,V(0.046,-0.163,-0.082),V(0.008,-0.17,-0.031),0.036,0.031)
            for group in [thrown,rotor,pump,hinge,wheel] { model.addChildNode(group) }
            if !kitOnly { attachWeapon() }
            if weapon.lob {
                support.isHidden = true
            } else {
                let mount = rifle || weapon.action == "wheel" ? model:slide
                segments=FieldKit.receiver(mount,long:rifle,scoped:weapon.scoped)
            }
            aimed=true
            stance(false)
        }

        // The packed body is shared byte for byte with the Android OpenGL
        // renderer. SceneKit needs float positions and normals on input.
        private func attachWeapon() {
            attachMesh("Armory/\(weapon.rawValue)")
        }
        private func attachMesh(_ path:String,to destination:SCNNode?=nil) {
            #if os(macOS)
            let url=URL(fileURLWithPath:"../ios/Popback/Resources/Sidearm/\(path).pbw")
            #else
            let url=Bundle.main.bundleURL.appendingPathComponent("Sidearm/\(path).pbw")
            #endif
            let data=try! Data(contentsOf:url,options:.mappedIfSafe)
            let joints:[Int:SCNNode]=[0:model,1:slide,2:support,3:cell,4:finger,5:thrown,
                                      36:rotor,37:pump,38:hinge,39:wheel]
            data.withUnsafeBytes { raw in
                var offset=0
                func word() -> Int {
                    defer { offset += 4 }
                    return Int(raw.loadUnaligned(fromByteOffset:offset,as:UInt32.self))
                }
                let count=word()
                for _ in 0..<count {
                    let vertices=word(), indices=word()
                    let target=destination ?? joints[Int(raw[offset+12])]!
                    let finish=raw[offset+13]
                    var p=[SCNVector3](), n=[SCNVector3](), uv=[CGPoint]()
                    p.reserveCapacity(vertices)
                    n.reserveCapacity(vertices)
                    uv.reserveCapacity(vertices)
                    var color=V.zero
                    for _ in 0..<vertices {
                        func pos(_ k:Int) -> Float {
                            Float(raw.loadUnaligned(fromByteOffset:offset+2*k,as:Int16.self))/16000
                        }
                        func normal(_ k:Int) -> Float { Float(Int8(bitPattern:raw[offset+6+k]))/127 }
                        let x=pos(0), y=pos(1), z=pos(2)
                        p.append(SCNVector3(x,y,z))
                        n.append(SCNVector3(normal(0),normal(1),normal(2)))
                        color += V(Float(raw[offset+9]),Float(raw[offset+10]),Float(raw[offset+11]))
                        uv.append(CGPoint(x:Double(z+x*0.77)*1.84,y:Double(y+x*0.37)*2.51))
                        offset += 18
                    }
                    color /= Float(vertices)*255
                    let material=SCNMaterial()
                    material.lightingModel = .blinn
                    material.shininess = finish==5 ? 0.47:0.24
                    material.specular.contents=UIColor(white:finish==5 ? 0.34:0.089,alpha:1)
                    if destination == nil {
                        Self.surface(material,color,finish==5 ? 2:finish==7 ? 3:0)
                    } else {
                        let tint=UIColor(red:CGFloat(color.x),green:CGFloat(color.y),blue:CGFloat(color.z),alpha:1)
                        material.diffuse.contents=tint
                        if finish>=8 {
                            material.lightingModel = .constant
                            material.writesToDepthBuffer=false
                            material.blendMode = .alpha
                            material.transparency=finish==8 ? 0.85:1
                            if finish==10 {
                                material.diffuse.contents=UIColor.white
                                material.isDoubleSided=true
                            }
                        }
                    }
                    let triangles=SCNGeometryElement(data:data.subdata(in:offset..<offset+2*indices),
                                                     primitiveType:.triangles,primitiveCount:indices/3,bytesPerIndex:2)
                    offset += 2*indices
                    var sources=[SCNGeometrySource(vertices:p),SCNGeometrySource(normals:n),
                                 SCNGeometrySource(textureCoordinates:uv)]
                    if finish==10 {
                        let colors=p.map { v -> SIMD4<Float> in
                            let r=min(1,Float(hypot(v.x,v.y))/0.235)
                            return SIMD4(1,0.48,0.088,0.57*(1-r)*(1-r))
                        }
                        let pixels=colors.withUnsafeBytes { Data($0) }
                        sources.append(SCNGeometrySource(data:pixels,semantic:.color,vectorCount:vertices,
                                       usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,
                                       dataOffset:0,dataStride:16))
                    }
                    let geo=SCNGeometry(sources:sources,elements:[triangles])
                    geo.materials=[material]
                    target.addChildNode(SCNNode(geometry:geo))
                }
                precondition(offset==raw.count)
            }
        }

        private func addLights(_ base:SCNNode) {
            func light(_ type: SCNLight.LightType, _ strength: CGFloat, _ pos: SCNVector3, _ hue: UIColor) {
                let n = SCNNode()
                let source = SCNLight()
                source.type = type
                source.intensity = strength
                source.color = hue
                n.light = source
                n.position = pos
                base.addChildNode(n)
            }
            light(.omni,320,SCNVector3(-1.6,0.65,-2.2),UIColor(red:1,green:0.84,blue:0.65,alpha:1))
            light(.ambient,640,SCNVector3Zero,.white)
            light(.omni,630,SCNVector3(-1.4,1.9,0.15),UIColor(red:1,green:0.91,blue:0.8,alpha:1))
            light(.omni,410,SCNVector3(1.8,1.2,-2),UIColor(red:0.72,green:0.83,blue:1,alpha:1))
        }

        // The pose channels come from the same time-sampled tracks as GLES.
        func pose(at time:Double, reload:Bool) {
            let t=reload ? time*weapon.reload/0.9 : time
            sample(reload ? .reload:.fire,at:t)
        }
        func sample(_ clip:WeaponMotion.Clip,at time:Double) {
            motion.sample(clip,at:time)
            applyPose(hide:weapon.lob && clip == .fire && time>=0.21 && time<0.76)
        }
        private func applyPose(hide:Bool) {
            let f=motion.values
            model.simdPosition=V(f[0],f[1],f[2])
            model.simdEulerAngles=V(f[3],f[4],f[5])
            support.simdPosition=V(f[6],f[7],f[8])
            support.simdEulerAngles=V(f[9],f[10],f[11])
            let pivot:Float = weapon.action=="wheel" ? -0.002:-0.102
            wheel.simdPosition=V(f[12]+pivot*sin(f[19]),pivot*(1-cos(f[19])),0)
            wheel.simdEulerAngles.z=f[19]
            cell.simdPosition=V(f[12],f[13],f[14])
            if weapon == .rpg { cell.isHidden=f[14] < -0.74 }
            slide.simdPosition=V(0,0,f[15])
            slide.simdEulerAngles.z=f[20]
            finger.simdPosition=V(-0.005,-0.006,0.054)*f[16]
            rotor.simdEulerAngles.z=motion.spin
            pump.simdPosition.z=f[17]
            let c=cos(f[18]),s=sin(f[18])
            hinge.simdEulerAngles.x=f[18]
            hinge.simdPosition=V(0,-0.06*(1-c)-0.26*s,-0.26*(1-c)+0.06*s)
            thrown.isHidden=hide
        }
        func update(now:Double,walking:Bool,aiming:Bool,paused:Bool,reduced:Bool,shot:Bool,reload:Bool,ammo:Int) {
            motion.update(now:now,walking:walking,aimed:aiming,paused:paused,
                          reduced:reduced,shot:shot,reload:reload && !weapon.lob)
            align(motion.sight)
            applyPose(hide:weapon.lob && ammo==0 && (reduced || motion.shotAge>=0.21))
        }
        private typealias V = SIMD3<Float>
        // Each shot owns its own flight so a second recoil cannot teleport
        // the casing or tracer already in the air. Nodes and meshes are reused.
        private final class Flight {
            let projectile: SCNNode
            let casing: SCNNode?
            var age=10.0
            var muzzle=V.zero, port=V.zero
            var released=false, ejected=false
            var seed:Float=0
            init(_ projectile:SCNNode,_ casing:SCNNode?) {
                self.projectile=projectile
                self.casing=casing
            }
        }
        private var flights=[Flight]()
        private var nextSlot=0, volley=0
        private var lastTick:Double?
        private let fireball=SCNNode()
        private var flashTime=10.0
        private var flashAngle:Float=0
        private var lamp:SCNLight?
        private var caseDelay:Double {
            switch weapon.action {
            case "bolt": return 0.385
            case "pump": return 0.255
            case "wheel","coach","cylinder","tube","rocket": return -1
            default: return weapon.lob ? -1:0.027
            }
        }
        private var muzzle:V {
            if let pistol=sidearm { return pistol.muzzle }
            let y:Float=weapon.group==6 ? 0.012 : weapon.long ? 0.03:0.042
            return model.simdConvertPosition(weapon.lob ? V(0,-0.08,0.13):V(0,y,-weapon.muzzle),to:nil)
        }
        private var port:V {
            sidearm?.ejection ?? model.simdConvertPosition(V(0.101,0.039,rifle ? -0.15:-0.061),to:nil)
        }
        private func prepareShots() {
            guard flights.isEmpty else { return }
            let bullet=SCNNode(), casing=SCNNode()
            if weapon.lob {
                let copy=thrown.clone()
                copy.isHidden=false
                copy.simdPosition=V(0,0.08,-0.13)
                bullet.addChildNode(copy)
            } else {
                if weapon == .rpg {
                    let rocket=cell.clone()
                    rocket.isHidden=false
                    rocket.simdPosition=V(0,-0.012,weapon.muzzle)
                    bullet.addChildNode(rocket)
                } else {
                    attachMesh("Effects/tracer",to:bullet)
                }
                if caseDelay>=0 {
                    let shell=weapon.group==3 ? 2:weapon.group<2 ? 0:1
                    attachMesh("Effects/case\(shell)",to:casing)
                }
                let style=weapon.group==3 || weapon.group==5 ? 1:weapon.group==6 || weapon.group==4 ? 2:0
                attachMesh("Effects/flare\(style)",to:fireball)
                fireball.isHidden=true
                let light=SCNLight()
                light.type = .omni
                light.color=UIColor.orange
                light.attenuationEndDistance=1.25
                light.intensity=0
                fireball.light=light
                lamp=light
                scene.rootNode.addChildNode(fireball)
            }
            for _ in 0..<(weapon.lob ? 1:10) {
                let shot=Flight(bullet.clone(),caseDelay<0 ? nil:casing.clone())
                shot.projectile.isHidden=true
                shot.casing?.isHidden=true
                scene.rootNode.addChildNode(shot.projectile)
                if let shell=shot.casing { scene.rootNode.addChildNode(shell) }
                flights.append(shot)
            }
        }
        func prewarm(in view:SCNView) {
            guard let first = flights.first else { return }
            // Clones share geometry and materials. Preparing one copy is
            // sufficient for the entire ring, including the first ejection.
            var resources = [fireball,first.projectile]
            if let shell = first.casing { resources.append(shell) }
            view.prepare(resources,completionHandler:nil)
        }
        func launch() {
            let shot=flights[nextSlot]
            nextSlot=(nextSlot+1)%flights.count
            volley=(volley+1)%71
            shot.age=0
            shot.released=false
            shot.ejected=false
            shot.seed=sin(Float(volley)*3.9711)
            shot.casing?.isHidden=true
            if !weapon.lob {
                flashTime=0
                flashAngle=shot.seed*0.69
            }
        }

        func effects(now:Double,shot:Bool,paused:Bool,reduced:Bool) {
            let dt=paused ? 0:min(0.25,max(0,now-(lastTick ?? now)))
            lastTick=now
            if reduced || paused {
                fireball.isHidden=true
                lamp?.intensity=0
                for f in flights where f.age<10 {
                    f.casing?.isHidden=true
                    f.projectile.isHidden=true
                    f.age=10
                }
                flashTime=10
                return
            }
            flashTime+=dt
            for f in flights where f.age<10 { f.age+=dt }
            if shot { launch() }
            if let lamp {
                let glow=Float(max(0,1-flashTime/0.058))
                if glow>0 {
                    let scale=(rifle ? 1.33:0.98)*(0.42+0.58*glow)
                    fireball.isHidden=false
                    // The flame follows recoil. Only the projectile keeps its
                    // original launch point after it leaves the moving barrel.
                    fireball.simdPosition=muzzle
                    fireball.simdEulerAngles=V(0,0,flashAngle)
                    fireball.simdScale=V(repeating:scale)
                    fireball.opacity=CGFloat(glow)
                    lamp.intensity=CGFloat(205*glow)
                } else if !fireball.isHidden {
                    fireball.isHidden=true
                    lamp.intensity=0
                }
            }
            let lob=weapon.lob
            for f in flights where f.age<10 {
                let t=Float((f.age-(lob ? 0.21:0))/(lob ? 0.44:0.14))
                if t>=0 && t<=1 {
                    if !f.released { f.muzzle=muzzle; f.released=true }
                    let p=f.projectile
                    p.isHidden=false
                    p.simdPosition=f.muzzle*(1-t)+V(0,lob ? 2.7*t*(1-t):0,-7*t)
                    if lob { p.simdEulerAngles=V(10*t,3*t,2*t) }
                    else { p.simdOrientation=simd_quatf(from:V(0,0,-1),to:simd_normalize(V(0,0,-7)-f.muzzle)) }
                    if !lob { p.simdScale=V(repeating:weapon.group==6 && weapon != .rpg ? 3:1) }
                } else { f.projectile.isHidden=true }
                let age=Float(f.age-caseDelay)
                if let shell=f.casing, age>=0 {
                    if !f.ejected { f.port=port; f.ejected=true }
                    shell.isHidden=age>0.46
                    shell.simdPosition=f.port+V((2.38+f.seed*0.39)*age,(2.16+f.seed*0.39-8*age)*age,
                                              (0.57+0.24*f.seed)*age)
                    shell.simdEulerAngles=V(age*15,age*27,age*17+f.seed)
                }
                if f.age>max(weapon.flight,caseDelay+0.46) { f.age=10 }
            }
        }
    }
    func makeCoordinator() -> Rig { Rig(carbine:carbine,item:weapon) }
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.camera
        context.coordinator.configureQuality(view)
        view.isUserInteractionEnabled = false
        context.coordinator.prewarm(in:view)
        return view
    }
    func updateUIView(_ view: SCNView, context: Context) {
        let rig = context.coordinator
        // Sensor and network updates also invalidate SwiftUI outside the animation
        // timeline. Coalesce redundant scene mutations without skipping fire events.
        if !paused && stamp<=rig.lastEvent && time<rig.nextPose { return }
        rig.nextPose=time+0.8/Double(max(view.preferredFramesPerSecond,1))
        rig.checkFrameBudget(view,now:time,paused:paused)
        rig.showAmmo(ammo)
        var shot=false, reload=false
        if stamp > rig.lastEvent {
            rig.lastEvent=stamp
            switch event {
            case .fire(let who, _) where who == side:
                shot=true
                reload=ammo==0
            case .reload(let who) where who == side: reload=true
            default: break
            }
        }
        SCNTransaction.begin()
        SCNTransaction.disableActions=true
        rig.scene.isPaused=paused
        // Rotate about the optical axis. The rig, muzzle and ammo counter bank
        // together, while the camera and projectiles already in flight stay put.
        let strength: Float = aiming ? 0.55 : 1
        rig.bank.simdEulerAngles.z = paused || reducedMotion ? 0 : deviceRoll*strength
        if let pistol=rig.sidearm {
            pistol.update(now:time,walking:walking,aimed:aiming,paused:paused,
                          reduced:reducedMotion,shot:shot,reload:reload,duration:weapon.reload,inspect:inspect,sprint:sprint)
        } else {
            rig.update(now:time,walking:walking,aiming:aiming,paused:paused,
                       reduced:reducedMotion,shot:shot,reload:reload,ammo:ammo)
        }
        rig.effects(now:time,shot:shot,paused:paused,reduced:reducedMotion)
        SCNTransaction.commit()
    }
}

// Shared AR practice opponent. The Android mesh is exported from this hierarchy.
enum DroneModel {
    static func build() -> SCNNode {
        let hull = SCNNode()
        hull.name = "aircraft"
        hull.eulerAngles = SCNVector3(0.12,0.43,-0.04)
        func finish(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ glow: Bool = false) -> SCNMaterial {
            let m = SCNMaterial()
            m.diffuse.contents = UIColor(red:r,green:g,blue:b,alpha:1)
            m.lightingModel = glow ? .constant : .blinn
            m.specular.contents = UIColor(white:0.30,alpha:1)
            m.shininess = 0.48
            return m
        }
        let olive = finish(0.27,0.25,0.155)
        let bronze = finish(0.39,0.345,0.211)
        let shade = finish(0.20,0.18,0.11)
        let black = finish(0.065,0.066,0.075)
        let gunmetal = finish(0.14,0.145,0.16)
        let glass = finish(0.065,0.14,0.20)
        glass.specular.contents = UIColor.white
        let green = finish(0.3,1,0.62,true)
        let blur = finish(0.08,0.08,0.09)
        blur.name = "blur"
        blur.transparency = 0.16
        blur.isDoubleSided = true
        blur.writesToDepthBuffer = false
        @discardableResult
        func part(_ shape: SCNGeometry, _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float,
                  _ parent: SCNNode? = nil) -> SCNNode {
            if let cylinder=shape as? SCNCylinder { cylinder.radialSegmentCount = 16 }
            if let sphere=shape as? SCNSphere { sphere.segmentCount = 18 }
            shape.materials = [m]
            let node = SCNNode(geometry:shape)
            node.position = SCNVector3(x,y,z)
            (parent ?? hull).addChildNode(node)
            return node
        }
        @discardableResult
        func box(_ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float,
                 _ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ parent: SCNNode? = nil) -> SCNNode {
            let shape = SCNBox(width:w,height:h,length:d,chamferRadius:min(w,h,d)*0.2)
            return part(shape,m,x,y,z,parent)
        }
        typealias V = SIMD3<Float>
        func tube(_ m:SCNMaterial, _ a:V, _ b:V, _ radius:CGFloat) {
            let center=(a+b)/2
            let shape=SCNCylinder(radius:radius,height:CGFloat(simd_length(b-a)))
            let rod=part(shape,m,center.x,center.y,center.z)
            rod.simdOrientation=simd_quatf(from:V(0,1,0),to:simd_normalize(b-a))
        }
        // Armoured fairing and belly. The UV islands follow the panel lines
        // of the reference, with separate hard points, vents and motor cables.
        let skin=FieldKit.finish(true)
        typealias R=FieldKit.Rim
        box(shade,0,0.02,0,0.155,0.051,0.093)
        box(olive,0,0.042,0,0.191,0.051,0.105)
        box(gunmetal,0,0.003,0,0.143,0.009,0.087)
        box(black,0.009,0.069,0,0.143,0.009,0.081)
        box(olive,0.002,0.076,0,0.136,0.012,0.073)
        box(bronze,-0.029,0.083,-0.006,0.059,0.005,0.043)
        part(SCNCone(topRadius:0.003,bottomRadius:0.007,height:0.026),black,0.044,0.088,0)
        part(SCNCylinder(radius:0.015,height:0.007),gunmetal,0.044,0.104,0)
        for s: Float in [-1,1] {
            let panel=SCNNode()
            panel.simdEulerAngles.y=s>0 ? 0:Float.pi
            hull.addChildNode(panel)
            FieldKit.bezel(panel,V(0,0.042,0.053),[
                R(0.098,0.026,0.009,-0.018),R(0.098,0.026,0.009,0),
                R(0.094,0.022,0.006,0.005)
            ],SIMD4(497,207,54,12),material:skin,closed:true)
            box(black,-0.071,0.044,s*0.058,0.026,0.016,0.003)
            for k in 0..<3 {
                box(olive,-0.08+Float(k)*0.009,0.044,s*0.06,0.003,0.016,0.002)
            }
            for x:Float in [-0.04,0.064,0.08] {
                part(SCNCylinder(radius:0.004,height:0.004),gunmetal,x,0.04,s*0.058).simdEulerAngles.x = .pi/2
            }
            let front=V(0.098*s,0.038,0)
            box(olive,front.x,front.y,0,0.019,0.047,0.091).simdEulerAngles.z = -s*0.24
            for b: Float in [-1,1] {
                let x = 0.183*s, z = 0.105*b
                let armRoot=V(s*0.052,0.045,b*0.037), mount=V(x,0.051,z)
                tube(olive,armRoot,mount,0.011)
                tube(bronze,armRoot+V(0,0.008,0),mount+V(0,0.008,0),0.004)
                tube(gunmetal,armRoot-V(0,0.01,0),mount-V(0,0.01,0),0.0035)
                let wire=V(x*0.72,0.017,z*0.87)
                tube(black,V(s*0.07,0.014,b*0.034),wire,0.00165)
                tube(black,wire,V(x,0.036,z),0.00165)
                part(SCNCylinder(radius:0.016,height:0.054),black,x,0.068,z)
                for y:Float in [0.039,0.061,0.084] {
                    part(SCNCylinder(radius:0.019,height:0.006),gunmetal,x,y,z)
                }
                part(SCNCylinder(radius:0.022,height:0.014),olive,x,0.05,z)
                part(SCNCylinder(radius:0.009,height:0.015),black,x,0.031,z)
                part(SCNCylinder(radius:0.011,height:0.009),gunmetal,x,0.102,z)
                box(green,x,0.05,z+0.022,0.006,0.006,0.002)

                // Form each knee from two bends so the foot stays vertical.
                let strut=[V(0.026*s,0.002,0.025*b),V(0.066*s,-0.039,0.041*b),
                           V(0.071*s,-0.049,0.045*b),V(0.074*s,-0.064,0.046*b),
                           V(0.078*s,-0.132,0.048*b)]
                for j in 0..<strut.count-1 {
                    tube(j==0 ? olive:bronze,strut[j],strut[j+1],0.0059)
                }
                part(SCNCylinder(radius:0.010,height:0.008),black,s*0.078,-0.132,b*0.048)
            }
        }

        // The articulated optical unit is also the emitter in solo play.
        part(SCNCylinder(radius:0.031,height:0.016),black,0,-0.012,0)
        part(SCNCylinder(radius:0.023,height:0.01),gunmetal,0,-0.024,0)
        for s:Float in [-1,1] {
            tube(black,V(s*0.017,-0.023,0),V(s*0.026,-0.077,0),0.006)
        }
        let prop=SCNNode()
        prop.simdPosition=V(0,-0.081,0)
        prop.name="turret"
        hull.addChildNode(prop)
        let muzzle=SCNNode()
        muzzle.name="muzzle"
        muzzle.simdPosition=V(-0.046,0,0)
        prop.addChildNode(muzzle)
        part(SCNSphere(radius:0.03),black,0,0,0,prop).simdScale=V(1,1.08,1.04)
        part(SCNSphere(radius:0.015),gunmetal,0,-0.03,0,prop)
        func optics(_ m:SCNMaterial, _ radius:CGFloat, _ x:Float) {
            part(SCNCylinder(radius:radius,height:0.007),m,x,0,0,prop).simdEulerAngles.z = .pi/2
        }
        optics(gunmetal,0.024,-0.022)
        optics(black,0.021,-0.029)
        optics(bronze,0.017,-0.034)
        optics(gunmetal,0.015,-0.036)
        part(SCNSphere(radius:0.012),glass,-0.037,0,0,prop).simdScale=V(0.65,1,1)
        part(SCNSphere(radius:0.0038),finish(0.63,0.77,0.82,true),-0.043,0.004,0.003,prop)

        // Keep translucent rotor sweeps last in the shared draw stream.
        var sweeps=[SCNNode]()
        for s:Float in [-1,1] {
            for b:Float in [-1,1] {
                let x=0.183*s, z=0.105*b
                let rotor=part(SCNCylinder(radius:0.008,height:0.011),black,x,0.096,z)
                rotor.name = s*b>0 ? "cw" : "ccw"
                for end:Float in [-1,1] {
                    let blade=part(SCNSphere(radius:0.046),gunmetal,end*0.046,0,0,rotor)
                    blade.simdScale=V(1,0.029,0.123)
                    blade.simdEulerAngles.x=0.16
                }
                // Use a single fan so opacity doesn't double at the rim.
                var fan=FieldKit.Mesh()
                fan.point(.zero,V(0,1,0),0,0)
                for k in 0..<44 {
                    let angle=2*Float.pi*Float(k)/44
                    fan.point(V(cos(angle)*0.093,0,sin(angle)*0.093),V(0,1,0),0,0)
                    fan.triangles.append(contentsOf:[0,Int32(1+(k+1)%44),Int32(1+k)])
                }
                let hub=SCNNode()
                hub.simdPosition=V(x,0.096,z)
                fan.attach(hub,blur)
                sweeps.append(hub)
            }
        }
        for hub in sweeps { hull.addChildNode(hub) }
        return hull
    }

    static func spin(_ hull: SCNNode, _ angle: Float) {
        for rotor in hull.childNodes {
            if rotor.name == "cw" { rotor.simdEulerAngles.y = angle }
            if rotor.name == "ccw" { rotor.simdEulerAngles.y = -angle + 0.8 }
        }
    }
}
