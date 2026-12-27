import Foundation
import UserNotifications

/// How the owner wants his devices: their order, their names, those he hides, the one that comes first when compact.
public nonisolated struct BatteryPreferences: Codable, Equatable, Sendable {
    public struct Device: Codable, Hashable, Identifiable, Sendable {
        public let id: String
        /// As the device calls itself, for the list in Settings while it is away.
        var original: String
        var name = ""
        public internal(set) var isHidden = false
        /// Minutes between two readings; nil for the usual pace of its kind.
        var refreshMinutes: Int?

        static let paces = [1, 5, 15, 30, 60]
        /// macOS tells every change of this Mac's own battery.
        var isLive: Bool { id == "mac" }
        /// An iPhone, an iPad or a Watch, read one by one; Bluetooth accessories come in one report.
        var isMobile: Bool { id.wholeMatch(of: /[0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40}/) != nil }
        var pace: Int {
            get { refreshMinutes ?? (isMobile ? 5 : 15) }
            set { refreshMinutes = newValue }
        }

        public var title: String { name.isEmpty ? original : name }
    }

    public internal(set) var devices: [Device] = []
    var pinned: String?
    var warnsWhenLow = false
    var warnsWhenFull = false
    /// Percent.
    var lowLevel = 20

    /// The devices to show, in the chosen order and under their chosen names; new ones come last.
    func arranged(_ batteries: [DeviceBattery], withHidden: Bool = false) -> [DeviceBattery] {
        let ranks = Dictionary(devices.enumerated().map { ($0.element.id, $0.offset) }) { first, _ in first }
        return batteries.enumerated().filter { battery in withHidden || !(ranks[battery.element.id].map { devices[$0].isHidden } ?? false) }
            .sorted { (ranks[$0.element.id] ?? .max, $0.offset) < (ranks[$1.element.id] ?? .max, $1.offset) }
            .map { _, battery in
                var battery = battery
                if let rank = ranks[battery.id] { battery.name = devices[rank].title }
                return battery
            }
    }

    /// The list completed with devices never seen before, nil when there is none.
    func completed(with batteries: [DeviceBattery]) -> BatteryPreferences? {
        let known = Set(devices.map(\.id)), new = batteries.filter { !known.contains($0.id) }
        guard !new.isEmpty else { return nil }
        var completed = self
        completed.devices += new.map { Device(id: $0.id, original: $0.name) }
        return completed
    }
}

/// Says once that a device runs low or is full, until it leaves that state clearly.
nonisolated struct BatteryAlertTracker {
    enum Alert: Equatable { case low(Int), full }

    private var told: Set<String> = []
    private var levels: [String: Int] = [:]

    mutating func evaluate(_ device: DeviceBattery, _ preferences: BatteryPreferences) -> Alert? {
        let low = "low.\(device.id)", full = "full.\(device.id)"
        // Bluetooth devices never say they are charging: a level that rises says it for them.
        let isCharging = device.isCharging || levels[device.id].map { $0 < device.lowest } ?? false
        levels[device.id] = device.lowest
        if isCharging || device.lowest > preferences.lowLevel + 5 { told.remove(low) }
        if device.lowest < 95 { told.remove(full) }
        if preferences.warnsWhenLow, !isCharging, device.lowest <= preferences.lowLevel, told.insert(low).inserted { return .low(device.lowest) }
        if preferences.warnsWhenFull, isCharging, device.lowest == 100, told.insert(full).inserted { return .full }
        return nil
    }

    static func notify(_ alert: Alert, _ device: DeviceBattery) {
        let content = UNMutableNotificationContent()
        content.title = device.name
        content.body = switch alert {
        case .low(let level): String(localized: "Plus que \(level)\u{A0}% de batterie.")
        case .full: String(localized: "Batterie pleine.")
        }
        UNUserNotificationCenter.current().add(.init(identifier: "battery.\(device.id)", content: content, trigger: nil))
    }
}
