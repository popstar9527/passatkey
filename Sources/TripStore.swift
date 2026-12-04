import Foundation
import Combine

/// 一次车况采样：时间、总里程、剩余油量。
/// 官方行程统计走的是带客户端证书的 mTLS 网关，外部拿不到，
/// 所以这里把每次刷新拿到的里程/油量攒起来，自己算日、周、月的账。
struct TripSample: Codable, Identifiable {
    var id: Double { t }
    var t: Double      // unix 时间戳
    var km: Double     // 总里程
    var oil: Double    // 剩余油量 L
}

struct TripBucket: Identifiable {
    let id: Int
    let label: String?
    let km: Double
}

struct TripSummary {
    var km: Double = 0
    var seconds: Double = 0
    var fuel: Double = 0
    var hasFuel = false

    var avgSpeed: Double? {
        guard seconds > 60, km > 0.5 else { return nil }
        return km / (seconds / 3600)
    }

    var avgFuel: Double? {
        guard hasFuel, km > 1, fuel > 0 else { return nil }
        return fuel / km * 100
    }
}

enum TripRange: Int, CaseIterable {
    case day, week, month

    var title: String {
        switch self {
        case .day:   return "日"
        case .week:  return "周"
        case .month: return "月"
        }
    }
}

final class TripStore: ObservableObject {
    static let shared = TripStore()

    @Published private(set) var samples: [TripSample] = []

    private let key = "svw.passatkey.tripSamples.v1"
    private let keepDays: Double = 120

    init() { load() }

    // MARK: - 采样

    /// 每次刷新车况成功后调一次。里程没变就跳过，避免一天几百条重复。
    func record(km: Double?, oil: Double?) {
        guard let km, km > 0 else { return }
        let now = Date().timeIntervalSince1970
        if let last = samples.last {
            if now - last.t < 25, abs(last.km - km) < 0.01 { return }
            // 里程倒退或一次跳 500km，说明换了车或数据异常，丢掉这条
            if km < last.km - 1 || km > last.km + 500 { return }
        }
        samples.append(TripSample(t: now, km: km, oil: oil ?? samples.last?.oil ?? 0))
        let cutoff = now - keepDays * 86400
        if let first = samples.first, first.t < cutoff {
            samples.removeAll { $0.t < cutoff }
        }
        save()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let list = try? JSONDecoder().decode([TripSample].self, from: data) else { return }
        samples = list
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(samples) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    // MARK: - 区间

    /// 日 = 当天；周 = 本周一到现在；月 = 本月 1 号到现在
    func interval(_ range: TripRange, on day: Date = Date()) -> DateInterval {
        let cal = Calendar.current
        let startOfDay = cal.startOfDay(for: day)
        var start = startOfDay
        switch range {
        case .day:
            start = startOfDay
        case .week:
            start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? startOfDay
        case .month:
            start = cal.dateInterval(of: .month, for: day)?.start ?? startOfDay
        }
        let end = cal.date(byAdding: .day, value: 1, to: startOfDay) ?? day
        return DateInterval(start: start, end: end)
    }

    func summary(_ range: TripRange, on day: Date = Date()) -> TripSummary {
        let box = interval(range, on: day)
        return aggregate(from: box.start, to: box.end)
    }

    private func aggregate(from start: Date, to end: Date) -> TripSummary {
        let list = samples.filter { $0.t >= start.timeIntervalSince1970 && $0.t < end.timeIntervalSince1970 }
        var result = TripSummary()
        guard list.count >= 2 else { return result }
        for i in 1..<list.count {
            let a = list[i - 1]
            let b = list[i]
            let dk = b.km - a.km
            let dt = b.t - a.t
            if dk > 0, dk < 300 { result.km += dk }
            // 有位移、间隔合理才算在开，单段最多算 5 分钟，避免停车过夜被算成驾驶时长
            if dk > 0.1, dk < 5, dt > 0, dt < 900 {
                result.seconds += min(dt, 300)
            }
            let df = a.oil - b.oil
            if df > 0, df <= 60 {
                result.fuel += df
                result.hasFuel = true
            }
        }
        return result
    }

    // MARK: - 柱状图数据

    func buckets(_ range: TripRange, on day: Date = Date()) -> [TripBucket] {
        let cal = Calendar.current
        let base = cal.startOfDay(for: day)
        var out: [TripBucket] = []
        switch range {
        case .day:
            for h in 0..<24 {
                let s = cal.date(byAdding: .hour, value: h, to: base) ?? base
                let e = cal.date(byAdding: .hour, value: 1, to: s) ?? s
                out.append(TripBucket(id: h,
                                      label: h % 6 == 0 ? "\(h)" : nil,
                                      km: aggregate(from: s, to: e).km))
            }
        case .week:
            let start = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? base
            for i in 0..<7 {
                let s = cal.date(byAdding: .day, value: i, to: start) ?? start
                let e = cal.date(byAdding: .day, value: 1, to: s) ?? s
                let comp = cal.dateComponents([.month, .day], from: s)
                out.append(TripBucket(id: i,
                                      label: "\(comp.month ?? 0)/\(comp.day ?? 0)",
                                      km: aggregate(from: s, to: e).km))
            }
        case .month:
            let start = cal.dateInterval(of: .month, for: day)?.start ?? base
            let days = cal.range(of: .day, in: .month, for: day)?.count ?? 30
            for i in 0..<days {
                let s = cal.date(byAdding: .day, value: i, to: start) ?? start
                let e = cal.date(byAdding: .day, value: 1, to: s) ?? s
                out.append(TripBucket(id: i,
                                      label: (i + 1) % 7 == 1 ? "\(i + 1)日" : nil,
                                      km: aggregate(from: s, to: e).km))
            }
        }
        return out
    }

    /// 图上方那行小字：日 = 2026年12月4日；周 = 12月1日至12月7日；月 = 2026年12月
    func periodText(_ range: TripRange, on day: Date = Date()) -> String {
        let cal = Calendar.current
        let f = DateFormatter()
        switch range {
        case .day:
            f.dateFormat = "yyyy年M月d日"
            return f.string(from: day)
        case .week:
            let box = interval(range, on: day)
            let end = cal.date(byAdding: .day, value: 6, to: box.start) ?? box.start
            f.dateFormat = "M月d日"
            return f.string(from: box.start) + "至" + f.string(from: end)
        case .month:
            f.dateFormat = "yyyy年M月"
            return f.string(from: day)
        }
    }
}
