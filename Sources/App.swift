import SwiftUI

@main
struct PassatKeyApp: App {
    var body: some Scene {
        WindowGroup {
            AppRoot()
                .onOpenURL { _ in
                    // 快捷指令执行完会通过 passatkey:// 回到这里，收到即可，无需处理
                }
        }
    }
}

/// 两套界面共用一份凭据：默认进「帕萨特随行」那套界面，
/// 右下角小齿轮可以切回 PassatKey 原生界面（设置也都在那边）。
struct AppRoot: View {
    @AppStorage("svw.passatkey.shell") private var useShell = true
    @StateObject private var store = NokeyStore()

    var body: some View {
        Group {
            if useShell {
                WebShellScreen(store: store)
            } else {
                RootView(nokey: store)
            }
        }
    }
}
