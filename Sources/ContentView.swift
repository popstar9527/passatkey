import SwiftUI
import CoreLocation
import UIKit

struct RootView: View {
    @StateObject private var store = ConfigStore()
    @StateObject private var nokey = NokeyStore()
    @StateObject private var locator = LocationService()
    @State private var showSettings = false
    @State private var log: [ApiResult] = []
    @State private var status = VehicleStatus.empty
    @State private var expandedActions = false
    @State private var busy: CarAction?
    @State private var online: Int?
    @State private var lastTalk: Date?
    @State private var showLogin = false
    @State private var vehicles: [VehicleSummary] = []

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

    private var onlineText: String {
        guard let online else { return "未知" }
        return online == 1 ? "在线" : "休眠"
    }

    private var lastTalkText: String {
        guard let lastTalk else { return "还没连过钥匙服务器" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return "上次通信 " + f.string(from: lastTalk)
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
                    linkCard
                    logView
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .navigationTitle("帕萨特车控")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    if !nokey.credential.isReady {
                        Button("登录") { showLogin = true }
                            .font(.headline)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showSettings = true } label: {
                        Image(systemName: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView(store: store, nokey: nokey)
            }
            .sheet(isPresented: $showLogin) {
                LoginView(nokey: nokey) { cred, cars in
                    vehicles = cars
                    refreshState()
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear { locator.requestPermission() }
    }

    private var metricRow: some View {
        HStack(spacing: 12) {
            infoTile(title: "车辆状态",
                     value: onlineText,
                     note: lastTalkText,
                     symbol: online == 1 ? "wifi" : "moon.zzz.fill")
            infoTile(title: "总里程",
                     value: status.odometerKm.map { "\(Int($0.rounded())) km" } ?? "—",
                     note: "钥匙服务器",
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
                if busy == action {
                    ProgressView().scaleEffect(0.7)
                } else {
                    Image(systemName: action.symbol)
                }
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
        .disabled(busy != nil)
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

    private var coordinateText: String {
        guard let car = status.coordinate else { return "车位坐标来自「查车况」，车在休眠时取不到" }
        return String(format: "%.5f, %.5f", car.latitude, car.longitude)
    }

    private var locatorNote: String {
        switch locator.authorization {
        case .authorizedAlways, .authorizedWhenInUse: return "定位已开启"
        case .denied, .restricted: return "定位未授权"
        default: return "尚未授权定位"
        }
    }

    /// 账号与车辆：登录后自动带出账号下的车，换车只重登一次。
    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: nokey.credential.isReady
                      ? "person.crop.circle.badge.checkmark"
                      : "person.crop.circle.badge.exclamationmark")
                    .foregroundColor(nokey.credential.isReady ? .green : .orange)
                Text(nokey.credential.isReady ? "已登录上汽大众账号" : "还没登录")
                    .font(.subheadline).bold()
                Spacer()
                Button(nokey.credential.isReady ? "换账号" : "去登录") { showLogin = true }
                    .font(.caption)
                Button("凭据") { showSettings = true }
                    .font(.caption)
            }

            if nokey.credential.isReady {
                if !vehicles.isEmpty {
                    Menu {
                        ForEach(vehicles) { v in
                            Button {
                                select(v)
                            } label: {
                                Text("\(v.name)　\(v.modelName)")
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(currentVehicleText)
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                        .font(.footnote)
                    }
                } else {
                    Text(currentVehicleText).font(.footnote)
                }

                Text("车号 \(nokey.credential.sn)　指令 \(nokey.credential.commands.count)/\(CarAction.allCases.count) 条已配")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
                if let expire = nokey.credential.expireDate {
                    Text("凭据有效至 " + Self.dateText(expire))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            } else {
                Text("用手机号收短信验证码登录，登录后自动拿到车控凭据和账号下的车。以后换车不用改代码，重新登录一次就行。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemBackground))
        .cornerRadius(16)
    }

    private var currentVehicleText: String {
        let name = nokey.credential.vehicleName.isEmpty ? "我的车" : nokey.credential.vehicleName
        let model = nokey.credential.vehicleModelName
        return model.isEmpty ? name : "\(name) · \(model)"
    }

    private static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func select(_ vehicle: VehicleSummary) {
        var cred = nokey.credential
        cred.sn = vehicle.sn
        cred.vehicleName = vehicle.name
        cred.vehicleModelName = vehicle.modelName
        nokey.credential = cred
        refreshState()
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
                Text("按下按钮，这里会记录服务器返回的结果。")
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

    private func push(_ item: ApiResult) {
        DispatchQueue.main.async {
            log.insert(item, at: 0)
            if log.count > 20 { log.removeLast(log.count - 20) }
        }
    }

    private func fire(_ action: CarAction) {
        let cred = nokey.credential
        if action == .status {
            refreshState()
            return
        }
        guard busy == nil else { return }
        if !cred.isReady {
            push(ApiResult(title: action.title, status: 999, body: "还没登录，先在首页用手机号登录一次"))
            return
        }
        if (cred.commands[action.rawValue] ?? "").isEmpty {
            push(ApiResult(title: action.title,
                           status: 999,
                           body: "这条指令的编码还没确认，等抓到官方 App 的一次请求后填进设置。"))
            return
        }
        busy = action

        Task {
            do {
                let reply = try await NokeyClient.shared.remoteCmd(cred, action: action)
                await MainActor.run {
                    busy = nil
                    lastTalk = Date()
                    switch action {
                    case .unlock: status.locked = false
                    case .lock: status.locked = true
                    case .windowOpen: status.windows = WindowState(frontLeft: true, frontRight: true,
                                                                   rearLeft: true, rearRight: true)
                    case .windowClose: status.windows = .closed
                    case .trunkOpen: status.doors.trunk = true
                    case .trunkClose: status.doors.trunk = false
                    default: break
                    }
                }
                push(ApiResult(title: action.title,
                               status: reply.code,
                               body: reply.ok ? "服务器已受理（\(reply.message)）" : "\(reply.code) · \(reply.message)"))
            } catch {
                await MainActor.run { busy = nil }
                push(ApiResult(title: action.title, status: 998, body: error.localizedDescription))
            }
        }
    }

    private func refreshState() {
        guard busy == nil else { return }
        guard nokey.credential.isReady, !nokey.credential.sn.isEmpty else { return }
        busy = .status
        let cred = nokey.credential
        Task {
            do {
                let reply = try await NokeyClient.shared.vehicleState(cred)
                await MainActor.run {
                    busy = nil
                    online = reply.onlineStatus
                    lastTalk = Date()
                }
                push(ApiResult(title: "查车况",
                               status: reply.code,
                               body: reply.ok
                                   ? "在线状态 \(reply.onlineStatus ?? -1)，车窗/门锁数据解析待接入"
                                   : "\(reply.code) · \(reply.message)"))
            } catch {
                await MainActor.run { busy = nil }
                push(ApiResult(title: "查车况", status: 998, body: error.localizedDescription))
            }
        }
    }
}
