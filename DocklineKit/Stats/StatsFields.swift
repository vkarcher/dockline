import SwiftUI

/// How each figure reads and looks in the stats widget.
extension StatsRecord.Field {
    /// From 0 to 1, against a rate in bytes per second.
    nonisolated var isShare: Bool { [.cpu, .memory, .pressure, .disk, .gpu].contains(self) }

    var title: LocalizedStringResource {
        switch self {
        case .cpu: "Processeur"
        case .memory: "Mémoire"
        case .pressure: "Pression"
        case .disk: "Disque"
        case .read: "Lecture"
        case .write: "Écriture"
        case .down: "Réception"
        case .up: "Envoi"
        case .gpu: "Graphismes"
        }
    }

    /// Fits a small cell.
    var shortTitle: LocalizedStringResource {
        switch self {
        case .cpu: "CPU"
        case .memory: "RAM"
        case .disk: "SSD"
        case .gpu: "GPU"
        case .read: "SSD↓"
        case .write: "SSD↑"
        case .down: "RÉS↓"
        case .up: "RÉS↑"
        case .pressure: title
        }
    }

    var symbol: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .pressure, .gpu: "gauge.with.dots.needle.50percent"
        case .disk: "internaldrive"
        case .read: "tray.and.arrow.down"
        case .write: "tray.and.arrow.up"
        case .down: "arrow.down.circle"
        case .up: "arrow.up.circle"
        }
    }

    /// From a low figure to a high one.
    var colors: [Color] {
        let hexadecimal: [UInt32] = switch self {
        case .cpu: [0x4C7FF3, 0x68A7E2, 0x70C7C3, 0x78CC90]
        case .memory: [0xF2CB65, 0xF0A14F, 0xE67A43, 0xDC5C41]
        case .disk: [0x8D5CC7, 0xC54FA5, 0xD94C5D]
        case .gpu: [0x5DB5B5, 0x71D0A6, 0xA3E690]
        case .read: [0x2F4FAA, 0x447CD1, 0x6DB6E3]
        case .write: [0x8445A4, 0xD0558A, 0xED8464, 0xEFB167]
        case .down: [0xCEC79D, 0x83B6E1, 0x4675DD]
        case .up: [0x7BC673, 0xDCD462, 0xF19F54, 0xD85251, 0x9C5ABC]
        case .pressure: [0x30D158, 0xFFD60A, 0xFF453A]
        }
        return hexadecimal.map { Color(red: Double($0 >> 16) / 255, green: Double($0 >> 8 & 255) / 255, blue: Double($0 & 255) / 255) }
    }

    /// One colour for it where there is no curve: the one its curve mostly has.
    var tint: Color { colors[1] }

    /// The figure and its unit, apart so the unit can be smaller.
    func figure(_ value: Double) -> (number: String, unit: String) {
        let text = isShare ? MetricFormat.percent(value) : MetricFormat.rate(value)
        let parts = text.split(separator: MetricFormat.space, maxSplits: 1)
        return (parts.first.map(String.init) ?? text, parts.count > 1 ? String(parts[1]) : "")
    }

    func text(_ value: Double) -> String { isShare ? MetricFormat.percent(value) : MetricFormat.rate(value) }

    /// The bottom and top of its graph. A share zooms on its own moves, never below ten points, so noise stays flat.
    func scale(_ values: [Double]) -> (low: Double, high: Double) {
        let low = values.min() ?? 0, high = values.max() ?? 1
        guard isShare else { return (0, max(high * 1.1, 10_000)) }
        let middle = (low + high) / 2, half = max((high - low) * 0.65, 0.05)
        return (max(0, min(middle - half, 1 - 2 * half)), min(1, max(middle + half, 2 * half)))
    }

    /// The figures the widget can graph.
    static let graphable: [StatsRecord.Field] = [.cpu, .memory, .pressure, .disk, .gpu, .read, .write, .down, .up]
}

extension MonitorSample {
    func value(of field: StatsRecord.Field) -> Double? { StatsRecord(self)[field] }

    /// The figure as the widget says it: memory and disk in Go in use, the rest as a share or a rate.
    func figure(of field: StatsRecord.Field) -> (number: String, unit: String)? {
        switch field {
        // In binary units, as the installed size; the disk as the Finder counts it.
        case .memory: memory.map { (MetricFormat.gibibytes($0.used), "Go") }
        case .disk: disk.map { disk in
            let used = disk.total - disk.free
            return used >= 1e12 ? (MetricFormat.number(used / 1e12, decimals: 2), "To") : (MetricFormat.number(used / 1e9, decimals: 1), "Go")
        }
        default: value(of: field).map(field.figure)
        }
    }

    /// « 22,4Go », « 36 % ».
    func text(of field: StatsRecord.Field) -> String {
        figure(of: field).map { "\($0.number)\([.memory, .disk].contains(field) ? "" : MetricFormat.space)\($0.unit)" } ?? MetricFormat.pending
    }
}

extension GradientGraph {
    /// The history, placed by time: a night asleep leaves a hole rather than a slope.
    /// `fields` are those drawn together: rates share one scale, so their heights compare.
    init(_ field: StatsRecord.Field, among fields: [StatsRecord.Field], records: [StatsRecord], range: StatsRange, glows: Bool,
         scale fixed: LiveGraphScale? = nil, lineWidth: CGFloat = 1.5) {
        let compared = field.isShare ? [field] : fields
        let scale: (low: Double, high: Double) = fixed.map { ($0.low, $0.high) } ?? field.scale(records.flatMap { record in compared.compactMap { record[$0] } })
        let end = records.last?.minute ?? 0, bucket = max(range.minutes / 120, 1)
        var points: [Point] = [], previous: UInt32?
        for record in records {
            let x = 1 - Double(end - record.minute) / Double(range.minutes)
            if let previous, record.minute - previous > bucket * 3 { points.append(Point(x: x, y: nil)) }
            points.append(Point(x: x, y: record[field].map { ($0 - scale.low) / (scale.high - scale.low) }))
            previous = record.minute
        }
        self.init(points: points, colors: field.colors, lineWidth: lineWidth, glows: glows)
    }
}
