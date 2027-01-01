import Foundation

/// 把「字节/秒」格式化为适合展示的数值 + 单位。
enum SpeedFormatter {

    struct Formatted: Equatable {
        let value: String
        let unit: String
    }

    private static let units = ["B/s", "KB/s", "MB/s", "GB/s"]

    static func format(_ bytesPerSecond: Double) -> Formatted {
        var value = max(0, bytesPerSecond.isFinite ? bytesPerSecond : 0)
        var unitIndex = 0

        while value >= 1024, unitIndex < units.count - 1 {
            value /= 1024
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
