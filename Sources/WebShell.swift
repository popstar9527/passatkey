import SwiftUI
import WebKit

/// 把 `帕萨特随行` 的前端（HTML/CSS/JS）原样跑在 WKWebView 里，
/// 再把它的 `window.PassatNative.call(id, action, params)` 桥到我们自己的
/// mos 登录链和 nokey 车控上。界面是它的，车控和签到走我们自己实测通的接口。
final class ShellCoordinator: NSObject, WKScriptMessageHandler {
    private let store: NokeyStore
    fileprivate weak var web: WKWebView?

    private let autoKey = "svw.passatkey.checkInAuto"
    private let recordKey = "svw.passatkey.checkInRecord"
    private let snapshotKey = "svw.passatkey.lastSnapshot"

    init(store: NokeyStore) {
        self.store = store
    }

    // MARK: - 与网页收发的通道

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any],
              let id = body["id"] as? String,
              let action = body["action"] as? String else { return }
        let params = body["params"] as? [String: Any] ?? [:]
        // 壳活到这一步就算启动成功，把防卡死的标记清掉
        if UserDefaults.standard.bool(forKey: "svw.passatkey.shellBoot") {
            UserDefaults.standard.set(false, forKey: "svw.passatkey.shellBoot")
        }
        Task { [weak self] in
            guard let self else { return }
            await self.run(id: id, action: action, params: params)
        }
    }

    private func send(_ payload: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.fragmentsAllowed]),
              let text = String(data: data, encoding: .utf8) else { return }
        let js = "window.receiveNative(\(text));"
        DispatchQueue.main.async { [weak self] in
            self?.web?.evaluateJavaScript(js) { _, _ in }
        }
    }

    private func reply(_ id: String, ok: Bool, code: String? = nil,
                       message: String? = nil, data: Any? = nil) {
        var payload: [String: Any] = ["id": id, "ok": ok]
        if let code, !code.isEmpty { payload["code"] = code }
        if let message, !message.isEmpty { payload["message"] = message }
        if let data { payload["data"] = data }
        send(payload)
    }

    private func progress(_ id: String, _ stage: String, _ message: String) {
        send(["id": id, "progress": true, "ok": true, "stage": stage, "message": message])
    }

    // MARK: - 凭据读写

    private func credential() async -> NokeyCredential {
        await MainActor.run { store.credential }
    }

    private func update(_ change: (inout NokeyCredential) -> Void) async {
        await MainActor.run {
            var c = store.credential
            change(&c)
            store.credential = c
        }
    }

    // MARK: - 分发

    private func run(id: String, action: String, params: [String: Any]) async {
        do {
            switch action {
            case "state":
                reply(id, ok: true, data: await statePayload())
                // 顺手探一次活：服务端说失效就把「重新验证账号」的表单直接摆出来，
                // 不然界面会一直装作已登录，用户点控车才发现发不出去。
                let probe = await credential()
                if probe.isReady && !(probe.needsRelogin ?? false) {
                    Task { await self.probeAuth() }
                }

            case "sms":
                let mobile = (params["mobile"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                guard mobile.count >= 6 else {
                    return reply(id, ok: false, code: "MOBILE", message: "手机号填得不对")
                }
                _ = try await MosClient.shared.sendSms(mobile: mobile)
                reply(id, ok: true, message: "验证码已发送")

            case "login":
                let mobile = (params["mobile"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let code = (params["smsCode"] as? String ?? "").trimmingCharacters(in: .whitespaces)
                guard mobile.count >= 6, !code.isEmpty else {
                    return reply(id, ok: false, code: "INPUT", message: "请填写手机号和短信验证码")
                }
                progress(id, "preflight", "正在验证账号")
                let (fresh, _) = try await NokeyClient.shared.signIn(mobile: mobile, smsCode: code)
                await MainActor.run { store.credential = fresh }
                reply(id, ok: true, message: "已登录", data: await statePayload())

            case "passwordLogin", "passwordCaptcha", "smsCaptcha":
                reply(id, ok: false, code: "NOT_IMPLEMENTED",
                      message: "这个壳只接了短信验证码登录")

            case "logout":
                await MainActor.run { store.credential = NokeyCredential() }
                UserDefaults.standard.removeObject(forKey: recordKey)
                reply(id, ok: true, data: ["auth": ["accountLoggedIn": false,
                                                    "vehicleConnected": false]])

            case "read", "requestUpdate":
                let cred = await credential()
                guard cred.isReady else {
                    return reply(id, ok: false, code: "NO_ACCOUNT", message: "还没有登录账号")
                }
                guard cred.canControl else {
                    await markRelogin()
                    return reply(id, ok: false, code: "REAUTH",
                                 message: "登录已失效，到「我的」重新验证一次账号",
                                 data: await statePayload())
                }
                progress(id, "preflight", "正在读取车况")
                let state = try await NokeyClient.shared.vehicleState(cred)
                guard state.ok else {
                    let code = String(state.code)
                    if NokeyClient.isAuthExpired(code: state.code, message: state.message) {
                        await markRelogin()
                        return reply(id, ok: false, code: code,
                                     message: "登录已失效，到「我的」重新验证一次账号就能继续控车",
                                     data: await statePayload())
                    }
                    return reply(id, ok: false, code: code,
                                 message: state.message.isEmpty ? "车况没读回来" : state.message)
                }
                if cred.needsRelogin == true { await markRelogin(off: true) }
                var payload = await statePayload()
                payload["snapshot"] = snapshotPayload(reply: state)
                reply(id, ok: true, message: "车况已更新", data: payload)

            case "vehicleCommand":
                try await handleCommand(id: id, params: params)

            case "readCheckIn":
                try await handleCheckIn(id: id, mode: "read")

            case "submitCheckIn", "autoCheckIn":
                try await handleCheckIn(id: id, mode: "submit")

            case "saveCheckInPreference":
                let auto = params["autoEnabled"] as? Bool ?? false
                UserDefaults.standard.set(auto, forKey: autoKey)
                reply(id, ok: true, data: ["checkInPreferences": ["autoEnabled": auto]])

            case "openOfficial":
                let feature = params["feature"] as? String ?? "sign"
                let url = feature == "sign"
                    ? "https://mweb.mos.csvw.com/mos-mweb/app-misc/#/taskCenter?source=sign"
                    : "https://mweb.mos.csvw.com/mos-mweb/app-misc/#/home"
                await MainActor.run {
                    if let u = URL(string: url) { UIApplication.shared.open(u) }
                }
                reply(id, ok: true, message: "已在浏览器打开")

            case "extras", "readIngeek", "readAlerts", "saveAlert", "vehicleRecords",
                 "digitalCommand", "connectDigital", "saveClimateBooking", "changeClimateBooking",
                 "createSharedKey", "changeSharedKey", "prepareFamilyGift",
                 "prepareSmartHomeToggle", "prepareSmartHomeAssociate", "prepareSmartHomeSelectScene",
                 "readSmartHome", "readSmartHomeDevices", "readSmartHomeScenes", "readMapAddresses",
                 "saveSetting", "chooseVehiclePhoto", "restoreVehiclePhoto", "openVehicleMap",
                 "pairStart", "pairStop", "import", "export", "auditData", "auditRefreshRead",
                 "repairVehicleSelection":
                reply(id, ok: false, code: "NOT_IMPLEMENTED",
                      message: "这一版壳只接了登录、车况、上锁解锁和签到，这项还没接")

            default:
                reply(id, ok: false, code: "NOT_IMPLEMENTED",
                      message: "没识别到这项请求：\(action)")
            }
        } catch {
            reply(id, ok: false, code: "ERROR", message: describe(error))
        }
    }

    private func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    /// 服务端说凭据失效了：记住这件事，并把重新登录的入口送到界面上。
    private func markRelogin(off: Bool = false) async {
        await update { $0.needsRelogin = !off }
    }

    /// 静默探活：登录态下请求一次车况，只为确认这组凭据还能不能用。
    private func probeAuth() async {
        let cred = await credential()
        guard cred.isReady else { return }
        guard let reply = try? await NokeyClient.shared.vehicleState(cred) else { return }
        var changed = false
        if NokeyClient.isAuthExpired(code: reply.code, message: reply.message) {
            if cred.needsRelogin != true {
                await markRelogin()
                changed = true
            }
        } else if reply.ok, cred.needsRelogin == true {
            await markRelogin(off: true)
            changed = true
        }
        if changed {
            send(["id": "probe", "ok": true, "data": await statePayload()])
        }
    }

    // MARK: - 车控

    private func handleCommand(id: String, params: [String: Any]) async throws {
        let name = (params["command"] as? String ?? "").lowercased()
        let cred = await credential()
        guard cred.isReady else {
            return reply(id, ok: false, code: "NO_ACCOUNT", message: "还没有登录账号")
        }
        guard cred.canControl else {
            await markRelogin()
            return reply(id, ok: false, code: "REAUTH",
                         message: "登录已失效，到「我的」重新验证一次账号",
                         data: await statePayload())
        }
        let action: CarAction
        switch name {
        case "lock": action = .lock
        case "unlock": action = .unlock
        case "flash", "honk", "find":
            return reply(id, ok: false, code: "NOT_IMPLEMENTED",
                         message: "闪灯鸣笛指令的编码还没摸到，只接了上锁和解锁")
        default:
            return reply(id, ok: false, code: "NOT_IMPLEMENTED", message: "没识别到这条指令")
        }
        progress(id, "preflight", "正在核对车况")
        progress(id, "executing", "正在发送指令")
        let result = try await NokeyClient.shared.remoteCmd(cred, action: action)
        let claim = action == .lock ? "上锁" : "解锁"
        if result.ok {
            if cred.needsRelogin == true { await markRelogin(off: true) }
            reply(id, ok: true, message: "\(claim)指令已送达",
                  data: [String: Any]())
        } else if NokeyClient.isAuthExpired(code: result.code, message: result.message) {
            await markRelogin()
            reply(id, ok: false, code: String(result.code),
                  message: "登录已失效，\(claim)没发出去。到「我的」重新验证一次账号",
                  data: await statePayload())
        } else {
            reply(id, ok: false, code: String(result.code),
                  message: result.message.isEmpty ? "\(claim)没成功" : result.message)
        }
    }

    // MARK: - 签到

    private func handleCheckIn(id: String, mode: String) async throws {
        let cred = await credential()
        guard !cred.mosAccessToken.isEmpty, !cred.mosUserId.isEmpty else {
            return reply(id, ok: false, code: "NO_ACCOUNT", message: "签到要先登录账号")
        }

        let today = Self.todayKey
        if mode == "submit" {
            let cached = cachedCheckIn()
            let data = cached["data"] as? [String: Any]
            let sameDay = (data?["checkedDay"] as? String) == today
            let alreadySigned = sameDay && ((data?["signedToday"] as? Bool) ?? false)
            if !alreadySigned {
                progress(id, "executing", "正在领取今天的 V 豆")
                let sent = try await MosClient.shared.submitSign(token: cred.mosAccessToken,
                                                                 userId: cred.mosUserId)
                if !sent {
                    let record: [String: Any] = [
                        "status": "error", "submittedDay": today,
                        "message": "签到没有回报成功，稍后刷新核对",
                    ]
                    storeCheckIn(record)
                    return reply(id, ok: false, code: "SIGN", message: "签到没有回报成功，稍后刷新核对")
                }
            }
        }

        let info = try? await MosClient.shared.signInfo(token: cred.mosAccessToken,
                                                        userId: cred.mosUserId)
        let beans = try? await MosClient.shared.points(token: cred.mosAccessToken,
                                                       userId: cred.mosUserId)
        var record: [String: Any] = [
            "status": "ok",
            "data": [
                "checkedDay": today,
                "signedToday": info?.signed ?? false,
                "signCount": info?.days ?? 0,
                "availableBeans": beans ?? -1,
                "awardedBeans": 0,
            ],
            "autoAttemptDay": today,
        ]
        if mode == "submit" { record["submittedDay"] = today }
        storeCheckIn(record)
        reply(id, ok: true,
              message: mode == "submit" ? "今日签到完成" : "",
              data: ["checkIn": record])
    }

    private func storeCheckIn(_ record: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: record) else { return }
        UserDefaults.standard.set(data, forKey: recordKey)
    }

    private func cachedCheckIn() -> [String: Any] {
        guard let data = UserDefaults.standard.data(forKey: recordKey),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return ["status": "none"]
        }
        return obj
    }

    static var todayKey: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Shanghai")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    // MARK: - 状态包

    private func statePayload() async -> [String: Any] {
        let cred = await credential()
        let ready = cred.isReady
        let canControl = cred.canControl
        let expired: Bool = {
            guard let at = cred.expireDate else { return false }
            return at < Date()
        }()
        _ = expired
        let phone = cred.mobile ?? ""
        let label: String
        if phone.count >= 7 {
            label = String(phone.prefix(3)) + "****" + String(phone.suffix(4))
        } else {
            label = phone
        }
        let auth: [String: Any] = [
            "accountLoggedIn": ready,
            "vehicleConnected": ready && canControl,
            "vehicleReadable": ready && canControl,
            "requiresReauth": ready && !canControl,
            "phoneLabel": String(label),
            "expiresAt": cred.tokenExpireAt,
            "pairingReady": false,
        ]
        return [
            "auth": auth,
            "version": "1.6.0",
            "snapshot": snapshotPayload(reply: nil),
            "checkIn": cachedCheckIn(),
            "checkInPreferences": ["autoEnabled": UserDefaults.standard.bool(forKey: autoKey)],
            "extras": [String: Any](),
        ]
    }

    /// 车况字段用它的 0x03 编码喂给前端。拿不到的那几项不填，界面会显示未上报。
    /// 传 nil 表示「读上一次缓存」，避免每次重建界面都把车况清空。
    private func snapshotPayload(reply: NokeyReply?) -> [String: Any] {
        if let reply {
            let payload = buildSnapshot(reply: reply)
            if let data = try? JSONSerialization.data(withJSONObject: payload) {
                UserDefaults.standard.set(data, forKey: snapshotKey)
            }
            return payload
        }
        if let data = UserDefaults.standard.data(forKey: snapshotKey),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return obj
        }
        return ["document": ["fields": [Any]()]]
    }

    private func buildSnapshot(reply: NokeyReply) -> [String: Any] {
        let status = VehicleStatusParser.parse(reply.raw)
        var fields: [[String: Any]] = []
        let stamp = ISO8601DateFormatter().string(from: Date())

        func add(_ code: String, _ value: String, _ text: String = "") {
            fields.append(["code": code, "value": value, "textId": text,
                           "attributes": ["tsCarCaptured": stamp]])
        }

        if let v = status.odometerKm { add("0x0101010002", String(format: "%.0f", v)) }
        if let v = status.rangeKm { add("0x0301030005", String(format: "%.0f", v)) }
        if let v = status.locked {
            add("0x0301040001", v ? "1" : "0", v ? "door_locked" : "door_unlocked")
        }
        add("0x0301040002", status.doors.frontLeft ? "1" : "0",
            status.doors.frontLeft ? "door_open" : "door_closed")
        add("0x0301040005", status.doors.rearLeft ? "1" : "0",
            status.doors.rearLeft ? "door_open" : "door_closed")
        add("0x0301040008", status.doors.frontRight ? "1" : "0",
            status.doors.frontRight ? "door_open" : "door_closed")
        add("0x030104000B", status.doors.rearRight ? "1" : "0",
            status.doors.rearRight ? "door_open" : "door_closed")
        add("0x030104000E", status.doors.trunk ? "1" : "0",
            status.doors.trunk ? "door_open" : "door_closed")
        add("0x0301050001", status.windows.frontLeft ? "1" : "0",
            status.windows.frontLeft ? "window_open" : "window_closed")
        add("0x0301050003", status.windows.rearLeft ? "1" : "0",
            status.windows.rearLeft ? "window_open" : "window_closed")
        add("0x0301050005", status.windows.frontRight ? "1" : "0",
            status.windows.frontRight ? "window_open" : "window_closed")
        add("0x0301050007", status.windows.rearRight ? "1" : "0",
            status.windows.rearRight ? "window_open" : "window_closed")

        return ["document": ["fields": fields]]
    }
}

struct WebShellView: UIViewRepresentable {
    let store: NokeyStore

    func makeCoordinator() -> ShellCoordinator { ShellCoordinator(store: store) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // 走自定义 scheme 读本地资源。不用 file://，也就碰不到那几个
        // allowFileAccessFromFileURLs 的私有 KVC key —— 那个写错会直接抛异常闪退。
        if let dir = Self.resourceDir {
            config.setURLSchemeHandler(ShellSchemeHandler(root: dir), forURLScheme: Self.scheme)
        }
        config.userContentController.add(context.coordinator, name: "passat")
        config.userContentController.addUserScript(WKUserScript(source: Self.inject,
                                                               injectionTime: .atDocumentStart,
                                                               forMainFrameOnly: true))

        let web = WKWebView(frame: .zero, configuration: config)
        web.isOpaque = false
        web.backgroundColor = .clear
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.allowsBackForwardNavigationGestures = false
        context.coordinator.web = web

        if let url = URL(string: "\(Self.scheme)://shell/index.html") {
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: ShellCoordinator) {
        // handler 必须先摘掉，否则 webview 还活着而 coordinator 释放后会直接崩。
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: "passat")
        uiView.configuration.userContentController.removeAllUserScripts()
        uiView.stopLoading()
    }

    static let scheme = "passatweb"

    static var resourceDir: URL? {
        if let u = Bundle.main.url(forResource: "index", withExtension: "html",
                                   subdirectory: "WebShell") {
            return u.deletingLastPathComponent()
        }
        if let base = Bundle.main.resourceURL {
            let dir = base.appendingPathComponent("WebShell")
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue {
                return dir
            }
        }
        return nil
    }

    static let inject = """
    window.PassatNative = {
      uiPerformanceTier: function () { return 'high'; },
      call: function (id, action, params) {
        var body = {};
        try { body = params ? JSON.parse(params) : {}; } catch (e) { body = {}; }
        window.webkit.messageHandlers.passat.postMessage(
          { id: id, action: action, params: body });
      }
    };
    """
}

/// 用 `passatweb://shell/xxx` 读包里的 WebShell 目录。
final class ShellSchemeHandler: NSObject, WKURLSchemeHandler {
    private let root: URL

    init(root: URL) {
        self.root = root
    }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        var path = url.path
        if path.isEmpty || path == "/" { path = "/index.html" }
        let file = root.appendingPathComponent(String(path.dropFirst()))

        guard let data = try? Data(contentsOf: file) else {
            let empty = Data()
            let response = URLResponse(url: url, mimeType: "text/plain",
                                       expectedContentLength: 0, textEncodingName: "utf-8")
            task.didReceive(response)
            task.didReceive(empty)
            task.didFinish()
            return
        }
        let mime = Self.mimeType(for: file.pathExtension)
        let text = mime.hasPrefix("text/") || mime.contains("json") || mime.contains("javascript")
        let response = URLResponse(url: url, mimeType: mime,
                                   expectedContentLength: data.count,
                                   textEncodingName: text ? "utf-8" : nil)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}

    static func mimeType(for ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "js", "mjs": return "text/javascript"
        case "json": return "application/json"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "ttf": return "font/ttf"
        case "woff2": return "font/woff2"
        case "txt": return "text/plain"
        default: return "application/octet-stream"
        }
    }
}

/// 壳本身：整屏交给它，右下角留一个很小的小圆点切回原生界面。
struct WebShellScreen: View {
    let store: NokeyStore
    @AppStorage("svw.passatkey.shell") private var useShell = true
    @State private var confirmNative = false
    @State private var slowHint = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            WebShellView(store: store)
                .ignoresSafeArea()
            if slowHint {
                Text("界面还没加载出来？点右下角齿轮切回原生")
                    .font(.system(size: 11))
                    .foregroundColor(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(Color.black.opacity(0.5)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 96)
                    .allowsHitTesting(false)
            }
            Button {
                confirmNative = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.white.opacity(0.4))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Color.black.opacity(0.16)))
            }
            .padding(.trailing, 8)
            .padding(.bottom, 30)
            .confirmationDialog("切回 PassatKey 原生界面？", isPresented: $confirmNative) {
                Button("切回原生") { useShell = false }
                Button("继续用这个界面", role: .cancel) {}
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) { slowHint = true }
        }
    }
}
