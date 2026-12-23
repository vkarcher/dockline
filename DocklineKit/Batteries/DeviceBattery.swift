import BatterySources
import Foundation

/// One device and its charge; AirPods carry one level per part.
public nonisolated struct DeviceBattery: Identifiable, Equatable, Sendable {
    enum Part: String, CaseIterable { case main, left, right, chargingCase }

    struct Level: Equatable, Identifiable {
        let part: Part
        /// Percent.
        let value: Int
        var id: Part { part }
    }

    public let id: String
    public internal(set) var name: String
    public let symbol: String
    let levels: [Level]
    public internal(set) var isCharging = false
    /// A phone or earbuds keep their last level once out of reach. Nil for this Mac.
    var readAt: Date?

    /// The figure worth watching: the case of AirPods in use does not matter.
    public var lowest: Int {
        let worn = levels.filter { $0.part != .chargingCase }
        return (worn.isEmpty ? levels : worn).map(\.value).min() ?? 0
    }

    /// One line per device, where OmniVolt's sources report the two earbuds and their case apart.
    static func grouped(_ readings: [Device]) -> [DeviceBattery] {
        var order: [String] = [], groups: [String: [Device]] = [:]
        for reading in readings {
            var id = Part(reading.kind) == .main ? reading.id : reading.id.replacing(/-(left|right|case)$/, with: "")
            // Bluetooth addresses are kept with colons in the owner's preferences.
            if id.wholeMatch(of: /([0-9A-F]{2}-){5}[0-9A-F]{2}/) != nil { id = id.replacing("-", with: ":") }
            if groups[id] == nil { order.append(id) }
            groups[id, default: []].append(reading)
        }
        return order.compactMap { id in
            guard let parts = groups[id], let first = parts.first else { return nil }
            var levels: [Level] = []
            for part in parts where !levels.contains(where: { $0.part == Part(part.kind) }) { levels.append(Level(part: Part(part.kind), value: part.level)) }
            // Bluetooth names keep trailing or no-break spaces typed once by their owner.
            let name = first.name.replacing("\u{A0}", with: " ").trimmingCharacters(in: .whitespaces)
            return DeviceBattery(id: id, name: name, symbol: symbol(name: name, kind: first.kind), levels: levels,
                                 isCharging: parts.contains(where: \.isOnPower), readAt: first.updatedAt)
        }
    }

    private static func symbol(name: String, kind: Device.Kind) -> String {
        let name = name.lowercased()
        return switch kind {
        case .headphones, .leftEarbud, .rightEarbud, .chargingCase:
            if name.contains("airpods max") { "airpods.max" }
            else if name.contains("airpods pro") { "airpods.pro" }
            else if name.contains("airpods") { "airpods" }
            else if name.contains("beats") { "beats.headphones" }
            else { "headphones" }
        default: kind.symbol
        }
    }
}

private extension DeviceBattery.Part {
    nonisolated init(_ kind: Device.Kind) {
        self = switch kind {
        case .leftEarbud: .left
        case .rightEarbud: .right
        case .chargingCase: .chargingCase
        default: .main
        }
    }
}

extension DeviceBattery.Part {
    var title: LocalizedStringResource {
        switch self {
        case .main: "Charge"
        case .left: "Gauche"
        case .right: "Droit"
        case .chargingCase: "Boîtier"
        }
    }
}
