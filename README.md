# PassatKey（上汽大众 · 帕萨特车控骨架）

一个可以直接出**未签名 IPA** 的 SwiftUI iOS 工程，用来做上汽大众 / 帕萨特（同平台朗逸、途观同理）的第三方远程车控。

## 它做什么

- 首页：解锁 / 上锁 / 鸣笛 / 闪灯 / 空调 + 车况查询，每个按钮对应一条接口路径
- 设置页：填 baseURL、VIN、整段粘贴抓包得到的请求头、六条接口路径
- 请求时把整段请求头的键值原样带上，返回的 HTTP 状态码和响应体直接显示在页面底部

## 它不做什么

- 不含签名算法。上汽大众超级APP 的鉴权签名没有公开实现，所以这里用「抓一次包 → 原样重放请求头」的方式，和 wuling / carkey 那类项目思路一致
- 不含具体接口路径，路径要抓包后自己填

## 出 IPA

推送到 main 或手动 Run workflow，Actions 用免费 macOS 跑 xcodebuild，产物 `PassatKey-unsigned.ipa`（未签名，用 Sideloadly / AltStore / SideStore 自签安装）。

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