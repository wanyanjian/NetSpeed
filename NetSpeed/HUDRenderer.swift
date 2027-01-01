import CoreMedia
import CoreVideo
import UIKit

/// 一帧 HUD 需要展示的数据
struct HUDContent {
    let download: Double
    let upload: Double
    let connection: ConnectionType
}

/// 把 HUD 内容绘制成图片 / 像素缓冲 / 视频样本缓冲。
///
/// 画布固定 640×360（16:9）：App 内预览与画中画悬浮窗使用同一套绘制代码，所见即所得。
/// 画中画窗口里的内容本质上是视频帧，所以这里走 CoreGraphics 绘制 → CVPixelBuffer → CMSampleBuffer 的链路。
enum HUDRenderer {

    static let canvasSize = CGSize(width: 640, height: 360)

    // MARK: - 颜色（App 内 SwiftUI HUD 也复用这里的 UIColor）

    static func backgroundColor(_ palette: HUDPalette) -> UIColor {
        palette == .dark ? UIColor(white: 0.07, alpha: 1) : UIColor(white: 0.96, alpha: 1)
    }

    static func primaryColor(_ palette: HUDPalette) -> UIColor {
        palette == .dark ? UIColor(white: 1.0, alpha: 1) : UIColor(white: 0.08, alpha: 1)
    }

    static func secondaryColor(_ palette: HUDPalette) -> UIColor {
        palette == .dark ? UIColor(white: 0.68, alpha: 1) : UIColor(white: 0.42, alpha: 1)
    }

    static func downloadColor(_ palette: HUDPalette) -> UIColor {
        palette == .dark
            ? UIColor(red: 0.25, green: 0.78, blue: 1.0, alpha: 1)
            : UIColor(red: 0.0, green: 0.42, blue: 0.90, alpha: 1)
    }

    static func uploadColor(_ palette: HUDPalette) -> UIColor {
        palette == .dark
            ? UIColor(red: 0.80, green: 0.56, blue: 1.0, alpha: 1)
            : UIColor(red: 0.46, green: 0.22, blue: 0.80, alpha: 1)
    }

    // MARK: - 图片（App 内预览）

    static func image(content: HUDContent, settings: AppSettings, scale: CGFloat) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = max(1, scale)
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: canvasSize, format: format)
        return renderer.image { context in
            let cg = context.cgContext
            backgroundColor(settings.palette).setFill()
            cg.fill(CGRect(origin: .zero, size: canvasSize))
            drawContent(content: content, settings: settings, in: cg)
        }
    }

    // MARK: - 像素缓冲（画中画）

    static func makePixelBuffer(content: HUDContent, settings: AppSettings) -> CVPixelBuffer? {
        let width = Int(canvasSize.width)
        let height = Int(canvasSize.height)

        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any](),
            kCVPixelBufferCGImageCompatibilityKey as String: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ]

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            attributes as CFDictionary,
            &pixelBuffer
        )
        guard status == kCVReturnSuccess, let buffer = pixelBuffer else { return nil }

        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(buffer)
        let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let cg = CGContext(
            data: baseAddress,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: bitmapInfo
        ) else { return nil }

        // CGBitmapContext 原点在左下角，先翻转成 UIKit 的左上角坐标系，再复用同一套绘制代码
        cg.translateBy(x: 0, y: CGFloat(height))
        cg.scaleBy(x: 1, y: -1)

        UIGraphicsPushContext(cg)
        backgroundColor(settings.palette).setFill()
        cg.fill(CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        drawContent(content: content, settings: settings, in: cg)
        UIGraphicsPopContext()

        return buffer
    }

    // MARK: - 样本缓冲

    static func makeSampleBuffer(pixelBuffer: CVPixelBuffer, presentationTime: CMTime) -> CMSampleBuffer? {
        var formatDescription: CMVideoFormatDescription?
        let formatStatus = CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )
        guard formatStatus == noErr, let format = formatDescription else { return nil }

        var timing = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: 30),
            presentationTimeStamp: presentationTime,
            decodeTimeStamp: .invalid
        )
        var sampleBuffer: CMSampleBuffer?
        let bufferStatus = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: format,
            sampleTiming: &timing,
            sampleBufferOut: &sampleBuffer
        )
        guard bufferStatus == noErr, let buffer = sampleBuffer else { return nil }

        // 有新帧就立即替换，不按时间轴排队播放
        CMSetAttachment(
            buffer,
            key: kCMSampleAttachmentKey_DisplayImmediately,
            value: kCFBooleanTrue,
            attachmentMode: kCMAttachmentMode_ShouldPropagate
        )
        return buffer
    }

    // MARK: - 绘制

    private struct PositionedLine {
        let line: NSAttributedString
        let offset: CGPoint
    }

    private struct LineBlock {
        let items: [PositionedLine]
        let size: CGSize
    }

    private static func drawContent(content: HUDContent, settings: AppSettings, in cg: CGContext) {
        let padding = CGFloat(settings.padding)
        let available = CGRect(
            x: padding,
            y: padding,
            width: canvasSize.width - padding * 2,
            height: canvasSize.height - padding * 2
        )
        guard available.width > 0, available.height > 0 else { return }

        var fontSize = CGFloat(settings.fontSize)
        // 内容过宽 / 过高时逐步缩小字号，最多缩 4 次
        for _ in 0..<5 {
            let lines = makeLines(content: content, settings: settings, fontSize: fontSize)
            guard !lines.isEmpty else { return }
            let block = layout(lines: lines, settings: settings)

            if block.size.width <= available.width, block.size.height <= available.height {
                let originX = available.minX + (available.width - block.size.width) / 2
                let originY = available.minY + (available.height - block.size.height) / 2
                for item in block.items {
                    item.line.draw(at: CGPoint(x: originX + item.offset.x, y: originY + item.offset.y))
                }
                return
            }
            fontSize *= 0.85
        }
    }

    private static func makeLines(content: HUDContent, settings: AppSettings, fontSize: CGFloat) -> [NSAttributedString] {
        let palette = settings.palette
        let primary = primaryColor(palette)
        let secondary = secondaryColor(palette)

        let valueFont = numberFont(size: fontSize, weight: .bold)
        let unitFont = roundedFont(size: fontSize * 0.5, weight: .semibold)
        let arrowFont = roundedFont(size: fontSize * 0.72, weight: .heavy)
        let smallFont = roundedFont(size: fontSize * 0.34, weight: .semibold)

        func speedLine(arrow: String, speed: Double, tint: UIColor) -> NSAttributedString {
            let formatted = SpeedFormatter.format(speed, unit: settings.speedUnit)
            let line = NSMutableAttributedString()
            line.append(NSAttributedString(string: arrow + " ", attributes: [.font: arrowFont, .foregroundColor: tint]))
            line.append(NSAttributedString(string: formatted.value, attributes: [.font: valueFont, .foregroundColor: primary]))
            line.append(NSAttributedString(string: " " + formatted.unit, attributes: [.font: unitFont, .foregroundColor: secondary]))
            return line
        }

        var lines: [NSAttributedString] = []
        if settings.showsDownload {
            lines.append(speedLine(arrow: "↓", speed: content.download, tint: downloadColor(palette)))
        }
        if settings.showsUpload {
            lines.append(speedLine(arrow: "↑", speed: content.upload, tint: uploadColor(palette)))
        }
        if settings.showsConnection {
            lines.append(NSAttributedString(
                string: content.connection.rawValue,
                attributes: [.font: smallFont, .foregroundColor: secondary]
            ))
        }
        return lines
    }

    private static func layout(lines: [NSAttributedString], settings: AppSettings) -> LineBlock {
        let spacing = CGFloat(settings.lineSpacing)
        let sizes = lines.map { $0.size() }

        switch settings.layout {
        case .vertical:
            let rowHeight = sizes.map { $0.height }.max() ?? 0
            let width = sizes.map { $0.width }.max() ?? 0
            let height = rowHeight * CGFloat(lines.count) + spacing * CGFloat(max(0, lines.count - 1))
            var items: [PositionedLine] = []
            for (index, line) in lines.enumerated() {
                let lineWidth = sizes[index].width
                let x: CGFloat
                switch settings.alignment {
                case .leading:
                    x = 0
                case .center:
                    x = (width - lineWidth) / 2
                case .trailing:
                    x = width - lineWidth
                }
                let y = CGFloat(index) * (rowHeight + spacing) + (rowHeight - sizes[index].height) / 2
                items.append(PositionedLine(line: line, offset: CGPoint(x: x, y: y)))
            }
            return LineBlock(items: items, size: CGSize(width: width, height: height))

        case .horizontal:
            let gap = spacing * 2
            let width = sizes.map { $0.width }.reduce(0, +) + gap * CGFloat(max(0, lines.count - 1))
            let height = sizes.map { $0.height }.max() ?? 0
            var items: [PositionedLine] = []
            var x: CGFloat = 0
            for (index, line) in lines.enumerated() {
                let y = (height - sizes[index].height) / 2
                items.append(PositionedLine(line: line, offset: CGPoint(x: x, y: y)))
                x += sizes[index].width + gap
            }
            return LineBlock(items: items, size: CGSize(width: width, height: height))
        }
    }

    // MARK: - 字体

    private static func roundedFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }

    private static func numberFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        // 等宽数字：速度跳动时宽度不变，不会左右抖动
        let base = UIFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(.rounded) else { return base }
        return UIFont(descriptor: descriptor, size: size)
    }
}
