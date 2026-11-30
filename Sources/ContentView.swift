import SwiftUI
import CoreLocation
import UIKit

struct RootView: View {
    @StateObject private var store = ConfigStore()
    @StateObject private var locator = LocationService()
    @State private var showSettings = false
    @State private var showLogin = false
    @State private var log: [ApiResult] = []
    @State private var busy: String?
    @State private var status = VehicleStatus.empty

    private var rangeText: String {
        guard let km = status.rangeKm else { return "—" }
        return "\(Int(km.rounded())) km"
    }

    private var distanceText: String {
        guard let car = status.coordinate, let me = locator.location else { return "—" }
        let meters = CLLocation(latitude: car.latitude, longitude: car.longitude).distance(from: me)
        if meters < 1000 { return String(format: "%.0f m", meters) }
        return String(format: "%.1f km", meters / 1000)
    }

    private var coordinateText: String {
        guard let car = status.coordinate else { return "未解析到车位坐标" }
        return String(format: "%.5f, %.5f", car.latitude, car.longitude)
    }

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
            ScrollView {
                VStack(spacing: 18) {
                    if !store.config.isLoggedIn {
                        loginBanner
                    }

                    CarModelView(doors: status.doors,
                                 windows: status.windows,
                                 locked: status.locked ?? true,
                                 paintHex: store.config.paintHex,
                                 rangeText: rangeText,
                                 distanceText: distanceText)

                    metricRow
                    grid
                    locationCard
                    logView
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle("帕萨特车控")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button { showLogin = true } label: {
                        Image(systemName: store.config.isLoggedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.exclamationmark")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(store: store)
            }
            .sheet(isPresented: $showLogin) {
                LoginView(store: store)
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { locator.requestPermission() }
    }

    private var loginBanner: some View {
        Button { showLogin = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.badge.key.fill")
                VStack(alignment: .leading, spacing: 2) {
                    Text("未登录").font(.subheadline).bold()
                    Text("用上汽大众账号登录，登录后即可直接控车").font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundColor(.secondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(16)
        }
        .buttonStyle(.plain)
    }

    private var metricRow: some View {
        HStack(spacing: 12) {
            infoTile(title: "剩余续航",
                     value: rangeText,
                     note: status.rangeKm == nil ? "车况返回后自动解析" : "来自车况接口",
                     symbol: "bolt.car.fill")
            infoTile(title: "总里程",
                     value: status.odometerKm.map { "\(Int($0.rounded())) km" } ?? "—",
                     note: store.config.isReady ? "来自车况接口" : "先完成配置",
                     symbol: "gauge.medium")
        }
    }

    private func infoTile(title: String, value: String, note: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.caption)
                Text(title).font(.caption)
            }
            .foregroundColor(.secondary)
            Text(value).font(.system(size: 22, weight: .semibold, design: .rounded))
            Text(note).font(.caption2).foregroundColor(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(actions, id: \.title) { action in
                Button { run(action.title, path: action.path) } label: {
                    HStack(spacing: 8) {
                        if busy == action.title {
                            ProgressView()
                        } else {
                            Image(systemName: action.symbol)
                        }
                        Text(action.title).font(.headline)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 60)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(16)
                }
                .disabled(busy != nil)
            }
            Button { run("车况", path: store.config.statusPath) } label: {
                HStack(spacing: 8) {
                    if busy == "车况" {
                        ProgressView()
                    } else {
                        Image(systemName: "car.fill")
                    }
                    Text("查车况").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(16)
            }
            .disabled(busy != nil)
        }
    }

    private var locationCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "location.fill").foregroundColor(.blue)
                Text("车辆定位").font(.subheadline).bold()
                Spacer()
                Text(locatorNote).font(.caption2).foregroundColor(.secondary)
            }

            Text(coordinateText)
                .font(.system(.footnote, design: .monospaced))
                .foregroundColor(.secondary)
                .textSelection(.enabled)

            HStack(spacing: 10) {
                Text("距你 \(distanceText)")
                    .font(.footnote)
                    .foregroundColor(.secondary)

                Spacer()

                if locator.authorization == .notDetermined {
                    Button("允许定位") { locator.requestPermission() }
                        .font(.footnote)
                }

                if status.coordinate != nil {
                    Button {
                        openInMaps()
                    } label: {
                        Label("地图", systemImage: "map.fill")
                            .font(.footnote)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var locatorNote: String {
        switch locator.authorization {
        case .authorizedAlways, .authorizedWhenInUse: return "定位已开启"
        case .denied, .restricted: return "定位未授权"
        default: return "尚未授权定位"
        }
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

            if log.isEmpty {
                Text("还没有请求记录。每条指令的 HTTP 状态和返回体会显示在这里，剩余续航与坐标就是从这些返回体里自动解析出来的。")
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
    }

    private func openInMaps() {
        guard let car = status.coordinate else { return }
        let url = URL(string: "http://maps.apple.com/?ll=\(car.latitude),\(car.longitude)&q=%E8%BD%A6%E4%BD%8D")
        if let url { UIApplication.shared.open(url) }
    }

    private func run(_ title: String, path: String) {
        busy = title
        let client = SVWClient(config: store.config)
        Task {
            do {
                let result = try await client.call(title: title, path: path)
                await MainActor.run {
                    log.insert(result, at: 0)
                    mergeStatus(from: result.body)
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

    private func mergeStatus(from body: String) {
        let parsed = VehicleStatusParser.parse(body)
        if let v = parsed.rangeKm { status.rangeKm = v }
        if let v = parsed.odometerKm { status.odometerKm = v }
        if let v = parsed.locked { status.locked = v }
        status.doors = parsed.doors
        status.windows = parsed.windows
        if let v = parsed.latitude { status.latitude = v }
        if let v = parsed.longitude { status.longitude = v }
    }
}
