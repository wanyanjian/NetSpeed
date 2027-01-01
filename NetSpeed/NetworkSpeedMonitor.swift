import Darwin
import Foundation
import Network
import Observation

/// 当前活跃的网络连接类型（仅用于界面展示）。
enum ConnectionType: String {
    case wifi = "Wi-Fi"
    case cellular = "蜂窝网络"
    case wired = "有线网络"
    case other = "其他网络"
    case unavailable = "无网络连接"

    var systemImage: String {
        switch self {
        case .wifi:
            return "wifi"
        case .cellular:
            return "antenna.radiowaves.left.and.right"
        case .wired:
            return "cable.connector"
        case .other:
            return "network"
        case .unavailable:
            return "wifi.slash"
        }
    }
}

/// 一次采样得到的瞬时速度（字节/秒）。
struct SpeedSample: Identifiable {
    let id = UUID()
    let date: Date
    let download: Double
    let upload: Double
}

/// 实时网速监测器。
///
/// 原理：`getifaddrs()` 能拿到每个网络接口自开机以来的累计收发字节数
/// （`if_data.ifi_ibytes` / `ifi_obytes`），每隔 0.5 秒采样一次，
/// 用「本次累计值 − 上次累计值」除以时间间隔，就得到瞬时上传 / 下载速度。
///
/// 这是 Apple DTS 文档中提到的 legacy 接口，但至今仍是公开可用的唯一整机流量来源：
/// - 计数器是 UInt32，在 4 GiB 处回绕，必须用 `&-` 求增量；
/// - 计数器在设备重启后清零；
/// - 统计的是整机所有 App 与系统后台的流量，不区分 App；
/// - App 进入后台被挂起后无法继续采样，所以只在 App 位于前台时运行。
@MainActor
@Observable
final class NetworkSpeedMonitor {

    // MARK: - 对外状态

    /// 下载速度（字节/秒）
    private(set) var downloadSpeed: Double = 0
    /// 上传速度（字节/秒）
    private(set) var uploadSpeed: Double = 0
    /// 当前连接类型
    private(set) var connectionType: ConnectionType = .unavailable
    /// 是否正在采样
    private(set) var isRunning = false
    /// 最近一段时间的速度历史，用于绘制趋势图
    private(set) var history: [SpeedSample] = []

    // MARK: - 配置

    /// 采样间隔
    let sampleInterval: Duration = .milliseconds(500)
    /// 趋势图保留的采样点数量（60 × 0.5s = 30s）
    private let historyLimit = 60

    // MARK: - 内部状态

    private struct InterfaceCounters {
        var received: [String: UInt32] = [:]
        var sent: [String: UInt32] = [:]
    }

    private var samplingTask: Task<Void, Never>?
    private var previousCounters: InterfaceCounters?
    private var previousTimestamp: TimeInterval?

    private let pathMonitor = NWPathMonitor()
    private let pathQueue = DispatchQueue(label: "com.example.netspeed.path-monitor")
    private var didStartPathMonitor = false

    // MARK: - 控制

    /// 开始采样；重复调用无副作用。
    func start() {
        guard samplingTask == nil else { return }

        startPathMonitorIfNeeded()

        isRunning = true
        previousCounters = nil
        previousTimestamp = nil

        let interval = sampleInterval
        samplingTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: interval)
            }
        }
    }

    /// 停止采样并清零当前速度；历史曲线保留。
    func stop() {
        samplingTask?.cancel()
        samplingTask = nil
        isRunning = false
        downloadSpeed = 0
        uploadSpeed = 0
        previousCounters = nil
        previousTimestamp = nil
    }

    // MARK: - 采样

    private func sample() {
        let now = ProcessInfo.processInfo.systemUptime
        let counters = Self.readInterfaceCounters()

        defer {
            previousCounters = counters
            previousTimestamp = now
        }

        guard let previousCounters, let previousTimestamp else { return }
        let elapsed = now - previousTimestamp
        guard elapsed > 0 else { return }

        var receivedDelta: UInt64 = 0
        var sentDelta: UInt64 = 0

        // 按接口名分别求增量：
        // - 新出现的接口（例如 Wi-Fi 切到蜂窝）本次记为 0，避免把历史累计值当成瞬时流量；
        // - 消失的接口直接忽略；
        // - 计数器为 UInt32，在 4 GiB 处回绕，用 &- 得到正确的增量。
        for (name, current) in counters.received {
            if let previous = previousCounters.received[name] {
                receivedDelta += UInt64(current &- previous)
            }
        }
        for (name, current) in counters.sent {
            if let previous = previousCounters.sent[name] {
                sentDelta += UInt64(current &- previous)
            }
        }

        let download = Double(receivedDelta) / elapsed
        let upload = Double(sentDelta) / elapsed

        downloadSpeed = download
        uploadSpeed = upload

        history.append(SpeedSample(date: Date(), download: download, upload: upload))
        if history.count > historyLimit {
            history.removeFirst(history.count - historyLimit)
        }
    }

    /// 读取各网络接口自开机以来的累计收发字节数。
    /// 只统计 en*（Wi-Fi / 有线）和 pdp_ip*（蜂窝）这类真实出口，
    /// 排除 utun*（VPN）、awdl*、llw*、bridge*、ap* 等虚拟接口，避免重复统计。
    private static func readInterfaceCounters() -> InterfaceCounters {
        var counters = InterfaceCounters()

        var addressList: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addressList) == 0, let first = addressList else {
            return counters
        }
        defer { freeifaddrs(addressList) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let interface = cursor {
            defer { cursor = interface.pointee.ifa_next }

            let flags = Int32(interface.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            guard
                let address = interface.pointee.ifa_addr,
                address.pointee.sa_family == UInt8(AF_LINK),
                let namePointer = interface.pointee.ifa_name,
                let dataPointer = interface.pointee.ifa_data
            else { continue }

            let name = String(cString: namePointer)
            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }

            let data = dataPointer.assumingMemoryBound(to: if_data.self).pointee
            counters.received[name] = data.ifi_ibytes
            counters.sent[name] = data.ifi_obytes
        }

        return counters
    }

    // MARK: - 连接类型

    private func startPathMonitorIfNeeded() {
        guard !didStartPathMonitor else { return }
        didStartPathMonitor = true

        pathMonitor.pathUpdateHandler = { [weak self] path in
            let type: ConnectionType
            if path.status != .satisfied {
                type = .unavailable
            } else if path.usesInterfaceType(.wifi) {
                type = .wifi
            } else if path.usesInterfaceType(.cellular) {
                type = .cellular
            } else if path.usesInterfaceType(.wiredEthernet) {
                type = .wired
            } else {
                type = .other
            }

            Task { @MainActor [weak self] in
                self?.connectionType = type
            }
        }
        pathMonitor.start(queue: pathQueue)
    }
}
