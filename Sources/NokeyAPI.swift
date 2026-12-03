import Foundation
import CryptoKit

/// 钥匙服务器（nokeeu）的凭据与指令表。
/// 签名规则：body 字段 + nonce + timestamp，按 key 字典序拼成 "k=v&k=v"，
/// 用 base64 解开的 signKey 做 HMAC-SHA256，结果再 base64。
struct NokeyCredential: Codable, Equatable {
    var baseURL: String = "https://appserver.nokeeu.com/api"
    var appId: String = "csvw6sebm21zkzx2"
    var sn: String = ""
    var vehicleName: String = ""
    var vehicleModelName: String = ""
    var signKey: String = ""
    var accessToken: String = ""
    var ticket: String = ""
    var userId: String = ""
    var deviceId: String = "217C827593D44F188ECE25766417E59B"
    var refreshToken: String = ""
    /// 令牌到期的绝对时间（毫秒）
    var tokenExpireAt: Double = 0
    /// mos 侧会话，用来换银基凭证
    var mosAccessToken: String = ""
    var mosUserId: String = ""
    var mosRefreshToken: String = ""
    var appVersion: String = "5.2.2"
    var sdkVersion: String = "4.14.2"
    var osVersion: String = "27.2"
    /// 登录用的手机号，只用来显示，不参与签名
    var mobile: String?
    /// 服务端回过「登陆已失效」就置 true，用来把重新登录的入口露出来
    var needsRelogin: Bool?
    /// 这个账号名下的全部车（可选，旧数据没有这段照样能解出来）
    var vehicles: [VehicleSummary]?
    /// 服务端返回的指令能力原文，用来补全 commandValue
    var commandLimitsRaw: String?

    /// 动作 → commandValue。服务端只认 commandValue，commandName 只是标签
    ///（实测填任意 commandName 都能过，功能完全由 commandValue 决定）。
    /// 码结构 = 3 字节 [功能域][0x01][值 0x00/0x01]，有效域共 13 个，
    /// 已由服务端白名单穷举确认：0x01/02/03/04/05/06/07/08/0a/0b/0d/0e/0f。
    /// 0x01 实测 = 中控锁；其余按常见功能顺序推定，待实车标定后可改。
    var commands: [String: String] = [
        "lock": "AQEA", "unlock": "AQEB",              // 0x01 中控锁（已实测）
        "windowClose": "AgEA", "windowOpen": "AgEB",     // 0x02 车窗
        "trunkClose": "AwEA", "trunkOpen": "AwEB",       // 0x03 尾门
        "engineOff": "BAEA", "engineOn": "BAEB",         // 0x04 引擎
        "climateOff": "BQEA", "climateOn": "BQEB",       // 0x05 空调
        "flash": "BgEB",                                 // 0x06 闪灯
        "find": "BwEB",                                  // 0x07 寻车
        "seatHeatOff": "CAEA", "seatHeatOn": "CAEB",     // 0x08 座椅加热
        "wheelHeatOff": "CgEA", "wheelHeatOn": "CgEB",   // 0x0a 方向盘加热
        "quickClimateOff": "CwEA", "quickClimateOn": "CwEB"  // 0x0b 快速制冷制热
    ]

    var isReady: Bool {
        !baseURL.isEmpty && !appId.isEmpty && !signKey.isEmpty
            && !accessToken.isEmpty && !ticket.isEmpty && !userId.isEmpty
    }

    /// 能不能真的发指令：字段齐，而且没被服务端判过失效。
    /// `isReady` 只看字段非空，凭据过期了它也是 true，这就是之前
    /// 「界面装作已登录、控车全失败、又找不到登录按钮」的原因。
    var canControl: Bool {
        isReady && !(needsRelogin ?? false)
    }

    var expireDate: Date? {
        guard tokenExpireAt > 0 else { return nil }
        return Date(timeIntervalSince1970: tokenExpireAt / 1000)
    }
}

/// 登录后拿到的一台车
struct VehicleSummary: Identifiable, Equatable, Codable {
    var id: String { sn }
    let sn: String
    let vin: String
    let name: String
    let modelName: String
    let isOwner: Bool

    enum CodingKeys: String, CodingKey { case sn, vin, name, modelName, isOwner }
}

final class NokeyStore: ObservableObject {
    /// 前端界面、后台任务共用这一份，避免各存各的凭据。
    static let shared = NokeyStore()

    @Published var credential: NokeyCredential {
        didSet { save() }
    }

    private static let storageKey = "svw.passatkey.nokey.v2"

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(NokeyCredential.self, from: data) {
            credential = Self.filled(decoded)
        } else {
            credential = NokeyCredential()
        }
        save()
    }

    /// 老版本只存了两条码（解锁/上锁），升级后要把新补的码灌进去，
    /// 否则已经登录过的用户永远看不到剩下的指令。
    /// 判据是「没有 trunkOpen 这一项」，说明还是旧结构；用户自己改过的值一律不动。
    static func filled(_ c: NokeyCredential) -> NokeyCredential {
        guard c.commands["trunkOpen"] == nil else { return c }
        var out = c
        for (k, v) in NokeyCredential().commands where (out.commands[k] ?? "").isEmpty {
            out.commands[k] = v
        }
        return out
    }

    /// 后台线程直接读盘，不动 @Published 属性。
    static func loadCredential() -> NokeyCredential {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(NokeyCredential.self, from: data) else {
            return NokeyCredential()
        }
        return filled(decoded)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(credential) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
}

struct NokeyReply {
    let code: Int
    let message: String
    let raw: String
    let data: [String: Any]?

    var listData: [[String: Any]] {
        data?["__array"] as? [[String: Any]] ?? []
    }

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
        var dict = object["data"] as? [String: Any]
        if let array = object["data"] as? [[String: Any]] {
            dict = ["__array": array]
        }
        return NokeyReply(code: code,
                          message: object["message"] as? String ?? "",
                          raw: text,
                          data: dict)
    }

    /// 拉服务端的指令能力表：能拿到就把 commandValue 全部补进 commands，拿不到就把原文留着。
    /// 这条链就是「自己拿控车权限」：登录取到凭据后按这几个接口问一次，服务端给什么就补什么，
    /// 不需要人工去官方 App 抓包。
    func commandLimits(_ cred: NokeyCredential) async -> (raw: String, commands: [String: String])? {
        let paths = ["/vehicle/a/v1/getCommandLimits",
                     "/key/a/v1/getCommandLimits",
                     "/vehicle/a/v1/getCommandLimit",
                     "/key/a/v1/vehicle/cmdList",
                     "/key/a/v1/key/download",
                     "/vehicle/a/v5/detail"]
        var merged: [String: String] = [:]
        var anyRaw: String?
        for path in paths {
            guard let reply = try? await send(cred, path: path, body: ["sn": cred.sn]) else { continue }
            guard reply.ok else {
                if NokeyClient.isAuthExpired(code: reply.code, message: reply.message) { break }
                continue
            }
            if anyRaw == nil { anyRaw = reply.raw }
            let payload: Any = reply.data?["__array"] ?? reply.data ?? [:]
            let codes = Self.parseCommandValues(payload)
            for (k, v) in codes where merged[k] == nil { merged[k] = v }
            // 一条就够用，别把六个接口都打一遍
            if merged.count >= 2 { break }
        }
        if let raw = anyRaw { return (raw, merged) }
        return nil
    }

    /// 在返回结构里找 commandName / commandValue 成对的条目，映射成我们的动作名。
    static func parseCommandValues(_ any: Any) -> [String: String] {
        var out: [String: String] = [:]
        func walk(_ value: Any) {
            if let dict = value as? [String: Any] {
                var name: String?
                var code: String?
                for (k, v) in dict {
                    let key = k.lowercased()
                    if key.hasSuffix("commandvalue") || key == "cmdvalue" || key == "code" {
                        if let s = v as? String, !s.isEmpty { code = s }
                    }
                    if key.hasSuffix("commandname") || key.hasSuffix("commandalias")
                        || key == "alias" || key == "action" {
                        if let s = v as? String, !s.isEmpty { name = s }
                    }
                }
                if let n = name, let c = code {
                    let action = normalize(n)
                    if !action.isEmpty { out[action] = c }
                }
                for v in dict.values { walk(v) }
            } else if let arr = value as? [Any] {
                for v in arr { walk(v) }
            }
        }
        walk(any)
        return out
    }

    /// 服务端的别名五花八门（remote_engine / ac_quick_cool_hot / trunk_open…），统一压成我们的动作名。
    static func normalize(_ raw: String) -> String {
        let s = raw.lowercased().replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "")
        let table: [String: String] = [
            "unlock": "unlock", "unlockdoor": "unlock", "doorunlock": "unlock", "unlockvehicle": "unlock",
            "lock": "lock", "lockdoor": "lock", "doorlock": "lock", "lockvehicle": "lock",
            "flash": "flash", "flashlight": "flash", "lightflash": "flash", "honkflash": "flash",
            "find": "find", "findcar": "find", "carfind": "find", "horn": "find", "findvehicle": "find",
            "windowopen": "windowOpen", "openwindow": "windowOpen", "windowsopen": "windowOpen",
            "openwindows": "windowOpen", "window": "windowOpen",
            "windowclose": "windowClose", "closewindow": "windowClose", "windowsclose": "windowClose",
            "closewindows": "windowClose",
            "airconditioning": "climateOn", "aircondition": "climateOn", "airconditioner": "climateOn",
            "climateon": "climateOn", "acopen": "climateOn", "ac": "climateOn",
            "acquickcoolhot": "climateOn", "quickclimate": "climateOn", "climate": "climateOn",
            "climateoff": "climateOff", "acoff": "climateOff", "airconditionoff": "climateOff",
            "remoteengine": "engineOn", "engineon": "engineOn", "engine": "engineOn",
            "engineoff": "engineOff", "remoteengineoff": "engineOff",
            "status": "status", "vehiclestatus": "status",
        ]
        return table[s] ?? ""
    }

    /// 服务端判失效的那几种回包，统一认出来。
    static func isAuthExpired(code: Int, message: String) -> Bool {
        if code == 10002030 || code == 10002031 { return true }
        return message.contains("登陆已失效") || message.contains("登录已失效")
            || message.contains("重新登录") || message.contains("token")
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

    /// 列当前账号名下的车（这个接口不需要 sn，用来做登录后的默认选车）
    func vehicles(_ cred: NokeyCredential) async throws -> [VehicleSummary] {
        let reply = try await send(cred, path: "/vehicle/a/v7/list", body: [:])
        guard reply.ok else { throw NokeyError.server(reply.code, reply.message) }
        let list = reply.listData
        return list.compactMap { item in
            guard let sn = item["sn"] as? String, !sn.isEmpty else { return nil }
            return VehicleSummary(sn: sn,
                                  vin: item["vin"] as? String ?? "",
                                  name: item["vehicleName"] as? String ?? "我的车",
                                  modelName: item["vehicleModelName"] as? String ?? "",
                                  isOwner: (item["isOwner"] as? NSNumber)?.intValue == 1)
        }
    }

    /// 一条链路走完：短信登录 → 银基凭证 → nokey 凭据 → 车辆列表
    func signIn(mobile: String, smsCode: String) async throws -> (NokeyCredential, [VehicleSummary]) {
        let session = try await MosClient.shared.login(mobile: mobile, smsCode: smsCode)
        let credential = try await MosClient.shared.credential(session: session)
        let payload = try await MosClient.shared.nokeyLogin(credential: credential)

        var fresh = NokeyCredential()
        fresh.signKey = payload["signKey"] as? String ?? ""
        fresh.accessToken = payload["accessToken"] as? String ?? ""
        fresh.ticket = payload["userTicket"] as? String ?? ""
        fresh.userId = payload["userId"] as? String ?? ""
        fresh.refreshToken = payload["refreshToken"] as? String ?? ""
        fresh.tokenExpireAt = (payload["tokenTimeOutTime"] as? NSNumber)?.doubleValue ?? 0
        fresh.mosAccessToken = session.accessToken
        fresh.mosUserId = session.userId
        fresh.mosRefreshToken = session.refreshToken
        fresh.mobile = mobile
        fresh.needsRelogin = false
        // 保留用户已经填过的指令编码
        if let existing = UserDefaults.standard.data(forKey: "svw.passatkey.nokey.v2"),
           let old = try? JSONDecoder().decode(NokeyCredential.self, from: existing),
           !old.commands.isEmpty {
            fresh.commands = old.commands
        }

        let cars = try await vehicles(fresh)
        fresh.vehicles = cars
        if let kept = cars.first(where: { $0.sn == fresh.sn }) {
            fresh.vehicleName = kept.name
            fresh.vehicleModelName = kept.modelName
        } else if let first = cars.first {
            fresh.sn = first.sn
            fresh.vehicleName = first.name
            fresh.vehicleModelName = first.modelName
        }
        // 顺手拉一次指令能力表，能解析出 commandValue 就把整套命令补齐
        if let limits = await commandLimits(fresh) {
            fresh.commandLimitsRaw = limits.raw
            for (k, v) in limits.commands { fresh.commands[k] = v }
        }
        return (fresh, cars)
    }

    /// 换车：只改 sn 和展示名，凭据与账号相关，不用重登。
    func select(_ car: VehicleSummary, store: NokeyStore) {
        var c = store.credential
        c.sn = car.sn
        c.vehicleName = car.name
        c.vehicleModelName = car.modelName
        store.credential = c
    }
}
