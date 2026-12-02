import Foundation
import SceneKit
import UIKit

/// 读 ID-Control 那台带关节的 Passat B8 资产（本地烘焙成 bin + json + png）。
/// 节点层级原样保留，所以四个车门、引擎盖、尾门能各自绕铰链转动。
enum OrbitLoader {

    struct Asset {
        let root: SCNNode
        let joints: [String: SCNNode]
        let size: SCNVector3
        let paint: [SCNMaterial]
    }

    struct JsonFile: Codable {
        struct Node: Codable {
            let name: String
            let t: [Float]
            let r: [Float]
            let s: [Float]
            let mesh: Int
            let children: [Int]
            let parent: Int
        }
        struct Prim: Codable {
            let pos: Int
            let nv: Int
            let nrm: Int
            let uv: Int
            let idx: Int
            let ic: Int
            let mat: Int
        }
        struct Mat: Codable {
            let name: String
            let base: [Float]
            let baseTex: String?
            let metal: Float
            let rough: Float
            let metalRoughTex: String?
            let normalTex: String?
            let emissive: [Float]
            let emissiveTex: String?
            let alpha: String
            let cut: Float
            let double: Bool
            let clearcoat: Bool
        }
        struct Box: Codable { let min: [Float]; let max: [Float] }

        let nodes: [Node]
        let roots: [Int]
        let prims: [Prim]
        let primOffsets: [String: [Int]]
        let materials: [Mat]
        let joints: [String: Int]
        let bbox: Box
    }

    private static var cached: Asset?

    /// 把构建进度写进 UserDefaults。真机上要是崩了，下次启动读这个 key
    /// 就知道停在哪一步，不用连电脑取崩溃日志。
    private static func mark(_ stage: String) {
        UserDefaults.standard.set(stage, forKey: "svw.passatkey.orbitStage")
        UserDefaults.standard.synchronize()
    }

    static func load() -> Asset? {
        if let cached { return cached }
        mark("读文件")
        guard let jsonURL = Bundle.main.url(forResource: "PassatB8Orbit", withExtension: "json",
                                            subdirectory: "OrbitAssets"),
              let binURL = Bundle.main.url(forResource: "PassatB8Orbit", withExtension: "bin",
                                           subdirectory: "OrbitAssets"),
              let jsonData = try? Data(contentsOf: jsonURL),
              let binData = try? Data(contentsOf: binURL, options: .mappedIfSafe),
              let file = try? JSONDecoder().decode(JsonFile.self, from: jsonData) else {
            return nil
        }
        mark("解析完成")

        var textureCache: [String: UIImage] = [:]
        func texture(_ name: String?) -> UIImage? {
            guard let name else { return nil }
            if let hit = textureCache[name] { return hit }
            let base = (name as NSString).deletingPathExtension
            let ext = (name as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: base, withExtension: ext,
                                            subdirectory: "OrbitAssets/tex"),
                  let img = UIImage(contentsOfFile: url.path) else { return nil }
            textureCache[name] = img
            return img
        }

        var materials: [SCNMaterial] = []
        for m in file.materials {
            let mat = SCNMaterial()
            mat.name = m.name
            mat.lightingModel = .physicallyBased
            mat.isDoubleSided = m.double
            if let img = texture(m.baseTex) {
                mat.diffuse.contents = img
                mat.diffuse.wrapS = .repeat
                mat.diffuse.wrapT = .repeat
            } else {
                mat.diffuse.contents = UIColor(red: CGFloat(m.base[0]), green: CGFloat(m.base[1]),
                                               blue: CGFloat(m.base[2]),
                                               alpha: CGFloat(m.base.count > 3 ? m.base[3] : 1))
            }
            if let img = texture(m.metalRoughTex) {
                mat.metalness.contents = img
                mat.roughness.contents = img
            } else {
                mat.metalness.contents = m.metal
                mat.roughness.contents = m.rough
            }
            if let img = texture(m.normalTex) { mat.normal.contents = img }
            if let img = texture(m.emissiveTex) {
                mat.emission.contents = img
            } else if m.emissive.max() ?? 0 > 0 {
                mat.emission.contents = UIColor(red: CGFloat(m.emissive[0]), green: CGFloat(m.emissive[1]),
                                                blue: CGFloat(m.emissive[2]), alpha: 1)
            }
            switch m.alpha {
            case "BLEND":
                mat.blendMode = .alpha
                mat.transparencyMode = .dualLayer
            case "MASK":
                mat.blendMode = .alpha
                mat.transparencyMode = .aOne
                mat.transparency = 1
            default:
                mat.blendMode = .replace
            }
            if m.clearcoat { mat.clearCoat.contents = 1.0 }
            materials.append(mat)
        }
        mark("材质完成")

        var nodes: [SCNNode] = file.nodes.map { spec in
            let node = SCNNode()
            if !spec.name.isEmpty { node.name = spec.name }
            node.position = SCNVector3(spec.t[0], spec.t[1], spec.t[2])
            node.orientation = SCNQuaternion(spec.r[0], spec.r[1], spec.r[2], spec.r[3])
            node.scale = SCNVector3(spec.s[0], spec.s[1], spec.s[2])
            return node
        }

        // 网格：每个 primitive 一个子节点，直接吃 bin 里的偏移，不再拷贝
        for (i, spec) in file.nodes.enumerated() where spec.mesh >= 0 {
            guard let range = file.primOffsets[String(spec.mesh)], range.count == 2 else { continue }
            for p in file.prims[range[0]..<range[1]] {
                let posSource = SCNGeometrySource(data: binData, semantic: .vertex,
                                                  vectorCount: p.nv, usesFloatComponents: true,
                                                  componentsPerVector: 3, bytesPerComponent: 4,
                                                  dataOffset: p.pos, dataStride: 12)
                let nrmSource = SCNGeometrySource(data: binData, semantic: .normal,
                                                  vectorCount: p.nv, usesFloatComponents: true,
                                                  componentsPerVector: 3, bytesPerComponent: 4,
                                                  dataOffset: p.nrm, dataStride: 12)
                let uvSource = SCNGeometrySource(data: binData, semantic: .texcoord,
                                                 vectorCount: p.nv, usesFloatComponents: true,
                                                 componentsPerVector: 2, bytesPerComponent: 4,
                                                 dataOffset: p.uv, dataStride: 8)
                let indexData = binData.subdata(in: p.idx..<p.idx + p.ic * 4)
                let element = SCNGeometryElement(data: indexData, primitiveType: .triangles,
                                                 primitiveCount: p.ic / 3, bytesPerIndex: 4)
                let geo = SCNGeometry(sources: [posSource, nrmSource, uvSource], elements: [element])
                geo.materials = [materials[min(p.mat, materials.count - 1)]]
                let child = SCNNode(geometry: geo)
                nodes[i].addChildNode(child)
            }
        }
        mark("网格完成")

        let root = SCNNode()
        for (i, spec) in file.nodes.enumerated() {
            for c in spec.children { nodes[i].addChildNode(nodes[c]) }
        }
        for r in file.roots { root.addChildNode(nodes[r]) }

        var joints: [String: SCNNode] = [:]
        for (k, v) in file.joints where v < nodes.count {
            joints[k] = nodes[v]
        }

        let box = file.bbox
        let size = SCNVector3(box.max[0] - box.min[0], box.max[1] - box.min[1], box.max[2] - box.min[2])
        let paint = materials.filter { $0.name?.lowercased().contains("carpaint") ?? false }
        let asset = Asset(root: root, joints: joints, size: size, paint: paint)
        cached = asset
        mark("完成")
        return asset
    }
}
