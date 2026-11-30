import SwiftUI

/// 车辆动态模型：纯 SwiftUI 画的侧视车模，带悬浮呼吸与轻微 3D 俯仰，
/// 锁车状态用灯带颜色区分，不依赖任何 3D 资源。
struct CarModelView: View {
    var locked: Bool
    var rangeText: String
    var distanceText: String
    @State private var idle = false

    private var accent: Color { locked ? Color(red: 0.16, green: 0.78, blue: 0.55) : Color(red: 0.98, green: 0.55, blue: 0.18) }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(LinearGradient(
                    colors: [Color(red: 0.07, green: 0.10, blue: 0.18), Color(red: 0.03, green: 0.05, blue: 0.11)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))

            Circle()
                .fill(accent.opacity(0.22))
                .frame(width: 190, height: 190)
                .blur(radius: 55)
                .offset(y: 34)

            VStack(spacing: 12) {
                CarSilhouette(accent: accent)
                    .frame(height: 128)
                    .rotation3DEffect(.degrees(idle ? 1.8 : -1.8),
                                      axis: (x: 1, y: 0, z: 0),
                                      perspective: 0.45)
                    .offset(y: idle ? -4 : 2)
                    .animation(.easeInOut(duration: 2.6).repeatForever(autoreverses: true), value: idle)

                HStack(spacing: 0) {
                    metric(rangeText, "剩余续航")
                    Rectangle().fill(Color.white.opacity(0.12)).frame(width: 1, height: 26)
                    metric(distanceText, "距你多远")
                }
                .padding(.top, 2)
            }
            .padding(.vertical, 18)
            .padding(.horizontal, 20)
        }
        .frame(height: 250)
        .overlay(
            RoundedRectangle(cornerRadius: 22)
                .stroke(accent.opacity(0.35), lineWidth: 1)
        )
        .onAppear { idle = true }
    }

    private func metric(_ value: String, _ caption: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 20, weight: .semibold, design: .rounded))
                .foregroundColor(.white)
            Text(caption)
                .font(.caption2)
                .foregroundColor(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity)
    }
}

private struct CarSilhouette: View {
    var accent: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height

            ZStack {
                Ellipse()
                    .fill(Color.black.opacity(0.45))
                    .frame(width: w * 0.78, height: h * 0.13)
                    .offset(y: h * 0.36)
                    .blur(radius: 6)

                // 车身
                RoundedRectangle(cornerRadius: h * 0.16)
                    .fill(LinearGradient(
                        colors: [Color(white: 0.95), Color(white: 0.68)],
                        startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.86, height: h * 0.34)
                    .offset(y: h * 0.10)

                // 车顶 / 座舱
                RoundedRectangle(cornerRadius: h * 0.12)
                    .fill(LinearGradient(
                        colors: [Color(white: 0.88), Color(white: 0.60)],
                        startPoint: .top, endPoint: .bottom))
                    .frame(width: w * 0.50, height: h * 0.28)
                    .offset(y: -h * 0.04)

                // 车窗
                RoundedRectangle(cornerRadius: h * 0.07)
                    .fill(Color(red: 0.10, green: 0.14, blue: 0.22))
                    .frame(width: w * 0.42, height: h * 0.16)
                    .offset(y: -h * 0.05)

                // 前后灯
                Capsule()
                    .fill(Color(red: 1.0, green: 0.93, blue: 0.72))
                    .frame(width: w * 0.07, height: h * 0.05)
                    .offset(x: -w * 0.38, y: h * 0.10)
                    .blur(radius: 1.2)
                Capsule()
                    .fill(Color(red: 1.0, green: 0.35, blue: 0.28))
                    .frame(width: w * 0.05, height: h * 0.045)
                    .offset(x: w * 0.39, y: h * 0.10)

                // 轮毂
                wheel(size: h * 0.20).offset(x: -w * 0.24, y: h * 0.26)
                wheel(size: h * 0.20).offset(x: w * 0.24, y: h * 0.26)

                // 底部灯带（锁定=绿，解锁=橙）
                Capsule()
                    .fill(accent.opacity(0.85))
                    .frame(width: w * 0.60, height: 3)
                    .offset(y: h * 0.34)
                    .blur(radius: 2)
            }
            .frame(width: w, height: h)
        }
    }

    private func wheel(size: CGFloat) -> some View {
        ZStack {
            Circle()
                .fill(Color(white: 0.18))
                .frame(width: size, height: size)
            Circle()
                .stroke(Color(white: 0.45), lineWidth: 1.5)
                .frame(width: size * 0.62, height: size * 0.62)
        }
    }
}
