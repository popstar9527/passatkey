import Foundation

/// 设备标识。
///
/// 以前是三个硬编码的固定串，直接写在源码里。仓库是公开的，等于把自己的设备指纹
/// 挂出去，而且所有人都会拿同一个号去打接口——哪天官方按设备号做风控，落在同一个
/// 号上的就是号主本人。
///
/// 现在改成首次启动随机生成、落 UserDefaults、之后一直沿用：
/// 每台设备各拿各的号，仓库里不再有任何真实值。
///
/// 已经登录过的设备不受影响——凭据里本来就存着自己的 deviceId，解码时原样读回，
/// 不会因为默认值变了而掉登录。
enum DeviceIdentity {
    /// nokey 侧，32 位大写十六进制
    static let nokey: String = persisted("svw.passatkey.did.nokey")

    /// mos 侧，32 位小写十六进制
    static let mos: String = persisted("svw.passatkey.did.mos").lowercased()

    private static func persisted(_ key: String) -> String {
        if let v = UserDefaults.standard.string(forKey: key), v.count == 32 { return v }
        let v = UUID().uuidString.replacingOccurrences(of: "-", with: "").uppercased()
        UserDefaults.standard.set(v, forKey: key)
        return v
    }
}
