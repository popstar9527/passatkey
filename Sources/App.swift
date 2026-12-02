import SwiftUI

@main
struct PassatKeyApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        WindowGroup {
            RootView(nokey: .shared)
                .onAppear { Background.schedule() }
                .onOpenURL { _ in
                    // 快捷指令执行完会通过 passatkey:// 回到这里，收到即可，无需处理
                }
        }
    }
}
