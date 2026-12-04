import UIKit

/// 点按钮的手感。
/// iOS 上「到底点没点上」一半靠震、一半靠界面变，这里只管震：
/// 按下轻一下，服务器受理一下成功，失败两下。
enum Haptics {
    static func tap() {
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.prepare()
        generator.impactOccurred()
    }

    static func success() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.success)
    }

    static func failure() {
        let generator = UINotificationFeedbackGenerator()
        generator.prepare()
        generator.notificationOccurred(.error)
    }
}
