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
///
/// 另外有个防卡死的兜底：进壳启动会先落一个 `shellBoot` 标记，
/// 壳里第一条消息回来才清掉。下次启动如果发现标记还在，说明上次进壳
/// 之后没活到那一步（崩过或者被系统杀掉），就自动回落原生界面，
/// 免得一直闪退又没法改设置。
struct AppRoot: View {
    @AppStorage("svw.passatkey.shell") private var useShell = true
    @StateObject private var store = NokeyStore()
    @State private var decided = false

    var body: some View {
        Group {
            if decided {
                if useShell {
                    WebShellScreen(store: store)
                } else {
                    RootView(nokey: store)
                }
            } else {
                Color.black.ignoresSafeArea()
            }
        }
        .onAppear {
            // 先判断再决定这一帧造哪个界面，崩溃过的手机上不会再进壳
            let defaults = UserDefaults.standard
            if defaults.bool(forKey: "svw.passatkey.shellBoot") {
                useShell = false
                defaults.set(false, forKey: "svw.passatkey.shell")
                defaults.set(false, forKey: "svw.passatkey.shellBoot")
            } else if useShell {
                defaults.set(true, forKey: "svw.passatkey.shellBoot")
            }
            decided = true
        }
    }
}
