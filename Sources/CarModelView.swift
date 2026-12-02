import SwiftUI
import SceneKit
import UIKit

/// PassatKey 的 3D 车模。
/// 几何来自实车扫描网格：`PassatB8.glb` 在离线阶段被烘焙成
/// `PassatB8.json` + `PassatB8.bin` + `tex/tex_XX.png`（132,758 三角面 / 26 个材质），
/// 运行时用 SceneKit 自建 SCNGeometry，车长沿 +Z（车头为 +Z），左为 +X，单位米。
struct CarSceneView: UIViewRepresentable {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool
    var paintHex: String
    var modelKey: String
    var modelURL: URL?
    var backdrop: BackdropMode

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
        controller.apply(backdrop: backdrop)
        controller.loadModelIfNeeded(key: modelKey, url: modelURL)
        controller.apply(doors: doors, windows: windows, locked: locked, paintHex: paintHex, animated: false)
        return view
    }

    func updateUIView(_ uiView: SCNView, context: Context) {
        guard let controller = context.coordinator.controller else { return }
        controller.apply(backdrop: backdrop)
        controller.loadModelIfNeeded(key: modelKey, url: modelURL)
        controller.apply(doors: doors, windows: windows, locked: locked, paintHex: paintHex, animated: true)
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

    private var doorPivots: [DoorSlot: SCNNode] = [:]
    private var doorAngles: [DoorSlot: Float] = [:]
    private var glassNodes: [DoorSlot: SCNNode] = [:]
    private var glassClosedY: [DoorSlot: Float] = [:]
    private var trunkPivot: SCNNode?
    private var trunkAngle: Float = 1.15
    private var hoodPivot: SCNNode?
    private var paintMats: [SCNMaterial] = []
    private var floorNode: SCNFloor?
    private var floorMat: SCNMaterial?
    private var loadedKey = ""
    private var currentBackdrop: BackdropMode = .card

    /// 默认车漆：实车那身近黑
    private var currentPaint = UIColor(red: 0.020, green: 0.021, blue: 0.024, alpha: 1)

    init() {
        buildGround()
        buildLights()
        buildCamera()
        loadModel(url: nil)
        scene.rootNode.addChildNode(carRoot)
        // 一上来就得有背景，否则 SCNView 是透明的，浅色页面会从车模卡片里透出来
        if let gradient = currentBackdrop.gradient {
            scene.background.contents = Self.gradientImage(top: gradient.0, bottom: gradient.1)
        }
        floorMat?.diffuse.contents = currentBackdrop.floorColor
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
            guard let pivot = doorPivots[slot], let maxAngle = doorAngles[slot] else { continue }
            pivot.eulerAngles = SCNVector3(0, isOpen ? maxAngle : 0, 0)
        }

        for mat in paintMats { mat.diffuse.contents = currentPaint }

        SCNTransaction.animationDuration = animated ? 0.45 : 0
        for (slot, isOpen) in windowTargets {
            guard let node = glassNodes[slot], let closedY = glassClosedY[slot] else { continue }
            node.position.y = isOpen ? closedY - 0.30 : closedY
        }

        if let gate = trunkPivot {
            gate.eulerAngles = SCNVector3(doors.trunk ? trunkAngle : 0, 0, 0)
        }

        SCNTransaction.commit()
    }

    /// 切换背景（卡片渐变 / 石墨展厅 / 深蓝夜场 / 水泥车库 / 白色影棚）
    func apply(backdrop: BackdropMode) {
        guard backdrop != currentBackdrop else { return }
        currentBackdrop = backdrop
        if let gradient = backdrop.gradient {
            scene.background.contents = Self.gradientImage(top: gradient.0, bottom: gradient.1)
        } else {
            scene.background.contents = nil
        }
        floorMat?.diffuse.contents = backdrop.floorColor
        floorNode?.reflectivity = backdrop.floorReflectivity
    }

    /// 模型变了才重建车体
    func loadModelIfNeeded(key: String, url: URL?) {
        guard key != loadedKey else { return }
        loadedKey = key
        loadModel(url: url)
    }

    private func loadModel(url: URL?) {
        for child in carRoot.childNodes { child.removeFromParentNode() }
        doorPivots.removeAll()
        doorAngles.removeAll()
        glassNodes.removeAll()
        glassClosedY.removeAll()
        trunkPivot = nil
        paintMats.removeAll()
        if let url {
            buildImported(url: url)
        } else {
            buildBuiltin()
        }
    }

    private static func gradientImage(top: UIColor, bottom: UIColor) -> UIImage {
        let size = CGSize(width: 8, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: [top.cgColor, bottom.cgColor] as CFArray,
                                      locations: [0, 1])
            ctx.cgContext.drawLinearGradient(gradient!,
                                             start: CGPoint(x: 0, y: 0),
                                             end: CGPoint(x: 0, y: size.height),
                                             options: [])
        }
    }

    // MARK: 地面与灯光

    private func buildGround() {
        let floor = SCNFloor()
        floor.reflectivity = 0.30
        floor.reflectionFalloffEnd = 5.0
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor(white: 0.045, alpha: 1)
        mat.roughness.contents = 0.7
        mat.metalness.contents = 0.2
        mat.lightingModel = .physicallyBased
        floor.materials = [mat]
        floorNode = floor
        floorMat = mat
        scene.rootNode.addChildNode(SCNNode(geometry: floor))

        let blobMat = SCNMaterial()
        blobMat.lightingModel = .constant
        blobMat.diffuse.contents = UIColor(white: 0, alpha: 0.42)
        blobMat.transparency = 0.6
        blobMat.writesToDepthBuffer = false
        let blob = SCNPlane(width: 3.2, height: 5.9)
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
        key.light?.intensity = 1150
        key.light?.temperature = 5600
        key.light?.castsShadow = true
        key.light?.shadowMode = .deferred
        key.light?.shadowRadius = 11
        key.light?.shadowSampleCount = 16
        key.light?.shadowColor = UIColor(white: 0, alpha: 0.55)
        key.position = SCNVector3(5.2, 8.5, 5.6)
        key.look(at: SCNVector3(0, 0.6, 0))
        scene.rootNode.addChildNode(key)

        let strip = SCNNode()
        strip.light = SCNLight()
        strip.light?.type = .area
        strip.light?.intensity = 900
        strip.light?.areaType = .rectangle
        strip.light?.areaExtents = SIMD3<Float>(3.2, 0.5, 0.01)
        strip.light?.temperature = 6800
        strip.position = SCNVector3(-2.0, 3.6, 5.0)
        strip.look(at: SCNVector3(0, 0.7, 0))
        scene.rootNode.addChildNode(strip)

        let fill = SCNNode()
        fill.light = SCNLight()
        fill.light?.type = .omni
        fill.light?.intensity = 380
        fill.light?.temperature = 6200
        fill.position = SCNVector3(-5.5, 3.4, -4.2)
        scene.rootNode.addChildNode(fill)

        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .omni
        rim.light?.intensity = 340
        rim.light?.temperature = 7400
        rim.position = SCNVector3(1.0, 2.6, -6.8)
        scene.rootNode.addChildNode(rim)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 260
        ambient.light?.color = UIColor(red: 0.70, green: 0.79, blue: 0.95, alpha: 1)
        scene.rootNode.addChildNode(ambient)

        // 一片天空渐变贴图，给漆面吃出真正的环境反射（不是纯色）
        if let env = gradientEnvironment() {
            scene.lightingEnvironment.contents = env
            scene.lightingEnvironment.intensity = 1.35
        }
    }

    /// 上下渐变的立方环境图，模拟天空 + 地面反射
    private func gradientEnvironment() -> UIImage? {
        let size = CGSize(width: 512, height: 256)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let colors = [
                UIColor(red: 0.52, green: 0.62, blue: 0.82, alpha: 1).cgColor,
                UIColor(red: 0.80, green: 0.85, blue: 0.95, alpha: 1).cgColor,
                UIColor(red: 0.35, green: 0.38, blue: 0.44, alpha: 1).cgColor,
                UIColor(red: 0.09, green: 0.09, blue: 0.10, alpha: 1).cgColor
            ]
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                      colors: colors as CFArray, locations: [0, 0.42, 0.62, 1])
            ctx.cgContext.drawLinearGradient(gradient!,
                                             start: CGPoint(x: 0, y: 0),
                                             end: CGPoint(x: 0, y: size.height),
                                             options: [])
        }
    }

    private func buildCamera() {
        let camera = SCNCamera()
        camera.fieldOfView = 30
        camera.zNear = 0.1
        camera.zFar = 90
        camera.wantsHDR = true
        camera.wantsExposureAdaptation = false
        camera.bloomIntensity = 0.35
        camera.bloomThreshold = 0.9
        camera.bloomBlurRadius = 8
        camera.saturation = 1.05
        camera.contrast = 0.15
        camera.focalLength = 42
        cameraNode.camera = camera
        // 车头朝 +Z，机位放在左前上方，看整车 3/4
        cameraNode.position = SCNVector3(4.60, 1.34, 6.45)
        cameraNode.look(at: SCNVector3(0, 0.62, -0.12))
        scene.rootNode.addChildNode(cameraNode)
    }

    // MARK: 真车网格

    private func buildBuiltin() {
        // 带关节的那台第三方模型默认关闭：它体量大、构建链路最多，
        // 万一在真机上撑不住，关掉就能回到已验证的网格。
        if UserDefaults.standard.bool(forKey: "svw.passatkey.orbitModel"),
           let orbit = OrbitLoader.load() {
            buildOrbit(orbit)
            return
        }
        guard let asset = PassatAssetLoader.load() else {
            buildFallbackBody()
            return
        }

        var materials: [SCNMaterial] = []
        materials.reserveCapacity(asset.mats.count)
        for spec in asset.mats {
            materials.append(makeMaterial(spec, textures: asset.textures))
        }

        var nodes: [String: SCNNode] = [:]
        for group in asset.groups {
            guard let geo = makeGeometry(group, words: asset.words, materials: materials) else { continue }
            let node = SCNNode(geometry: geo)
            if group.name.contains("glass") {
                node.renderingOrder = 40
            }
            nodes[group.name] = node
        }

        // 四门：铰链在立柱内侧，绕 Y 外摆；门玻璃跟着门一起转，可再独立下沉
        let slotForGroup: [String: DoorSlot] = [
            "door_fl": .frontLeft, "door_fr": .frontRight,
            "door_bl": .rearLeft, "door_br": .rearRight
        ]
        for door in asset.rig.doors {
            guard let slot = slotForGroup[door.group], let doorNode = nodes[door.group] else { continue }
            let pivot = SCNNode()
            pivot.position = SCNVector3(door.pivot.x, door.pivot.y, door.pivot.z)
            doorNode.position = SCNVector3(-door.pivot.x, -door.pivot.y, -door.pivot.z)
            pivot.addChildNode(doorNode)
            carRoot.addChildNode(pivot)
            doorPivots[slot] = pivot
            doorAngles[slot] = door.angle

            let glassGroup = door.group + "_glass"
            if let glassNode = nodes[glassGroup] {
                glassNode.position = SCNVector3(-door.pivot.x, -door.pivot.y, -door.pivot.z)
                pivot.addChildNode(glassNode)
                glassNodes[slot] = glassNode
                glassClosedY[slot] = -door.pivot.y
            }
        }

        // 尾门：铰链在尾厢前缘，绕 X 把后缘抬起
        if let trunk = asset.rig.trunk, let trunkNode = nodes[trunk.group] {
            let pivot = SCNNode()
            pivot.position = SCNVector3(trunk.pivot.x, trunk.pivot.y, trunk.pivot.z)
            trunkNode.position = SCNVector3(-trunk.pivot.x, -trunk.pivot.y, -trunk.pivot.z)
            pivot.addChildNode(trunkNode)
            carRoot.addChildNode(pivot)
            trunkPivot = pivot
            trunkAngle = trunk.angle
        }

        // 其余（车身、引擎盖、车内、轮毂……）直接挂在车根节点
        for (name, node) in nodes {
            if node.parent == nil { carRoot.addChildNode(node) }
        }
    }

    /// 带关节的第三方车模：节点层级原样保留，四门 / 引擎盖 / 尾门各绕自己的铰链转
    private func buildOrbit(_ asset: OrbitAsset) {
        // 几何是共享的、节点是新建的。每次重建视图都造一棵新树，
        // 不会出现「同一个节点挂到第二个场景」那种非法父子关系。
        let tree = asset.makeTree()
        let holder = SCNNode()
        holder.addChildNode(tree.root)
        holder.position = SCNVector3(0, 0.012, 0)
        carRoot.addChildNode(holder)

        let map: [(DoorSlot, String, Float)] = [
            (.frontLeft, "frontLeft", -1.05),
            (.frontRight, "frontRight", 1.05),
            (.rearLeft, "rearLeft", -1.05),
            (.rearRight, "rearRight", 1.05)
        ]
        for (slot, name, angle) in map {
            if let node = tree.joints[name] {
                doorPivots[slot] = node
                doorAngles[slot] = angle
            }
        }
        if let gate = tree.joints["tailgate"] {
            trunkPivot = gate
            trunkAngle = 1.15
        }
        hoodPivot = tree.joints["hood"]

        // 车漆：这台模型的 carpaint 材质是单独一层，换漆时只动它
        paintMats.append(contentsOf: tree.paint)
        for mat in tree.paint {
            mat.diffuse.contents = currentPaint
            mat.metalness.contents = 0.85
            mat.roughness.contents = 0.22
        }
    }

    /// 用户上传的模型：自动转向、按最长边缩放到 4.77 m、贴地居中
    private func buildImported(url: URL) {
        guard let result = ModelLoader.load(url: url) else {
            buildFallbackBody()
            return
        }

        let spin = SCNNode()
        spin.addChildNode(result.node)
        if result.size.x > result.size.z {
            spin.eulerAngles = SCNVector3(0, Float.pi / 2, 0)
        }

        let holder = SCNNode()
        holder.addChildNode(spin)
        guard let (mn, mx) = ModelLoader.extents(holder) else {
            buildFallbackBody()
            return
        }

        let length = max(mx.z - mn.z, 0.01)
        let scale = 4.77 / length
        holder.scale = SCNVector3(scale, scale, scale)
        holder.position = SCNVector3(-(mn.x + mx.x) / 2 * scale,
                                     -mn.y * scale + 0.012,
                                     -(mn.z + mx.z) / 2 * scale)
        carRoot.addChildNode(holder)
    }

    /// 资产缺失时的兜底车身，保证界面不空
    private func buildFallbackBody() {
        let paint = SCNMaterial()
        paint.lightingModel = .physicallyBased
        paint.diffuse.contents = currentPaint
        paint.metalness.contents = 0.7
        paint.roughness.contents = 0.12
        paint.clearCoat.contents = 1.0
        paintMats.append(paint)
        let body = SCNBox(width: 1.84, height: 0.62, length: 4.77, chamferRadius: 0.24)
        body.materials = [paint]
        let node = SCNNode(geometry: body)
        node.position = SCNVector3(0, 0.66, 0)
        carRoot.addChildNode(node)
    }

    private func makeGeometry(_ group: PassatAssetLoader.GroupSpec,
                              words: [UInt32],
                              materials: [SCNMaterial]) -> SCNGeometry? {
        let prims = group.prims
        guard !prims.isEmpty else { return nil }

        var vertexTotal = 0
        for p in prims { vertexTotal += p.nv }
        guard vertexTotal > 0 else { return nil }

        var pos = [Float](repeating: 0, count: vertexTotal * 3)
        var nrm = [Float](repeating: 0, count: vertexTotal * 3)
        var uv = [Float](repeating: 0, count: vertexTotal * 2)
        var buckets: [Int: [UInt32]] = [:]

        var vBase = 0
        for p in prims {
            let po = p.posOff / 4
            let no = p.nrmOff / 4
            let uo = p.uvOff / 4
            let io = p.idxOff / 4
            let n3 = p.nv * 3
            let n2 = p.nv * 2
            for i in 0..<n3 {
                pos[vBase * 3 + i] = Float(bitPattern: words[po + i])
                nrm[vBase * 3 + i] = Float(bitPattern: words[no + i])
            }
            for i in 0..<n2 {
                uv[vBase * 2 + i] = Float(bitPattern: words[uo + i])
            }
            var ids = buckets[p.mat] ?? []
            ids.reserveCapacity(ids.count + p.ic)
            let offset = UInt32(vBase)
            for i in 0..<p.ic { ids.append(words[io + i] + offset) }
            buckets[p.mat] = ids
            vBase += p.nv
        }

        let posData = pos.withUnsafeBufferPointer { Data(buffer: $0) }
        let nrmData = nrm.withUnsafeBufferPointer { Data(buffer: $0) }
        let uvData = uv.withUnsafeBufferPointer { Data(buffer: $0) }

        let srcPos = SCNGeometrySource(data: posData, semantic: .vertex,
                                       vectorCount: vertexTotal, usesFloatComponents: true,
                                       componentsPerVector: 3, bytesPerComponent: 4,
                                       dataOffset: 0, dataStride: 12)
        let srcNrm = SCNGeometrySource(data: nrmData, semantic: .normal,
                                       vectorCount: vertexTotal, usesFloatComponents: true,
                                       componentsPerVector: 3, bytesPerComponent: 4,
                                       dataOffset: 0, dataStride: 12)
        let srcUV = SCNGeometrySource(data: uvData, semantic: .texcoord,
                                      vectorCount: vertexTotal, usesFloatComponents: true,
                                      componentsPerVector: 2, bytesPerComponent: 4,
                                      dataOffset: 0, dataStride: 8)

        var elements: [SCNGeometryElement] = []
        var elementMats: [SCNMaterial] = []
        for (matIndex, ids) in buckets.sorted(by: { $0.key < $1.key }) {
            guard ids.count >= 3, matIndex < materials.count else { continue }
            let data = ids.withUnsafeBufferPointer { Data(buffer: $0) }
            let element = SCNGeometryElement(data: data, primitiveType: .triangles,
                                             primitiveCount: ids.count / 3, bytesPerIndex: 4)
            elements.append(element)
            elementMats.append(materials[matIndex])
        }
        guard !elements.isEmpty else { return nil }

        let geometry = SCNGeometry(sources: [srcPos, srcNrm, srcUV], elements: elements)
        geometry.materials = elementMats
        return geometry
    }

    private func makeMaterial(_ spec: PassatAssetLoader.MatSpec, textures: [String: UIImage]) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = .physicallyBased
        mat.isDoubleSided = spec.doubleSided

        let tex: UIImage? = spec.tex.flatMap { textures[$0.lowercased()] }
        let baseColor = UIColor(red: CGFloat(spec.base.x), green: CGFloat(spec.base.y),
                                blue: CGFloat(spec.base.z), alpha: 1)
        let name = spec.name

        switch true {
        case name == "Body_Paint_Black":
            mat.diffuse.contents = currentPaint
            mat.metalness.contents = 0.72
            mat.roughness.contents = 0.10
            mat.clearCoat.contents = 1.0
            mat.clearCoatRoughness.contents = 0.03
            mat.isDoubleSided = true
            paintMats.append(mat)

        case name.contains("Glass"):
            // 深色隐私玻璃：压暗、镜面反射，不写深度
            mat.diffuse.contents = UIColor(red: 0.030, green: 0.038, blue: 0.052, alpha: 1)
            mat.metalness.contents = 0.28
            mat.roughness.contents = 0.03
            mat.transparency = name.contains("Light") ? 0.62 : 0.52
            mat.blendMode = .alpha
            mat.writesToDepthBuffer = false
            mat.isDoubleSided = true

        case name.contains("Chrome") || name.contains("Mirror"):
            mat.diffuse.contents = tex ?? baseColor
            mat.metalness.contents = 0.96
            mat.roughness.contents = name.contains("Mirror") ? 0.05 : 0.16

        case name == "TailLight_Bar":
            mat.diffuse.contents = baseColor
            mat.metalness.contents = 0.25
            mat.roughness.contents = 0.18
            mat.emission.contents = UIColor(red: 0.62, green: 0.03, blue: 0.07, alpha: 1)
            mat.emission.intensity = 0.75

        case name == "VWMI_Light1":
            mat.diffuse.contents = tex ?? baseColor
            mat.metalness.contents = 0.35
            mat.roughness.contents = 0.08
            mat.emission.contents = tex ?? baseColor
            mat.emission.intensity = 0.18

        case name == "VWMI_Tyre1":
            mat.diffuse.contents = tex ?? baseColor
            mat.metalness.contents = 0.0
            mat.roughness.contents = 0.88

        case name == "VWMI_Rim1":
            mat.diffuse.contents = tex ?? baseColor
            mat.metalness.contents = 0.85
            mat.roughness.contents = 0.24

        default:
            mat.diffuse.contents = tex ?? baseColor
            mat.metalness.contents = CGFloat(spec.metal)
            mat.roughness.contents = CGFloat(max(0.06, spec.rough))
            if spec.blend {
                mat.diffuse.contents = tex ?? baseColor
                mat.transparencyMode = .aOne
                mat.blendMode = .alpha
                mat.writesToDepthBuffer = false
                mat.isDoubleSided = true
            }
            if spec.emissive.x > 0 || spec.emissive.y > 0 || spec.emissive.z > 0 {
                mat.emission.contents = UIColor(red: CGFloat(spec.emissive.x),
                                                green: CGFloat(spec.emissive.y),
                                                blue: CGFloat(spec.emissive.z), alpha: 1)
                mat.emission.intensity = 0.4
            }
        }
        return mat
    }
}

// MARK: - 资产读取

enum PassatAssetLoader {
    struct Prim {
        let posOff: Int, nrmOff: Int, uvOff: Int, idxOff: Int
        let nv: Int, ic: Int, mat: Int
    }

    struct GroupSpec {
        let name: String
        let prims: [Prim]
    }

    struct MatSpec {
        let name: String
        let base: SIMD4<Float>
        let tex: String?
        let metal: Float
        let rough: Float
        let emissive: SIMD3<Float>
        let blend: Bool
        let doubleSided: Bool
    }

    struct DoorSpec {
        let group: String
        let pivot: SIMD3<Float>
        let angle: Float
    }

    struct GlassSpec {
        let group: String
        let drop: SIMD3<Float>
    }

    struct TrunkSpec {
        let group: String
        let pivot: SIMD3<Float>
        let angle: Float
    }

    struct Rig {
        let doors: [DoorSpec]
        let glasses: [GlassSpec]
        let trunk: TrunkSpec?
    }

    struct Asset {
        let groups: [GroupSpec]
        let mats: [MatSpec]
        let rig: Rig
        let words: [UInt32]
        let textures: [String: UIImage]
    }

    static func load() -> Asset? {
        guard let jsonURL = find("PassatB8", "json", subdirs: ["PassatAssets", ""]) else { return nil }
        guard let binURL = find("PassatB8", "bin", subdirs: ["PassatAssets", ""]) else { return nil }
        guard let jsonData = try? Data(contentsOf: jsonURL),
              let binData = try? Data(contentsOf: binURL),
              let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] else {
            return nil
        }

        var words = [UInt32](repeating: 0, count: binData.count / 4)
        words.withUnsafeMutableBytes { dst in
            binData.withUnsafeBytes { src in
                dst.copyMemory(from: src)
            }
        }

        // 材质
        var mats: [MatSpec] = []
        if let list = root["materials"] as? [[String: Any]] {
            for m in list {
                let base = (m["base"] as? [NSNumber])?.map { $0.floatValue } ?? [1, 1, 1, 1]
                let emis = (m["emissive"] as? [NSNumber])?.map { $0.floatValue } ?? [0, 0, 0]
                mats.append(MatSpec(
                    name: m["name"] as? String ?? "mat",
                    base: SIMD4<Float>(base.count > 0 ? base[0] : 1,
                                       base.count > 1 ? base[1] : 1,
                                       base.count > 2 ? base[2] : 1,
                                       base.count > 3 ? base[3] : 1),
                    tex: m["tex"] as? String,
                    metal: (m["metal"] as? NSNumber)?.floatValue ?? 0,
                    rough: (m["rough"] as? NSNumber)?.floatValue ?? 0.6,
                    emissive: SIMD3<Float>(emis.count > 0 ? emis[0] : 0,
                                           emis.count > 1 ? emis[1] : 0,
                                           emis.count > 2 ? emis[2] : 0),
                    blend: (m["alphaMode"] as? String) == "BLEND",
                    doubleSided: (m["doubleSided"] as? Bool) ?? false))
            }
        }

        // 分组
        var groups: [GroupSpec] = []
        if let glist = root["groups"] as? [[String: Any]] {
            for g in glist {
                var prims: [Prim] = []
                if let plist = g["prims"] as? [[String: Any]] {
                    for p in plist {
                        prims.append(Prim(
                            posOff: (p["pos"] as? NSNumber)?.intValue ?? 0,
                            nrmOff: (p["nrm"] as? NSNumber)?.intValue ?? 0,
                            uvOff: (p["uv"] as? NSNumber)?.intValue ?? 0,
                            idxOff: (p["idx"] as? NSNumber)?.intValue ?? 0,
                            nv: (p["nv"] as? NSNumber)?.intValue ?? 0,
                            ic: (p["ic"] as? NSNumber)?.intValue ?? 0,
                            mat: (p["mat"] as? NSNumber)?.intValue ?? 0))
                    }
                }
                groups.append(GroupSpec(name: g["name"] as? String ?? "group", prims: prims))
            }
        }
        guard !groups.isEmpty, !mats.isEmpty, !words.isEmpty else { return nil }

        // 绑定
        var doors: [DoorSpec] = []
        var glasses: [GlassSpec] = []
        var trunk: TrunkSpec?
        if let rig = root["rig"] as? [String: Any] {
            if let dlist = rig["doors"] as? [[String: Any]] {
                for d in dlist {
                    let p = (d["pivot"] as? [NSNumber])?.map { $0.floatValue } ?? [0, 0, 0]
                    doors.append(DoorSpec(group: d["group"] as? String ?? "",
                                          pivot: SIMD3<Float>(p[0], p[1], p[2]),
                                          angle: (d["angle"] as? NSNumber)?.floatValue ?? 1.05))
                }
            }
            if let glist = rig["glasses"] as? [[String: Any]] {
                for g in glist {
                    let p = (g["drop"] as? [NSNumber])?.map { $0.floatValue } ?? [0, -0.3, 0]
                    glasses.append(GlassSpec(group: g["group"] as? String ?? "",
                                             drop: SIMD3<Float>(p[0], p[1], p[2])))
                }
            }
            if let t = rig["trunk"] as? [String: Any] {
                let p = (t["pivot"] as? [NSNumber])?.map { $0.floatValue } ?? [0, 0, 0]
                trunk = TrunkSpec(group: t["group"] as? String ?? "",
                                  pivot: SIMD3<Float>(p[0], p[1], p[2]),
                                  angle: (t["angle"] as? NSNumber)?.floatValue ?? 1.15)
            }
        }

        // 贴图
        var textures: [String: UIImage] = [:]
        for m in mats {
            guard let tex = m.tex, textures[tex.lowercased()] == nil else { continue }
            let name = (tex as NSString).deletingPathExtension
            let ext = (tex as NSString).pathExtension
            if let url = find(name, ext, subdirs: ["PassatAssets/tex", "tex", "PassatAssets", ""]),
               let image = UIImage(contentsOfFile: url.path) {
                textures[tex.lowercased()] = image
            }
        }

        return Asset(groups: groups, mats: mats,
                     rig: Rig(doors: doors, glasses: glasses, trunk: trunk),
                     words: words, textures: textures)
    }

    private static func find(_ name: String, _ ext: String, subdirs: [String]) -> URL? {
        for dir in subdirs {
            let sub = dir.isEmpty ? nil : dir
            if let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: sub) {
                return url
            }
        }
        return nil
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

    @ObservedObject private var modelStore = ModelStore.shared
    @State private var showModelSheet = false

    private var accent: Color {
        locked ? Color(red: 0.16, green: 0.78, blue: 0.55) : Color(red: 0.98, green: 0.55, blue: 0.18)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(
                    colors: [Color(red: 0.10, green: 0.12, blue: 0.15), Color(red: 0.02, green: 0.03, blue: 0.04)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))

            RadialGradient(colors: [accent.opacity(0.16), .clear],
                           center: .init(x: 0.5, y: 0.74), startRadius: 12, endRadius: 220)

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

                CarSceneView(doors: doors, windows: windows, locked: locked, paintHex: paintHex,
                             modelKey: modelStore.modelKey,
                             modelURL: modelStore.currentURL,
                             backdrop: modelStore.backdrop)
                    .frame(height: 208)
                    .clipShape(RoundedRectangle(cornerRadius: 18))

                HStack(spacing: 6) {
                    Image(systemName: "cube.transparent").font(.caption2)
                    Text(modelStore.current.name).lineLimit(1)
                    if modelStore.current.isBuiltin {
                        Text("· Ddiaz Design / CC BY-NC-SA 4.0").lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Menu {
                        Button { showModelSheet = true } label: {
                            Label("换模型 / 导入", systemImage: "square.and.arrow.down")
                        }
                        Menu {
                            ForEach(BackdropMode.allCases) { mode in
                                Button { modelStore.setBackdrop(mode) } label: {
                                    Label(mode.title,
                                          systemImage: modelStore.backdrop == mode ? "checkmark" : mode.symbol)
                                }
                            }
                        } label: {
                            Label("背景：\(modelStore.backdrop.title)", systemImage: "photo.fill")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "slider.horizontal.3")
                            Text("模型 / 背景")
                        }
                        .font(.caption2)
                        .foregroundColor(.white.opacity(0.6))
                    }
                }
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
        .sheet(isPresented: $showModelSheet) {
            ModelPickerView(store: modelStore)
        }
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
