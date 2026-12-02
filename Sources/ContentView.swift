import SwiftUI
import CoreLocation
import MapKit
import UIKit

struct RootView: View {
    @StateObject private var store = ConfigStore()
    @StateObject private var nokey: NokeyStore
    @StateObject private var locator = LocationService()

    /// 允许外部把同一个 NokeyStore 传进来，避免壳界面和原生界面各存一份凭据。
    init(nokey: NokeyStore? = nil) {
        _nokey = StateObject(wrappedValue: nokey ?? .shared)
    }

    @State private var showSettings = false
    @State private var showLogin = false
    @State private var tab = 0
    @State private var log: [ApiResult] = []
    @State private var status = VehicleStatus.empty
    @State private var expandedActions = false
    @State private var busy: CarAction?
    @State private var online: Int?
    @State private var lastTalk: Date?
    @State private var vehicles: [VehicleSummary] = []
    @AppStorage("svw.passatkey.compact") private var compact = false
    @AppStorage("svw.passatkey.autoSign") private var autoSign = true
    @AppStorage("svw.passatkey.lastSignDay") private var lastSignDay = ""
    @State private var signing = false
    @State private var sign: SignStatus?
    @State private var signNote: String?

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

    private var onlineColor: Color {
        guard let online else { return .secondary }
        return online == 1 ? .green : .orange
    }

    private var lastTalkText: String {
        guard let lastTalk else { return "还没连过钥匙服务器" }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return "上次通信 " + f.string(from: lastTalk)
    }

    private var vehicleTitle: String {
        let name = nokey.credential.vehicleName
        return name.isEmpty ? "我的车" : name
    }

    private var vehicleSubtitle: String {
        let model = nokey.credential.vehicleModelName
        return model.isEmpty ? "上汽大众" : model
    }

    private var primaryActions: [CarAction] { [.unlock, .lock, .find, .flash] }

    /// 签到卡片：天数从 mos 读，签到动作本身在官方页面完成
    private var signCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "calendar.badge.checkmark")
                .font(.title3)
                .foregroundColor(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(sign.map { "连续签到 \($0.days) 天" } ?? "V 豆签到")
                    .font(.subheadline.weight(.semibold))
                Text(signNote ?? "点开官方页面完成今日签到")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Spacer()
            Button {
                doSign()
            } label: {
                Text(signing ? "签到中…" : (sign?.signed == true ? "已签到" : "今日签到"))
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.orange)
            .disabled(signing || sign?.signed == true || !nokey.credential.canControl)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var secondaryActions: [CarAction] {
        [.windowOpen, .windowClose, .climateOn, .climateOff,
         .engineOn, .engineOff, .flash, .status]
    }

    var body: some View {
        TabView(selection: $tab) {
            carPage.tag(0)
            locationPage.tag(1)
            logPage.tag(2)
        }
        .onAppear {
            locator.requestPermission()
            loadSign()
            if autoSign, lastSignDay != Self.todayKey {
                doSign()
            }
        }
        .sheet(isPresented: $showSettings) { SettingsView(store: store, nokey: nokey) }
        .sheet(isPresented: $showLogin) {
            LoginView(nokey: nokey) { _, cars in
                vehicles = cars
                refreshState()
                loadSign()
                if autoSign, lastSignDay != Self.todayKey { doSign() }
            }
        }
    }

    static var todayKey: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    /// 原生签到：换 userToken 后直接 POST 官方签到接口，不碰网页。
    private func doSign() {
        let token = nokey.credential.mosAccessToken
        let uid = nokey.credential.mosUserId
        guard !token.isEmpty, !uid.isEmpty else {
            signNote = "先登录一次，令牌过期也要重登"
            return
        }
        guard !signing else { return }
        signing = true
        signNote = "正在签到…"
        Task {
            do {
                let ok = try await MosClient.shared.submitSign(token: token, userId: uid)
                await MainActor.run {
                    signing = false
                    if ok {
                        lastSignDay = Self.todayKey
                        signNote = "今日签到完成"
                        loadSign()
                    } else {
                        signNote = "服务端没确认这次签到，刷新看状态"
                    }
                }
            } catch {
                await MainActor.run {
                    signing = false
                    signNote = error.localizedDescription
                }
            }
        }
    }

    /// 签到状态走 mos 自己的接口，令牌是登录时存下来的，两小时有效。
    private func loadSign() {
        let token = nokey.credential.mosAccessToken
        let uid = nokey.credential.mosUserId
        guard !token.isEmpty, !uid.isEmpty else {
            signNote = "登录后这里显示连续签到天数"
            return
        }
        Task {
            do {
                let s = try await MosClient.shared.signInfo(token: token, userId: uid)
                await MainActor.run { sign = s; signNote = nil }
            } catch {
                await MainActor.run { signNote = error.localizedDescription }
            }
        }
    }

    // MARK: - 车辆页

    private var carPage: some View {
        ScrollView {
            VStack(spacing: 14) {
                header

                if !compact { hero }

                if !nokey.credential.canControl {
                    loginBanner
                }

                quickRow
                signCard
                if !compact {
                    statusGrid
                    morePanel
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
    }

    private var topBar: some View {
        HStack {
            Menu {
                let cars = nokey.credential.vehicles ?? []
                if cars.isEmpty {
                    Button("还没读到车辆列表") { loadSign() }
                } else {
                    ForEach(cars) { car in
                        Button(car.name + (car.sn == nokey.credential.sn ? " ✓" : "")) {
                            NokeyClient.shared.select(car, store: nokey)
                            refreshState()
                        }
                    }
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(vehicleTitle).font(.headline)
                        if (nokey.credential.vehicles?.count ?? 0) > 1 {
                            Image(systemName: "chevron.down")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                    Text(vehicleSubtitle).font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(onlineColor).frame(width: 7, height: 7)
                Text(onlineText).font(.caption2).foregroundColor(.secondary)
            }
            Button { showSettings = true } label: {
                Image(systemName: "gearshape.fill").font(.footnote)
            }
            .padding(.leading, 6)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemGroupedBackground))
    }

    private var header: some View {
        HStack(spacing: 6) {
            Image(systemName: "car.side.fill").font(.caption2)
            Text(lastTalkText).font(.caption2)
            Spacer()
            if let expire = nokey.credential.expireDate {
                Text("凭据至 " + Self.dateText(expire)).font(.caption2)
            }
        }
        .foregroundColor(.secondary)
            .padding(.top, 4)
    }

    private var hero: some View {
        ZStack(alignment: .bottom) {
            CarModelView(doors: status.doors,
                         windows: status.windows,
                         locked: status.locked ?? true,
                         paintHex: store.config.paintHex,
                         rangeText: rangeText,
                         distanceText: distanceText)
                .frame(height: 300)

            HStack(spacing: 18) {
                heroMetric("续航", rangeText)
                heroMetric("里程", status.odometerKm.map { "\(Int($0.rounded())) km" } ?? "—")
                heroMetric("距你", distanceText)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 16)
            .background(.ultraThinMaterial, in: Capsule())
            .padding(.bottom, 12)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.118, green: 0.128, blue: 0.145),
                                    Color(red: 0.038, green: 0.041, blue: 0.048)],
                           startPoint: .top,
                           endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private func heroMetric(_ cap: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(cap).font(.system(size: 9)).foregroundColor(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold, design: .rounded))
        }
    }

    private var loginBanner: some View {
        Button { showLogin = true } label: {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .foregroundColor(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(nokey.credential.isReady ? "登录已失效" : "还没登录")
                        .font(.subheadline).bold()
                    Text(nokey.credential.isReady
                         ? "服务端说这组凭据不能用了，重新验证一次就能继续控车"
                         : "手机号 + 短信验证码，登录后就能控车")
                        .font(.caption2).foregroundColor(.secondary)
                }
                Spacer()
                Text(nokey.credential.isReady ? "重新登录" : "去登录").font(.footnote).bold()
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var quickRow: some View {
        HStack(spacing: 10) {
            ForEach(primaryActions) { action in
                Button { fire(action) } label: {
                    VStack(spacing: 7) {
                        ZStack {
                            Circle()
                                .fill(Color(.secondarySystemGroupedBackground))
                                .frame(width: 54, height: 54)
                            if busy == action {
                                ProgressView().scaleEffect(0.7)
                            } else {
                                Image(systemName: action.symbol)
                                    .font(.system(size: 21, weight: .semibold))
                                    .foregroundColor(.accentColor)
                            }
                        }
                        Text(action.title).font(.caption2).foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(busy != nil)
            }
        }
    }

    private var statusGrid: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                statusCell("门锁", (status.locked ?? true) ? "已锁" : "未锁",
                           (status.locked ?? true) ? "lock.fill" : "lock.open.fill")
                statusCell("车窗", windowSummary, "rectangle.split.3x1")
            }
            HStack(spacing: 10) {
                statusCell("尾门", status.doors.trunk ? "已开" : "关闭", "car.rear")
                statusCell("车辆", onlineText, "antenna.radiowaves.left.and.right")
            }
        }
    }

    private var windowSummary: String {
        status.windows.openCount == 0 ? "全关" : "\(status.windows.openCount) 扇开"
    }

    private func statusCell(_ title: String, _ value: String, _ symbol: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.footnote).foregroundColor(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption2).foregroundColor(.secondary)
                Text(value).font(.footnote).bold()
            }
            Spacer()
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    private var morePanel: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { expandedActions.toggle() }
            } label: {
                HStack {
                    Text("更多功能").font(.subheadline).bold()
                    Spacer()
                    Text("\(nokey.credential.commands.filter { !$0.value.isEmpty }.count)/\(CarAction.allCases.count) 条可用")
                        .font(.caption2).foregroundColor(.secondary)
                    Image(systemName: expandedActions ? "chevron.up" : "chevron.down").font(.caption2)
                }
                .padding(14)
            }
            .buttonStyle(.plain)

            if expandedActions {
                Divider().padding(.horizontal, 14)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(secondaryActions) { action in
                        Button { fire(action) } label: {
                            HStack(spacing: 8) {
                                if busy == action {
                                    ProgressView().scaleEffect(0.6)
                                } else {
                                    Image(systemName: action.symbol).font(.footnote)
                                }
                                Text(action.title).font(.footnote)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 12)
                            .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                        }
                        .buttonStyle(.plain)
                        .disabled(busy != nil)
                    }
                }
                .padding(14)
            }
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - 位置页

    private var locationPage: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "location.fill").foregroundColor(.blue)
                        Text("车辆位置").font(.subheadline).bold()
                        Spacer()
                        Text(locatorNote).font(.caption2).foregroundColor(.secondary)
                    }
                    Text(coordinateText)
                        .font(.system(.footnote, design: .monospaced))
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                    Text("距你 \(distanceText)").font(.footnote).foregroundColor(.secondary)

                    HStack(spacing: 12) {
                        if locator.authorization == .notDetermined {
                            Button("允许定位") { locator.requestPermission() }.font(.footnote)
                        }
                        if status.coordinate != nil {
                            Button { openInMaps() } label: {
                                Label("在地图里看", systemImage: "map.fill").font(.footnote)
                            }
                            Button { navigateToCar() } label: {
                                Label("导航到车", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                                    .font(.footnote)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                mapCard

                Button { refreshState() } label: {
                    HStack {
                        if busy == .status { ProgressView().scaleEffect(0.7) }
                        Text(busy == .status ? "正在向车取数据…" : "刷新车况")
                    }
                    .frame(maxWidth: .infinity).frame(height: 46)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .disabled(busy != nil)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var coordinateText: String {
        guard let car = status.coordinate else { return "车在休眠时取不到坐标，先刷新一次车况" }
        return String(format: "%.5f, %.5f", car.latitude, car.longitude)
    }

    private var locatorNote: String {
        switch locator.authorization {
        case .authorizedAlways, .authorizedWhenInUse: return "定位已开启"
        case .denied, .restricted: return "定位未授权"
        default: return "尚未授权定位"
        }
    }

    // MARK: - 记录页

    private var logPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("执行记录").font(.subheadline).bold()
                    Spacer()
                    if !log.isEmpty { Button("清空") { log.removeAll() }.font(.caption) }
                }
                if log.isEmpty {
                    Text("按下按钮，这里会记录服务器返回的结果。")
                        .font(.caption).foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
                }
                ForEach(log) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.summary).font(.caption).bold()
                            .foregroundColor(item.ok ? .green : .red)
                        Text(item.body)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(.secondary)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private static func dateText(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "MM-dd"
        return f.string(from: date)
    }

    // MARK: - 动作

    private func openInMaps() {
        guard let car = status.coordinate else { return }
        let url = URL(string: "http://maps.apple.com/?ll=\(car.latitude),\(car.longitude)&q=%E8%BD%A6%E4%BD%8D")
        if let url { UIApplication.shared.open(url) }
    }

    /// 直接给一条以车为终点的驾车路线
    private func navigateToCar() {
        guard let car = status.coordinate else { return }
        let url = URL(string: "http://maps.apple.com/?daddr=\(car.latitude),\(car.longitude)&dirflg=d")
        if let url { UIApplication.shared.open(url) }
    }

    /// 小地图：蓝点是车，绿点是你自己
    private var mapCard: some View {
        Group {
            if let car = status.coordinate {
                Map(coordinateRegion: .constant(MKCoordinateRegion(
                        center: CLLocationCoordinate2D(latitude: car.latitude, longitude: car.longitude),
                        span: MKCoordinateSpan(latitudeDelta: 0.0032, longitudeDelta: 0.0032))),
                    annotationItems: mapPins) { pin in
                    MapMarker(coordinate: pin.coordinate, tint: pin.tint)
                }
                .frame(height: 230)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "map").font(.title3).foregroundColor(.secondary)
                    Text("车在休眠时取不到坐标，先刷新一次车况")
                        .font(.caption2).foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 230)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    private var mapPins: [MapPin] {
        var out: [MapPin] = []
        if let car = status.coordinate {
            out.append(MapPin(coordinate: CLLocationCoordinate2D(latitude: car.latitude, longitude: car.longitude),
                              tint: .blue))
        }
        if let me = locator.location {
            out.append(MapPin(coordinate: me.coordinate, tint: .green))
        }
        return out
    }

    private func push(_ item: ApiResult) {
        DispatchQueue.main.async {
            log.insert(item, at: 0)
            if log.count > 30 { log.removeLast(log.count - 30) }
        }
    }

    private func fire(_ action: CarAction) {
        let cred = nokey.credential
        if action == .status {
            refreshState()
            return
        }
        guard busy == nil else { return }
        if !cred.canControl {
            if cred.isReady {
                nokey.credential.needsRelogin = true
                push(ApiResult(title: action.title, status: 10002030,
                               body: "登录已失效，这组凭据不能用了。点上面的横幅重新验证一次账号"))
            } else {
                push(ApiResult(title: action.title, status: 999, body: "还没登录，先用手机号登录一次"))
            }
            showLogin = true
            return
        }
        if (cred.commands[action.rawValue] ?? "").isEmpty {
            push(ApiResult(title: action.title, status: 999,
                           body: "这条指令的编码还没确认。抓一次官方 App 的同名操作，把 commandValue 填进设置页即可。"))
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
        guard nokey.credential.canControl, !nokey.credential.sn.isEmpty else { return }
        busy = .status
        let cred = nokey.credential
        Task {
            do {
                let reply = try await NokeyClient.shared.vehicleState(cred)
                await MainActor.run {
                    busy = nil
                    online = reply.onlineStatus
                    lastTalk = Date()
                    if !reply.ok, NokeyClient.isAuthExpired(code: reply.code, message: reply.message) {
                        nokey.credential.needsRelogin = true
                    }
                }
                push(ApiResult(title: "查车况",
                               status: reply.code,
                               body: reply.ok
                                   ? "在线状态 \(reply.onlineStatus ?? -1)，车窗与门锁的逐字节解析还在接"
                                   : "\(reply.code) · \(reply.message)"))
            } catch {
                await MainActor.run { busy = nil }
                push(ApiResult(title: "查车况", status: 998, body: error.localizedDescription))
            }
        }
    }
}

/// 地图上的一个点
struct MapPin: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    let tint: UIColor
}