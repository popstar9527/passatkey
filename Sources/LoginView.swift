import SwiftUI
import WebKit

/// 登录入口：主通道是「官方 App 同源的短信登录接口」，
/// 备用通道是内置网页登录（登录后回收 cookie 当请求头用）。
struct LoginView: View {
    @ObservedObject var store: ConfigStore
    @Environment(\.presentationMode) private var presentationMode

    @State private var mode = 0
    @State private var phone = ""
    @State private var code = ""
    @State private var message = ""
    @State private var busy = false
    @StateObject private var webModel = WebLoginModel()

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("登录方式", selection: $mode) {
                    Text("手机号验证码").tag(0)
                    Text("网页登录").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 20)
                .padding(.top, 12)

                if mode == 0 {
                    smsForm
                } else {
                    webForm
                }

                if !message.isEmpty {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                        .padding(.top, 10)
                }

                Spacer(minLength: 0)
            }
            .navigationTitle(store.config.isLoggedIn ? "已登录" : "登录上汽大众账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
            .onAppear {
                phone = store.config.phone
            }
        }
        .navigationViewStyle(.stack)
    }

    private var smsForm: some View {
        VStack(spacing: 14) {
            TextField("手机号", text: $phone)
                .keyboardType(.numberPad)
                .textContentType(.telephoneNumber)
                .padding(12)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)

            HStack(spacing: 10) {
                TextField("短信验证码", text: $code)
                    .keyboardType(.numberPad)
                    .padding(12)
                    .background(Color(.secondarySystemBackground))
                    .cornerRadius(12)

                Button(busy ? "…" : "获取验证码") { sendCode() }
                    .font(.footnote)
                    .disabled(busy)
                    .frame(width: 96, height: 44)
                    .background(Color(.tertiarySystemBackground))
                    .cornerRadius(12)
            }

            Button {
                verify()
            } label: {
                HStack {
                    if busy { ProgressView() }
                    Text("登录").font(.headline)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(Color.blue)
                .foregroundColor(.white)
                .cornerRadius(14)
            }
            .disabled(busy)

            Text("走的是官方 App 同源接口：先填“发送验证码”和“登录验证”两个接口路径（在设置页），登录成功后 token 会保存下来，之后车控请求自动带上。")
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(20)
    }

    private var webForm: some View {
        VStack(spacing: 12) {
            WebLoginView(urlString: store.config.webLoginURL, model: webModel)
                .frame(height: 430)
                .cornerRadius(12)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(.separator), lineWidth: 1))
                .padding(.horizontal, 20)
                .padding(.top, 12)

            HStack(spacing: 12) {
                Button {
                    webModel.cookieText { text in
                        guard text.contains("=") else {
                            message = "没读到 cookie，请先在网页里完成登录"
                            return
                        }
                        var config = store.config
                        let existing = HeaderParser.parse(config.headersText)
                        var lines = existing.map { "\($0.key): \($0.value)" }
                        lines.append("Cookie: \(text)")
                        config.headersText = lines.joined(separator: "\n")
                        store.config = config
                        message = "已保存网页登录凭据，可以回首页试车况了"
                    }
                } label: {
                    Label("我已登录，读取凭据", systemImage: "key.fill")
                        .font(.footnote)
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(12)

                if store.config.isLoggedIn {
                    Text("凭据已保存").font(.caption).foregroundColor(.green)
                }
            }
            .padding(.horizontal, 20)

            Text("网页登录地址默认指向 dealer.svw-volkswagen.com 的统一登录页，可在设置页改成抓包看到的登录域名。")
                .font(.caption2)
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
        }
    }

    private func sendCode() {
        guard !phone.isEmpty else { message = "先填手机号"; return }
        busy = true
        var config = store.config
        config.phone = phone
        store.config = config
        let client = SVWClient(config: config)
        Task {
            do {
                let result = try await client.send(title: "发送验证码",
                                                   path: config.smsSendPath,
                                                   body: ["phone": phone, "mobile": phone])
                await MainActor.run {
                    message = "发送验证码 HTTP \(result.status)：\(String(result.body.prefix(140)))"
                    busy = false
                }
            } catch {
                await MainActor.run { message = error.localizedDescription; busy = false }
            }
        }
    }

    private func verify() {
        guard !phone.isEmpty, !code.isEmpty else { message = "手机号和验证码都要填"; return }
        busy = true
        let config = store.config
        let client = SVWClient(config: config)
        Task {
            do {
                let result = try await client.send(title: "登录验证",
                                                   path: config.smsVerifyPath,
                                                   body: ["phone": phone, "mobile": phone,
                                                          "code": code, "smsCode": code, "verifyCode": code])
                await MainActor.run {
                    guard let data = result.body.data(using: .utf8),
                          let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                          let token = JSONPathValue.string(config.tokenKeyPath, in: json) else {
                        message = "登录返回里没找到 token（HTTP \(result.status)），检查 tokenKeyPath：\(config.tokenKeyPath)"
                        busy = false
                        return
                    }
                    var next = config
                    next.token = token
                    store.config = next
                    message = "登录成功，token 已保存，回首页即可控车"
                    busy = false
                }
            } catch {
                await MainActor.run { message = error.localizedDescription; busy = false }
            }
        }
    }
}

final class WebLoginModel: ObservableObject {
    weak var webView: WKWebView?

    func cookieText(_ completion: @escaping (String) -> Void) {
        guard let webView else { completion(""); return }
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { cookies in
            let text = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            DispatchQueue.main.async { completion(text) }
        }
    }
}

struct WebLoginView: UIViewRepresentable {
    let urlString: String
    @ObservedObject var model: WebLoginModel

    func makeUIView(context: Context) -> WKWebView {
        let web = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        web.navigationDelegate = context.coordinator
        model.webView = web
        if let url = URL(string: urlString) {
            web.load(URLRequest(url: url))
        }
        return web
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        model.webView = uiView
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {}
}
