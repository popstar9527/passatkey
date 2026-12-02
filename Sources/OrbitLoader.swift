import Foundation
import SceneKit
import UIKit

/// 读 ID-Control 那台带关节的 Passat B8 资产（本地烘焙成 bin + json + png）。
///
/// 关键设计：**只缓存几何数据，不缓存节点树**。
/// SceneKit 里一个 SCNNode 只能有一个父节点，SwiftUI 重建视图时若把同一棵树再挂一次，
/// 节点会被从旧场景里摘走甚至崩掉；所以这里缓存的是不可变的 SCNGeometry / SCNMaterial，
/// 每次要显示就 `makeTree()` 现场造一棵新节点树、把几何挂上去。几何是可复用的，重建几乎零成本。
struct OrbitAsset {
    struct NodeSpec {
        let name: String
        let t: [Float]
        let r: [Float]
        let s: [Float]
        let childs: [Int]
        let mesh: Int
    }

    let specs: [NodeSpec]
    /// 下标与 specs 对齐：这个节点自己带的那些几何
    let geoms: [[SCNGeometry]]
    let joints: [String: Int]
    let size: SCNVector3
    let paint: [SCNMaterial]
    let pointCount: Int

    /// 每次调用都造一棵全新的节点树，几何与材质共享。
    func makeTree() -> (root: SCNNode, joints: [String: SCNNode], paint: [SCNMaterial]) {
        var nodes: [SCNNode] = specs.map { spec in
            let node = SCNNode()
            if !spec.name.isEmpty { node.name = spec.name }
            node.position = SCNVector3(spec.t[0], spec.t[1], spec.t[2])
            node.orientation = SCNQuaternion(spec.r[0], spec.r[1], spec.r[2], spec.r[3])
            node.scale = SCNVector3(spec.s[0], spec.s[1], spec.s[2])
            return node
        }

        for (i, list) in geoms.enumerated() where !list.isEmpty {
            for geo in list {
                nodes[i].addChildNode(SCNNode(geometry: geo))
            }
        }

        for (i, spec) in specs.enumerated() {
            for c in spec.childs where c >= 0 && c < nodes.count && c != i {
                nodes[i].addChildNode(nodes[c])
            }
        }

        // usdz 导出的 roots 里有重复层级，这里只挂真正没有父节点的那些
        var hasParent = Set<Int>()
        for spec in specs { for c in spec.childs { hasParent.insert(c) } }

        let root = SCNNode()
        for i in specs.indices where !hasParent.contains(i) {
            root.addChildNode(nodes[i])
        }

        var jointNodes: [String: SCNNode] = [:]
        for (k, v) in joints where v >= 0 && v < nodes.count {
            jointNodes[k] = nodes[v]
        }
        return (root, jointNodes, paint)
    }
}

enum OrbitLoader {

    private static var cached: OrbitAsset?

    /// 把构建进度写进 UserDefaults。真机上要是崩了，下次启动读这个 key 就知道停在哪一步。
    static func mark(_ stage: String) {
        UserDefaults.standard.set(stage, forKey: "svw.passatkey.orbitStage")
        UserDefaults.standard.synchronize()
    }

    static func load() -> OrbitAsset? {
        if let cached { return cached }
        mark("读文件")

        guard let jsonURL = Bundle.main.url(forResource: "PassatB8Orbit", withExtension: "json",
                                            subdirectory: "OrbitAssets"),
              let binURL = Bundle.main.url(forResource: "PassatB8Orbit", withExtension: "bin",
                                           subdirectory: "OrbitAssets"),
              let jsonData = try? Data(contentsOf: jsonURL),
              let binData = try? Data(contentsOf: binURL),
              let file = try? JSONDecoder().decode(JsonFile.self, from: jsonData) else {
            mark("资产读不出来")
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
        materials.reserveCapacity(file.materials.count)
        for m in file.materials {
            let mat = SCNMaterial()
            mat.name = m.name
            mat.lightingModel = .physicallyBased
            // 关掉双面：玻璃和内饰的背面本来就看不到，开着等于每个面渲染两遍
            mat.isDoubleSided = false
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
                mat.writesToDepthBuffer = false
                mat.readsFromDepthBuffer = true
                mat.transparency = 0.72
            case "MASK":
                mat.blendMode = .alpha
                mat.transparencyMode = .aOne
                mat.writesToDepthBuffer = true
            default:
                mat.blendMode = .replace
            }
            materials.append(mat)
        }
        mark("材质完成")

        var geoms: [[SCNGeometry]] = Array(repeating: [], count: file.nodes.count)
        var built = 0
        for (i, spec) in file.nodes.enumerated() where spec.mesh >= 0 {
            guard let range = file.primOffsets[String(spec.mesh)], range.count == 2 else { continue }
            for p in file.prims[range[0]..<range[1]] {
                let posEnd = p.pos + p.nv * 12
                let nrmEnd = p.nrm + p.nv * 12
                let uvEnd = p.uv + p.nv * 8
                let idxEnd = p.idx + p.ic * 4
                guard p.nv > 0, p.pos >= 0, p.nrm >= 0, p.uv >= 0, p.idx >= 0,
                      posEnd <= binData.count, nrmEnd <= binData.count,
                      uvEnd <= binData.count, idxEnd <= binData.count,
                      p.ic >= 3, p.ic % 3 == 0 else { continue }

                let posData = binData.subdata(in: p.pos..<posEnd)
                let nrmData = binData.subdata(in: p.nrm..<nrmEnd)
                let uvData = binData.subdata(in: p.uv..<uvEnd)
                let indexData = binData.subdata(in: p.idx..<idxEnd)

                let posSource = SCNGeometrySource(data: posData, semantic: .vertex,
                                                  vectorCount: p.nv, usesFloatComponents: true,
                                                  componentsPerVector: 3, bytesPerComponent: 4,
                                                  dataOffset: 0, dataStride: 12)
                let nrmSource = SCNGeometrySource(data: nrmData, semantic: .normal,
                                                  vectorCount: p.nv, usesFloatComponents: true,
                                                  componentsPerVector: 3, bytesPerComponent: 4,
                                                  dataOffset: 0, dataStride: 12)
                let uvSource = SCNGeometrySource(data: uvData, semantic: .texcoord,
                                                 vectorCount: p.nv, usesFloatComponents: true,
                                                 componentsPerVector: 2, bytesPerComponent: 4,
                                                 dataOffset: 0, dataStride: 8)
                let element = SCNGeometryElement(data: indexData, primitiveType: .triangles,
                                                 primitiveCount: p.ic / 3, bytesPerIndex: 4)
                let geo = SCNGeometry(sources: [posSource, nrmSource, uvSource], elements: [element])
                if !materials.isEmpty {
                    geo.materials = [materials[min(max(p.mat, 0), materials.count - 1)]]
                }
                geoms[i].append(geo)
                built += 1
            }
        }
        mark("网格完成 \(built)")

        let nodeSpecs = file.nodes.map {
            OrbitAsset.NodeSpec(name: $0.name, t: $0.t, r: $0.r, s: $0.s, childs: $0.children, mesh: $0.mesh)
        }

        let box = file.bbox
        let size = SCNVector3(box.max[0] - box.min[0], box.max[1] - box.min[1], box.max[2] - box.min[2])
        let paint = materials.filter { $0.name?.lowercased().contains("carpaint") ?? false }

        let asset = OrbitAsset(specs: nodeSpecs, geoms: geoms, joints: file.joints,
                               size: size, paint: paint, pointCount: built)
        cached = asset
        mark("完成 \(built) 块")
        return asset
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
}
