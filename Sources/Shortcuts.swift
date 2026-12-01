import Foundation
import UIKit

/// 官方「上汽大众」App 把自己的能力注册成了系统动作（App Intents），
/// 在「快捷指令」里能直接搜到。我们不去碰它的签名，而是让它自己干活：
/// 用 shortcuts://run-shortcut 去执行一条以官方动作拼好的快捷指令。
enum CarAction: String, CaseIterable, Identifiable {
    case unlock, lock, flash, find
    case windowOpen, windowClose
    case trunkOpen, trunkClose
    case climateOn, climateOff
    case engineOn, engineOff
    case status

    var id: String { rawValue }

    /// 官方动作在「快捷指令」搜索里的显示名
    var officialTitle: String {
        switch self {
        case .unlock:      return "解锁车辆"
        case .lock:        return "上锁车辆"
        case .flash:       return "闪灯"
        case .find:        return "寻车"
        case .windowOpen:  return "打开车窗"
        case .windowClose: return "关闭车窗"
        case .trunkOpen:   return "打开尾门"
        case .trunkClose:  return "关闭尾门"
        case .climateOn:   return "打开空调"
        case .climateOff:  return "关闭空调"
        case .engineOn:    return "打开引擎"
        case .engineOff:   return "关闭引擎"
        case .status:      return "查看车辆状态"
        }
    }

    var symbol: String {
        switch self {
        case .unlock:      return "lock.open.fill"
        case .lock:        return "lock.fill"
        case .flash:       return "light.beacon.max.fill"
        case .find:        return "location.circle.fill"
        case .windowOpen:  return "arrow.up.square.fill"
        case .windowClose: return "arrow.down.square.fill"
        case .trunkOpen:   return "cabinet.fill"
        case .trunkClose:  return "cabinet"
        case .climateOn:   return "snowflake"
        case .climateOff:  return "wind"
        case .engineOn:    return "engine.combustion.fill"
        case .engineOff:   return "engine.combustion"
        case .status:      return "car.fill"
        }
    }

    var title: String {
        switch self {
        case .unlock: return "解锁"
        case .lock:   return "上锁"
        case .flash:  return "闪灯"
        case .find:   return "寻车"
        case .status: return "查车况"
        default:      return officialTitle
        }
    }

    var isPrimary: Bool {
        switch self {
        case .unlock, .lock, .flash, .find, .status: return true
        default: return false
        }
    }
}

/// 把「动作」变成可调用的 URL。
enum ShortcutBridge {
    static let defaultPrefix = "PK"

    static func name(prefix: String, action: CarAction) -> String {
        let p = prefix.trimmingCharacters(in: .whitespacesAndNewlines)
        return p.isEmpty ? action.officialTitle : p + action.officialTitle
    }

    static func url(prefix: String, action: CarAction) -> URL? {
        var comps = URLComponents()
        comps.scheme = "shortcuts"
        comps.host = "run-shortcut"
        comps.queryItems = [
            URLQueryItem(name: "name", value: name(prefix: prefix, action: action)),
            URLQueryItem(name: "x-success", value: "passatkey://done"),
            URLQueryItem(name: "x-cancel", value: "passatkey://cancel"),
            URLQueryItem(name: "x-error", value: "passatkey://error")
        ]
        return comps.url
    }

    @discardableResult
    static func run(prefix: String, action: CarAction) -> Bool {
        guard let url = url(prefix: prefix, action: action) else { return false }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
        return true
    }
}
