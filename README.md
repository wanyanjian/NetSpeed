# NetSpeed — iPhone 实时网速（上传 / 下载）App

一个纯 SwiftUI 的单页 App：打开后在 App 内实时显示整机的下载 / 上传速度、当前连接类型（Wi-Fi / 蜂窝）和近 30 秒速度趋势。

- 最低部署版本：iOS 17.0（iPhone 27.0.1 上直接运行）
- 无第三方依赖、无权限申请、无网络请求、无数据采集
- 只使用公开 API（`getifaddrs`、`NWPathMonitor`、SwiftUI、Charts）

---

## 一、先说结论：iOS 上能做到什么、做不到什么

**能做到（本工程已实现）**

| 能力 | 说明 |
|------|------|
| App 内实时显示整机上传 / 下载速度 | 每 0.5 秒采样一次网络接口累计字节数，求差得到瞬时速度 |
| 识别当前连接类型 | `NWPathMonitor`：Wi-Fi / 蜂窝 / 有线 / 无网络 |
| 近 30 秒速度趋势图 | Swift Charts 双折线 |
| 真机安装 | 免费 Apple ID 即可（7 天有效期），付费开发者账号 1 年 |

**做不到（未越狱 + 只用公开 API 的前提下）**

| 需求 | 为什么做不到 |
|------|--------------|
| 状态栏常驻实时网速（像安卓那样） | 状态栏归系统所有，App 无法改写；调用私有 API 会被 App Store 拒绝 |
| 锁屏 / 后台持续显示实时网速 | App 进入后台约几十秒内会被系统挂起；后台模式只开放给定位、音频、VoIP 等特定类别，网速监测不属于其中任何一类 |
| 桌面小组件每秒刷新 | WidgetKit 的时间线由系统调度，通常几分钟才刷新一次，无法做到秒级 |
| 灵动岛 / 实时活动持续刷新 | Live Activity 只能在 App 运行时由 App 主动更新；App 被挂起后无法继续采样，除非由服务端推送更新（但服务端并不知道你手机的网速） |
| 分 App 统计流量 | 系统不提供该能力（MetricKit 只能拿到本 App 的周期统计） |

> 所以这类 App 的正确形态就是：**打开即见的实时仪表盘**。App Store 上同类“网速”App 也都是这个形态。Apple DTS 在开发者论坛中明确说明：`getifaddrs` 属于 legacy 接口，但至今仍是获取整机网络字节计数的唯一公开途径（计数器在设备重启后清零、为 UInt32 在 4 GiB 处回绕）。

---

## 二、工作原理

```
getifaddrs() 枚举接口
      │  取 if_data.ifi_ibytes（累计接收）/ ifi_obytes（累计发送）
      ▼
每 0.5s 采样一次 ──► 按接口名分别求增量（UInt32 用 &- 处理 4GiB 回绕）
      │
      ▼
增量 ÷ 实际时间间隔 = 瞬时上传 / 下载速度（字节/秒）
      │
      ▼
SwiftUI 展示：大数字 + 单位 + 近 30 秒折线图
```

几个关键细节（代码里都已处理）：

1. **只统计 `en*` 和 `pdp_ip*`**：`en0` 是 Wi-Fi（有线也是 en*），`pdp_ip0…` 是蜂窝；排除 `utun*`（VPN）、`awdl*`、`llw*`、`bridge*`、`ap*` 等虚拟接口，否则 VPN 流量会被重复计算。
2. **按接口名分别求差**：Wi-Fi 切到蜂窝时，如果直接把所有接口求和再相减，会出现巨大的假峰值；按接口名匹配后，新出现的接口本次增量记为 0，消失的接口忽略。
3. **4 GiB 回绕**：`ifi_ibytes` / `ifi_obytes` 是 `UInt32`，用无符号回绕减法 `current &- previous` 得到正确增量。
4. **前后台切换**：`scenePhase` 变为 `inactive` / `background` 时停止采样并清零，回到 `active` 时丢弃旧基线重新采样，避免恢复瞬间出现尖峰。

---

## 三、工程结构

```
NetSpeed/                        ← 仓库根目录（把整个 NetSpeed 文件夹作为仓库根推送）
├── project.yml                  ← XcodeGen 配置（可选，命令行一键生成 .xcodeproj）
├── README.md
├── .github/workflows/build-ipa.yml   ← 没有 Mac 时，用 GitHub Actions 云端编译未签名 ipa
└── NetSpeed/                    ← 源码目录（4 个 .swift 文件）
    ├── NetSpeedApp.swift        ← @main 入口
    ├── NetworkSpeedMonitor.swift← 采样核心：getifaddrs + NWPathMonitor + 0.5s 定时
    ├── SpeedFormatter.swift     ← 字节/秒 → B/s、KB/s、MB/s、GB/s
    └── ContentView.swift        ← 界面：状态条、下载/上传卡片、趋势图、说明
```

---

## 四、构建与安装

### 路径 A：有 Mac（推荐，最省事）

1. 在 Mac App Store 安装 **Xcode 27**（自带 iOS 27 SDK，可直接真机调试 27.0.1 的 iPhone；Xcode 27 需要较新的 macOS，按 App Store 提示升级系统即可）。
2. 建工程，二选一：
   - **手动建工程（不用装任何工具）**：Xcode → File → New → Project → iOS → App，Product Name 填 `NetSpeed`，Interface 选 `SwiftUI`，Language 选 `Swift`，Storage 选 `None`。建好后删掉模板生成的 `ContentView.swift` 和 `NetSpeedApp.swift`，把本目录 `NetSpeed/` 下的 4 个 `.swift` 文件拖进工程（勾选 *Copy items if needed*，*Add to targets* 勾选 NetSpeed）。
   - **XcodeGen 一键生成**：`brew install xcodegen`，在 `NetSpeed/` 目录执行 `xcodegen generate`，然后 `open NetSpeed.xcodeproj`。
3. **配置签名**：左侧选中工程 → TARGETS → NetSpeed → *Signing & Capabilities* → 勾选 *Automatically manage signing* → Team 选你的 Apple ID（Personal Team，免费即可）。如果提示 Bundle ID 被占用，把 `com.example.netspeed` 改成 `com.你的名字.netspeed`。
4. **连真机**：iPhone 用数据线连 Mac（或同一 Wi-Fi 下无线调试），Xcode 顶部设备选择你的 iPhone，按 `⌘R` 运行。
5. **首次真机运行需要在 iPhone 上做两件事**：
   - 设置 → 隐私与安全性 → **开发者模式** → 打开（需重启手机并输入锁屏密码）。iOS 16 起必须开启，否则 Xcode 会报 “Developer Mode disabled”。
   - 如果提示“不受信任的开发者”：设置 → 通用 → **VPN 与设备管理** → 信任你的 Apple ID 开发者证书。
6. **有效期**：免费 Apple ID 签名的 App **7 天后过期**（打开闪退），重新连 Mac 按一次 `⌘R` 即可续期；加入 Apple Developer Program（$99/年）后有效期 1 年，还能用 TestFlight 分发或上架 App Store。

### 路径 B：没有 Mac（Windows 也能完成）

1. 把 `NetSpeed/` 整个文件夹的内容推送到 GitHub 仓库根目录（`.github/workflows/build-ipa.yml` 必须在仓库根的 `.github/workflows/` 下）。
2. GitHub → Actions → 选 *Build unsigned IPA* → Run workflow。脚本会在 macOS runner 上安装 XcodeGen、生成工程、用 `xcodebuild` 编出未签名 `NetSpeed.ipa`，并作为 artifact 上传。
3. 下载 artifact 里的 `NetSpeed.ipa`，在 Windows 上用 **Sideloadly** 或 **AltStore** 选择该 ipa，用你的免费 Apple ID 重签名并安装到 iPhone（需要 iPhone 开启开发者模式并信任证书），详细步骤见第五节方式 3。
4. 同样 7 天过期，过期后重新签名安装即可。
5. 或者租用云端 Mac（MacinCloud、AWS EC2 Mac 等）按路径 A 操作。

### 路径 C：模拟器（不推荐用于验证网速）

模拟器里 `getifaddrs` 读到的是 **Mac 的网卡计数**，显示的是 Mac 的流量而不是手机的。所以务必用真机验证；模拟器只能用来看界面。

---

## 五、打包成 .ipa 并安装到真机

先明确一点：**iOS 的编译和签名只能在 macOS 上完成**（Xcode 工具链没有 Windows 版），所以 ipa 只能在 Mac 或云端 macOS 上产出。下面三种方式任选其一，产出的都是可以装进 iPhone 的安装包。

### 方式 1：Xcode 直接真机运行（不用手动导出 ipa，最省事）

连上 iPhone 按 `⌘R`，Xcode 自动签名并安装，效果等同于装了一个 ipa。步骤见第四节路径 A。

### 方式 2：在 Mac 上导出 ipa（Xcode Archive）

1. Xcode 顶部设备选择 **Any iOS Device (arm64)**。
2. 菜单 **Product → Archive**，等待归档完成。
3. 在弹出的 Organizer 窗口点 **Distribute App**，按账号类型选择分发方式：
   - **Development**：免费 Apple ID 可用。导出的 ipa 只能装到当前签名团队已注册 UDID 的设备上（你的 iPhone 用数据线连过 Mac、被 Xcode 装过一次 App 后会自动注册）。选 *Automatically manage signing* → Export，得到 `NetSpeed.ipa`。
   - **Ad Hoc**：需要付费开发者账号（$99/年），且要提前把设备 UDID 加进开发者后台（每个账号每年最多 100 台）。
   - **App Store Connect**：付费账号。上传后用 TestFlight 分发，不需要收集 UDID，多人安装最省心。
4. 安装：把 ipa 拖进 Xcode 的 **Window → Devices and Simulators** 选中设备后点 `+`，或用 Apple Configurator。

免费账号导出的 ipa 同样 7 天后过期，过期后重新安装一次即可。

### 方式 3：没有 Mac —— GitHub Actions 云端出未签名 ipa + Windows 重签名安装

1. 把 `NetSpeed/` 里的全部内容（包括 `.github/` 目录）推送到 GitHub 仓库根目录。
2. 仓库 → **Actions** → 选 *Build unsigned IPA* → **Run workflow**。几分钟后在该次运行页面的 **Artifacts** 里下载 `NetSpeed-ipa`，解压得到 `NetSpeed.ipa`（未签名）。
3. 在 Windows 上安装 [Sideloadly](https://sideloadly.io)（先用微软商店装 “Apple 设备” 或 iTunes 以便识别 iPhone），数据线连接手机并在手机上点“信任此电脑”。
4. Sideloadly 里选择 `NetSpeed.ipa`，填你的 Apple ID，点 Start：工具会用免费账号对 ipa 重签名并安装到手机。首次需输入 Apple ID 密码和双重认证验证码；装完在手机 设置 → 通用 → **VPN 与设备管理** 里信任证书，并确认已开启开发者模式。
5. 免费账号限制：App **7 天过期**；同一设备同时最多 3 个自签 App；每 7 天最多注册 10 个 App ID。过期后重复第 4 步即可。

> 说明：GitHub 免费账户在**公开仓库**上使用 macOS runner 不额外收费；私有仓库会消耗每月免费额度。Sideloadly / AltStore 请使用支持当前 iOS 27 的最新版本。

### 常见问题排查

| 现象 | 处理 |
|------|------|
| `xcodebuild: error: scheme NetSpeed not found` | 确认 `xcodegen generate` 执行成功、`NetSpeed/NetSpeed.xcodeproj` 已生成（`project.yml` 已声明 scheme） |
| 手机提示 “Untrusted Developer / 不受信任的开发者” | 设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID 证书 |
| 手机提示 “Developer Mode disabled” | 设置 → 隐私与安全性 → 开发者模式 → 打开并重启 |
| 免费账号报 “maximum number of apps / App IDs” | 等 7 天，或删除不用的自签 App |
| 装好后打开闪退、图标变灰 | 签名已过期，重新安装 |

---

## 六、iOS 27 相关说明

- 用 **Xcode 27** 打开即可，工程最低部署版本 17.0，在 27.0.1 的设备上以 27 SDK 运行；本工程没有用到任何 iOS 27 新特性，也不依赖旧版本被移除的 API。
- 界面全部用标准 SwiftUI 组件和语义色，系统会自动适配 iOS 26 引入、27 延续的 Liquid Glass 风格，不需要额外写适配代码。
- 本工程**不申请任何权限**（没有网络权限弹窗、没有 ATT、没有定位），因为 `getifaddrs` 和 `NWPathMonitor` 都不需要授权。
- 在 iOS 27 上若 Xcode 提示最低部署版本要求更高，把 `project.yml` 里的 `deploymentTarget` 改成 `18.0` 或 `27.0` 即可，代码无需改动。

---

## 七、上架与合规提示

- 只用公开 API，不申请后台模式，审核风险很低。
- 描述里不要写“系统级实时监控”“后台常驻”“状态栏显示”之类做不到或误导性的表述。
- 全部数据只在本地内存中，不采集、不上传。

---

## 八、可以继续做的扩展

| 方向 | 做法 | 限制 |
|------|------|------|
| 累计流量（今日 / 本月） | 把每次采样增量累加，用 `UserDefaults` 或 SwiftData 持久化 | 需自己处理重启、跨天；仅本 App 运行期间可统计 |
| 灵动岛 / 锁屏实时活动 | ActivityKit，App 在前台时用 `Activity.update()` 同步速度 | App 被挂起后停止更新 |
| 桌面小组件 | WidgetKit，读取 App 写入 App Group 的最近一次速度 | 非实时，由系统决定刷新时机 |
| 测速功能 | 自己下载 / 上传大文件，用 `URLSessionTaskMetrics` 统计 | 测的是本 App 的流量，可精确控制 |
| Apple Watch 表盘 | 把速度通过 WatchConnectivity 同步 | 依赖 iPhone 端 App 在前台运行 |
