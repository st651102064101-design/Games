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

    // Sample closed, elliptical cross sections through the fingers, palm and
    // forearm. Radius in depth is independent of apparent width. The far side
    // of the glove remains solid when the support hand leaves the grip.
    struct Section {
        let y, left, right, depth, radius:Float
        init(_ y:Float,_ left:Float,_ right:Float,_ depth:Float,_ radius:Float) {
            self.y=y; self.left=left; self.right=right; self.depth=depth; self.radius=radius
        }
    }
    static func sleeve(_ parent:SCNNode, support:Bool, long:Bool) {
        let rings:[Section] = support ? [
            .init(531,811,822,0.125,0.008), .init(535,801,836,0.124,0.027),
            .init(549,785,844,0.118,0.050), .init(572,758,853,0.126,0.066),
            .init(597,738,855,0.145,0.093), .init(619,711,844,0.152,0.119),
            .init(640,694,842,0.17,0.144), .init(658,679,833,0.19,0.166),
            .init(668,665,829,0.204,0.171), .init(696,647,818,0.229,0.176),
            .init(703,630,814,0.239,0.172), .init(724,609,811,0.264,0.161),
            .init(733,588,815,0.271,0.168), .init(766,559,823,0.296,0.176),
            .init(803,525,819,0.333,0.18), .init(821,499,813,0.348,0.18),
            .init(828,463,805,0.359,0.19), .init(850,434,801,0.37,0.199),
            .init(886,411,798,0.39,0.213), .init(1020,268,749,0.51,0.216),
            .init(1320,-68,545,0.73,0.23)
        ] : [
            .init(578,957,964,0.222,0.009), .init(589,931,975,0.226,0.045),
            .init(607,898,981,0.241,0.079), .init(615,809,998,0.286,0.103),
            .init(626,793,1038,0.313,0.126), .init(642,781,1056,0.327,0.138),
            .init(671,772,1069,0.347,0.152), .init(689,774,1089,0.369,0.155),
            .init(713,791,1098,0.389,0.161), .init(729,812,1102,0.401,0.158),
            .init(767,818,1108,0.429,0.153), .init(819,828,1111,0.467,0.143),
            .init(843,840,1143,0.486,0.146), .init(863,854,1175,0.504,0.153),
            .init(886,868,1214,0.516,0.167), .init(1000,941,1390,0.617,0.184),
            .init(1290,1120,1810,0.815,0.21)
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
                let axis=support ? y-698-pow(max(0,x-648),2)*0.0045 : y-793-pow(x-1018,2)*0.002
                let fabric=axis > 0 && support
                depth += 0.009*exp(-axis*axis/92)
                if fabric { depth += 0.016*sin(y*0.065-x*0.027)+0.009*cos(y*0.092+x*0.043) }
                if !support && y>690 { depth += sin(axis*0.146)*0.005 }
                let distance=1.49-depth
                var p=V((x-895)*distance/909.3,0.17-(y-391)*distance/1000,depth)
                // Past the cuff continue towards the elbow in model space,
                // keeping a full section even when the wrist rotates away.
                if y>886 {
                    let along=(y-886)/434
                    let side=sin(angle)
                    let r:Float=support ? 0.21 : 0.17
                    let dir:Float=support ? -1 : 1
                    let axisX:Float=support ? -0.35 : 0.152
                    let elbow=V(axisX+dir*along*0.50+(r+0.05*along)*side,
                                    -0.30-along*0.78+0.12*cos(angle),
                                    (support ? 0.39:0.516)+along*0.66+(r+0.02*along)*cos(angle))
                    let blend=min(1,along*4)
                    p=p*(1-blend)+elbow*blend
                }
                if long && support {
                    p.z -= 0.459
                    p.x -= 0.079
                    p.y -= 0.047
                }
                // Turn the UV island back inside the hem on its hidden extension.
                let inset=min(9,(right-left)*0.38)
                var sx=x+(1-2*across)*inset
                var sy=y+3
                if support {
                    let limit:Float=y<614 ? 827 : y<696 ? 771 : 802
                    if sx>limit { sx=limit-(sx-limit)*0.44 }
                } else if y<615 {
                    sx=max(961,sx)
                }
                if y>882 {
                    let blend=min(1,(y-882)/72)
                    sy=883-abs(sin((y-882)/72))*85
                    let tx=support ? 568+across*200 : 920+across*156
                    let low:Float=support ? 428+(884-sy)*1.67 : 881
                    let high:Float=support ? 783 : 1198-(884-sy)*1.33
                    sx=max(low,min(high,sx*(1-blend)+tx*blend))
                }
                // The back of the mesh uses continuous grain, away from the
                // overlaid knuckle and cuff details on the near hemisphere.
                let back=max(0,-cos(angle))
                if back>0 {
                    let canvas=support && y>792
                    let tx:Float=canvas ? 592+across*127 : 946+across*101
                    let ty:Float=(canvas ? 814:733)+37*sin(y/53)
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
        body.attach(parent,finish())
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

    static func receiver(_ parent:SCNNode, long:Bool) {
        let metal=finish(true)
        let dark=SCNMaterial()
        dark.diffuse.contents=UIColor(white:0.055,alpha:1)
        dark.specular.contents=UIColor(white:0.19,alpha:1)
        dark.lightingModel = .blinn
        let socket=SCNNode()
        socket.simdPosition=long ? V(0,0.222,0.033):V(0,0.17,0.294)
        if long { socket.simdScale=V(repeating:1.28) }
        parent.addChildNode(socket)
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
        bezel(back,V(0,-0.027,0.016),[
            Rim(0.052,0.051,0.008,0),Rim(0.051,0.05,0.007,0.002)
        ],SIMD4(895,547,41,40),material:dark,closed:true)
        for j in 0..<6 {
            let f=Float(j)
            bezel(back,V(0,0.013-f*0.0135,0.018),[
                Rim(0.045,0.0047,0.002,0),Rim(0.045,0.0047,0.002,0.002),
                Rim(0.044,0.003,0.001,0.004)
            ],SIMD4(895,513+f*10.7,36,4),material:metal,closed:true)
        }
        bezel(back,V(0,-0.092,-0.003),[
            Rim(0.079,0.02,0.008,-0.018),Rim(0.079,0.02,0.008,0.01),
            Rim(0.075,0.016,0.007,0.015)
        ],SIMD4(895,607,59,13),material:metal,closed:true)
    }
}
