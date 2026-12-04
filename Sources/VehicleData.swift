import Foundation
import CoreLocation

/// 从任意结构的车况响应里捞出我们关心的几个值。
/// 上汽大众的字段名未公开，因此这里对常见命名做模糊匹配，
/// 抓包后按实际返回体调整 keys 即可。
struct VehicleStatus {
    var rangeKm: Double?
    var odometerKm: Double?
    var oilL: Double?
    var locked: Bool?
    var latitude: Double?
    var longitude: Double?
    var doors: DoorState = .closed
    var windows: WindowState = .closed
    /// 下面几项来自 pstateData 实测标定（2026-12-04 与官方 App 逐项核对一致）
    var insideTemp: Double?
    var outsideTemp: Double?
    var voltage: Double?

    var coordinate: CLLocationCoordinate2D? {
        guard let latitude, let longitude else { return nil }
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { return nil }
        guard latitude != 0 || longitude != 0 else { return nil }
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    static let empty = VehicleStatus()
}

enum VehicleStatusParser {
    private static let rangeKeys = [
        "range", "remainrange", "residualrange", "evrange", "oilrange", "fuelrange",
        "endurance", "surplusrange", "remainingrange", "remainkm", "restkm",
        "续航", "剩余里程", "剩余公里"
    ]

    private static let odometerKeys = [
        "mileage", "odometer", "totalmileage", "totalodometer", "totalkm",
        "里程", "总里程"
    ]

    private static let latKeys = ["lat", "latitude", "纬度"]
    private static let lngKeys = ["lng", "lon", "long", "longitude", "经度"]

    static func parse(_ body: String) -> VehicleStatus {
        guard let data = body.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return .empty
        }
        var status = VehicleStatus()
        status.rangeKm = firstNumber(in: root, keys: rangeKeys)
        status.odometerKm = firstNumber(in: root, keys: odometerKeys)
        // 真实油量/里程不在 JSON 字段里，而在 pstateData 这段 28 字节的二进制帧内。
        // 实测标定（2026-12-03，与官方 App 核对一致）：
        //   [10]      剩余油量 L（0x1a = 26L）
        //   [11...14] 总里程 km，大端 32 位（0x00006369 = 25449km）
        //   [7]       车内温度，x*0.5
        //   [9]       电瓶电压，x*0.1
        if let b64 = firstString(in: root, keys: ["pstatedata"]),
           let raw = Data(base64Encoded: b64) {
            let bytes = [UInt8](raw)
            if bytes.count >= 15 {
                let mile = (UInt32(bytes[11]) << 24) | (UInt32(bytes[12]) << 16)
                    | (UInt32(bytes[13]) << 8) | UInt32(bytes[14])
                if mile > 0, mile < 2_000_000 { status.odometerKm = Double(mile) }
                if bytes[10] > 0, bytes[10] <= 120 { status.oilL = Double(bytes[10]) }
                // [7] 车内 [8] 车外（x*0.5 度），[9] 电瓶电压（x*0.1 V）
                if bytes[7] > 0, bytes[7] < 200 { status.insideTemp = Double(bytes[7]) * 0.5 }
                if bytes[8] > 0, bytes[8] < 200 { status.outsideTemp = Double(bytes[8]) * 0.5 }
                if bytes[9] > 80, bytes[9] < 160 { status.voltage = Double(bytes[9]) * 0.1 }
            }
        }
        if let lat = firstNumber(in: root, keys: latKeys), let lng = firstNumber(in: root, keys: lngKeys) {
            status.latitude = lat
            status.longitude = lng
        }
        status.locked = firstBool(in: root, keys: ["locked", "islocked", "doorlock", "lockstatus"])
        status.doors = parseDoors(in: root)
        status.windows = parseWindows(in: root)
        return status
    }

    /// 四个车窗：键名里带 window / 车窗 / 玻璃 + 位置，值 0/1 或 open/close
    private static func parseWindows(in any: Any) -> WindowState {
        var state = WindowState()

        func visit(_ node: Any) {
            if let dict = node as? [String: Any] {
                for (rawKey, value) in dict {
                    let key = rawKey.lowercased()
                    guard key.contains("window") || key.contains("车窗") || key.contains("玻璃") else { continue }
                    guard let open = isOpenValue(value) else { continue }
                    if matches(key, ["fl", "lf", "frontleft", "leftfront", "左前", "driver"]) {
                        state.frontLeft = state.frontLeft || open
                    } else if matches(key, ["fr", "rf", "frontright", "rightfront", "右前", "passenger"]) {
                        state.frontRight = state.frontRight || open
                    } else if matches(key, ["rl", "lr", "rearleft", "leftrear", "左后"]) {
                        state.rearLeft = state.rearLeft || open
                    } else if matches(key, ["rr", "rearright", "rightrear", "右后"]) {
                        state.rearRight = state.rearRight || open
                    }
                }
                for (_, value) in dict { visit(value) }
            } else if let array = node as? [Any] {
                for value in array { visit(value) }
            }
        }

        visit(any)
        return state
    }

    /// 从响应里捞出四门开合状态。字段名同样未公开，按位置关键词做模糊推断：
    /// 键里出现 door / 门 + fl、fr、rl、rr 或 frontleft、rearright 之类就归到对应车门；
    /// 只有“有个门开着”但没说是哪扇时，按主驾门处理。
    private static func parseDoors(in any: Any) -> DoorState {
        var state = DoorState()
        var foundPositional = false
        var foundGeneric = false

        func visit(_ node: Any) {
            if let dict = node as? [String: Any] {
                for (rawKey, value) in dict {
                    let key = rawKey.lowercased()
                    let mentionsDoor = key.contains("door") || key.contains("车门") || key.contains("门")
                    let mentionsTrunk = key.contains("trunk") || key.contains("tailgate") || key.contains("后备") || key.contains("尾门")
                    guard (mentionsDoor || mentionsTrunk), !key.contains("lock") else { continue }
                    guard let open = isOpenValue(value) else { continue }

                    if mentionsTrunk {
                        state.trunk = state.trunk || open
                        continue
                    }

                    if matches(key, ["fl", "lf", "frontleft", "leftfront", "左前", "driver"]) {
                        state.frontLeft = state.frontLeft || open
                        foundPositional = true
                    } else if matches(key, ["fr", "rf", "frontright", "rightfront", "右前", "passenger"]) {
                        state.frontRight = state.frontRight || open
                        foundPositional = true
                    } else if matches(key, ["rl", "lr", "rearleft", "leftrear", "左后"]) {
                        state.rearLeft = state.rearLeft || open
                        foundPositional = true
                    } else if matches(key, ["rr", "rearright", "rightrear", "右后"]) {
                        state.rearRight = state.rearRight || open
                        foundPositional = true
                    } else if open {
                        foundGeneric = true
                    }
                }
                for (_, value) in dict { visit(value) }
            } else if let array = node as? [Any] {
                for value in array { visit(value) }
            }
        }

        visit(any)
        if !foundPositional && foundGeneric { state.generic = true }
        return state
    }

    private static func matches(_ key: String, _ hints: [String]) -> Bool { hints.contains { key.contains($0) } }

    private static func isOpenValue(_ value: Any) -> Bool? {
        if let b = value as? Bool { return b }
        if let n = value as? NSNumber {
            let d = n.doubleValue
            if d == 0 || d == 1 { return d == 1 }
            return nil
        }
        if let s = value as? String {
            let t = s.trimmingCharacters(in: .whitespaces).lowercased()
            if ["1", "true", "open", "opened", "开", "开启", "已开"].contains(t) { return true }
            if ["0", "false", "close", "closed", "关", "关闭", "已关"].contains(t) { return false }
            return nil
        }
        return nil
    }

    private static func firstString(in any: Any, keys: [String]) -> String? {
        if let dict = any as? [String: Any] {
            for (key, value) in dict where keys.contains(key.lowercased()) {
                if let s = value as? String, !s.isEmpty { return s }
            }
            for (_, value) in dict {
                if let found = firstString(in: value, keys: keys) { return found }
            }
        } else if let array = any as? [Any] {
            for value in array {
                if let found = firstString(in: value, keys: keys) { return found }
            }
        }
        return nil
    }

    private static func firstNumber(in any: Any, keys: [String]) -> Double? {
        if let dict = any as? [String: Any] {
            for (key, value) in dict {
                if keys.contains(key.lowercased()), let number = toDouble(value) {
                    return number
                }
            }
            for (_, value) in dict {
                if let found = firstNumber(in: value, keys: keys) { return found }
            }
        } else if let array = any as? [Any] {
            for value in array {
                if let found = firstNumber(in: value, keys: keys) { return found }
            }
        }
        return nil
    }

    private static func firstBool(in any: Any, keys: [String]) -> Bool? {
        if let dict = any as? [String: Any] {
            for (key, value) in dict where keys.contains(key.lowercased()) {
                if let b = value as? Bool { return b }
                if let n = value as? NSNumber { return n.boolValue }
            }
            for (_, value) in dict {
                if let found = firstBool(in: value, keys: keys) { return found }
            }
        } else if let array = any as? [Any] {
            for value in array {
                if let found = firstBool(in: value, keys: keys) { return found }
            }
        }
        return nil
    }

    private static func toDouble(_ value: Any) -> Double? {
        if let d = value as? Double { return d }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String {
            let cleaned = s.replacingOccurrences(of: ",", with: "")
                .replacingOccurrences(of: "km", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: .whitespaces)
            return Double(cleaned)
        }
        return nil
    }
}
