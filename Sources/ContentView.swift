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
    @State private var showLog = false
    @State private var showPlace = false
    @State private var renaming = false
    @State private var draftName = ""
    /// 自定义头像：存到 Application Support 里的 avatar.jpg
    @State private var avatar: UIImage?
    @State private var showAvatarPicker = false
    @AppStorage("svw.passatkey.carName") private var carName = ""
    @ObservedObject private var trips = TripStore.shared
    @State private var tripRange: TripRange = .day
    @State private var tab = 0
    @State private var log: [ApiResult] = []
    @State private var status = VehicleStatus.empty
    @State private var busy: CarAction?
    @State private var online: Int?
    @State private var lastTalk: Date?
    @State private var vehicles: [VehicleSummary] = []
    @AppStorage("svw.passatkey.showHero") private var showHero = true
    /// 默认 2D：规则说好先给快的那张，3D 要用户自己去设置里点开
    @AppStorage("svw.passatkey.hero3D") private var hero3D = false
    // 车端真实状态还没解出来（pstateData / imStateData 的位序没标定），
    // 所以这几个开关一律从「未知」开始，不发亮、不假装知道。
    // 以前用 @AppStorage 记着「上次点过什么」，实车早关了 App 还说已开，就是那样来的。
    @State private var climateOn: Bool?
    @State private var engineOn: Bool?
    @State private var trunkOpen: Bool?
    @State private var quickClimateOn: Bool?
    /// 左区设定温度，只用来判「这一下是制冷还是制热」
    @State private var acSetTemp: Double?
    /// 压缩机状态，只读。协议里没有单控压缩机的指令
    @State private var acCompressor: Bool?
    /// 快速冷热正在跑哪一颗：0 制冷、1 制热。要连发三条，必须自己占一个状态位
    @State private var quickTask: Int?
    /// 刚发完指令的这十几秒里，别让回读把按钮翻回去。
    /// 远程启动要好几秒车才着火，2 秒就回读必然是熄火，按钮就会自己灭。
    @State private var holdUntil: Date?
    /// 温度加减正在发哪一颗：plus / minus
    @State private var tempBusy: String?
    /// 每次查到车况就把原始字节记一条，攒几条一比就能标定位序
    @State private var samples: [String] = []
    /// 车辆位置（走 /key/a/v1/vehicle/map/position）
    @State private var place: CarPlace?
    /// 钥匙分享
    @State private var showShare = false
    @State private var shareHours = 24
    @State private var shareImage: UIImage?
    @State private var shareBusy = false
    @State private var shareNote: String?
    /// 自动刷新：打开就刷一次，之后每 60 秒刷一次，回前台再刷一次
    @State private var autoRefreshing = false
    /// 位置接口单独按 55 秒的节奏拉，不跟着 5 秒的车况轮询一起打
    @State private var lastPosAt = Date.distantPast
    @State private var pollTick = 0
    @State private var pollFail = 0
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("svw.passatkey.autoRefresh") private var autoRefresh = true
    @AppStorage("svw.passatkey.autoSign") private var autoSign = true
    @AppStorage("svw.passatkey.lastSignDay") private var lastSignDay = ""
    @State private var signing = false
    /// 最近一条指令失败的原因，直接摆在控制卡下面，不用去翻记录
    @State private var lastError: String?
    @State private var sign: SignStatus?
    @State private var signNote: String?

    /// 车锁状态：拿不到车况时按「已锁」显示，避免误以为敞着
    private var isLocked: Bool { status.locked ?? true }

    /// 主按钮永远显示「下一步能做的事」：锁着就显示解锁，开着就显示闭锁
    private var lockAction: CarAction { isLocked ? .unlock : .lock }

    /// 只显示真正拿得到值的指标，没数据的整格不出现（续航暂无可用数据源）
    private var heroMetrics: [(String, String)] {
        var out: [(String, String)] = []
        if let liters = status.oilL { out.append(("油量", "\(Int(liters.rounded())) L")) }
        if let t = status.insideTemp { out.append(("车内", String(format: "%.0f℃", t))) }
        if let v = status.voltage { out.append(("电瓶", String(format: "%.1fV", v))) }
        if let km = status.odometerKm { out.append(("里程", "\(Int(km.rounded())) km")) }
        if distanceText != "—" { out.append(("距你", distanceText)) }
        return out
    }

    private var distanceText: String {
        guard let car = carWGS, let me = locator.location else { return "—" }
        let meters = car.distance(from: me)
        if meters < 1000 { return String(format: "%.0f m", meters) }
        return String(format: "%.1f km", meters / 1000)
    }

    /// 车的 WGS84 坐标。地图上画的是 GCJ-02，算距离得用同一套 WGS84 才准。
    private var carWGS: CLLocation? {
        if let p = place, p.latitude != 0 || p.longitude != 0 {
            return CLLocation(latitude: p.latitude, longitude: p.longitude)
        }
        if let c = status.coordinate {
            let w = Geo.gcjToWgs(c.latitude, c.longitude)
            return CLLocation(latitude: w.latitude, longitude: w.longitude)
        }
        return nil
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
        let custom = carName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        let name = nokey.credential.vehicleName
        return name.isEmpty ? "我的车" : name
    }

    private var vehicleSubtitle: String {
        let model = nokey.credential.vehicleModelName
        return model.isEmpty ? "上汽大众" : model
    }

    /// 签到卡片：V 豆余额和今日是否已签都从 mos 读，签到动作走原生接口
    private var signCard: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Color.orange.opacity(0.14))
                    .frame(width: 40, height: 40)
                Image(systemName: "calendar.badge.checkmark")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.orange)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(sign?.points.map { "\($0)" } ?? "--")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(.orange)
                    Text("V 豆")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    if sign?.signed == true {
                        Text("今日已签")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.green.opacity(0.16)))
                            .foregroundColor(.green)
                    }
                }
                Text(signSubtitle)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 4)
            Button {
                doSign()
            } label: {
                Text(signing ? "签到中…" : (sign?.signed == true ? "已签到" : "签到"))
                    .font(.caption.weight(.semibold))
                    .frame(minWidth: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(sign?.signed == true ? Color.gray.opacity(0.55) : .orange)
            .disabled(signing || sign?.signed == true || !nokey.credential.canControl)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemGroupedBackground)))
    }

    private var signSubtitle: String {
        if let note = signNote, !note.isEmpty { return note }
        if let s = sign {
            return s.signed ? "连续签到 \(s.days) 天 · 明天再来" : "连续签到 \(s.days) 天 · 今天还没签"
        }
        return "登录后显示 V 豆余额"
    }

    var body: some View {
        TabView(selection: $tab) {
            carPage
                .tabItem { Label("车辆", systemImage: "car.fill") }
                .tag(0)
            tripPage
                .tabItem { Label("行程", systemImage: "chart.bar.fill") }
                .tag(1)
        }
        .tint(Color(red: 0.14, green: 0.42, blue: 0.94))
        .onAppear {
            locator.requestPermission()
            loadAvatar()
            loadSign()
            if autoSign, lastSignDay != Self.todayKey {
                doSign()
            }
            if autoRefresh { refreshState(silent: true) }
            applyCachedState()
        }
        .onChange(of: scenePhase) { phase in
            if phase == .active, autoRefresh { refreshState(silent: true) }
        }
        .onReceive(Timer.publish(every: 5, on: .main, in: .common).autoconnect()) { _ in
            pollTick += 1
            guard autoRefresh, UIApplication.shared.applicationState == .active else { return }
            // 连着两次拉不到就退成 15 秒一轮，信号差的时候别对着服务端空转
            if pollFail >= 2, pollTick % 3 != 0 { return }
            refreshState(silent: true)
        }
        .sheet(isPresented: $showSettings) {
            SettingsView(store: store, nokey: nokey, onOpenLog: {
                showSettings = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { showLog = true }
            })
        }
        .sheet(isPresented: $showShare) { shareSheet }
        .sheet(isPresented: $showLog) {
            LogView(items: log, samples: samples) {
                log.removeAll()
                samples.removeAll()
            }
        }
        .sheet(isPresented: $showPlace) { placeSheet }
        .sheet(isPresented: $showAvatarPicker) {
            AvatarPicker { img in saveAvatar(img) }
        }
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
                let fresh = try await MosClient.shared.submitSign(token: token, userId: uid)
                await MainActor.run {
                    signing = false
                    lastSignDay = Self.todayKey
                    sign = fresh
                    signNote = "今日签到完成"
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

                if showHero { hero }

                fuelCard

                if !nokey.credential.canControl {
                    loginBanner
                }

                controlCard
                climateCard
                shareCard
                placeCards
                signCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) { topBar }
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Menu {
                if nokey.credential.isReady {
                    Button { showLogin = true } label: {
                        Label("重新登录", systemImage: "person.badge.key")
                    }
                    Button(role: .destructive) { signOut() } label: {
                        Label("退出账号", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                } else {
                    Button { showLogin = true } label: {
                        Label("登录", systemImage: "person.crop.circle.badge.plus")
                    }
                }
                Divider()
                Button {
                    // Menu 收起后再弹相册，不然两个弹层会打架
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showAvatarPicker = true }
                } label: {
                    Label("设置头像", systemImage: "photo.on.rectangle")
                }
                if avatar != nil {
                    Button(role: .destructive) { clearAvatar() } label: {
                        Label("清除头像", systemImage: "trash")
                    }
                }
            } label: {
                ZStack {
                    if let avatar {
                        Image(uiImage: avatar)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 32, height: 32)
                            .clipShape(Circle())
                            .overlay(Circle().stroke(Color.accentColor.opacity(0.35), lineWidth: 1))
                    } else {
                        Circle()
                            .fill(nokey.credential.canControl
                                  ? Color.accentColor.opacity(0.14)
                                  : Color(.tertiarySystemGroupedBackground))
                            .frame(width: 32, height: 32)
                        Image(systemName: nokey.credential.canControl
                              ? "person.fill.checkmark" : "person.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(nokey.credential.canControl ? .accentColor : .secondary)
                    }
                }
            }

            Menu {
                let cars = nokey.credential.vehicles ?? []
                if cars.count > 1 {
                    ForEach(cars) { car in
                        Button(car.name + (car.sn == nokey.credential.sn ? " ✓" : "")) {
                            NokeyClient.shared.select(car, store: nokey)
                            refreshState()
                        }
                    }
                    Divider()
                }
                Button {
                    draftName = carName.isEmpty ? nokey.credential.vehicleName : carName
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { renaming = true }
                } label: {
                    Label("重命名", systemImage: "pencil")
                }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text(vehicleTitle).font(.headline)
                        Image(systemName: "pencil")
                            .font(.system(size: 9))
                            .foregroundColor(.secondary)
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
        .alert("车辆名称", isPresented: $renaming) {
            TextField("给车起个名", text: $draftName)
            Button("保存") {
                carName = draftName.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            Button("恢复默认", role: .destructive) { carName = "" }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只改这个 App 里的显示名，不影响车机")
        }
    }

    // MARK: - 头像

    private static var avatarURL: URL {
        let fm = FileManager.default
        var dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        if !fm.fileExists(atPath: dir.path) {
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir.appendingPathComponent("avatar.jpg")
    }

    private func loadAvatar() {
        guard let img = UIImage(contentsOfFile: Self.avatarURL.path) else { return }
        avatar = img
    }

    /// 缩到 300×300 再存 JPEG，头像用不着原图，省空间也省内存
    private func saveAvatar(_ image: UIImage) {
        let side: CGFloat = 300
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        let square = renderer.image { _ in
            Self.squareCrop(image).draw(in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        if let data = square.jpegData(compressionQuality: 0.9) {
            try? data.write(to: Self.avatarURL, options: .atomic)
        }
        avatar = square
    }

    /// 居中裁成正方形
    private static func squareCrop(_ image: UIImage) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let edge = min(w, h)
        let rect = CGRect(x: (w - edge) / 2, y: (h - edge) / 2, width: edge, height: edge)
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }

    private func clearAvatar() {
        try? FileManager.default.removeItem(at: Self.avatarURL)
        avatar = nil
    }

    /// 退出账号：清掉令牌和车号，保留指令编码与机型，下一次登录不用重填
    private func signOut() {
        var fresh = NokeyCredential()
        fresh.commands = nokey.credential.commands
        fresh.baseURL = nokey.credential.baseURL
        fresh.appId = nokey.credential.appId
        fresh.deviceId = nokey.credential.deviceId
        nokey.credential = fresh
        status = .empty
        place = nil
        online = nil
        lastTalk = nil
        lastError = nil
        tab = 0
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
            if hero3D {
                CarSceneView(doors: status.doors,
                             windows: status.windows,
                             hvac: climateOn == true)
                    .frame(height: 198)
                    .padding(.top, 2)
                    .padding(.bottom, 26)
            } else {
                CarStatusView(doors: status.doors,
                              windows: status.windows,
                              locked: isLocked)
                    .frame(height: 198)
                    .padding(.top, 2)
                    .padding(.bottom, 26)
            }

        }
        .background(
            LinearGradient(colors: [Color(red: 0.118, green: 0.128, blue: 0.145),
                                    Color(red: 0.038, green: 0.041, blue: 0.048)],
                           startPoint: .top,
                           endPoint: .bottom)
        )
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .topLeading) {
            // 2D 那张车身里自带锁徽标，只有 3D 需要外面补一枚
            if hero3D {
                Image(systemName: isLocked ? "lock.fill" : "lock.open.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isLocked
                                     ? .white.opacity(0.92)
                                     : Color(red: 1.0, green: 0.72, blue: 0.28))
                    .padding(8)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.12), lineWidth: 0.6))
                    .padding(10)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showHero = false }
            } label: {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.white.opacity(0.9))
                    .padding(8)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .padding(10)
        }
        .overlay(alignment: .bottom) {
            Text(doorsLine)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(.white.opacity(0.70))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.ultraThinMaterial, in: Capsule())
                .padding(.bottom, 8)
        }
    }

    /// 剩余油量：按 68L 油箱出百分比进度条，右侧标升数。首页不再显示总里程。
    private var fuelCard: some View {
        let liters = status.oilL
        let capacity: Double = 68
        let pct = min(max((liters ?? 0) / capacity, 0), 1)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "fuelpump.fill")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text("剩余油量").font(.footnote).foregroundColor(.secondary)
                Spacer()
                Text(liters == nil ? "—" : "\(Int(liters!.rounded())) L")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(liters == nil ? .secondary : .primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.tertiarySystemGroupedBackground))
                    Capsule()
                        .fill(LinearGradient(colors: pct < 0.2
                                             ? [Color(red: 0.96, green: 0.53, blue: 0.20),
                                                Color(red: 0.90, green: 0.32, blue: 0.16)]
                                             : [Color(red: 0.20, green: 0.62, blue: 0.98),
                                                Color(red: 0.10, green: 0.42, blue: 0.92)],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(geo.size.width * pct, pct > 0 ? 6 : 0))
                }
            }
            .frame(height: 9)
            HStack {
                Text(liters == nil ? "刷新一次取油量" : "\(Int((pct * 100).rounded()))%")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
                Text("油箱 68 L").font(.caption2).foregroundColor(.secondary)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    /// 位置卡 + 导航卡，一样大。位置卡点开详情，导航卡直接拉起高德/苹果地图。
    private var placeCards: some View {
        HStack(spacing: 10) {
            Button { showPlace = true } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse").font(.caption2)
                        Text("位置").font(.caption2)
                        if let p = place {
                            Text(p.placeTimeText)
                                .font(.system(size: 9))
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                    .foregroundColor(.secondary)
                    Text(place?.address ?? "还没取到位置")
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(place?.detailAddress ?? "")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)

            Button { navigateToCar() } label: {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.turn.up.right.diamond.fill").font(.caption2)
                        Text("导航到车").font(.caption2)
                    }
                    .foregroundColor(.secondary)
                    Text(distanceText)
                        .font(.footnote.weight(.semibold))
                        .foregroundColor(.primary)
                    Text(status.coordinate == nil ? "还没取到坐标" : "点一下打开高德")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .disabled(status.coordinate == nil)
        }
        .frame(height: 84)
    }

    private var doorsLine: String {
        var parts: [String] = [isLocked ? "已上锁" : "已解锁"]
        parts.append(status.doors.anyOpen ? status.doors.summary : "车门全关")
        parts.append(status.windows.detail)
        return parts.joined(separator: " · ")
    }

    private func heroMetric(_ cap: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(cap).font(.system(size: 9)).foregroundColor(.secondary)
            Text(value).font(.system(size: 13, weight: .semibold, design: .rounded))
        }
    }

    /// 寻车：尺寸、圆角、内边距跟上面五个开关完全一致
    private func findCell() -> some View {
        let running = busy == .find
        return Button { fire(.find) } label: {
            VStack(spacing: 7) {
                Group {
                    if running {
                        ProgressView().scaleEffect(0.6)
                    } else {
                        Image(systemName: "light.beacon.max.fill")
                            .font(.system(size: 15, weight: .medium))
                    }
                }
                .frame(height: 18)
                Text("寻车").font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(.tertiarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
        .disabled(busy != nil || quickTask != nil)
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

    // MARK: - 主控卡片

    /// 一张卡里放完事：左边报锁态，右边一颗按钮永远显示「下一步能做的事」。
    /// 按钮不做常亮，按下才转圈，做完就熄。
    private var controlCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: isLocked ? "lock.fill" : "lock.open.fill")
                            .font(.caption2)
                            .foregroundColor(isLocked ? .secondary : .orange)
                        Text(status.locked == nil ? "车锁状态未知" : (isLocked ? "车辆已上锁" : "车辆已解锁"))
                            .font(.headline)
                    }
                    Text(status.locked == nil
                         ? "先刷新一次车况；按上一次操作，这里默认按已锁处理"
                         : (isLocked ? "点一下解锁，靠近就能上车" : "离车时顺手闭锁"))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer(minLength: 8)
                if status.locked == nil {
                    // 状态没拿到时不知道下一步该上锁还是解锁，干脆两颗都给，
                    // 免得默认按「已锁」处理，人想解锁结果发了一次上锁。
                    HStack(spacing: 8) {
                        lockCapsule(.unlock, width: 88)
                        lockCapsule(.lock, width: 88)
                    }
                } else {
                    lockCapsule(lockAction, width: 116)
                }
            }
            .padding(16)

            Divider().padding(.horizontal, 16).opacity(0.4)

            HStack(spacing: 10) {
                switchCell("车窗", isOn: status.windows.openCount > 0, symbol: "rectangle.split.3x1",
                           turnOn: .windowOpen, turnOff: .windowClose)
                openOnlyCell("尾门", isOpen: trunkOpen, symbol: "shippingbox", action: .trunkOpen)
                switchCell("引擎", isOn: engineOn, symbol: "engine.combustion",
                           turnOn: .engineOn, turnOff: .engineOff)
                findCell()
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 14)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
        .overlay(alignment: .bottomLeading) {
            if let lastError {
                Text(lastError)
                    .font(.system(size: 10))
                    .foregroundColor(.red)
                    .lineLimit(2)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 4)
            }
        }
    }

    // MARK: - 空调设置卡片

    /// 空调这一摊单独一张卡：总开关、快速制冷、快速制热、设定温度 + 加减、AC 开关。
    /// 灯全按车端回读走：`im[9] & 0x70` 判空调开，`im[10]` 判设定温度。
    private var climateCard: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                ZStack {
                    Circle().fill((climateOn == true ? Color.accentColor : Color.gray).opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: "snowflake")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(climateOn == true ? .accentColor : .secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("空调设置").font(.headline)
                    Text(climateHeadline)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                if let t = acSetTemp, climateOn == true {
                    Text(String(format: "设定 %.1f℃", t))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                }
            }
            .padding(16)

            Divider().padding(.horizontal, 16).opacity(0.4)

            HStack(spacing: 10) {
                switchCell("空调", isOn: climateOn, symbol: "snowflake",
                           turnOn: .climateOn, turnOff: .climateOff)
                quickCell("快速制冷", symbol: "thermometer.snowflake", cool: true, index: 0)
                quickCell("快速制热", symbol: "flame", cool: false, index: 1)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            tempRow
                .padding(.horizontal, 12)
                .padding(.vertical, 12)
        }
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20))
    }

    /// 卡片抬头那句话，只说车端帧里读得到的东西
    private var climateHeadline: String {
        if climateOn == nil { return "先刷新一次车况" }
        if climateOn != true { return "已关闭" }
        if quickClimateOn == true {
            return (acSetTemp ?? 22) >= 29.5 ? "快速制热中" : "快速制冷中"
        }
        return "运行中"
    }

    /// 温度一条：AC 开关 + 车端回读的设定值 + 减 / 加各半度。
    /// 实测编码 commandValue = base64([0x07, 0x01, 温度×2])：
    ///   15℃ → 07 01 1E → BwEe；22℃ → 07 01 2C → BwEs；24℃ → 07 01 30 → BwEw；30℃ → 07 01 3C → BwE8
    /// 发完车端 im[10]/im[11] 回来的就是同一个值，所以不用猜。
    private var tempRow: some View {
        let t = acSetTemp ?? 22
        let idling = busy != nil || quickTask != nil || tempBusy != nil
        return HStack(spacing: 9) {
            acChip(idling: idling)
            VStack(alignment: .leading, spacing: 0) {
                Text("设定温度").font(.system(size: 9)).foregroundColor(.secondary)
                Text(String(format: "%.1f℃", t))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundColor(acSetTemp == nil ? .secondary : .primary)
            }
            Spacer(minLength: 2)
            tempButton("minus", busy: tempBusy == "minus",
                       enabled: !idling && t > 16.0) { setTemp(t - 0.5) }
            tempButton("plus", busy: tempBusy == "plus",
                       enabled: !idling && t < 30.0) { setTemp(t + 0.5) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }

    /// 温度行里的 AC：读压缩机真实位，点它只动压缩机、不动空调总开关。
    /// 12-05 把官方协议翻完了 —— 没有单控压缩机的指令。
    ///   · 05 02 00 / 05 02 01 全回 11300022「不支持该车控指令」
    ///   · 05 01 03 / 04 / 05 同样被拒
    ///   · 05 01 02 受理但车端一个字节都不动，是条死指令
    ///   · detail 里 commandPreconditionList 只列了 9 条 alias，也没有压缩机
    /// 车端压缩机就是看设定温度：15℃ → im[9]=0x57（bit4 亮），24℃ / 30℃ → 0x47（bit4 灭）。
    /// 所以这里点一下就是把温度压到 16℃ 或抬到 24℃，空调零部件全程不关。
    private func acChip(idling: Bool) -> some View {
        let cooling = acCompressor == true
        let acRunning = climateOn == true
        let running = busy == .climateOn || busy == .climateOff
        return Button {
            if !acRunning {
                fire(.climateOn)
            } else if cooling {
                setTemp(24.0)
            } else {
                setTemp(16.0)
            }
        } label: {
            VStack(spacing: 0) {
                Group {
                    if running {
                        ProgressView().scaleEffect(0.55)
                    } else {
                        Text("AC").font(.system(size: 13, weight: .heavy, design: .rounded))
                    }
                }
                .frame(height: 17)
                Text(cooling ? "制冷" : "停")
                    .font(.system(size: 8, weight: .semibold, design: .rounded))
                    .opacity(0.85)
            }
            .foregroundColor(cooling ? .white : .secondary)
            .frame(width: 44, height: 38)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(cooling ? Color.accentColor : Color.gray.opacity(0.15))
            )
        }
        .buttonStyle(.plain)
        .disabled(idling || !nokey.credential.canControl)
        .opacity(nokey.credential.canControl ? 1 : 0.45)
    }

    private func tempButton(_ symbol: String, busy: Bool, enabled: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if busy {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Image(systemName: symbol).font(.system(size: 15, weight: .semibold))
                }
            }
            .frame(width: 46, height: 34)
            .background(
                Capsule().fill(enabled
                               ? Color.accentColor.opacity(0.15)
                               : Color.gray.opacity(0.10))
            )
            .foregroundColor(enabled ? .accentColor : .secondary)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    /// 锁车那颗胶囊，解锁蓝、上锁深灰
    private func lockCapsule(_ action: CarAction, width: CGFloat) -> some View {
        let colors: [Color] = action == .unlock
            ? [Color(red: 0.17, green: 0.46, blue: 0.98), Color(red: 0.08, green: 0.30, blue: 0.84)]
            : [Color(red: 0.22, green: 0.24, blue: 0.28), Color(red: 0.11, green: 0.12, blue: 0.14)]
        return Button { fire(action) } label: {
            HStack(spacing: 6) {
                if busy == action {
                    ProgressView().tint(.white).scaleEffect(0.75)
                } else {
                    Image(systemName: action.symbol).font(.system(size: 15, weight: .semibold))
                }
                Text(action.title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundColor(.white)
            .frame(width: width, height: 48)
            .background(Capsule().fill(LinearGradient(colors: colors,
                                                      startPoint: .topLeading,
                                                      endPoint: .bottomTrailing)))
            .shadow(color: colors[0].opacity(0.20), radius: 9, y: 4)
        }
        .buttonStyle(.plain)
        .disabled(busy != nil || quickTask != nil || !nokey.credential.canControl)
        .opacity(nokey.credential.canControl ? 1 : 0.45)
    }

    /// 一格一颗按钮，跟车辆上锁那颗一个逻辑：
    /// 关着不亮，点一下开；开着整格高亮，再点一下关。
    /// 冷热在车端不是一条指令。2026-12-04 抓官方 App 的 HAR 看得很清楚，
    /// 点一次「快速升温」发三条：startEngine(CAEB) → openAirConditioner(BQEB)
    /// → regularTemperature(BwE8)，BwE8 解码是 07 01 3C，0x3C=60，即 30℃。
    /// 也就是说温度 = 第三字节 × 0.5，所以冷热全靠最后这条的温度值分。
    private func quickCell(_ name: String, symbol: String, cool: Bool, index: Int) -> some View {
        let running = quickTask == index
        // 亮不亮看车端真值：快速模式开着，而且当前设定温度落在这一侧
        let active = quickClimateOn == true && ((acSetTemp ?? 22) >= 29.5) != cool
        return Button { active ? fire(.climateOff) : fireQuick(cool: cool) } label: {
            VStack(spacing: 7) {
                Group {
                    if running {
                        ProgressView().scaleEffect(0.6)
                    } else {
                        Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                    }
                }
                .frame(height: 18)
                Text(name).font(.system(size: 11, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundColor(active ? .white : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(active ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
        .disabled(busy != nil || quickTask != nil)
    }

    /// 快速冷热：照官方顺序发三条，中间留 0.7 秒给车端消化
    private func fireQuick(cool: Bool) {
        Haptics.tap()
        let cred = nokey.credential
        guard busy == nil, quickTask == nil else { return }
        if !cred.canControl {
            showLogin = true
            lastError = "还没登录，先把账号验一遍"
            return
        }
        quickTask = cool ? 0 : 1
        lastError = nil
        // 制冷 0x1E = 15℃，制热 0x3C = 30℃；官方快速升温用的就是 30，不是 35.5
        let temp = cool ? "BwEe" : "BwE8"
        let steps: [(String, String)] = [
            ("startEngine", "CAEB"),
            ("openAirConditioner", "BQEB"),
            ("regularTemperature", temp)
        ]
        Task {
            var cur = cred
            var failed: String?
            var done = 0
            for (name, value) in steps {
                do {
                    var reply = try await NokeyClient.shared.remoteCmdRaw(cur, name: name, value: value)
                    // 令牌过期就静默换一套再补发
                    if !reply.ok, NokeyClient.isAuthExpired(code: reply.code, message: reply.message),
                       let fresh = try? await NokeyClient.shared.renew(cur) {
                        cur = fresh
                        await MainActor.run { nokey.credential = fresh }
                        reply = try await NokeyClient.shared.remoteCmdRaw(fresh, name: name, value: value)
                    }
                    if !reply.ok {
                        failed = "\(name) \(reply.code) \(reply.message)"
                        break
                    }
                    done += 1
                } catch {
                    failed = "\(name) \(error.localizedDescription)"
                    break
                }
                // 官方那次三条的时间戳是 29.0 → 36.4 → 37.8，引擎到空调隔了 7 秒多。
                // 一是引擎真要点着火，二是这么密的同号指令车端会丢。这里跟着放慢。
                let wait: UInt64 = done == 1 ? 5_000_000_000 : 1_500_000_000
                try? await Task.sleep(nanoseconds: wait)
            }
            let tip = failed
            let finished = done
            await MainActor.run {
                quickTask = nil
                let title = cool ? "快速制冷" : "快速制热"
                if let tip {
                    lastError = "\(title)没走完 · \(tip)"
                    Haptics.failure()
                    push(ApiResult(title: title, status: 998, body: "走到第 \(finished + 1) 条失败：\(tip)"))
                } else {
                    lastTalk = Date()
                    engineOn = true
                    climateOn = true
                    quickClimateOn = true
                    acSetTemp = cool ? 15 : 30
                    Haptics.success()
                    holdUntil = Date().addingTimeInterval(18)
                    push(ApiResult(title: title, status: 0,
                                   body: "已发 启动引擎 → 开空调 → 设 \(cool ? "15" : "30")℃，三条都被受理"))
                }
            }
            // 三条都收下也别自己作数，等车端真的把引擎和空调都翻过来
            if tip == nil {
                await confirmState(for: .quickClimateOn)
            }
        }
    }

    private func switchCell(_ name: String, isOn: Bool?, symbol: String,
                            turnOn: CarAction, turnOff: CarAction) -> some View {        let on = isOn == true
        let action = on ? turnOff : turnOn
        let running = busy == action
        return Button { fire(action) } label: {
            VStack(spacing: 7) {
                Group {
                    if running {
                        ProgressView().scaleEffect(0.6)
                    } else {
                        Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                    }
                }
                .frame(height: 18)
                Text(name).font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(on ? .white : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(on ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
        .disabled(busy != nil || quickTask != nil)
    }

    /// 尾门是手动的：只能远程开，关必须人下去按。
    /// 所以这里只给一颗「尾门」，不做开关切换，开着就置灰 ——
    /// 免得点了「关」车不动，人还以为关上了。
    private func openOnlyCell(_ name: String, isOpen: Bool?, symbol: String,
                              action: CarAction) -> some View {
        let open = isOpen == true
        let running = busy == action
        return Button { fire(action) } label: {
            VStack(spacing: 7) {
                Group {
                    if running {
                        ProgressView().scaleEffect(0.6)
                    } else {
                        Image(systemName: symbol).font(.system(size: 15, weight: .medium))
                    }
                }
                .frame(height: 18)
                Text(open ? "\(name)已开" : name).font(.system(size: 12, weight: .medium))
            }
            .foregroundColor(open ? .white : .primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14)
                    .fill(open ? Color.accentColor : Color(.tertiarySystemGroupedBackground))
            )
        }
        .buttonStyle(.plain)
        .disabled(busy != nil || quickTask != nil || open)
    }

    private func actionCell(_ action: CarAction) -> some View {
        let running = busy == action
        return Button { fire(action) } label: {
            HStack(spacing: 7) {
                if running {
                    ProgressView().scaleEffect(0.6)
                } else {
                    Image(systemName: action.symbol).font(.system(size: 13, weight: .medium))
                }
                Text(action.title).font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color(.tertiarySystemGroupedBackground)))
        }
        .buttonStyle(.plain)
        .disabled(busy != nil || quickTask != nil)
    }

    private static func shortTitle(_ action: CarAction) -> String {
        switch action {
        case .windowOpen:  return "开窗"
        case .windowClose: return "关窗"
        case .climateOn:   return "开空调"
        case .climateOff:  return "关空调"
        case .engineOn:    return "启动"
        case .engineOff:   return "熄火"
        case .trunkOpen:   return "开尾门"
        case .trunkClose:  return "关尾门"
        case .seatHeatOn:  return "开加热"
        case .seatHeatOff: return "关加热"
        case .wheelHeatOn:  return "开加热"
        case .wheelHeatOff: return "关加热"
        case .quickClimateOn:  return "快速制冷"
        case .quickClimateOff: return "停快速"
        default:           return action.title
        }
    }

    /// 钥匙分享：生成官方小程序的码，发给别人他自己就能控车
    private var shareCard: some View {
        Button { shareImage = nil; shareNote = nil; showShare = true } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Color.orange.opacity(0.15)).frame(width: 42, height: 42)
                    Image(systemName: "qrcode")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.orange)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("钥匙分享")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.primary)
                    Text("生一张小程序码，微信发给朋友自己开锁")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(.plain)
    }

    private var shareSheet: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if let img = shareImage {
                        Image(uiImage: img)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(maxWidth: 250)
                            .padding(14)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
                        Text("让对方用微信扫这张码，他就在官方小程序里控车了")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                        HStack(spacing: 10) {
                            Button { saveShareImage() } label: {
                                Label("存到相册", systemImage: "square.and.arrow.down")
                                    .font(.footnote)
                                    .frame(maxWidth: .infinity).frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground),
                                                in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                            Button { sysShareImage() } label: {
                                Label("发给微信", systemImage: "square.and.arrow.up")
                                    .font(.footnote)
                                    .frame(maxWidth: .infinity).frame(height: 44)
                                    .background(Color(.secondarySystemGroupedBackground),
                                                in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                        Button("重新生成") { shareImage = nil; shareNote = nil }
                            .font(.footnote)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("有效期").font(.footnote).foregroundColor(.secondary)
                            HStack(spacing: 8) {
                                ForEach([1, 6, 24, 72], id: \.self) { h in
                                    Button { shareHours = h } label: {
                                        Text(h == 72 ? "3 天" : "\(h) 小时")
                                            .font(.footnote.weight(.medium))
                                            .frame(maxWidth: .infinity).frame(height: 38)
                                            .foregroundColor(shareHours == h ? .white : .primary)
                                            .background(
                                                RoundedRectangle(cornerRadius: 11)
                                                    .fill(shareHours == h ? Color.accentColor
                                                          : Color(.secondarySystemGroupedBackground))
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Text("朋友拿到码后，这段时间内能解锁、上锁、看车况，到期自动失效。")
                                .font(.caption2).foregroundColor(.secondary)
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))

                        Button { generateShare() } label: {
                            HStack {
                                if shareBusy { ProgressView().tint(.white).scaleEffect(0.8) }
                                Text(shareBusy ? "正在生成…" : "生成分享码")
                                    .font(.system(size: 15, weight: .semibold))
                            }
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity).frame(height: 48)
                            .background(Capsule().fill(Color.accentColor))
                        }
                        .buttonStyle(.plain)
                        .disabled(shareBusy || !nokey.credential.canControl)
                        .opacity(nokey.credential.canControl ? 1 : 0.5)
                    }

                    if let note = shareNote {
                        Text(note).font(.caption2).foregroundColor(.secondary)
                    }
                }
                .padding(20)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("钥匙分享")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { showShare = false }
                }
            }
        }
    }

    private func generateShare() {
        guard !shareBusy else { return }
        let cred = nokey.credential
        guard cred.canControl else { shareNote = "先登录再分享"; return }
        shareBusy = true
        shareNote = "正在向服务端要码…"
        let hours = shareHours
        Task {
            do {
                var c = cred
                var role = try await NokeyClient.shared.roleId(c)
                if role == nil, let fresh = try? await NokeyClient.shared.renew(c) {
                    c = fresh
                    role = try await NokeyClient.shared.roleId(fresh)
                    await MainActor.run { nokey.credential = fresh }
                }
                guard let role else { throw NokeyError.server(0, "取不到这台车的 roleId") }
                let now = Int64(Date().timeIntervalSince1970 * 1000)
                let end = now + Int64(hours) * 3600 * 1000
                let b64 = try await NokeyClient.shared.shareWxaCode(c, roleId: role, start: now, end: end)
                let data = Data(base64Encoded: b64) ?? Data()
                await MainActor.run {
                    shareBusy = false
                    if let img = UIImage(data: data) {
                        shareImage = img
                        shareNote = "有效期 \(hours) 小时，到期自动失效"
                    } else {
                        shareNote = "服务端给的码解不开"
                    }
                }
            } catch {
                await MainActor.run {
                    shareBusy = false
                    shareNote = error.localizedDescription
                }
            }
        }
    }

    private func saveShareImage() {
        guard let img = shareImage else { return }
        UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
        shareNote = "已存到相册"
    }

    private func sysShareImage() {
        guard let img = shareImage else { return }
        let vc = UIActivityViewController(activityItems: [img], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              var top = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        vc.popoverPresentationController?.sourceView = top.view
        top.present(vc, animated: true)
    }

    private var statusGrid: some View {        VStack(spacing: 10) {
            if let p = place {
                Button { tab = 1 } label: {
                    HStack(spacing: 10) {
                        statusCell("位置", p.address ?? "已取到坐标", "mappin.and.ellipse")
                        statusCell("上报", p.placeTimeText, "clock")
                    }
                }
                .buttonStyle(.plain)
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

    // MARK: - 行程统计

    private var tripPage: some View {
        let buckets = trips.buckets(tripRange)
        let peak = max(buckets.map { $0.km }.max() ?? 0, 1)
        let sum = trips.summary(tripRange)
        return ScrollView {
            VStack(spacing: 14) {
                VStack(spacing: 4) {
                    Text(status.odometerKm == nil ? "—" : "\(Int((status.odometerKm ?? 0).rounded()))")
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                    Label("行驶总里程 km", systemImage: "clock.arrow.circlepath")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))

                Picker("范围", selection: $tripRange) {
                    ForEach(TripRange.allCases, id: \.self) { r in
                        Text(r.title).tag(r)
                    }
                }
                .pickerStyle(.segmented)

                Text(trips.periodText(tripRange))
                    .font(.caption)
                    .foregroundColor(.secondary)

                tripChart(buckets: buckets, peak: peak)

                tripOverview(sum)

                Text("按每次查到的总里程与油量结算。车没开到这个 App 里刷新过，那一段就不计入。")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .safeAreaInset(edge: .top, spacing: 0) {
            HStack {
                Text("行程统计").font(.headline)
                Spacer()
                Button { refreshState() } label: {
                    HStack(spacing: 4) {
                        if busy == .status { ProgressView().scaleEffect(0.7) }
                        Text(busy == .status ? "取数中" : "刷新车况").font(.caption)
                    }
                }
                .disabled(busy != nil || quickTask != nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemGroupedBackground))
        }
    }

    private func tripChart(buckets: [TripBucket], peak: Double) -> some View {
        VStack(spacing: 8) {
            GeometryReader { geo in
                HStack(alignment: .bottom, spacing: 1) {
                    ForEach(buckets) { b in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(b.km > 0 ? Color.accentColor : Color.accentColor.opacity(0.16))
                            .frame(maxWidth: .infinity)
                            .frame(height: max(2, geo.size.height * b.km / peak))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
            .frame(height: 170)

            HStack(spacing: 0) {
                ForEach(buckets) { b in
                    Text(b.label ?? " ")
                        .font(.system(size: 8))
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                }
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func tripOverview(_ s: TripSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tripRange == .day ? "今日概览" : (tripRange == .week ? "本周概览" : "本月概览"))
                .font(.footnote.weight(.semibold))
            HStack(spacing: 0) {
                tripMetric(String(format: "%.0f", s.km), "km", "行驶里程")
                tripMetric(durationText(s.seconds), "", "驾驶时长")
                tripMetric(s.avgSpeed.map { String(format: "%.0f", $0) } ?? "—", "km/h", "平均速度")
            }
            HStack(spacing: 0) {
                tripMetric(s.hasFuel ? String(format: "%.1f", s.fuel) : "—", "L", "耗油量")
                tripMetric(s.avgFuel.map { String(format: "%.1f", $0) } ?? "—", "L/100km", "平均油耗")
                Spacer().frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18))
    }

    private func tripMetric(_ value: String, _ unit: String, _ cap: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(value).font(.system(size: 22, weight: .bold, design: .rounded))
                Text(unit).font(.system(size: 9)).foregroundColor(.secondary)
            }
            Text(cap).font(.system(size: 10)).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func durationText(_ seconds: Double) -> String {
        guard seconds > 30 else { return "—" }
        let m = Int(seconds / 60)
        if m >= 60 { return "\(m / 60)h \(m % 60)m" }
        return "\(m)min"
    }

    /// 位置详情不再单独占一页，从首页位置卡以弹层打开
    private var placeSheet: some View {
        NavigationView {
            locationPage
                .navigationTitle("车辆位置")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button("关闭") { showPlace = false }
                    }
                }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 位置页

    private var locationPage: some View {
        ScrollView {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "location.fill").foregroundColor(.blue)
                        Text(place?.address ?? "车辆位置").font(.subheadline).bold()
                        Spacer()
                        Text(locatorNote).font(.caption2).foregroundColor(.secondary)
                    }
                    if let p = place {
                        if let detail = p.detailAddress, detail != p.address {
                            Text(detail).font(.footnote).foregroundColor(.secondary)
                        }
                        HStack(spacing: 12) {
                            Label(p.placeTimeText, systemImage: "clock")
                            if let s = p.speedKmh, s >= 1 {
                                Label(String(format: "%.0f km/h", s), systemImage: "speedometer")
                            }
                            if let h = p.heading {
                                Label(String(format: "朝向 %.0f°", h), systemImage: "location.north")
                            }
                        }
                        .font(.caption2)
                        .foregroundColor(.secondary)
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
                            Button { openInAmap() } label: {
                                Label("高德看车", systemImage: "map.fill").font(.footnote)
                            }
                            Button { navigateToCar() } label: {
                                Label("高德导航", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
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
                .disabled(busy != nil || quickTask != nil)

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("采样记录（\(samples.count)）").font(.footnote).foregroundColor(.secondary)
                        Spacer()
                        if !samples.isEmpty {
                            Button("复制") { UIPasteboard.general.string = samples.joined(separator: "\n") }
                                .font(.footnote)
                            Button("清空") { samples.removeAll() }
                                .font(.footnote)
                                .foregroundColor(.red)
                        }
                    }
                    if samples.isEmpty {
                        Text("点一次「刷新车况」，这里就出现一行当前车身字节。\n车况查失败也会记一行，带错误码。")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    ForEach(samples, id: \.self) { line in
                        Text(line)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(.secondary)
                            .lineLimit(2)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
    }

    private var coordinateText: String {
        guard let car = status.coordinate else { return "还没取到坐标，点下面「刷新车况」" }
        var s = String(format: "GCJ-02  %.5f, %.5f", car.latitude, car.longitude)
        let g = Geo.gcjToWgs(car.latitude, car.longitude)
        s += String(format: "\nWGS84   %.5f, %.5f", g.latitude, g.longitude)
        return s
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

    /// 优先唤起高德 App，没装就落到高德网页版（页面里还能再唤起）
    private func openInAmap() {
        guard let car = status.coordinate else { return }
        let name = place?.address ?? "车辆位置"
        if let url = Geo.amapView(lat: car.latitude, lng: car.longitude, name: name),
           UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }
        if let web = Geo.amapWebView(lat: car.latitude, lng: car.longitude, name: name) {
            UIApplication.shared.open(web)
        }
    }

    /// 直接给一条以车为终点的驾车路线
    private func navigateToCar() {
        guard let car = status.coordinate else { return }
        let name = place?.address ?? "车辆位置"
        if let url = Geo.amapRoute(lat: car.latitude, lng: car.longitude, name: name),
           UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url)
            return
        }
        if let web = Geo.amapWebRoute(lat: car.latitude, lng: car.longitude, name: name) {
            UIApplication.shared.open(web)
        }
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
                    Text("还没取到坐标，点下面「刷新车况」")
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
            // 手机定位是 WGS84，底图是 GCJ-02，不转的话两个点会错开几百米
            out.append(MapPin(coordinate: Geo.wgsToGcj(me.coordinate.latitude, me.coordinate.longitude),
                              tint: .green))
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
        Haptics.tap()
        let cred = nokey.credential
        if action == .status {
            refreshState()
            return
        }
        // 快速冷热要连发三条，中途绝不能插进别的指令，
        // 否则引擎那条会跟快速模式的温度撞在一起发出去，车端只认走了一半
        guard busy == nil, quickTask == nil else { return }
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
            lastError = "\(action.title) 没发出：这条指令的编码是空的"
            push(ApiResult(title: action.title, status: 999,
                           body: "这条指令的编码还没确认。抓一次官方 App 的同名操作，把 commandValue 填进设置页即可。"))
            return
        }
        busy = action

        Task {
            do {
                var reply = try await NokeyClient.shared.remoteCmd(cred, action: action)
                // 令牌过期就先静默换一套再补发，不打扰人
                if !reply.ok, NokeyClient.isAuthExpired(code: reply.code, message: reply.message),
                   let fresh = try? await NokeyClient.shared.renew(cred) {
                    await MainActor.run { nokey.credential = fresh }
                    reply = try await NokeyClient.shared.remoteCmd(fresh, action: action)
                }
                let finalReply = reply
                await MainActor.run {
                    busy = nil
                    lastTalk = Date()
                    if !finalReply.ok, NokeyClient.isAuthExpired(code: finalReply.code, message: finalReply.message) {
                        nokey.credential.needsRelogin = true
                    }
                    // 只有服务器真受理了才改显示。以前失败也改，一次失败之后
                    // 锁态就被翻反了，按钮跟着一直唱反调。
                    if finalReply.ok {
                        lastError = nil
                        Haptics.success()
                        holdUntil = Date().addingTimeInterval(14)
                        switch action {
                        case .unlock: status.locked = false
                        case .lock: status.locked = true
                        case .windowOpen: status.windows = WindowState(frontLeft: true, frontRight: true,
                                                                      rearLeft: true, rearRight: true)
                        case .windowClose: status.windows = .closed
                        case .climateOn: climateOn = true
                        case .climateOff: climateOn = false; quickClimateOn = false
                        case .quickClimateOn: quickClimateOn = true
                        case .quickClimateOff: quickClimateOn = false
                        case .engineOn: engineOn = true
                        case .engineOff: engineOn = false
                        case .trunkOpen: trunkOpen = true
                        case .trunkClose: trunkOpen = false
                        default: break
                        }
                    } else {
                        lastError = "\(action.title) 失败 · \(finalReply.code) \(finalReply.message)"
                        Haptics.failure()
                    }
                }
                push(ApiResult(title: action.title,
                               status: finalReply.code,
                               body: finalReply.ok ? "服务器已受理（\(finalReply.message)）"
                                                   : "\(finalReply.code) · \(finalReply.message)"))
                // 受理不等于车已经动了。隔两秒半回读一次真值，
                // 让按钮显示的是车端说的，不是我们猜的。
                if finalReply.ok {
                    // 实测：启动 3 秒就到位，熄火要 10～70 秒才翻过来。
                    // 固定等一个数是两头不讨好：等短了读到旧帧，等长了白等。改成轮询。
                    await confirmState(for: action)
                }
            } catch {
                await MainActor.run {
                    busy = nil
                    lastError = "\(action.title) 失败 · \(error.localizedDescription)"
                    Haptics.failure()
                }
                push(ApiResult(title: action.title, status: 998, body: error.localizedDescription))
            }
        }
    }

    /// 这条动作应该把车带到开还是关
    private func expectOpen(_ action: CarAction) -> Bool? {
        switch action {
        case .engineOn, .climateOn, .quickClimateOn, .windowOpen: return true
        case .engineOff, .climateOff, .quickClimateOff, .windowClose: return false
        default: return nil
        }
    }

    /// 发完指令别急着信自己。先 2 秒一读，读到帧里真的翻过来就收工，
    /// 最多等 74 秒（熄火实测最慢一次用了 70 秒）。读到之后立刻放开 hold，界面从此只认车端。
    private func confirmState(for action: CarAction) async {
        guard let target = expectOpen(action) else { return }
        let cred = nokey.credential
        // 头三轮 2 秒一读：开锁开空调这类车端 6 秒内就上报，盯快点能更早翻过来。
        // 后面按 4 秒拖到 74 秒，熄火实测最慢 70 秒。
        for i in 0..<20 {
            let wait: UInt64 = i < 3 ? 2_000_000_000 : 4_000_000_000
            try? await Task.sleep(nanoseconds: wait)
            guard let pair = try? await NokeyClient.shared.vehicleStateRenewing(cred) else { continue }
            let im = readIM(pair.0.raw)
            await MainActor.run {
                applyWindows(im.windowMask)
                applyDoors(im.doorMask)
            }
            let now: Bool?
            switch action {
            case .engineOn, .engineOff: now = im.engineOn
            case .climateOn, .climateOff, .quickClimateOn, .quickClimateOff: now = im.acOn
            case .windowOpen, .windowClose: now = im.windowMask >= 0 ? (im.windowMask != 0) : nil
            default: now = nil
            }
            guard let seen = now else { continue }
            if seen == target {
                await MainActor.run {
                    holdUntil = nil
                    if let v = im.engineOn { engineOn = v }
                    if let v = im.acOn { climateOn = v }
                    acCompressor = im.acCompressor
                    if let v = im.quickClimate { quickClimateOn = v }
                    if let t = im.acLeftTemp { acSetTemp = t }
                    if let lk = im.locked { status.locked = lk }
                    if let tr = im.trunkOpen { trunkOpen = tr }
                }
                return
            }
        }
        // 一圈都没等到：交回常规刷新，hold 到期后照样以车端为准
        await MainActor.run { refreshState(silent: true) }
    }

    /// 调温度。指令名固定 regularTemperature，值就是 base64([0x07, 0x01, 温度×2])。
    private func setTemp(_ value: Double) {
        Haptics.tap()
        guard tempBusy == nil, busy == nil, quickTask == nil else { return }
        let cred = nokey.credential
        guard cred.canControl else {
            lastError = "还没登录，先登录一次再调温度"
            showLogin = true
            return
        }
        let target = min(30.0, max(16.0, value))
        let raw = UInt8(max(0, min(255, Int((target * 2).rounded()))))
        let code = Data([0x07, 0x01, raw]).base64EncodedString()
        tempBusy = target > (acSetTemp ?? 22) ? "plus" : "minus"
        Task {
            do {
                var reply = try await NokeyClient.shared.remoteCmdRaw(cred, name: "regularTemperature", value: code)
                if !reply.ok, NokeyClient.isAuthExpired(code: reply.code, message: reply.message),
                   let fresh = try? await NokeyClient.shared.renew(cred) {
                    await MainActor.run { nokey.credential = fresh }
                    reply = try await NokeyClient.shared.remoteCmdRaw(fresh, name: "regularTemperature", value: code)
                }
                let r = reply
                await MainActor.run {
                    tempBusy = nil
                    if r.ok {
                        lastError = nil
                        acSetTemp = target
                        Haptics.success()
                        holdUntil = Date().addingTimeInterval(8)
                    } else {
                        lastError = "调温失败 · \(r.code) \(r.message)"
                        Haptics.failure()
                    }
                }
                push(ApiResult(title: "空调温度", status: r.code,
                               body: r.ok ? "已发 \(String(format: "%.1f", target))℃"
                                          : "\(r.code) · \(r.message)"))
                if r.ok { await confirmTemp(target) }
            } catch {
                await MainActor.run {
                    tempBusy = nil
                    lastError = "调温失败 · \(error.localizedDescription)"
                    Haptics.failure()
                }
                push(ApiResult(title: "空调温度", status: 998, body: error.localizedDescription))
            }
        }
    }

    /// 调完温照样读真值：3 秒一轮，最多 24 秒，读到 im[10] 等于目标就收工
    private func confirmTemp(_ target: Double) async {
        let cred = nokey.credential
        for _ in 0..<8 {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            guard let pair = try? await NokeyClient.shared.vehicleStateRenewing(cred) else { continue }
            let im = readIM(pair.0.raw)
            await MainActor.run {
                applyWindows(im.windowMask)
                applyDoors(im.doorMask)
            }
            if let v = im.acLeftTemp, abs(v - target) < 0.01 {
                await MainActor.run {
                    holdUntil = nil
                    acSetTemp = v
                    if let e = im.engineOn { engineOn = e }
                    if let a = im.acOn { climateOn = a }
                    acCompressor = im.acCompressor
                    if let q = im.quickClimate { quickClimateOn = q }
                    if let lk = im.locked { status.locked = lk }
                }
                return
            }
        }
    }

    /// 后台那一趟存下来的最后一次车况，先把界面摆上，
    /// 等真正的请求回来再覆盖。切回前台不至于先盯几秒空卡片。
    private func applyCachedState() {
        guard let raw = UserDefaults.standard.string(forKey: "svw.passatkey.lastState"),
              !raw.isEmpty else { return }
        let parsed = VehicleStatusParser.parse(raw)
        if status.odometerKm == nil { status = parsed }
        let im = readIM(raw)
        if let lk = im.locked { status.locked = lk }
        if let v = im.trunkOpen { trunkOpen = v }
        applyWindows(im.windowMask)
        applyDoors(im.doorMask)
        if let v = im.engineOn { engineOn = v }
        if let v = im.acOn { climateOn = v }
        acCompressor = im.acCompressor
        if let v = im.quickClimate { quickClimateOn = v }
        if let t = im.acLeftTemp { acSetTemp = t }
    }

    /// 把一次车况的原始字节记成一行，方便逐位对比
    private func recordSample(_ raw: String) {
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let d = obj["data"] as? [String: Any] else { return }
        func hex(_ b64: String) -> String {
            guard let data = Data(base64Encoded: b64) else { return "-" }
            return data.map { String(format: "%02x", $0) }.joined()
        }
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        let line = "\(f.string(from: Date())) im=\(hex(d["imStateData"] as? String ?? "")) "
            + "ps=\(hex(d["pstateData"] as? String ?? ""))"
        samples.append(line)
        if samples.count > 12 { samples.removeFirst() }
    }

    /// imStateData 16 字节实测标定（2026-12-05 凌晨逐条发指令核对，全程真实车端回读）：
    ///   [6]          终端序号，一直递增，不是状态，必须跳过
    ///   [7] & 0x0F   四个车门：bit0 左前 / bit1 右前 / bit2 左后 / bit3 右后（2026-12-05 早上实测：
    ///                开左前门 [7] 0x00→0x01，开右后门 0x00→0x08，关回 0x00）
    ///                全关且锁车休眠时 [7] 是 0xF0，所以必须只取低四位，别整字节判
    ///   [8] & 0x03   引擎：0x00 熄火 / 0x02 远程启动运转（不是 0x03！按 ==0x03 判会把启动读成熄火）
    ///   [8] & 0x3C   四个车窗，开窗指令发完实测 0x3C（四扇全开），关窗回 0x00
    ///   [8] & 0x40   尾门开
    ///   [9] & 0x70   空调开着（实测 0x37 设过温度 / 0x47 制热 / 0x67 / 0x77 全是开，只有 0x07 是关）
    ///   [9] & 0x10   A/C 压缩机真值：实测 15℃ → 0x57 亮，24℃ / 30℃ → 0x47 灭
    ///   [10] [11]    左/右设定温度 x0.5；0x1e=15℃ 打到最低，0x47=35.5℃ 打到最高
    ///   [12]         0x08 空调关 / 0x07 空调开
    ///   [13] & 0x10  上锁位：0x30 上锁 / 0x20 未锁（远程启动会真解锁，这一位跟着掉）
    private struct IMState {
        var locked: Bool?
        var engineOn: Bool?
        var trunkOpen: Bool?
        var acOn: Bool?
        /// 压缩机在不在转。远程协议没有独立的压缩机指令，这一位只能读
        var acCompressor: Bool?
        var quickClimate: Bool?
        var acLeftTemp: Double?
        var acRightTemp: Double?
        /// 车窗位掩码，bit0 左前 / bit1 右前 / bit2 左后 / bit3 右后。-1 表示这一帧没读到
        var windowMask: Int = -1
        /// 车门位掩码，bit0 左前 / bit1 右前 / bit2 左后 / bit3 右后。-1 表示没读到
        var doorMask: Int = -1
    }

    private func readIM(_ raw: String) -> IMState {
        var out = IMState()
        guard let obj = try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any],
              let d = obj["data"] as? [String: Any],
              let b64 = d["imStateData"] as? String,
              let bytes = Data(base64Encoded: b64), bytes.count >= 14 else {
            return out
        }
        let b = [UInt8](bytes)
        out.locked = (b[13] & 0x10) != 0
        // 实测：熄火 0x00，远程启动后是 0x02 不是 0x03。
        // 以前只认 0x03，一启动就落进 default 不赋值，按钮保持熄火态——「引擎开了按钮却灭」就是这么来的。
        out.engineOn = (b[8] & 0x03) != 0
        out.windowMask = Int((b[8] & 0x3C) >> 2)
        out.doorMask = Int(b[7] & 0x0F)
        out.trunkOpen = (b[8] & 0x40) != 0
        // 空调判据要认 0x70 整片：实测 0x37（设过温度）/ 0x47（制热）/ 0x67 / 0x77 都是开着，
        // 只有 0x07 是全关。只认 0x40 会在「刚设完温度」时误判成关。
        out.acOn = (b[9] & 0x70) != 0
        // 实测 12-05：设 15℃ → 0x57（这一位亮），设 24℃ / 30℃ → 0x47（灭）。
        // 0x20 才是瞬态位，别拿来当压缩机判据。
        out.acCompressor = (b[9] & 0x10) != 0
        out.quickClimate = (b[9] & 0x70) != 0
        if b[10] > 0 { out.acLeftTemp = Double(b[10]) * 0.5 }
        if b[11] > 0 { out.acRightTemp = Double(b[11]) * 0.5 }
        return out
    }

    /// 车窗掩码落到动画上。mask < 0 说明这帧没读到，保持原样别乱动
    private func applyWindows(_ mask: Int) {
        guard mask >= 0 else { return }
        status.windows = WindowState(frontLeft: (mask & 1) != 0,
                                     frontRight: (mask & 2) != 0,
                                     rearLeft: (mask & 4) != 0,
                                     rearRight: (mask & 8) != 0)
    }

    /// 车门掩码落到动画上，四扇门会在车身上真的转开
    private func applyDoors(_ mask: Int) {
        guard mask >= 0 else { return }
        status.doors = DoorState(frontLeft: (mask & 1) != 0,
                                 frontRight: (mask & 2) != 0,
                                 rearLeft: (mask & 4) != 0,
                                 rearRight: (mask & 8) != 0,
                                 trunk: trunkOpen == true)
    }

    /// 查失败也记一行，免得界面上什么都不出现，看不出卡在哪
    private func recordFailure(_ code: Int, _ message: String) {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        samples.append("\(f.string(from: Date())) 失败 code \(code) \(message)")
        if samples.count > 12 { samples.removeFirst() }
    }

    /// 查一次车况。silent = true 是自动刷新：不占按钮、不写执行记录、不污染采样卡。
    private func refreshState(silent: Bool = false) {
        if silent {
            // 快速冷热正在串三条的时候不要插读请求，回执会跟写指令混在一起
            guard !autoRefreshing, busy == nil, quickTask == nil else { return }
            guard nokey.credential.canControl, !nokey.credential.sn.isEmpty else { return }
            autoRefreshing = true
        } else {
            guard busy == nil, quickTask == nil else { return }
            guard nokey.credential.canControl, !nokey.credential.sn.isEmpty else { return }
            busy = .status
        }
        let cred = nokey.credential
        Task {
            do {
                let (reply, renewed) = try await NokeyClient.shared.vehicleStateRenewing(cred)
                let parsed = VehicleStatusParser.parse(reply.raw)
                let im = readIM(reply.raw)
                // 位置走另一个接口，车况里本来就没有坐标。
                // 5 秒一次的轮询不陪它一起打，位置自己 55 秒一轮。
                let wantPos = !silent || Date().timeIntervalSince(lastPosAt) > 55
                let loc = wantPos
                    ? try? await NokeyClient.shared.mapPositionRenewing(renewed ?? cred)
                    : nil
                await MainActor.run {
                    busy = nil
                    autoRefreshing = false
                    if let renewed { nokey.credential = renewed }
                    else if let loc, let fresh = loc.1 { nokey.credential = fresh }
                    online = reply.onlineStatus
                    lastTalk = Date()
                    pollFail = 0
                    if wantPos { lastPosAt = Date() }
                    // imStateData 里标定过的项优先，其余仍只信解析器给出的确定值
                    if let lk = im.locked { status.locked = lk }
                    if let lk = parsed.locked, im.locked == nil { status.locked = lk }
                    // 四个开关不再是「点完自己记着」，改成每次查车况都被车端真实状态覆盖
                    let holding = holdUntil.map { $0 > Date() } ?? false
                    if let v = im.trunkOpen { trunkOpen = v }
                    applyWindows(im.windowMask)
                    applyDoors(im.doorMask)
                    if !holding {
                        if let v = im.engineOn { engineOn = v }
                        if let v = im.acOn { climateOn = v }
                        acCompressor = im.acCompressor
                        if let v = im.quickClimate { quickClimateOn = v }
                        if let t = im.acLeftTemp { acSetTemp = t }
                    }
                    if let t = parsed.insideTemp { status.insideTemp = t }
                    if let t = parsed.outsideTemp { status.outsideTemp = t }
                    if let v = parsed.voltage { status.voltage = v }
                    // 四门已经从 im[7] 的位掩码精确落了地，解析器那份分不清左右前后，
                    // 只在 im 没读到的时候才拿它兜底，不能反过来盖掉精确值。
                    if im.doorMask < 0, parsed.doors.anyOpen { status.doors = parsed.doors }
                    if let r = parsed.rangeKm { status.rangeKm = r }
                    if let o = parsed.odometerKm { status.odometerKm = o }
                    if let l = parsed.oilL { status.oilL = l }
                    // 行程统计全靠这里攒点。位置那边 55 秒才拉一回，攒点也跟着它，
                    // 不然 5 秒一条，一天下来能存一万多条重复里程。
                    if wantPos, let km = status.odometerKm, km > 0 {
                        trips.record(km: km, oil: status.oilL)
                    }
                    if let lat = parsed.latitude, let lng = parsed.longitude {
                        status.latitude = lat
                        status.longitude = lng
                    }
                    if let loc {
                        let p = loc.0
                        if p.ok, let la = p.wgsLatitude, let lo = p.wgsLongitude {
                            // 国内底图是 GCJ-02：接口给了就用，没给就本地换算，
                            // 不然直接拿 WGS84 画上去会整体偏几百米。
                            let g: CLLocationCoordinate2D
                            if let gla = p.gcjLatitude, let glo = p.gcjLongitude,
                               (gla != 0 || glo != 0) {
                                g = CLLocationCoordinate2D(latitude: gla, longitude: glo)
                            } else {
                                g = Geo.wgsToGcj(la, lo)
                            }
                            status.latitude = g.latitude
                            status.longitude = g.longitude
                            place = CarPlace(latitude: la,
                                             longitude: lo,
                                             gcjLatitude: g.latitude,
                                             gcjLongitude: g.longitude,
                                             address: p.address,
                                             detailAddress: p.detailAddress,
                                             speedKmh: p.speedKmh,
                                             heading: p.heading,
                                             updateTime: p.positionUpdateTime)
                            if !silent {
                                recordSample("位置 \(String(format: "%.5f, %.5f", la, lo)) \(p.address ?? "")")
                            }
                        } else if !p.ok, !silent {
                            recordFailure(p.code, "位置 " + p.message)
                        }
                    }
                    if !reply.ok, NokeyClient.isAuthExpired(code: reply.code, message: reply.message) {
                        nokey.credential.needsRelogin = true
                    }
                    if !silent {
                        if reply.ok { recordSample(reply.raw) } else { recordFailure(reply.code, reply.message) }
                    }
                }
                if !silent {
                    push(ApiResult(title: "查车况",
                                   status: reply.code,
                                   body: reply.ok
                                       ? "在线状态 \(reply.onlineStatus ?? -1)，车窗与门锁的逐字节解析还在接"
                                       : "\(reply.code) · \(reply.message)"))
                }
            } catch {
                await MainActor.run {
                    busy = nil
                    autoRefreshing = false
                    pollFail += 1
                }
                if !silent {
                    push(ApiResult(title: "查车况", status: 998, body: error.localizedDescription))
                }
            }
        }
    }
}

/// 地图上的一个点
struct MapPin: Identifiable {
    let id = UUID()
    let coordinate: CLLocationCoordinate2D
    let tint: Color
}

/// 车辆最后一次上报的位置（/key/a/v1/vehicle/map/position）
struct CarPlace {
    let latitude: Double
    let longitude: Double
    let gcjLatitude: Double?
    let gcjLongitude: Double?
    let address: String?
    let detailAddress: String?
    let speedKmh: Double?
    let heading: Double?
    let updateTime: Double?

    var placeTimeText: String {
        guard let t = updateTime, t > 0 else { return "时间未知" }
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f.string(from: Date(timeIntervalSince1970: t / 1000))
    }
}