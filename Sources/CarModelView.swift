import SwiftUI
import SceneKit
import UIKit

/// 用 SceneKit 现场拼出来的一台帕萨特 B8 比例三厢轿车（4.87m × 1.83m × 1.47m），
/// 四扇车门是独立节点，挂在铰链上，车门开合由车况数据驱动，可以真的转开。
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
    private var headlightMats: [SCNMaterial] = []
    private var rimMats: [SCNMaterial] = []

    // 车身漆面（默认深石墨蓝，可在设置里换车衣）
    private let defaultPaint = UIColor(red: 0.11, green: 0.15, blue: 0.22, alpha: 1)
    private var currentPaint = UIColor(red: 0.11, green: 0.15, blue: 0.22, alpha: 1)
    private let glass = UIColor(red: 0.04, green: 0.06, blue: 0.09, alpha: 1)
    private let trim = UIColor(white: 0.62, alpha: 1)

    init() {
        buildGround()
        buildLights()
        buildCamera()
        buildCar()
        scene.rootNode.addChildNode(carRoot)
    }

    // MARK: 动作

    func apply(doors: DoorState, windows: WindowState, locked: Bool, paintHex: String, animated: Bool) {
        let targets: [DoorSlot: Bool] = [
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

        for (slot, isOpen) in targets {
            guard let pivot = pivots[slot], let maxAngle = openAngles[slot] else { continue }
            pivot.eulerAngles = SCNVector3(0, isOpen ? maxAngle : 0, 0)
        }

        for mat in paintMats {
            mat.diffuse.contents = currentPaint
        }

        SCNTransaction.animationDuration = animated ? 0.45 : 0
        for (slot, isOpen) in windowTargets {
            guard let node = windowNodes[slot], let closedY = windowClosedY[slot] else { continue }
            node.position.y = isOpen ? closedY - 0.30 : closedY
        }

        if let gate = tailgatePivot {
            gate.eulerAngles = SCNVector3(0, 0, doors.trunk ? 0.82 : 0)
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
                : UIColor(red: 0.98, green: 0.55, blue: 0.18, alpha: 0.25)
        }

        SCNTransaction.commit()
    }

    // MARK: 搭建

    private func buildGround() {
        let floor = SCNFloor()
        floor.reflectivity = 0.22
        floor.reflectionFalloffEnd = 4
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor(white: 0.06, alpha: 1)
        mat.roughness.contents = 0.85
        mat.metalness.contents = 0.1
        mat.lightingModel = .physicallyBased
        floor.materials = [mat]

        let floorNode = SCNNode(geometry: floor)
        floorNode.position = SCNVector3(0, 0, 0)
        scene.rootNode.addChildNode(floorNode)

        // 车底一圈柔光，锁车=青绿，解锁=橙色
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

        // 接触阴影，让车轮“压”在地上
        let blobMat = SCNMaterial()
        blobMat.lightingModel = .constant
        blobMat.diffuse.contents = UIColor(white: 0, alpha: 0.42)
        blobMat.transparency = 0.55
        blobMat.writesToDepthBuffer = false
        let blob = SCNPlane(width: 5.4, height: 2.4)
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
        key.light?.intensity = 1050
        key.light?.temperature = 5400
        key.light?.castsShadow = true
        key.light?.shadowMode = .deferred
        key.light?.shadowRadius = 8
        key.light?.shadowSampleCount = 16
        key.light?.shadowColor = UIColor(white: 0, alpha: 0.5)
        key.position = SCNVector3(5.5, 7.5, 5.0)
        key.look(at: SCNVector3(0, 0.6, 0))
        scene.rootNode.addChildNode(key)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 380
        fill.light?.temperature = 6200
        fill.position = SCNVector3(-5.0, 3.6, -4.0)
        scene.rootNode.addChildNode(fill)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .omni
        rim.light?.intensity = 320
        rim.light?.temperature = 7000
        rim.position = SCNVector3(0, 2.2, -6.5)
        scene.rootNode.addChildNode(rim)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 320
        ambient.light?.color = UIColor(red: 0.72, green: 0.80, blue: 0.95, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        scene.lightingEnvironment.contents = UIColor(white: 0.86, alpha: 1)
        scene.lightingEnvironment.intensity = 0.85
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = 36
        camera.zNear = 0.1
        camera.zFar = 80
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.bloomIntensity = 0.35
        camera.bloomThreshold = 0.85
        camera.bloomBlurRadius = 6
        camera.saturation = 1.05
        camera.contrast = 0.1
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(5.6, 2.15, 3.55)
        cameraNode.look(at: SCNVector3(0, 0.72, 0))
        scene.rootNode.addChildNode(cameraNode)
    }

    private func buildCar() {
        // 车头朝 +X，车宽沿 Z。
        carRoot.addChildNode(bodyNode())
        addCabin()
        addRoofPanel()
        addGlassBelt()
        addWheels()
        addLamps()
        addTrim()
        addDoors()
        addMirrors()
        addTailgate()
    }

    /// 尾门：铰链在车尾上沿，绕 Z 轴抬起
    private func addTailgate() {
        let pivot = SCNNode()
        pivot.position = SCNVector3(-2.40, 1.04, 0)
        let lidMat = paintMaterial(metal: 0.55, rough: 0.28)
        let lid = box(0.94, 0.035, 1.70, SCNVector3(0.49, 0.0, 0), lidMat, chamfer: 0.02)
        pivot.addChildNode(lid)
        // 尾门上的小鸭尾
        let lipMat = paintMaterial(metal: 0.5, rough: 0.3)
        let lip = box(0.10, 0.05, 1.62, SCNVector3(0.02, 0.05, 0), lipMat, chamfer: 0.02)
        pivot.addChildNode(lip)
        carRoot.addChildNode(pivot)
        tailgatePivot = pivot
    }

    private func material(_ color: UIColor, metal: CGFloat, rough: CGFloat, model: SCNMaterial.LightingModel = .physicallyBased) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = model
        mat.diffuse.contents = color
        mat.metalness.contents = metal
        mat.roughness.contents = rough
        return mat
    }

    /// 所有漆面材质都登记在这里，换车衣时统一改色
    private func paintMaterial(metal: CGFloat, rough: CGFloat) -> SCNMaterial {
        let mat = material(currentPaint, metal: metal, rough: rough)
        paintMats.append(mat)
        return mat
    }

    private func box(_ w: CGFloat, _ h: CGFloat, _ l: CGFloat, _ pos: SCNVector3, _ mat: SCNMaterial, chamfer: CGFloat = 0.0) -> SCNNode {
        let geo = SCNBox(width: w, height: h, length: l, chamferRadius: chamfer)
        geo.materials = [mat]
        let node = SCNNode(geometry: geo)
        node.position = pos
        return node
    }

    private func bodyNode() -> SCNNode {
        let root = SCNNode()
        let paintMat = paintMaterial(metal: 0.55, rough: 0.28)

        // 下车身：4.87 长、1.83 宽、腰线以下 0.62 高
        root.addChildNode(box(4.87, 0.60, 1.83, SCNVector3(0, 0.63, 0), paintMat, chamfer: 0.17))
        // 腰线 / 上臀线
        root.addChildNode(box(4.72, 0.22, 1.80, SCNVector3(-0.02, 0.99, 0), paintMat, chamfer: 0.10))
        // 前翼子板微微前伸
        root.addChildNode(box(0.62, 0.30, 1.76, SCNVector3(2.28, 0.86, 0), paintMat, chamfer: 0.12))
        // 前保下缘
        let bumperMat = material(UIColor(white: 0.10, alpha: 1), metal: 0.2, rough: 0.5)
        root.addChildNode(box(0.30, 0.24, 1.70, SCNVector3(2.38, 0.44, 0), bumperMat, chamfer: 0.10))
        // 后保下缘
        root.addChildNode(box(0.26, 0.24, 1.70, SCNVector3(-2.38, 0.46, 0), bumperMat, chamfer: 0.10))
        // 侧裙
        root.addChildNode(box(3.2, 0.10, 0.06, SCNVector3(0, 0.30, 0.90), material(UIColor(white: 0.12, alpha: 1), metal: 0.1, rough: 0.6)))
        root.addChildNode(box(3.2, 0.10, 0.06, SCNVector3(0, 0.30, -0.90), material(UIColor(white: 0.12, alpha: 1), metal: 0.1, rough: 0.6)))
        return root
    }

    private func addCabin() {
        let glassMat = material(glass, metal: 0.25, rough: 0.06)
        glassMat.diffuse.contents = glass
        glassMat.transparency = 1.0
        // 座舱（车窗整体）
        carRoot.addChildNode(box(2.50, 0.46, 1.62, SCNVector3(-0.16, 1.24, 0), glassMat, chamfer: 0.18))
    }

    private func addRoofPanel() {
        let paintMat = paintMaterial(metal: 0.55, rough: 0.26)
        carRoot.addChildNode(box(2.18, 0.06, 1.56, SCNVector3(-0.20, 1.47, 0), paintMat, chamfer: 0.05))
        // A 柱 / C 柱的收边
        let pillarMat = material(glass, metal: 0.3, rough: 0.2)
        carRoot.addChildNode(box(0.10, 0.30, 1.50, SCNVector3(1.04, 1.30, 0), pillarMat, chamfer: 0.04))
        carRoot.addChildNode(box(0.12, 0.32, 1.50, SCNVector3(-1.32, 1.28, 0), pillarMat, chamfer: 0.04))
    }

    private func addGlassBelt() {
        // 腰线以上再压一层深色玻璃，让车窗有层次
        let glassMat = material(glass, metal: 0.3, rough: 0.05)
        carRoot.addChildNode(box(2.34, 0.10, 1.60, SCNVector3(-0.16, 1.42, 0), glassMat, chamfer: 0.04))
    }

    private func addWheels() {
        let tireMat = material(UIColor(white: 0.045, alpha: 1), metal: 0.0, rough: 0.92)
        let rimMat = material(UIColor(white: 0.80, alpha: 1), metal: 0.95, rough: 0.18)
        rimMats.append(rimMat)
        let discMat = material(UIColor(white: 0.22, alpha: 1), metal: 0.7, rough: 0.4)

        let positions: [SCNVector3] = [
            SCNVector3(1.46, 0.34, 0.88),
            SCNVector3(1.46, 0.34, -0.88),
            SCNVector3(-1.47, 0.34, 0.88),
            SCNVector3(-1.47, 0.34, -0.88)
        ]

        for pos in positions {
            let tire = SCNCylinder(radius: 0.345, height: 0.235)
            tire.radialSegmentCount = 48
            tire.materials = [tireMat]
            let tireNode = SCNNode(geometry: tire)
            tireNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            tireNode.position = pos
            carRoot.addChildNode(tireNode)

            let rim = SCNCylinder(radius: 0.222, height: 0.24)
            rim.radialSegmentCount = 40
            rim.materials = [rimMat]
            let rimNode = SCNNode(geometry: rim)
            rimNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            rimNode.position = pos
            carRoot.addChildNode(rimNode)

            let disc = SCNCylinder(radius: 0.16, height: 0.246)
            disc.radialSegmentCount = 32
            disc.materials = [discMat]
            let discNode = SCNNode(geometry: disc)
            discNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            discNode.position = pos
            carRoot.addChildNode(discNode)

            // 五辐条，让轮毂有细节
            let spokeMat = material(UIColor(white: 0.86, alpha: 1), metal: 0.9, rough: 0.22)
            for i in 0..<5 {
                let angle = Float(i) * (Float.pi * 2 / 5)
                let spoke = box(0.09, 0.36, 0.03, SCNVector3(0, 0, 0), spokeMat, chamfer: 0.02)
                spoke.eulerAngles = SCNVector3(0, 0, angle)
                spoke.position = SCNVector3(pos.x, pos.y + 0.0, pos.z + (pos.z > 0 ? 0.13 : -0.13))
                carRoot.addChildNode(spoke)
            }
        }
    }

    private func addLamps() {
        // 前大灯（带日行灯带的味道）
        let headMat = SCNMaterial()
        headMat.lightingModel = .physicallyBased
        headMat.diffuse.contents = UIColor(white: 0.92, alpha: 1)
        headMat.emission.contents = UIColor(red: 0.82, green: 0.90, blue: 1.0, alpha: 1)
        headMat.emission.intensity = 0.9
        headMat.roughness.contents = 0.08
        headlightMats.append(headMat)

        carRoot.addChildNode(box(0.07, 0.11, 0.46, SCNVector3(2.42, 0.98, 0.62), headMat, chamfer: 0.03))
        carRoot.addChildNode(box(0.07, 0.11, 0.46, SCNVector3(2.42, 0.98, -0.62), headMat, chamfer: 0.03))

        // 尾灯（贯穿式）
        let tailMat = SCNMaterial()
        tailMat.lightingModel = .physicallyBased
        tailMat.diffuse.contents = UIColor(red: 0.55, green: 0.05, blue: 0.06, alpha: 1)
        tailMat.emission.contents = UIColor(red: 0.95, green: 0.16, blue: 0.14, alpha: 1)
        tailMat.emission.intensity = 0.7
        tailMat.roughness.contents = 0.2
        carRoot.addChildNode(box(0.05, 0.09, 1.50, SCNVector3(-2.42, 1.00, 0), tailMat, chamfer: 0.03))
    }

    private func addTrim() {
        let chrome = material(trim, metal: 0.98, rough: 0.12)
        let dark = material(UIColor(white: 0.08, alpha: 1), metal: 0.3, rough: 0.45)

        // 前格栅
        carRoot.addChildNode(box(0.05, 0.26, 1.04, SCNVector3(2.42, 0.72, 0), dark, chamfer: 0.04))
        for i in 0..<3 {
            carRoot.addChildNode(box(0.045, 0.022, 1.02, SCNVector3(2.435, 0.65 + Float(i) * 0.06, 0), chrome, chamfer: 0.008))
        }
        // 下进气口
        carRoot.addChildNode(box(0.04, 0.12, 0.92, SCNVector3(2.44, 0.40, 0), dark, chamfer: 0.03))
        // 车标位置
        carRoot.addChildNode(box(0.03, 0.10, 0.12, SCNVector3(2.45, 0.80, 0), chrome, chamfer: 0.03))

        // 车窗镀铬饰条
        carRoot.addChildNode(box(2.46, 0.02, 1.64, SCNVector3(-0.16, 1.06, 0), chrome, chamfer: 0.006))

        // 排气管
        let pipeMat = material(UIColor(white: 0.55, alpha: 1), metal: 0.9, rough: 0.3)
        for z in [Float(0.52), Float(-0.52)] {
            let pipe = SCNCylinder(radius: 0.045, height: 0.10)
            pipe.radialSegmentCount = 24
            pipe.materials = [pipeMat]
            let node = SCNNode(geometry: pipe)
            node.eulerAngles = SCNVector3(0, 0, Float.pi / 2)
            node.position = SCNVector3(-2.45, 0.40, z)
            carRoot.addChildNode(node)
        }
    }

    private func addMirrors() {
        let paintMat = paintMaterial(metal: 0.5, rough: 0.3)
        for z in [Float(0.98), Float(-0.98)] {
            let node = box(0.14, 0.055, 0.16, SCNVector3(0.86, 1.20, z), paintMat, chamfer: 0.03)
            carRoot.addChildNode(node)
        }
    }

    // MARK: 车门（可开合）

    private func addDoors() {
        let paintMat = paintMaterial(metal: 0.52, rough: 0.30)
        let glassMat = material(glass, metal: 0.28, rough: 0.06)
        let chrome = material(trim, metal: 0.95, rough: 0.15)

        // 铰链位置、门板中心（相对铰链）、开门角度符号
        addDoor(slot: .frontLeft, hingeX: 0.98, centerOffset: -0.50, width: 1.00, side: 1,
                paint: paintMat, glass: glassMat, handle: chrome)
        addDoor(slot: .frontRight, hingeX: 0.98, centerOffset: -0.50, width: 1.00, side: -1,
                paint: paintMat, glass: glassMat, handle: chrome)
        addDoor(slot: .rearLeft, hingeX: -1.02, centerOffset: 0.48, width: 0.98, side: 1,
                paint: paintMat, glass: glassMat, handle: chrome)
        addDoor(slot: .rearRight, hingeX: -1.02, centerOffset: 0.48, width: 0.98, side: -1,
                paint: paintMat, glass: glassMat, handle: chrome)
    }

    private func addDoor(slot: DoorSlot, hingeX: Float, centerOffset: Float, width: CGFloat, side: Float,
                         paint: SCNMaterial, glass: SCNMaterial, handle: SCNMaterial) {
        let pivot = SCNNode()
        pivot.position = SCNVector3(hingeX, 0, 0)

        // 门板（下半部分：漆面）
        let panel = box(width, 0.50, 0.02, SCNVector3(centerOffset, 0.78, side * 0.902), paint, chamfer: 0.02)
        pivot.addChildNode(panel)
        // 门玻璃（上半部分）
        let window = box(width * 0.94, 0.34, 0.016, SCNVector3(centerOffset, 1.22, side * 0.898), glass, chamfer: 0.012)
        pivot.addChildNode(window)
        windowNodes[slot] = window
        windowClosedY[slot] = 1.22
        // 门把手
        let handleNode = box(0.20, 0.035, 0.028, SCNVector3(centerOffset + (centerOffset < 0 ? 0.26 : -0.26), 0.95, side * 0.915), handle, chamfer: 0.01)
        pivot.addChildNode(handleNode)
        // 门缝线，避免看起来是整块
        let seamMat = material(UIColor(white: 0.02, alpha: 1), metal: 0, rough: 0.9)
        let seam = box(0.012, 0.50, 0.02, SCNVector3(centerOffset + (centerOffset < 0 ? Float(width) / 2 : -Float(width) / 2), 0.78, side * 0.914), seamMat, chamfer: 0.004)
        pivot.addChildNode(seam)

        carRoot.addChildNode(pivot)
        pivots[slot] = pivot

        // 开门角度方向：前门绕 +Y 朝外，后门反向
        let sign: Float = (slot == .frontLeft || slot == .rearRight) ? 1 : -1
        openAngles[slot] = sign * 0.92 // ≈53°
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
                    colors: [Color(red: 0.08, green: 0.11, blue: 0.18), Color(red: 0.02, green: 0.03, blue: 0.07)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))

            RadialGradient(colors: [accent.opacity(0.20), .clear],
                           center: .init(x: 0.5, y: 0.78), startRadius: 8, endRadius: 200)

            VStack(spacing: 6) {
                HStack {
                    Label(locked ? "已锁车" : "未锁车", systemImage: locked ? "lock.fill" : "lock.open.fill")
                        .font(.caption).foregroundColor(accent)
                    Spacer()
                    Text(doors.summary + " · " + windows.summary)
                        .font(.caption)
                        .foregroundColor(doors.anyOpen || windows.openCount > 0 ? accent : Color.white.opacity(0.55))
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)

                CarSceneView(doors: doors, windows: windows, locked: locked, paintHex: paintHex)
                    .frame(height: 196)
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                Text("拖动可旋转查看")
                    .font(.caption2)
                    .foregroundColor(.white.opacity(0.35))

                HStack(spacing: 0) {
                    metric(rangeText, "剩余续航")
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 24)
                    metric(distanceText, "距你多远")
                }
                .padding(.bottom, 14)
            }
        }
        .frame(height: 316)
        .overlay(
            RoundedRectangle(cornerRadius: 22).stroke(accent.opacity(0.32), lineWidth: 1)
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
