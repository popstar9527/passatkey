import Foundation
import CoreLocation

/// 坐标系换算 + 高德地图跳转。
///
/// 车机上报的是 WGS84，国内地图底图（Apple 地图中国区、高德、腾讯）都是 GCJ-02，
/// 直接拿 WGS84 画上去会整体偏 300~600 米，看着就是「定位不准」。
/// 官方位置接口里同时给了 gcjLatitude/gcjLongitude，优先用它的；
/// 万一没给，就在这里本地换算一次。
enum Geo {

    // MARK: - WGS84 <-> GCJ-02

    private static let a = 6378245.0
    private static let ee = 0.00669342162296594323

    static func outOfChina(_ lat: Double, _ lng: Double) -> Bool {
        if lng < 72.004 || lng > 137.8347 { return true }
        if lat < 0.8293 || lat > 55.8271 { return true }
        return false
    }

    private static func transformLat(_ x: Double, _ y: Double) -> Double {
        var ret = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y + 0.1 * x * y + 0.2 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        ret += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return ret
    }

    private static func transformLng(_ x: Double, _ y: Double) -> Double {
        var ret = 300.0 + x + 2.0 * y + 0.1 * x * x + 0.1 * x * y + 0.1 * sqrt(abs(x))
        ret += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        ret += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        ret += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return ret
    }

    static func wgsToGcj(_ lat: Double, _ lng: Double) -> CLLocationCoordinate2D {
        if outOfChina(lat, lng) { return CLLocationCoordinate2D(latitude: lat, longitude: lng) }
        let dLat0 = transformLat(lng - 105.0, lat - 35.0)
        let dLng0 = transformLng(lng - 105.0, lat - 35.0)
        let radLat = lat / 180.0 * .pi
        var magic = sin(radLat)
        magic = 1 - ee * magic * magic
        let sqrtMagic = sqrt(magic)
        let dLat = (dLat0 * 180.0) / ((a * (1 - ee)) / (magic * sqrtMagic) * .pi)
        let dLng = (dLng0 * 180.0) / (a / sqrtMagic * cos(radLat) * .pi)
        return CLLocationCoordinate2D(latitude: lat + dLat, longitude: lng + dLng)
    }

    static func gcjToWgs(_ lat: Double, _ lng: Double) -> CLLocationCoordinate2D {
        if outOfChina(lat, lng) { return CLLocationCoordinate2D(latitude: lat, longitude: lng) }
        // 反解：正算结果与目标做差，迭代两次就够（亚米级）
        var wLat = lat
        var wLng = lng
        for _ in 0..<2 {
            let g = wgsToGcj(wLat, wLng)
            wLat += lat - g.latitude
            wLng += lng - g.longitude
        }
        return CLLocationCoordinate2D(latitude: wLat, longitude: wLng)
    }

    // MARK: - 高德链接（坐标为 GCJ-02）

    private static func enc(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
    }

    /// 高德 App：在地图上标出车辆位置
    static func amapView(lat: Double, lng: Double, name: String) -> URL? {
        URL(string: "iosamap://viewMap?sourceApplication=PassatKey&poiname=\(enc(name))"
                + "&lat=\(lat)&lon=\(lng)&dev=0")
    }

    /// 高德 App：以车为终点的驾车路线，起点不传就默认用当前定位
    static func amapRoute(lat: Double, lng: Double, name: String) -> URL? {
        URL(string: "iosamap://path?sourceApplication=PassatKey"
                + "&dlat=\(lat)&dlon=\(lng)&dname=\(enc(name))&dev=0&t=0")
    }

    /// 没装高德就在 Safari 打开高德网页版，页面里还能再唤起 App
    static func amapWebView(lat: Double, lng: Double, name: String) -> URL? {
        URL(string: "https://uri.amap.com/marker?position=\(lng),\(lat)&name=\(enc(name))"
                + "&src=PassatKey&coordinate=gaode&callnative=1")
    }

    static func amapWebRoute(lat: Double, lng: Double, name: String) -> URL? {
        URL(string: "https://uri.amap.com/navigation?to=\(lng),\(lat),\(enc(name))"
                + "&mode=car&policy=1&src=PassatKey&coordinate=gaode&callnative=1")
    }
}
