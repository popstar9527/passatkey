import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft = EndpointConfig()
    private let paintOptions = ["#0B0B0C", "#2A2E33", "#8C8F94", "#B9BEC4", "#123C63", "#6E1B1B", "#1E5A3C"]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("接口地址")) {
                    TextField("https://抓包看到的域名", text: $draft.baseURL)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                    TextField("VIN（17 位车架号）", text: $draft.vin)
                        .autocapitalization(.allCharacters)
                        .disableAutocorrection(true)
                }

                Section(header: Text("请求头（整段粘贴）"),
                        footer: Text("从 Reqable / Charles 复制抓到的请求头，整段贴进来即可，Host 行会被自动忽略。")) {
                    TextEditor(text: $draft.headersText)
                        .frame(minHeight: 180)
                        .font(.system(.caption, design: .monospaced))
                }

                Section(header: Text("各指令的接口路径"),
                        footer: Text("填抓包得到的 path，例如 /api/xxx/remote/unlock。留空表示该按钮暂不可用。")) {
                    pathField("车况查询", text: $draft.statusPath)
                    pathField("解锁", text: $draft.unlockPath)
                    pathField("上锁", text: $draft.lockPath)
                    pathField("鸣笛", text: $draft.hornPath)
                    pathField("闪灯", text: $draft.flashPath)
                    pathField("空调", text: $draft.climatePath)
                }

                Section(header: Text("登录接口"),
                        footer: Text("抓包「上汽大众超级APP」的登录过程，把发送验证码、校验验证码两个 path 填进来；tokenKeyPath 是 token 在返回 JSON 里的位置，例如 data.accessToken。")) {
                    pathField("发送验证码 path", text: $draft.smsSendPath)
                    pathField("校验验证码 path", text: $draft.smsVerifyPath)
                    pathField("token 所在字段", text: $draft.tokenKeyPath)
                    pathField("token 请求头名", text: $draft.tokenHeaderName)
                    pathField("token 前缀（如 Bearer ）", text: $draft.tokenHeaderPrefix)
                    pathField("网页登录地址", text: $draft.webLoginURL)
                }

                Section(header: Text("车模车衣"),
                        footer: Text("选一个颜色，首页 3D 车模立刻换漆。抓包到车身颜色字段后也可以自动同步。")) {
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

                Section(header: Text("当前凭据")) {
                    if store.config.token.isEmpty && store.config.headersText.isEmpty {
                        Text("尚未登录，也还没有粘贴请求头").font(.caption).foregroundColor(.secondary)
                    } else {
                        Text(store.config.token.isEmpty ? "请求头方式" : "token 方式")
                            .font(.caption)
                        Text(store.config.token.isEmpty ? "已保存抓包请求头" : "token：\(store.config.token.prefix(10))…")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    Button("保存") {
                        store.config = draft
                        presentationMode.wrappedValue.dismiss()
                    }
                    Button("从当前配置重新载入") {
                        draft = store.config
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
            .onAppear { draft = store.config }
        }
        .navigationViewStyle(.stack)
    }

    private func pathField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundColor(.secondary)
            TextField("/api/...", text: text)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .font(.system(.footnote, design: .monospaced))
        }
    }
}