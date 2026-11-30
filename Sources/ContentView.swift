import SwiftUI

struct RootView: View {
    @StateObject private var store = ConfigStore()
    @State private var showSettings = false
    @State private var log: [ApiResult] = []
    @State private var busy: String?

    private var actions: [(title: String, symbol: String, path: String)] {
        [
            ("解锁", "lock.open.fill", store.config.unlockPath),
            ("上锁", "lock.fill", store.config.lockPath),
            ("鸣笛", "speaker.wave.3.fill", store.config.hornPath),
            ("闪灯", "light.beacon.max.fill", store.config.flashPath),
            ("空调", "snowflake", store.config.climatePath)
        ]
    }

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                header
                grid
                logView
            }
            .navigationTitle("帕萨特车控")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(store: store)
            }
        }
        .navigationViewStyle(.stack)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.config.vin.isEmpty ? "未填写 VIN" : "VIN \(store.config.vin)")
                .font(.footnote)
                .foregroundColor(.secondary)
            Text(store.config.isReady ? "已配置，可发送指令" : "尚未配置：先填 baseURL 与请求头")
                .font(.caption)
                .foregroundColor(store.config.isReady ? .green : .orange)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(actions, id: \.title) { action in
                Button {
                    run(action.title, path: action.path)
                } label: {
                    HStack(spacing: 8) {
                        if busy == action.title {
                            ProgressView().progressViewStyle(.circular)
                        } else {
                            Image(systemName: action.symbol)
                        }
                        Text(action.title).font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 64)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(16)
                }
                .disabled(busy != nil)
            }
            Button {
                run("车况", path: store.config.statusPath)
            } label: {
                HStack(spacing: 8) {
                    if busy == "车况" {
                        ProgressView().progressViewStyle(.circular)
                    } else {
                        Image(systemName: "car.fill")
                    }
                    Text("查车况").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 64)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(16)
            }
            .disabled(busy != nil)
        }
        .padding(.horizontal, 20)
    }

    private var logView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("返回内容").font(.subheadline).bold()
                Spacer()
                if !log.isEmpty {
                    Button("清空") { log.removeAll() }.font(.caption)
                }
            }
            .padding(.horizontal, 20)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    if log.isEmpty {
                        Text("还没有请求记录。每条指令的 HTTP 状态和返回体会显示在这里，方便判断接口路径和请求头是否抓对了。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    ForEach(log) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.summary)
                                .font(.caption).bold()
                                .foregroundColor(item.ok ? .green : .red)
                            Text(item.body)
                                .font(.system(.caption2, design: .monospaced))
                                .foregroundColor(.secondary)
                                .textSelection(.enabled)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemBackground))
                        .cornerRadius(12)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
            }
        }
        .padding(.top, 16)
    }

    private func run(_ title: String, path: String) {
        busy = title
        let client = SVWClient(config: store.config)
        Task {
            do {
                let result = try await client.call(title: title, path: path)
                await MainActor.run {
                    log.insert(result, at: 0)
                    busy = nil
                }
            } catch {
                await MainActor.run {
                    log.insert(ApiResult(title: title, status: -1, body: error.localizedDescription), at: 0)
                    busy = nil
                }
            }
        }
    }
}