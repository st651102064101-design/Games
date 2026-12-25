#!/bin/sh
# Bake both SceneKit rigs into 6x6 sheets matching Blaster.java on Android.
set -eu
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
out="$ROOT/android/app/src/main/res/drawable-nodpi"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
cd "$scratch"
cat > main.swift <<'SWIFT'
import Foundation
import SceneKit
import AppKit
typealias UIColor = NSColor
struct Blaster {
SWIFT
sed -n '/    final class Rig {/,/    func makeCoordinator/{/    func makeCoordinator/!p;}' "$ROOT/ios/Popback/App/Blaster.swift" >>main.swift
cat >> main.swift <<'SWIFT'
}
let w=896,h=448
let renderer=SCNRenderer(device:MTLCreateSystemDefaultDevice(),options:nil)
for gun in ["blaster","carbine"] {
 let rig = Blaster.Rig(carbine:gun=="carbine")
 renderer.scene=rig.scene
 renderer.pointOfView=rig.camera
 renderer.autoenablesDefaultLighting=false
 rig.scene.background.contents=NSColor.clear
 let count=36
 for n in 0..<count {
  autoreleasepool {
   let t = Double(n-1)/30
   let r = Double(n-9)/30
   var roll=0.0, recoil=0.0, slide=0.0, release=0.0, assist=0.0
   if n>0 && n<9 {
     recoil=t<0.052 ? t/0.052 : max(-0.11,1-(t-0.052)/0.109)
     if t>0.172 { recoil = -0.11*(1-(t-0.172)/0.098) }
     slide=max(0,min(t/0.055,1-(t-0.055)/0.11))
   } else if n>=9 {
     roll=max(0,min(r/0.24,1,1-(r-0.58)/0.30))
     release=max(0,min(r/0.25,1,1-(r-0.40)/0.20))
     assist=max(0,min(r/0.25,1,1-(r-0.40)/0.25))
   }
   rig.model.position=SCNVector3(0.22*roll,0.155*roll,-0.37*roll)
   rig.model.eulerAngles=SCNVector3(0.06*roll+0.088*recoil,0.48*roll,0.23*roll+0.014*recoil)
   rig.cell.position=SCNVector3(0,-0.26*release,0.078*release)
   rig.support.position=SCNVector3(0,-0.32*assist,0.12*assist)
   rig.slide.position=SCNVector3(0,0,0.085*slide)
   SCNTransaction.flush()
   let photo=renderer.snapshot(atTime:Double(n),with:CGSize(width:w,height:h),antialiasingMode:.multisampling4X)
   let rep=NSBitmapImageRep(data:photo.tiffRepresentation!)!
   try! rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:String(format:"%@%02d.png",gun,n)))
  }
 }
}
SWIFT
swiftc -swift-version 5 main.swift -o render
./render
for name in blaster carbine; do
    ffmpeg -loglevel error -i "$name%02d.png" -vf "crop=672:336:224:112,tile=6x6" -frames:v 1 "$name.png"
    cwebp -quiet -q 89 -alpha_q 95 "$name.png" -o "$out/$name.webp"
done
