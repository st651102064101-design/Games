import SceneKit
import ImageIO

// AnimatedPistol by JUST and M134 by 1Matzh (CC BY 4.0). The iOS and
// GLES clients sample the same baked joint poses and weighted meshes.
final class Sidearm {
    enum Clip:Int { case idle, take, runStart, run, runEnd, shoot, reload, hide }
    typealias V = SIMD3<Float>
    private struct Joint {
        var q: SIMD4<Float>
        var point: SIMD4<Float>

        func mix(_ b:Joint,_ t:Float) -> Joint {
            let to = simd_dot(q,b.q) < 0 ? -b.q : b.q
            return Joint(q:simd_normalize(q+(to-q)*t),point:point+(b.point-point)*t)
        }
        func matrix(_ pivot:V) -> simd_float4x4 {
            var m=simd_float4x4(simd_quatf(vector:q))
            for i in 0..<3 { m[i] *= point.w }
            m[3]=SIMD4(point.x,point.y,point.z,1)-m*SIMD4(pivot,0)
            return m
        }
    }
    private struct Reader {
        var data:Data
        var offset=0
        mutating func int() -> Int {
            defer { offset += 4 }
            return Int(data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset:offset,as:UInt32.self) })
        }
        mutating func block(_ count:Int) -> Data {
            defer { offset += count }
            return data.subdata(in:offset..<offset+count)
        }
    }
    private static var directory: URL {
        #if os(macOS)
        return URL(fileURLWithPath:"../ios/Popback/Resources/Sidearm")
        #else
        return Bundle.main.bundleURL.appendingPathComponent("Sidearm")
        #endif
    }
    private struct Part {
        let geometry:SCNGeometry
        let joints,weights:SCNGeometrySource
    }
    private struct Asset {
        let slide,frame:Int
        var pivots=[V](), parts=[Part](), clips=[[Joint]]()
        init(compact:Bool = false,rotary:Bool = false) {
            let folder=rotary ? directory.appendingPathComponent("Minigun"):directory
            let url=folder.appendingPathComponent(rotary ? "m134.rig":"pistol.rig")
            var reader=Reader(data:try! Data(contentsOf:url,options:.mappedIfSafe))
            precondition(reader.int()==(rotary ? 0x32524250:0x31524250))
            let count=reader.int(), meshes=reader.int()
            slide=reader.int()
            frame=reader.int()
            let xyz=reader.block(count*12)
            for i in 0..<count {
                pivots.append(xyz.withUnsafeBytes { raw in
                    let p=raw.bindMemory(to:Float.self)
                    return V(p[i*3],p[i*3+1],p[i*3+2])
                })
            }
            var materials=[Int:SCNMaterial]()
            for _ in 0..<meshes {
                let id=reader.int(), vertices=reader.int(), indices=reader.int()
                var data=reader.block(vertices*68)
                if compact && id==4 {
                    data.withUnsafeMutableBytes { (buffer:UnsafeMutableRawBufferPointer) in
                        for v in 0..<vertices {
                            let z=buffer.loadUnaligned(fromByteOffset:v*68+8,as:Float.self)
                            let short=z+max(0,-z-0.255)*0.18
                            buffer.storeBytes(of:short,toByteOffset:v*68+8,as:Float.self)
                        }
                    }
                }
                func src(_ semantic:SCNGeometrySource.Semantic,_ offset:Int,_ n:Int,_ bytes:Int=4) -> SCNGeometrySource {
                    SCNGeometrySource(data:data,semantic:semantic,vectorCount:vertices,usesFloatComponents:bytes==4,
                                      componentsPerVector:n,bytesPerComponent:bytes,dataOffset:offset,dataStride:68)
                }
                let element=SCNGeometryElement(data:reader.block(indices*2),primitiveType:.triangles,
                                               primitiveCount:indices/3,bytesPerIndex:2)
                let geometry=SCNGeometry(sources:[src(.vertex,0,3),src(.normal,12,3),src(.tangent,24,4),src(.texcoord,40,2)],elements:[element])
                if materials[id] == nil {
                    let mat=SCNMaterial()
                    mat.lightingModel = .blinn
                    mat.isDoubleSided = true
                    let metal=rotary ? id==2:id==4
                    mat.shininess=metal ? 0.46:0.16
                    mat.specular.contents=UIColor(white:metal ? 0.32:0.065,alpha:1)
                    var maps=[("base",mat.diffuse),("normal",mat.normal)]
                    if rotary && metal { maps.append(("orm",mat.specular)) }
                    for (key,map) in maps {
                        let url=folder.appendingPathComponent("\(key)\(id).jpg")
                        let image=CGImageSourceCreateWithURL(url as CFURL,nil)!
                        map.contents=CGImageSourceCreateImageAtIndex(image,0,nil)!
                        map.wrapS = .repeat
                        map.wrapT = .repeat
                        map.mipFilter = .linear
                        map.maxAnisotropy=4
                    }
                    if rotary && metal {
                        // The source uses glTF G roughness and B metalness.
                        // Add a soft sky reflection without sampling the camera.
                        mat.shaderModifiers=[.surface:"""
                            float2 finish=sqrt(saturate(_surface.specular.gb));
                            float3 eye=normalize(-_surface.position);
                            float3 norm=normalize(_surface.normal);
                            float3 reflected=reflect(-eye,norm);
                            float edge=pow(1.0-saturate(abs(dot(eye,norm))),3.0);
                            float sky=smoothstep(0.05,0.8,reflected.y);
                            float polish=finish.y*(1.0-finish.x);
                            _surface.shininess=0.48+0.40*polish;
                            _surface.diffuse.rgb*=float3(0.65,0.74,0.84)*(0.81-0.28*finish.y);
                            _surface.ambient.rgb*=0.52;
                            _surface.specular.rgb=float3(0.73,0.87,1.0)*(0.028+0.106*polish);
                            _surface.emission.rgb+=float3(0.72,0.86,1.0)*(0.028*sky+0.091*edge)*polish;
                            """]
                    }
                    if compact && id==4 {
                        mat.shaderModifiers=[.surface:"_surface.diffuse.rgb = mix(_surface.diffuse.rgb, float3(0.242,0.283,0.309),0.19);"]
                    }
                    mat.normal.intensity=0.8
                    materials[id]=mat
                }
                geometry.materials=[materials[id]!]
                var joints=[UInt16](), weights=[Float]()
                data.withUnsafeBytes { raw in
                    for v in 0..<vertices {
                        for k in 0..<4 {
                            joints.append(UInt16(raw[v*68+48+k]))
                            weights.append(raw.loadUnaligned(fromByteOffset:v*68+52+k*4,as:Float.self))
                        }
                    }
                }
                let ids=SCNGeometrySource(data:joints.withUnsafeBytes { Data($0) },semantic:.boneIndices,vectorCount:vertices,usesFloatComponents:false,componentsPerVector:4,bytesPerComponent:2,dataOffset:0,dataStride:8)
                let values=SCNGeometrySource(data:weights.withUnsafeBytes { Data($0) },semantic:.boneWeights,vectorCount:vertices,usesFloatComponents:true,componentsPerVector:4,bytesPerComponent:4,dataOffset:0,dataStride:16)
                parts.append(Part(geometry:geometry,joints:ids,weights:values))
            }
            for _ in 0..<(rotary ? RotaryMotion.Clip.allCases.count:8) {
                let size=reader.int()*count*32
                clips.append(reader.block(size).withUnsafeBytes { Array($0.bindMemory(to:Joint.self)) })
            }
            precondition(reader.offset==reader.data.count)
        }
    }
    private static let asset=Asset()
    private static let shortAsset=Asset(compact:true)
    private static let rotaryAsset=Asset(rotary:true)
    private let rotary:Bool
    private var drive=RotaryMotion()
    private let data:Asset
    private let length:Float
    private let bones:[SCNNode]
    let root=SCNNode()
    let segments:[SCNNode]
    private var pose:[Joint], prior:[Joint]
    private var state=Clip.idle
    private var elapsed=0.0, previous=0.0, fade=0.0
    private var started=false, autoLoad=false
    private var aim:Float=0
    private var reloadTime=0.9
    private var idleTime=0.0
    private var priorPosition=V.zero, priorAngles=V.zero

    init(compact:Bool = false,rotary:Bool = false) {
        self.rotary=rotary
        let asset=rotary ? Sidearm.rotaryAsset:compact ? Sidearm.shortAsset:Sidearm.asset
        data=asset
        length=rotary ? Weapon.mini.muzzle:compact ? 0.71:0.803
        let skeleton=SCNNode()
        root.addChildNode(skeleton)
        bones=asset.pivots.map { _ in
            let node=SCNNode()
            skeleton.addChildNode(node)
            return node
        }
        let identities=Array(repeating:NSValue(scnMatrix4:SCNMatrix4Identity),count:bones.count)
        for part in asset.parts {
            let node=SCNNode(geometry:part.geometry)
            let skin=SCNSkinner(baseGeometry:part.geometry,bones:bones,boneInverseBindTransforms:identities,
                                boneWeights:part.weights,boneIndices:part.joints)
            skin.skeleton=skeleton
            skeleton.addChildNode(node)
            node.skinner=skin
            node.boundingBox=(SCNVector3(-4,-4,-4),SCNVector3(4,4,4))
        }
        let plate=SCNNode()
        plate.simdPosition=rotary ? V(0.171,0.208,-0.347):V(0,-0.084,0.003)
        if rotary { plate.simdEulerAngles=V(-0.52,-0.11,0) }
        plate.simdScale=V(repeating:rotary ? 1.02:1.05)
        bones[asset.slide].addChildNode(plate)
        let mount=SCNNode(geometry:SCNBox(width:0.124,height:0.090,length:0.028,chamferRadius:0.006))
        mount.simdPosition=V(0,-0.007,0.006)
        mount.geometry?.firstMaterial?.diffuse.contents=UIColor(white:0.08,alpha:1)
        plate.addChildNode(mount)
        segments=FieldKit.counter(plate)
        pose=Array(asset.clips[0].prefix(bones.count))
        prior=pose
        if rotary { drawRotary() }
        else { render(.idle,0,aim:0) }
    }

    var ejection:V {
        if rotary { return bones[data.slide].simdConvertPosition(V(0.255,0.116,-0.316),to:nil) }
        return bones[data.frame].simdConvertPosition(V(0.074,-0.074,-0.221),to:nil)
    }
    var muzzle:V { bones[data.frame].simdConvertPosition(V(0,rotary ? 0:-0.081,-length),to:nil) }

    private func drawRotary() {
        sample(drive.clip.rawValue,drive.phase,drive.blend)
        let hip=1-drive.aim
        let load=drive.clip == .reload ? sin(Float(drive.phase)*Float.pi):0
        root.simdPosition=V(0.206+0.494*hip-0.307*load,-0.47-0.061*hip+0.012*load,-1.095-0.21*hip+0.32*load)
        // Aim local -Z at the same seven-unit endpoint as the projectile.
        let roll:Float=0.022+0.05*hip
        let p=root.simdPosition
        let x=p.x*cos(roll)+p.y*sin(roll), y=p.y*cos(roll)-p.x*sin(roll)
        let depth=7+p.z
        root.simdEulerAngles=V(atan2(-y,hypot(x,depth)),atan2(x,depth)-0.135*load,roll)
    }

    private func sample(_ index:Int,_ fraction:Double,_ blend:Float) {
        let frames=data.clips[index], count=bones.count
        let f=Float(min(1,max(0,fraction)))*Float(frames.count/count-1)
        let a=Int(f)*count, b=min(a+count,frames.count-count)
        let t=f-Float(Int(f))
        for i in 0..<count {
            let sample=frames[a+i].mix(frames[b+i],t)
            pose[i]=blend<1 ? prior[i].mix(sample,blend) : sample
            if rotary && i==data.frame {
                let body=simd_quatf(vector:pose[data.slide].q)
                pose[i].q=(body*simd_quatf(angle:Float(drive.spin),axis:V(0,0,1))).vector
            }
            bones[i].simdTransform=pose[i].matrix(data.pivots[i])
        }
    }

    // Interpolate the source at 24 fps. The rear and front iron sights share
    // y=0, so the fully raised pose has no sway, offset or artificial reticle.
    func render(_ clip:Clip,_ fraction:Double,aim:Float,blend:Float=1,sway:Float=0) {
        sample(clip.rawValue,fraction,blend)
        let raised=clip == .run ? Float(1) : clip == .runStart ? Float(fraction) :
            clip == .runEnd ? Float(1-fraction):0
        let load=clip == .reload ? sin(Float(fraction)*Float.pi):0
        let ready=1-aim
        root.simdPosition=V(0.375*ready-0.34*raised-0.32*load,
                            -0.19*ready+0.10*load+sway*ready,
                            -1.10-0.21*ready-0.37*raised-0.44*load)
        root.simdEulerAngles=V(0.115*ready,0.30*ready-0.26*raised-0.24*load,0.11*ready)
        if blend<1 {
            root.simdPosition=priorPosition+(root.simdPosition-priorPosition)*blend
            root.simdEulerAngles=priorAngles+(root.simdEulerAngles-priorAngles)*blend
        }
    }

    private func begin(_ next:Clip,blend:Double=0.08) {
        prior=pose
        priorPosition=root.simdPosition
        priorAngles=root.simdEulerAngles
        state=next
        elapsed=0
        fade=blend
    }

    func update(now:Double,walking:Bool,aimed:Bool,paused:Bool,reduced:Bool,
                shot:Bool,reload:Bool,duration:Double,inspect:Int=0,sprint:Bool=false) {
        if rotary {
            if drive.advance(now:now,walking:walking,aimed:aimed,paused:paused,reduced:reduced,
                             shot:shot,reload:reload,inspect:inspect,sprint:sprint) { prior=pose }
            drawRotary()
            return
        }
        let dt=previous>0 && !paused ? min(0.1,max(0,now-previous)):0
        previous=now
        if paused {
            render(.idle,0,aim:1)
            return
        }
        elapsed+=dt
        idleTime+=dt
        if !started {
            started=true
            if !reduced && !aimed { begin(.take,blend:0) }
        }
        if reduced {
            aim=aimed ? 1:0
            begin(.idle,blend:0)
            render(.idle,0,aim:aim)
            return
        }
        if shot || reload {
            autoLoad=shot && reload
            reloadTime=duration-(autoLoad ? 0.10:0)
            begin(shot ? .shoot:.reload,blend:state == .idle ? 0.025:0.09)
        }
        let stride=walking && !aimed
        if (state == .runStart || state == .run) && !stride {
            begin(.runEnd,blend:0.14)
        }
        if state == .idle && stride { begin(.runStart) }
        if state == .take && aimed { begin(.idle) }
        let length:Double
        switch state {
        case .idle: length=1
        case .take: length=0.50
        case .runStart: length=0.36
        case .run: length=2.35
        case .runEnd: length=aimed ? 0.21:0.42
        case .shoot: length=autoLoad ? 0.10:0.30
        case .reload: length=reloadTime
        case .hide: length=0.42
        }
        var phase=elapsed/length
        if state == .run { phase.formTruncatingRemainder(dividingBy:1) }
        else if phase>=1 && state != .idle {
            if state == .shoot && autoLoad { begin(.reload) }
            else if state == .runStart { begin(.run,blend:0) }
            else { begin(.idle) }
            phase=0
        }
        if state == .shoot && autoLoad { phase *= 0.32 }
        let ads=aimed && state != .reload && state != .runEnd
        aim=min(1,max(0,aim+Float(dt)*(ads ? 6:-6)))
        let breathing=state == .idle ? sin(Float(idleTime)*2.2)*0.006:0
        render(state,phase,aim:aim*aim*(3-2*aim),
               blend:fade>0 ? Float(min(1,elapsed/fade)):1,sway:breathing)
    }
}
