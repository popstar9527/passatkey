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

/// 俯视的帕萨特，车头朝左，按实车 2.68:1 画，纯 SwiftUI，不读任何资源。
///
/// 状态只靠两处颜色说话，别的全部压成车漆色：
/// 门开 → 门板从车身侧边推出去、变橙、发光；
/// 窗开 → 窗槽变黑洞、亮蓝描边、底下留一条没升完的玻璃沿。
struct CarStatusView: View {
    var doors: DoorState
    var windows: WindowState
    var locked: Bool

    @State private var beam = false
    @State private var ripple: CGFloat = 0
    @State private var rippleOpacity: Double = 0

    private let doorTint = Color(red: 1.00, green: 0.62, blue: 0.16)
    private let glassTint = Color(red: 0.27, green: 0.75, blue: 1.00)
    private let paintLight = Color(red: 0.180, green: 0.192, blue: 0.228)
    private let paintDark = Color(red: 0.078, green: 0.083, blue: 0.100)

    var body: some View {
        GeometryReader { geo in
            let L = min(geo.size.width * 0.88, 270)
            let W = L * 0.37

            ZStack {
                underGlow(L: L, W: W)
                shell(L: L, W: W)
                glassHouse(L: L, W: W)
                sideWindows(L: L, W: W)
                doorLeaves(L: L, W: W)
                wheels(L: L, W: W)
                lamps(L: L, W: W)
                lockBadge
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .animation(.spring(response: 0.48, dampingFraction: 0.72), value: doors)
        .animation(.spring(response: 0.44, dampingFraction: 0.78), value: windows)
        .animation(.easeInOut(duration: 0.24), value: locked)
        .onChange(of: locked) { _ in pulse() }
        .onChange(of: doors.anyOpen) { open in if open { pulse() } }
        .onChange(of: windows.openCount) { _ in pulse() }
        .onAppear { if !locked { pulse() } }
    }

    // MARK: 车身

    private func underGlow(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            Ellipse()
                .fill(Color(red: 0.12, green: 0.44, blue: 0.96).opacity(locked ? 0.05 : 0.16))
                .frame(width: L * 1.04, height: W * 1.7)
                .blur(radius: 26)
                .offset(y: W * 0.30)

            Circle()
                .stroke(Color(red: 0.22, green: 0.58, blue: 1.0), lineWidth: 2)
                .frame(width: W * 1.7, height: W * 1.7)
                .scaleEffect(1 + ripple)
                .opacity(rippleOpacity)
        }
    }

    private func shell(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: W * 0.22, style: .continuous)
                .fill(LinearGradient(
                    colors: [paintLight.opacity(locked ? 0.90 : 1.0), paintDark],
                    startPoint: .top, endPoint: .bottom))
                .frame(width: L, height: W)
                .overlay(
                    RoundedRectangle(cornerRadius: W * 0.22, style: .continuous)
                        .stroke(Color.white.opacity(0.13), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.55), radius: 16, y: 9)

            // 引擎盖：车头那一段单独描一圈，方向一眼分清
            RoundedRectangle(cornerRadius: W * 0.16, style: .continuous)
                .fill(Color.white.opacity(0.055))
                .frame(width: L * 0.20, height: W * 0.80)
                .overlay(
                    RoundedRectangle(cornerRadius: W * 0.16, style: .continuous)
                        .stroke(Color.white.opacity(0.15), lineWidth: 1)
                )
                .offset(x: -L * 0.40)

            // 后备箱盖
            RoundedRectangle(cornerRadius: W * 0.15, style: .continuous)
                .fill(Color.white.opacity(0.040))
                .frame(width: L * 0.17, height: W * 0.82)
                .overlay(
                    RoundedRectangle(cornerRadius: W * 0.15, style: .continuous)
                        .stroke(Color.white.opacity(0.11), lineWidth: 1)
                )
                .offset(x: L * 0.405)

            // 腰线：压一条亮线出来，车身就不是一块平颜色
            Capsule().fill(Color.white.opacity(0.14))
                .frame(width: L * 0.58, height: 1.1)
                .offset(y: -W * 0.30)
            Capsule().fill(Color.white.opacity(0.14))
                .frame(width: L * 0.58, height: 1.1)
                .offset(y: W * 0.30)
        }
    }

    /// 前挡、车顶、后挡。这三块不开合，只负责把车画完整
    private func glassHouse(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: W * 0.10, style: .continuous)
                .fill(Color(red: 0.048, green: 0.056, blue: 0.075))
                .frame(width: L * 0.13, height: W * 0.74)
                .overlay(
                    RoundedRectangle(cornerRadius: W * 0.10, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .offset(x: -L * 0.235)

            RoundedRectangle(cornerRadius: W * 0.13, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color.white.opacity(0.115), Color.white.opacity(0.035)],
                    startPoint: .top, endPoint: .bottom))
                .frame(width: L * 0.36, height: W * 0.70)
                .overlay(
                    RoundedRectangle(cornerRadius: W * 0.13, style: .continuous)
                        .stroke(Color.white.opacity(0.08), lineWidth: 1)
                )
                .offset(x: L * 0.01)

            RoundedRectangle(cornerRadius: W * 0.10, style: .continuous)
                .fill(Color(red: 0.048, green: 0.056, blue: 0.075))
                .frame(width: L * 0.12, height: W * 0.74)
                .overlay(
                    RoundedRectangle(cornerRadius: W * 0.10, style: .continuous)
                        .stroke(Color.white.opacity(0.12), lineWidth: 1)
                )
                .offset(x: L * 0.25)
        }
    }

    // MARK: 侧窗（四扇，各管各的）

    private func sideWindows(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            // 车头朝左时，驾驶员左手边（主驾侧）落在屏幕靠下的这一半。
            // 一辆朝西开的车，它的左侧在南边——上下的对应关系就是这么来的。
            windowSlot(open: windows.frontLeft, L: L, W: W)
                .offset(x: -L * 0.082, y: W * 0.365)
            windowSlot(open: windows.rearLeft, L: L, W: W)
                .offset(x: L * 0.090, y: W * 0.365)
            windowSlot(open: windows.frontRight, L: L, W: W)
                .offset(x: -L * 0.082, y: -W * 0.365)
            windowSlot(open: windows.rearRight, L: L, W: W)
                .offset(x: L * 0.090, y: -W * 0.365)
        }
    }

    /// 窗槽：关着是整块深色玻璃，开着露出黑洞＋蓝边，底下那一条是没升完的玻璃
    private func windowSlot(open: Bool, L: CGFloat, W: CGFloat) -> some View {
        let ww = L * 0.150
        let wh = W * 0.170
        return ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: wh * 0.24, style: .continuous)
                .fill(Color(red: 0.020, green: 0.024, blue: 0.034))
                .overlay(
                    RoundedRectangle(cornerRadius: wh * 0.24, style: .continuous)
                        .stroke(glassTint.opacity(open ? 0.95 : 0.10), lineWidth: open ? 1.6 : 0.8)
                )
                .shadow(color: glassTint.opacity(open ? 0.80 : 0), radius: 8)

            RoundedRectangle(cornerRadius: wh * 0.20, style: .continuous)
                .fill(LinearGradient(
                    colors: open
                        ? [glassTint, glassTint.opacity(0.55)]
                        : [Color(red: 0.115, green: 0.128, blue: 0.162),
                           Color(red: 0.068, green: 0.078, blue: 0.100)],
                    startPoint: .top, endPoint: .bottom))
                .frame(width: ww - 2.4, height: open ? wh * 0.22 : wh - 2.4)
                .shadow(color: glassTint.opacity(open ? 0.85 : 0), radius: open ? 6 : 0)
                .padding(.bottom, open ? 1.6 : 1.2)

            if !open {
                Capsule()
                    .fill(Color.white.opacity(0.14))
                    .frame(width: (ww - 2.4) * 0.58, height: 1.0)
                    .offset(y: -wh * 0.20)
            }
        }
        .frame(width: ww, height: wh)
    }

    // MARK: 车门（整块门板从车身侧边推出去）

    private func doorLeaves(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            // upper = 屏幕上半边 = 车头朝左时的「右侧」。所以左门给 false、右门给 true。
            doorLeaf(open: doors.frontLeft || doors.generic, front: true, upper: false, L: L, W: W)
            doorLeaf(open: doors.rearLeft, front: false, upper: false, L: L, W: W)
            doorLeaf(open: doors.frontRight, front: true, upper: true, L: L, W: W)
            doorLeaf(open: doors.rearRight, front: false, upper: true, L: L, W: W)
        }
    }

    private func doorLeaf(open: Bool, front: Bool, upper: Bool, L: CGFloat, W: CGFloat) -> some View {
        let lw = L * (front ? 0.170 : 0.176)
        let cx = front ? -L * 0.085 : L * 0.090
        let cy = (upper ? -1.0 : 1.0) * W * (open ? 0.548 : 0.500)
        let lh = W * (open ? 0.115 : 0.085)

        return RoundedRectangle(cornerRadius: lh * 0.28, style: .continuous)
            .fill(LinearGradient(
                colors: open
                    ? [doorTint, doorTint.opacity(0.78)]
                    : [Color(red: 0.172, green: 0.183, blue: 0.216),
                       Color(red: 0.146, green: 0.156, blue: 0.186)],
                startPoint: .top, endPoint: .bottom))
            .overlay(
                RoundedRectangle(cornerRadius: lh * 0.28, style: .continuous)
                    .stroke(Color.white.opacity(open ? 0.92 : 0.09), lineWidth: open ? 1.2 : 0.7)
            )
            .overlay(
                // 开门时压一道深色内衬，看着像门板有厚度，不是一张贴纸
                RoundedRectangle(cornerRadius: lh * 0.22, style: .continuous)
                    .fill(Color.black.opacity(open ? 0.20 : 0))
                    .frame(height: lh * 0.42)
                    .padding(.horizontal, lw * 0.13)
            )
            .frame(width: lw, height: lh)
            .shadow(color: doorTint.opacity(open ? 0.85 : 0), radius: open ? 9 : 0)
            .offset(x: cx, y: cy)
    }

    // MARK: 轮与灯

    private func wheels(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            wheel(L: L, W: W, x: -1, y: -1)
            wheel(L: L, W: W, x: -1, y: 1)
            wheel(L: L, W: W, x: 1, y: -1)
            wheel(L: L, W: W, x: 1, y: 1)
        }
    }

    private func wheel(L: CGFloat, W: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: W * 0.06, style: .continuous)
            .fill(Color(red: 0.068, green: 0.073, blue: 0.084))
            .overlay(
                RoundedRectangle(cornerRadius: W * 0.06, style: .continuous)
                    .stroke(Color.white.opacity(0.16), lineWidth: 0.9)
            )
            .frame(width: L * 0.135, height: W * 0.10)
            .offset(x: x * L * 0.30, y: y * W * 0.535)
    }

    private func lamps(L: CGFloat, W: CGFloat) -> some View {
        ZStack {
            lamp(color: Color(red: 1.0, green: 0.96, blue: 0.86), w: 0.036, h: 0.115, L: L, W: W)
                .offset(x: -L * 0.478, y: -W * 0.30)
            lamp(color: Color(red: 1.0, green: 0.96, blue: 0.86), w: 0.036, h: 0.115, L: L, W: W)
                .offset(x: -L * 0.478, y: W * 0.30)
            lamp(color: Color(red: 0.97, green: 0.24, blue: 0.21), w: 0.030, h: 0.135, L: L, W: W)
                .offset(x: L * 0.482, y: -W * 0.295)
            lamp(color: Color(red: 0.97, green: 0.24, blue: 0.21), w: 0.030, h: 0.135, L: L, W: W)
                .offset(x: L * 0.482, y: W * 0.295)
        }
    }

    private func lamp(color: Color, w: CGFloat, h: CGFloat, L: CGFloat, W: CGFloat) -> some View {
        Capsule()
            .fill(color.opacity(beam ? 1.0 : 0.66))
            .frame(width: L * w, height: W * h)
            .shadow(color: color.opacity(beam ? 0.9 : 0.30), radius: beam ? 11 : 5)
    }

    /// 锁徽标就摆在车身正中间：整车是横向的，锁不跟着转，位置也不动
    private var lockBadge: some View {
        ZStack {
            Circle()
                .fill(locked
                      ? Color(red: 0.170, green: 0.190, blue: 0.230)
                      : Color(red: 0.10, green: 0.55, blue: 0.36))
                .frame(width: 30, height: 30)
                .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
                .shadow(color: locked ? .clear : Color(red: 0.10, green: 0.85, blue: 0.52).opacity(0.65),
                        radius: 9)
            Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.white.opacity(0.96))
        }
    }

    // MARK: 动效

    private func pulse() {
        ripple = 0.02
        rippleOpacity = 0.80
        withAnimation(.easeOut(duration: 0.9)) {
            ripple = 0.55
            rippleOpacity = 0
        }
        beam = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { beam = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34) { beam = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.52) { beam = false }
    }
}
