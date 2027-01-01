import Charts
import SwiftUI

struct ContentView: View {
    @State private var monitor = NetworkSpeedMonitor()
    @State private var settings = AppSettings()
    @State private var pip = PiPManager()
    @State private var sourceRef = ViewRef()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            DashboardView(monitor: monitor, settings: settings)
                .tabItem {
                    Label("实时网速", systemImage: "speedometer")
                }

            FloatingWindowView(monitor: monitor, settings: settings, pip: pip, sourceRef: sourceRef)
                .tabItem {
                    Label("悬浮窗", systemImage: "pip")
                }
        }
        // 画中画的内联源视图：必须挂在窗口层级里，所以放在 TabView 背景上（透明小点，不参与交互）
        .background(
            PiPSourceView(ref: sourceRef)
                .frame(width: 20, height: 20)
                .opacity(0.01)
                .allowsHitTesting(false)
        )
        .onAppear {
            monitor.start()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                // 回到前台：丢弃旧基线重新采样
                monitor.stop()
                monitor.start()
            case .inactive, .background:
                // 悬浮窗激活时 App 在后台继续运行，采样不能停；否则进后台即停止
                if !pip.isActive {
                    monitor.stop()
                }
            default:
                break
            }
        }
    }
}

// MARK: - 实时网速页

struct DashboardView: View {
    let monitor: NetworkSpeedMonitor
    let settings: AppSettings

    @State private var dragStart: CGPoint?

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                ZStack {
                    ScrollView {
                        VStack(spacing: 16) {
                            statusBar

                            SpeedCard(
                                title: "下载",
                                systemImage: "arrow.down.circle.fill",
                                tint: .blue,
                                speed: monitor.downloadSpeed
                            )

                            SpeedCard(
                                title: "上传",
                                systemImage: "arrow.up.circle.fill",
                                tint: .purple,
                                speed: monitor.uploadSpeed
                            )

                            HistoryCard(history: monitor.history)

                            footnote
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }

                    if settings.showsInAppHUD {
                        SpeedHUDView(content: hudContent, settings: settings)
                            .position(
                                x: proxy.size.width * CGFloat(settings.hudPositionX),
                                y: proxy.size.height * CGFloat(settings.hudPositionY)
                            )
                            .gesture(dragGesture(in: proxy.size))
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("悬浮网速 HUD，可拖动")
                            .accessibilityValue(hudAccessibilityValue)
                    }
                }
                .coordinateSpace(.named("dashboardArea"))
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("实时网速")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private var hudContent: HUDContent {
        HUDContent(
            download: monitor.downloadSpeed,
            upload: monitor.uploadSpeed,
            connection: monitor.connectionType
        )
    }

    private var hudAccessibilityValue: String {
        let download = SpeedFormatter.format(monitor.downloadSpeed)
        let upload = SpeedFormatter.format(monitor.uploadSpeed)
        return "下载 \(download.value) \(download.unit)，上传 \(upload.value) \(upload.unit)"
    }

    private func dragGesture(in size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("dashboardArea"))
            .onChanged { value in
                if dragStart == nil {
                    dragStart = CGPoint(x: settings.hudPositionX, y: settings.hudPositionY)
                }
                guard let start = dragStart, size.width > 0, size.height > 0 else { return }
                let x = start.x + value.translation.width / size.width
                let y = start.y + value.translation.height / size.height
                settings.hudPositionX = Double(min(max(x, 0.06), 0.94))
                settings.hudPositionY = Double(min(max(y, 0.04), 0.96))
            }
            .onEnded { _ in
                dragStart = nil
            }
    }

    private var statusBar: some View {
        HStack(spacing: 8) {
            Image(systemName: monitor.connectionType.systemImage)
                .foregroundStyle(.secondary)
                .frame(width: 20)

            Text(monitor.connectionType.rawValue)
                .font(.subheadline)
                .foregroundStyle(.primary)

            Spacer(minLength: 8)

            Circle()
                .fill(monitor.isRunning ? Color.green : Color.secondary)
                .frame(width: 8, height: 8)

            Text(monitor.isRunning ? "监测中" : "已暂停")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 44)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .accessibilityElement(children: .combine)
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("每 0.5 秒采样一次，统计整机所有 App 与系统后台的网络流量。", systemImage: "info.circle")
            Label("数据来自网络接口的累计收发字节数，设备重启后重新计数；App 进入后台时暂停采样（开启悬浮窗时除外）。", systemImage: "exclamationmark.circle")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }
}

// MARK: - 速度卡片

private struct SpeedCard: View {
    let title: String
    let systemImage: String
    let tint: Color
    let speed: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let formatted = SpeedFormatter.format(speed)

        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(tint)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(formatted.value)
                    .font(.system(.largeTitle, design: .rounded).weight(.bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: speed))
                    .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: speed)
                    .minimumScaleFactor(0.5)
                    .lineLimit(1)

                Text(formatted.unit)
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(formatted.value) \(formatted.unit)")
    }
}

// MARK: - 速度趋势

private struct HistoryCard: View {
    let history: [SpeedSample]

    /// Y 轴上限：留 15% 余量，避免曲线顶到边缘
    private var peak: Double {
        let maxValue = history.reduce(0.0) { max($0, max($1.download, $1.upload)) }
        return max(maxValue, 1) * 1.15
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("速度趋势")
                    .font(.headline)

                Spacer()

                legend
            }

            if history.count >= 2 {
                Chart {
                    ForEach(history) { sample in
                        LineMark(
                            x: .value("时间", sample.date),
                            y: .value("速度", sample.download),
                            series: .value("方向", "下载")
                        )
                        .foregroundStyle(Color.blue)
                        .interpolationMethod(.monotone)

                        LineMark(
                            x: .value("时间", sample.date),
                            y: .value("速度", sample.upload),
                            series: .value("方向", "上传")
                        )
                        .foregroundStyle(Color.purple)
                        .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: 0...peak)
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .frame(height: 140)
                .accessibilityHidden(true)
            } else {
                Text("正在采样…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 140)
            }
        }
        .padding(20)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
    }

    private var legend: some View {
        HStack(spacing: 12) {
            legendItem(color: .blue, text: "下载")
            legendItem(color: .purple, text: "上传")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private func legendItem(color: Color, text: String) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
            Text(text)
        }
    }
}

#Preview {
    ContentView()
}
