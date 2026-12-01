import Foundation

/// 一次配置：既支持「抓包后粘贴请求头」的老办法，
/// 也支持走官方 App 同源的登录接口拿 token。
struct EndpointConfig {
    var baseURL: String = ""
    var vin: String = ""
    var headersText: String = ""

    var statusPath: String = ""
    var lockPath: String = ""
    var unlockPath: String = ""
    var hornPath: String = ""
    var flashPath: String = ""
    var climatePath: String = ""

    // 登录相关
    var token: String = ""
    var tokenKeyPath: String = "data.accessToken"
    var tokenHeaderName: String = "Authorization"
    var tokenHeaderPrefix: String = "Bearer "
    var smsSendPath: String = ""
    var smsVerifyPath: String = ""
    var webLoginURL: String = "https://dealer.svw-volkswagen.com/login"
    var phone: String = ""
    // 车模车衣颜色（十六进制）
    var paintHex: String = "#0B0B0C"

    // 控车通道：官方 App 在快捷指令里开放的系统动作
    var shortcutPrefix: String = "PK"

    var isReady: Bool {
        !baseURL.isEmpty && (!headersText.isEmpty || !token.isEmpty)
    }

    var isLoggedIn: Bool {
        !token.isEmpty || !headersText.isEmpty
    }
}

extension EndpointConfig {
    init(dictionary: [String: Any]) {
        let d = dictionary
        baseURL = d["baseURL"] as? String ?? ""
        vin = d["vin"] as? String ?? ""
        headersText = d["headersText"] as? String ?? ""
        statusPath = d["statusPath"] as? String ?? ""
        lockPath = d["lockPath"] as? String ?? ""
        unlockPath = d["unlockPath"] as? String ?? ""
        hornPath = d["hornPath"] as? String ?? ""
        flashPath = d["flashPath"] as? String ?? ""
        climatePath = d["climatePath"] as? String ?? ""
        token = d["token"] as? String ?? ""
        tokenKeyPath = d["tokenKeyPath"] as? String ?? "data.accessToken"
        tokenHeaderName = d["tokenHeaderName"] as? String ?? "Authorization"
        tokenHeaderPrefix = d["tokenHeaderPrefix"] as? String ?? "Bearer "
        smsSendPath = d["smsSendPath"] as? String ?? ""
        smsVerifyPath = d["smsVerifyPath"] as? String ?? ""
        webLoginURL = d["webLoginURL"] as? String ?? "https://dealer.svw-volkswagen.com/login"
        phone = d["phone"] as? String ?? ""
        paintHex = d["paintHex"] as? String ?? "#0B0B0C"
        shortcutPrefix = d["shortcutPrefix"] as? String ?? "PK"
    }

    var dictionary: [String: Any] {
        [
            "baseURL": baseURL, "vin": vin, "headersText": headersText,
            "statusPath": statusPath, "lockPath": lockPath, "unlockPath": unlockPath,
            "hornPath": hornPath, "flashPath": flashPath, "climatePath": climatePath,
            "token": token, "tokenKeyPath": tokenKeyPath,
            "tokenHeaderName": tokenHeaderName, "tokenHeaderPrefix": tokenHeaderPrefix,
            "smsSendPath": smsSendPath, "smsVerifyPath": smsVerifyPath,
            "webLoginURL": webLoginURL, "phone": phone, "paintHex": paintHex,
            "shortcutPrefix": shortcutPrefix
        ]
    }
}

final class ConfigStore: ObservableObject {
    @Published var config: EndpointConfig {
        didSet { save() }
    }

    private let storageKey = "svw.passatkey.config.v2"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let object = try? JSONSerialization.jsonObject(with: data),
           let dict = object as? [String: Any] {
            config = EndpointConfig(dictionary: dict)
        } else {
            config = EndpointConfig()
        }
    }

    private func save() {
        let dict = config.dictionary
        guard let data = try? JSONSerialization.data(withJSONObject: dict) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

/// 把 Reqable / Charles 里复制出来的一整段请求头拆成键值对。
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
            if lowered == "host" || lowered == "content-length" || lowered == "connection" { continue }
            result[name] = value
        }
        return result
    }
}

/// 从登录返回体里按 "data.accessToken" 这种点路径取字符串。
enum JSONPathValue {
    static func string(_ path: String, in json: [String: Any]) -> String? {
        var current: Any = json
        for key in path.split(separator: ".") {
            guard let dict = current as? [String: Any], let next = dict[String(key)] else { return nil }
            current = next
        }
        if let s = current as? String, !s.isEmpty { return s }
        if let n = current as? NSNumber { return n.stringValue }
        return nil
    }
}
