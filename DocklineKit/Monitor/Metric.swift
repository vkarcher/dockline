import Foundation

public enum Metric: String, CaseIterable, Identifiable {
    case cpu, memory, disk, network, battery

    public var id: Self { self }

    public var title: LocalizedStringResource {
        switch self {
        case .cpu: "Processeur"
        case .memory: "Mémoire"
        case .disk: "Disque"
        case .network: "Réseau"
        case .battery: "Batterie"
        }
    }

    public var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .disk: "internaldrive"
        case .network: "network"
        case .battery: "battery.100percent"
        }
    }

    var pinnedKey: String { "monitor.pinned.\(rawValue)" }
}

/// Every figure at one instant; a rate still measuring, or a figure that cannot be read, is nil.
public struct MonitorSample {
    public let date: Date
    public let cpu: Double?
    public let memory: (used: Double, total: Double)?
    public let network: (down: Double, up: Double)?
    public let disk: (free: Double, total: Double)?
    public let battery: SystemSampler.Battery?
    /// Share of memory macOS cannot give out without compressing or swapping, from 0 to 1.
    public var memoryPressure: Double?
    /// Bytes per second read from and written to the disks.
    public var diskActivity: (read: Double, write: Double)?
    /// From 0 to 1.
    public var gpu: Double?
    /// What the drawer of the stats widget adds to the figures above.
    public var cpuSplit: (user: Double, system: Double)?
    public var cachedMemory: Double?
    public var diskOperations: (read: Double, write: Double)?
    /// How busy each core is, from 0 to 1; only while a detailed view asks.
    public internal(set) var cores: [Double]?
}

extension MonitorSample {
    /// The short figure of one metric, as the menu and the live strip show it.
    public func figure(for metric: Metric) -> String {
        let text: String? = switch metric {
        case .cpu: cpu.map(MetricFormat.percent)
        case .memory: memory.map { "\(MetricFormat.gibibytes($0.used))\(MetricFormat.space)Go" }
        case .disk: disk.map { MetricFormat.bytes($0.free) }
        case .network: network.map { "↓ \(MetricFormat.rate($0.down))" }
        case .battery: battery.map { MetricFormat.percent(Double($0.level) / 100) }
        }
        return text ?? MetricFormat.pending
    }

    /// The menu bar's text: as the strip, except that the network shows both directions there.
    public func menuBarFigure(for metric: Metric) -> String {
        guard metric == .network else { return figure(for: metric) }
        return network.map { "↓ \(MetricFormat.rate($0.down)) ↑ \(MetricFormat.rate($0.up))" } ?? MetricFormat.pending
    }

    /// The battery's symbol follows its level and charge; the other metrics keep their own.
    public func symbol(for metric: Metric) -> String {
        guard metric == .battery, let battery else { return metric.symbol }
        return MetricFormat.symbol(for: battery)
    }

    public var memoryUsed: Double? { memory.map { $0.used / $0.total } }

    /// Share of the disk in use, from 0 to 1.
    public var diskUsed: Double? { disk.map { 1 - $0.free / $0.total } }
}

extension SystemSampler {
    /// Reads only the metrics asked for; the others stay nil, so a Mac without a battery never queries one.
    /// Only the Dock widgets and the activity window show the graphics processor and the disk's activity.
    mutating func sample(_ metrics: Set<Metric>, forWidgets: Bool = false, withCores: Bool = false) -> MonitorSample {
        var sample = MonitorSample(date: .now,
                                   cpu: metrics.contains(.cpu) ? cpu() : nil,
                                   memory: metrics.contains(.memory) ? memory() : nil,
                                   network: metrics.contains(.network) ? network() : nil,
                                   disk: metrics.contains(.disk) ? disk() : nil,
                                   battery: metrics.contains(.battery) ? Self.battery() : nil,
                                   memoryPressure: metrics.contains(.memory) ? Self.memoryPressure() : nil,
                                   diskActivity: forWidgets ? diskActivity() : nil, gpu: forWidgets ? Self.gpu() : nil)
        sample.cpuSplit = cpuSplit
        sample.cachedMemory = cachedMemory
        sample.diskOperations = diskOperations
        sample.cores = withCores ? cores() : nil
        return sample
    }
}

public enum MetricFormat {
    public nonisolated static let locale = Locale(identifier: "fr_FR")
    public static let space = "\u{00A0}"
    public static let pending = "…"

    static func watts(_ value: Double) -> String { "\(number(value, decimals: value < 20 ? 1 : 0))\(space)W" }
    public static func percent(_ fraction: Double) -> String { "\(Int((fraction * 100).rounded()))\(space)%" }

    public static func number(_ value: Double, decimals: Int) -> String {
        value.formatted(.number.precision(.fractionLength(0...decimals)).locale(locale))
    }

    /// Decimal units, as the Finder counts; one decimal below 10.
    public static func bytes(_ value: Double) -> String {
        let units = ["o", "ko", "Mo", "Go", "To"]
        var value = value, unit = 0
        while value >= 999.5, unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        return "\(number(value, decimals: value < 10 ? 1 : 0))\(space)\(units[unit])"
    }

    public static func rate(_ bytesPerSecond: Double) -> String { "\(bytes(bytesPerSecond))/s" }

    public static func operations(_ perSecond: Double?) -> String { "\(perSecond.map { number($0, decimals: 0) } ?? pending) IOPS" }

    /// Memory is installed in binary sizes: 48 Go of RAM is 48 × 2^30 bytes, as Activity Monitor shows it.
    public static func gibibytes(_ value: Double) -> String { number(value / 1_073_741_824, decimals: 1) }

    public static func symbol(for battery: SystemSampler.Battery) -> String {
        if battery.isCharging { return "battery.100percent.bolt" }
        return "battery.\(min(battery.level + 12, 100) / 25 * 25)percent"
    }

    /// « il y a 2 h », « il y a 3 min ».
    public static func age(of date: Date) -> String {
        date.formatted(.relative(presentation: .named, unitsStyle: .abbreviated).locale(locale))
    }
}
