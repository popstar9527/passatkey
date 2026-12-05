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
    /// 不再硬编码：默认取本机随机生成的设备号。已登录设备从凭据里读回原值，不受影响。
    var deviceId: String = DeviceIdentity.nokey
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
    /// 码结构 = 3 字节 [功能域][0x01][值 0x00/0x01]，有效功能域共 13 个。
    /// 以下是 2026-12-03 在车旁逐条实测的结果，域与功能的对应已经定死：
    /// 0x01 中控锁、0x02 车窗、0x03 车窗（第二组）、0x04 寻车、0x05 空调、
    /// 0x06 尾门、0x07 快速制冷制热、0x08 引擎；
    /// 0x0a / 0x0b / 0x0d / 0x0e / 0x0f 还没对上功能（0x0b 实测无反应）。
    var commands: [String: String] = [
        "lock": "AQEA", "unlock": "AQEB",                // 0x01 中控锁（实测）
        "windowClose": "AgEA", "windowOpen": "AgEB",     // 0x02 车窗（实测）
        "find": "BAEB", "findOff": "BAEA",               // 0x04 寻车（实测）
        "climateOff": "BQEA", "climateOn": "BQEB",       // 0x05 空调
        "trunkClose": "BgEA", "trunkOpen": "BgEB",       // 0x06 尾门（实测）
        "quickClimateOff": "BwEA", "quickClimateOn": "BwEB",  // 0x07 快速制冷制热（实测）
        "engineOff": "CAEA", "engineOn": "CAEB",         // 0x08 引擎（实测）
        "flash": "",                                     // 未对上（可能在 0x0a/0x0d/0x0e/0x0f）
        "seatHeatOff": "", "seatHeatOn": "",             // 未对上
        "wheelHeatOff": "", "wheelHeatOn": ""            // 未对上
    ]

    /// 码表版本。实车标定后改一版就把号加一，
    /// 老数据（nil 或更小）在 NokeyStore.filled 里整体换成新表，
    /// 免得已经登录过的用户一直用着上一版猜错的映射。
    var commandsRevision: Int?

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

    /// 老版本存的码表不对（早先按功能顺序推的），升级后整表换成实车标定过的版本。
    /// 判据是 commandsRevision，填了新版号就不再动，用户自己改的值也不会被冲掉。
    static let currentCommandsRevision = 2

    static func filled(_ c: NokeyCredential) -> NokeyCredential {
        guard (c.commandsRevision ?? 1) < Self.currentCommandsRevision else { return c }
        var out = c
        let fresh = NokeyCredential()
        out.commands = fresh.commands
        out.commandsRevision = Self.currentCommandsRevision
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

    // MARK: - map/position 回包

    var wgsLatitude: Double? { (data?["latitude"] as? NSNumber)?.doubleValue }
    var wgsLongitude: Double? { (data?["longitude"] as? NSNumber)?.doubleValue }
    var gcjLatitude: Double? { (data?["gcjLatitude"] as? NSNumber)?.doubleValue }
    var gcjLongitude: Double? { (data?["gcjLongitude"] as? NSNumber)?.doubleValue }
    var address: String? {
        let s = data?["address"] as? String ?? ""
        return s.isEmpty ? nil : s
    }
    var detailAddress: String? {
        let s = data?["detailAddress"] as? String ?? ""
        return s.isEmpty ? nil : s
    }
    var speedKmh: Double? { (data?["speed"] as? NSNumber)?.doubleValue }
    var heading: Double? { (data?["angle"] as? NSNumber)?.doubleValue }
    var positionUpdateTime: Double? { (data?["updateTime"] as? NSNumber)?.doubleValue }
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

    /// 直接按服务端命令名发一条，绕过本地动作表。
    /// 2026-12-04 抓官方 App 得知：快速升温不是一条指令，而是
    /// startEngine → openAirConditioner → regularTemperature(设温度)，
    /// 温度值 = ℃ × 2 写在 0x07 域第三字节，所以必须能临时指定值。
    func remoteCmdRaw(_ cred: NokeyCredential, name: String, value: String) async throws -> NokeyReply {
        try await send(cred, path: "/key/a/v1/vehicle/remoteCmd",
                       body: ["commandName": name,
                              "commandValue": value,
                              "sn": cred.sn])
    }

    func vehicleState(_ cred: NokeyCredential) async throws -> NokeyReply {
        try await send(cred, path: "/vehicle/a/v2/getVehicleState", body: ["sn": cred.sn])
    }

    /// 车辆最后位置。接口挂在 key 前缀下（和蓝牙钥匙同一套），
    /// 但只是普通 HTTP，返回 WGS84 + 高德坐标 + 地址。
    func mapPosition(_ cred: NokeyCredential) async throws -> NokeyReply {
        try await send(cred, path: "/key/a/v1/vehicle/map/position", body: ["sn": cred.sn])
    }

    /// 取位置；令牌过期先换一套再重试一次。
    func mapPositionRenewing(_ cred: NokeyCredential) async throws -> (NokeyReply, NokeyCredential?) {
        let first = try await mapPosition(cred)
        guard !first.ok, Self.isAuthExpired(code: first.code, message: first.message) else {
            return (first, nil)
        }
        let fresh = try await renew(cred)
        return (try await mapPosition(fresh), fresh)
    }

    // MARK: - 钥匙分享

    /// 这辆车能不能分享钥匙
    func shareAvailable(_ cred: NokeyCredential) async throws -> Bool {
        let r = try await send(cred, path: "/vehicle/a/v1/vehicle/isShareAvailable",
                               body: ["sn": cred.sn])
        return (r.data?["shareAvailable"] as? Bool) ?? false
    }

    /// 分享要用的 roleId，从车辆详情里取
    func roleId(_ cred: NokeyCredential) async throws -> String? {
        let r = try await send(cred, path: "/vehicle/a/v5/detail",
                               body: ["sn": cred.sn, "version": "v5"])
        return r.data?["roleId"] as? String
    }

    /// 生成微信小程序码：朋友扫码（或收图后用微信扫）就能在官方小程序里控车。
    /// start / end 是毫秒时间戳。返回 JPEG 的 base64。
    func shareWxaCode(_ cred: NokeyCredential, roleId: String,
                      start: Int64, end: Int64) async throws -> String {
        let r = try await send(cred, path: "/vehicle/a/v1/role/share/carkeyWxaCode",
                               body: ["sn": cred.sn,
                                      "roleId": roleId,
                                      "startTime": String(start),
                                      "endTime": String(end)])
        guard r.ok, let b64 = r.data?["imageBase64"] as? String, !b64.isEmpty else {
            throw NokeyError.server(r.code, r.message.isEmpty ? "服务端没给分享码" : r.message)
        }
        return b64
    }

    /// 已发出的分享记录
    func shareList(_ cred: NokeyCredential) async throws -> [[String: Any]] {
        let r = try await send(cred, path: "/vehicle/a/v1/shareList", body: ["sn": cred.sn])
        return r.listData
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

    /// nokey 的 accessToken 大约一小时就作废（实测：18:42 换的凭据 19:40 就回
    /// 10002030）。但主账号的 mos 令牌有两小时，可以拿它重新换一套 nokey 凭据，
    /// 不必每次都发短信。主账号令牌也过期了才真的要重登。
    func renew(_ cred: NokeyCredential) async throws -> NokeyCredential {
        guard !cred.mosAccessToken.isEmpty, !cred.mosUserId.isEmpty else {
            throw NokeyError.server(10002030, "主账号令牌不在了，需要重新短信登录")
        }
        let session = MosSession(accessToken: cred.mosAccessToken,
                                 refreshToken: cred.mosRefreshToken ?? "",
                                 userId: cred.mosUserId,
                                 expireIn: 0)
        let credential = try await MosClient.shared.credential(session: session)
        let payload = try await MosClient.shared.nokeyLogin(credential: credential)
        let signKey = payload["signKey"] as? String ?? ""
        let accessToken = payload["accessToken"] as? String ?? ""
        guard !signKey.isEmpty, !accessToken.isEmpty else {
            throw NokeyError.server(10002030, "换新凭据没返回令牌")
        }
        var out = cred
        out.signKey = signKey
        out.accessToken = accessToken
        out.ticket = payload["userTicket"] as? String ?? ""
        out.userId = payload["userId"] as? String ?? cred.userId
        out.refreshToken = payload["refreshToken"] as? String ?? cred.refreshToken
        out.tokenExpireAt = (payload["tokenTimeOutTime"] as? NSNumber)?.doubleValue ?? 0
        out.needsRelogin = false
        return out
    }

    /// 查车况；碰到令牌过期先自动换一套再重试一次。
    /// 第二个返回值非 nil 表示换过凭据，调用方要把它存回去。
    func vehicleStateRenewing(_ cred: NokeyCredential) async throws -> (NokeyReply, NokeyCredential?) {
        let first = try await vehicleState(cred)
        guard !first.ok, Self.isAuthExpired(code: first.code, message: first.message) else {
            return (first, nil)
        }
        let fresh = try await renew(cred)
        return (try await vehicleState(fresh), fresh)
    }

    /// 一条链路走完：短信登录 → 银基凭证 → nokey 凭据 → 车辆列表
    func signIn(mobile: String, smsCode: String) async throws -> (NokeyCredential, [VehicleSummary]) {        let session = try await MosClient.shared.login(mobile: mobile, smsCode: smsCode)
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
        // 保留用户已经填过的指令编码（只在码表版本不落后时才保留）
        if let existing = UserDefaults.standard.data(forKey: "svw.passatkey.nokey.v2"),
           let old = try? JSONDecoder().decode(NokeyCredential.self, from: existing),
           (old.commandsRevision ?? 1) >= NokeyStore.currentCommandsRevision,
           !old.commands.isEmpty {
            fresh.commands = old.commands
        }
        fresh.commandsRevision = NokeyStore.currentCommandsRevision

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
