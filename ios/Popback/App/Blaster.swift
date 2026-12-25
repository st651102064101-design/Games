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

    final class Rig {
        let model = SCNNode()
        let cell = SCNNode()
        let slide = SCNNode()
        let scene = SCNScene()
        let camera = SCNNode()
        let rack = SCNNode()
        var lastEvent: Double = 0

        let support = SCNNode()
        let finger = SCNNode()
        let thrown = SCNNode()
        let weapon: Weapon
        let rifle: Bool
        var aimed = false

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
            if weapon == .grenade {
                rack.position = SCNVector3(0.29,-0.24,-1.41)
                rack.eulerAngles = SCNVector3(0,0.18,-0.22)
            } else if rifle {
                rack.position = aim ? SCNVector3(0,-0.222,-1.63) : SCNVector3(0.289,-0.30,-1.72)
                rack.eulerAngles = aim ? SCNVector3(0,0,0) : SCNVector3(0.061,0.239,0.016)
            } else {
                rack.position = aim ? SCNVector3(0,-0.131,-1.295) : SCNVector3(0.191,-0.183,-1.48)
                rack.eulerAngles = aim ? SCNVector3(0,0,0) : SCNVector3(0.048,0.218,-0.024)
            }
        }
        init(carbine: Bool = false, item:Weapon? = nil) {
            weapon = item ?? (carbine ? .rifle : .pistol)
            rifle = carbine
            let base = scene.rootNode
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 52
            camera.camera?.projectionDirection = .vertical
            camera.camera?.zNear = 0.04
            base.addChildNode(camera)
            base.addChildNode(rack)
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
            let steel = paint(UIColor(red:0.20,green:0.215,blue:0.235,alpha:1),gloss:0.55)
            let carbon = paint(UIColor(white:0.095,alpha:1),gloss:0.17)
            let polymer = paint(UIColor(white:0.145,alpha:1),gloss:0.22)
            let grooves = paint(UIColor(white:0.04,alpha:1),gloss:0.08)
            let machined = paint(UIColor(white:0.31,alpha:1),gloss:0.60)
            Self.surface(steel,SIMD3(0.255,0.275,0.31),2)
            Self.surface(polymer,SIMD3(0.17,0.18,0.195),0)
            let white = paint(.white)
            let dot = paint(UIColor(red:0.76,green:1,blue:0.38,alpha:1))
            dot.lightingModel = .constant

            @discardableResult
            func block(_ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float,
                       _ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ bevel: CGFloat = 0.004,
                       _ parent: SCNNode? = nil) -> SCNNode {
                let geo = SCNBox(width: w, height: h, length: d, chamferRadius: bevel)
                geo.chamferSegmentCount = 3
                geo.materials = [m]
                let n = SCNNode(geometry: geo)
                n.position = SCNVector3(x,y,z)
                (parent ?? model).addChildNode(n)
                return n
            }
            func disc(_ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float, _ radius: CGFloat) {
                let cylinder = SCNCylinder(radius:radius,height:0.004)
                cylinder.materials = [m]
                let n = SCNNode(geometry:cylinder)
                n.eulerAngles.x = .pi/2
                n.position = SCNVector3(x,y,z)
                slide.addChildNode(n)
            }

            let bronze = paint(UIColor(red:0.57,green:0.36,blue:0.16,alpha:1),gloss:0.57)
            if weapon != .grenade {
                let barrel=SCNCylinder(radius:carbine ? 0.043:0.032,height:carbine ? 0.105:0.055)
                barrel.materials=[grooves]
                let muzzle=SCNNode(geometry:barrel)
                muzzle.simdEulerAngles.x = .pi/2
                muzzle.simdPosition=SIMD3(0,0.03,carbine ? -1.108:-0.425)
                model.addChildNode(muzzle)
                // Three planes of satin steel catch the cool skylight along the slide.
                block(grooves,0,-0.046,-0.04,0.144,0.024,0.752,0.006)
                block(steel,0,0.022,-0.041,0.155,0.132,0.792,0.018,slide)
                block(steel,0,0.077,-0.041,0.122,0.028,0.768,0.011,slide)
                block(carbon,0,0.015,0.352,0.119,0.116,0.018,0.009,slide)
                block(grooves,0,0.018,0.361,0.093,0.09,0.008,0.004,slide)
                block(steel,0,0.018,0.365,0.083,0.081,0.007,0.003,slide)
                for j in 0..<6 {
                    block(carbon,0,-0.009+Float(j)*0.011,0.369,0.077,0.004,0.003,0.001,slide)
                }
                block(grooves,0.013,0.088,0.005,0.105,0.012,0.173,0.005,slide)
                block(machined,0.014,0.09,0.002,0.094,0.009,0.151,0.004,slide)
                block(carbon,0,0.098,0.277,0.134,0.021,0.081,0.005,slide)
                for s: Float in [-1,1] {
                    block(carbon,0.042*s,0.117,0.288,0.048,0.043,0.053,0.006,slide)
                    disc(white,0.042*s,0.121,0.315,0.009)
                    block(machined,s*0.076,-0.029,-0.041,0.002,0.003,0.737,0.001,slide)
                    for j in 0..<14 {
                        let start: Float = j < 6 ? -0.373 : 0.144
                        let z = start + Float(j < 6 ? j : j-6)*0.023
                        block(grooves,s*0.077,0.023,z,0.005,0.094,0.013,0.002,slide).eulerAngles.x = -0.23
                        block(steel,s*0.08,0.023,z+0.009,0.006,0.094,0.007,0.002,slide).eulerAngles.x = -0.23
                    }
                }
                block(carbon,0,0.108,-0.379,0.025,0.045,0.061,0.005,slide)
                disc(dot,0,0.118,-0.348,0.009)

                // Edge rails, dovetail, rear fasteners and copper witness marks.
                for side:Float in [-1,1] {
                    block(machined,side*0.068,0.082,-0.043,0.004,0.006,0.723,0.002,slide)
                    block(steel,side*0.058,0.016,0.365,0.008,0.084,0.008,0.002,slide)
                    disc(machined,side*0.032,0.046,0.369,0.008)
                    block(grooves,side*0.032,0.046,0.372,0.011,0.003,0.002,0.001,slide).eulerAngles.z = 0.52
                }
                block(bronze,0,0.048,0.374,0.014,0.013,0.004,0.002,slide)
                block(steel,0,-0.040,0.363,0.132,0.013,0.018,0.004,slide)
                for j in 0..<8 {
                    block(carbon,0,0.091,0.101+Float(j)*0.014,0.07,0.002,0.005,0.001,slide)
                }
                // Polymer frame, open guard and curved inset trigger.
                block(polymer,0,-0.09,-0.028,0.155,0.079,0.758,0.014)
                block(carbon,0,-0.137,-0.278,0.142,0.033,0.257,0.008)
                for j in 0..<4 {
                    block(grooves,0,-0.145,-0.367+Float(j)*0.052,0.146,0.016,0.022)
                }
                block(polymer,0,-0.183,-0.133,0.096,0.137,0.038,0.013).eulerAngles.x = 0.15
                block(polymer,0,-0.246,0.0,0.097,0.034,0.268,0.013).eulerAngles.x = 0.055
                block(carbon,0,-0.158,0.028,0.044,0.091,0.037,0.01).eulerAngles.x = -0.3
                block(carbon,0,-0.207,0.025,0.044,0.065,0.028,0.01).eulerAngles.x = 0.72
                block(grooves,0,-0.18,0.008,0.012,0.067,0.02,0.005)
                block(polymer,0,-0.13,0.22,0.166,0.098,0.291,0.033)
                let grip = SCNNode()
                grip.position = SCNVector3(0,-0.344,0.273)
                grip.eulerAngles.x = -0.29
                model.addChildNode(grip)
                block(polymer,0,0,0,0.17,0.46,0.234,0.046,grip)
                block(carbon,0,-0.019,0.091,0.142,0.39,0.071,0.032,grip)
                for j in 0..<22 {
                    block(polymer,0,-0.193+Float(j)*0.016,0.126,0.087,0.007,0.006,0.002,grip)
                }
                for s: Float in [-1,1] {
                    block(carbon,0.082*s,-0.025,0,0.013,0.35,0.156,0.006,grip)
                    for j in 0..<18 {
                        block(polymer,0.089*s,-0.176+Float(j)*0.017,0,0.007,0.008,0.133,0.003,grip).eulerAngles.x = 0.16
                    }
                    block(steel,s*0.083,-0.084,0.126,0.017,0.025,0.115,0.006)
                    block(carbon,s*0.089,-0.084,0.16,0.023,0.034,0.054,0.005)
                    block(steel,s*0.082,-0.091,-0.027,0.016,0.037,0.057,0.004)
                    block(carbon,s*0.083,-0.199,0.133,0.022,0.044,0.057,0.01).eulerAngles.x = -0.29
                }
                block(steel,0,-0.418,0.297,0.118,0.328,0.162,0.012,cell).eulerAngles.x = -0.29
                block(carbon,0,-0.574,0.341,0.182,0.048,0.248,0.018,cell).eulerAngles.x = -0.29
            }
            // Sleeves and gloves are part of the moving rig. Each tapered section
            // has an independent axis, so the wrist follows the magazine on reload.
            let leather = paint(UIColor(red:0.092,green:0.105,blue:0.124,alpha:1),gloss:0.29)
            let pad = paint(UIColor(red:0.153,green:0.167,blue:0.18,alpha:1),gloss:0.2)
            let cloth = paint(UIColor(red:0.24,green:0.295,blue:0.307,alpha:1),gloss:0.08)
            let seam = paint(UIColor(red:0.16,green:0.193,blue:0.201,alpha:1),gloss:0.09)
            let sand = paint(UIColor(red:0.56,green:0.47,blue:0.32,alpha:1),gloss:0.18)
            let liner = paint(UIColor(red:0.34,green:0.30,blue:0.22,alpha:1),gloss:0.13)
            Self.surface(leather,SIMD3(0.165,0.175,0.198),0,2.0)
            Self.surface(pad,SIMD3(0.26,0.268,0.28),1,1.6)
            Self.surface(sand,SIMD3(0.51,0.433,0.33),2)
            let gloveStitch = paint(UIColor(red:0.36,green:0.37,blue:0.36,alpha:1),gloss:0.1)
            let clothSand = paint(.white,gloss:0.11)
            Self.surface(cloth,SIMD3(0.20,0.275,0.31),1,2.6)
            Self.surface(clothSand,SIMD3(0.44,0.38,0.28),1,2.5)
            if weapon == .m16 { Self.surface(sand,SIMD3(0.16,0.19,0.18),2) }
            if weapon == .smg { Self.surface(sand,SIMD3(0.215,0.24,0.285),2) }
            if weapon == .shotgun { Self.surface(sand,SIMD3(0.37,0.21,0.135),1) }
            if weapon == .compact { Self.surface(steel,SIMD3(0.48,0.5,0.53),2); slide.simdScale.z = 0.87 }
            let textile = carbine ? clothSand : cloth
            let fold = carbine ? liner : seam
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
            // Anatomical cross-sections, with a continuous wrist and eased cuff.
            // Work in the plane perpendicular to the arm axis, with creases in the cloth.
            func loft(_ parent:SCNNode, _ mat:SCNMaterial, _ sections:[(V,Float,Float)], _ folds:Bool = false) {
                let around = 40
                var vertices = [SCNVector3](), normals = [SCNVector3](), uv = [CGPoint](), indices = [Int32]()
                let axis = simd_normalize(sections.last!.0 - sections.first!.0)
                let east = simd_normalize(simd_cross(V(0,1,0),axis))
                let up = simd_normalize(simd_cross(axis,east))
                for (i,ring) in sections.enumerated() {
                    for j in 0...around {
                        let t = Float(j)*2*Float.pi/Float(around)
                        let ripple = sin(t*3+Float(i)*0.63)*0.045+cos(t*5-Float(i)*0.91)*0.025
                        let dx = sin(t)*ring.1, dy = cos(t)*ring.2
                        let v = ring.0 + (east*dx+up*dy)*(folds ? (1+ripple) : 1)
                        vertices.append(SCNVector3(v))
                        uv.append(CGPoint(x:Double(j)/Double(around),y:Double(i)/Double(sections.count-1)))
                        if j<around && i<sections.count-1 {
                            let k = Int32(i*(around+1)+j), l = k+Int32(around+1)
                            indices.append(contentsOf:[k,l,k+1,k+1,l,l+1])
                        }
                    }
                }
                for i in sections.indices {
                    let first=i*(around+1)
                    for j in 0...around {
                        let next=vertices[first+(j+1)%around], prior=vertices[first+(j+around-1)%around]
                        let back=vertices[max(0,i-1)*(around+1)+j], fore=vertices[min(i+1,sections.count-1)*(around+1)+j]
                        let n = simd_normalize(simd_cross(V(fore)-V(back),V(next)-V(prior)))
                        normals.append(SCNVector3(n))
                    }
                }
                let geo = SCNGeometry(sources:[SCNGeometrySource(vertices:vertices),SCNGeometrySource(normals:normals),
                                                SCNGeometrySource(textureCoordinates:uv)],
                                      elements:[SCNGeometryElement(indices:indices,primitiveType:.triangles)])
                geo.materials = [mat]
                parent.addChildNode(SCNNode(geometry:geo))
            }
            func arm(_ parent:SCNNode, _ wrist:V, _ elbow:V) {
                let axis=simd_normalize(elbow-wrist)
                func pt(_ t:Float) -> V { wrist+axis*t }
                loft(parent,leather,[(pt(-0.14),0.134,0.152),(pt(-0.065),0.156,0.149),(pt(0.024),0.146,0.127),
                                     (pt(0.082),0.148,0.13),(pt(0.16),0.16,0.135)])
                for i in 0..<4 {
                    let f = 0.018+Float(i)*0.01
                    limb(parent,carbon,pt(f),pt(f+0.006),0.149,0.15)
                }
                limb(parent,grooves,pt(0.06),pt(0.158),0.164,0.163)
                limb(parent,pad,pt(0.073),pt(0.143),0.168,0.167)
                for off:Float in [0.077,0.134] { limb(parent,gloveStitch,pt(off),pt(off+0.003),0.169,0.169) }
                limb(parent,fold,pt(0.146),pt(0.194),0.171,0.178)
                var sleeve = [(V,Float,Float)]()
                for j in 0...26 {
                    let n=Float(j)
                    let dist:Float=0.165+n*0.033
                    let radius:Float=0.178+0.075*dist+sin(n*1.86)*0.011
                    sleeve.append((pt(dist),radius,radius*0.94))
                }
                sleeve.append((elbow,0.258,0.23))
                loft(parent,textile,sleeve,true)
            }
            // Back of the firing hand curves around the tang, covering the grip.
            let right = V(0.148,-0.384,0.482)
            arm(model,right,V(0.90,-1.17,1.26))
            loft(model,leather,[(V(0.064,-0.246,0.16),0.127,0.127),
                                (V(0.066,-0.254,0.255),0.174,0.15),
                                (V(0.075,-0.251,0.326),0.194,0.164),
                                (V(0.094,-0.267,0.398),0.199,0.176),
                                (V(0.12,-0.304,0.46),0.172,0.159),
                                (right,0.147,0.126),(right+V(0.066,-0.068,0.079),0.14,0.12)])
            // Overlapping thumb panels, reinforced welts and two lines of saddle stitch.
            rounded(model,leather,V(0.048,-0.207,0.401),V(0.154,0.100,0.099),0.17)
            rounded(model,pad,V(-0.051,-0.181,0.376),V(0.084,0.062,0.103),0.28)
            for i in 0..<14 {
                let t = Float(i)/14
                let v = V(0.013+0.173*t,-0.226-0.127*t,0.484+0.041*t)
                limb(model,gloveStitch,v,v+V(0.008,-0.006,0.002),0.0025,0.0025)
            }
            for j in 0..<4 {
                let t=Float(j)
                let n=block(pad,0.145+t*0.009,-0.216-0.031*t,0.483+0.012*t,0.119,0.024,0.014,0.007)
                n.eulerAngles=SCNVector3(-0.35,0.22,-0.5)
            }
            rounded(model,leather,V(-0.059,-0.194,0.34),V(0.085,0.073,0.092),0.28)
            for j in 0..<3 {
                let t=Float(j)
                limb(model,pad,V(-0.103,-0.171-t*0.017,0.416),V(-0.074,-0.193-t*0.017,0.465),0.008,0.012)
            }
            for j in 0..<3 {
                let x = Float(j)*0.048
                let line=block(pad,0.105+x,-0.145-x*0.3,0.407-x*0.06,0.037,0.03,0.123,0.012)
                line.eulerAngles = SCNVector3(0.53,0.24,-0.27)
            }
            for j in 0..<13 {
                let t = Float(j)/12
                let v=V(-0.07+0.144*t,-0.174-0.112*t,0.476+0.04*t)
                limb(model,gloveStitch,v,v+V(0.007,-0.006,0.002),0.0023,0.0023)
            }
            for j in 0..<3 {
                let f = Float(j)
                rounded(model,leather,V(0.096,-0.227-f*0.078,0.154+f*0.022),V(0.078,0.049,0.125),0.06)
                rounded(model,pad,V(0.145,-0.22-f*0.077,0.185+f*0.022),V(0.04,0.033,0.077))
            }
            // Segmented wrist protection and inset seams seen from the player's eye.
            for j in 0..<6 {
                let t=Float(j)/5
                let v=V(0.13+0.17*t,-0.26-0.16*t,0.58+0.17*t)
                let panel=block(pad,v.x,v.y,v.z,0.20,0.025,0.038,0.012)
                panel.simdEulerAngles=V(0.74,-0.42,0.28)
                for k in 0..<8 {
                    let q=Float(k)/7
                    let p=v+V(0.155*q-0.08,0.05*q-0.012,0.065*q-0.017)
                    limb(model,gloveStitch,p,p+V(0.01,0.004,0.005),0.0024,0.0024)
                }
            }
            model.addChildNode(finger)
            rounded(finger,leather,V(0.101,-0.153,0.040),V(0.041,0.039,0.124))
            limb(finger,leather,V(0.102,-0.152,-0.048),V(0.046,-0.163,-0.082),0.039,0.035)
            limb(finger,pad,V(0.046,-0.163,-0.082),V(0.008,-0.17,-0.031),0.036,0.031)
            rounded(model,leather,V(-0.104,-0.208,0.261),V(0.061,0.062,0.162))
            let z: Float = carbine ? -0.35 : 0.125
            rounded(support,leather,V(-0.125,-0.304,z),V(0.134,0.178,0.155),-0.44)
            arm(support,V(-0.204,-0.334,z+0.105),V(-0.87,-1.15,z+0.88))
            rounded(support,pad,V(-0.204,-0.277,z+0.054),V(0.06,0.119,0.106),-0.48)
            rounded(support,leather,V(-0.145,-0.193,z-0.089),V(0.058,0.057,0.159),-0.18)
            for j in 0..<4 {
                let f=Float(j)
                let at=V(-0.098,-0.248-f*0.059,z-0.11+f*0.018)
                rounded(support,leather,at,V(0.119,0.042,0.074),0.27)
                rounded(support,pad,at+V(-0.083,0.007,-0.009),V(0.043,0.033,0.060))
            }
            rounded(support,leather,V(-0.152,-0.225,z+0.048),V(0.119,0.113,0.148),-0.16)
            rounded(support,pad,V(-0.187,-0.2,z+0.069),V(0.080,0.08,0.121),-0.15)
            rounded(support,leather,V(-0.145,-0.15,z-0.036),V(0.062,0.049,0.154),0.14)
            if weapon == .grenade {
                model.addChildNode(thrown)
                support.isHidden = true
                let olive = paint(UIColor(red:0.31,green:0.34,blue:0.18,alpha:1))
                rounded(thrown,olive,V(0,-0.08,0.13),V(0.16,0.206,0.16))
                for j in 0..<5 {
                    let h = Float(j-2)*0.056
                    let torus = SCNTorus(ringRadius:CGFloat(0.159*sqrt(1-h*h/0.042)),pipeRadius:0.006)
                    torus.materials = [j==4 ? gloveStitch:grooves]
                    let node=SCNNode(geometry:torus)
                    node.simdPosition=V(0,h-0.08,0.13)
                    thrown.addChildNode(node)
                }
                block(steel,0,0.126,0.13,0.098,0.10,0.104,0.01,thrown)
                block(carbon,-0.04,0.175,0.13,0.21,0.025,0.088,0.008,thrown)
                block(carbon,-0.15,0.065,0.13,0.024,0.24,0.071,0.008,thrown).eulerAngles.z = -0.21
            }
            if carbine {
                slide.isHidden = true
                block(sand,0,0.02,-0.18,0.185,0.177,1.10,0.02)
                block(grooves,0,0,0.375,0.147,0.13,0.014,0.01)
                block(steel,0,0,0.388,0.13,0.11,0.019,0.008)
                for j in 0..<6 { block(carbon,0,-0.037+Float(j)*0.015,0.4,0.103,0.008,0.011) }
                block(sand,0,0.019,-0.441,0.186,0.169,1.33,0.023)
                block(liner,0,-0.109,-0.408,0.196,0.101,1.29,0.011)
                block(carbon,0,-0.186,-0.36,0.134,0.113,0.212,0.016)
                block(polymer,0,-0.31,-0.36,0.091,0.21,0.11,0.018)
                block(carbon,0,0.11,-0.54,0.119,0.031,1.104)
                for j in 0..<26 {
                    block(steel,0,0.132,-1.06+Float(j)*0.041,0.143,0.021,0.024,0.003)
                }
                for j in 0..<12 {
                    block(grooves,-0.094,0.024,-1.04+Float(j)*0.068,0.009,0.046,0.048,0.004)
                }
                block(carbon,0,0.18,-0.986,0.018,0.084,0.027)
                if weapon == .m16 {
                    for s:Float in [-1,1] {
                        block(steel,s*0.054,0.18,-0.98,0.017,0.098,0.038).simdEulerAngles.z = 0.42*s
                        block(carbon,s*0.08,0.163,-0.205,0.03,0.07,0.42)
                    }
                } else if weapon == .shotgun {
                    for j in 0..<9 { block(liner,0,-0.044,-0.92+Float(j)*0.043,0.214,0.151,0.03) }
                } else if weapon == .smg {
                    block(carbon,0,-0.021,-0.82,0.21,0.23,0.51,0.024)
                }
                block(sand,0,-0.084,0.275,0.18,0.114,0.204,0.025)
                block(carbon,0,0.155,0.004,0.192,0.051,0.19)
                for sign:Float in [-1,1] { block(carbon,sign*0.086,0.225,0.014,0.029,0.141,0.132,0.011) }
                block(steel,0,0.29,0.014,0.188,0.025,0.127,0.01)
                let bead=block(dot,0,0.216,-0.97,0.012,0.01,0.008)
                bead.name = "front"
                for j in 0..<4 {
                    let f=Float(j)*0.042
                    block(liner,-0.096,0.019,0.02+f,0.009,0.092,0.016,0.004).eulerAngles.x = -0.34
                }
                for sign:Float in [-1,1] {
                    block(liner,sign*0.083,0.073,-0.26,0.026,0.03,1.025,0.013)
                    block(steel,sign*0.090,0.224,0.076,0.035,0.145,0.02,0.009)
                    for y:Float in [-0.032,0.028] {
                        let pin = SCNCylinder(radius:0.016,height:0.015)
                        pin.materials=[carbon]
                        let n = SCNNode(geometry:pin)
                        n.eulerAngles.z = .pi/2
                        n.position=SCNVector3(sign*0.094,y,0.237)
                        model.addChildNode(n)
                    }
                }
                for j in 0..<5 {
                    block(liner,0,-0.022+Float(j)*0.018,0.407,0.088,0.003,0.007)
                }
                block(bronze,-0.095,0.06,-0.203,0.01,0.025,0.06)
            }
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
            light(.omni,490,SCNVector3(-1.6,0.65,-2.2),UIColor(red:0.78,green:0.88,blue:1,alpha:1))
            light(.ambient,290,SCNVector3Zero,.white)
            light(.omni,1200,SCNVector3(-1.4,1.9,0.15),UIColor(red:1,green:0.91,blue:0.8,alpha:1))
            light(.omni,960,SCNVector3(1.8,1.2,-2),UIColor(red:0.72,green:0.83,blue:1,alpha:1))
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
            model.simdPosition = V(0.208*tilt,0.198*tilt+0.022*snap+0.017*kick,0.058*kick-0.233*tilt)
            model.simdEulerAngles = V(0.045*tilt+0.106*kick,0.6*tilt+0.009*kick,0.34*tilt+0.018*kick)
            cell.simdPosition = V(0,-0.385*drop,0.114*drop)
            support.simdPosition = V(-0.056*hand,-0.247*hand-0.352*drop,(rifle ? 0.598:0.139)*hand+0.11*drop)
            support.simdEulerAngles = V(0.04*hand,-0.21*hand,0.18*hand)
            slide.simdPosition = V(0,0,0.088*slideKick)
            finger.simdPosition = V(-0.005*slideKick,-0.006*slideKick,0.054*slideKick)
            if weapon == .grenade {
                let wind = smooth(0,0.13)-smooth(0.13,0.25)
                let reach = smooth(0.13,0.27)-smooth(0.31,0.79)
                model.simdPosition=V(0.14*wind-0.23*reach,0.24*reach-0.12*wind,-0.68*reach)
                model.simdEulerAngles=V(0.36*wind-0.46*reach,0,-0.22*reach)
                thrown.isHidden=time>=0.21 && time<0.72
            }
        }
        private typealias V = SIMD3<Float>
        func launch() {
            let lob = weapon == .grenade
            let start = model.simdConvertPosition(lob ? V(0,-0.08,0.13) : V(0,0.03,rifle ? -1.16:-0.45),to:nil)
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
            let duration = reload ? weapon.reload : (weapon == .grenade ? 0.82:0.27)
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
                rig.animate(reload:ammo==0 && weapon != .grenade)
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
        hull.eulerAngles = SCNVector3(-0.16,0.43,0.07)
        func finish(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ glow: Bool = false) -> SCNMaterial {
            let m = SCNMaterial()
            m.diffuse.contents = UIColor(red:r,green:g,blue:b,alpha:1)
            m.lightingModel = glow ? .constant : .blinn
            m.specular.contents = UIColor(white:0.30,alpha:1)
            m.shininess = 0.48
            return m
        }
        let olive = finish(0.38,0.34,0.21)
        let bronze = finish(0.54,0.49,0.32)
        let shade = finish(0.20,0.18,0.11)
        let black = finish(0.065,0.066,0.075)
        let gunmetal = finish(0.14,0.145,0.16)
        let yellow = finish(0.98,0.81,0.24)
        let green = finish(0.3,1,0.62,true)
        let blur = finish(0.08,0.08,0.09)
        blur.transparency = 0.11
        blur.writesToDepthBuffer = false
        @discardableResult
        func part(_ shape: SCNGeometry, _ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float,
                  _ parent: SCNNode? = nil) -> SCNNode {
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
        // Faceted belly, canopy and aerial.
        box(shade,0,0.019,0,0.157,0.052,0.098)
        box(olive,0,0.042,0,0.205,0.046,0.12)
        box(bronze,0,0.065,0,0.171,0.015,0.102)
        box(gunmetal,-0.016,0.074,0,0.089,0.011,0.064)
        box(olive,-0.105,0.041,0,0.039,0.035,0.09).eulerAngles.z = 0.29
        box(black,-0.122,0.04,0,0.014,0.021,0.059)
        part(SCNCone(topRadius:0.005,bottomRadius:0.011,height:0.042),bronze,0.059,0.09,0)
        part(SCNCylinder(radius:0.017,height:0.006),black,0.059,0.113,0)
        for s: Float in [-1,1] {
            box(black,0.055,0.045,s*0.06,0.046,0.019,0.006)
            for j in 0..<4 {
                box(olive,0.04+Float(j)*0.01,0.045,s*0.064,0.004,0.02,0.003)
            }
            for b: Float in [-1,1] {
                let x = 0.183*s, z = 0.105*b
                for lift: Float in [0.038,0.055] {
                    let arm = part(SCNCylinder(radius:0.006,height:0.17),bronze,s*0.113,lift,b*0.071)
                    arm.eulerAngles = SCNVector3(0,-0.45*s*b,.pi/2)
                }
                part(SCNCylinder(radius:0.016,height:0.056),black,x,0.047,z)
                for level: Float in [-1,1] {
                    part(SCNCylinder(radius:0.019,height:0.01),gunmetal,x,0.047+level*0.016,z)
                    let rotor = part(SCNCylinder(radius:0.009,height:0.012),black,x,0.047+level*0.032,z)
                    rotor.name = s*b*level > 0 ? "cw" : "ccw"
                    part(SCNCylinder(radius:0.094,height:0.001),blur,0,0,0,rotor)
                    for end: Float in [-1,1] {
                        let blade = box(black,end*0.049,0,0,0.093,0.0028,0.013,rotor)
                        blade.eulerAngles = SCNVector3(0.18,-0.04,0)
                    }
                }
                box(green,x,0.05,z+0.016,0.007,0.012,0.003)
                // Arched landing struts frame a suspended prop.
                box(bronze,s*0.05,-0.029,b*0.034,0.085,0.009,0.01).simdEulerAngles.z = -s*0.73
                box(olive,s*0.083,-0.081,b*0.034,0.009,0.059,0.01).simdEulerAngles.z = s*0.09
                box(black,s*0.086,-0.12,b*0.034,0.01,0.041,0.011)
                box(black,s*0.08,-0.139,b*0.034,0.022,0.006,0.011)
            }
        }
        part(SCNCylinder(radius:0.025,height:0.024),black,0,-0.016,0)
        box(gunmetal,0,-0.044,0,0.026,0.045,0.029)
        let prop = SCNNode()
        prop.position = SCNVector3(0,-0.081,0)
        prop.name = "turret"
        let muzzle=SCNNode()
        muzzle.name = "muzzle"
        muzzle.simdPosition = SIMD3(-0.13,0,0)
        prop.addChildNode(muzzle)
        hull.addChildNode(prop)
        box(black,0,-0.001,0,0.139,0.025,0.024,prop)
        box(gunmetal,0,0.012,0,0.15,0.008,0.02,prop)
        box(black,-0.098,0,0,0.071,0.008,0.008,prop)
        box(gunmetal,-0.119,0,0,0.016,0.012,0.012,prop)
        box(black,0.086,0.004,0,0.052,0.017,0.017,prop)
        box(gunmetal,0.108,0.002,0,0.016,0.033,0.019,prop).eulerAngles.z = 0.21
        box(black,0.013,-0.023,0,0.015,0.033,0.019,prop).eulerAngles.z = 0.49
        box(black,0.05,-0.033,0,0.023,0.048,0.019,prop).eulerAngles.z = -0.23
        for j: Float in [0,1] {
            box(yellow,0.049-j*0.003,-0.038-j*0.013,0,0.024,0.005,0.02,prop).eulerAngles.z = -0.23
        }
        return hull
    }

    static func spin(_ hull: SCNNode, _ angle: Float) {
        for rotor in hull.childNodes {
            if rotor.name == "cw" { rotor.simdEulerAngles.y = angle }
            if rotor.name == "ccw" { rotor.simdEulerAngles.y = -angle + 0.8 }
        }
    }
}
