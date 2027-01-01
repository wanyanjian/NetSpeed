import Foundation
import Observation

/// 悬浮 HUD 的排版方向
enum HUDLayout: String, CaseIterable, Identifiable {
    case vertical
    case horizontal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vertical:
            return "竖排"
        case .horizontal:
            return "横排"
        }
    }
}

/// 竖排时多行内容的对齐方式
enum HUDAlignment: String, CaseIterable, Identifiable {
    case leading
    case center
    case trailing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .leading:
            return "左对齐"
        case .center:
            return "居中"
        case .trailing:
            return "右对齐"
        }
    }
}

/// 配色方案
enum HUDPalette: String, CaseIterable, Identifiable {
    case dark
    case light

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dark:
            return "深色"
        case .light:
            return "浅色"
        }
    }
}

/// 悬浮 HUD 的全部可调外观，App 内 HUD 与画中画悬浮窗共用同一套设置。
///
/// 尺寸单位说明：字号 / 行间距 / 内边距都是「画布单位」。
/// 画布固定为 640×360（16:9），App 内预览与画中画悬浮窗用同一套绘制代码渲染，
/// 所以预览里看到的比例就是悬浮窗里的实际比例。
@Observable
final class AppSettings {

    // MARK: - 外观

    /// 字号（画布单位），24...120
    var fontSize: Double { didSet { persist() } }
    /// 行间距（画布单位），0...60
    var lineSpacing: Double { didSet { persist() } }
    /// 内边距（画布单位），8...64
    var padding: Double { didSet { persist() } }
    /// 排版方向
    var layout: HUDLayout { didSet { persist() } }
    /// 竖排对齐方式
    var alignment: HUDAlignment { didSet { persist() } }
    /// 配色
    var palette: HUDPalette { didSet { persist() } }
    /// 速度显示单位（全局：仪表盘、悬浮窗、HUD 共用）
    var speedUnit: SpeedUnit { didSet { persist() } }

    // MARK: - 显示内容

    var showsDownload: Bool { didSet { persist() } }
    var showsUpload: Bool { didSet { persist() } }
    var showsConnection: Bool { didSet { persist() } }

    // MARK: - 悬浮窗

    /// 画中画悬浮窗的刷新间隔（秒）：0.5 或 1.0
    var refreshInterval: Double { didSet { persist() } }
    /// 是否在 App 内显示可拖动的悬浮 HUD
    var showsInAppHUD: Bool { didSet { persist() } }
    /// App 内悬浮 HUD 中心点（相对「实时网速」页可用区域的比例 0...1）
    var hudPositionX: Double { didSet { persist() } }
    var hudPositionY: Double { didSet { persist() } }

    // MARK: - 默认值

    private enum Default {
        static let fontSize: Double = 64
        static let lineSpacing: Double = 8
        static let padding: Double = 24
        static let layout: HUDLayout = .vertical
        static let alignment: HUDAlignment = .center
        static let palette: HUDPalette = .dark
        static let refreshInterval: Double = 0.5
        static let hudPositionX: Double = 0.5
        static let hudPositionY: Double = 0.16
    }

    private static let prefix = "netspeed.hud."

    init() {
        let defaults = UserDefaults.standard
        fontSize = defaults.object(forKey: Self.prefix + "fontSize") as? Double ?? Default.fontSize
        lineSpacing = defaults.object(forKey: Self.prefix + "lineSpacing") as? Double ?? Default.lineSpacing
        padding = defaults.object(forKey: Self.prefix + "padding") as? Double ?? Default.padding
        layout = defaults.string(forKey: Self.prefix + "layout").flatMap(HUDLayout.init(rawValue:)) ?? Default.layout
        alignment = defaults.string(forKey: Self.prefix + "alignment").flatMap(HUDAlignment.init(rawValue:)) ?? Default.alignment
        palette = defaults.string(forKey: Self.prefix + "palette").flatMap(HUDPalette.init(rawValue:)) ?? Default.palette
        speedUnit = defaults.string(forKey: Self.prefix + "speedUnit").flatMap(SpeedUnit.init(rawValue:)) ?? .bytesPerSecond
        showsDownload = defaults.object(forKey: Self.prefix + "showsDownload") as? Bool ?? true
        showsUpload = defaults.object(forKey: Self.prefix + "showsUpload") as? Bool ?? true
        showsConnection = defaults.object(forKey: Self.prefix + "showsConnection") as? Bool ?? true
        refreshInterval = defaults.object(forKey: Self.prefix + "refreshInterval") as? Double ?? Default.refreshInterval
        showsInAppHUD = defaults.object(forKey: Self.prefix + "showsInAppHUD") as? Bool ?? false
        hudPositionX = defaults.object(forKey: Self.prefix + "hudPositionX") as? Double ?? Default.hudPositionX
        hudPositionY = defaults.object(forKey: Self.prefix + "hudPositionY") as? Double ?? Default.hudPositionY
    }

    /// 恢复默认外观（不动 App 内 HUD 的位置与开关）
    func resetAppearance() {
        fontSize = Default.fontSize
        lineSpacing = Default.lineSpacing
        padding = Default.padding
        layout = Default.layout
        alignment = Default.alignment
        palette = Default.palette
        refreshInterval = Default.refreshInterval
        showsDownload = true
        showsUpload = true
        showsConnection = true
    }

    private func persist() {
        let defaults = UserDefaults.standard
        defaults.set(fontSize, forKey: Self.prefix + "fontSize")
        defaults.set(lineSpacing, forKey: Self.prefix + "lineSpacing")
        defaults.set(padding, forKey: Self.prefix + "padding")
        defaults.set(layout.rawValue, forKey: Self.prefix + "layout")
        defaults.set(alignment.rawValue, forKey: Self.prefix + "alignment")
        defaults.set(palette.rawValue, forKey: Self.prefix + "palette")
        defaults.set(speedUnit.rawValue, forKey: Self.prefix + "speedUnit")
        defaults.set(showsDownload, forKey: Self.prefix + "showsDownload")
        defaults.set(showsUpload, forKey: Self.prefix + "showsUpload")
        defaults.set(showsConnection, forKey: Self.prefix + "showsConnection")
        defaults.set(refreshInterval, forKey: Self.prefix + "refreshInterval")
        defaults.set(showsInAppHUD, forKey: Self.prefix + "showsInAppHUD")
        defaults.set(hudPositionX, forKey: Self.prefix + "hudPositionX")
        defaults.set(hudPositionY, forKey: Self.prefix + "hudPositionY")
    }
}
