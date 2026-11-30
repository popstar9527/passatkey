import Foundation

/// 一次抓包得到的调用参数。所有字段都由用户在设置页手填，
/// 用途是把「上汽大众超级APP」的请求原样复刻出来。
struct EndpointConfig: Codable, Equatable {
    var baseURL: String = ""
    var vin: String = ""
    var headersText: String = ""

    var statusPath: String = ""
    var lockPath: String = ""
    var unlockPath: String = ""
    var hornPath: String = ""
    var flashPath: String = ""
    var climatePath: String = ""

    var isReady: Bool {
        !baseURL.isEmpty && !headersText.isEmpty
    }
}

final class ConfigStore: ObservableObject {
    @Published var config: EndpointConfig {
        didSet { save() }
    }

    private let storageKey = "svw.passatkey.config.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(EndpointConfig.self, from: data) {
            config = decoded
        } else {
            config = EndpointConfig()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

/// 把 Reqable / Charles 里复制出来的一整段请求头拆成键值对。
/// Host / Content-Length / Connection 这类交给 URLSession 自己处理。
enum HeaderParser {
    static func parse(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in raw.split(whereSeparator: { $0.isNewline }) {
            let text = String(line).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, let colon = text.firstIndex(of: ":") else { continue }
            let name = String(text[text.startIndex..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, !value.isEmpty else { continue }
            let lowered = name.lowercased()
            if lowered == "host" || lowered == "content-length" || lowered == "connection" {
                continue
            }
            result[name] = value
        }
        return result
    }
}