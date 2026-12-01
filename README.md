# PassatKey（上汽大众 · 帕萨特车控）

[![下载 PassatKey IPA](https://img.shields.io/badge/Download-PassatKey%20IPA-2f81f7?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/popstar9527/passatkey/releases/latest)

一个可以直接出**未签名 IPA** 的 SwiftUI iOS 工程，用来做上汽大众 / 帕萨特（同平台朗逸、途观同理）的第三方远程车控。

## 下载安装

- **最新包（0.8.0）**：[PassatKey-0.8.0-unsigned.ipa](https://github.com/popstar9527/passatkey/releases/download/v0.8.0/PassatKey-0.8.0-unsigned.ipa)
- **所有历史版本**：[Releases 页面](https://github.com/popstar9527/passatkey/releases)
- 包是**未签名**的，用 Sideloadly / AltStore / SideStore 自签安装

以后每次打 `v*` 标签，Actions 会自动编译并把 IPA 挂到对应 Release，这里的下载按钮不用改。

## 控车怎么实现的

官方「上汽大众」App 的网关（`appserver.nokeeu.com`）要求每个请求带 `x-nokey-signature`，签名由 Ingeek（银基）数字钥匙 SDK 在安全芯片里完成，密钥不可导出，抓包样本推不出算法。

但它把整套能力注册成了**系统动作**（App Intents），因此本项目不复刻网络请求，而是走系统桥：

1. 在「快捷指令」里为每个动作建一条快捷指令，命名规则 `前缀 + 官方动作名`（默认前缀 `PK`）
2. 首页按钮通过 `shortcuts://run-shortcut?name=...` 唤起这条快捷指令，官方 App 自己执行、自己签名
3. 执行完用 `passatkey://` 回调返回本 App

需要建的 13 条：解锁车辆、上锁车辆、闪灯、寻车、查看车辆状态、打开/关闭车窗、打开/关闭空调、打开/关闭尾门、打开/关闭引擎。设置页里有完整清单和逐条复制按钮。

## 它做什么

- 首页：解锁 / 上锁 / 闪灯 / 寻车 / 查车况，展开后还有车窗、空调、尾门、引擎八条
- 3D 车模：**真车扫描网格**（Sketchfab「2019 Volkswagen Passat 2.0 TSI」，132,758 三角面 / 26 材质 / 22 张贴图），离线烘焙成 bin+json+png，运行时用 SceneKit 自建 SCNGeometry；四门绕铰链外摆、四窗下沉、尾门抬起、车漆换色全部联动，可拖动 360° 查看
- 手机端换模：首页车模卡片右下「模型 / 背景」，从「文件」App 直接导入 `.glb / .gltf / .usdz / .obj / .dae / .scn`，自动转向 + 缩放到 4.77 m + 贴地居中；导入的模型存在 Documents/Models，可左滑删除
- 背景五选一：卡片渐变 / 石墨展厅 / 深蓝夜场 / 水泥车库 / 白色影棚
- 设置页：快捷指令前缀、13 条指令清单（可逐条复制）、7 种车漆
- 执行记录：记录每次调用了哪条快捷指令

## 它不做什么

- 不含签名算法，也不去逆官方 App 的加固包（Android 端是梆梆加固，iOS 端密钥在 TEE 里）
- 控车动作的成败由官方 App 决定，本 App 只负责触发与视觉反馈

## 出 IPA

推送到 main 或手动 Run workflow，Actions 用免费 macOS 跑 xcodebuild，产物 `PassatKey-unsigned.ipa`（未签名）。打 tag 时产物自动发布到 Release。

本地有 Mac：

    brew install xcodegen
    xcodegen generate
    xcodebuild -project PassatKey.xcodeproj -scheme PassatKey -sdk iphoneos -configuration Release -destination 'generic/platform=iOS' -derivedDataPath build CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO

## 注意

- 车控是安全敏感操作，只用于自己账号、自己车辆
- 首次使用前必须先建好对应快捷指令，否则按钮点了会跳到快捷指令并提示找不到
