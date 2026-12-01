import SwiftUI

@main
struct PassatKeyApp: App {
    var body: some Scene {
        WindowGroup {
            RootView()
                .onOpenURL { _ in
                    // 快捷指令执行完会通过 passatkey:// 回到这里，收到即可，无需处理
                }
        }
    }
}
