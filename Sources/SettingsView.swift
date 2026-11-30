import SwiftUI

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft = EndpointConfig()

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