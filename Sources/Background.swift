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
        // 这台带关节的 Passat B8 从 1.8.0 起是默认车模，设置页里还能切回保守网格
        if !UserDefaults.standard.bool(forKey: "svw.passatkey.orbitDefaulted") {
            UserDefaults.standard.set(true, forKey: "svw.passatkey.orbitModel")
            UserDefaults.standard.set(true, forKey: "svw.passatkey.orbitDefaulted")
        }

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

    /// 后台只干两件事：核对车况、当天没签就补签。
    static func run(_ task: BGAppRefreshTask) {
        schedule()

        let work = Task<Bool, Never> { () -> Bool in
            let cred = NokeyStore.loadCredential()
            guard cred.canControl else { return false }

            var ok = false
            if let reply = try? await NokeyClient.shared.vehicleState(cred) {
                if reply.ok { ok = true }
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
                                                                        userId: cred.mosUserId),
                       done {
                        UserDefaults.standard.set(today, forKey: "svw.passatkey.lastSignDay")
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
