import Foundation

struct ApiResult: Identifiable {
    let id = UUID()
    let title: String
    let status: Int
    let body: String

    var ok: Bool { status == 0 || (200..<300).contains(status) }

    var summary: String {
        status == 0 ? "\(title) · 已跳转快捷指令" : "\(title) · HTTP \(status)"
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

/// 统一出口：请求头可以来自「整段粘贴」，也可以来自登录拿到的 token。
final class SVWClient {
    private let config: EndpointConfig

    init(config: EndpointConfig) {
        self.config = config
    }

    func call(title: String, path: String, extra: [String: Any] = [:]) async throws -> ApiResult {
        var body = extra
        if !config.vin.isEmpty, body["vin"] == nil { body["vin"] = config.vin }
        return try await send(title: title, path: path, body: body)
    }

    func send(title: String, path: String, body: [String: Any]) async throws -> ApiResult {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ApiError.notConfigured("「\(title)」还没有填接口路径，请到设置页补上")
        }
        guard !config.baseURL.isEmpty else {
            throw ApiError.notConfigured("先把 baseURL 填进设置页")
        }
        guard config.isLoggedIn else {
            throw ApiError.notConfigured("还没有登录：先登录，或粘贴一次抓包请求头")
        }

        let base = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let full = trimmed.hasPrefix("http") ? trimmed : base + trimmed
        guard let url = URL(string: full) else {
            throw ApiError.notConfigured("baseURL + path 拼出来的地址不合法：\(full)")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [])

        for (name, value) in HeaderParser.parse(config.headersText) {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if !config.token.isEmpty,
           request.value(forHTTPHeaderField: config.tokenHeaderName) == nil {
            request.setValue(config.tokenHeaderPrefix + config.token, forHTTPHeaderField: config.tokenHeaderName)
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
