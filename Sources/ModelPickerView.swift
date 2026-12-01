import SwiftUI
import UniformTypeIdentifiers

/// 3D 车模管理：导入 / 切换 / 删除模型，切换背景
struct ModelPickerView: View {
    @ObservedObject var store: ModelStore
    @Environment(\.dismiss) private var dismiss

    @State private var importing = false
    @State private var errorText: String?

    var body: some View {
        NavigationView {
            List {
                Section {
                    ForEach(store.models) { entry in
                        Button { store.select(entry) } label: { row(entry) }
                            .buttonStyle(.plain)
                    }
                    .onDelete { offsets in
                        let targets = offsets.compactMap { $0 < store.models.count ? store.models[$0] : nil }
                        targets.forEach { store.remove($0) }
                    }
                } header: {
                    Text("车模")
                } footer: {
                    Text("支持 .glb / .gltf / .usdz / .usdc / .obj / .dae / .scn。导入后自动转向、按最长边缩放到 4.77 m 并贴地居中；左滑可删除。")
                }

                Section {
                    Button {
                        importing = true
                    } label: {
                        Label("从文件导入模型", systemImage: "square.and.arrow.down")
                    }
                } footer: {
                    Text("也可以把模型放进「文件 → 我的 iPhone → 帕萨特车控」，再从上面的入口导入。")
                }

                Section {
                    ForEach(BackdropMode.allCases) { mode in
                        Button { store.setBackdrop(mode) } label: {
                            HStack(spacing: 10) {
                                Image(systemName: mode.symbol)
                                    .frame(width: 22)
                                    .foregroundColor(.accentColor)
                                Text(mode.title)
                                    .foregroundColor(.primary)
                                Spacer()
                                if store.backdrop == mode {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(.accentColor)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } header: {
                    Text("背景")
                } footer: {
                    Text("「卡片渐变」沿用首页卡片底色，其余四种是独立的展台/夜场/车库/影棚环境。")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("3D 车模")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
            .fileImporter(isPresented: $importing,
                          allowedContentTypes: ModelStore.supportedTypes,
                          allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    if store.importFile(from: url) == nil {
                        errorText = "导入失败：文件读不出来，或格式不在支持列表里。"
                    }
                case .failure(let error):
                    errorText = error.localizedDescription
                }
            }
            .alert("导入失败", isPresented: Binding(
                get: { errorText != nil },
                set: { if !$0 { errorText = nil } }
            )) {
                Button("好", role: .cancel) { errorText = nil }
            } message: {
                Text(errorText ?? "")
            }
        }
        .navigationViewStyle(.stack)
    }

    private func row(_ entry: CarModelEntry) -> some View {
        HStack(spacing: 10) {
            Image(systemName: entry.isBuiltin ? "car.fill" : "cube.fill")
                .foregroundColor(entry.isBuiltin ? .accentColor : .secondary)
                .frame(width: 22)

            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text("\(entry.kind.label) · \(entry.sizeText)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }

            Spacer()

            if store.current.id == entry.id {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundColor(.accentColor)
            }
        }
        .contentShape(Rectangle())
    }
}
