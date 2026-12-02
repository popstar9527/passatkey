import SwiftUI

/// 登录入口：手机号 + 短信验证码，一条链路走完就能控车。
/// 换车只需要在这里重新登录，凭据里会自动带出账号名下的车。
struct LoginView: View {
    @ObservedObject var nokey: NokeyStore
    var onSignedIn: (NokeyCredential, [VehicleSummary]) -> Void

    @Environment(\.presentationMode) private var presentationMode
    @State private var mobile: String = ""
    @State private var code: String = ""
    @State private var sending = false
    @State private var signing = false
    @State private var status: String?
    @State private var failed = false
    @State private var cooldown = 0
    @State private var timer: Timer?

    private var mobileValid: Bool {
        mobile.count == 11 && mobile.allSatisfy { $0.isNumber }
    }

    private var codeValid: Bool {
        code.count == 6 && code.allSatisfy { $0.isNumber }
    }

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("手机号"),
                        footer: Text("用上汽大众账号绑定的手机号，和官方 App 登录的是同一个账号。")) {
                    TextField("11 位手机号", text: $mobile)
                        .keyboardType(.numberPad)
                        .textContentType(.telephoneNumber)
                    Button {
                        sendCode()
                    } label: {
                        HStack {
                            Text(cooldown > 0 ? "\(cooldown) 秒后可重发" : "获取验证码")
                            Spacer()
                            if sending { ProgressView().scaleEffect(0.7) }
                        }
                    }
                    .disabled(!mobileValid || sending || cooldown > 0)
                }

                Section(header: Text("验证码")) {
                    TextField("6 位验证码", text: $code)
                        .keyboardType(.numberPad)
                        .textContentType(.oneTimeCode)
                    Button {
                        signIn()
                    } label: {
                        HStack {
                            Text("登录并绑定车辆")
                            Spacer()
                            if signing { ProgressView().scaleEffect(0.7) }
                        }
                    }
                    .disabled(!codeValid || signing)
                }

                if let status {
                    Section {
                        Text(status)
                            .font(.footnote)
                            .foregroundColor(failed ? .red : .secondary)
                    }
                }

                Section(footer: Text("登录成功后车控凭据留在本机，换车只要重新登录一次，不用改任何设置。凭据有效期约 30 天。")) {
                    EmptyView()
                }
            }
            .navigationTitle("登录上汽大众账号")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { presentationMode.wrappedValue.dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func sendCode() {
        sending = true
        status = nil
        failed = false
        let phone = mobile
        Task {
            do {
                _ = try await MosClient.shared.sendSms(mobile: phone)
                await MainActor.run {
                    sending = false
                    status = "验证码已发送，注意查收短信"
                    startCooldown()
                }
            } catch {
                await MainActor.run {
                    sending = false
                    failed = true
                    status = error.localizedDescription
                }
            }
        }
    }

    private func signIn() {
        signing = true
        status = "正在登录…"
        failed = false
        let phone = mobile
        let sms = code
        Task {
            do {
                await MainActor.run { status = "正在换取车控凭据…" }
                let (fresh, cars) = try await NokeyClient.shared.signIn(mobile: phone, smsCode: sms)
                await MainActor.run {
                    signing = false
                    nokey.credential = fresh
                    status = cars.isEmpty
                        ? "登录成功，但这个账号下没有绑定的车"
                        : "登录成功：\(cars.first?.name ?? "")　\(cars.first?.modelName ?? "")"
                    onSignedIn(fresh, cars)
                }
            } catch {
                await MainActor.run {
                    signing = false
                    failed = true
                    status = error.localizedDescription
                }
            }
        }
    }

    private func startCooldown() {
        cooldown = 60
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            if cooldown <= 1 {
                t.invalidate()
                cooldown = 0
            } else {
                cooldown -= 1
            }
        }
    }
}
