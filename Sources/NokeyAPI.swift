import Foundation
import CryptoKit

/// 钥匙服务器（nokeeu）的凭据与指令表。
/// 签名规则：body 字段 + nonce + timestamp，按 key 字典序拼成 "k=v&k=v"，
/// 用 base64 解开的 signKey 做 HMAC-SHA256，结果再 base64。
struct NokeyCredential: Codable, Equatable {
    var baseURL: String = "https://appserver.nokeeu.com/api"
    var appId: String = "csvw6sebm21zkzx2"
    var sn: String = "SV5A141JW5FA2D"
    var signKey: String = "RK13VDP9NB5UxhNDo6GT4nzdKG5/LpBdKz5Najw98As="
    var accessToken: String = "ecc185cc43554d1386e9f76daf578e1d"
    var ticket: String = "adfa292902ca4d0ba9bc4906e51d2fd2"
    var userId: String = "14e12a8b63fa452582bc1c7e73cfe9a5"
    var deviceId: String = "217C827593D44F188ECE25766417E59B"
    var appVersion: String = "5.2.2"
    var sdkVersion: String = "4.14.2"
    var osVersion: String = "27.2"

    /// 动作 → commandValue。服务端只认 commandValue，commandName 只是标签。
    /// 已实测：unlock = AQEB（01 01 01）、lock = AQEA（01 01 00）。
    /// 其余动作的编码需要在官方 App 里抓一次包再补进来。
    var commands: [String: String] = ["unlock": "AQEB", "lock": "AQEA"]

    var isReady: Bool {
        !baseURL.isEmpty && !appId.isEmpty && !signKey.isEmpty
            && !accessToken.isEmpty && !ticket.isEmpty && !sn.isEmpty
    }
}

final class NokeyStore: ObservableObject {
    @Published var credential: NokeyCredential {
        didSet { save() }
    }

    private let storageKey = "svw.passatkey.nokey.v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(NokeyCredential.self, from: data) {
            credential = decoded
        } else {
            credential = NokeyCredential()
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(credential) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }
}

struct NokeyReply {
    let code: Int
    let message: String
    let raw: String
    let data: [String: Any]?

    var ok: Bool { code == 0 }

    var onlineStatus: Int? { data?["onLineStatus"] as? Int }
    var imStateData: String? { data?["imStateData"] as? String }
    var pstateData: String? { data?["pstateData"] as? String }
    var pstateUpdateTime: Double? {
        if let n = data?["pstateDataUpdateTime"] as? NSNumber { return n.doubleValue }
        return nil
    }
}

enum NokeyError: LocalizedError {
    case notConfigured
    case transport(String)
    case server(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "钥匙服务器凭据不完整，请到设置里补齐"
        case .transport(let m): return "网络错误：\(m)"
        case .server(let c, let m): return "服务器返回 \(c)：\(m)"
        }
    }
}

enum NokeySigner {
    /// 返回 nonce、timestamp、signature，三者要一起放进请求头。
    static func signed(pairs: [String: String], signKey: String)
        -> (nonce: String, timestamp: String, signature: String)? {
        guard let keyData = Data(base64Encoded: signKey), keyData.count >= 16 else { return nil }

        let nonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        let timestamp = String(Int(Date().timeIntervalSince1970))

        var all = pairs
        all["nonce"] = nonce
        all["timestamp"] = timestamp

        let canonical = all.keys.sorted()
            .map { "\($0)=\(all[$0] ?? "")" }
            .joined(separator: "&")

        let key = SymmetricKey(data: keyData)
        let mac = HMAC<SHA256>.authenticationCode(for: Data(canonical.utf8), using: key)
        return (nonce, timestamp, Data(mac).base64EncodedString())
    }
}

final class NokeyClient {
    static let shared = NokeyClient()

    /// 通用发送：签名 + 请求头 + 解析
    func send(_ cred: NokeyCredential, path: String, body: [String: String]) async throws -> NokeyReply {
        guard cred.isReady else { throw NokeyError.notConfigured }
        guard let signed = NokeySigner.signed(pairs: body, signKey: cred.signKey) else {
            throw NokeyError.notConfigured
        }
        guard let url = URL(string: cred.baseURL + path) else {
            throw NokeyError.transport("地址无效")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.httpBody = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        request.setValue("MosProject_Live/\(cred.appVersion) (com.svw.sc.mos; build:3; iOS \(cred.osVersion).0) Alamofire/4.2.2",
                         forHTTPHeaderField: "User-Agent")
        request.setValue(cred.appId, forHTTPHeaderField: "x-nokey-appid")
        request.setValue(cred.accessToken, forHTTPHeaderField: "x-nokey-accesstoken")
        request.setValue(cred.ticket, forHTTPHeaderField: "x-nokey-ticket")
        request.setValue(cred.userId, forHTTPHeaderField: "x-nokey-userid")
        request.setValue(cred.deviceId, forHTTPHeaderField: "x-nokey-deviceid")
        request.setValue(signed.nonce, forHTTPHeaderField: "x-nokey-nonce")
        request.setValue(signed.timestamp, forHTTPHeaderField: "x-nokey-timestamp")
        request.setValue(signed.signature, forHTTPHeaderField: "x-nokey-signature")
        request.setValue(cred.appVersion, forHTTPHeaderField: "x-nokey-appversion")
        request.setValue(cred.sdkVersion, forHTTPHeaderField: "x-nokey-sdkversion")
        request.setValue(cred.osVersion, forHTTPHeaderField: "x-nokey-osversion")
        request.setValue("ios", forHTTPHeaderField: "x-nokey-platform")
        request.setValue("vw", forHTTPHeaderField: "x-nokey-brand")

        let (data, response) = try await URLSession.shared.data(for: request)
        let text = String(data: data, encoding: .utf8) ?? ""
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw NokeyError.server(http.statusCode, text)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let code = object["code"] as? Int else {
            throw NokeyError.transport("无法解析返回：\(text.prefix(200))")
        }
        return NokeyReply(code: code,
                          message: object["message"] as? String ?? "",
                          raw: text,
                          data: object["data"] as? [String: Any])
    }

    func remoteCmd(_ cred: NokeyCredential, action: CarAction) async throws -> NokeyReply {
        let value = cred.commands[action.rawValue] ?? ""
        guard !value.isEmpty else {
            throw NokeyError.server(0, "这条指令的编码还没确认")
        }
        return try await send(cred, path: "/key/a/v1/vehicle/remoteCmd",
                              body: ["commandName": action.rawValue,
                                     "commandValue": value,
                                     "sn": cred.sn])
    }

    func vehicleState(_ cred: NokeyCredential) async throws -> NokeyReply {
        try await send(cred, path: "/vehicle/a/v2/getVehicleState", body: ["sn": cred.sn])
    }
}
