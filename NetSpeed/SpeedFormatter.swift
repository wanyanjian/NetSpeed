import Foundation

/// 速度显示单位（全局生效，App 内卡片 / 悬浮窗 / HUD 共用）
enum SpeedUnit: String, CaseIterable, Identifiable {
    /// 字节每秒：B/s、KB/s、MB/s、GB/s（1024 进制，文件下载的习惯口径）
    case bytesPerSecond
    /// 比特每秒：bps、Kbps、Mbps、Gbps（1000 进制，运营商带宽的习惯口径）
    case bitsPerSecond

    var id: String { rawValue }

    var title: String {
        switch self {
        case .bytesPerSecond:
            return "MB/s"
        case .bitsPerSecond:
            return "Mbps"
        }
    }
}

/// 把「字节/秒」格式化为适合展示的数值 + 单位。
enum SpeedFormatter {

    struct Formatted: Equatable {
        let value: String
        let unit: String
    }

    private static let byteUnits = ["B/s", "KB/s", "MB/s", "GB/s"]
    private static let bitUnits = ["bps", "Kbps", "Mbps", "Gbps"]

    static func format(_ bytesPerSecond: Double, unit: SpeedUnit = .bytesPerSecond) -> Formatted {
        let bytes = max(0, bytesPerSecond.isFinite ? bytesPerSecond : 0)

        let scaled: Double
        let divisor: Double
        let units: [String]
        switch unit {
        case .bytesPerSecond:
            scaled = bytes
            divisor = 1024
            units = byteUnits
        case .bitsPerSecond:
            scaled = bytes * 8
            divisor = 1000
            units = bitUnits
        }

        var value = scaled
        var unitIndex = 0
        while value >= divisor, unitIndex < units.count - 1 {
            value /= divisor
            unitIndex += 1
        }

        let decimals: Int
        switch unitIndex {
        case 0:
            decimals = 0
        case 1:
            decimals = value >= 100 ? 0 : 1
        case 2:
            decimals = value >= 100 ? 1 : 2
        default:
            decimals = 2
        }

        return Formatted(
            value: String(format: "%.\(decimals)f", value),
            unit: units[unitIndex]
        )
    }
}
