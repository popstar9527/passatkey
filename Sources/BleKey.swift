import SwiftUI
import CoreBluetooth
import UIKit

/// 扫到的一台蓝牙设备
struct BleDevice: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var advertised: [String]
    var lastSeen: Date

    var displayName: String { name.isEmpty ? "（无名设备）" : name }

    /// 车上的数字钥匙一般是这几个厂商自定义服务里的一个，名字也常带品牌或 KEY
    var isLikelyKey: Bool {
        let n = name.uppercased()
        let nameHit = ["VW", "VOLKSWAGEN", "大众", "SVW", "PASSAT", "KEY", "DIGITAL", "CAR", "BLE"]
            .contains { n.contains($0) }
        let svcHit = advertised.contains { tag in
            ["FFF0", "FFF1", "FFF2", "FFE0", "FFE1", "FEF5", "FE03", "FD4A", "1815", "180F"]
                .contains { tag.hasPrefix($0) }
        }
        return nameHit || svcHit
    }
}

/// 蓝牙钥匙的第一步：把车周围的 BLE 情况摸清楚
/// —— 扫广播、连上去、把服务与特征全列出来、把通知数据按 hex 记下来。
/// 数字钥匙的认证与开锁要按车这边真实的 GATT 结构接，所以先把这套探针做出来。
final class BleKey: NSObject, ObservableObject {
    static let shared = BleKey()

    @Published private(set) var state: CBManagerState = .unknown
    @Published private(set) var scanning = false
    @Published private(set) var devices: [BleDevice] = []
    @Published private(set) var connectedID: UUID?
    @Published private(set) var connectedName: String?
    @Published private(set) var tree: [String] = []
    @Published private(set) var lines: [String] = []
    @Published private(set) var writableKey: String?
    @Published private(set) var lastNote: String?

    private var central: CBCentralManager?
    private var target: CBPeripheral?
    private var chars: [String: CBCharacteristic] = [:]

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    /// CBCentralManager 必须在 self 初始化完之后再建
    func prepare() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: .main,
                                       options: [CBCentralManagerOptionShowPowerAlertKey: true])
        }
    }

    var stateText: String {
        switch state {
        case .poweredOn: return "蓝牙已就绪"
        case .poweredOff: return "蓝牙关着，先在系统设置里打开"
        case .unauthorized: return "没有蓝牙权限，去系统设置里给这个 App 打开"
        case .unsupported: return "这台设备不支持蓝牙"
        case .resetting: return "蓝牙正在重启"
        case .unknown: return "正在初始化"
        @unknown default: return "状态未知"
        }
    }

    func start() {
        prepare()
        guard let central, central.state == .poweredOn, !scanning else { return }
        devices.removeAll()
        chars.removeAll()
        tree.removeAll()
        writableKey = nil
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        scanning = true
        note("开始扫描")
    }

    func stop() {
        central?.stopScan()
        scanning = false
        note("停止扫描，共 \(devices.count) 台")
    }

    /// 一把梭：按信号强度连最像车的那台
    func connectStrongest() {
        let pool = devices.filter { $0.isLikelyKey }
        guard let best = (pool.isEmpty ? devices.first : pool.first) else {
            note("没扫到设备，先点开始扫描")
            return
        }
        note("选信号最强的：\(best.displayName)  \(best.rssi) dBm")
        connect(best)
    }

    func connect(_ device: BleDevice) {
        guard let central else { return }
        if let old = target, old.identifier != device.id {
            central.cancelPeripheralConnection(old)
        }
        guard let p = central.retrievePeripherals(withIdentifiers: [device.id]).first else {
            note("这台设备已经不在了，重新扫一次")
            return
        }
        stop()
        target = p
        p.delegate = self
        connectedID = device.id
        connectedName = device.displayName
        tree.removeAll()
        chars.removeAll()
        writableKey = nil
        note("连接 \(device.displayName) …")
        central.connect(p, options: nil)
    }

    func disconnect() {
        guard let central, let target else { return }
        central.cancelPeripheralConnection(target)
    }

    /// 往第一个可写特征发一段 hex，用来试握手
    func send(hex: String) {
        guard let target, let key = writableKey, let ch = chars[key] else {
            note("还没有可写的特征")
            return
        }
        let clean = hex.uppercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "0X", with: "")
        guard clean.count % 2 == 0, !clean.isEmpty else {
            note("hex 长度不对")
            return
        }
        var data = Data()
        var i = clean.startIndex
        while i < clean.endIndex {
            let next = clean.index(i, offsetBy: 2)
            guard let byte = UInt8(clean[i..<next], radix: 16) else {
                note("hex 里有非 16 进制字符")
                return
            }
            data.append(byte)
            i = next
        }
        let type: CBCharacteristicWriteType = ch.properties.contains(.write) ? .withResponse : .withoutResponse
        target.writeValue(data, for: ch, type: type)
        note("→ \(key)  \(hexText(data))")
    }

    func copyAll() -> String {
        lines.reversed().joined(separator: "\n")
    }

    func clear() {
        lines.removeAll()
    }

    private func note(_ text: String) {
        let line = "\(BleKey.clock.string(from: Date()))  \(text)"
        lines.insert(line, at: 0)
        if lines.count > 400 { lines.removeLast(lines.count - 400) }
        lastNote = text
    }

    private func hexText(_ data: Data) -> String {
        data.map { String(format: "%02X", $0) }.joined(separator: " ")
    }

    private func charKey(_ c: CBCharacteristic) -> String {
        let svc = c.service.map { short($0.uuid) } ?? "?"
        return "\(svc)/\(short(c.uuid))"
    }

    private func short(_ uuid: CBUUID) -> String {
        let s = uuid.uuidString.uppercased()
        if s.count == 4 { return s }
        if s.hasPrefix("0000") && s.hasSuffix("-0000-1000-8000-00805F9B34FB") {
            return String(s.prefix(8).suffix(4))
        }
        return String(s.prefix(8))
    }

    private func upsert(_ device: BleDevice) {
        if let idx = devices.firstIndex(where: { $0.id == device.id }) {
            devices[idx] = device
        } else {
            devices.append(device)
            note("发现 \(device.displayName)  \(device.rssi) dBm")
        }
        devices.sort { $0.rssi > $1.rssi }
    }
}

extension BleKey: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        note(stateText)
        if central.state != .poweredOn {
            scanning = false
        }
    }

    func centralManager(_ central: CBCentralManager,
                        didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any],
                        rssi RSSI: NSNumber) {
        let name = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            ?? peripheral.name
            ?? ""
        var adv: [String] = []
        if let svc = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            adv = svc.map { short($0) }
        }
        if let overflow = advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID] {
            adv += overflow.map { short($0) }
        }
        if let mfr = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            adv.append("MFR " + hexText(mfr))
        }
        upsert(BleDevice(id: peripheral.identifier,
                         name: name,
                         rssi: RSSI.intValue,
                         advertised: adv,
                         lastSeen: Date()))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        note("已连接 \(peripheral.name ?? "设备")，开始列服务")
        peripheral.discoverServices(nil)
    }

    func centralManager(_ central: CBCentralManager,
                        didFailToConnect peripheral: CBPeripheral,
                        error: Error?) {
        note("连接失败：\(error?.localizedDescription ?? "未知")")
        connectedID = nil
        connectedName = nil
    }

    func centralManager(_ central: CBCentralManager,
                        didDisconnectPeripheral peripheral: CBPeripheral,
                        error: Error?) {
        note("断开了：\(error?.localizedDescription ?? "正常断开")")
        connectedID = nil
        connectedName = nil
        writableKey = nil
    }
}

extension BleKey: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error {
            note("列服务失败：\(error.localizedDescription)")
            return
        }
        let services = peripheral.services ?? []
        tree.append("共 \(services.count) 个服务")
        for s in services {
            let label = "服务 \(short(s.uuid))"
            tree.append(label)
            note(label)
            peripheral.discoverCharacteristics(nil, for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didDiscoverCharacteristicsFor service: CBService,
                    error: Error?) {
        if let error {
            note("列特征失败：\(error.localizedDescription)")
            return
        }
        for c in service.characteristics ?? [] {
            let key = "\(short(service.uuid))/\(short(c.uuid))"
            chars[key] = c
            var props: [String] = []
            if c.properties.contains(.read) { props.append("read") }
            if c.properties.contains(.write) { props.append("write") }
            if c.properties.contains(.writeWithoutResponse) { props.append("writeNR") }
            if c.properties.contains(.notify) { props.append("notify") }
            if c.properties.contains(.indicate) { props.append("indicate") }
            let line = "  \(key)  [\(props.joined(separator: ","))]"
            tree.append(line)
            note(line)
            if writableKey == nil, c.properties.contains(.write) || c.properties.contains(.writeWithoutResponse) {
                writableKey = key
            }
            if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: c)
            }
            // 可读的先读一遍：钥匙包的版本号、状态一般就藏在这些静态值里
            if c.properties.contains(.read) {
                peripheral.readValue(for: c)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard let data = characteristic.value else { return }
        let key = charKey(characteristic)
        note("← \(key)  \(hexText(data))")
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didWriteValueFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error {
            note("写入失败：\(error.localizedDescription)")
        } else {
            note("写入成功")
        }
    }

    func peripheral(_ peripheral: CBPeripheral,
                    didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        let key = charKey(characteristic)
        note(error == nil ? "已订阅 \(key)" : "订阅 \(key) 失败：\(error!.localizedDescription)")
    }
}

// MARK: - 页面

struct BleKeyView: View {
    @ObservedObject private var ble = BleKey.shared
    @ObservedObject private var store = NokeyStore.shared
    @State private var hexInput = ""
    @State private var copied = false
    @State private var loadingKey = false
    @State private var keyRaw: String?
    @State private var onlyKey = true

    private var listed: [BleDevice] {
        onlyKey ? ble.devices.filter { $0.isLikelyKey } : ble.devices
    }

    var body: some View {
        List {
            Section(header: Text("蓝牙"),
                    footer: Text("站在车旁、钥匙带在身上再扫。数字钥匙的广播一般带 VW / KEY 字样，或者挂着 FFF0、FFF1、FFE0 这类厂商自定义服务，用上面的筛选挑出来，点「连信号最强的」连上。连上后会自动订阅全部通知、把可读特征读一遍，日志里就是这台车的真实 GATT 结构。")) {
                HStack {
                    Text(ble.stateText)
                        .font(.subheadline)
                        .foregroundColor(ble.state == .poweredOn ? .primary : .orange)
                    Spacer()
                    if let note = ble.lastNote {
                        Text(note).font(.caption2).foregroundColor(.secondary).lineLimit(1)
                    }
                }
                HStack(spacing: 12) {
                    Button(ble.scanning ? "停止扫描" : "开始扫描") {
                        if ble.scanning { ble.stop() } else { ble.start() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(ble.state != .poweredOn)

                    if ble.connectedID != nil {
                        Button("断开", role: .destructive) { ble.disconnect() }
                            .buttonStyle(.bordered)
                    } else {
                        Button("连信号最强的") { ble.connectStrongest() }
                            .buttonStyle(.bordered)
                            .disabled(ble.devices.isEmpty)
                    }
                }
                Toggle("只看疑似钥匙设备", isOn: $onlyKey)
            }

            Section(header: Text("钥匙数据"),
                    footer: Text("点一下会先从车辆详情里取 keyId（就是 pkd，不用抓包），再看服务端有没有把你的钥匙包生成出来，最后顺手记下车机的蓝牙 MAC。钥匙包没生成时下载一定失败，那不是这里写错了。")) {
                Button {
                    pullKey()
                } label: {
                    HStack {
                        Text("拉一次钥匙数据")
                        Spacer()
                        if loadingKey { ProgressView() }
                    }
                }
                .disabled(loadingKey)
                if let keyRaw {
                    Text(keyRaw)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }
            }

            if !ble.devices.isEmpty {
                Section(header: Text("附近设备（\(listed.count)/\(ble.devices.count)）")) {
                    ForEach(listed) { d in
                        Button {
                            ble.connect(d)
                        } label: {
                            HStack(alignment: .top) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(d.displayName)
                                        .font(.subheadline)
                                        .foregroundColor(.primary)
                                    if !d.advertised.isEmpty {
                                        Text(d.advertised.joined(separator: "  "))
                                            .font(.system(.caption2, design: .monospaced))
                                            .foregroundColor(.secondary)
                                            .lineLimit(3)
                                    }
                                }
                                Spacer()
                                if ble.connectedID == d.id {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
                                }
                                Text("\(d.rssi)")
                                    .font(.caption2)
                                    .foregroundColor(rssiColor(d.rssi))
                            }
                        }
                    }
                }
            }

            if !ble.tree.isEmpty {
                Section(header: Text("已连接：\(ble.connectedName ?? "")"),
                        footer: Text(ble.writableKey == nil ? "没有找到可写特征。" : "可写特征：\(ble.writableKey!)")) {
                    ForEach(Array(ble.tree.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .foregroundColor(line.hasPrefix("服务") || line.hasPrefix("共") ? .primary : .secondary)
                    }
                    HStack {
                        TextField("发一段 HEX，比如 01 02", text: $hexInput)
                            .font(.system(.caption, design: .monospaced))
                            .autocapitalization(.allCharacters)
                        Button("发送") { ble.send(hex: hexInput) }
                            .buttonStyle(.bordered)
                            .disabled(ble.writableKey == nil)
                    }
                }
            }

            Section {
                HStack {
                    Text("日志").font(.subheadline).bold()
                    Spacer()
                    Button(copied ? "已复制" : "复制全部") {
                        UIPasteboard.general.string = ble.copyAll()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
                    }
                    .font(.caption)
                    .disabled(ble.lines.isEmpty)
                }
                if ble.lines.isEmpty {
                    Text("还没有记录。")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                ForEach(Array(ble.lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.system(.caption2, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
        }
        .navigationTitle("蓝牙钥匙")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { ble.prepare() }
    }

    private func rssiColor(_ rssi: Int) -> Color {
        if rssi > -60 { return .green }
        if rssi > -80 { return .orange }
        return .secondary
    }

    /// pkd 就是车辆详情里的 keyId，不用抓包。先从 detail 取出来，再带着它去要钥匙包。
    private func pullKey() {
        let cred = store.credential
        guard cred.isReady else {
            keyRaw = "还没登录，先去登录一次。"
            return
        }
        loadingKey = true
        Task {
            do {
                var lines: [String] = []
                let detail = try await NokeyClient.shared.send(cred, path: "/vehicle/a/v5/detail",
                                                               body: ["sn": cred.sn, "version": "v5"])
                let d = (try? JSONSerialization.jsonObject(with: Data(detail.raw.utf8))) as? [String: Any]
                let data = (d?["data"] as? [String: Any]) ?? [:]
                let pkd = data["keyId"] as? String ?? ""
                let keyStatus = (data["keyStatus"] as? NSNumber)?.intValue
                let mac = data["macAddress"] as? String ?? ""
                let hasPkg = data["keyGenerateDetail"] != nil && !(data["keyGenerateDetail"] is NSNull)
                lines.append("钥匙包 pkd：\(pkd.isEmpty ? "详情里没有" : pkd)")
                lines.append("钥匙状态：\(keyStatus.map { "\($0)" } ?? "未知")\(keyStatus == 1 ? "（已激活）" : "")")
                lines.append("钥匙数据：\(hasPkg ? "服务端已生成" : "服务端还没生成")")
                lines.append("车机蓝牙 MAC：\(mac.isEmpty ? "未下发" : mac)")

                if pkd.isEmpty {
                    lines.append("")
                    lines.append("详情里拿不到 pkd，得先用官方 App 把钥匙包开出来。")
                } else {
                    let reply = try await NokeyClient.shared.send(cred, path: "/key/a/v1/key/download",
                                                                  body: ["sn": cred.sn, "pkd": pkd])
                    lines.append("")
                    lines.append("下载钥匙包：code \(reply.code)  \(reply.message)")
                    if reply.code == 11100010 {
                        lines.append("钥匙包还没在服务端生成好（keyGenerateDetail 为空），"
                                     + "这一步只能等官方 App 里那把钥匙真正下发。")
                    }
                    lines.append(reply.raw)
                }
                await MainActor.run {
                    keyRaw = lines.joined(separator: "\n")
                    loadingKey = false
                }
            } catch {
                await MainActor.run {
                    keyRaw = error.localizedDescription
                    loadingKey = false
                }
            }
        }
    }
}
