import SwiftUI
import WebKit

/// 3D 车模：真车网格（PassatB8Orbit.glb，96 个 mesh、24 张贴图）跑在 WKWebView 里的
/// three.js 场景中，资源全部来自 App 包内，不联网。
///
/// 资源为什么不走 file://：WKWebView 对 file:// 页面里的 fetch/XHR 一律按跨域拒绝，
/// GLTFLoader 一取 car.glb 就报 CORS，车模起不来。用自定义 scheme 承载，
/// 页面和资源同源，glb 才能真的读到。
struct CarSceneView: UIViewRepresentable {
    var doors: DoorState
    var windows: WindowState
    /// 空调开着的时候车模会自己把视角推进座舱
    var hvac: Bool = false

    func makeCoordinator() -> Bridge { Bridge() }

    func makeUIView(context: Context) -> WKWebView {
        let conf = WKWebViewConfiguration()
        conf.allowsInlineMediaPlayback = true
        conf.mediaTypesRequiringUserActionForPlayback = []
        conf.suppressesIncrementalRendering = true
        conf.setURLSchemeHandler(CarSchemeHandler(), forURLScheme: CarSchemeHandler.scheme)

        let wv = WKWebView(frame: .zero, configuration: conf)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        // 拖车模的时候别让触摸被系统延迟，也别让它冒泡去滚首页
        wv.scrollView.panGestureRecognizer.delaysTouchesBegan = false
        wv.scrollView.panGestureRecognizer.delaysTouchesEnded = false
        wv.scrollView.showsVerticalScrollIndicator = false
        wv.scrollView.showsHorizontalScrollIndicator = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.navigationDelegate = context.coordinator
        // 车模要能拖着转，所以交互得开着；它在 198pt 高的 hero 里，不会挡到别处
        wv.isUserInteractionEnabled = true

        if let url = URL(string: "\(CarSchemeHandler.scheme)://local/car3d.html") {
            wv.load(URLRequest(url: url))
        }
        context.coordinator.web = wv
        context.coordinator.pending = payload
        return wv
    }

    func updateUIView(_ wv: WKWebView, context: Context) {
        context.coordinator.push(payload)
    }

    /// 键名跟 carcar.js 里 SLOTS / GLASS_MAP 一一对应，改一个都得两边一起改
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
            "rearRightWindow": windows.rearRight,
            "hvac": hvac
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

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            loaded = false
        }
    }
}

/// 把包里的 car3d.html、三个 js 和 car.glb 通过 pwcar:// 暴露给页面
final class CarSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "pwcar"

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(URLError(.badURL))
            return
        }
        let name = url.lastPathComponent
        guard !name.isEmpty, let data = Self.read(name) else {
            let r = HTTPURLResponse(url: url, statusCode: 404, httpVersion: "HTTP/1.1", headerFields: nil)
                ?? URLResponse(url: url, mimeType: "text/plain", expectedContentLength: 0, textEncodingName: nil)
            urlSchemeTask.didReceive(r)
            urlSchemeTask.didReceive(Data())
            urlSchemeTask.didFinish()
            return
        }
        let headers = [
            "Content-Type": Self.mime(name),
            "Content-Length": String(data.count),
            "Cache-Control": "no-store"
        ]
        let r = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)
            ?? URLResponse(url: url, mimeType: Self.mime(name), expectedContentLength: data.count, textEncodingName: nil)
        urlSchemeTask.didReceive(r)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}

    private static func read(_ name: String) -> Data? {
        let ns = name as NSString
        let base = ns.deletingPathExtension
        let ext = ns.pathExtension
        if let u = Bundle.main.url(forResource: base, withExtension: ext) {
            return try? Data(contentsOf: u)
        }
        if let u = Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "CarScene") {
            return try? Data(contentsOf: u)
        }
        return nil
    }

    private static func mime(_ name: String) -> String {
        switch (name as NSString).pathExtension.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js":   return "text/javascript; charset=utf-8"
        case "glb":  return "model/gltf-binary"
        case "gltf": return "model/gltf+json"
        case "png":  return "image/png"
        case "json": return "application/json"
        default:     return "application/octet-stream"
        }
    }
}
