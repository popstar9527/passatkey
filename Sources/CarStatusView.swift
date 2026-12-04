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
}

// MARK: - 车况动画

/// 俯视的车。不开模型、不读资源，纯 SwiftUI 画的：
/// 锁上/解锁有灯闪和一圈脉冲，四扇门按真实状态向外转开，车窗开了会亮窗。
struct CarStatusView: View {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool

    @State private var beam = false
    @State private var ripple: CGFloat = 0
    @State private var rippleOpacity: Double = 0

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // 车身按实车俯视比例画：帕萨特 4.94 x 1.84，约 2.7 : 1。
            // 画完整体转 90° 横过来摆，所以这里的「高」是车长、「宽」是车宽。
            let bodyW = min(w * 0.40, 150)
            let bodyH = min(h * 0.86, 360)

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
                lockBadge()
            }
            .frame(width: w, height: h)
        }
        .onChange(of: locked) { _ in pulse() }
        .onChange(of: doors.anyOpen) { open in if open { pulse() } }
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

            // 侧窗（开门时一并外露）
            HStack(spacing: 0) {
                sideGlass(open: windows.frontLeft)
                Spacer()
                sideGlass(open: windows.frontRight)
            }
            .frame(width: bodyW * 0.92)
            .offset(y: -bodyH * 0.15)

            HStack(spacing: 0) {
                sideGlass(open: windows.rearLeft)
                Spacer()
                sideGlass(open: windows.rearRight)
            }
            .frame(width: bodyW * 0.90)
            .offset(y: bodyH * 0.16)
        }
    }

    private func glassRow(width: CGFloat, height: CGFloat, open: Bool, corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner, style: .continuous)
            .fill(open
                  ? Color(red: 0.30, green: 0.62, blue: 0.95).opacity(0.42)
                  : Color(red: 0.05, green: 0.06, blue: 0.08))
            .frame(width: width, height: height)
            .overlay(
                RoundedRectangle(cornerRadius: corner, style: .continuous)
                    .stroke(Color.white.opacity(open ? 0.28 : 0.08), lineWidth: 0.8)
            )
    }

    private func sideGlass(open: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(open
                  ? Color(red: 0.30, green: 0.62, blue: 0.95).opacity(0.45)
                  : Color(red: 0.04, green: 0.05, blue: 0.065))
            .frame(width: 7, height: 30)
    }

    private func doorLeaf(open: Bool, left: Bool, w: CGFloat, h: CGFloat, nearTop: Bool) -> some View {
        RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(LinearGradient(colors: [Color(red: 0.17, green: 0.18, blue: 0.21),
                                          Color(red: 0.10, green: 0.11, blue: 0.13)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .stroke(Color.white.opacity(open ? 0.26 : 0.10), lineWidth: 0.8)
            )
            .frame(width: w * 0.11, height: h * 0.235)
            .offset(x: left ? -(w * 0.5 + w * 0.035) : (w * 0.5 + w * 0.035),
                    y: nearTop ? -h * 0.155 : h * 0.155)
            .rotationEffect(.degrees(open ? (left ? -54 : 54) : 0),
                            anchor: nearTop ? .top : .bottom)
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

    private func lamps(bodyW: CGFloat, bodyH: CGFloat) -> some View {
        HStack(spacing: bodyW * 0.42) {
            lamp
            lamp
        }
        .offset(y: -bodyH * 0.40)
    }

    private var lamp: some View {
        Capsule()
            .fill(Color(red: 1.0, green: 0.96, blue: 0.86).opacity(beam ? 0.95 : 0.22))
            .frame(width: 20, height: 7)
            .shadow(color: Color(red: 1.0, green: 0.94, blue: 0.78).opacity(beam ? 0.75 : 0),
                    radius: beam ? 10 : 0)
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
