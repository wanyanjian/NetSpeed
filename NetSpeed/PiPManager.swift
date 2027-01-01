import AVFoundation
import AVKit
import SwiftUI
import UIKit

/// 画中画悬浮窗管理器。
///
/// 原理：用系统的「视频通话画中画」能力（AVPictureInPictureVideoCallViewController + AVSampleBufferDisplayLayer），
/// 自己把网速画面逐帧绘制成 CVPixelBuffer → CMSampleBuffer 塞进画中画窗口。
/// 画中画开启期间系统会让 App 在后台继续运行，因此可以持续采样、持续刷新悬浮窗。
///
/// iOS 的公开能力边界：
/// - 悬浮窗位置：由用户手指拖动，系统记住上次位置；App 不能指定坐标。
/// - 悬浮窗大小：由系统控制（用户可捏合缩放）；窗口内文字大小 / 间距由本 App 设置。
@MainActor
final class PiPManager: NSObject {

    /// 当前悬浮窗是否处于激活状态
    private(set) var isActive = false {
        didSet {
            if oldValue != isActive {
                onActiveChanged?(isActive)
            }
        }
    }

    /// 状态变化回调（true = 悬浮窗已开启）
    var onActiveChanged: ((Bool) -> Void)?
    /// 错误回调
    var onError: ((String) -> Void)?

    private var controller: AVPictureInPictureController?
    private var contentViewController: AVPictureInPictureVideoCallViewController?
    private var displayView: PiPDisplayView?
    private var possibleObservation: NSKeyValueObservation?
    private var frameTask: Task<Void, Never>?
    private var settings: AppSettings?
    private var monitor: NetworkSpeedMonitor?

    /// 静音音频保活播放器：让音频会话保持「正在播放」状态，降低 App 在后台被提前挂起的概率
    private var keepAlivePlayer: AVAudioPlayer?
    private var interruptionObserver: NSObjectProtocol?
    private var mediaResetObserver: NSObjectProtocol?

    // MARK: - 开关

    func start(sourceView: UIView, settings: AppSettings, monitor: NetworkSpeedMonitor) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            onError?("当前设备不支持画中画，无法开启悬浮窗。")
            return
        }

        // 先清掉上一次的会话
        stop()

        self.settings = settings
        self.monitor = monitor

        configureAudioSession()

        let size = HUDRenderer.canvasSize

        let viewController = AVPictureInPictureVideoCallViewController()
        viewController.preferredContentSize = size
        viewController.view.frame = CGRect(origin: .zero, size: size)

        let display = PiPDisplayView(frame: CGRect(origin: .zero, size: size))
        display.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        display.backgroundColor = .black
        display.displayLayer.videoGravity = .resizeAspect
        viewController.view.addSubview(display)

        let source = AVPictureInPictureController.ContentSource(
            activeVideoCallSourceView: sourceView,
            contentViewController: viewController
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.requiresLinearPlayback = true

        self.contentViewController = viewController
        self.displayView = display
        self.controller = controller

        startFramePump()

        // isPictureInPicturePossible 刚创建时可能还是 false，等它就绪后再启动
        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.new, .initial]) { [weak self] controller, change in
            guard change.newValue == true else { return }
            Task { @MainActor [weak self] in
                guard let self, let controller = self.controller, !controller.isPictureInPictureActive else { return }
                controller.startPictureInPicture()
            }
        }
    }

    func stop() {
        frameTask?.cancel()
        frameTask = nil
        possibleObservation?.invalidate()
        possibleObservation = nil

        if let controller, controller.isPictureInPictureActive {
            controller.stopPictureInPicture()
        }
        cleanup()
    }

    private func cleanup() {
        removeAudioObservers()
        stopSilentAudioKeepAlive()
        controller?.delegate = nil
        controller = nil
        contentViewController = nil
        displayView = nil
        settings = nil
        monitor = nil
        isActive = false
        deactivateAudioSession()
    }

    // MARK: - 音频会话（画中画需要）

    private func configureAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            // mixWithOthers：不打断用户正在听的音乐
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            onError?("音频会话配置失败：\(error.localizedDescription)")
        }

        startSilentAudioKeepAlive()
        observeAudioNotifications()
    }

    private func deactivateAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// 音频会话被来电 / 其他 App 打断后恢复（否则后台保活与画中画可能一起失效）
    private func reactivateAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? session.setActive(true)
        if keepAlivePlayer?.isPlaying != true {
            startSilentAudioKeepAlive()
        }
    }

    private func observeAudioNotifications() {
        let center = NotificationCenter.default
        if interruptionObserver == nil {
            interruptionObserver = center.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard let raw, AVAudioSession.InterruptionType(rawValue: raw) == .ended else { return }
                Task { @MainActor [weak self] in
                    guard let self, self.controller != nil else { return }
                    self.reactivateAudioSession()
                }
            }
        }
        if mediaResetObserver == nil {
            mediaResetObserver = center.addObserver(
                forName: AVAudioSession.mediaServicesWereResetNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, self.controller != nil else { return }
                    self.reactivateAudioSession()
                }
            }
        }
    }

    private func removeAudioObservers() {
        let center = NotificationCenter.default
        if let interruptionObserver {
            center.removeObserver(interruptionObserver)
        }
        interruptionObserver = nil
        if let mediaResetObserver {
            center.removeObserver(mediaResetObserver)
        }
        mediaResetObserver = nil
    }

    // MARK: - 静音音频保活

    private func startSilentAudioKeepAlive() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
        guard let player = try? AVAudioPlayer(data: Self.makeSilentWAV()) else { return }
        player.numberOfLoops = -1
        // 数据本身全是 0，音量只是象征性给一点，不会发出声音
        player.volume = 0.01
        player.prepareToPlay()
        player.play()
        keepAlivePlayer = player
    }

    private func stopSilentAudioKeepAlive() {
        keepAlivePlayer?.stop()
        keepAlivePlayer = nil
    }

    /// 在内存里拼一个 1 秒 8kHz 单声道 16bit 的全零 WAV，用作后台保活音源
    private static func makeSilentWAV(seconds: Double = 1.0, sampleRate: Int = 8000) -> Data {
        let frameCount = Int(Double(sampleRate) * seconds)
        let dataSize = frameCount * 2

        var data = Data(capacity: 44 + dataSize)
        func appendASCII(_ text: String) {
            data.append(contentsOf: Array(text.utf8))
        }
        func appendUInt32(_ value: UInt32) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        func appendUInt16(_ value: UInt16) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }

        appendASCII("RIFF")
        appendUInt32(UInt32(36 + dataSize))
        appendASCII("WAVE")
        appendASCII("fmt ")
        appendUInt32(16)
        appendUInt16(1) // PCM
        appendUInt16(1) // 单声道
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * 2)) // 字节率
        appendUInt16(2) // 块对齐
        appendUInt16(16) // 位深
        appendASCII("data")
        appendUInt32(UInt32(dataSize))
        data.append(Data(count: dataSize)) // 全 0 = 静音
        return data
    }

    // MARK: - 逐帧渲染

    private func startFramePump() {
        frameTask?.cancel()
        let interval = settings?.refreshInterval ?? 0.5
        enqueueFrame()
        frameTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(interval))
                self?.enqueueFrame()
            }
        }
    }

    private func enqueueFrame() {
        guard let displayView, let settings, let monitor else { return }

        let renderer = displayView.displayLayer.sampleBufferRenderer
        if renderer.status == .failed {
            renderer.flush()
        }

        let content = HUDContent(
            download: monitor.downloadSpeed,
            upload: monitor.uploadSpeed,
            connection: monitor.connectionType
        )
        let presentationTime = CMTime(seconds: ProcessInfo.processInfo.systemUptime, preferredTimescale: 600)

        guard
            let pixelBuffer = HUDRenderer.makePixelBuffer(content: content, settings: settings),
            let sampleBuffer = HUDRenderer.makeSampleBuffer(pixelBuffer: pixelBuffer, presentationTime: presentationTime)
        else { return }

        renderer.enqueue(sampleBuffer)
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PiPManager: AVPictureInPictureControllerDelegate {

    func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        isActive = true
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        onError?("悬浮窗启动失败：\(error.localizedDescription)")
        stop()
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        // 用户点了小窗上的关闭按钮
        guard controller === pictureInPictureController else { return }
        frameTask?.cancel()
        frameTask = nil
        possibleObservation?.invalidate()
        possibleObservation = nil
        cleanup()
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(true)
    }
}

// MARK: - 画中画里的显示层

/// 承载画中画视频帧的视图：layer 直接就是 AVSampleBufferDisplayLayer
final class PiPDisplayView: UIView {
    override class var layerClass: AnyClass {
        AVSampleBufferDisplayLayer.self
    }

    var displayLayer: AVSampleBufferDisplayLayer {
        // layerClass 已指定为 AVSampleBufferDisplayLayer
        layer as! AVSampleBufferDisplayLayer
    }
}

// MARK: - 作为画中画动画起点的内联源视图

/// 用于持有源视图的引用盒子（不需要触发 SwiftUI 刷新）
final class ViewRef {
    weak var view: UIView?
}

/// 放在界面层级里的透明小视图，作为画中画的「内联源视图」。
/// 系统用它决定画中画出现/收回时的动画起点，所以必须在窗口里、可见且尺寸非零。
struct PiPSourceView: UIViewRepresentable {
    let ref: ViewRef

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        ref.view = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        ref.view = uiView
    }
}
