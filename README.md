# NetSpeed — iPhone 实时网速（上传 / 下载）App

一个纯 SwiftUI 的 App，两个标签页：

- **实时网速**：实时显示整机下载 / 上传速度、当前连接类型（Wi-Fi / 蜂窝）、近 30 秒速度趋势；可开启一个可拖动的 App 内悬浮 HUD。
- **悬浮窗**：用系统「画中画」做一个浮在所有 App 和桌面之上的网速小窗；字号、行间距、内边距、排版、配色、显示内容、刷新间隔都能在 App 内调，改完立即生效；App 内预览与悬浮窗是同一套渲染代码，所见即所得。

- 最低部署版本：iOS 17.0（iPhone 13 Pro Max / iOS 27.0.1 上直接运行）
- 无第三方依赖、无网络请求、无数据采集
- 只使用公开 API（`getifaddrs`、`NWPathMonitor`、`AVPictureInPictureController`、SwiftUI、Charts）
- 新增 `UIBackgroundModes: audio`：仅用于画中画悬浮窗开启期间让 App 在后台继续采样，不播放声音、不打断其他音频

---

## 一、先说结论：iOS 上能做到什么、做不到什么

**能做到（本工程已实现）**

| 能力 | 说明 |
|------|------|
| App 内实时显示整机上传 / 下载速度 | 每 0.5 秒采样一次网络接口累计字节数，求差得到瞬时速度 |
| 识别当前连接类型 | `NWPathMonitor`：Wi-Fi / 蜂窝 / 有线 / 无网络 |
| 近 30 秒速度趋势图 | Swift Charts 双折线 |
| 悬浮在所有 App / 桌面之上的网速小窗 | 系统画中画（`AVPictureInPictureVideoCallViewController` + `AVSampleBufferDisplayLayer` 自绘帧），开启期间 App 在后台继续采样刷新 |
| 悬浮窗外观可调：字号 / 行间距 / 内边距 / 排版（竖排·横排）/ 对齐 / 配色 / 显示项 / 刷新间隔 | App 内「悬浮窗」页滑块与开关，实时生效，持久化到 `UserDefaults` |
| 悬浮窗位置 | 手指拖动小窗到任意位置，系统记住上次位置（App 不能指定坐标） |
| 悬浮窗大小 | 用户可捏合缩放小窗；窗口内文字大小与间距由 App 设置控制 |
| App 内悬浮 HUD（位置可拖、可预设） | 「实时网速」页上层，拖动即记住位置；也可在设置里选左上 / 右上 / 居中 / 左下 / 右下 |
| 流量统计（今日 / 本月，Wi-Fi 与蜂窝分开） | 按接口名区分 `en*` 与 `pdp_ip*` 的增量累计，写入 `UserDefaults`，按天 / 按月自动滚动并清理旧记录；可一键清零 |
| 速度单位切换 | 全局 `MB/s`（1024 进制，字节）或 `Mbps`（1000 进制，比特），仪表盘 / 悬浮窗 / HUD 同步生效 |
| 悬浮窗后台保活加固 | 画中画激活期间：静音音频循环（全零 WAV，`mixWithOthers`，不发声）+ 音频中断 / 媒体服务重置后自动恢复会话与保活播放器 |
| 真机安装 | 免费 Apple ID 即可（7 天有效期），付费开发者账号 1 年 |

**做不到（未越狱 + 只用公开 API 的前提下）**

| 需求 | 为什么做不到 |
|------|--------------|
| 状态栏常驻实时网速（像安卓那样） | 状态栏归系统所有，App 无法改写；调用私有 API 会被 App Store 拒绝 |
| 安卓式透明悬浮窗：任意坐标、透明背景、盖在状态栏上 | iOS 没有悬浮窗权限，`UIWindow` 只能覆盖自己的 App；画中画是唯一能浮在其他 App 之上的公开能力，窗口是系统画的圆角小卡片（不透明、位置/窗口大小由系统控制） |
| 无画中画时的后台持续显示 | App 进入后台约几十秒内会被系统挂起；只有画中画开启期间（或定位/音频/VoIP 等后台模式）才能继续运行 |
| 桌面小组件每秒刷新 | WidgetKit 的时间线由系统调度，通常几分钟才刷新一次，无法做到秒级 |
| 灵动岛 / 锁屏实时活动持续刷新 | Live Activity 只能在 App 运行时由 App 主动更新；App 被挂起后无法继续采样，除非由服务端推送更新（但服务端并不知道你手机的网速） |
| 分 App 统计流量 | 系统不提供该能力（MetricKit 只能拿到本 App 的周期统计） |

> Apple DTS 在开发者论坛中明确说明：`getifaddrs` 属于 legacy 接口，但至今仍是获取整机网络字节计数的唯一公开途径（计数器在设备重启后清零、为 UInt32 在 4 GiB 处回绕）。画中画悬浮小窗是 App Store 上「悬浮时钟 / 悬浮窗」类 App 的通用做法（自用侧载无审核问题；上架需注意审核对画中画用途的认定）。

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

## 三、悬浮窗（画中画）与 HUD 自定义

### 画中画悬浮窗怎么实现的

```
设置页点「开启悬浮窗」
   │
   ├─ AVAudioSession(.playback, .mixWithOthers) 激活（画中画的前置条件，不播放声音）
   ├─ AVPictureInPictureVideoCallViewController（系统提供的画中画容器）
   │     └─ PiPDisplayView（layer 是 AVSampleBufferDisplayLayer）
   ├─ AVPictureInPictureController(contentSource: activeVideoCallSourceView + contentViewController)
   │
   ▼
每 0.5s（可调 1s）：NetworkSpeedMonitor 的最新速度
   → HUDRenderer 用 CoreGraphics 把「↓ 12.4 MB/s / ↑ 1.2 MB/s / Wi-Fi」画进 640×360 画布
   → CVPixelBuffer（BGRA）→ CMSampleBuffer（DisplayImmediately）
   → sampleBufferRenderer.enqueue() → 悬浮小窗刷新
```

- 悬浮窗开启期间系统允许 App 在后台持续运行，所以采样任务和逐帧渲染任务都不会被挂起；关掉小窗后一切恢复原样。
- **后台保活加固**：画中画激活时额外播放一段内存生成的 1 秒全零 WAV（`AVAudioPlayer` 循环、音量 0.01、`mixWithOthers`，完全无声），让音频会话保持「正在播放」；监听 `AVAudioSession.interruptionNotification` 与 `mediaServicesWereResetNotification`，来电 / 其他 App 打断结束后自动重新激活会话并重启保活播放器；关闭悬浮窗时停止播放并释放音频会话。
- 设置页顶部的预览图由同一个 `HUDRenderer` 生成，和悬浮窗里显示的像素完全一致。
- 画布固定 640×360（16:9），字号 / 行间距 / 内边距都以「画布单位」表示：字号 24–120、行间距 0–60、内边距 8–64；内容超出画布时会自动等比缩小字号兜底。

### 可调项一览

| 设置 | 范围 / 选项 | 作用位置 |
|------|-------------|----------|
| 字号 | 24–120（默认 64） | 画中画悬浮窗 + App 内 HUD + 预览 |
| 行间距 | 0–60（默认 8） | 同上 |
| 内边距 | 8–64（默认 24） | 同上 |
| 排版 | 竖排 / 横排 | 同上 |
| 对齐 | 左 / 居中 / 右（竖排时生效） | 同上 |
| 配色 | 深色 / 浅色 | 同上 |
| 速度单位 | MB/s / Mbps | 全局：仪表盘 + 悬浮窗 + HUD |
| 刷新间隔 | 0.5 秒 / 1 秒 | 画中画悬浮窗 |
| 显示内容 | 下载 / 上传 / 连接类型 三个开关 | 同上 |
| App 内 HUD 开关与位置 | 开关 + 5 个预设位置 + 在「实时网速」页直接拖动 | 仅 App 内 HUD |

### 位置与大小的真实边界

- **画中画悬浮窗的位置**：系统不允许 App 指定坐标。开启后用手指把小窗拖到任意位置，系统会记住上次位置；拖到边缘自动吸附。
- **画中画悬浮窗的窗口大小**：由系统控制，用户可双指捏合缩放；窗口里的文字大小、间距由本 App 设置。
- **App 内 HUD**：位置完全由本 App 控制（拖动或预设），只显示在「实时网速」页内。
- **iOS 27 设置项**：如果切到主屏幕后小窗没有自动出现，检查 设置 → 通用 → 画中画 →「自动开启画中画」是否打开；也可以直接在 App 里点按钮先开小窗再切 App，不依赖该开关。

---

## 四、工程结构

```
NetSpeed/                        ← 仓库根目录（把整个 NetSpeed 文件夹作为仓库根推送）
├── project.yml                  ← XcodeGen 配置（可选，命令行一键生成 .xcodeproj）
├── README.md
├── .github/workflows/build-ipa.yml   ← 没有 Mac 时，用 GitHub Actions 云端编译未签名 ipa
└── NetSpeed/                    ← 源码目录（9 个 .swift 文件）
    ├── NetSpeedApp.swift        ← @main 入口
    ├── NetworkSpeedMonitor.swift← 采样核心：getifaddrs + NWPathMonitor + 0.5s 定时
    ├── SpeedFormatter.swift     ← 字节/秒 → B/s、KB/s、MB/s、GB/s
    ├── AppSettings.swift        ← 悬浮 HUD 全部可调项 + UserDefaults 持久化
    ├── HUDRenderer.swift        ← 640×360 画布绘制 → UIImage / CVPixelBuffer / CMSampleBuffer
    ├── PiPManager.swift         ← 画中画悬浮窗：控制器、逐帧渲染、音频会话、代理回调
    ├── SpeedHUDView.swift       ← App 内可拖动 HUD（SwiftUI）
    ├── FloatingWindowView.swift ← 「悬浮窗」设置页：预览、开关、滑块、显示项
    ├── ContentView.swift        ← TabView + 「实时网速」仪表盘（卡片、趋势图、流量统计、HUD 拖拽）
    └── Assets.xcassets/         ← 资源目录：AppIcon.appiconset（1024×1024 网速仪表盘图标，满版无透明）
```

---

## 五、构建与安装

### 路径 A：有 Mac（推荐，最省事）

1. 在 Mac App Store 安装 **Xcode 27**（自带 iOS 27 SDK，可直接真机调试 27.0.1 的 iPhone；Xcode 27 需要较新的 macOS，按 App Store 提示升级系统即可）。
2. 建工程，二选一：
   - **手动建工程（不用装任何工具）**：Xcode → File → New → Project → iOS → App，Product Name 填 `NetSpeed`，Interface 选 `SwiftUI`，Language 选 `Swift`，Storage 选 `None`。建好后删掉模板生成的 `ContentView.swift` 和 `NetSpeedApp.swift`，把本目录 `NetSpeed/` 下的 9 个 `.swift` 文件和 `Assets.xcassets` 文件夹一起拖进工程（勾选 *Copy items if needed*，*Add to targets* 勾选 NetSpeed；图标在 `Assets.xcassets/AppIcon.appiconset` 里，拖进去后桌面图标即生效）；手动建工程时记得在 Info.plist 加 `UIBackgroundModes` → `audio`（画中画悬浮窗需要），用 XcodeGen 则 `project.yml` 已配好。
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
3. 下载 artifact 里的 `NetSpeed.ipa`，在 Windows 上用 **Sideloadly** 或 **AltStore** 选择该 ipa，用你的免费 Apple ID 重签名并安装到 iPhone（需要 iPhone 开启开发者模式并信任证书），详细步骤见第六节方式 3。
4. 同样 7 天过期，过期后重新签名安装即可。
5. 或者租用云端 Mac（MacinCloud、AWS EC2 Mac 等）按路径 A 操作。

### 路径 C：模拟器（不推荐用于验证网速）

模拟器里 `getifaddrs` 读到的是 **Mac 的网卡计数**，显示的是 Mac 的流量而不是手机的。所以务必用真机验证；模拟器只能用来看界面。

---

## 六、打包成 .ipa 并安装到真机

先明确一点：**iOS 的编译和签名只能在 macOS 上完成**（Xcode 工具链没有 Windows 版），所以 ipa 只能在 Mac 或云端 macOS 上产出。下面三种方式任选其一，产出的都是可以装进 iPhone 的安装包。

### 方式 1：Xcode 直接真机运行（不用手动导出 ipa，最省事）

连上 iPhone 按 `⌘R`，Xcode 自动签名并安装，效果等同于装了一个 ipa。步骤见第五节路径 A。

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
| `xcodebuild: error: scheme NetSpeed not found` | 确认 `xcodegen generate` 执行成功、`NetSpeed.xcodeproj` 已生成（`project.yml` 已声明 scheme） |
| 手机提示 “Untrusted Developer / 不受信任的开发者” | 设置 → 通用 → VPN 与设备管理 → 信任你的 Apple ID 证书 |
| 手机提示 “Developer Mode disabled” | 设置 → 隐私与安全性 → 开发者模式 → 打开并重启 |
| 免费账号报 “maximum number of apps / App IDs” | 等 7 天，或删除不用的自签 App |
| 装好后打开闪退、图标变灰 | 签名已过期，重新安装 |

---

## 七、iOS 27 相关说明

- 用 **Xcode 27** 打开即可，工程最低部署版本 17.0，在 27.0.1 的设备上以 27 SDK 运行；本工程没有用到任何 iOS 27 新特性，也不依赖旧版本被移除的 API。
- 界面全部用标准 SwiftUI 组件和语义色，系统会自动适配 iOS 26 引入、27 延续的 Liquid Glass 风格，不需要额外写适配代码。
- 本工程**不申请任何运行时权限**（没有网络权限弹窗、没有 ATT、没有定位、没有麦克风），因为 `getifaddrs` 和 `NWPathMonitor` 都不需要授权；Info.plist 里唯一的后台声明是 `UIBackgroundModes: audio`，只在画中画悬浮窗开启时使用。
- 在 iOS 27 上若 Xcode 提示最低部署版本要求更高，把 `project.yml` 里的 `deploymentTarget` 改成 `18.0` 或 `27.0` 即可，代码无需改动。

---

## 八、上架与合规提示

- 只用公开 API；`UIBackgroundModes: audio` 仅服务于画中画悬浮窗，属于系统允许的用途，但审核时可能被人工确认用途，描述里如实写明「画中画悬浮窗展示实时网速」即可。
- 描述里不要写“系统级实时监控”“状态栏显示”“任意位置透明悬浮窗”之类做不到或误导性的表述。
- 全部数据只在本地，不采集、不上传。

---

## 九、可以继续做的扩展

| 方向 | 做法 | 限制 |
|------|------|------|
| 历史流量按天查看 | 已有按天持久化的 `netspeed.traffic.day.*` 数据，加一个列表页即可 | 仅覆盖 App 采样期间 |
| 灵动岛 / 锁屏实时活动 | ActivityKit，App 在前台时用 `Activity.update()` 同步速度 | App 被挂起后停止更新；13 Pro Max 没有灵动岛，只有锁屏 |
| 桌面小组件 | WidgetKit，读取 App 写入 App Group 的最近一次速度 | 非实时，由系统决定刷新时机；需要新增 Widget Extension target |
| 测速功能 | 自己下载 / 上传大文件，用 `URLSessionTaskMetrics` 统计 | 测的是本 App 的流量，可精确控制 |
| Apple Watch 表盘 | 把速度通过 WatchConnectivity 同步 | 依赖 iPhone 端 App 在前台运行 |
