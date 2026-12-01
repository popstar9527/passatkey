# PassatKey（上汽大众 · 帕萨特车控）

[![下载 PassatKey IPA](https://img.shields.io/badge/Download-PassatKey%20IPA-2f81f7?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/popstar9527/passatkey/releases/latest)

一个可以直接出**未签名 IPA** 的 SwiftUI iOS 工程，用来做上汽大众 / 帕萨特（同平台朗逸、途观同理）的第三方远程车控。

## 下载安装

- **最新包（0.7.0）**：[PassatKey-0.7.0-unsigned.ipa](https://github.com/popstar9527/passatkey/releases/download/v0.7.0/PassatKey-0.7.0-unsigned.ipa)
- **所有历史版本**：[Releases 页面](https://github.com/popstar9527/passatkey/releases)
- 包是**未签名**的，用 Sideloadly / AltStore / SideStore 自签安装；装好后先在设置页填 baseURL、VIN、请求头和接口路径

以后每次打 `v*` 标签（例如 `git tag v0.6.0 && git push --tags`），Actions 会自动编译并把 IPA 挂到对应 Release，这里的下载按钮不用改。

## 它做什么

- 首页：解锁 / 上锁 / 鸣笛 / 闪灯 / 空调 + 车况查询，每个按钮对应一条接口路径
- 3D 车模：**真车扫描网格**（Sketchfab「2019 Volkswagen Passat 2.0 TSI」，132,758 三角面 / 26 材质 / 22 张贴图），离线烘焙成 bin+json+png，运行时用 SceneKit 自建 SCNGeometry；四门绕铰链外摆、四窗下沉、尾门抬起、车漆换色全部照旧联动，可拖动 360° 查看
- 手机端换模：首页车模卡片右下「模型 / 背景」，从「文件」App 直接导入 `.glb / .gltf / .usdz / .obj / .dae / .scn`，自动转向 + 缩放到 4.77 m + 贴地居中；glb/gltf 由 App 内置解析（SceneKit 不认 GLB），导入的模型存在 Documents/Models，可左滑删除
- 背景五选一：卡片渐变 / 石墨展厅 / 深蓝夜场 / 水泥车库 / 白色影棚（整体环境色 + 地面反射率一起变）
- 设置页：填 baseURL、VIN、整段粘贴抓包得到的请求头、六条接口路径、7 种车漆
- 请求时把整段请求头的键值原样带上，返回的 HTTP 状态码和响应体直接显示在页面底部

## 它不做什么

- 不含签名算法。上汽大众超级APP 的鉴权签名没有公开实现，所以这里用「抓一次包 → 原样重放请求头」的方式，和 wuling / carkey 那类项目思路一致
- 不含具体接口路径，路径要抓包后自己填

## 出 IPA

推送到 main 或手动 Run workflow，Actions 用免费 macOS 跑 xcodebuild，产物 `PassatKey-unsigned.ipa`（未签名）。打 tag 时产物自动发布到 Release。

本地有 Mac：

    brew install xcodegen
    xcodegen generate
    xcodebuild -project PassatKey.xcodeproj -scheme PassatKey -sdk iphoneos -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

## 抓包要点

1. Reqable / Charles 代理手机并信任证书
2. 打开「上汽大众超级APP」→ 爱车 → 触发一次车况刷新，再点一次解锁
3. 找到对应请求，把完整请求头复制出来（Host 行不用管）
4. 把 path 填进设置页对应输入框，baseURL 填 https://域名
5. 回首页点按钮，看底部返回的 HTTP 状态与响应体，按返回码调整

## 注意

- 车控是安全敏感操作，token 等同账号车控权限，别外传、别提交进仓库
- accessToken 会过期，过期后重新抓一次请求头即可
- 只用于自己账号、自己车辆
