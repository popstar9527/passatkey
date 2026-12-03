import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var nokey: NokeyStore
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft = EndpointConfig()
    @State private var cred = NokeyCredential()
    @State private var copied: String?
    @AppStorage("svw.passatkey.orbitModel") private var useOrbitModel = false
    @AppStorage("svw.passatkey.showHero") private var showHero = false
    @AppStorage("svw.passatkey.compact") private var compactMode = false
    @AppStorage("svw.passatkey.autoSign") private var autoSign = true
    @AppStorage("svw.passatkey.orbitStage") private var orbitStage = ""
    @AppStorage("svw.passatkey.bgRefresh") private var bgRefresh = true
    @AppStorage("svw.passatkey.bgLast") private var bgLast = 0.0
    @State private var pulling = false
    @State private var pullNote: String?
    private let paintOptions = ["#0B0B0C", "#2A2E33", "#8C8F94", "#B9BEC4", "#123C63", "#6E1B1B", "#1E5A3C"]

    private var knownCount: Int { cred.commands.filter { !$0.value.isEmpty }.count }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("数字钥匙"),
                        footer: Text("车上的数字钥匙走蓝牙，账号里「银基数字钥匙」这项服务已经是开通状态。这里先把 BLE 部分接上：扫到车、把服务与特征列出来、把通知数据按 hex 记下来，拿到真实结构之后再补认证与开锁。")) {
                    NavigationLink(destination: BleKeyView()) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("蓝牙钥匙")
                            Text("扫描附近设备、列出服务与特征")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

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

                Section(header: Text("页面"),
                        footer: Text("精简模式只留四颗常用按钮和签到卡，3D 车模、车况四宫格、更多功能都收起来。")) {
                    Toggle(isOn: $compactMode) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("精简模式")
                            Text("只要车控和签到")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section(header: Text("3D 车模"),
                        footer: Text(orbitStage.isEmpty ? "默认就是 ID-Control 那台带关节的 Passat B8。关掉会退回保守的那套网格。" : "上次车模构建停在：\(orbitStage)")) {
                    Toggle(isOn: $showHero) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("在主界面显示车模")
                            Text("关掉后首页省掉那 300 点高度，直接进主控卡")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    if showHero {
                        Toggle(isOn: $useOrbitModel) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("带关节的 Passat B8")
                                Text("27 万面、24 张贴图，四门、引擎盖、尾门各自转动")
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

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

                Section(header: Text("指令编码（\(knownCount)/\(CarAction.allCases.count) 条已填）"),
                        footer: Text(pullNote ?? "服务端只认 commandValue，commandName 只是个标签。登录后会自动向服务端要一次能力表，能给几条补几条；已实测解锁 AQEB、上锁 AQEA。剩下的也可以手动填。")) {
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
                    ForEach(CarAction.allCases) { action in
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

                Section(header: Text("车模车衣"),
                        footer: Text("选一个颜色，首页 3D 车模立刻换漆。")) {
                    HStack(spacing: 12) {
                        ForEach(paintOptions, id: \.self) { hex in
                            Button {
                                draft.paintHex = hex
                            } label: {
                                Circle()
                                    .fill(Color(uiColor: UIColor(hex: hex) ?? .gray))
                                    .frame(width: 30, height: 30)
                                    .overlay(
                                        Circle().stroke(Color.primary,
                                                        lineWidth: draft.paintHex.uppercased() == hex ? 2 : 0)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 4)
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
