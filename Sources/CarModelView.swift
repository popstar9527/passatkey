import SwiftUI
import SceneKit
import UIKit

/// 用 SceneKit 拼出来的一台上汽大众帕萨特 B8（改款）比例三厢轿车：
/// 车身与座舱都用「侧面轮廓挤出」生成，轮廓按实车照片（4933×1836×1469、轴距 2871）对齐；
/// 四门、四窗、尾门是独立节点，随车况开合；车漆可在设置里更换。
struct CarSceneView: UIViewRepresentable {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool
    var paintHex: String

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView(frame: .zero)
        view.backgroundColor = .clear
        view.isOpaque = false
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.autoenablesDefaultLighting = false
        view.preferredFramesPerSecond = 60

        let controller = CarSceneController()
        view.scene = controller.scene
        view.pointOfView = controller.cameraNode
        context.coordinator.controller = controller
        controller.apply(doors: doors, windows: windows, locked: locked, paintHex: paintHex, animated: false)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        context.coordinator.controller?.apply(doors: doors, windows: windows, locked: locked, paintHex: paintHex, animated: true)
    }

    final class Coordinator {
        var controller: CarSceneController?
    }
}

// MARK: - 场景

final class CarSceneController {
    let scene = SCNScene()
    let cameraNode = SCNNode()
    private let carRoot = SCNNode()

    private var pivots: [DoorSlot: SCNNode] = [:]
    private var openAngles: [DoorSlot: Float] = [:]
    private var windowNodes: [DoorSlot: SCNNode] = [:]
    private var windowClosedY: [DoorSlot: Float] = [:]
    private var tailgatePivot: SCNNode?
    private var paintMats: [SCNMaterial] = []
    private var underglow: SCNMaterial?
    private var rimMats: [SCNMaterial] = []

    /// 车漆默认按实车照片取近黑色
    private var currentPaint = UIColor(red: 0.045, green: 0.048, blue: 0.055, alpha: 1)
    private let glass = UIColor(red: 0.045, green: 0.06, blue: 0.085, alpha: 1)
    private let chrome = UIColor(white: 0.78, alpha: 1)
    private let darkTrim = UIColor(white: 0.09, alpha: 1)

    init() {
        buildGround()
        buildLights()
        buildCamera()
        buildCar()
        scene.rootNode.addChildNode(carRoot)
    }

    // MARK: 状态驱动

    func apply(doors: DoorState, windows: WindowState, locked: Bool, paintHex: String, animated: Bool) {
        let doorTargets: [DoorSlot: Bool] = [
            .frontLeft: doors.frontLeft || doors.generic,
            .frontRight: doors.frontRight,
            .rearLeft: doors.rearLeft,
            .rearRight: doors.rearRight
        ]
        let windowTargets: [DoorSlot: Bool] = [
            .frontLeft: windows.frontLeft,
            .frontRight: windows.frontRight,
            .rearLeft: windows.rearLeft,
            .rearRight: windows.rearRight
        ]

        if let hexColor = UIColor(hex: paintHex) { currentPaint = hexColor }

        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.55 : 0
        SCNTransaction.animationTimingFunction = CAMediaTimingFunction(name: .easeInEaseOut)

        for (slot, isOpen) in doorTargets {
            guard let pivot = pivots[slot], let maxAngle = openAngles[slot] else { continue }
            pivot.eulerAngles = SCNVector3(0, isOpen ? maxAngle : 0, 0)
        }

        for mat in paintMats { mat.diffuse.contents = currentPaint }

        SCNTransaction.animationDuration = animated ? 0.45 : 0
        for (slot, isOpen) in windowTargets {
            guard let node = windowNodes[slot], let closedY = windowClosedY[slot] else { continue }
            node.position.y = isOpen ? closedY - 0.30 : closedY
        }

        if let gate = tailgatePivot {
            gate.eulerAngles = SCNVector3(0, 0, doors.trunk ? 0.72 : 0)
        }

        SCNTransaction.animationDuration = animated ? 0.4 : 0
        let accent = locked
            ? UIColor(red: 0.16, green: 0.78, blue: 0.55, alpha: 1)
            : UIColor(red: 0.98, green: 0.55, blue: 0.18, alpha: 1)
        underglow?.emission.contents = accent
        underglow?.diffuse.contents = accent.withAlphaComponent(0.35)

        for mat in rimMats {
            mat.emission.contents = locked
                ? UIColor(white: 0, alpha: 0)
                : UIColor(red: 0.98, green: 0.55, blue: 0.18, alpha: 0.2)
        }

        SCNTransaction.commit()
    }

    // MARK: 地面与灯光

    private func buildGround() {
        let floor = SCNFloor()
        floor.reflectivity = 0.25
        floor.reflectionFalloffEnd = 4.5
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor(white: 0.055, alpha: 1)
        mat.roughness.contents = 0.8
        mat.metalness.contents = 0.1
        mat.lightingModel = .physicallyBased
        floor.materials = [mat]
        let floorNode = SCNNode(geometry: floor)
        scene.rootNode.addChildNode(floorNode)

        let glowMat = SCNMaterial()
        glowMat.lightingModel = .constant
        glowMat.diffuse.contents = UIColor(red: 0.16, green: 0.78, blue: 0.55, alpha: 0.35)
        glowMat.emission.contents = UIColor(red: 0.16, green: 0.78, blue: 0.55, alpha: 1)
        glowMat.writesToDepthBuffer = false
        underglow = glowMat

        let box = SCNBox(width: 4.2, height: 0.012, length: 1.62, chamferRadius: 0.2)
        box.materials = [glowMat]
        let glowNode = SCNNode(geometry: box)
        glowNode.position = SCNVector3(0, 0.02, 0)
        glowNode.renderingOrder = 5
        scene.rootNode.addChildNode(glowNode)

        let blobMat = SCNMaterial()
        blobMat.lightingModel = .constant
        blobMat.diffuse.contents = UIColor(white: 0, alpha: 0.42)
        blobMat.transparency = 0.55
        blobMat.writesToDepthBuffer = false
        let blob = SCNPlane(width: 5.6, height: 2.6)
        blob.materials = [blobMat]
        let blobNode = SCNNode(geometry: blob)
        blobNode.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        blobNode.position = SCNVector3(0, 0.006, 0)
        blobNode.renderingOrder = 4
        scene.rootNode.addChildNode(blobNode)
    }

    private func buildLights() {
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 1000
        key.light?.temperature = 5500
        key.light?.castsShadow = true
        key.light?.shadowMode = .deferred
        key.light?.shadowRadius = 9
        key.light?.shadowSampleCount = 16
        key.light?.shadowColor = UIColor(white: 0, alpha: 0.5)
        key.position = SCNVector3(5.0, 8.0, 5.5)
        key.look(at: SCNVector3(0, 0.6, 0))
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 420
        fill.light?.temperature = 6300
        fill.position = SCNVector3(-5.0, 3.8, -4.2)
        scene.rootNode.addChildNode(fill)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .omni
        rim.light?.intensity = 300
        rim.light?.temperature = 7200
        rim.position = SCNVector3(0, 2.4, -6.6)
        scene.rootNode.addChildNode(rim)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 300
        ambient.light?.color = UIColor(red: 0.72, green: 0.80, blue: 0.95, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        scene.lightingEnvironment.contents = UIColor(white: 0.86, alpha: 1)
        scene.lightingEnvironment.intensity = 0.9
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = 34
        camera.zNear = 0.1
        camera.zFar = 90
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.bloomIntensity = 0.3
        camera.bloomThreshold = 0.85
        camera.bloomBlurRadius = 6
        camera.saturation = 1.03
        camera.contrast = 0.12
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(6.4, 1.75, 4.4)
        cameraNode.look(at: SCNVector3(-0.1, 0.66, 0))
        scene.rootNode.addChildNode(cameraNode)
    }

    // MARK: 通用构件

    private func material(_ color: UIColor, metal: CGFloat, rough: CGFloat,
                          model: SCNMaterial.LightingModel = .physicallyBased) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = model
        mat.diffuse.contents = color
        mat.metalness.contents = metal
        mat.roughness.contents = rough
        return mat
    }

    /// 所有漆面材质都登记，换车衣时统一改色
    private func paintMaterial(metal: CGFloat = 0.6, rough: CGFloat = 0.24) -> SCNMaterial {
        let mat = material(currentPaint, metal: metal, rough: rough)
        paintMats.append(mat)
        return mat
    }

    private func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ pos: SCNVector3,
                     _ mat: SCNMaterial, chamfer: CGFloat = 0.0) -> SCNNode {
        let geo = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        geo.materials = [mat]
        let node = SCNNode(geometry: geo)
        node.position = pos
        return node
    }

    /// 侧面轮廓挤出：points 为 (x 车长, y 车高)，沿 Z 挤出 depth 宽度
    private func profileNode(_ points: [CGPoint], depth: CGFloat, chamfer: CGFloat,
                             _ mat: SCNMaterial) -> SCNNode {
        let path = UIBezierPath()
        if let first = points.first { path.move(to: first) }
        for point in points.dropFirst() { path.addLine(to: point) }
        path.close()

        let shape = SCNShape(path: path, extrusionDepth: depth)
        shape.chamferRadius = chamfer
        shape.materials = [mat]
        let node = SCNNode(geometry: shape)
        node.position = SCNVector3(0, 0, Float(-depth / 2))
        return node
    }

    // MARK: 车体

    private func buildCar() {
        addBodyShell()
        addCabinShell()
        addRoofCap()
        addWheelWells()
        addWheels()
        addFrontEnd()
        addRearEnd()
        addSideTrim()
        addDoors()
        addMirrors()
        addTailgate()
        addAntenna()
        addBadging()
    }

    private func addBadging() {
        // 尾门「PASSAT」镀铬字标，按实车字距拉开
        let chromeMat = material(chrome, metal: 0.98, rough: 0.15)
        let text = SCNText(string: "P A S S A T", extrusionDepth: 0.006)
        text.font = UIFont(name: "HelveticaNeue-Medium", size: 0.034) ?? UIFont.systemFont(ofSize: 0.034)
        text.flatness = 0.15
        text.materials = [chromeMat]

        let holder = SCNNode()
        let textNode = SCNNode(geometry: text)
        let (minBound, maxBound) = text.boundingBox
        textNode.position = SCNVector3(-(minBound.x + maxBound.x) / 2,
                                       -(minBound.y + maxBound.y) / 2, 0)
        holder.addChildNode(textNode)
        holder.eulerAngles = SCNVector3(0, -Float.pi / 2, 0)
        holder.position = SCNVector3(-2.462, 0.885, 0)
        carRoot.addChildNode(holder)
    }

    private func addBodyShell() {
        // 下车身：前保→机盖斜面→腰线→车尾，宽 1.80，长 4.93
        let points: [CGPoint] = [
            CGPoint(x: 2.44, y: 0.30),
            CGPoint(x: 2.47, y: 0.58),
            CGPoint(x: 2.43, y: 0.82),
            CGPoint(x: 2.32, y: 0.92),
            CGPoint(x: 1.92, y: 1.00),
            CGPoint(x: 1.06, y: 1.06),
            CGPoint(x: 0.30, y: 1.09),
            CGPoint(x: -1.50, y: 1.09),
            CGPoint(x: -2.22, y: 1.03),
            CGPoint(x: -2.44, y: 0.92),
            CGPoint(x: -2.47, y: 0.58),
            CGPoint(x: -2.44, y: 0.30)
        ]
        carRoot.addChildNode(profileNode(points, depth: 1.80, chamfer: 0.10, paintMaterial()))
    }

    private func addCabinShell() {
        // 座舱：前风挡倾角、车顶、后风挡下滑，整块深色玻璃
        let glassMat = material(glass, metal: 0.3, rough: 0.05)
        let points: [CGPoint] = [
            CGPoint(x: 1.02, y: 1.05),
            CGPoint(x: 0.32, y: 1.43),
            CGPoint(x: -0.86, y: 1.44),
            CGPoint(x: -1.62, y: 1.06),
            CGPoint(x: -1.55, y: 1.04),
            CGPoint(x: 0.98, y: 1.02)
        ]
        carRoot.addChildNode(profileNode(points, depth: 1.62, chamfer: 0.06, glassMat))
    }

    private func addRoofCap() {
        // 车顶漆面盖住座舱顶部，让车顶是车漆而非玻璃
        carRoot.addChildNode(box(1.26, 0.04, 1.56, SCNVector3(-0.28, 1.445, 0),
                                 paintMaterial(metal: 0.55, rough: 0.26), chamfer: 0.03))
        // A 柱 / C 柱收边
        let pillar = material(glass, metal: 0.3, rough: 0.2)
        carRoot.addChildNode(box(0.06, 0.34, 1.52, SCNVector3(0.66, 1.26, 0), pillar, chamfer: 0.02))
        carRoot.addChildNode(box(0.07, 0.32, 1.52, SCNVector3(-1.26, 1.24, 0), pillar, chamfer: 0.02))
    }

    private func addWheelWells() {
        // 轮拱：车侧贴深色圆盘，形成「轮眉开口」的观感
        let wellMat = material(UIColor(white: 0.02, alpha: 1), metal: 0.0, rough: 0.95)
        for x in [Float(1.44), Float(-1.43)] {
            for z in [Float(0.906), Float(-0.906)] {
                let disc = SCNCylinder(radius: 0.40, height: 0.012)
                disc.radialSegmentCount = 40
                disc.materials = [wellMat]
                let node = SCNNode(geometry: disc)
                node.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
                node.position = SCNVector3(x, 0.345, z)
                carRoot.addChildNode(node)
            }
        }
    }

    private func addWheels() {
        let tireMat = material(UIColor(white: 0.04, alpha: 1), metal: 0.0, rough: 0.93)
        let rimMat = material(UIColor(white: 0.80, alpha: 1), metal: 0.95, rough: 0.16)
        rimMats.append(rimMat)
        let innerMat = material(UIColor(white: 0.14, alpha: 1), metal: 0.6, rough: 0.5)
        let spokeMat = material(UIColor(white: 0.86, alpha: 1), metal: 0.92, rough: 0.2)

        let positions: [SCNVector3] = [
            SCNVector3(1.44, 0.345, 0.885),
            SCNVector3(1.44, 0.345, -0.885),
            SCNVector3(-1.43, 0.345, 0.885),
            SCNVector3(-1.43, 0.345, -0.885)
        ]

        for pos in positions {
            let tire = SCNCylinder(radius: 0.345, height: 0.235)
            tire.radialSegmentCount = 48
            tire.materials = [tireMat]
            let tireNode = SCNNode(geometry: tire)
            tireNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            tireNode.position = pos
            carRoot.addChildNode(tireNode)

            let rim = SCNCylinder(radius: 0.235, height: 0.242)
            rim.radialSegmentCount = 44
            rim.materials = [rimMat]
            let rimNode = SCNNode(geometry: rim)
            rimNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            rimNode.position = pos
            carRoot.addChildNode(rimNode)

            let inner = SCNCylinder(radius: 0.15, height: 0.25)
            inner.radialSegmentCount = 32
            inner.materials = [innerMat]
            let innerNode = SCNNode(geometry: inner)
            innerNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            innerNode.position = pos
            carRoot.addChildNode(innerNode)

            // 实车那套多辐双色轮毂：10 根辐条 + 中心盖
            let faceZ = pos.z > 0 ? pos.z + 0.124 : pos.z - 0.124
            for index in 0..<10 {
                let angle = Float(index) * (Float.pi * 2 / 10)
                let spoke = box(0.075, 0.40, 0.022, SCNVector3(0, 0, 0), spokeMat, chamfer: 0.015)
                spoke.eulerAngles = SCNVector3(0, 0, angle)
                spoke.position = SCNVector3(pos.x, pos.y, faceZ)
                carRoot.addChildNode(spoke)
            }
            let cap = SCNCylinder(radius: 0.075, height: 0.03)
            cap.radialSegmentCount = 24
            cap.materials = [rimMat]
            let capNode = SCNNode(geometry: cap)
            capNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            capNode.position = SCNVector3(pos.x, pos.y, faceZ)
            carRoot.addChildNode(capNode)
        }
    }

    private func addFrontEnd() {
        let chromeMat = material(chrome, metal: 0.98, rough: 0.12)

        // 宽幅横向格栅 + 镀铬横条
        carRoot.addChildNode(box(0.06, 0.21, 1.30, SCNVector3(2.435, 0.72, 0),
                                 material(darkTrim, metal: 0.35, rough: 0.45), chamfer: 0.03))
        for index in 0..<5 {
            let y = Float(0.635) + Float(index) * 0.042
            carRoot.addChildNode(box(0.05, 0.014, 1.28, SCNVector3(2.452, y, 0), chromeMat, chamfer: 0.005))
        }
        carRoot.addChildNode(box(0.05, 0.016, 1.34, SCNVector3(2.450, 0.845, 0), chromeMat, chamfer: 0.006))
        carRoot.addChildNode(box(0.05, 0.016, 1.34, SCNVector3(2.450, 0.60, 0), chromeMat, chamfer: 0.006))

        // 大灯：细长、微微上扬，内嵌日行灯
        let headMat = SCNMaterial()
        headMat.lightingModel = .physicallyBased
        headMat.diffuse.contents = UIColor(white: 0.9, alpha: 1)
        headMat.emission.contents = UIColor(red: 0.80, green: 0.88, blue: 1.0, alpha: 1)
        headMat.emission.intensity = 0.75
        headMat.roughness.contents = 0.06
        headMat.metalness.contents = 0.2

        let drlMat = SCNMaterial()
        drlMat.lightingModel = .constant
        drlMat.diffuse.contents = UIColor.white

        for z in [Float(0.60), Float(-0.60)] {
            let lamp = box(0.10, 0.085, 0.52, SCNVector3(2.40, 0.865, z), headMat, chamfer: 0.025)
            lamp.eulerAngles = SCNVector3(0, 0, z > 0 ? 0.09 : -0.09)
            carRoot.addChildNode(lamp)

            let strip = box(0.02, 0.018, 0.46, SCNVector3(2.455, 0.828, z), drlMat, chamfer: 0.006)
            strip.eulerAngles = SCNVector3(0, 0, z > 0 ? 0.09 : -0.09)
            carRoot.addChildNode(strip)
        }

        // 下进气口 + 上下镀铬饰条
        carRoot.addChildNode(box(0.05, 0.19, 1.12, SCNVector3(2.44, 0.40, 0),
                                 material(darkTrim, metal: 0.3, rough: 0.5), chamfer: 0.04))
        carRoot.addChildNode(box(0.045, 0.02, 1.18, SCNVector3(2.452, 0.505, 0), chromeMat, chamfer: 0.006))
        carRoot.addChildNode(box(0.045, 0.02, 1.18, SCNVector3(2.452, 0.305, 0), chromeMat, chamfer: 0.006))

        // 前翼子板徽标位（不画品牌标，避免臆造）
        carRoot.addChildNode(box(0.03, 0.07, 0.30, SCNVector3(2.455, 0.93, 0.52), chromeMat, chamfer: 0.03))
    }

    private func addRearEnd() {
        let chromeMat = material(chrome, metal: 0.98, rough: 0.12)
        let darkMat = material(darkTrim, metal: 0.35, rough: 0.45)

        // 贯穿式尾灯
        let tailMat = SCNMaterial()
        tailMat.lightingModel = .physicallyBased
        tailMat.diffuse.contents = UIColor(red: 0.45, green: 0.04, blue: 0.06, alpha: 1)
        tailMat.emission.contents = UIColor(red: 0.95, green: 0.18, blue: 0.16, alpha: 1)
        tailMat.emission.intensity = 0.65
        tailMat.roughness.contents = 0.18
        carRoot.addChildNode(box(0.05, 0.075, 1.52, SCNVector3(-2.44, 0.98, 0), tailMat, chamfer: 0.025))
        // 尾灯上方镀铬细条
        carRoot.addChildNode(box(0.04, 0.016, 1.54, SCNVector3(-2.442, 1.03, 0), chromeMat, chamfer: 0.006))
        // 后保下缘镀铬
        carRoot.addChildNode(box(0.045, 0.022, 1.40, SCNVector3(-2.445, 0.55, 0), chromeMat, chamfer: 0.006))
        carRoot.addChildNode(box(0.05, 0.16, 1.36, SCNVector3(-2.44, 0.44, 0), darkMat, chamfer: 0.03))

        // 双出排气（镀铬方口）
        for z in [Float(0.46), Float(-0.46)] {
            carRoot.addChildNode(box(0.06, 0.075, 0.30, SCNVector3(-2.455, 0.36, z), chromeMat, chamfer: 0.025))
        }
    }

    private func addSideTrim() {
        let chromeMat = material(chrome, metal: 0.98, rough: 0.12)
        // 窗线镀铬
        carRoot.addChildNode(box(2.60, 0.02, 1.84, SCNVector3(-0.10, 1.085, 0), chromeMat, chamfer: 0.008))
        // 侧裙镀铬条 + 下裙边
        for z in [Float(0.906), Float(-0.906)] {
            carRoot.addChildNode(box(2.30, 0.028, 0.03, SCNVector3(-0.05, 0.42, z), chromeMat, chamfer: 0.008))
            carRoot.addChildNode(box(2.10, 0.05, 0.03, SCNVector3(-0.05, 0.30, z),
                                     material(darkTrim, metal: 0.2, rough: 0.6), chamfer: 0.008))
        }
    }

    private func addMirrors() {
        for z in [Float(0.95), Float(-0.95)] {
            let mirror = box(0.17, 0.075, 0.12, SCNVector3(0.86, 1.155, z),
                             paintMaterial(metal: 0.55, rough: 0.28), chamfer: 0.035)
            carRoot.addChildNode(mirror)
            let stalk = box(0.05, 0.035, 0.10, SCNVector3(0.86, 1.13, z * 0.92),
                            material(darkTrim, metal: 0.2, rough: 0.6), chamfer: 0.01)
            carRoot.addChildNode(stalk)
        }
    }

    private func addAntenna() {
        carRoot.addChildNode(box(0.11, 0.045, 0.035, SCNVector3(-0.72, 1.48, 0),
                                 material(currentPaint, metal: 0.5, rough: 0.3), chamfer: 0.02))
    }

    // MARK: 车门 / 车窗 / 尾门

    private func addDoors() {
        let paintMat = paintMaterial(metal: 0.55, rough: 0.28)
        let glassMat = material(glass, metal: 0.3, rough: 0.06)
        let handleMat = paintMaterial(metal: 0.5, rough: 0.3)
        let seamMat = material(UIColor(white: 0.015, alpha: 1), metal: 0, rough: 0.9)

        addDoor(slot: .frontLeft, hingeX: 0.98, centerOffset: -0.50, width: 1.00, side: 1,
                paint: paintMat, glass: glassMat, handle: handleMat, seam: seamMat)
        addDoor(slot: .frontRight, hingeX: 0.98, centerOffset: -0.50, width: 1.00, side: -1,
                paint: paintMat, glass: glassMat, handle: handleMat, seam: seamMat)
        addDoor(slot: .rearLeft, hingeX: -1.02, centerOffset: 0.48, width: 0.98, side: 1,
                paint: paintMat, glass: glassMat, handle: handleMat, seam: seamMat)
        addDoor(slot: .rearRight, hingeX: -1.02, centerOffset: 0.48, width: 0.98, side: -1,
                paint: paintMat, glass: glassMat, handle: handleMat, seam: seamMat)
    }

    private func addDoor(slot: DoorSlot, hingeX: Float, centerOffset: Float, width: CGFloat, side: Float,
                         paint: SCNMaterial, glass: SCNMaterial, handle: SCNMaterial, seam: SCNMaterial) {
        let pivot = SCNNode()
        pivot.position = SCNVector3(hingeX, 0, 0)

        let panel = box(width, 0.56, 0.022, SCNVector3(centerOffset, 0.78, side * 0.916), paint, chamfer: 0.02)
        pivot.addChildNode(panel)

        let window = box(width * 0.94, 0.30, 0.016, SCNVector3(centerOffset, 1.22, side * 0.905), glass, chamfer: 0.012)
        pivot.addChildNode(window)
        windowNodes[slot] = window
        windowClosedY[slot] = 1.22

        let handleNode = box(0.19, 0.032, 0.028,
                             SCNVector3(centerOffset + (centerOffset < 0 ? 0.24 : -0.24), 0.95, side * 0.928),
                             handle, chamfer: 0.01)
        pivot.addChildNode(handleNode)

        let seam = box(0.012, 0.56, 0.022,
                       SCNVector3(centerOffset + (centerOffset < 0 ? Float(width) / 2 : -Float(width) / 2),
                                  0.78, side * 0.926),
                       seam, chamfer: 0.004)
        pivot.addChildNode(seam)

        carRoot.addChildNode(pivot)
        pivots[slot] = pivot

        let sign: Float = (slot == .frontLeft || slot == .rearRight) ? 1 : -1
        openAngles[slot] = sign * 0.88
    }

    private func addTailgate() {
        // 尾门：铰链在车尾上沿，绕 Z 轴抬起
        let pivot = SCNNode()
        pivot.position = SCNVector3(-2.34, 1.04, 0)
        let lidMat = paintMaterial(metal: 0.55, rough: 0.28)
        let lid = box(0.92, 0.035, 1.70, SCNVector3(0.46, 0.0, 0), lidMat, chamfer: 0.02)
        pivot.addChildNode(lid)

        let lipMat = paintMaterial(metal: 0.5, rough: 0.3)
        let lip = box(0.09, 0.045, 1.62, SCNVector3(0.0, 0.045, 0), lipMat, chamfer: 0.02)
        pivot.addChildNode(lip)

        carRoot.addChildNode(pivot)
        tailgatePivot = pivot
    }
}

// MARK: - 车门状态

enum DoorSlot: Hashable {
    case frontLeft, frontRight, rearLeft, rearRight
}

struct DoorState: Equatable {
    var frontLeft = false
    var frontRight = false
    var rearLeft = false
    var rearRight = false
    var generic = false
    var trunk = false

    static let closed = DoorState()

    var anyOpen: Bool { frontLeft || frontRight || rearLeft || rearRight || generic || trunk }

    var summary: String {
        var parts: [String] = []
        if frontLeft || generic { parts.append("主驾门") }
        if frontRight { parts.append("副驾门") }
        if rearLeft { parts.append("左后门") }
        if rearRight { parts.append("右后门") }
        if trunk { parts.append("尾门") }
        return parts.isEmpty ? "车门全关" : parts.joined(separator: "、") + " 开启"
    }
}

/// 四个车窗的开合状态
struct WindowState: Equatable {
    var frontLeft = false
    var frontRight = false
    var rearLeft = false
    var rearRight = false

    static let closed = WindowState()

    var openCount: Int {
        [frontLeft, frontRight, rearLeft, rearRight].filter { $0 }.count
    }

    var summary: String {
        openCount == 0 ? "车窗全关" : "\(openCount) 扇车窗开启"
    }
}

// MARK: - 卡片

struct CarModelView: View {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool
    var paintHex: String
    var rangeText: String
    var distanceText: String

    private var accent: Color {
        locked ? Color(red: 0.16, green: 0.78, blue: 0.55) : Color(red: 0.98, green: 0.55, blue: 0.18)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(
                    colors: [Color(red: 0.09, green: 0.11, blue: 0.14), Color(red: 0.02, green: 0.03, blue: 0.04)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))

            RadialGradient(colors: [accent.opacity(0.18), .clear],
                           center: .init(x: 0.5, y: 0.72), startRadius: 10, endRadius: 210)

            VStack(spacing: 4) {
                HStack {
                    Label(locked ? "已锁车" : "未锁车", systemImage: locked ? "lock.fill" : "lock.open.fill")
                        .font(.caption).foregroundColor(accent)
                    Spacer()
                    Text(doors.summary + " · " + windows.summary)
                        .font(.caption)
                        .foregroundColor(doors.anyOpen || windows.openCount > 0 ? accent : Color.white.opacity(0.55))
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)

                CarSceneView(doors: doors, windows: windows, locked: locked, paintHex: paintHex)
                    .frame(height: 208)
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                Text("拖动可 360° 查看")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.35))

                HStack(spacing: 0) {
                    metric(rangeText, "剩余续航")
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 24)
                    metric(distanceText, "距你多远")
                }
                .padding(.bottom, 12)
            }
        }
        .frame(height: 326)
        .overlay(
            RoundedRectangle(cornerRadius: 22).stroke(accent.opacity(0.3), lineWidth: 1)
        )
    }

    private func metric(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
            Text(caption).font(.caption2).foregroundColor(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
    }
}

extension UIColor {
    /// "#1B2A3F" -> UIColor，非法输入返回 nil
    convenience init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(red: CGFloat((value >> 16) & 0xFF) / 255.0,
                  green: CGFloat((value >> 8) & 0xFF) / 255.0,
                  blue: CGFloat(value & 0xFF) / 255.0,
                  alpha: 1.0)
    }
}
