import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var nokey: NokeyStore
    var onOpenLog: () -> Void = {}
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft = EndpointConfig()
    @State private var cred = NokeyCredential()
    @State private var showAdvanced = false
    @State private var advancedTaps = 0
    @State private var advancedTimer: DispatchWorkItem?
    @State private var copied: String?
    @AppStorage("svw.passatkey.showHero") private var showHero = true
    @AppStorage("svw.passatkey.autoSign") private var autoSign = true
    @AppStorage("svw.passatkey.bgRefresh") private var bgRefresh = true
    @AppStorage("svw.passatkey.bgLast") private var bgLast = 0.0
    @AppStorage("svw.passatkey.autoRefresh") private var autoRefresh = true
    @AppStorage("svw.passatkey.hero3D") private var hero3D = false
    @State private var pulling = false
    @State private var pullNote: String?
    @State private var checking = false
    @State private var latestVersion: String?
    @State private var latestURL: String?
    @State private var updateNote: String?

    /// 高级设置不摆在明面上：1.2 秒内连点三次才展开。
    /// 展开后再点一下直接收起，不用再点三次。
    private func advancedTap() {
        if showAdvanced {
            withAnimation { showAdvanced = false }
            advancedTaps = 0
            advancedTimer?.cancel()
            return
        }
        Haptics.tap()
        advancedTaps += 1
        advancedTimer?.cancel()
        let work = DispatchWorkItem { advancedTaps = 0 }
        advancedTimer = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
        if advancedTaps >= 3 {
            advancedTimer?.cancel()
            advancedTaps = 0
            Haptics.success()
            withAnimation { showAdvanced = true }
        }
    }

    /// 「查车况」走的是 getVehicleState，不是指令，别混进编码表里
    private var commandCases: [CarAction] { CarAction.allCases.filter { $0 != .status } }

    private var knownCount: Int {
        commandCases.filter { !(cred.commands[$0.rawValue] ?? "").isEmpty }.count
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("后台"),
                        footer: Text("何时唤醒由 iOS 按你的使用习惯决定，不保证准点。后台只做两件事：核对一次车况、当天还没签就补一次签到。凭据失效后后台就停手，等你在前台重新登录。")) {
                    Toggle(isOn: $bgRefresh) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("后台自动刷新")
                            Text("退到后台后预约一次唤醒")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    Toggle(isOn: $autoSign) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("每日自动签到")
                            Text("前台打开、后台唤醒都会补一次，当天只领一次")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    Toggle(isOn: $autoRefresh) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("前台自动刷新车况")
                            Text("打开 App 刷一次，前台每 5 秒刷一次，切回前台立刻再刷")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    HStack {
                        Text("上次后台运行").font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Text(bgLast > 0
                             ? Date(timeIntervalSince1970: bgLast).formatted(date: .numeric, time: .shortened)
                             : "还没跑过")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Section(header: Text("版本"), footer: Text(updateFooter)) {
                    HStack {
                        Text("当前版本")
                        Spacer()
                        Text(Self.appVersion)
                            .font(.system(.footnote, design: .monospaced))
                            .foregroundColor(.secondary)
                    }
                    Button {
                        checkUpdate()
                    } label: {
                        HStack {
                            Label(checking ? "正在查…" : "检查更新",
                                  systemImage: "arrow.triangle.2.circlepath")
                            Spacer()
                            if checking {
                                ProgressView().scaleEffect(0.7)
                            } else if let v = latestVersion, Self.isNewer(v, than: Self.appVersion) {
                                Text("v\(v)")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundColor(.orange)
                            }
                        }
                    }
                    .disabled(checking)

                    if let v = latestVersion,
                       Self.isNewer(v, than: Self.appVersion),
                       let link = latestURL {
                        Button {
                            install(link)
                        } label: {
                            HStack {
                                Label("下载并安装 v\(v)", systemImage: "square.and.arrow.down")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                Section(header: Text("车辆动画"),
                        footer: Text("2D 是纯 SwiftUI 画的俯视车，秒开不占内存；3D 是真车网格，四门绕铰链外摆、车窗真的往下沉，代价是首页首次渲染多等一秒左右。")) {
                    Toggle(isOn: $showHero) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("在主界面显示车辆动画")
                            Text("关掉后首页省掉这块高度，直接进主控卡")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    Picker(selection: $hero3D) {
                        Text("2D 俯视车").tag(false)
                        Text("3D 真车模型").tag(true)
                    } label: {
                        Text("车模样式")
                    }
                    .pickerStyle(.segmented)
                    .disabled(!showHero)
                    .opacity(showHero ? 1 : 0.45)
                }

                Section {
                    Button {
                        advancedTap()
                    } label: {
                        HStack {
                            Label("高级设置", systemImage: "slider.horizontal.3")
                            Spacer()
                            Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                    if showAdvanced {
                        Button { onOpenLog() } label: {
                            HStack {
                                Label("执行记录", systemImage: "list.bullet.rectangle")
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                } footer: {
                    Text("钥匙服务器、指令编码、执行记录都收在这里。1.2 秒内连续点三次才展开，免得误触；展开后再点一下收起。")
                }

                if showAdvanced {
                Section(header: Text("钥匙服务器"),
                        footer: Text("平时不用管这里：首页用手机号登录后，signKey、令牌、车号会自动写进来。只有凭据过期又暂时不想重登，才需要手动改。")) {
                    HStack {
                        Text("车号").font(.caption).foregroundColor(.secondary)
                        TextField("sn", text: $cred.sn)
                            .font(.system(.footnote, design: .monospaced))
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                    }
                    labeledField("signKey", text: $cred.signKey)
                    labeledField("accessToken", text: $cred.accessToken)
                    labeledField("ticket", text: $cred.ticket)
                    labeledField("userId", text: $cred.userId)
                    labeledField("deviceId", text: $cred.deviceId)
                    HStack {
                        Text("车辆").font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Text(cred.vehicleModelName.isEmpty ? (cred.vehicleName.isEmpty ? "未绑定" : cred.vehicleName)
                             : "\(cred.vehicleName)　\(cred.vehicleModelName)")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    if let expire = cred.expireDate {
                        HStack {
                            Text("凭据到期").font(.caption).foregroundColor(.secondary)
                            Spacer()
                            Text(expire.formatted(date: .numeric, time: .shortened))
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    HStack {
                        Text("状态").font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Text(cred.isReady ? (cred.canControl ? "凭据完整" : "登录已失效，要重登") : "缺字段")
                            .font(.caption)
                            .foregroundColor(cred.canControl ? .green : .orange)
                    }
                    Button {
                        // 清掉旧凭据的失效标记，回登录页重新走一遍短信验证
                        var fresh = NokeyCredential()
                        fresh.commands = cred.commands
                        fresh.baseURL = cred.baseURL
                        fresh.appId = cred.appId
                        fresh.deviceId = cred.deviceId
                        fresh.sn = cred.sn
                        fresh.vehicleName = cred.vehicleName
                        fresh.vehicleModelName = cred.vehicleModelName
                        nokey.credential = fresh
                        presentationMode.wrappedValue.dismiss()
                    } label: {
                        Text(cred.isReady ? "退出账号，重新登录" : "还没登录过")
                            .font(.footnote.weight(.semibold))
                            .foregroundColor(.orange)
                    }
                    .disabled(!cred.isReady)
                }

                Section(header: Text("指令编码（\(knownCount)/\(commandCases.count) 条已填）"),
                        footer: Text(pullNote ?? "码是 3 字节 [功能域][0x01][值]。实车已标定：0x01 锁、0x02 车窗、0x04 寻车、0x05 空调、0x06 尾门、0x07 快速制冷制热、0x08 引擎。剩下 0x03（第二组车窗）、0x0a、0x0b（实测无反应）、0x0d、0x0e、0x0f 还没对上功能，闪灯/座椅加热/方向盘加热就在这几个里面，试出来填上即可。")) {
                    Button {
                        pullCommands()
                    } label: {
                        HStack {
                            Text(pulling ? "正在拉…" : "从服务端重新拉一次")
                                .font(.footnote.weight(.semibold))
                            Spacer()
                            Image(systemName: "arrow.down.circle")
                                .font(.footnote)
                        }
                    }
                    .disabled(pulling || !nokey.credential.canControl)
                    ForEach(commandCases) { action in
                        HStack(spacing: 10) {
                            Image(systemName: action.symbol).font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 20)
                            Text(action.title).font(.footnote).frame(width: 84, alignment: .leading)
                            TextField("未填", text: Binding(
                                get: { cred.commands[action.rawValue] ?? "" },
                                set: { cred.commands[action.rawValue] = $0 }
                            ))
                            .font(.system(.footnote, design: .monospaced))
                            .multilineTextAlignment(.trailing)
                            .autocapitalization(.allCharacters)
                            .disableAutocorrection(true)
                        }
                    }
                }

                }

                Section {
                    Button("保存") {
                        store.config = draft
                        nokey.credential = cred
                        presentationMode.wrappedValue.dismiss()
                    }
                    Button("从当前配置重新载入") {
                        draft = store.config
                        cred = nokey.credential
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                draft = store.config
                cred = nokey.credential
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: 版本与更新

    private static var appVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "—"
    }

    /// 逐段比数字：1.10.10 必须大于 1.10.9，按字符串比会错
    private static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    private var updateFooter: String {
        if checking { return "正在问 GitHub 有没有新包…" }
        if let note = updateNote { return note }
        return "查的是 GitHub 上的最新 Release。点「下载并安装」会跳系统浏览器下载 IPA，下完在「文件」里用巨魔（TrollStore）打开安装。"
    }

    private func checkUpdate() {
        guard !checking else { return }
        Haptics.tap()
        self.checking = true
        self.updateNote = nil
        guard let url = URL(string: "https://api.github.com/repos/popstar9527/passatkey/releases/latest") else {
            self.checking = false
            self.updateNote = "地址写错了"
            return
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("PassatKey", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: req) { data, _, error in
            DispatchQueue.main.async {
                self.checking = false
                guard let data = data,
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let tag = obj["tag_name"] as? String else {
                    self.updateNote = error == nil
                        ? "GitHub 没给正常回包"
                        : "连不上 GitHub，检查一下网络或代理"
                    return
                }
                let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                self.latestVersion = v
                if let assets = obj["assets"] as? [[String: Any]],
                   let ipa = assets.first(where: {
                       ($0["name"] as? String)?.lowercased().hasSuffix(".ipa") == true
                   }),
                   let link = ipa["browser_download_url"] as? String {
                    self.latestURL = link
                } else {
                    self.latestURL = "https://github.com/popstar9527/passatkey/releases/tag/\(tag)"
                }
                let fresh = Self.isNewer(v, than: Self.appVersion)
                self.updateNote = fresh
                    ? "发现 v\(v)，你现在是 \(Self.appVersion)"
                    : "已是最新（v\(v)）"
                if fresh { Haptics.success() }
            }
        }.resume()
    }

    /// 交给系统浏览器下载。不碰自定义 scheme：apple-magnifier 在有些机器上被
    /// 系统「放大镜」抢走了，点下去会跳出相机取景，跟装包一点关系都没有。
    private func install(_ link: String) {
        Haptics.tap()
        guard let url = URL(string: link) else {
            self.updateNote = "下载地址不对：\(link)"
            return
        }
        UIApplication.shared.open(url, options: [:]) { ok in
            if !ok {
                DispatchQueue.main.async { self.updateNote = "打不开浏览器，手动复制地址去下载" }
            }
        }
    }

    /// 主动向服务端要一次控车能力表，能解析出 commandValue 就补进凭据。
    private func pullCommands() {
        guard !pulling else { return }
        pulling = true
        pullNote = "正在向服务端要能力表…"
        let current = nokey.credential
        Task {
            let limits = await NokeyClient.shared.commandLimits(current)
            await MainActor.run {
                pulling = false
                guard let limits else {
                    pullNote = "这几个接口都没通，可能还是凭据的问题"
                    return
                }
                var copy = nokey.credential
                copy.commandLimitsRaw = limits.raw
                for (k, v) in limits.commands { copy.commands[k] = v }
                nokey.credential = copy
                cred = copy
                if limits.commands.isEmpty {
                    pullNote = "接口通了，但返回里没有 commandValue，原文已存下来"
                } else {
                    let names = limits.commands.keys.sorted().joined(separator: "、")
                    pullNote = "补进 \(limits.commands.count) 条：\(names)"
                }
            }
        }
    }

    private func labeledField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField(title, text: text)
                .font(.system(.footnote, design: .monospaced))
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }
        .padding(.vertical, 2)
    }
}
