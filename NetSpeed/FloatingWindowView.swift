import SwiftUI

/// 「悬浮窗」设置页：画中画悬浮窗开关 + 外观设置 + App 内 HUD 设置。
struct FloatingWindowView: View {
    let monitor: NetworkSpeedMonitor
    @Bindable var settings: AppSettings
    let pip: PiPManager
    let sourceRef: ViewRef

    @State private var pipActive = false
    @State private var pipError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    previewCard
                    pipControlCard
                    appearanceCard
                    contentCard
                    footnote
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("悬浮窗")
            .navigationBarTitleDisplayMode(.large)
        }
        .onAppear {
            pipActive = pip.isActive
            pip.onActiveChanged = { active in
                pipActive = active
            }
            pip.onError = { message in
                pipError = message
            }
        }
    }

    private var hudContent: HUDContent {
        HUDContent(
            download: monitor.downloadSpeed,
            upload: monitor.uploadSpeed,
            connection: monitor.connectionType
        )
    }

    // MARK: - 预览

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("悬浮窗预览")
                    .font(.headline)
                Spacer()
                Text("640 × 360 画布")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Image(uiImage: HUDRenderer.image(content: hudContent, settings: settings, scale: 2))
                .resizable()
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .accessibilityLabel("悬浮窗预览")

            Text("预览就是画中画悬浮窗里的实际画面。窗口里文字的大小、间距、内容都在这里调，改完立即生效。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - 画中画开关

    private var pipControlCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                togglePiP()
            } label: {
                Label(
                    pipActive ? "关闭悬浮窗" : "开启悬浮窗（画中画）",
                    systemImage: pipActive ? "xmark.circle.fill" : "pip.enter"
                )
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(pipActive ? .red : .blue)

            if let pipError {
                Label(pipError, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.red)
            }

            VStack(alignment: .leading, spacing: 6) {
                Label("开启后小窗浮在所有 App 和桌面之上，切到别的 App 也看得到。", systemImage: "pip")
                Label("位置：用手指把小窗拖到任意位置，系统会记住上次的位置。", systemImage: "hand.draw")
                Label("大小：双指捏合小窗可缩放；文字大小、行间距、内边距用下面的滑块调。", systemImage: "arrow.up.left.and.arrow.down.right")
                Label("关闭：点小窗上的关闭按钮，或回到这里点“关闭悬浮窗”。", systemImage: "xmark.circle")
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func togglePiP() {
        pipError = nil
        if pipActive || pip.isActive {
            pip.stop()
            pipActive = false
        } else if let view = sourceRef.view {
            pip.start(sourceView: view, settings: settings, monitor: monitor)
        } else {
            pipError = "悬浮窗还没准备好，请稍后再点一次。"
        }
    }

    // MARK: - 外观

    private var appearanceCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("外观")
                .font(.headline)

            sliderRow(
                title: "字号",
                value: $settings.fontSize,
                range: 24...120,
                step: 2,
                display: "\(Int(settings.fontSize))"
            )
            sliderRow(
                title: "行间距",
                value: $settings.lineSpacing,
                range: 0...60,
                step: 2,
                display: "\(Int(settings.lineSpacing))"
            )
            sliderRow(
                title: "内边距",
                value: $settings.padding,
                range: 8...64,
                step: 2,
                display: "\(Int(settings.padding))"
            )

            pickerRow(title: "排版") {
                Picker("排版", selection: $settings.layout) {
                    ForEach(HUDLayout.allCases) { layout in
                        Text(layout.title).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
            }

            pickerRow(title: "对齐（竖排时生效）") {
                Picker("对齐", selection: $settings.alignment) {
                    ForEach(HUDAlignment.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .disabled(settings.layout == .horizontal)
            }

            pickerRow(title: "配色") {
                Picker("配色", selection: $settings.palette) {
                    ForEach(HUDPalette.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
            }

            pickerRow(title: "速度单位（全局生效）") {
                Picker("速度单位", selection: $settings.speedUnit) {
                    ForEach(SpeedUnit.allCases) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .pickerStyle(.segmented)
            }

            pickerRow(title: "刷新间隔") {
                Picker("刷新间隔", selection: $settings.refreshInterval) {
                    Text("0.5 秒").tag(0.5)
                    Text("1 秒").tag(1.0)
                }
                .pickerStyle(.segmented)
            }

            Button("恢复默认外观") {
                settings.resetAppearance()
            }
            .buttonStyle(.bordered)
            .frame(minHeight: 44)
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func sliderRow(
        title: String,
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        display: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(display)
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: value, in: range, step: step)
                .frame(minHeight: 44)
                .accessibilityLabel(title)
        }
    }

    private func pickerRow<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline)
            content()
        }
    }

    // MARK: - 显示内容 / App 内 HUD

    private var contentCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("显示内容")
                .font(.headline)

            Toggle("显示下载速度", isOn: $settings.showsDownload)
            Toggle("显示上传速度", isOn: $settings.showsUpload)
            Toggle("显示连接类型", isOn: $settings.showsConnection)

            Divider()

            Toggle("在 App 内显示悬浮 HUD", isOn: $settings.showsInAppHUD)

            if settings.showsInAppHUD {
                VStack(alignment: .leading, spacing: 8) {
                    Text("HUD 位置（也可以到“实时网速”页直接拖动它）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        positionButton("左上", x: 0.22, y: 0.10)
                        positionButton("右上", x: 0.78, y: 0.10)
                        positionButton("居中", x: 0.50, y: 0.50)
                        positionButton("左下", x: 0.22, y: 0.90)
                        positionButton("右下", x: 0.78, y: 0.90)
                    }
                }
            }
        }
        .padding(20)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func positionButton(_ title: String, x: Double, y: Double) -> some View {
        Button(title) {
            settings.hudPositionX = x
            settings.hudPositionY = y
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, minHeight: 44)
        .buttonStyle(.bordered)
    }

    private var footnote: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("悬浮窗用系统“画中画”实现：开启期间 App 会在后台继续采样，所以需要后台音频权限；不会播放声音，也不会打断你正在听的音乐。", systemImage: "info.circle")
            Label("iOS 不允许第三方 App 像安卓那样画透明悬浮窗或指定窗口坐标：小窗位置和窗口大小由系统控制（可拖动、可捏合），窗口内的文字大小与间距完全由本 App 设置。", systemImage: "exclamationmark.circle")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
        .padding(.top, 4)
    }
}
