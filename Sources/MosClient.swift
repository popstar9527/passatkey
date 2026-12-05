import Foundation

/// mos 账号体系（手机号 + 短信验证码）→ 银基 credential → nokey 车控凭据。
/// 整条链路实测可用：登录后能拿到 signKey、userTicket、accessToken，
/// 换车只要重新登录一次，不用改代码。
enum MosError: LocalizedError {
    case api(String, String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .api(let code, let message): return "\(message)（\(code)）"
        case .transport(let m): return "网络错误：\(m)"
        }
    }
}

struct MosSession {
    var accessToken: String
    var refreshToken: String
    var userId: String
    var expireIn: Double
}

struct SignStatus {
    var days: Int
    var signed: Bool
    /// V 豆余额，拿不到就是 nil
    var points: Int?
}

final class MosClient {
    static let shared = MosClient()

    /// 官方 App 的 Did 结构：VW_APP_平台_设备标识_系统版本_App版本。
    /// 设备标识改成运行时生成，仓库里不再留真实设备指纹。
    static var did: String { "VW_APP_iPhone_\(DeviceIdentity.mos)_27.2_5.2.2" }
    static let deviceId = DeviceIdentity.mos
    static let userAgent = "MosProject_Live/5.2.2 (com.svw.sc.mos; build:3; iOS 27.2.0) Alamofire/4.2.2"
    static let mosBase = "https://api.mos.csvw.com/mos/security/api"
    static let nokeyBase = "https://appserver.nokeeu.com/api"
    static let nokeyAppId = "csvw6sebm21zkzx2"
    static let nokeyDeviceId = DeviceIdentity.nokey

    private func headers(token: String? = nil) -> [String: String] {
        var h: [String: String] = [
            "Did": Self.did,
            "deviceId": Self.deviceId,
            "Nonce": UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased(),
            "Timestamp": String(Int(Date().timeIntervalSince1970 * 1000)),
            "OS": "iOS",
            "Accept-Language": "zh",
            "Accept": "application/json",
            "Connection": "keep-alive",
            "User-Agent": Self.userAgent,
        ]
        if let token { h["Authorization"] = "Bearer " + token } else { h["Authorization"] = "" }
        return h
    }

    private func request(_ url: String, method: String, headers: [String: String],
                         body: Data?, contentType: String?) async throws -> [String: Any] {
        guard let u = URL(string: url) else { throw MosError.transport("地址无效") }
        var req = URLRequest(url: u)
        req.httpMethod = method
        req.timeoutInterval = 25
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        if let contentType { req.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        req.httpBody = body

        let (data, response) = try await URLSession.shared.data(for: req)
        let text = String(data: data, encoding: .utf8) ?? ""
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw MosError.transport("HTTP \(http.statusCode)")
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw MosError.transport("无法解析返回：\(text.prefix(120))")
        }
        return obj
    }

    // MARK: - 1. 发短信

    func sendSms(mobile: String) async throws -> Bool {
        let body = "brand=vw&mobile=\(mobile)".data(using: .utf8)
        let obj = try await request(Self.mosBase + "/v1/smsCode/getSmsCode/loginAndRegister",
                                    method: "POST", headers: headers(), body: body,
                                    contentType: "application/x-www-form-urlencoded; charset=utf-8")
        let code = obj["code"] as? String ?? ""
        if code == "000000" {
            // graphicsValidationFlag 为 true 时才需要图形验证码，平时是 false
            return true
        }
        throw MosError.api(code, obj["description"] as? String ?? "发送失败")
    }

    // MARK: - 2. 登录

    func login(mobile: String, smsCode: String) async throws -> MosSession {
        let payload: [String: Any] = [
            "mobile": mobile,
            "deviceId": Self.did,
            "isNeedSign": false,
            "deviceType": "ios",
            "consentTypeList": "app_privacy,app_agreement",
            "smsCode": smsCode,
            "picTicket": "",
            "brand": "vw",
            "scope": "openid",
            "picContent": "",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        let obj = try await request(Self.mosBase + "/v2/app/actions/loginAndRegister",
                                    method: "POST", headers: headers(), body: data,
                                    contentType: "application/json; charset=utf-8")
        guard (obj["code"] as? String) == "000000",
              let d = obj["data"] as? [String: Any],
              let token = d["accessToken"] as? String else {
            throw MosError.api(obj["code"] as? String ?? "?", obj["description"] as? String ?? "登录失败")
        }
        guard let sub = Self.jwtSubject(token) else {
            throw MosError.transport("登录令牌里没有用户 ID")
        }
        return MosSession(accessToken: token,
                          refreshToken: d["refreshToken"] as? String ?? "",
                          userId: sub,
                          expireIn: (d["expireIn"] as? NSNumber)?.doubleValue ?? 7200)
    }

    /// JWT 中间段的 sub 就是 mos 的用户 ID，银基凭证接口要拿它拼路径。
    static func jwtSubject(_ jwt: String) -> String? {
        jwtField(jwt, key: "sub")
    }

    /// 取 JWT 里的任意字段：sub 是用户 ID，ssoid 就是签到接口要的 idpId。
    static func jwtField(_ jwt: String, key: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var s = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while s.count % 4 != 0 { s += "=" }
        guard let d = Data(base64Encoded: s),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        return o[key] as? String
    }

    /// 签到专用的 userToken。mos 的 accessToken 只有身份，签到与签到状态
    /// 都必须再换一张 userToken 放进 X-COP-accessToken，否则接口回 000001（无权限）。
    private func sxToken(token: String, userId: String) async throws -> String {
        let sx = try await request(
            "https://api.mos.csvw.com/mos/operation/home/api/v2/users/\(userId)/getSxToken?userId=\(userId)",
            method: "GET", headers: headers(token: token), body: nil, contentType: nil)
        guard let d = sx["data"] as? [String: Any],
              let userToken = d["userToken"] as? String, !userToken.isEmpty else {
            throw MosError.api(sx["code"] as? String ?? "?",
                               sx["description"] as? String ?? "拿不到签到令牌")
        }
        return userToken
    }

    /// 签到状态。连续天数、今日是否已签都从这个接口读，
    /// 必须带 X-COP-accessToken（userToken），否则服务端只回空的 000001。
    func signInfo(token: String, userId: String) async throws -> SignStatus {
        guard let idp = Self.jwtField(token, key: "ssoid"), !idp.isEmpty else {
            throw MosError.transport("令牌里没有身份标识，重新登录一次")
        }
        let userToken = try await sxToken(token: token, userId: userId)
        var h = headers(token: token)
        h["X-COP-accessToken"] = userToken
        h["Accept-Language"] = "zh_CN"
        let url = "https://api.mos.csvw.com/mos/api/v1/user/sign/info"
            + "?activityId=MOS_SX_Sign_1001&brand=vw&idpId=\(idp)&type=center&userId=\(userId)"
        let obj = try await request(url, method: "GET", headers: h, body: nil, contentType: nil)
        guard (obj["code"] as? String) == "000000",
              let d = obj["data"] as? [String: Any] else {
            throw MosError.api(obj["code"] as? String ?? "?", obj["description"] as? String ?? "拿不到签到信息")
        }
        let raw = (d["currentSignStatus"] as? NSNumber)?.intValue ?? 0
        // V 豆余额单独一个接口，读不到不影响签到状态
        let beans = (try? await points(token: token, userId: userId)) ?? nil
        return SignStatus(days: (d["signCount"] as? NSNumber)?.intValue ?? 0,
                          signed: raw == 1,
                          points: beans)
    }

    /// 执行签到。先换 userToken（getSxToken），再 POST mweb 的 sign/info，
    /// 带 X-COP-accessToken —— 带这个令牌的请求直接过业务层，不会落到 WAF 的 JS 挑战页。
    /// 重复签到是幂等的：已签过也回 000000，signCount 不变，直接把返回的
    /// signCount / currentSignStatus 解析成 SignStatus 交给界面，省一次查询。
    func submitSign(token: String, userId: String) async throws -> SignStatus {
        guard let idp = Self.jwtField(token, key: "ssoid"), !idp.isEmpty else {
            throw MosError.transport("令牌里没有身份标识，重新登录一次")
        }
        let userToken = try await sxToken(token: token, userId: userId)

        var h = headers(token: token)
        h["Accept-Language"] = "zh_CN"
        h["X-Brand"] = "VW"
        h["X-COP-accessToken"] = userToken
        h["TraceId"] = UUID().uuidString + "_" + userId + "_" + Self.did + "_" + (h["Timestamp"] ?? "")
        let body: [String: Any] = ["brand": "vw", "idpId": idp, "userId": userId]
        guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]) else {
            throw MosError.transport("签到参数拼不出来")
        }
        let obj = try await request("https://mweb.mos.csvw.com/mos/operation/home/api/v3/user/sign/info",
                                    method: "POST", headers: h, body: data,
                                    contentType: "application/json; charset=utf-8")
        guard (obj["code"] as? String) == "000000" else {
            throw MosError.api(obj["code"] as? String ?? "?", obj["description"] as? String ?? "签到没通过")
        }
        let d = obj["data"] as? [String: Any] ?? [:]
        let beans = (try? await points(token: token, userId: userId)) ?? nil
        // 已经签过的情况下服务端也回 000000，currentSignStatus 仍是 1，当作已签
        return SignStatus(days: (d["signCount"] as? NSNumber)?.intValue ?? 0,
                          signed: ((d["currentSignStatus"] as? NSNumber)?.intValue ?? 1) == 1,
                          points: beans)
    }

    /// V 豆余额。签到页顶上的大数字读的就是这个。
    func points(token: String, userId: String) async throws -> Int? {
        let url = "https://api.mos.csvw.com/mos/user/api/v1/app/member/social/info/users/\(userId)"
        let obj = try await request(url, method: "GET", headers: headers(token: token),
                                    body: nil, contentType: nil)
        guard let d = obj["data"] as? [String: Any] else { return nil }
        if let n = d["pointCount"] as? NSNumber { return n.intValue }
        if let n = d["pointCount"] as? String, let v = Int(n) { return v }
        return nil
    }

    // MARK: - 3. 银基临时凭证
    func credential(session: MosSession) async throws -> String {
        let obj = try await request(Self.mosBase + "/v1/yinji/credential/\(session.userId)",
                                    method: "GET", headers: headers(token: session.accessToken),
                                    body: nil, contentType: nil)
        guard (obj["code"] as? String) == "000000",
              let d = obj["data"] as? [String: Any],
              let inner = d["data"] as? [String: Any],
              let cred = inner["credential"] as? String else {
            throw MosError.api(obj["code"] as? String ?? "?", obj["description"] as? String ?? "没拿到凭证")
        }
        return cred
    }

    // MARK: - 4. 换 nokey 凭据

    func nokeyLogin(credential: String) async throws -> [String: Any] {
        let payload: [String: Any] = [
            "credential": credential, "brand": "vw",
            "model": "iPhone", "system": "iOS 27.2",
        ]
        let data = try JSONSerialization.data(withJSONObject: payload)
        var h = headers()
        h["x-nokey-appid"] = Self.nokeyAppId
        h["x-nokey-deviceid"] = Self.nokeyDeviceId
        h["x-nokey-appversion"] = "5.2.2"
        h["x-nokey-sdkversion"] = "4.14.2"
        h["x-nokey-osversion"] = "27.2"
        h["x-nokey-platform"] = "ios"
        h["x-nokey-brand"] = "vw"
        h["Accept-Encoding"] = "identity"
        let obj = try await request(Self.nokeyBase + "/authorize/openApi/auth/credential/login",
                                    method: "POST", headers: h, body: data,
                                    contentType: "application/json; charset=utf-8")
        guard (obj["code"] as? Int) == 0, let d = obj["data"] as? [String: Any] else {
            throw MosError.api(String(obj["code"] as? Int ?? -1), obj["message"] as? String ?? "换凭据失败")
        }
        return d
    }
}
