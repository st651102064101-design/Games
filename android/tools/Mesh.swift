// Vertex stream: position (3 x int16), unit normal, RGB, joint, finish, UV (2 x uint16).
// Keep vertices indexed within each batch so OpenGL ES 2 devices need no extensions.
let destination = URL(fileURLWithPath:CommandLine.arguments[1])
struct Batch {
    var vertices = Data()
    var elements = [UInt16]()
    var count:Int { vertices.count/18 }
}
func pack(_ root:SCNNode,_ name:String,_ rig:Rig?) throws {
    var batches = [Batch]()
    var batch = Batch()
    func visit(_ node:SCNNode,_ group:Int) {
        guard !node.isHidden || node.name=="segment" || node.name=="front" else { return }
        var id=group
        if let rig {
            if node === rig.slide { id=1 }
            if node === rig.support { id=2 }
            if node === rig.cell { id=3 }
            if node === rig.finger { id=4 }
            if node === rig.thrown { id=5 }
            if node.name=="front" { id=rig.rifle || rig.weapon.action=="wheel" ? 35:34 }
            if node.name=="segment", let index=rig.segments.firstIndex(where: { $0 === node }) {
                // 6...19 move with the pistol slide, 20...33 with the rifle body.
                id=(rig.rifle || rig.weapon.action=="wheel" ? 20 : 6)+index
            }
        }
        if name=="panel",node.name=="segment",let index=digits.firstIndex(where: { $0 === node }) {
            id=20+index
        }
        if node.name=="turret" { id=1 }
        if node.name=="cw" || node.name=="ccw" { id=2 }
        defer { for child in node.childNodes { visit(child,id) } }
        guard let geo=node.geometry, let mat=geo.firstMaterial,
              let positions=geo.sources(for:.vertex).first,let normals=geo.sources(for:.normal).first,
              mat.transparency>0.2 || mat.name=="blur" else { return }
        if batch.count+positions.vectorCount>65535 { batches.append(batch);batch=Batch() }
        let base=batch.count
        var color=SIMD3<Float>(repeating:0.2)
        let coords=geo.sources(for:.texcoord).first
        let finish:UInt8
        switch mat.name {
        case "kit.fabric": finish=1
        case "kit.metal": finish=2
        case "blur": finish=4
        default: finish=mat.lightingModel == .constant ? 3 : 0
        }
        if let s=mat.name, s.contains(",") {
            let rgb=s.split(separator:",").compactMap { Float($0) }
            if rgb.count==3 { color=SIMD3(rgb[0],rgb[1],rgb[2]) }
        } else if let value=(mat.diffuse.contents as? NSColor)?.usingColorSpace(.sRGB) {
            color=SIMD3(Float(value.redComponent),Float(value.greenComponent),Float(value.blueComponent))
        }
        func read(_ s:SCNGeometrySource,_ i:Int) -> SIMD3<Float> {
            s.data.withUnsafeBytes { bytes in
                func v(_ k:Int) -> Float {
                    let offset=s.dataOffset+i*s.dataStride+k*s.bytesPerComponent
                    return s.bytesPerComponent==4 ? bytes.loadUnaligned(fromByteOffset:offset,as:Float.self) :
                        Float(bytes.loadUnaligned(fromByteOffset:offset,as:Double.self))
                }
                return SIMD3(v(0),v(1),s.componentsPerVector>2 ? v(2) : 0)
            }
        }
        // SceneKit stores some parametric primitives as reusable unit meshes.
        // Recover their local dimensions before applying the hierarchy transform.
        var low=SIMD3<Float>(repeating:Float.infinity),high = -low
        for i in 0..<positions.vectorCount {
            let v=read(positions,i)
            low=simd_min(low,v)
            high=simd_max(high,v)
        }
        let box=geo.boundingBox
        let a=SIMD3<Float>(Float(box.min.x),Float(box.min.y),Float(box.min.z))
        let b=SIMD3<Float>(Float(box.max.x),Float(box.max.y),Float(box.max.z))
        var size=(b-a)/(high-low)
        for k in 0..<3 where !size[k].isFinite || size[k]<=0 { size[k]=1 }
        var local=simd_float4x4(diagonal:SIMD4(size,1))
        local.columns.3=SIMD4((a+b-(low+high)*size)/2,1)
        let matrix=node.simdConvertTransform(local,to:root)
        let normalMatrix=matrix.inverse.transpose
        for i in 0..<positions.vectorCount {
            let p=matrix*SIMD4(read(positions,i),1)
            let n=simd_normalize(normalMatrix*SIMD4(read(normals,i),0))
            for k in 0..<3 {
                var v=Int16(clamping:Int((p[k]*16000).rounded())).littleEndian
                withUnsafeBytes(of:&v) { batch.vertices.append(contentsOf:$0) }
            }
            for k in 0..<3 {
                batch.vertices.append(UInt8(bitPattern:Int8(clamping:Int(n[k].isFinite ? n[k]*127:0))))
            }
            for k in 0..<3 { batch.vertices.append(UInt8(clamping:Int(color[k]*255))) }
            batch.vertices.append(contentsOf:[UInt8(id),finish])
            if finish==1 || finish==2 {
                guard let coords, coords.vectorCount==positions.vectorCount else { fatalError("Missing UV coordinates") }
                let uv=read(coords,i)
                for k in 0...1 {
                    precondition(uv[k]>=0 && uv[k]<=1)
                    var value=UInt16((uv[k]*65535).rounded()).littleEndian
                    withUnsafeBytes(of:&value) { batch.vertices.append(contentsOf:$0) }
                }
            } else { batch.vertices.append(contentsOf:[0,0,0,0]) }
        }
        for element in geo.elements {
            let stride=element.bytesPerIndex
            element.data.withUnsafeBytes { data in
                func index(_ i:Int) -> UInt16 {
                    let v = stride==1 ? Int(data[i]) : stride==2 ?
                        Int(data.loadUnaligned(fromByteOffset:i*2,as:UInt16.self)):
                        Int(data.loadUnaligned(fromByteOffset:i*4,as:UInt32.self))
                    precondition(v<positions.vectorCount)
                    return UInt16(base+v)
                }
                if element.primitiveType == .triangles {
                    for j in 0..<(element.primitiveCount*3) { batch.elements.append(index(j)) }
                } else if element.primitiveType == .triangleStrip {
                    for j in 0..<element.primitiveCount {
                        batch.elements.append(contentsOf:[index(j+j%2),index(j+1-j%2),index(j+2)])
                    }
                }
            }
        }
    }
    visit(root,0)
    batches.append(batch)
    var result=Data()
    func size(_ v:Int) { var x=UInt32(v).littleEndian; withUnsafeBytes(of:&x) { result.append(contentsOf:$0) } }
    size(batches.count)
    for batch in batches {
        size(batch.count)
        size(batch.elements.count)
        result.append(batch.vertices)
        batch.elements.withUnsafeBytes { result.append(contentsOf:$0) }
    }
    print(name,batches.reduce(0){$0+$1.count},"vertices",batches.reduce(0){$0+$1.elements.count/3},"triangles")
    try result.write(to:destination.appendingPathComponent(name+".bin"))
}
// Export the gloves, sleeves, optics and counter only once per grip.
// Bodies stay in Sidearm/Armory for both platforms.
for (item,name) in [(Weapon.rifle,"long"),(.m2010,"scope"),(.colt,"pistol"),
                    (.python357,"revolver"),(.grenade,"throw")] {
    let rig=Rig(carbine:item.long,item:item,kitOnly:true)
    try pack(rig.model,"grip-"+name,rig)
}
// The live sidearm palette moves the whole panel with the GLB slide.
let plate=SCNNode()
let mount=SCNNode(geometry:SCNBox(width:0.124,height:0.090,length:0.028,chamferRadius:0.006))
mount.simdPosition=SIMD3(0,-0.007,0.006)
mount.geometry?.firstMaterial?.diffuse.contents=NSColor(white:0.08,alpha:1)
plate.addChildNode(mount)
let digits=FieldKit.counter(plate)
try pack(plate,"panel",nil)
try pack(DroneModel.build(),"aircraft",nil)
let spark=SCNNode(geometry:SCNSphere(radius:0.05))
spark.geometry?.firstMaterial?.diffuse.contents=NSColor.orange
try pack(spark,"spark",nil)
