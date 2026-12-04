import Foundation
import UIKit
import BackgroundTasks

final class AppDelegate: NSObject, UIApplicationDelegate {
    static let refreshID = "com.svw.passatkey.refresh"

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // 装完默认就把后台刷新和自动签到打开，设置页还能关
        if !UserDefaults.standard.bool(forKey: "svw.passatkey.defaultsDone") {
            UserDefaults.standard.set(true, forKey: "svw.passatkey.bgRefresh")
            UserDefaults.standard.set(true, forKey: "svw.passatkey.autoSign")
            UserDefaults.standard.set(true, forKey: "svw.passatkey.defaultsDone")
        }
        // 车模已下掉，这里顺手清掉旧的默认标记，避免老设备留着无效开关
        UserDefaults.standard.removeObject(forKey: "svw.passatkey.orbitModel")
        UserDefaults.standard.removeObject(forKey: "svw.passatkey.orbitDefaulted")

        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshID, using: nil) { task in
            guard let refresh = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Background.run(refresh)
        }
        return true
    }

    func applicationDidEnterBackground(_ application: UIApplication) {
        Background.schedule()
    }
}

enum Background {
    /// 预约下一次唤醒。iOS 只看最早时间，真的什么时候叫醒由系统按使用习惯决定。
    static func schedule() {
        guard UserDefaults.standard.bool(forKey: "svw.passatkey.bgRefresh") else { return }
        let request = BGAppRefreshTaskRequest(identifier: AppDelegate.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    /// 后台只干三件事：读一次车况并落一条采样、令牌过期顺手换掉、当天没签就补签。
    static func run(_ task: BGAppRefreshTask) {
        schedule()

        let work = Task<Bool, Never> { () -> Bool in
            let cred = NokeyStore.loadCredential()
            guard cred.canControl else { return false }

            var ok = false
            // 用会自愈的那个接口：后台跑起来没人看着，令牌过期也得自己换，
            // 不然这一趟白跑，采样就断了。
            if let (reply, renewed) = try? await NokeyClient.shared.vehicleStateRenewing(cred) {
                if let renewed {
                    await MainActor.run { NokeyStore.shared.credential = renewed }
                }
                if reply.ok {
                    ok = true
                    let parsed = VehicleStatusParser.parse(reply.raw)
                    let km = parsed.odometerKm
                    let oil = parsed.oilL
                    // 切到后台这段时间的里程，就靠这一条条采样凑出来
                    await MainActor.run { TripStore.shared.record(km: km, oil: oil) }
                    // 顺手存一份原始回复，前台一打开就有数，不用等第一次请求回来
                    UserDefaults.standard.set(reply.raw, forKey: "svw.passatkey.lastState")
                    UserDefaults.standard.set(Date().timeIntervalSince1970,
                                              forKey: "svw.passatkey.lastStateAt")
                }
                if NokeyClient.isAuthExpired(code: reply.code, message: reply.message) {
                    UserDefaults.standard.set(Date().timeIntervalSince1970,
                                              forKey: "svw.passatkey.bgLast")
                    return false
                }
            }

            if UserDefaults.standard.bool(forKey: "svw.passatkey.autoSign") {
                let signedDay = UserDefaults.standard.string(forKey: "svw.passatkey.lastSignDay") ?? ""
                let today = dayKey()
                if signedDay != today, !cred.mosAccessToken.isEmpty, !cred.mosUserId.isEmpty {
                    if let done = try? await MosClient.shared.submitSign(token: cred.mosAccessToken,
                                                                        userId: cred.mosUserId) {
                        if done.signed {
                            UserDefaults.standard.set(today, forKey: "svw.passatkey.lastSignDay")
                        }
                        ok = true
                    }
                }
            }

            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "svw.passatkey.bgLast")
            return ok
        }

        task.expirationHandler = { work.cancel() }
        Task {
            let ok = await work.value
            task.setTaskCompleted(success: ok)
        }
    }

    static func dayKey() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.string(from: Date())
    }
}
