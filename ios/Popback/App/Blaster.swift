import SceneKit
import SwiftUI

// Camera-space model with an independently animated slide and power cell.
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
        let bright = SCNMaterial()
        let dark = SCNMaterial()
        var lamps: [SCNNode] = []
        var lastEvent: Double = 0
        var displayed = -1

        init() {
            let base = scene.rootNode
            camera.camera = SCNCamera()
            camera.camera?.fieldOfView = 52
            camera.camera?.projectionDirection = .vertical
            camera.camera?.zNear = 0.04
            base.addChildNode(camera)
            base.addChildNode(rack)
            rack.position = SCNVector3(0.36, -0.31, -1.23)
            rack.eulerAngles = SCNVector3(0.085, 0.19, 0.065)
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
            let steel = paint(UIColor(white: 0.32, alpha: 1), gloss: 0.69)
            let ceramic = paint(UIColor(red: 0.83, green: 0.81, blue: 0.74, alpha: 1))
            let carbon = paint(UIColor(white: 0.112, alpha: 1))
            let teal = paint(UIColor(red: 0.04, green: 0.36, blue: 0.38, alpha: 1))
            let orange = paint(UIColor(red: 1, green: 0.29, blue: 0.03, alpha: 1))
            bright.lightingModel = .constant
            bright.diffuse.contents = UIColor(red: 0.31, green: 1, blue: 0.95, alpha: 1)
            dark.diffuse.contents = UIColor(white: 0.035, alpha: 1)

            @discardableResult
            func block(_ m: SCNMaterial, _ x: Float, _ y: Float, _ z: Float,
                       _ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ bevel: CGFloat = 0.004,
                       _ parent: SCNNode? = nil) -> SCNNode {
                let geo = SCNBox(width: w, height: h, length: d, chamferRadius: bevel)
                geo.materials = [m]
                let n = SCNNode(geometry: geo)
                n.position = SCNVector3(x,y,z)
                (parent ?? model).addChildNode(n)
                return n
            }
            func collar(_ m: SCNMaterial, _ z: Float, _ radius: CGFloat, _ depth: CGFloat) {
                let tube = SCNCylinder(radius: radius, height: depth)
                tube.materials = [m]
                let n = SCNNode(geometry: tube)
                n.eulerAngles.x = .pi / 2
                n.position.z = z
                model.addChildNode(n)
            }
            collar(orange,-0.565,0.093,0.11)
            collar(carbon,-0.51,0.106,0.03)
            collar(bright,-0.488,0.096,0.016)
            collar(steel,-0.43,0.093,0.105)
            for i in 0..<4 { collar(carbon, -0.468+Float(i)*0.022, 0.1, 0.01) }
            block(teal,0,0,-0.25,0.22,0.218,0.34,0.038)
            block(carbon,0,-0.018,0.019,0.263,0.269,0.488,0.042)
            block(ceramic,0,0,0.026,0.271,0.218,0.388,0.032)
            block(carbon,0,-0.054,-0.047,0.278,0.087,0.506,0.014)
            for s: Float in [-1, 1] {
                block(bright,s*0.111,0.047,-0.277,0.006,0.013,0.19,0.002)
                block(teal,s*0.115,0.1,0.031,0.038,0.028,0.304)
                block(carbon,s*0.134,0.033,0.042,0.011,0.07,0.244,0.005)
                for i in 0..<6 {
                    block(i < 2 ? orange : steel,s*0.144,0.03,-0.06+Float(i)*0.036,0.012,0.061,0.019,0.003).eulerAngles.x = -0.33
                    block(carbon,s*0.113,-0.013,-0.372+Float(i)*0.037,0.013,0.153,0.014).eulerAngles.x = -0.22
                }
            }
            block(carbon,0,0.117,-0.192,0.127,0.027,0.41)
            for i in 0..<12 { block(steel,0,0.136,-0.368+Float(i)*0.029,0.12,0.013,0.016,0.002) }
            block(carbon,0,0.154,-0.384,0.047,0.065,0.024)
            block(bright,0,0.17,-0.37,0.018,0.019,0.005,0.001)
            block(steel,0,0.145,-0.036,0.149,0.028,0.097)
            for s: Float in [-1, 1] {
                block(carbon,s*0.067,0.193,-0.036,0.017,0.093,0.066)
                block(bright,s*0.065,0.17,0.001,0.014,0.015,0.005,0.001)
            }
            block(carbon,0,0.234,-0.036,0.145,0.017,0.068)
            block(steel,0,0.136,0.15,0.143,0.033,0.25,0.005,slide)
            for i in 0..<8 {
                block(carbon,0,0.157,0.057+Float(i)*0.024,0.139,0.012,0.017,0.003,slide)
            }
            block(orange,0,0.145,0.272,0.14,0.023,0.021,0.003,slide)
            block(carbon,0,-0.18,-0.098,0.206,0.22,0.139,0.014,cell)
            block(teal,0,-0.242,-0.1,0.214,0.069,0.147,0.008,cell)
            block(carbon,0,-0.25,0.187,0.2,0.43,0.2,0.031).eulerAngles.x = -0.25
            block(carbon,0,0,0.301,0.268,0.234,0.158,0.032)
            block(steel,0,0.03,0.357,0.241,0.171,0.075,0.02)
            block(dark,0,0.028,0.391,0.207,0.151,0.036,0.015)
            for digit in 0...1 {
                for i in 0..<7 {
                    let x = Float([0,1,1,0,-1,-1,0][i])
                    let y = Float([2,1,-1,-2,-1,1,0][i])
                    let n = block(bright,(Float(digit)-0.5)*0.06+x*0.02,0.045+y*0.018,0.412,
                                  x == 0 ? 0.034 : 0.007,x == 0 ? 0.007 : 0.03,0.003,0.001)
                    lamps.append(n)
                }
            }
            for i in 0..<6 {
                lamps.append(block(bright,-0.069+Float(i)*0.0276,-0.018,0.413,0.021,0.011,0.005,0.001))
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
            light(.ambient,370,SCNVector3Zero,.white)
            light(.omni,870,SCNVector3(-1.4,1.9,0.15),UIColor(red:1,green:0.91,blue:0.8,alpha:1))
            light(.omni,460,SCNVector3(1.8,0.8,-1.62),.cyan)
        }

        func update(ammo: Int) {
            guard ammo != displayed else { return }
            displayed = ammo
            for i in lamps.indices {
                if i<14 {
                    let bits = [63,6,91,79,102,109,125][i<7 ? 0 : min(6,max(0,ammo))]
                    lamps[i].isHidden = bits & (1 << (i % 7)) == 0
                } else { lamps[i].isHidden = i-14 >= ammo }
            }
        }

        func animate(reload: Bool) {
            for n in [model,slide,cell] {
                n.removeAllActions()
                n.position = SCNVector3Zero
                n.eulerAngles = SCNVector3Zero
            }
            if reload {
                model.runAction(.sequence([.rotateBy(x: -0.16,y:0,z:0.78,duration:0.24),.wait(duration:0.34),
                                           .rotateBy(x:0.16,y:0,z:-0.78,duration:0.3)]))
                cell.runAction(.sequence([.moveBy(x:0,y:-0.26,z:0,duration:0.25),.wait(duration:0.15),
                                          .moveBy(x:0,y:0.26,z:0,duration:0.2)]))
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
        rig.update(ammo: ammo)
        guard stamp > rig.lastEvent else { return }
        rig.lastEvent = stamp
        guard !reducedMotion else { return }
        switch event {
        case .fire(let who, _), .reflect(let who):
            if who == side { rig.animate(reload: false) }
        case .reload(let who):
            if who == side { rig.animate(reload: true) }
        default: break
        }
    }
}
