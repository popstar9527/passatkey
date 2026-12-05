import SwiftUI

/// 四扇门 + 尾门的开合状态
struct DoorState: Equatable {
    var frontLeft = false
    var frontRight = false
    var rearLeft = false
    var rearRight = false
    var generic = false
    var trunk = false

    static let closed = DoorState()

    var anyOpen: Bool { frontLeft || frontRight || rearLeft || rearRight || generic || trunk }

    var openCount: Int {
        [frontLeft || generic, frontRight, rearLeft, rearRight].filter { $0 }.count
    }

    var summary: String {
        var parts: [String] = []
        if frontLeft || generic { parts.append("主驾门") }
        if frontRight { parts.append("副驾门") }
        if rearLeft { parts.append("左后门") }
        if rearRight { parts.append("右后门") }
        if trunk { parts.append("尾门") }
        return parts.isEmpty ? "车门全关" : parts.joined(separator: "、") + " 开启"
    }
}

/// 四个车窗的开合状态
struct WindowState: Equatable {
    var frontLeft = false
    var frontRight = false
    var rearLeft = false
    var rearRight = false

    static let closed = WindowState()

    var openCount: Int {
        [frontLeft, frontRight, rearLeft, rearRight].filter { $0 }.count
    }

    var summary: String {
        openCount == 0 ? "车窗全关" : "\(openCount) 扇车窗开启"
    }

    /// 逐扇点名，跟车模上发蓝光的那几块一一对应
    var detail: String {
        var parts: [String] = []
        if frontLeft { parts.append("主驾窗") }
        if frontRight { parts.append("副驾窗") }
        if rearLeft { parts.append("左后窗") }
        if rearRight { parts.append("右后窗") }
        return parts.isEmpty ? "车窗全关" : parts.joined(separator: "、") + " 开"
    }
}

// MARK: - 车况动画

/// 俯视的车。不开模型、不读资源，纯 SwiftUI 画的。
/// 颜色就是状态：门开 → 橙色门叶向外转出并发光；窗开 → 蓝色玻璃降到窗槽底部并发光。
/// 关着的东西一律压成深灰，跟深色车漆几乎同色，一眼扫过去只看得见「有颜色的那几处」。
struct CarStatusView: View {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool

    @State private var beam = false
    @State private var ripple: CGFloat = 0
    @State private var rippleOpacity: Double = 0

    private let doorTint = Color(red: 1.00, green: 0.62, blue: 0.16)
    private let glassTint = Color(red: 0.24, green: 0.72, blue: 1.00)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // 车身按实车俯视比例画：帕萨特 4.94 x 1.84，约 2.7 : 1。
            // 画完整体转 90° 横过来摆，所以这里的「高」是车长、「宽」是车宽。
            let bodyW = min(w * 0.42, 160)
            let bodyH = min(h * 0.88, 380)

            ZStack {
                Ellipse()
                    .fill(Color(red: 0.12, green: 0.44, blue: 0.96).opacity(locked ? 0.05 : 0.16))
                    .frame(width: bodyW * 2.0, height: bodyH * 0.5)
                    .blur(radius: 26)
                    .offset(y: bodyH * 0.30)

                Circle()
                    .stroke(Color(red: 0.22, green: 0.58, blue: 1.0), lineWidth: 2)
                    .frame(width: bodyW * 1.25, height: bodyW * 1.25)
                    .scaleEffect(1 + ripple)
                    .opacity(rippleOpacity)

                wheels(bodyW: bodyW, bodyH: bodyH)

                doorLeaf(open: doors.frontLeft || doors.generic, left: true,
                         w: bodyW, h: bodyH, nearTop: true)
                doorLeaf(open: doors.frontRight, left: false,
                         w: bodyW, h: bodyH, nearTop: true)
                doorLeaf(open: doors.rearLeft, left: true,
                         w: bodyW, h: bodyH, nearTop: false)
                doorLeaf(open: doors.rearRight, left: false,
                         w: bodyW, h: bodyH, nearTop: false)

                bodyShell(bodyW: bodyW, bodyH: bodyH)
                lamps(bodyW: bodyW, bodyH: bodyH)
                tailLamps(bodyW: bodyW, bodyH: bodyH)
                lockBadge()
            }
            .frame(width: w, height: h)
        }
        .onChange(of: locked) { _ in pulse() }
        .onChange(of: doors.anyOpen) { open in if open { pulse() } }
        .onChange(of: windows.openCount) { _ in pulse() }
        .onAppear { if !locked { pulse() } }
    }

    // MARK: 部件

    private func bodyShell(bodyW: CGFloat, bodyH: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 32, style: .continuous)
                .fill(LinearGradient(
                    colors: locked
                        ? [Color(red: 0.15, green: 0.16, blue: 0.19),
                           Color(red: 0.05, green: 0.055, blue: 0.07)]
                        : [Color(red: 0.18, green: 0.19, blue: 0.23),
                           Color(red: 0.07, green: 0.075, blue: 0.09)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .frame(width: bodyW, height: bodyH)
                .overlay(
                    RoundedRectangle(cornerRadius: 32, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 1)
                )

            // 引擎盖：车头那段单独描一圈，一眼分得清哪头是前
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.035))
                .frame(width: bodyW * 0.82, height: bodyH * 0.15)
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .offset(y: -bodyH * 0.365)

            // 前挡 + 后挡 + 车顶
            VStack(spacing: bodyH * 0.03) {
                glassRow(width: bodyW * 0.74, height: bodyH * 0.11,
                         open: windows.frontLeft || windows.frontRight, corner: 14)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.05))
                    .frame(width: bodyW * 0.70, height: bodyH * 0.26)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.06), lineWidth: 0.8)
                    )
                glassRow(width: bodyW * 0.72, height: bodyH * 0.10,
                         open: windows.rearLeft || windows.rearRight, corner: 13)
            }

            // 四扇侧窗，位置跟车门一一对应
            HStack(spacing: 0) {
                sideGlass(open: windows.frontLeft)
                Spacer()
                sideGlass(open: windows.frontRight)
            }
            .frame(width: bodyW * 0.86)
            .offset(y: -bodyH * 0.155)

            HStack(spacing: 0) {
                sideGlass(open: windows.rearLeft)
                Spacer()
                sideGlass(open: windows.rearRight)
            }
            .frame(width: bodyW * 0.84)
            .offset(y: bodyH * 0.16)

            // 门缝：门开时对应那条缝亮橙，指认是哪一扇
            HStack(spacing: 0) {
                doorSeam(open: doors.frontLeft || doors.generic, left: true, bodyW: bodyW, bodyH: bodyH)
                Spacer()
                doorSeam(open: doors.frontRight, left: false, bodyW: bodyW, bodyH: bodyH)
            }
            .offset(y: -bodyH * 0.155)
        }
    }

    private func doorSeam(open: Bool, left: Bool, bodyW: CGFloat, bodyH: CGFloat) -> some View {
        Capsule()
            .fill(doorTint.opacity(open ? 0.95 : 0))
            .frame(width: 3, height: bodyH * 0.235)
            .shadow(color: doorTint.opacity(open ? 0.9 : 0), radius: 6)
            .offset(x: left ? -bodyW * 0.5 : bodyW * 0.5)
            .animation(.easeInOut(duration: 0.25), value: open)
    }

    private func glassRow(width: CGFloat, height: CGFloat, open: Bool, corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(open ? glassTint.opacity(0.34) : Color(red: 0.05, green: 0.06, blue: 0.08))
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(glassTint.opacity(open ? 0.85 : 0.08), lineWidth: open ? 1.6 : 0.8)
            )
            .shadow(color: glassTint.opacity(open ? 0.55 : 0), radius: 9)
            .animation(.easeInOut(duration: 0.3), value: open)
    }

    /// 一扇侧窗：窗槽常驻，玻璃按开合降下去 / 升上来。开着是亮蓝，关着几乎看不见
    private func sideGlass(open: Bool) -> some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.115))
                .frame(width: 12, height: 44)
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(Color.white.opacity(0.09), lineWidth: 0.7)
                )
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(open ? glassTint.opacity(0.96) : Color(red: 0.15, green: 0.17, blue: 0.21))
                .frame(width: 10, height: open ? 13 : 39)
                .offset(y: open ? 28 : 2.5)
                .shadow(color: glassTint.opacity(open ? 0.85 : 0), radius: 7)
        }
        .frame(width: 12, height: 44)
        .animation(.spring(response: 0.42, dampingFraction: 0.78), value: open)
    }

    private func doorLeaf(open: Bool, left: Bool, w: CGFloat, h: CGFloat, nearTop: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(LinearGradient(
                colors: open
                    ? [doorTint.opacity(0.95), doorTint.opacity(0.62)]
                    : [Color(red: 0.17, green: 0.18, blue: 0.21),
                       Color(red: 0.10, green: 0.11, blue: 0.13)],
                startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.white.opacity(open ? 0.55 : 0.10), lineWidth: open ? 1.4 : 0.8)
            )
            .shadow(color: doorTint.opacity(open ? 0.65 : 0), radius: 9)
            .frame(width: w * 0.11, height: h * 0.235)
            .offset(x: left ? -(w * 0.5 + w * 0.035) : (w * 0.5 + w * 0.035),
                    y: nearTop ? -h * 0.155 : h * 0.155)
            .rotationEffect(.degrees(open ? (left ? -62 : 62) : 0),
                            anchor: .top)
            .animation(.spring(response: 0.55, dampingFraction: 0.72), value: open)
    }

    private func wheels(bodyW: CGFloat, bodyH: CGFloat) -> some View {
        ZStack {
            wheel(bodyW: bodyW, bodyH: bodyH, x: -1, y: -1)
            wheel(bodyW: bodyW, bodyH: bodyH, x: 1, y: -1)
            wheel(bodyW: bodyW, bodyH: bodyH, x: -1, y: 1)
            wheel(bodyW: bodyW, bodyH: bodyH, x: 1, y: 1)
        }
    }

    private func wheel(bodyW: CGFloat, bodyH: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color(red: 0.09, green: 0.095, blue: 0.105))
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.white.opacity(0.08), lineWidth: 0.8)
            )
            .frame(width: bodyW * 0.13, height: bodyH * 0.105)
            .offset(x: x * (bodyW * 0.5 + bodyW * 0.015), y: y * bodyH * 0.27)
    }

    /// 前灯（暖白，车头）
    private func lamps(bodyW: CGFloat, bodyH: CGFloat) -> some View {
        HStack(spacing: bodyW * 0.40) {
            lamp
            lamp
        }
        .offset(y: -bodyH * 0.425)
    }

    private var lamp: some View {
        Capsule()
            .fill(Color(red: 1.0, green: 0.96, blue: 0.86).opacity(beam ? 0.98 : 0.55))
            .frame(width: 26, height: 8)
            .shadow(color: Color(red: 1.0, green: 0.94, blue: 0.78).opacity(beam ? 0.85 : 0.25),
                    radius: beam ? 12 : 4)
    }

    /// 尾灯（红，车尾）。前后灯颜色不同，方向就不会看错
    private func tailLamps(bodyW: CGFloat, bodyH: CGFloat) -> some View {
        HStack(spacing: bodyW * 0.44) {
            tailLamp
            tailLamp
        }
        .offset(y: bodyH * 0.425)
    }

    private var tailLamp: some View {
        Capsule()
            .fill(Color(red: 0.96, green: 0.24, blue: 0.22).opacity(beam ? 0.95 : 0.55))
            .frame(width: 22, height: 7)
            .shadow(color: Color(red: 1.0, green: 0.22, blue: 0.18).opacity(beam ? 0.8 : 0.28),
                    radius: beam ? 10 : 4)
    }

    private func lockBadge() -> some View {
        ZStack {
            Circle()
                .fill(locked
                      ? Color(red: 0.17, green: 0.19, blue: 0.23)
                      : Color(red: 0.10, green: 0.55, blue: 0.36))
                .frame(width: 36, height: 36)
                .overlay(Circle().stroke(Color.white.opacity(0.14), lineWidth: 1))
            Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.white.opacity(0.94))
        }
        .animation(.easeInOut(duration: 0.25), value: locked)
        // 整台车为了横着摆转了 90°，锁徽标得转回来，不然是把锁躺倒着放
        .rotationEffect(.degrees(-90))
    }

    // MARK: 动效

    private func pulse() {
        ripple = 0.02
        rippleOpacity = 0.85
        withAnimation(.easeOut(duration: 0.9)) {
            ripple = 0.55
            rippleOpacity = 0
        }
        beam = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { beam = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { beam = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.50) { beam = false }
    }
}
