import SceneKit
import SwiftUI

// Camera-space model with an independently animated slide and magazine.
struct Blaster: UIViewRepresentable {
    var ammo: Int
    var event: Effect?
    var stamp: Double
    var side: Side
    var reducedMotion: Bool

    final class Rig {
        let model = SCNNode()
        let cell = SCNNode()
        let slide = SCNNode()
        let scene = SCNScene()
        let camera = SCNNode()
        let rack = SCNNode()
        var lastEvent: Double = 0

        init() {
            let base = scene.rootNode
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 52
            camera.camera?.projectionDirection = .vertical
            camera.camera?.zNear = 0.04
            base.addChildNode(camera)
            base.addChildNode(rack)
            rack.position = SCNVector3(0.34, -0.30, -1.24)
            rack.eulerAngles = SCNVector3(0.15, 0.35, 0.022)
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
            light(.ambient,430,SCNVector3Zero,.white)
            light(.omni,870,SCNVector3(-1.4,1.9,0.15),UIColor(red:1,green:0.91,blue:0.8,alpha:1))
            light(.omni,760,SCNVector3(1.8,1.2,-2),UIColor(red:0.72,green:0.83,blue:1,alpha:1))
        }

        func animate(reload: Bool) {
            for n in [model,slide,cell] {
                n.removeAllActions()
                n.position = SCNVector3Zero
                n.eulerAngles = SCNVector3Zero
            }
            if reload {
                model.runAction(.sequence([.rotateBy(x:0.06,y:0.48,z:0.38,duration:0.24),.wait(duration:0.34),
                                           .rotateBy(x:-0.06,y:-0.48,z:-0.38,duration:0.3)]))
                model.runAction(.sequence([.moveBy(x:0.22,y:0.19,z:-0.37,duration:0.24),.wait(duration:0.34),
                                           .moveBy(x:-0.22,y:-0.19,z:0.37,duration:0.3)]))
                cell.runAction(.sequence([.moveBy(x:0,y:-0.26,z:0.078,duration:0.25),.wait(duration:0.15),
                                          .moveBy(x:0,y:0.26,z:-0.078,duration:0.2)]))
            } else {
                model.runAction(.sequence([.rotateBy(x:0.088,y:0,z:0.014,duration:0.052),
                                           .rotateBy(x:-0.098,y:0,z:-0.014,duration:0.12),
                                           .rotateBy(x:0.01,y:0,z:0,duration:0.098)]))
                slide.runAction(.sequence([.moveBy(x:0,y:0,z:0.085,duration:0.055),
                                           .moveBy(x:0,y:0,z:-0.085,duration:0.11)]))
            }
        }
    }
    func makeCoordinator() -> Rig { Rig() }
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
        guard stamp > rig.lastEvent else { return }
        rig.lastEvent = stamp
        guard !reducedMotion else { return }
        switch event {
        case .fire(let who, _):
            if who == side { rig.animate(reload: ammo == 0) }
        case .reload(let who):
            if who == side { rig.animate(reload: true) }
        default: break
        }
    }
}

// Shared AR practice opponent. The Android atlas is rendered from this hierarchy.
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
                box(bronze,s*0.05,-0.029,b*0.034,0.085,0.009,0.01).eulerAngles.z = -s*0.73
                box(olive,s*0.083,-0.081,b*0.034,0.009,0.059,0.01).eulerAngles.z = s*0.09
                box(black,s*0.086,-0.12,b*0.034,0.01,0.041,0.011)
                box(black,s*0.08,-0.139,b*0.034,0.022,0.006,0.011)
            }
        }
        part(SCNCylinder(radius:0.025,height:0.024),black,0,-0.016,0)
        box(gunmetal,0,-0.044,0,0.026,0.045,0.029)
        let prop = SCNNode()
        prop.position = SCNVector3(0,-0.081,0)
        prop.eulerAngles.z = 0.16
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
            if rotor.name == "cw" { rotor.eulerAngles.y = angle }
            if rotor.name == "ccw" { rotor.eulerAngles.y = -angle + 0.8 }
        }
    }
}
