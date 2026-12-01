import SwiftUI
import UIKit

struct SettingsView: View {
    @ObservedObject var store: ConfigStore
    @Environment(\.presentationMode) private var presentationMode
    @State private var draft = EndpointConfig()
    @State private var copied: String?
    private let paintOptions = ["#0B0B0C", "#2A2E33", "#8C8F94", "#B9BEC4", "#123C63", "#6E1B1B", "#1E5A3C"]

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("控车方式"),
                        footer: Text("官方 App 把签名放在安全芯片里，第三方拿不到，所以这里不去复刻它的网络请求，而是调用它开放给系统的动作。每个动作要先在「快捷指令」里建成一条快捷指令，命名规则是 前缀 + 动作名。")) {
                    TextField("快捷指令前缀，例如 PK", text: $draft.shortcutPrefix)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                    HStack {
                        Text("前缀生效后的解锁指令名").font(.caption).foregroundColor(.secondary)
                        Spacer()
                        Text(ShortcutBridge.name(prefix: draft.shortcutPrefix, action: .unlock))
                            .font(.system(.caption, design: .monospaced))
                    }
                }

                Section(header: Text("需要的快捷指令（\(CarAction.allCases.count) 条）"),
                        footer: Text("建法：快捷指令 App → 新建 → 添加操作 → 搜索动作名（带大众图标那条）→ 顶部长按重命名成下表的名字。做完一条就能立刻在首页用。")) {
                    ForEach(CarAction.allCases) { action in
                        HStack(spacing: 10) {
                            Image(systemName: action.symbol).font(.caption)
                                .foregroundColor(.secondary)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(ShortcutBridge.name(prefix: draft.shortcutPrefix, action: action))
                                    .font(.system(.footnote, design: .monospaced))
                                Text("官方动作：\(action.officialTitle)")
                                    .font(.caption2).foregroundColor(.secondary)
                            }
                            Spacer()
                            Button {
                                UIPasteboard.general.string = ShortcutBridge.name(prefix: draft.shortcutPrefix, action: action)
                                copied = action.rawValue
                            } label: {
                                Image(systemName: copied == action.rawValue ? "checkmark" : "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.vertical, 2)
                    }
                }

                Section(header: Text("批量导入"),
                        footer: Text("想省事的话，把这一整段复制到「备忘录」或发到电脑，我这边也可以按这个命名帮你生成可导入的快捷指令文件。")) {
                    Button {
                        let text = CarAction.allCases
                            .map { "\(ShortcutBridge.name(prefix: draft.shortcutPrefix, action: $0))  ← \($0.officialTitle)" }
                            .joined(separator: "\n")
                        UIPasteboard.general.string = text
                        copied = "all"
                    } label: {
                        Label(copied == "all" ? "已复制全部名称" : "复制全部名称", systemImage: "list.bullet.clipboard")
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
}
