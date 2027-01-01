import SwiftUI

/// App 内的悬浮 HUD（SwiftUI 版）：显示在「实时网速」页上层，可拖动位置。
/// 外观设置与画中画悬浮窗共用 AppSettings，尺寸按画布比例 0.3 缩放，保证观感一致。
struct SpeedHUDView: View {
    let content: HUDContent
    let settings: AppSettings

    /// 画布单位 → App 内 pt 的缩放比例（画布 640×360，App 内 HUD 约 192×108pt）
    private static let hudScale: CGFloat = 0.3

    var body: some View {
        let palette = settings.palette
        let numberSize = CGFloat(settings.fontSize) * Self.hudScale
        let spacing = CGFloat(settings.lineSpacing) * Self.hudScale
        let padding = CGFloat(settings.padding) * Self.hudScale

        Group {
            switch settings.layout {
            case .vertical:
                VStack(alignment: stackAlignment, spacing: spacing) {
                    lines(numberSize: numberSize, palette: palette)
                }
            case .horizontal:
                HStack(alignment: .center, spacing: spacing * 2) {
                    lines(numberSize: numberSize, palette: palette)
                }
            }
        }
        .padding(padding)
        .background(Color(uiColor: HUDRenderer.backgroundColor(palette)))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        .fixedSize()
    }

    private var stackAlignment: HorizontalAlignment {
        switch settings.alignment {
        case .leading:
            return .leading
        case .center:
            return .center
        case .trailing:
            return .trailing
        }
    }

    @ViewBuilder
    private func lines(numberSize: CGFloat, palette: HUDPalette) -> some View {
        if settings.showsDownload {
            speedLine(
                arrow: "↓",
                speed: content.download,
                tint: Color(uiColor: HUDRenderer.downloadColor(palette)),
                numberSize: numberSize,
                palette: palette
            )
        }
        if settings.showsUpload {
            speedLine(
                arrow: "↑",
                speed: content.upload,
                tint: Color(uiColor: HUDRenderer.uploadColor(palette)),
                numberSize: numberSize,
                palette: palette
            )
        }
        if settings.showsConnection {
            Text(content.connection.rawValue)
                .font(.system(size: numberSize * 0.34, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(uiColor: HUDRenderer.secondaryColor(palette)))
        }
    }

    private func speedLine(arrow: String, speed: Double, tint: Color, numberSize: CGFloat, palette: HUDPalette) -> some View {
        let formatted = SpeedFormatter.format(speed, unit: settings.speedUnit)
        return HStack(alignment: .firstTextBaseline, spacing: numberSize * 0.08) {
            Text(arrow)
                .font(.system(size: numberSize * 0.72, weight: .heavy, design: .rounded))
                .foregroundStyle(tint)
            Text(formatted.value)
                .font(.system(size: numberSize, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(uiColor: HUDRenderer.primaryColor(palette)))
            Text(formatted.unit)
                .font(.system(size: numberSize * 0.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(uiColor: HUDRenderer.secondaryColor(palette)))
        }
    }
}
