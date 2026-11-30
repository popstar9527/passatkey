import Foundation
import CoreLocation

/// 从任意结构的车况响应里捞出我们关心的几个值。
/// 上汽大众的字段名未公开，因此这里对常见命名做模糊匹配，
/// 抓包后按实际返回体调整 keys 即可。
struct VehicleStatus {
    var rangeKm: Double?
    var odometerKm: Double?
    var locked: Bool?
    var latitude: Double?
    var longitude: Double?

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
        if let lat = firstNumber(in: root, keys: latKeys), let lng = firstNumber(in: root, keys: lngKeys) {
            status.latitude = lat
            status.longitude = lng
        }
        status.locked = firstBool(in: root, keys: ["locked", "islocked", "doorlock", "lockstatus"])
        return status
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
