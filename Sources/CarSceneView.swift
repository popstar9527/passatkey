import SwiftUI
import WebKit

/// 3D 车模。本地 three.js 场景（Sources/CarScene），不联网、不读远程资源。
/// 四扇门、四扇车窗、尾门、引擎盖都是独立节点：门绕铰链转开，窗降到窗槽里，
/// 开着的那一块会亮起来，关着保持车漆色。
struct CarSceneView: UIViewRepresentable {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool

    func makeCoordinator() -> Bridge { Bridge() }

    func makeUIView(context: Context) -> WKWebView {
        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []
        conf.suppressesIncrementalRendering = true

        let wv = WKWebView(frame: .zero, configuration: conf)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.showsVerticalScrollIndicator = false
        wv.scrollView.showsHorizontalScrollIndicator = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.navigationDelegate = context.coordinator
        wv.isUserInteractionEnabled = true

        if let url = Bundle.main.url(forResource: "car3d", withExtension: "html") {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        context.coordinator.web = wv
        context.coordinator.pending = payload
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        context.coordinator.push(payload)
    }

    /// 键名跟 vehicle-scene.js 里 parts 的 id 一一对应，改一个都得两边一起改
    private var payload: [String: Bool] {
        [
            "frontLeftDoor": doors.frontLeft || doors.generic,
            "frontRightDoor": doors.frontRight,
            "rearLeftDoor": doors.rearLeft,
            "rearRightDoor": doors.rearRight,
            "trunk": doors.trunk,
            "frontLeftWindow": windows.frontLeft,
            "frontRightWindow": windows.frontRight,
            "rearLeftWindow": windows.rearLeft,
            "rearRightWindow": windows.rearRight
        ]
    }

    final class Bridge: NSObject, WKNavigationDelegate {
        weak var web: WKWebView?
        var pending: [String: Bool] = [:]
        private var loaded = false

        func push(_ state: [String: Bool]) {
            pending = state
            guard loaded, let web else { return }
            let body = state.keys.sorted().map { key in
                let on = state[key] == true
                return "\"\(key)\":{\"active\":\(on ? "true" : "false")}"
            }.joined(separator: ",")
            web.evaluateJavaScript("window.__setCar && window.__setCar({\(body)})",
                                   completionHandler: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            loaded = true
            push(pending)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            loaded = false
        }
    }
}
