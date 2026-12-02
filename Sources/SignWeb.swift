import SwiftUI
import WebKit

/// 签到页在官方 H5 里完成：mweb 前面有阿里云 WAF，纯接口调用只会拿到一段 JS 挑战页，
/// 所以这里用 WebView 让页面自己跑完挑战，再在页面里自动点「签到」。
/// 一旦页面出现验证码/滑块，脚本立刻停手，交回人工。
final class SignWebController: UIViewController, WKNavigationDelegate {
    let web: WKWebView = {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        return WKWebView(frame: .zero, configuration: cfg)
    }()

    var onNote: ((String) -> Void)?
    var onSigned: (() -> Void)?

    private var tries = 0
    private var timer: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        web.navigationDelegate = self
        web.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(web)
        NSLayoutConstraint.activate([
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            web.topAnchor.constraint(equalTo: view.topAnchor),
            web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        if let u = URL(string: "https://mweb.mos.csvw.com/mos-mweb/app-misc/#/taskCenter?source=sign") {
            web.load(URLRequest(url: u))
        }
        timer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in
            self?.poke()
        }
    }

    deinit { timer?.invalidate() }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { poke() }

    private func poke() {
        tries += 1
        if tries > 14 {
            timer?.invalidate()
            onNote?("页面一直没出现签到按钮，手动点一下就行")
            return
        }
        let js = """
        (function(){
          var b = document.body;
          if (!b) return 'empty';
          var s = b.innerText || '';
          if (!s.trim()) return 'empty';
          if (/验证码|安全验证|拖动滑块|人机验证|滑动验证/.test(s)) return 'challenge';
          if (/签到成功|今日已签到|明天再来|已连续签到/.test(s)) return 'done';
          if (/登录|请先登录/.test(s) && !/签到/.test(s)) return 'login';
          var nodes = b.querySelectorAll('button, a, div, span, li');
          for (var i = 0; i < nodes.length; i++) {
            var t = (nodes[i].innerText || '').trim();
            if (t.length > 0 && t.length <= 10 && /^(立即签到|签到|今日签到|去签到|点击签到)$/.test(t)) {
              nodes[i].click();
              return 'tap';
            }
          }
          return 'wait';
        })();
        """
        web.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self = self else { return }
            let s = (result as? String) ?? ""
            DispatchQueue.main.async {
                switch s {
                case "done":
                    self.timer?.invalidate()
                    self.onNote?("今日签到已完成")
                    self.onSigned?()
                case "challenge":
                    self.timer?.invalidate()
                    self.onNote?("页面要求人机验证，请手动完成这一次")
                case "login":
                    self.timer?.invalidate()
                    self.onNote?("页面要求登录，先在这里登录一次")
                case "tap":
                    self.onNote?("已点击签到…")
                default:
                    break
                }
            }
        }
    }
}

struct SignWeb: UIViewControllerRepresentable {
    let onNote: (String) -> Void
    let onSigned: () -> Void

    func makeUIViewController(context: Context) -> SignWebController {
        let c = SignWebController()
        c.onNote = onNote
        c.onSigned = onSigned
        return c
    }

    func updateUIViewController(_ uiViewController: SignWebController, context: Context) {}
}

struct SignWebSheet: View {
    let onNote: (String) -> Void
    let onSigned: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            SignWeb(onNote: onNote, onSigned: onSigned)
                .navigationTitle("签到")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button("关闭") { dismiss() }
                    }
                }
        }
    }
}
