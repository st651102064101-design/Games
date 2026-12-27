import Vision
import CoreImage
let context=CIContext()
for name in ["fist.jpg","Throw_Pillow.JPG"] {
 let url=URL(fileURLWithPath:CommandLine.arguments[1]+"/"+name)
 let r=VNGenerateForegroundInstanceMaskRequest()
 let handler=VNImageRequestHandler(url:url)
 try handler.perform([r])
 let obs=r.results!.first!
 let cut=try obs.generateMaskedImage(ofInstances:obs.allInstances,from:handler,croppedToInstancesExtent:false)
 try context.writePNGRepresentation(of:CIImage(cvPixelBuffer:cut),to:URL(fileURLWithPath:CommandLine.arguments[2]+"/"+name+".png"),format:.RGBA8,colorSpace:CGColorSpaceCreateDeviceRGB())
}
