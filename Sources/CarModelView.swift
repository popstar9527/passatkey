import SwiftUI
import SceneKit
import UIKit

/// PassatKey 的 3D 车模：车身与座舱都是「参数化放样曲面」——
/// 沿车身 X 轴摆几十个截面环（超椭圆截面，宽度/高度都随位置变化），连成连续光滑的车体，
/// 底部高度随车轮位置起伏，自然形成轮拱开口。
/// 尺寸取帕萨特 B8 实车：4933 × 1836 × 1469，轴距 2871。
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

    /// 默认车漆：实车那身近黑
    private var currentPaint = UIColor(red: 0.045, green: 0.049, blue: 0.056, alpha: 1)
    private let glass = UIColor(red: 0.085, green: 0.110, blue: 0.155, alpha: 1)
    private let chrome = UIColor(white: 0.80, alpha: 1)
    private let darkTrim = UIColor(white: 0.07, alpha: 1)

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
            node.position.y = isOpen ? closedY - 0.28 : closedY
        }

        if let gate = tailgatePivot {
            gate.eulerAngles = SCNVector3(0, 0, doors.trunk ? -0.70 : 0)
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
                : UIColor(red: 0.98, green: 0.55, blue: 0.18, alpha: 0.18)
        }

        SCNTransaction.commit()
    }

    // MARK: 地面与灯光

    private func buildGround() {
        let floor = SCNFloor()
        floor.reflectivity = 0.32
        floor.reflectionFalloffEnd = 5.0
        let mat = SCNMaterial()
        mat.diffuse.contents = UIColor(white: 0.05, alpha: 1)
        mat.roughness.contents = 0.72
        mat.metalness.contents = 0.15
        mat.lightingModel = .physicallyBased
        floor.materials = [mat]
        scene.rootNode.addChildNode(SCNNode(geometry: floor))

        let glowMat = SCNMaterial()
        glowMat.lightingModel = .constant
        glowMat.diffuse.contents = UIColor(red: 0.16, green: 0.78, blue: 0.55, alpha: 0.35)
        glowMat.emission.contents = UIColor(red: 0.16, green: 0.78, blue: 0.55, alpha: 1)
        glowMat.writesToDepthBuffer = false
        underglow = glowMat

        let glowBox = SCNBox(width: 4.4, height: 0.012, length: 1.70, chamferRadius: 0.24)
        glowBox.materials = [glowMat]
        let glowNode = SCNNode(geometry: glowBox)
        glowNode.position = SCNVector3(0, 0.02, 0)
        glowNode.renderingOrder = 5
        scene.rootNode.addChildNode(glowNode)

        let blobMat = SCNMaterial()
        blobMat.lightingModel = .constant
        blobMat.diffuse.contents = UIColor(white: 0, alpha: 0.42)
        blobMat.transparency = 0.6
        blobMat.writesToDepthBuffer = false
        let blob = SCNPlane(width: 5.8, height: 2.8)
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
        camera.fieldOfView = 32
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
        cameraNode.position = SCNVector3(6.9, 1.42, 4.7)
        cameraNode.look(at: SCNVector3(-0.15, 0.68, 0))
        scene.rootNode.addChildNode(cameraNode)
    }

    // MARK: 材质与小构件

    private func material(_ color: UIColor, metal: CGFloat, rough: CGFloat,
                          model: SCNMaterial.LightingModel = .physicallyBased) -> SCNMaterial {
        let mat = SCNMaterial()
        mat.lightingModel = model
        mat.diffuse.contents = color
        mat.metalness.contents = metal
        mat.roughness.contents = rough
        return mat
    }

    private func paintMaterial(metal: CGFloat = 0.62, rough: CGFloat = 0.22, doubleSided: Bool = true) -> SCNMaterial {
        let mat = material(currentPaint, metal: metal, rough: rough)
        mat.isDoubleSided = doubleSided
        mat.clearCoat.contents = 1.0
        mat.clearCoatRoughness.contents = 0.06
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

    // MARK: 放样曲面

    /// 一个截面站位：车身某 x 处，底部/顶部高度与底部/顶部半宽
    private struct Station {
        var x: Float
        var yBottom: Float
        var yTop: Float
        var wBottom: Float
        var wTop: Float
    }

    /// 把一串截面环连成光滑实体；exponent 越大截面越方，越小越圆
    private func loft(_ stations: [Station], ring: Int = 44, exponent: Float = 3.2) -> SCNGeometry {
        var verts: [SCNVector3] = []
        var idx: [Int32] = []

        func point(_ s: Station, _ j: Int) -> SCNVector3 {
            let t = Float(j) / Float(ring) * Float.pi * 2
            let cz = cos(t)
            let cy = sin(t)
            let p = 2.0 / exponent
            let halfH = (s.yTop - s.yBottom) / 2
            let centerY = (s.yTop + s.yBottom) / 2
            let ny = powf(abs(cy), p) * (cy < 0 ? -1 : 1)
            let y = centerY + halfH * ny
            let span = s.yTop - s.yBottom
            let frac: Float = span > 0.0001 ? min(1, max(0, (y - s.yBottom) / span)) : 0
            let w = s.wBottom + (s.wTop - s.wBottom) * frac
            let nz = powf(abs(cz), p) * (cz < 0 ? -1 : 1)
            return SCNVector3(s.x, y, w * nz)
        }

        for s in stations {
            for j in 0..<ring { verts.append(point(s, j)) }
        }

        for i in 0..<(stations.count - 1) {
            for j in 0..<ring {
                let a = Int32(i * ring + j)
                let b = Int32(i * ring + (j + 1) % ring)
                let c = Int32((i + 1) * ring + j)
                let d = Int32((i + 1) * ring + (j + 1) % ring)
                idx.append(contentsOf: [a, c, b, b, c, d])
            }
        }

        // 首尾封口（车头/车尾面）
        if let first = stations.first, let last = stations.last {
            let frontCenter = Int32(verts.count)
            verts.append(SCNVector3(first.x, (first.yTop + first.yBottom) / 2, 0))
            for j in 0..<ring {
                let a = Int32(j)
                let b = Int32((j + 1) % ring)
                idx.append(contentsOf: [frontCenter, a, b])
            }

            let rearCenter = Int32(verts.count)
            verts.append(SCNVector3(last.x, (last.yTop + last.yBottom) / 2, 0))
            let offset = (stations.count - 1) * ring
            for j in 0..<ring {
                let a = Int32(offset + j)
                let b = Int32(offset + (j + 1) % ring)
                idx.append(contentsOf: [rearCenter, b, a])
            }
        }

        var normals = computeNormals(verts: verts, indices: idx)
        // 检查法线朝向：取一个明显在右侧的车身点，法线应朝 +Z，否则整体翻面
        if let probe = verts.enumerated().max(by: { abs($0.element.z) < abs($1.element.z) }), probe.element.y > 0.4 {
            if normals[probe.offset].z < 0 {
                for i in stride(from: 0, to: idx.count, by: 3) {
                    idx.swapAt(i + 1, i + 2)
                }
                normals = computeNormals(verts: verts, indices: idx)
            }
        }

        let source = SCNGeometrySource(vertices: verts)
        let normalSource = SCNGeometrySource(normals: normals)
        let element = SCNGeometryElement(indices: idx, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [source, normalSource], elements: [element])
        return geometry
    }

    private func computeNormals(verts: [SCNVector3], indices: [Int32]) -> [SCNVector3] {
        var normals = [SCNVector3](repeating: SCNVector3(0, 0, 0), count: verts.count)
        for i in stride(from: 0, to: indices.count, by: 3) {
            let a = verts[Int(indices[i])]
            let b = verts[Int(indices[i + 1])]
            let c = verts[Int(indices[i + 2])]
            let ab = SCNVector3(b.x - a.x, b.y - a.y, b.z - a.z)
            let ac = SCNVector3(c.x - a.x, c.y - a.y, c.z - a.z)
            let n = SCNVector3(ab.y * ac.z - ab.z * ac.y,
                               ab.z * ac.x - ab.x * ac.z,
                               ab.x * ac.y - ab.y * ac.x)
            for index in [indices[i], indices[i + 1], indices[i + 2]] {
                let k = Int(index)
                normals[k] = SCNVector3(normals[k].x + n.x, normals[k].y + n.y, normals[k].z + n.z)
            }
        }
        for i in 0..<normals.count {
            let n = normals[i]
            let len = sqrt(n.x * n.x + n.y * n.y + n.z * n.z)
            if len > 0.000001 {
                normals[i] = SCNVector3(n.x / len, n.y / len, n.z / len)
            }
        }
        return normals
    }

    /// 分段余弦插值查表：给一串 (x, value) 控制点，按 x 求平滑值（升序降序都能吃）
    private func lookup(_ x: Float, _ table: [(Float, Float)]) -> Float {
        guard let first = table.first, let last = table.last else { return 0 }
        if first.0 > last.0 { return lookup(x, Array(table.reversed())) }
        if x <= first.0 { return first.1 }
        if x >= last.0 { return last.1 }
        for i in 0..<(table.count - 1) {
            let a = table[i]
            let b = table[i + 1]
            if x >= a.0 && x <= b.0 {
                let t = (x - a.0) / (b.0 - a.0)
                let smooth = 0.5 - 0.5 * cos(Float.pi * t)
                return a.1 + (b.1 - a.1) * smooth
            }
        }
        return table[table.count - 1].1
    }

    // MARK: 车体

    private func buildCar() {
        addBody()
        addCabin()
        addWheelWells()
        addWheels()
        addFrontEnd()
        addRearEnd()
        addSideTrim()
        addDoors()
        addMirrors()
        addTailgate()
        addBadging()
    }

    private let frontAxle: Float = 1.4355
    private let rearAxle: Float = -1.4355
    private let wheelRadius: Float = 0.345
    private let archAmp: Float = 0.565
    private let archHalf: Float = 0.625

    /// 前后轮拱顶起曲线：底边在轴心附近抬高，形成光滑的轮拱开口
    private func archLift(_ x: Float) -> Float {
        var lift: Float = 0
        for center in [frontAxle, rearAxle] {
            let dx = abs(x - center)
            if dx < archHalf {
                lift = max(lift, archAmp * 0.5 * (1 + cos(Float.pi * dx / archHalf)))
            }
        }
        return lift
    }

    private func bodyStations() -> [Station] {
        let halfWidthTable: [(Float, Float)] = [
            (-2.47, 0.700), (-2.43, 0.790), (-2.34, 0.862), (-2.10, 0.905),
            (-1.60, 0.916), (-0.30, 0.918), (0.90, 0.916), (1.55, 0.908),
            (1.95, 0.895), (2.20, 0.878), (2.36, 0.848), (2.43, 0.795), (2.47, 0.715)
        ]
        let topTable: [(Float, Float)] = [
            (-2.47, 0.975), (-2.43, 0.995), (-2.34, 1.020), (-2.20, 1.035),
            (-1.95, 1.042), (-1.20, 1.050), (-0.40, 1.058), (0.60, 1.062),
            (0.95, 1.058), (1.20, 1.050), (1.55, 1.040), (1.90, 1.028),
            (2.12, 1.016), (2.30, 1.000), (2.38, 0.975), (2.43, 0.945), (2.47, 0.905)
        ]
        let bottomTable: [(Float, Float)] = [
            (-2.47, 0.230), (-2.30, 0.175), (-1.95, 0.160), (0.0, 0.160),
            (2.05, 0.160), (2.32, 0.180), (2.47, 0.225)
        ]

        var result: [Station] = []
        let count = 84
        for i in 0...count {
            let x = -2.47 + (4.94 * Float(i) / Float(count))
            let w = lookup(x, halfWidthTable)
            let yT = lookup(x, topTable)
            let base = lookup(x, bottomTable)
            let lift = archLift(x)
            let yB = min(base + lift, yT - 0.12)
            let tuck: Float = 0.030 + 0.050 * (lift / archAmp)
            result.append(Station(x: x, yBottom: yB, yTop: yT, wBottom: max(0.05, w - tuck), wTop: w))
        }
        return result
    }

    private func addBody() {
        let geometry = loft(bodyStations(), ring: 64, exponent: 3.4)
        geometry.materials = [paintMaterial()]
        let node = SCNNode(geometry: geometry)
        carRoot.addChildNode(node)
    }

    /// 座舱：底边压在腰线上，顶边从风挡根部升到车顶再落到车尾，侧壁向车顶收（tumblehome）
    private func addCabin() {
        let roofTable: [(Float, Float)] = [
            (0.98, 1.030), (0.90, 1.115), (0.78, 1.205), (0.60, 1.295),
            (0.40, 1.365), (0.20, 1.415), (0.02, 1.440), (-0.70, 1.442),
            (-0.86, 1.425), (-1.02, 1.380), (-1.20, 1.300), (-1.36, 1.215),
            (-1.52, 1.105), (-1.60, 1.040)
        ]
        var stations: [Station] = []
        let count = 44
        for i in 0...count {
            let x = 0.98 - (2.58 * Float(i) / Float(count))
            let top = lookup(x, roofTable)
            stations.append(Station(x: x, yBottom: 1.000, yTop: top, wBottom: 0.800, wTop: 0.688))
        }
        let geometry = loft(stations, ring: 48, exponent: 3.0)
        let glassMat = material(glass, metal: 0.55, rough: 0.045)
        glassMat.isDoubleSided = true
        glassMat.clearCoat.contents = 1.0
        glassMat.clearCoatRoughness.contents = 0.03
        glassMat.transparency = 0.96
        geometry.materials = [glassMat]
        let node = SCNNode(geometry: geometry)
        carRoot.addChildNode(node)

        // 车顶漆面：把座舱顶盖切成车漆（不然整块看起来像全景玻璃）
        var roofStations: [Station] = []
        let roofCount = 22
        for i in 0...roofCount {
            let x = 0.26 - (1.12 * Float(i) / Float(roofCount))
            let top = lookup(x, roofTable)
            roofStations.append(Station(x: x, yBottom: max(1.000, top - 0.125), yTop: top + 0.004,
                                        wBottom: 0.688, wTop: 0.690))
        }
        let roofGeo = loft(roofStations, ring: 40, exponent: 3.0)
        roofGeo.materials = [paintMaterial(metal: 0.6, rough: 0.24)]
        carRoot.addChildNode(SCNNode(geometry: roofGeo))

        addPillars()
    }

    /// A 柱、B 柱、C 柱：车漆/黑漆色的框，把「玻璃棚」变成有窗框的车窗
    private func addPillars() {
        let pillarMat = paintMaterial(metal: 0.5, rough: 0.3, doubleSided: false)
        let blackMat = material(UIColor(white: 0.015, alpha: 1), metal: 0.2, rough: 0.45)

        for side in [Float(1), Float(-1)] {
            // A 柱：从风挡根部斜上到车顶前缘
            let aPillar = box(0.055, 0.42, 0.055, SCNVector3(0, 0, 0), pillarMat, chamfer: 0.02)
            aPillar.eulerAngles = SCNVector3(0, 0, 0.58)
            aPillar.position = SCNVector3(0.60, 1.225, side * 0.712)
            carRoot.addChildNode(aPillar)

            // C 柱：从车顶后缘落到尾厢，做出溜背的柱宽
            let cPillar = box(0.055, 0.46, 0.055, SCNVector3(0, 0, 0), pillarMat, chamfer: 0.02)
            cPillar.eulerAngles = SCNVector3(0, 0, 0.64)
            cPillar.position = SCNVector3(-1.22, 1.240, side * 0.706)
            carRoot.addChildNode(cPillar)

            // B 柱：前门与后门之间那道黑柱
            let bPillar = box(0.105, 0.395, 0.030, SCNVector3(-0.045, 1.215, side * 0.792), blackMat, chamfer: 0.012)
            carRoot.addChildNode(bPillar)
        }
    }

    private func addWheelWells() {
        // 轮拱内侧的暗色内衬，透出轮拱深度
        let wellMat = material(UIColor(white: 0.018, alpha: 1), metal: 0.0, rough: 0.95)
        for x in [frontAxle, rearAxle] {
            for z in [Float(0.70), Float(-0.70)] {
                let bore = SCNCylinder(radius: CGFloat(wheelRadius + 0.085), height: 0.24)
                bore.radialSegmentCount = 40
                bore.materials = [wellMat]
                let node = SCNNode(geometry: bore)
                node.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
                node.position = SCNVector3(x, wheelRadius, z)
                carRoot.addChildNode(node)
            }
        }
    }

    private func addWheels() {
        let tireMat = material(UIColor(white: 0.035, alpha: 1), metal: 0.0, rough: 0.92)
        let rimMat = material(UIColor(white: 0.82, alpha: 1), metal: 0.95, rough: 0.14)
        rimMats.append(rimMat)
        let innerMat = material(UIColor(white: 0.10, alpha: 1), metal: 0.5, rough: 0.55)
        let spokeMat = material(UIColor(white: 0.88, alpha: 1), metal: 0.9, rough: 0.18)

        let positions: [SCNVector3] = [
            SCNVector3(frontAxle, wheelRadius, 0.780),
            SCNVector3(frontAxle, wheelRadius, -0.780),
            SCNVector3(rearAxle, wheelRadius, 0.780),
            SCNVector3(rearAxle, wheelRadius, -0.780)
        ]

        for pos in positions {
            let tire = SCNCylinder(radius: CGFloat(wheelRadius), height: 0.225)
            tire.radialSegmentCount = 56
            tire.materials = [tireMat]
            let tireNode = SCNNode(geometry: tire)
            tireNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            tireNode.position = pos
            carRoot.addChildNode(tireNode)

            let rimRadius: CGFloat = CGFloat(wheelRadius) - 0.100
            let rim = SCNCylinder(radius: rimRadius, height: 0.228)
            rim.radialSegmentCount = 48
            rim.materials = [innerMat]
            let rimNode = SCNNode(geometry: rim)
            rimNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            rimNode.position = pos
            carRoot.addChildNode(rimNode)

            let faceZ = pos.z > 0 ? pos.z + 0.107 : pos.z - 0.107

            // 双色多辐：10 根辐条 + 中心盖
            for index in 0..<10 {
                let angle = Float(index) * (Float.pi * 2 / 10)
                let spoke = box(0.078, CGFloat(rimRadius) * 1.62, 0.020, SCNVector3(0, 0, 0), spokeMat, chamfer: 0.014)
                spoke.eulerAngles = SCNVector3(0, 0, angle)
                spoke.position = SCNVector3(pos.x, pos.y, faceZ)
                carRoot.addChildNode(spoke)
            }

            let lip = SCNCylinder(radius: rimRadius + 0.012, height: 0.014)
            lip.radialSegmentCount = 48
            lip.materials = [rimMat]
            let lipNode = SCNNode(geometry: lip)
            lipNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            lipNode.position = SCNVector3(pos.x, pos.y, faceZ)
            carRoot.addChildNode(lipNode)

            let cap = SCNCylinder(radius: 0.066, height: 0.026)
            cap.radialSegmentCount = 24
            cap.materials = [rimMat]
            let capNode = SCNNode(geometry: cap)
            capNode.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            capNode.position = SCNVector3(pos.x, pos.y, faceZ)
            carRoot.addChildNode(capNode)
        }
    }

    private func addFrontEnd() {
        let chromeMat = material(chrome, metal: 0.98, rough: 0.10)
        let trimMat = material(darkTrim, metal: 0.4, rough: 0.42)
        let glossMat = material(UIColor(white: 0.02, alpha: 1), metal: 0.9, rough: 0.12)

        // 宽幅横格栅（黑亮底 + 5 道镀铬横条 + 外框）
        carRoot.addChildNode(box(0.075, 0.180, 0.980, SCNVector3(2.435, 0.700, 0), glossMat, chamfer: 0.032))
        for index in 0..<5 {
            let y = Float(0.628) + Float(index) * 0.035
            carRoot.addChildNode(box(0.055, 0.012, 0.960, SCNVector3(2.470, y, 0), chromeMat, chamfer: 0.005))
        }
        carRoot.addChildNode(box(0.05, 0.014, 1.000, SCNVector3(2.468, 0.796, 0), chromeMat, chamfer: 0.006))
        carRoot.addChildNode(box(0.05, 0.014, 1.000, SCNVector3(2.468, 0.604, 0), chromeMat, chamfer: 0.006))

        // 大灯：细长、上扬，内嵌日行灯带
        let lensMat = SCNMaterial()
        lensMat.lightingModel = .physicallyBased
        lensMat.diffuse.contents = UIColor(white: 0.92, alpha: 1)
        lensMat.emission.contents = UIColor(red: 0.78, green: 0.87, blue: 1.0, alpha: 1)
        lensMat.emission.intensity = 0.8
        lensMat.roughness.contents = 0.05
        lensMat.metalness.contents = 0.25

        let drlMat = SCNMaterial()
        drlMat.lightingModel = .constant
        drlMat.diffuse.contents = UIColor.white

        for z in [Float(0.535), Float(-0.535)] {
            let lamp = box(0.085, 0.072, 0.300, SCNVector3(2.440, 0.795, z), lensMat, chamfer: 0.020)
            lamp.eulerAngles = SCNVector3(0, 0, z > 0 ? 0.10 : -0.10)
            carRoot.addChildNode(lamp)

            let strip = box(0.02, 0.015, 0.260, SCNVector3(2.482, 0.762, z), drlMat, chamfer: 0.006)
            strip.eulerAngles = SCNVector3(0, 0, z > 0 ? 0.10 : -0.10)
            carRoot.addChildNode(strip)
        }

        // 下进气格栅 + 上下镀铬饰条（实车前保上那两道）
        carRoot.addChildNode(box(0.065, 0.150, 0.860, SCNVector3(2.442, 0.360, 0), trimMat, chamfer: 0.045))
        carRoot.addChildNode(box(0.05, 0.016, 0.900, SCNVector3(2.474, 0.442, 0), chromeMat, chamfer: 0.006))
        carRoot.addChildNode(box(0.05, 0.016, 0.900, SCNVector3(2.474, 0.286, 0), chromeMat, chamfer: 0.006))

        // 前保下部两侧的横向饰件，压住前脸的宽扁感
        carRoot.addChildNode(box(0.06, 0.045, 1.180, SCNVector3(2.470, 0.530, 0), chromeMat, chamfer: 0.010))
    }

    private func addRearEnd() {
        let chromeMat = material(chrome, metal: 0.98, rough: 0.10)
        let trimMat = material(darkTrim, metal: 0.4, rough: 0.45)

        let tailMat = SCNMaterial()
        tailMat.lightingModel = .physicallyBased
        tailMat.diffuse.contents = UIColor(red: 0.42, green: 0.03, blue: 0.05, alpha: 1)
        tailMat.emission.contents = UIColor(red: 0.96, green: 0.16, blue: 0.14, alpha: 1)
        tailMat.emission.intensity = 0.7
        tailMat.roughness.contents = 0.12
        tailMat.metalness.contents = 0.2

        // 贯穿式尾灯 + 上方镀铬细条
        carRoot.addChildNode(box(0.055, 0.065, 1.240, SCNVector3(-2.462, 0.930, 0), tailMat, chamfer: 0.020))
        carRoot.addChildNode(box(0.05, 0.014, 1.260, SCNVector3(-2.478, 0.972, 0), chromeMat, chamfer: 0.006))
        // 后保下缘镀铬 + 黑色下包围
        carRoot.addChildNode(box(0.05, 0.019, 1.200, SCNVector3(-2.478, 0.520, 0), chromeMat, chamfer: 0.006))
        carRoot.addChildNode(box(0.055, 0.175, 1.160, SCNVector3(-2.470, 0.395, 0), trimMat, chamfer: 0.04))

        // 双出镀铬排气
        for z in [Float(0.42), Float(-0.42)] {
            carRoot.addChildNode(box(0.055, 0.066, 0.260, SCNVector3(-2.478, 0.330, z), chromeMat, chamfer: 0.024))
        }
    }

    private func addSideTrim() {
        let chromeMat = material(chrome, metal: 0.98, rough: 0.10)
        // 窗线镀铬（沿腰线一圈）
        carRoot.addChildNode(box(2.40, 0.018, 1.842, SCNVector3(-0.10, 1.044, 0), chromeMat, chamfer: 0.008))
        // 侧裙镀铬 + 下方黑裙边（裙边压到 0.16，这里贴着下缘）
        for z in [Float(0.895), Float(-0.895)] {
            carRoot.addChildNode(box(2.26, 0.022, 0.026, SCNVector3(-0.05, 0.285, z), chromeMat, chamfer: 0.008))
            carRoot.addChildNode(box(2.10, 0.048, 0.024, SCNVector3(-0.05, 0.185, z),
                                     material(darkTrim, metal: 0.25, rough: 0.6), chamfer: 0.008))
        }
        // 腰线折痕（细亮条，贴着实车那条直腰线）
        for z in [Float(0.918), Float(-0.918)] {
            carRoot.addChildNode(box(2.62, 0.011, 0.010, SCNVector3(-0.05, 0.845, z),
                                     material(UIColor(white: 0.96, alpha: 1), metal: 0.2, rough: 0.5), chamfer: 0.004))
        }
        // 轮眉外沿：贴着轮拱开口一圈的车漆色亮边
        let lipMat = paintMaterial(metal: 0.55, rough: 0.28, doubleSided: true)
        for x in [frontAxle, rearAxle] {
            for z in [Float(0.898), Float(-0.898)] {
                let lip = SCNTorus(ringRadius: 0.432, pipeRadius: 0.013)
                lip.ringSegmentCount = 56
                lip.pipeSegmentCount = 10
                lip.materials = [lipMat]
                let node = SCNNode(geometry: lip)
                node.position = SCNVector3(x, wheelRadius, z)
                carRoot.addChildNode(node)
            }
        }
    }

    private func addMirrors() {
        for z in [Float(0.92), Float(-0.92)] {
            let mirror = box(0.16, 0.070, 0.13, SCNVector3(0.90, 1.140, z),
                             paintMaterial(metal: 0.55, rough: 0.26), chamfer: 0.035)
            carRoot.addChildNode(mirror)
            let stalk = box(0.05, 0.032, 0.10, SCNVector3(0.905, 1.115, z * 0.90),
                            material(darkTrim, metal: 0.3, rough: 0.55), chamfer: 0.01)
            carRoot.addChildNode(stalk)
        }
        // 车顶鲨鱼鳍天线
        carRoot.addChildNode(box(0.10, 0.040, 0.032, SCNVector3(-0.78, 1.462, 0),
                                 material(currentPaint, metal: 0.5, rough: 0.3), chamfer: 0.018))
    }

    // MARK: 车门 / 车窗 / 尾门

    private func addDoors() {
        let paintMat = paintMaterial(metal: 0.58, rough: 0.24, doubleSided: false)
        let glassMat = material(glass, metal: 0.5, rough: 0.06, model: .physicallyBased)
        glassMat.isDoubleSided = true
        glassMat.clearCoat.contents = 1.0
        let handleMat = paintMaterial(metal: 0.5, rough: 0.3, doubleSided: false)
        let seamMat = material(UIColor(white: 0.012, alpha: 1), metal: 0, rough: 0.9)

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

        // 门板：贴在车身侧壁外侧一点点，做成薄壳
        let panel = box(width, 0.70, 0.018, SCNVector3(centerOffset, 0.715, side * 0.930), paint, chamfer: 0.03)
        pivot.addChildNode(panel)

        // 车窗玻璃（顶部下沉，跟着门一起转）
        let window = box(width * 0.90, 0.255, 0.014, SCNVector3(centerOffset, 1.200, side * 0.800), glass, chamfer: 0.012)
        pivot.addChildNode(window)
        windowNodes[slot] = window
        windowClosedY[slot] = 1.200

        // 门把手（同车漆）
        let handleNode = box(0.185, 0.030, 0.024,
                             SCNVector3(centerOffset + (centerOffset < 0 ? 0.22 : -0.22), 0.905, side * 0.945),
                             handle, chamfer: 0.010)
        pivot.addChildNode(handleNode)

        // 门缝
        let seam = box(0.010, 0.70, 0.020,
                       SCNVector3(centerOffset + (centerOffset < 0 ? Float(width) / 2 : -Float(width) / 2),
                                  0.715, side * 0.943),
                       seam, chamfer: 0.003)
        pivot.addChildNode(seam)

        carRoot.addChildNode(pivot)
        pivots[slot] = pivot

        let sign: Float = (slot == .frontLeft || slot == .rearRight) ? 1 : -1
        openAngles[slot] = sign * 0.86
    }

    private func addTailgate() {
        // 尾门：铰链在尾厢前缘，绕 Z 轴把尾端抬起
        let pivot = SCNNode()
        pivot.position = SCNVector3(-1.83, 1.038, 0)
        let lidMat = paintMaterial(metal: 0.58, rough: 0.26, doubleSided: true)
        let lid = box(0.50, 0.026, 1.58, SCNVector3(-0.27, 0.004, 0), lidMat, chamfer: 0.02)
        pivot.addChildNode(lid)
        let lip = box(0.10, 0.030, 1.50, SCNVector3(-0.60, 0.004, 0),
                      paintMaterial(metal: 0.5, rough: 0.3, doubleSided: true), chamfer: 0.015)
        pivot.addChildNode(lip)
        carRoot.addChildNode(pivot)
        tailgatePivot = pivot
    }

    private func addBadging() {
        // 尾门「PASSAT」镀铬字标
        let chromeMat = material(chrome, metal: 0.98, rough: 0.14)
        let text = SCNText(string: "P A S S A T", extrusionDepth: 0.005)
        text.font = UIFont(name: "HelveticaNeue-Medium", size: 0.030) ?? UIFont.systemFont(ofSize: 0.030)
        text.flatness = 0.12
        text.materials = [chromeMat]

        let holder = SCNNode()
        let textNode = SCNNode(geometry: text)
        let (minBound, maxBound) = text.boundingBox
        textNode.position = SCNVector3(-(minBound.x + maxBound.x) / 2,
                                       -(minBound.y + maxBound.y) / 2, 0)
        holder.addChildNode(textNode)
        holder.eulerAngles = SCNVector3(0, -Float.pi / 2, 0)
        holder.position = SCNVector3(-2.470, 0.845, 0)
        carRoot.addChildNode(holder)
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
