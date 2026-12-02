import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @ObservedObject var nokey: NokeyStore
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft = EndpointConfig()
    @State private var cred = NokeyCredential()
    @State private var copied: String?
    private let paintOptions = ["#0B0B0C", "#2A2E33", "#8C8F94", "#B9BEC4", "#123C63", "#6E1B1B", "#1E5A3C"]

    private var knownCount: Int { cred.commands.filter { !$0.value.isEmpty }.count }

    var body: some View {
        NavigationView {
            Form {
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
                        Text(cred.isReady ? "凭据完整" : "缺字段")
                            .font(.caption)
                            .foregroundColor(cred.isReady ? .green : .orange)
                    }
                }

                Section(header: Text("指令编码（\(knownCount)/\(CarAction.allCases.count) 条已填）"),
                        footer: Text("服务端只认 commandValue，commandName 只是个标签。已实测：解锁 AQEB、上锁 AQEA。其余动作需要在官方 App 里点一次、抓一次请求，把抓到的 commandValue 填进来。")) {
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
