import Charts
import SwiftUI

struct ContentView: View {
    @State private var monitor = NetworkSpeedMonitor()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        NavigationStack {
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
            .background(Color(.systemGroupedBackground))
            .navigationTitle("实时网速")
            .navigationBarTitleDisplayMode(.large)
        }
        .onAppear {
            monitor.start()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .active:
                monitor.start()
            case .inactive, .background:
                // 进入后台后系统会挂起 App，采样没有意义，回到前台时重新建立基线
                monitor.stop()
            default:
                break
            }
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
            Label("数据来自网络接口的累计收发字节数，设备重启后重新计数；App 进入后台时暂停采样。", systemImage: "exclamationmark.circle")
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
