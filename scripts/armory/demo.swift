// Offline contact reel. Compile with the phone's SceneKit viewmodel via demo.sh.
// The camera feed stays off. Each flash and its PCM cue share the same timeline.
import Foundation

let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
renderer.autoenablesDefaultLighting=false
let dimensions=CGSize(width:1280,height:720)
let fps=30.0
let sampleRate=44100
let design=NSColor(srgbRed:0.62,green:0.98,blue:0.8,alpha:1)
let ink=NSColor(white:0.98,alpha:1)
let categories=["SIDEARM","SUBMACHINE GUN","RIFLE","SHOTGUN","PRECISION",
                "MACHINE GUN","LAUNCHER","THROWABLE"]
let feature=CommandLine.arguments.contains("--minigun")
let demoIDs=feature ? [33]:[0,15,3,5,29,33,35,6]
let fast=CommandLine.arguments.contains("--proof")
var n=0
var sounds=""
var chapters=""

func backdrop(_ item:Weapon,_ section:Int) -> CGImage {
    let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:Int(dimensions.width),
        pixelsHigh:Int(dimensions.height),bitsPerSample:8,samplesPerPixel:4,
        hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
    let context=NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current=context
    defer { NSGraphicsContext.restoreGraphicsState() }
    let dark=NSColor(srgbRed:0.07,green:0.095,blue:0.113,alpha:1)
    let fog=NSColor(srgbRed:0.536,green:0.569,blue:0.59,alpha:1)
    let gradient=NSGradient(colors:[fog,NSColor(srgbRed:0.30,green:0.358,blue:0.387,alpha:1),dark])!
    gradient.draw(in:NSRect(origin:.zero,size:dimensions),relativeCenterPosition:NSPoint(x:0.24,y:-0.14))
    func label(_ text:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,
               weight:NSFont.Weight = .semibold,kern:CGFloat=0,mono:Bool=false) {
        let font=mono ? NSFont.monospacedSystemFont(ofSize:size,weight:weight)
                      : NSFont.systemFont(ofSize:size,weight:weight)
        (text as NSString).draw(at:NSPoint(x:x,y:y),withAttributes:[
            .font:font,.foregroundColor:color,.kern:kern])
    }
    for i in demoIDs.indices {
        (i==section ? design : ink.withAlphaComponent(0.26)).setFill()
        NSRect(x:50+CGFloat(i)*32,y:675,width:26,height:3).fill()
    }
    label("POPBACK     /     ARMORY",49,636,15,design,kern:2.2)
    label(item.title,47,557,62,ink,weight:.bold,kern:-1.3)
    label(categories[item.group],50,534,15,ink.withAlphaComponent(0.9),kern:1.7)
    let line=item.lob ? "SINGLE THROW" : "\(item.capacity)  RDS   /   \(item.intervalMS) MS"
    label(line,50,501,16,design,weight:.medium,kern:0.5,mono:true)
    let art=URL(fileURLWithPath:"../ios/Popback/Resources/Sidearm/Armory/\(item.rawValue).png")
    if let thumb=NSImage(contentsOf:art) {
        context.imageInterpolation = .high
        thumb.draw(in:NSRect(x:45,y:341,width:286,height:123),from:.zero,
                   operation:.sourceOver,fraction:1)
    }
    let chapter=feature ? "M134   /   3D":String(format:"%02d / %02d",section+1,demoIDs.count)
    label(chapter,1130,643,18,ink.withAlphaComponent(0.83),weight:.regular,mono:true)
    label("V 0.6.8     /     3D VIEW",50,39,13,ink.withAlphaComponent(0.68),kern:1.8)
    context.flushGraphics()
    return rep.cgImage!
}

for (section,id) in demoIDs.enumerated() {
    autoreleasepool {
        let item=Weapon(rawValue:id)!
        let rig=Rig(carbine:item.long,item:item)
        rig.scene.background.contents=backdrop(item,section)
        renderer.scene=rig.scene
        renderer.pointOfView=rig.camera
        let first=feature ? 3.5:item.rigged ? 1.38 : 1.12
        let rounds=feature ? item.capacity:min(item.capacity,[4,13,9,2,2,36,2,1][section])
        let interval=Double(item.intervalMS)*0.001
        let hipRounds=feature ? 27:[1,4,3,1,1,15,1,1][section]
        let aimStart=first+interval*Double(hipRounds-1)+0.32
        let sightFire=aimStart+0.47
        func onset(_ index:Int) -> Double {
            if index<hipRounds { return first+Double(index)*interval }
            return max(first+Double(hipRounds)*interval,sightFire)+Double(index-hipRounds)*interval
        }
        let last=onset(rounds-1)
        let refill=last+(rounds==item.capacity ? 0 : (item.group==4 ? 0.77:0.43))
        let inspect=refill+item.reload+0.53
        let duration=inspect+(feature ? 11.85:0)
        var played=0,loaded=false
        let start=n
        let frameCount=Int(ceil(duration*fps))
        if feature {
            let steps:[(Double,String)]=[(0,"Equip / Walk / Sprint"),(first,"Burst"),
                (aimStart,"Aim"),(refill,"Reload"),(inspect,"Inspect"),(inspect+9.7,"Stow / Equip")]
            for (index,segment) in steps.enumerated() {
                let stop=index+1<steps.count ? Int(round(steps[index+1].0*fps)):frameCount
                chapters+="\(Int(round(segment.0*fps)))\t\(stop)\t\(segment.1)\n"
            }
        } else {
            chapters+="\(n)\t\(n+frameCount)\t\(item.title)\n"
        }
        func cue(_ name:String,_ time:Double) {
            let sample=Int(((Double(start)/fps+time)*Double(sampleRate)).rounded())
            sounds+="\(sample)\t\(name)\n"
        }
        if item == .mini {
            // The loop is continuous even when two shots share a display frame.
            for (a,b) in [(0,hipRounds),(hipRounds,rounds)] {
                cue("spin",onset(a))
                cue("burst",onset(a+1))
                cue("brake",min(refill,onset(b-1)+interval))
            }
        }
        for frame in 0..<frameCount {
            autoreleasepool {
                let t=Double(frame)/fps
                let now=t+0.001
                let next=onset(played)
                let shot=played<rounds && t+0.5/fps>=next
                let reload = !loaded && t+0.5/fps>=refill
                let walking=feature ? (t>1.10 && t<3.13):(t>0.38 && t<0.78)
                let aimed = !item.lob && t>aimStart && t<last+0.22
                if shot {
                    if item != .mini { cue(item.report+String(played%2),next) }
                    played+=1
                }
                if reload {
                    loaded=true
                    if !item.lob { cue("load_"+item.handling,refill) }
                }
                let ammo=t>=refill+item.reload ? item.capacity : item.capacity-played
                SCNTransaction.begin()
                SCNTransaction.disableActions=true
                rig.showAmmo(ammo)
                if let pistol=rig.sidearm {
                    pistol.update(now:now,walking:walking,aimed:aimed,paused:false,
                                  reduced:false,shot:shot,reload:reload,duration:item.reload,
                                  inspect:feature && t>=inspect ? 1:0,sprint:feature && t>2.03 && walking)
                } else {
                    rig.update(now:now,walking:walking,aiming:aimed,paused:false,
                               reduced:false,shot:shot,reload:reload,ammo:ammo)
                }
                rig.effects(now:now,shot:shot,paused:false,reduced:false)
                SCNTransaction.commit()
                SCNTransaction.flush()
                if !fast || [19,Int(round(first*fps)),Int(round(first*fps))+1,Int(round((aimStart+0.32)*fps)),
                             Int((refill+item.reload*0.44)*fps),frameCount-1].contains(frame) {
                    let image=renderer.snapshot(atTime:Double(n)/fps,with:dimensions,antialiasingMode:.multisampling4X)
                    let rep=NSBitmapImageRep(data:image.tiffRepresentation!)!
                    let jpg=rep.representation(using:.jpeg,properties:[.compressionFactor:0.97])!
                    let name=fast ? "\(id)-\(frame).jpg":String(format:"%04d.jpg",n)
                    try! jpg.write(to:output.appendingPathComponent(name))
                }
                n+=1
            }
        }
        precondition(played==rounds && loaded)
        print(item.title,frameCount,"frames",played,"shots")
    }
}
try sounds.write(to:output.appendingPathComponent("sounds.tsv"),atomically:true,encoding:.utf8)
try chapters.write(to:output.appendingPathComponent("chapters.tsv"),atomically:true,encoding:.utf8)
