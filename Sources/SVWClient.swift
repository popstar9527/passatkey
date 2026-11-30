import Foundation

struct ApiResult: Identifiable {
    let id = UUID()
    let title: String
    let status: Int
    let body: String

    var ok: Bool { (200..<300).contains(status) }

    var summary: String {
        "\(title) · HTTP \(status)"
    }
}

enum ApiError: LocalizedError {
    case notConfigured(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured(let message): return message
        }
    }
}

/// 用抓包得到的请求头原样重放请求。
/// 这里刻意不实现签名算法——签名由官方 App 生成，
/// 我们抓一次完整请求头，再用同一套头去调对应接口。
final class SVWClient {
    private let config: EndpointConfig

    init(config: EndpointConfig) {
        self.config = config
    }

    func call(title: String, path: String, extra: [String: Any] = [:]) async throws -> ApiResult {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ApiError.notConfigured("「\(title)」还没有填接口路径，请把抓包得到的 path 填进设置")
        }
        guard config.isReady else {
            throw ApiError.notConfigured("先把 baseURL 和请求头填进设置页")
        }

        let base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = trimmed.hasPrefix("http") ? trimmed : base + trimmed
        guard let url = URL(string: full) else {
            throw ApiError.notConfigured("baseURL + path 拼出来的地址不合法：\(full)")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20

        var payload: [String: Any] = extra
        if !config.vin.isEmpty { payload["vin"] = config.vin }
        request.httpBody = try? JSONSerialization.data(withJSONObject: payload, options: [])

        for (name, value) in HeaderParser.parse(config.headersText) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if request.value(forHTTPHeaderField: "Content-Type") == nil {
            request.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        }

        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        let text = String(data: data, encoding: .utf8) ?? "<\(data.count) bytes, 非 UTF-8>"
        return ApiResult(title: title, status: status, body: String(text.prefix(4000)))
    }
}