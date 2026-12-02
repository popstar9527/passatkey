import Foundation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 模型条目

enum ModelKind: String, Codable {
    case builtin
    case glb
    case scene

    static func from(url: URL) -> ModelKind {
        switch url.pathExtension.lowercased() {
        case "glb", "gltf": return .glb
        default: return .scene
        }
    }

    var label: String {
        switch self {
        case .builtin: return "内置网格"
        case .glb: return "GLB"
        case .scene: return "USDZ / OBJ"
        }
    }
}

struct CarModelEntry: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var file: String?
    var kind: ModelKind = .builtin
    var bytes: Int = 0
    var added = Date()

    var isBuiltin: Bool { file == nil }

    var sizeText: String {
        guard bytes > 0 else { return "随 App 打包" }
        if bytes > 1024 * 1024 { return String(format: "%.1f MB", Double(bytes) / 1024 / 1024) }
        return "\(bytes / 1024) KB"
    }
}

// MARK: - 背景

enum BackdropMode: String, CaseIterable, Identifiable, Codable {
    case card
    case graphite
    case midnight
    case garage
    case studio

    var id: String { rawValue }

    var title: String {
        switch self {
        case .card: return "卡片渐变"
        case .graphite: return "石墨展厅"
        case .midnight: return "深蓝夜场"
        case .garage: return "水泥车库"
        case .studio: return "白色影棚"
        }
    }

    var symbol: String {
        switch self {
        case .card: return "rectangle.on.rectangle"
        case .graphite: return "circle.lefthalf.filled"
        case .midnight: return "moon.stars.fill"
        case .garage: return "square.grid.3x3.fill"
        case .studio: return "sun.max.fill"
        }
    }

    /// 渐变环境用两段颜色（上 → 下）
    var gradient: (UIColor, UIColor)? {
        switch self {
        case .card:
            return (UIColor(red: 0.118, green: 0.128, blue: 0.145, alpha: 1),
                    UIColor(red: 0.038, green: 0.041, blue: 0.048, alpha: 1))
        case .graphite:
            return (UIColor(red: 0.13, green: 0.14, blue: 0.16, alpha: 1),
                    UIColor(red: 0.015, green: 0.017, blue: 0.020, alpha: 1))
        case .midnight:
            return (UIColor(red: 0.06, green: 0.11, blue: 0.22, alpha: 1),
                    UIColor(red: 0.008, green: 0.012, blue: 0.026, alpha: 1))
        case .garage:
            return (UIColor(red: 0.26, green: 0.27, blue: 0.28, alpha: 1),
                    UIColor(red: 0.11, green: 0.115, blue: 0.12, alpha: 1))
        case .studio:
            return (UIColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 1),
                    UIColor(red: 0.66, green: 0.68, blue: 0.72, alpha: 1))
        }
    }

    var floorColor: UIColor {
        switch self {
        case .card: return UIColor(white: 0.045, alpha: 1)
        case .graphite: return UIColor(white: 0.055, alpha: 1)
        case .midnight: return UIColor(red: 0.02, green: 0.026, blue: 0.04, alpha: 1)
        case .garage: return UIColor(red: 0.20, green: 0.21, blue: 0.22, alpha: 1)
        case .studio: return UIColor(white: 0.90, alpha: 1)
        }
    }

    var floorReflectivity: CGFloat {
        switch self {
        case .card: return 0.30
        case .graphite: return 0.34
        case .midnight: return 0.42
        case .garage: return 0.16
        case .studio: return 0.24
        }
    }
}

// MARK: - 存储

final class ModelStore: ObservableObject {
    static let shared = ModelStore()

    static var supportedTypes: [UTType] {
        var types: [UTType] = []
        for ext in ["glb", "gltf", "usdz", "usdc", "obj", "scn", "dae"] {
            if let type = UTType(filenameExtension: ext) { types.append(type) }
        }
        return types.isEmpty ? [.data] : types
    }

    @Published private(set) var models: [CarModelEntry] = []
    @Published private(set) var current: CarModelEntry
    @Published var backdrop: BackdropMode = .card

    private let defaults = UserDefaults.standard
    private let modelsKey = "passatkey.models"
    private let currentKey = "passatkey.currentModel"
    private let backdropKey = "passatkey.backdrop"

    private init() {
        current = CarModelEntry(name: "帕萨特 B8（内置网格）", file: nil, kind: .builtin)
        if let data = defaults.data(forKey: modelsKey),
           let list = try? JSONDecoder().decode([CarModelEntry].self, from: data),
           let first = list.first {
            models = list
            current = first
        } else {
            models = [current]
        }
        if let idText = defaults.string(forKey: currentKey), let id = UUID(uuidString: idText),
           let entry = models.first(where: { $0.id == id }) {
            current = entry
        }
        if let raw = defaults.string(forKey: backdropKey), let mode = BackdropMode(rawValue: raw) {
            backdrop = mode
        }
        // 清理已被删掉的本地文件对应的条目
        models.removeAll { entry in
            guard !entry.isBuiltin else { return false }
            return fileURL(for: entry) == nil
        }
        if models.isEmpty {
            current = CarModelEntry(name: "帕萨特 B8（内置网格）", file: nil, kind: .builtin)
            models = [current]
        }
    }

    /// 当前模型的唯一标识，发生变化时页面会重载场景
    var modelKey: String {
        current.file ?? "builtin"
    }

    var currentURL: URL? {
        guard !current.isBuiltin else { return nil }
        return fileURL(for: current)
    }

    func fileURL(for entry: CarModelEntry) -> URL? {
        guard let file = entry.file else { return nil }
        let url = modelsDirectory().appendingPathComponent(file)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func modelsDirectory() -> URL {
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Models", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    @discardableResult
    func importFile(from url: URL) -> CarModelEntry? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty else { return nil }

        let id = UUID()
        let name = url.deletingPathExtension().lastPathComponent
        let file = "\(id.uuidString).\(ext)"
        let target = modelsDirectory().appendingPathComponent(file)

        do {
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            try FileManager.default.copyItem(at: url, to: target)
        } catch {
            return nil
        }

        let attrs = try? FileManager.default.attributesOfItem(atPath: target.path)
        let size = (attrs?[.size] as? Int) ?? 0
        let entry = CarModelEntry(id: id, name: name, file: file,
                                  kind: ModelKind.from(url: target), bytes: size, added: Date())
        models.append(entry)
        current = entry
        persist()
        return entry
    }

    func select(_ entry: CarModelEntry) {
        current = entry
        defaults.set(entry.id.uuidString, forKey: currentKey)
    }

    func remove(_ entry: CarModelEntry) {
        if let file = entry.file {
            let url = modelsDirectory().appendingPathComponent(file)
            try? FileManager.default.removeItem(at: url)
        }
        models.removeAll { $0.id == entry.id }
        if models.isEmpty {
            let builtin = CarModelEntry(name: "帕萨特 B8（内置网格）", file: nil, kind: .builtin)
            models = [builtin]
            current = builtin
        } else if current.id == entry.id {
            current = models[0]
        }
        persist()
    }

    func setBackdrop(_ mode: BackdropMode) {
        backdrop = mode
        defaults.set(mode.rawValue, forKey: backdropKey)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(models) {
            defaults.set(data, forKey: modelsKey)
        }
        defaults.set(current.id.uuidString, forKey: currentKey)
    }
}
