import SwiftUI
import CoreLocation
import UIKit

struct RootView: View {
    @StateObject private var store = ConfigStore()
    @StateObject private var locator = LocationService()
    @State private var showSettings = false
    @State private var log: [ApiResult] = []
    @State private var status = VehicleStatus.empty
    @State private var expandedActions = false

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
        guard let car = status.coordinate else { return "车位坐标来自快捷指令「查看车辆状态」，在官方 App 里执行" }
        return String(format: "%.5f, %.5f", car.latitude, car.longitude)
    }

    private var primaryActions: [CarAction] {
        [.unlock, .lock, .flash, .find, .status]
    }

    private var secondaryActions: [CarAction] {
        [.windowOpen, .windowClose, .trunkOpen, .trunkClose,
         .climateOn, .climateOff, .engineOn, .engineOff]
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 18) {
                    CarModelView(doors: status.doors,
                                 windows: status.windows,
                                 locked: status.locked ?? true,
                                 paintHex: store.config.paintHex,
                                 rangeText: rangeText,
                                 distanceText: distanceText)

                    metricRow
                    primaryGrid
                    secondaryGrid
                    locationCard
                    bridgeNote
                    logView
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle("帕萨特车控")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(store: store)
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { locator.requestPermission() }
    }

    private var metricRow: some View {
        HStack(spacing: 12) {
            infoTile(title: "剩余续航",
                     value: rangeText,
                     note: "由「查看车辆状态」写入",
                     symbol: "bolt.car.fill")
            infoTile(title: "总里程",
                     value: status.odometerKm.map { "\(Int($0.rounded())) km" } ?? "—",
                     note: "由「查看车辆状态」写入",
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

    private var primaryGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
            ForEach(primaryActions) { action in
                actionButton(action, height: 64, highlight: action == .status)
            }
        }
    }

    private var secondaryGrid: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expandedActions.toggle() }
            } label: {
                HStack {
                    Text("车窗 · 空调 · 尾门 · 引擎").font(.subheadline).bold()
                    Spacer()
                    Image(systemName: expandedActions ? "chevron.up" : "chevron.down")
                        .font(.caption)
                }
                .padding(14)
                .frame(maxWidth: .infinity)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(16)
            }
            .buttonStyle(.plain)

            if expandedActions {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(secondaryActions) { action in
                        actionButton(action, height: 52, highlight: false)
                    }
                }
            }
        }
    }

    private func actionButton(_ action: CarAction, height: CGFloat, highlight: Bool) -> some View {
        Button {
            fire(action)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: action.symbol)
                Text(action.title).font(.headline)
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(16)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(Color.accentColor.opacity(highlight ? 0.35 : 0), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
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

    /// 首次使用说明：官方把签名放在安全芯片里，我们不逆它，改走系统动作。
    private var bridgeNote: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "bolt.badge.checkmark.fill").foregroundColor(.green)
                Text("控车走官方桥接").font(.subheadline).bold()
                Spacer()
                Button("查看清单") { showSettings = true }
                    .font(.caption)
            }
            Text("按钮会调用官方 App 在「快捷指令」里开放的动作（解锁、上锁、闪灯、寻车、车窗、空调、尾门、引擎）。执行时 iOS 会短暂跳到快捷指令，完成后自动回到这里。")
                .font(.caption)
                .foregroundColor(.secondary)
            Text("当前前缀：\(prefixDisplay)　例如解锁需存在快捷指令「\(ShortcutBridge.name(prefix: store.config.shortcutPrefix, action: .unlock))」")
                .font(.caption2)
                .foregroundColor(.secondary)
                .textSelection(.enabled)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var prefixDisplay: String {
        let p = store.config.shortcutPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        return p.isEmpty ? "（无前缀）" : p
    }

    private var logView: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("执行记录").font(.subheadline).bold()
                Spacer()
                if !log.isEmpty {
                    Button("清空") { log.removeAll() }.font(.caption)
                }
            }

            if log.isEmpty {
                Text("按下任意按钮，这里会记录调用了哪条快捷指令。")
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

    private func fire(_ action: CarAction) {
        let shortcutName = ShortcutBridge.name(prefix: store.config.shortcutPrefix, action: action)
        let opened = ShortcutBridge.run(prefix: store.config.shortcutPrefix, action: action)

        // 乐观更新模型姿态：官方动作执行成功与否我们看不到，
        // 这里只做视觉反馈，真实状态仍以官方 App 为准。
        switch action {
        case .unlock:      status.locked = false
        case .lock:        status.locked = true
        case .windowOpen:  status.windows = WindowState(frontLeft: true, frontRight: true,
                                                        rearLeft: true, rearRight: true)
        case .windowClose: status.windows = .closed
        case .trunkOpen:   status.doors.trunk = true
        case .trunkClose:  status.doors.trunk = false
        default: break
        }

        let item = opened
            ? ApiResult(title: shortcutName, status: 0, body: "已跳转快捷指令执行（\(action.officialTitle)）")
            : ApiResult(title: shortcutName, status: -1, body: "无法生成跳转链接，请检查前缀设置")
        log.insert(item, at: 0)
    }
}
