import SceneKit
import ImageIO

// One UV source for both clients. Coordinates below are in the calibration view,
// with the origin of the optical axis at (895,391). Never draw a background quad.
enum FieldKit {
    typealias V = SIMD3<Float>
    private static let source: CGImage = {
        #if os(macOS)
        let url = URL(fileURLWithPath:"../ios/Popback/Resources/FieldKit.png")
        #else
        let url = Bundle.main.url(forResource:"FieldKit",withExtension:"png")!
        #endif
        let file = CGImageSourceCreateWithURL(url as CFURL,nil)!
        return CGImageSourceCreateImageAtIndex(file,0,[kCGImageSourceShouldCacheImmediately:true] as CFDictionary)!
    }()

    static func finish(_ metal:Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.name = metal ? "kit.metal" : "kit.fabric"
        m.diffuse.contents = source
        m.diffuse.minificationFilter = .linear
        m.diffuse.magnificationFilter = .linear
        m.diffuse.mipFilter = .none
        m.diffuse.maxAnisotropy = 4
        m.lightingModel = .blinn
        m.shininess = metal ? 0.68 : 0.23
        m.specular.contents = UIColor(white:metal ? 0.24 : 0.065,alpha:1)
        m.isDoubleSided = true
        return m
    }

    struct Mesh {
        var points = [SCNVector3]()
        var uv = [CGPoint]()
        var normals = [SCNVector3]()
        var triangles = [Int32]()

        mutating func point(_ p:V, _ n:V, _ x:Float, _ y:Float) {
            points.append(SCNVector3(p))
            normals.append(SCNVector3(n))
            uv.append(CGPoint(x:Double(x)/1774,y:Double(y)/887))
        }
        mutating func quad(_ a:Int,_ b:Int,_ c:Int,_ d:Int) {
            triangles.append(contentsOf:[Int32(a),Int32(b),Int32(c),Int32(c),Int32(d),Int32(a)])
        }
        func attach(_ parent:SCNNode, _ material:SCNMaterial) {
            let geometry=SCNGeometry(sources:[SCNGeometrySource(vertices:points),
                SCNGeometrySource(normals:normals),SCNGeometrySource(textureCoordinates:uv)],
                elements:[SCNGeometryElement(indices:triangles,primitiveType:.triangles)])
            geometry.materials=[material]
            parent.addChildNode(SCNNode(geometry:geometry))
        }
    }


    // A glove joint is a series of changing elliptical sections along a curve.
    // Transport the frame along the curve so material grain follows the bend.
    struct Joint {
        let p:V
        let w,h:Float
        init(_ x:Float,_ y:Float,_ z:Float,_ width:Float,_ height:Float) {
            p=V(x,y,z); w=width; h=height
        }
    }
    private static func sewn(_ parent:SCNNode,_ joints:[Joint],_ texture:SIMD4<Float>,
                             canvas:Bool=false,axis:V=V(1,0,0),material:SCNMaterial) {
        let sides=32, steps=4, rows=(joints.count-1)*steps
        var body=Mesh(), u=axis
        var distance:Float=0
        var previous=joints[0].p
        for i in 0...rows {
            let j=min(i/steps,joints.count-2)
            let t=Float(i-j*steps)/Float(steps)
            let a=joints[max(0,j-1)],b=joints[j],c=joints[j+1],d=joints[min(j+2,joints.count-1)]
            let m=(c.p-a.p)*0.5,n=(d.p-b.p)*0.5
            let q=(c.p-b.p)*3-m*2-n
            let r=(b.p-c.p)*2+m+n
            let center=b.p+(m+(q+r*t)*t)*t
            let dir=simd_normalize(m+q*(2*t)+r*(3*t*t))
            let v=simd_normalize(simd_cross(dir,u))
            u=simd_cross(v,dir)
            distance += simd_length(center-previous)
            previous=center
            let width=b.w+(c.w-b.w)*t, height=b.h+(c.h-b.h)*t
            for k in 0...sides {
                let f=Float(k)/Float(sides)
                let angle=f*2*Float.pi
                let cs=cos(angle),sn=sin(angle)
                let radial=simd_normalize(u*(cs/width)+v*(sn/height))
                let band=cos(distance*52+sn*1.9+cs*3.8)
                let ripple=canvas ? 0.024*sin(5*angle+distance*10)+0.04*band:0.012*band
                let p=center+(u*(cs*width)+v*(sn*height))*(1+ripple)
                // Mirror at material boundaries to keep a uniform weave density.
                func fold(_ x:Float) -> Float {
                    abs(x.truncatingRemainder(dividingBy:2)-1)
                }
                let cycles:Float=canvas ? 5 : (joints[0].w>0.08 ? 4:2)
                let tx=texture.x+texture.z*fold(f*cycles)
                let ty=texture.y+texture.w*fold(distance*(canvas ? 8:5))
                body.point(p,radial,tx,ty)
                if i<rows && k<sides {
                    let h=i*(sides+1)+k
                    body.quad(h,h+1,h+sides+2,h+sides+1)
                }
            }
        }
        // Finite differences preserve the fold and seam highlights.
        for i in 0...rows {
            for k in 0...sides {
                let h=i*(sides+1)
                let dx=V(body.points[h+(k+1)%sides])-V(body.points[h+(k+sides-1)%sides])
                let dy=V(body.points[min(i+1,rows)*(sides+1)+k])-V(body.points[max(0,i-1)*(sides+1)+k])
                body.normals[h+k]=SCNVector3(simd_normalize(simd_cross(dx,dy)))
            }
        }
        body.attach(parent,material)
    }

    static func leftGrip(_ parent:SCNNode,long:Bool) {
        let material=finish()
        let weave=SIMD4<Float>(855,656,172,113)
        let knuckle=SIMD4<Float>(920,680,145,114)
        let leather=SIMD4<Float>(900,735,161,108)
        // The glove and closed cuff share a wrist axis with the field jacket.
        let wrist=long ? V(-0.232,-0.247,-0.237) : V(-0.218,-0.278,0.245)
        let line=long ? V(-0.84,-0.58,0.65) : V(-0.82,-0.51,0.56)
        func cross(_ f:Float,_ w:Float,_ h:Float)->Joint {
            let p=wrist+line*f
            return Joint(p.x,p.y,p.z,w,h)
        }
        sewn(parent,[cross(-0.113,0.106,0.105),cross(-0.056,0.122,0.121),
                     cross(0.018,0.118,0.117),cross(0.065,0.116,0.115),
                     cross(0.089,0.13,0.129),cross(0.163,0.13,0.131)],weave,material:material)
        sewn(parent,[cross(0.008,0.119,0.118),cross(0.014,0.13,0.127),
                     cross(0.026,0.131,0.129),cross(0.033,0.127,0.126),
                     cross(0.074,0.128,0.13),cross(0.081,0.135,0.136),
                     cross(0.093,0.13,0.131)],leather,material:material)
        // Stitched raised cuff and recessed elastic band.
        for (i,f) in [Float(0.016),0.066,0.078].enumerated() {
            let r:Float=i==0 ? 0.133:0.135
            sewn(parent,[cross(f,r,r),cross(f+0.003,r+0.002,r+0.002),cross(f+0.007,r,r)],
                 SIMD4(905,702,120,18),material:material)
        }
        let cotton=SIMD4<Float>(583,793,147,91)
        sewn(parent,[cross(0.087,0.128,0.129),cross(0.098,0.148,0.144),
                     cross(0.111,0.153,0.149),cross(0.16,0.159,0.154),
                     cross(0.184,0.148,0.147),cross(0.223,0.171,0.169),
                     cross(0.274,0.182,0.17),cross(0.315,0.17,0.174),
                     cross(0.35,0.198,0.181),cross(0.387,0.182,0.166)],
                     cotton,canvas:true,material:material)
        sewn(parent,[cross(0.36,0.186,0.173),cross(0.394,0.201,0.195),
                     cross(0.42,0.214,0.206),cross(0.46,0.193,0.192),
                     cross(0.51,0.203,0.199),cross(0.64,0.228,0.207),
                     cross(0.67,0.218,0.208),cross(0.84,0.248,0.221),
                     cross(1.16,0.261,0.25)],cotton,canvas:true,material:material)
        if long {
            sewn(parent,[
                Joint(-0.21,-0.228,-0.266,0.104,0.108),
                Joint(-0.177,-0.187,-0.323,0.111,0.128),
                Joint(-0.137,-0.136,-0.411,0.134,0.129),
                Joint(-0.119,-0.121,-0.502,0.127,0.126),
                Joint(-0.107,-0.131,-0.551,0.115,0.10),
                Joint(-0.1,-0.144,-0.586,0.061,0.065),
                Joint(-0.096,-0.15,-0.611,0.003,0.005)
            ],weave,material:material)
            // Fingers wrap under the rail, thumb rests on its near wall.
            for j in 0..<4 {
                let f=Float(j)
                let z:Float = -0.359-0.073*f
                sewn(parent,[Joint(-0.184,-0.159,z,0.042,0.055),
                             Joint(-0.107,-0.186,z-0.007,0.043,0.055),
                             Joint(0.006,-0.191,z-0.008,0.04,0.042),
                             Joint(0.104,-0.132,z-0.01,0.038,0.045),
                             Joint(0.12,-0.036,z-0.015,0.035,0.038),
                             Joint(0.099,0.006,z-0.023,0.006,0.012)],
                     knuckle,axis:V(0,0,1),material:material)
            }
            sewn(parent,[Joint(-0.194,-0.146,-0.313,0.06,0.077),
                         Joint(-0.195,-0.068,-0.367,0.064,0.079),
                         Joint(-0.165,-0.006,-0.422,0.057,0.067),
                         Joint(-0.141,0.028,-0.487,0.049,0.052),
                         Joint(-0.134,0.04,-0.518,0.046,0.045),
                         Joint(-0.133,0.048,-0.568,0.046,0.048),
                         Joint(-0.124,0.048,-0.594,0.036,0.037),
                         Joint(-0.117,0.04,-0.613,0.01,0.012),
                         Joint(-0.114,0.038,-0.616,0.002,0.002)],
                 knuckle,material:material)
        } else {
            sewn(parent,[Joint(-0.204,-0.272,0.231,0.103,0.105),
                         Joint(-0.171,-0.23,0.171,0.122,0.134),
                         Joint(-0.111,-0.218,0.091,0.131,0.137),
                         Joint(-0.063,-0.225,-0.004,0.1,0.102),
                         Joint(-0.032,-0.232,-0.036,0.021,0.044)],
                 weave,material:material)
            sewn(parent,[Joint(-0.207,-0.227,0.21,0.053,0.083),
                         Joint(-0.18,-0.13,0.15,0.063,0.076),
                         Joint(-0.136,-0.081,0.068,0.05,0.053),
                         Joint(-0.126,-0.068,0.017,0.042,0.046),
                         Joint(-0.121,-0.064,-0.043,0.042,0.047),
                         Joint(-0.113,-0.065,-0.066,0.031,0.036),
                         Joint(-0.103,-0.069,-0.084,0.002,0.002)],
                 knuckle,material:material)
        }
    }

    static func rightThumb(_ parent:SCNNode) {
        sewn(parent,[Joint(-0.032,-0.16,0.437,0.073,0.08),
                     Joint(-0.096,-0.167,0.305,0.063,0.07),
                     Joint(-0.11,-0.157,0.205,0.054,0.06),
                     Joint(-0.115,-0.149,0.141,0.044,0.05),
                     Joint(-0.107,-0.14,0.084,0.042,0.044),
                     Joint(-0.102,-0.138,0.05,0.027,0.028),
                     Joint(-0.097,-0.136,0.043,0.002,0.002)],
             SIMD4(918,687,114,97),material:finish())
    }

    // The firing hand uses camera-calibrated cross sections for the knuckles.
    struct Section {
        let y, left, right, depth, radius:Float
        init(_ y:Float,_ left:Float,_ right:Float,_ depth:Float,_ radius:Float) {
            self.y=y; self.left=left; self.right=right; self.depth=depth; self.radius=radius
        }
    }
    static func firingHand(_ parent:SCNNode) {
        let rings:[Section] = [
            .init(578,957,964,0.222,0.009), .init(589,931,975,0.226,0.045),
            .init(607,898,981,0.241,0.079), .init(615,809,998,0.286,0.103),
            .init(626,793,1038,0.313,0.126), .init(642,781,1056,0.327,0.138),
            .init(671,772,1069,0.347,0.152), .init(689,774,1089,0.369,0.155),
            .init(713,791,1098,0.389,0.161), .init(729,812,1102,0.401,0.158),
            .init(767,818,1108,0.429,0.153), .init(819,828,1111,0.467,0.143),
            .init(843,840,1143,0.486,0.146), .init(863,854,1175,0.504,0.153),
            .init(886,868,1214,0.516,0.167), .init(928,899,1283,0.569,0.176)
        ]
        let sides=64, steps=6, rows=steps*(rings.count-1)
        var body=Mesh()
        for i in 0...rows {
            let j=min(i/steps,rings.count-2)
            let t=Float(i-j*steps)/Float(steps)
            let section=rings[j], next=rings[j+1]
            func spline(_ key:KeyPath<Section,Float>) -> Float {
                let a=rings[max(0,j-1)][keyPath:key], b=section[keyPath:key]
                let c=next[keyPath:key], d=rings[min(j+2,rings.count-1)][keyPath:key]
                let m=(c-a)*0.37, n=(d-b)*0.37
                return b+t*(m+t*(3*(c-b)-2*m-n+t*(2*(b-c)+m+n)))
            }
            let y=spline(\.y), left=spline(\.left), right=spline(\.right)
            for k in 0..<sides {
                let angle=Float(k)*2*Float.pi/Float(sides)
                let across=0.5+0.5*sin(angle)
                let x=left+(right-left)*across
                var depth=spline(\.depth)+spline(\.radius)*cos(angle)
                // Raised cuff, gathered cloth, flex creases across the wrist.
                let axis=y-793-pow(x-1018,2)*0.002
                depth += 0.009*exp(-axis*axis/92)
                if y>690 { depth += sin(axis*0.146)*0.005 }
                let distance=1.49-depth
                var p=V((x-895)*distance/909.3,0.17-(y-391)*distance/1000,depth)
                // Past the cuff continue towards the elbow in model space,
                // keeping a full section even when the wrist rotates away.
                if y>886 {
                    let f=(y-886)/42
                    let elbow=V(0.19+0.161*sin(angle),-0.375+0.102*cos(angle),
                                0.568+0.134*cos(angle))
                    p=p*(1-f)+elbow*f
                }
                // Turn the UV island back inside the hem on its hidden extension.
                let inset=min(9,(right-left)*0.38)
                var sx=x+(1-2*across)*inset
                var sy=y+3
                if y<615 { sx=max(961,sx) }
                if cos(angle)<0.55 && y<695 {
                    let blend=min(1,max(0,(0.55-cos(angle))*2.5))
                    let grain:Float=935+across*110
                    sx += (grain-sx)*blend
                    sy += (681+0.65*(y-615)-sy)*blend
                }
                if y>882 {
                    let blend=min(1,(y-882)/72)
                    sy=883-abs(sin((y-882)/52))*85
                    let tx=920+across*156
                    sx=max(881,min(1198-(884-sy)*1.33,sx*(1-blend)+tx*blend))
                }
                // The back of the mesh uses continuous grain, away from the
                // overlaid knuckle and cuff details on the near hemisphere.
                let back=max(0,-cos(angle))
                if back>0 {
                    let tx:Float=946+across*101
                    let ty:Float=733+37*sin(y/53)
                    sx += (tx-sx)*back
                    sy += (ty-sy)*back
                }
                body.point(p,.zero,sx,min(884,sy))
                if i<rows {
                    let h=i*sides+k, l=i*sides+(k+1)%sides
                    body.quad(h,h+sides,l+sides,l)
                }
            }
        }
        for i in 0...rows {
            for k in 0..<sides {
                let a=i*sides
                let along=V(body.points[min(rows,i+1)*sides+k])-V(body.points[max(0,i-1)*sides+k])
                let across=V(body.points[a+(k+1)%sides])-V(body.points[a+(k+sides-1)%sides])
                body.normals[a+k]=SCNVector3(simd_normalize(simd_cross(along,across)))
            }
        }
        let fabric=finish()
        body.attach(parent,fabric)
        // Overlap the palm with a flexible wrist wrap. The far sleeve continues
        // in 3D through reload, with independent UVs along its length.
        sewn(parent,[
            Joint(0.125,-0.298,0.473,0.123,0.118),
            Joint(0.147,-0.319,0.498,0.152,0.135),
            Joint(0.172,-0.341,0.525,0.147,0.139),
            Joint(0.193,-0.375,0.563,0.161,0.145),
            Joint(0.22,-0.406,0.589,0.163,0.149),
            Joint(0.244,-0.429,0.614,0.152,0.137),
            Joint(0.267,-0.46,0.645,0.162,0.154),
            Joint(0.292,-0.488,0.673,0.164,0.155)
        ],SIMD4(927,703,138,103),material:fabric)
        sewn(parent,[
            Joint(0.242,-0.437,0.619,0.134,0.134),
            Joint(0.269,-0.467,0.651,0.168,0.155),
            Joint(0.284,-0.486,0.678,0.178,0.174),
            Joint(0.32,-0.536,0.719,0.176,0.171),
            Joint(0.362,-0.576,0.764,0.199,0.182),
            Joint(0.411,-0.642,0.831,0.18,0.188),
            Joint(0.479,-0.74,0.893,0.224,0.205),
            Joint(0.563,-0.88,0.98,0.216,0.219),
            Joint(0.79,-1.16,1.27,0.249,0.24)
        ],SIMD4(590,790,143,93),canvas:true,material:fabric)
    }

    // Sweep a rounded rectangle through a sequence of bevels. Each contour
    // has its own radius, depth and UV boundary, including the open sight bore.
    struct Rim {
        let w,h,r,z:Float
        init(_ w:Float,_ h:Float,_ r:Float,_ z:Float) {
            self.w=w; self.h=h; self.r=r; self.z=z
        }
    }
    static func bezel(_ parent:SCNNode, _ center:V, _ rims:[Rim], _ source:SIMD4<Float>,
                      material:SCNMaterial, closed:Bool = false) {
        var mesh=Mesh()
        let sides=32
        let w=rims[0].w, h=rims[0].h
        for j in 0..<rims.count-1 {
            let a=rims[j], b=rims[j+1]
            for k in 0..<sides {
                let corner=k/8
                let theta=Float.pi*0.5*(Float(corner)+Float(k%8)/7)
                let direction=V(cos(theta),sin(theta),0)
                func position(_ rim:Rim) -> V {
                    let x=(corner==1 || corner==2 ? -1:Float(1))*(rim.w-rim.r)
                    let y=(corner>1 ? -1:Float(1))*(rim.h-rim.r)
                    return V(x,y,rim.z)+direction*rim.r
                }
                let first=position(a), last=position(b)
                let tangent=V(-direction.y,direction.x,0)
                let n=simd_normalize(simd_cross(tangent,last-first))
                for p in [first,last] {
                    if abs(n.z)<0.08 {
                        // Side walls have their own steel island, avoiding
                        // streaks from stretching a single line of front UVs.
                        let u=(p.z-a.z)/(b.z-a.z)
                        let v=Float(k)/Float(sides)
                        mesh.point(center+p,n,849+u*88,479+v*23)
                    } else {
                        mesh.point(center+p,n,source.x+source.z*p.x/w,source.y-source.w*p.y/h)
                    }
                }
                let s=j*sides*2, i=s+k*2, next=s+(k+1)%sides*2
                mesh.quad(i,next,next+1,i+1)
            }
        }
        if closed {
            let z=rims.last!.z
            let start=mesh.points.count
            mesh.point(center+V(0,0,z),V(0,0,1),source.x,source.y)
            for k in 0..<sides {
                let i=(rims.count-2)*sides*2+k*2+1
                let p=V(mesh.points[i])-center
                mesh.point(center+p,V(0,0,1),source.x+source.z*p.x/w,source.y-source.w*p.y/h)
                mesh.triangles.append(contentsOf:[Int32(start),Int32(start+1+k),Int32(start+1+(k+1)%sides)])
            }
        }
        mesh.attach(parent,material)
    }

    // Two seven-segment emitters in the rear plate. The exporter keeps these
    // nodes as independent animation channels, including inactive segments.
    static let masks = [0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f]
    static func counter(_ back:SCNNode) -> [SCNNode] {
        let display=SCNNode()
        display.name="counter"
        display.simdPosition=V(0,-0.007,0.019)
        back.addChildNode(display)
        let glass=SCNMaterial()
        glass.lightingModel = .constant
        glass.diffuse.contents=UIColor(red:0.018,green:0.055,blue:0.085,alpha:1)
        bezel(display,.zero,[
            Rim(0.062,0.045,0.008,0),Rim(0.062,0.045,0.008,0.003),
            Rim(0.058,0.041,0.006,0.006)
        ],SIMD4(895,532,49,34),material:glass,closed:true)
        let led=SCNMaterial()
        led.lightingModel = .constant
        led.diffuse.contents=UIColor(red:0.68,green:0.94,blue:1,alpha:1)
        led.name="digits"
        var segments=[SCNNode]()
        // Clockwise from the top, then the center stroke.
        let strokes:[(Float,Float,Bool)] = [
            (0,2,true),(1,1,false),(1,-1,false),(0,-2,true),
            (-1,-1,false),(-1,1,false),(0,0,true)
        ]
        for side:Float in [-1,1] {
            for (x,y,horizontal) in strokes {
                let shape=SCNBox(width:0.0255,height:0.0065,length:0.0014,chamferRadius:0)
                shape.materials=[led]
                let segment=SCNNode(geometry:shape)
                segment.simdPosition=V(0.023*side+0.015*x,0.015*y,0.0075)
                if !horizontal { segment.simdEulerAngles.z = .pi/2 }
                segment.name="segment"
                display.addChildNode(segment)
                segments.append(segment)
            }
        }
        return segments
    }

    // The low-ready pose exposes the left side of the receiver. Use a separate
    // metal island for its milled panel, leaving space for the slide serrations.
    static func sidePanel(_ parent:SCNNode, long:Bool) {
        let panel=SCNNode()
        panel.simdPosition=long ? V(-0.094,0.022,0.115) : V(-0.078,0.021,-0.056)
        panel.simdEulerAngles.y = -.pi/2
        parent.addChildNode(panel)
        let width:Float=long ? 0.19 : 0.181
        let height:Float=long ? 0.065 : 0.045
        bezel(panel,.zero,[
            Rim(width,height,0.009,-0.003),Rim(width,height,0.009,0.001),
            Rim(width-0.003,height-0.004,0.008,0.003)
        ],SIMD4(896,487,52,15),material:finish(true),closed:true)
    }

    static func receiver(_ parent:SCNNode, long:Bool, scoped:Bool = false) -> [SCNNode] {
        let metal=finish(true)
        let dark=SCNMaterial()
        dark.diffuse.contents=UIColor(white:0.055,alpha:1)
        dark.specular.contents=UIColor(white:0.19,alpha:1)
        dark.lightingModel = .blinn
        let socket=SCNNode()
        socket.simdPosition=long ? V(0,0.222,0.033):V(0,0.17,0.294)
        if long { socket.simdScale=V(repeating:1.28) }
        parent.addChildNode(socket)
        if !scoped {
            bezel(socket,.zero,[
                Rim(0.080,0.055,0.017,-0.046), Rim(0.080,0.055,0.017,0.022),
                Rim(0.078,0.053,0.016,0.025), Rim(0.063,0.045,0.012,0.025),
                Rim(0.060,0.042,0.011,0.022), Rim(0.060,0.042,0.011,-0.046),
                Rim(0.080,0.055,0.017,-0.046)
            ],SIMD4(895,391,60,40),material:metal)
            bezel(socket,V(0,-0.067,0),[
                Rim(0.073,0.024,0.005,-0.063),Rim(0.073,0.024,0.005,0.025),
                Rim(0.071,0.022,0.004,0.028)
            ],SIMD4(895,441,55,17),material:metal,closed:true)
            for sign:Float in [-1,1] {
                bezel(socket,V(sign*0.055,-0.067,0.029),[
                    Rim(0.009,0.009,0.009,0),Rim(0.009,0.009,0.009,0.003),
                    Rim(0.006,0.006,0.006,0.005)
                ],SIMD4(895+sign*42,441,7,7),material:metal,closed:true)
            }
        }
        let point=SCNSphere(radius:0.0027)
        point.segmentCount=12
        let led=SCNMaterial()
        led.lightingModel = .constant
        led.diffuse.contents=UIColor(red:1,green:0.72,blue:0.32,alpha:1)
        led.name="illuminated"
        point.materials=[led]
        let emitter=SCNNode(geometry:point)
        emitter.name="front"
        socket.addChildNode(emitter)

        let back=SCNNode()
        back.simdPosition=long ? V(0,0.016,0.407) : V(0,0.01,0.351)
        if long { back.simdScale=V(repeating:1.14) }
        parent.addChildNode(back)
        bezel(back,.zero,[
            Rim(0.079,0.081,0.008,-0.028), Rim(0.079,0.081,0.008,0.007),
            Rim(0.076,0.078,0.007,0.013), Rim(0.072,0.074,0.005,0.016)
        ],SIMD4(895,525,61,65),material:metal,closed:true)
        bezel(back,V(0,-0.007,0.016),[
            Rim(0.067,0.050,0.009,0),Rim(0.066,0.049,0.008,0.004)
        ],SIMD4(895,535,42,40),material:dark,closed:true)
        bezel(back,V(0,-0.092,-0.003),[
            Rim(0.079,0.02,0.008,-0.018),Rim(0.079,0.02,0.008,0.01),
            Rim(0.075,0.016,0.007,0.015)
        ],SIMD4(895,607,59,13),material:metal,closed:true)
        return counter(back)
    }
}
