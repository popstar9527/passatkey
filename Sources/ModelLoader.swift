import Foundation
import SceneKit
import UIKit
import simd

/// 运行时把用户上传的模型文件读成 SCNNode。
/// `.glb / .gltf` 走自带的 glTF 解析（SceneKit 不认 glb）；`.usdz / .obj / .dae / .scn` 交给 SCNScene。
enum ModelLoader {
    struct Result {
        let node: SCNNode
        let size: SIMD3<Float>
        let note: String
    }

    static func load(url: URL) -> Result? {
        let ext = url.pathExtension.lowercased()
        if ext == "glb" || ext == "gltf" {
            if let node = GLBBuilder.build(url: url), let box = bounds(node) {
                return Result(node: node, size: box, note: "GLB")
            }
        }
        if let scene = try? SCNScene(url: url, options: nil) {
            let container = SCNNode()
            for child in scene.rootNode.childNodes {
                child.removeFromParentNode()
                container.addChildNode(child)
            }
            if let box = bounds(container) {
                return Result(node: container, size: box, note: ext.uppercased())
            }
        }
        return nil
    }

    /// 返回节点树在自身坐标系里的尺寸（长、宽、高）
    static func bounds(_ node: SCNNode) -> SIMD3<Float>? {
        guard let (mn, mx) = extents(node) else { return nil }
        let size = mx - mn
        guard size.x > 0.001, size.y > 0.001, size.z > 0.001 else { return nil }
        return size
    }

    /// 返回节点树在自身坐标系里的最小 / 最大角点
    static func extents(_ node: SCNNode) -> (SIMD3<Float>, SIMD3<Float>)? {
        let inverseRoot = simd_inverse(node.simdWorldTransform)
        var mn = SIMD3<Float>(repeating: Float.greatestFiniteMagnitude)
        var mx = SIMD3<Float>(repeating: -Float.greatestFiniteMagnitude)
        var found = false
        node.enumerateChildNodes { child, _ in
            guard child.geometry != nil else { return }
            let (bmin, bmax) = child.boundingBox
            for i in 0..<8 {
                let corner = SIMD4<Float>(i & 1 == 0 ? bmin.x : bmax.x,
                                          i & 2 == 0 ? bmin.y : bmax.y,
                                          i & 4 == 0 ? bmin.z : bmax.z, 1)
                let world = child.simdWorldTransform * corner
                let local = inverseRoot * world
                mn = simd_min(mn, SIMD3<Float>(local.x, local.y, local.z))
                mx = simd_max(mx, SIMD3<Float>(local.x, local.y, local.z))
                found = true
            }
        }
        guard found else { return nil }
        return (mn, mx)
    }
}

// MARK: - GLB / glTF

enum GLBBuilder {
    private struct BufferView {
        let buffer: Int
        let offset: Int
        let length: Int
        let stride: Int
    }

    private struct Accessor {
        let view: Int
        let byteOffset: Int
        let componentType: Int
        let count: Int
        let comps: Int
        let normalized: Bool
    }

    private struct Bucket {
        var pos: [Float] = []
        var nrm: [Float] = []
        var uv: [Float] = []
        var idx: [UInt32] = []
        var vertexCount: Int = 0
    }

    static func build(url: URL) -> SCNNode? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let bytes = [UInt8](data)
        guard bytes.count > 12, u32(bytes, 0) == 0x46546C67 else { return nil }

        var jsonChunk: [UInt8] = []
        var binChunk: [UInt8] = []
        let total = min(Int(u32(bytes, 8)), bytes.count)
        var offset = 12
        while offset + 8 <= total {
            let length = Int(u32(bytes, offset))
            let type = u32(bytes, offset + 4)
            let start = offset + 8
            guard length >= 0, start + length <= total else { break }
            let chunk = Array(bytes[start..<(start + length)])
            if type == 0x4E4F534A { jsonChunk = chunk }
            if type == 0x004E4942 { binChunk = chunk }
            offset = start + length
        }
        guard !jsonChunk.isEmpty else { return nil }
        guard let root = (try? JSONSerialization.jsonObject(with: Data(jsonChunk))) as? [String: Any] else { return nil }

        let buffersJSON = root["buffers"] as? [[String: Any]] ?? []
        var buffers: [[UInt8]] = []
        for buffer in buffersJSON {
            if let uri = buffer["uri"] as? String, uri.hasPrefix("data:"), let comma = uri.firstIndex(of: ",") {
                let base64 = String(uri[uri.index(after: comma)...])
                if let decoded = Data(base64Encoded: base64) { buffers.append([UInt8](decoded)) }
                else { buffers.append([]) }
            } else if let uri = buffer["uri"] as? String, !uri.hasPrefix("data:"),
                      let external = try? Data(contentsOf: url.deletingLastPathComponent().appendingPathComponent(uri)) {
                buffers.append([UInt8](external))
            } else {
                buffers.append(binChunk)
            }
        }
        if buffers.isEmpty { buffers = [binChunk] }

        let viewsJSON = root["bufferViews"] as? [[String: Any]] ?? []
        var views: [BufferView] = []
        for v in viewsJSON {
            views.append(BufferView(buffer: (v["buffer"] as? NSNumber)?.intValue ?? 0,
                                    offset: (v["byteOffset"] as? NSNumber)?.intValue ?? 0,
                                    length: (v["byteLength"] as? NSNumber)?.intValue ?? 0,
                                    stride: (v["byteStride"] as? NSNumber)?.intValue ?? 0))
        }

        let accJSON = root["accessors"] as? [[String: Any]] ?? []
        var accessors: [Accessor] = []
        for a in accJSON {
            let type = a["type"] as? String ?? "SCALAR"
            let comps: Int
            switch type {
            case "VEC2": comps = 2
            case "VEC3": comps = 3
            case "VEC4": comps = 4
            case "MAT4": comps = 16
            case "MAT3": comps = 9
            default: comps = 1
            }
            accessors.append(Accessor(view: (a["bufferView"] as? NSNumber)?.intValue ?? -1,
                                      byteOffset: (a["byteOffset"] as? NSNumber)?.intValue ?? 0,
                                      componentType: (a["componentType"] as? NSNumber)?.intValue ?? 5126,
                                      count: (a["count"] as? NSNumber)?.intValue ?? 0,
                                      comps: comps,
                                      normalized: (a["normalized"] as? Bool) ?? false))
        }

        func componentSize(_ type: Int) -> Int {
            switch type {
            case 5120, 5121: return 1
            case 5122, 5123: return 2
            default: return 4
            }
        }

        func readComponent(_ buffer: [UInt8], _ at: Int, _ type: Int, _ normalized: Bool) -> Float {
            let need = type == 5126 ? 4 : ((type == 5123 || type == 5122) ? 2 : 1)
            guard at >= 0, at + need <= buffer.count else { return 0 }
            switch type {
            case 5126:
                return Float(bitPattern: UInt32(buffer[at]) | (UInt32(buffer[at + 1]) << 8)
                             | (UInt32(buffer[at + 2]) << 16) | (UInt32(buffer[at + 3]) << 24))
            case 5123:
                let raw = UInt16(buffer[at]) | (UInt16(buffer[at + 1]) << 8)
                return normalized ? Float(raw) / 65535.0 : Float(raw)
            case 5121:
                return normalized ? Float(buffer[at]) / 255.0 : Float(buffer[at])
            case 5122:
                let raw = Int16(bitPattern: UInt16(buffer[at]) | (UInt16(buffer[at + 1]) << 8))
                return normalized ? Float(max(raw, 0)) / 32767.0 : Float(raw)
            default:
                return 0
            }
        }

        func readAccessor(_ index: Int) -> [Float]? {
            guard index >= 0, index < accessors.count else { return nil }
            let acc = accessors[index]
            guard acc.view >= 0, acc.view < views.count else { return nil }
            let view = views[acc.view]
            let bufIndex = max(0, min(view.buffer, buffers.count - 1))
            let buf = buffers[bufIndex]
            let size = componentSize(acc.componentType)
            let stride = view.stride > 0 ? view.stride : size * acc.comps
            let start = view.offset + acc.byteOffset
            var out = [Float](repeating: 0, count: acc.count * acc.comps)
            for i in 0..<acc.count {
                let base = start + i * stride
                for c in 0..<acc.comps {
                    out[i * acc.comps + c] = readComponent(buf, base + c * size, acc.componentType, acc.normalized)
                }
            }
            return out
        }

        func readIndices(_ index: Int) -> ([UInt32], Int)? {
            guard index >= 0, index < accessors.count else { return nil }
            let acc = accessors[index]
            guard acc.view >= 0, acc.view < views.count else { return nil }
            let view = views[acc.view]
            let buf = buffers[max(0, min(view.buffer, buffers.count - 1))]
            let size = componentSize(acc.componentType)
            let stride = view.stride > 0 ? view.stride : size
            let start = view.offset + acc.byteOffset
            var out = [UInt32](repeating: 0, count: acc.count)
            for i in 0..<acc.count {
                let at = start + i * stride
                guard at + size <= buf.count else { break }
                switch acc.componentType {
                case 5125:
                    out[i] = UInt32(buf[at]) | (UInt32(buf[at + 1]) << 8) | (UInt32(buf[at + 2]) << 16) | (UInt32(buf[at + 3]) << 24)
                case 5123:
                    out[i] = UInt32(buf[at]) | (UInt32(buf[at + 1]) << 8)
                case 5121:
                    out[i] = UInt32(buf[at])
                default:
                    out[i] = 0
                }
            }
            return (out, acc.count)
        }

        let meshesJSON = root["meshes"] as? [[String: Any]] ?? []
        let nodesJSON = root["nodes"] as? [[String: Any]] ?? []
        let materialsJSON = root["materials"] as? [[String: Any]] ?? []
        let texturesJSON = root["textures"] as? [[String: Any]] ?? []
        let imagesJSON = root["images"] as? [[String: Any]] ?? []

        // 贴图
        var imageCache: [Int: UIImage] = [:]
        func image(for textureIndex: Int) -> UIImage? {
            guard textureIndex >= 0, textureIndex < texturesJSON.count else { return nil }
            guard let source = (texturesJSON[textureIndex]["source"] as? NSNumber)?.intValue,
                   source >= 0, source < imagesJSON.count else { return nil }
            if let cached = imageCache[source] { return cached }
            let img = imagesJSON[source]
            guard let viewIndex = (img["bufferView"] as? NSNumber)?.intValue,
                  viewIndex >= 0, viewIndex < views.count else { return nil }
            let view = views[viewIndex]
            let buf = buffers[max(0, min(view.buffer, buffers.count - 1))]
            let start = view.offset
            let end = min(start + view.length, buf.count)
            guard start >= 0, end > start else { return nil }
            guard let ui = UIImage(data: Data(buf[start..<end])) else { return nil }
            imageCache[source] = ui
            return ui
        }

        var materialCache: [Int: SCNMaterial] = [:]
        func material(_ index: Int) -> SCNMaterial {
            if let cached = materialCache[index] { return cached }
            let mat = SCNMaterial()
            mat.lightingModel = .physicallyBased
            var tex: UIImage?
            var baseColor = UIColor(white: 0.8, alpha: 1)
            var metal: CGFloat = 0
            var rough: CGFloat = 0.6
            var emission = UIColor.black
            var blend = false
            var doubleSided = false
            if index >= 0, index < materialsJSON.count {
                let m = materialsJSON[index]
                let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
                if let f = pbr["baseColorFactor"] as? [NSNumber], f.count >= 3 {
                    baseColor = UIColor(red: CGFloat(f[0].floatValue), green: CGFloat(f[1].floatValue),
                                        blue: CGFloat(f[2].floatValue), alpha: CGFloat(f.count > 3 ? f[3].floatValue : 1))
                }
                if let t = pbr["baseColorTexture"] as? [String: Any],
                   let i = (t["index"] as? NSNumber)?.intValue {
                    tex = image(for: i)
                }
                metal = CGFloat((pbr["metallicFactor"] as? NSNumber)?.floatValue ?? 1.0)
                rough = CGFloat((pbr["roughnessFactor"] as? NSNumber)?.floatValue ?? 1.0)
                if let e = m["emissiveFactor"] as? [NSNumber], e.count >= 3 {
                    emission = UIColor(red: CGFloat(e[0].floatValue), green: CGFloat(e[1].floatValue),
                                       blue: CGFloat(e[2].floatValue), alpha: 1)
                }
                blend = (m["alphaMode"] as? String) == "BLEND" || (m["alphaMode"] as? String) == "MASK"
                doubleSided = (m["doubleSided"] as? Bool) ?? false
            }
            mat.diffuse.contents = tex ?? baseColor
            mat.metalness.contents = min(1.0, max(0.0, metal))
            mat.roughness.contents = min(1.0, max(0.06, rough))
            mat.isDoubleSided = doubleSided
            if emission != UIColor.black {
                mat.emission.contents = emission
                mat.emission.intensity = 0.5
            }
            if blend {
                mat.transparencyMode = .aOne
                mat.blendMode = .alpha
                mat.isDoubleSided = true
                mat.writesToDepthBuffer = false
            }
            materialCache[index] = mat
            return mat
        }

        func nodeMatrix(_ node: [String: Any]) -> simd_float4x4 {
            if let arr = node["matrix"] as? [NSNumber], arr.count == 16 {
                let f = arr.map { $0.floatValue }
                return simd_float4x4(columns: (SIMD4<Float>(f[0], f[1], f[2], f[3]),
                                               SIMD4<Float>(f[4], f[5], f[6], f[7]),
                                               SIMD4<Float>(f[8], f[9], f[10], f[11]),
                                               SIMD4<Float>(f[12], f[13], f[14], f[15])))
            }
            let t = (node["translation"] as? [NSNumber])?.map { $0.floatValue } ?? [0, 0, 0]
            let s = (node["scale"] as? [NSNumber])?.map { $0.floatValue } ?? [1, 1, 1]
            let q = (node["rotation"] as? [NSNumber])?.map { $0.floatValue } ?? [0, 0, 0, 1]
            var x = q[0], y = q[1], z = q[2], w = q[3]
            let len = sqrt(x * x + y * y + z * z + w * w)
            if len > 0 { x /= len; y /= len; z /= len; w /= len } else { x = 0; y = 0; z = 0; w = 1 }
            let xx = x * x, yy = y * y, zz = z * z
            let xy = x * y, xz = x * z, yz = y * z, xw = x * w, yw = y * w, zw = z * w
            var m = simd_float4x4(columns: (
                SIMD4<Float>(1 - 2 * (yy + zz), 2 * (xy + zw), 2 * (xz - yw), 0),
                SIMD4<Float>(2 * (xy - zw), 1 - 2 * (xx + zz), 2 * (yz + xw), 0),
                SIMD4<Float>(2 * (xz + yw), 2 * (yz - xw), 1 - 2 * (xx + yy), 0),
                SIMD4<Float>(0, 0, 0, 1)))
            m.columns.0 = m.columns.0 * s[0]
            m.columns.1 = m.columns.1 * s[1]
            m.columns.2 = m.columns.2 * s[2]
            m.columns.3 = SIMD4<Float>(t[0], t[1], t[2], 1)
            return m
        }

        var buckets: [Int: Bucket] = [:]

        func addMesh(_ meshIndex: Int, _ transform: simd_float4x4) {
            guard meshIndex >= 0, meshIndex < meshesJSON.count else { return }
            let mesh = meshesJSON[meshIndex]
            let prims = mesh["primitives"] as? [[String: Any]] ?? []
            let normalMatrix = simd_float3x3(columns: (
                SIMD3<Float>(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
                SIMD3<Float>(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
                SIMD3<Float>(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)))

            for prim in prims {
                guard let attrs = prim["attributes"] as? [String: NSNumber],
                      let posIdx = attrs["POSITION"]?.intValue,
                      let positions = readAccessor(posIdx) else { continue }
                let count = positions.count / 3
                guard count > 0 else { continue }
                let normals = attrs["NORMAL"].flatMap { readAccessor($0.intValue) }
                let uvs = attrs["TEXCOORD_0"].flatMap { readAccessor($0.intValue) }
                let indices: [UInt32]
                if let idx = (prim["indices"] as? NSNumber)?.intValue, let pair = readIndices(idx) {
                    indices = pair.0
                } else {
                    indices = (0..<UInt32(count)).map { $0 }
                }
                let matIndex = (prim["material"] as? NSNumber)?.intValue ?? -1
                var bucket = buckets[matIndex] ?? Bucket()
                let base = UInt32(bucket.vertexCount)
                bucket.pos.reserveCapacity(bucket.pos.count + count * 3)
                bucket.nrm.reserveCapacity(bucket.nrm.count + count * 3)
                bucket.uv.reserveCapacity(bucket.uv.count + count * 2)
                bucket.idx.reserveCapacity(bucket.idx.count + indices.count)
                for i in 0..<count {
                    let p = SIMD4<Float>(positions[i * 3], positions[i * 3 + 1], positions[i * 3 + 2], 1)
                    let w = transform * p
                    bucket.pos.append(w.x); bucket.pos.append(w.y); bucket.pos.append(w.z)
                    if let n = normals, n.count >= (i + 1) * 3 {
                        var v = normalMatrix * SIMD3<Float>(n[i * 3], n[i * 3 + 1], n[i * 3 + 2])
                        let l = simd_length(v)
                        if l > 0 { v /= l }
                        bucket.nrm.append(v.x); bucket.nrm.append(v.y); bucket.nrm.append(v.z)
                    } else {
                        bucket.nrm.append(0); bucket.nrm.append(1); bucket.nrm.append(0)
                    }
                    if let t = uvs, t.count >= (i + 1) * 2 {
                        bucket.uv.append(t[i * 2]); bucket.uv.append(t[i * 2 + 1])
                    } else {
                        bucket.uv.append(0); bucket.uv.append(0)
                    }
                }
                for index in indices { bucket.idx.append(index + base) }
                bucket.vertexCount += count
                buckets[matIndex] = bucket
            }
        }

        let sceneJSON = root["scenes"] as? [[String: Any]] ?? []
        let roots: [Int] = {
            if let first = sceneJSON.first, let list = first["nodes"] as? [NSNumber] {
                return list.map { $0.intValue }
            }
            var isChild = Set<Int>()
            for n in nodesJSON {
                if let children = n["children"] as? [NSNumber] {
                    for c in children { isChild.insert(c.intValue) }
                }
            }
            return (0..<nodesJSON.count).filter { !isChild.contains($0) }
        }()

        func walk(_ index: Int, _ parent: simd_float4x4, _ depth: Int) {
            guard depth < 32, index >= 0, index < nodesJSON.count else { return }
            let n = nodesJSON[index]
            let m = parent * nodeMatrix(n)
            if let mesh = (n["mesh"] as? NSNumber)?.intValue { addMesh(mesh, m) }
            if let children = n["children"] as? [NSNumber] {
                for c in children { walk(c.intValue, m, depth + 1) }
            }
        }
        for r in roots { walk(r, matrix_identity_float4x4, 0) }
        guard !buckets.isEmpty else { return nil }

        let container = SCNNode()
        for (matIndex, bucket) in buckets {
            guard bucket.vertexCount > 0, bucket.idx.count >= 3 else { continue }
            let posData = bucket.pos.withUnsafeBufferPointer { Data(buffer: $0) }
            let nrmData = bucket.nrm.withUnsafeBufferPointer { Data(buffer: $0) }
            let uvData = bucket.uv.withUnsafeBufferPointer { Data(buffer: $0) }
            let idxData = bucket.idx.withUnsafeBufferPointer { Data(buffer: $0) }

            let srcPos = SCNGeometrySource(data: posData, semantic: .vertex,
                                           vectorCount: bucket.vertexCount, usesFloatComponents: true,
                                           componentsPerVector: 3, bytesPerComponent: 4,
                                           dataOffset: 0, dataStride: 12)
            let srcNrm = SCNGeometrySource(data: nrmData, semantic: .normal,
                                           vectorCount: bucket.vertexCount, usesFloatComponents: true,
                                           componentsPerVector: 3, bytesPerComponent: 4,
                                           dataOffset: 0, dataStride: 12)
            let srcUV = SCNGeometrySource(data: uvData, semantic: .texcoord,
                                          vectorCount: bucket.vertexCount, usesFloatComponents: true,
                                          componentsPerVector: 2, bytesPerComponent: 4,
                                          dataOffset: 0, dataStride: 8)
            let element = SCNGeometryElement(data: idxData, primitiveType: .triangles,
                                             primitiveCount: bucket.idx.count / 3, bytesPerIndex: 4)
            let geo = SCNGeometry(sources: [srcPos, srcNrm, srcUV], elements: [element])
            let mat = material(matIndex)
            geo.materials = [mat]
            let node = SCNNode(geometry: geo)
            if mat.writesToDepthBuffer == false { node.renderingOrder = 40 }
            container.addChildNode(node)
        }
        return container
    }

    private static func u32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 3 < bytes.count else { return 0 }
        return UInt32(bytes[offset]) | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16) | (UInt32(bytes[offset + 3]) << 24)
    }
}
