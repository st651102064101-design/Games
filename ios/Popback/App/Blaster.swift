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
    var paused=false
    var time:Double=0

    final class Rig {
        let model = SCNNode()
        let cell = SCNNode()
        let slide = SCNNode()
        let scene = SCNScene()
        let camera = SCNNode()
        let rack = SCNNode()
        var lastEvent: Double = 0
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
        private static func surface(_ mat:SCNMaterial, _ color: SIMD3<Float>, _ pattern:Int, _ repeatU:Float = 1) {
            mat.name = "\(color.x),\(color.y),\(color.z)"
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
            mat.diffuse.contents = image
            mat.diffuse.wrapS = .repeat
            mat.diffuse.wrapT = .repeat
            mat.diffuse.mipFilter = .linear
            mat.diffuse.contentsTransform = SCNMatrix4MakeScale(.init(repeatU),1,1)
        }

        func stance(_ aim:Bool) {
            aimed = aim
            model.childNode(withName:"front",recursively:true)?.isHidden = !aim
            if weapon.lob {
                rack.position = SCNVector3(0.29,-0.24,-1.41)
                rack.eulerAngles = SCNVector3(0,0.18,-0.22)
            } else if rifle {
                rack.position = aim ? SCNVector3(0,-0.222,-1.60) : SCNVector3(0.45,-0.273,-1.50)
                rack.eulerAngles = aim ? SCNVector3(0,0,0) : SCNVector3(0.074,0.265,0.049)
            } else {
                rack.position = aim ? SCNVector3(0,-0.17,-1.36) : SCNVector3(0.302,-0.20,-1.405)
                rack.eulerAngles = aim ? SCNVector3Zero : SCNVector3(0.077,0.337,0.055)
            }
        }
        init(carbine: Bool = false, item:Weapon? = nil, kitOnly:Bool = false) {
            weapon = item ?? (carbine ? .rifle : .pistol)
            rifle = carbine
            let base = scene.rootNode
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 52
            camera.camera?.projectionDirection = .vertical
            camera.camera?.zNear = 0.04
            base.addChildNode(camera)
            base.addChildNode(rack)
            if weapon.rigged {
                let pistol=Sidearm(compact:weapon == .compact)
                sidearm=pistol
                segments=pistol.segments
                base.addChildNode(pistol.root)
            } else {
                makeLongGunOrGrenade(carbine,kitOnly:kitOnly)
            }
            showAmmo(weapon.capacity)
            addLights(base)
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
            stance(false)
        }

        // The packed body is shared byte for byte with the Android OpenGL
        // renderer. SceneKit needs float positions and normals on input.
        private func attachWeapon() {
            #if os(macOS)
            let url=URL(fileURLWithPath:"../ios/Popback/Resources/Sidearm/Armory/\(weapon.rawValue).pbw")
            #else
            let url=Bundle.main.bundleURL.appendingPathComponent("Sidearm/Armory/\(weapon.rawValue).pbw")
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
                    let target=joints[Int(raw[offset+12])]!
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
                    Self.surface(material,color,finish==5 ? 2:finish==7 ? 3:0)
                    let triangles=SCNGeometryElement(data:data.subdata(in:offset..<offset+2*indices),
                                                     primitiveType:.triangles,primitiveCount:indices/3,bytesPerIndex:2)
                    offset += 2*indices
                    let geo=SCNGeometry(sources:[SCNGeometrySource(vertices:p),SCNGeometrySource(normals:n),
                                                 SCNGeometrySource(textureCoordinates:uv)],elements:[triangles])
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

        // The Android renderer follows these same keyframes.
        func pose(at time:Double, reload:Bool) {
            func smooth(_ a:Double,_ b:Double) -> Float {
                let t=Float(max(0,min(1,(time-a)/(b-a))))
                return t*t*(3-2*t)
            }
            let tilt:Float = reload ? smooth(0,0.24)-smooth(0.57,0.89) : 0
            let drop:Float = reload ? smooth(0.12,0.36)-smooth(0.42,0.60) : 0
            let hand:Float = reload ? smooth(0.025,0.22)-smooth(0.61,0.83) : 0
            let snap:Float = reload ? smooth(0.55,0.60)-smooth(0.6,0.67) : 0
            var kick:Float = reload ? 0 : smooth(0,0.052)-1.13*smooth(0.052,0.16)+0.13*smooth(0.16,0.27)
            if rifle { kick *= 0.68 }
            let slideKick:Float = reload ? 0 : smooth(0,0.048)-smooth(0.048,0.133)
            model.simdPosition = V(0.139*tilt,0.142*tilt+0.022*snap+0.017*kick,0.058*kick-0.233*tilt)
            model.simdEulerAngles = V(0.045*tilt+0.106*kick,0.45*tilt+0.009*kick,0.21*tilt+0.018*kick)
            cell.simdPosition = V(0,-0.385*drop,0.114*drop)
            support.simdPosition = V(-0.056*hand,-0.247*hand-0.352*drop,(rifle ? 0.598:0.139)*hand+0.11*drop)
            support.simdEulerAngles = V(0.04*hand,-0.21*hand,0.18*hand)
            slide.simdPosition = V(0,0,0.088*slideKick)
            finger.simdPosition = V(-0.005*slideKick,-0.006*slideKick,0.054*slideKick)
            if weapon.lob {
                let wind = smooth(0,0.13)-smooth(0.13,0.25)
                let reach = smooth(0.13,0.27)-smooth(0.31,0.79)
                model.simdPosition=V(0.14*wind-0.23*reach,0.24*reach-0.12*wind,-0.68*reach)
                model.simdEulerAngles=V(0.36*wind-0.46*reach,0,-0.22*reach)
                thrown.isHidden=time>=0.21 && time<0.72
            }
        }
        private typealias V = SIMD3<Float>
        func launch() {
            let lob = weapon.lob
            let start = sidearm?.muzzle ?? model.simdConvertPosition(lob ? V(0,-0.08,0.13) : V(0,0.03,rifle ? -1.338:-0.45),to:nil)
            if !lob {
                let flare=SCNNode(geometry:SCNSphere(radius:rifle ? 0.066:0.047))
                flare.geometry?.firstMaterial?.lightingModel = .constant
                flare.geometry?.firstMaterial?.diffuse.contents=UIColor(red:1,green:0.84,blue:0.46,alpha:0.95)
                flare.simdPosition=start
                flare.simdScale=V(1,1,1.85)
                let lamp=SCNLight()
                lamp.type = .omni
                lamp.color=UIColor.orange
                lamp.intensity=230
                lamp.attenuationEndDistance=1.2
                flare.light=lamp
                scene.rootNode.addChildNode(flare)
                flare.runAction(.sequence([.fadeOut(duration:0.048),.removeFromParentNode()]))
            }
            let geo = SCNCapsule(capRadius:lob ? 0.115:0.012,height:lob ? 0.31:0.21)
            let material=SCNMaterial()
            material.diffuse.contents = lob ? UIColor.darkGray:UIColor.white
            material.emission.contents = lob ? UIColor(white:0.12,alpha:1):UIColor.orange
            geo.materials=[material]
            let bullet=SCNNode(geometry:geo)
            bullet.isHidden=true
            scene.rootNode.addChildNode(bullet)
            let duration:Double=lob ? 0.44:0.14
            let travel=SCNAction.customAction(duration:duration) { n,t in
                let f = Float(Double(t)/duration)
                n.isHidden=false
                n.simdPosition=start*(1-f)+V(0,lob ? 2.7*f*(1-f):0,-7*f)
                n.simdEulerAngles.x=lob ? 10*f:Float.pi/2
            }
            bullet.runAction(.sequence([.wait(duration:lob ? 0.21:0),travel,.removeFromParentNode()]))
        }
        func animate(reload: Bool) {
            model.removeAction(forKey:"change")
            let duration = reload ? weapon.reload : (weapon.lob ? 0.82:0.27)
            let animation = SCNAction.customAction(duration:duration) { [weak self] _, elapsed in
                self?.pose(at:Double(elapsed)*(reload ? 0.9/duration : 1),reload:reload)
            }
            model.runAction(animation,forKey:"change")
        }
    }
    func makeCoordinator() -> Rig { Rig(carbine:carbine,item:weapon) }
    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scene = context.coordinator.scene
        view.pointOfView = context.coordinator.camera
        view.antialiasingMode = .multisampling2X
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view: SCNView, context: Context) {
        let rig = context.coordinator
        rig.showAmmo(ammo)
        if let pistol=rig.sidearm {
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
            pistol.update(now:time,walking:walking,aimed:aiming,paused:paused,
                          reduced:reducedMotion,shot:shot,reload:reload,duration:weapon.reload)
            if shot && !reducedMotion { rig.launch() }
            SCNTransaction.commit()
            return
        }
        if rig.aimed != aiming {
            SCNTransaction.begin()
            SCNTransaction.animationDuration = reducedMotion ? 0 : 0.13
            rig.stance(aiming)
            SCNTransaction.commit()
        }
        guard stamp > rig.lastEvent else { return }
        rig.lastEvent = stamp
        guard !reducedMotion else { return }
        switch event {
        case .fire(let who, _):
            if who == side {
                rig.launch()
                rig.animate(reload:ammo==0 && !weapon.lob)
            }
        case .reload(let who):
            if who == side { rig.animate(reload: true) }
        default: break
        }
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
