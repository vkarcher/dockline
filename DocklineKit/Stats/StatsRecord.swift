import Foundation

/// One minute of the Mac, averaged. The history file is a plain sequence of these.
nonisolated struct StatsRecord: Equatable {
    /// Minutes since 1970.
    var minute: UInt32
    var values: [Float]

    enum Field: Int, CaseIterable {
        case cpu, memory, pressure, disk, read, write, down, up, gpu
    }

    static let byteCount = 4 + Field.allCases.count * 4

    /// Nil where the figure could not be read during that minute.
    subscript(field: Field) -> Double? {
        let value = values[field.rawValue]
        return value.isFinite ? Double(value) : nil
    }

    var data: Data {
        var data = Data(capacity: Self.byteCount)
        for word in [minute] + values.map(\.bitPattern) { withUnsafeBytes(of: word.littleEndian) { data.append(contentsOf: $0) } }
        return data
    }

    /// Reads whole records only: a write cut short leaves an incomplete last one.
    static func parse(_ data: Data) -> [StatsRecord] {
        data.withUnsafeBytes { bytes in
            stride(from: 0, through: bytes.count - byteCount, by: byteCount).map { start in
                let words = (0...Field.allCases.count).map {
                    UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: start + $0 * 4, as: UInt32.self))
                }
                return StatsRecord(minute: words[0], values: words.dropFirst().map(Float.init(bitPattern:)))
            }
        }
    }

    /// The mean of each field over the records that have it.
    static func mean(_ records: some Collection<StatsRecord>, minute: UInt32) -> StatsRecord {
        StatsRecord(minute: minute, values: Field.allCases.map { field in
            let values = records.compactMap { $0[field] }
            return values.isEmpty ? .nan : Float(values.reduce(0, +) / Double(values.count))
        })
    }

    /// At most `count` averaged records over the range, oldest first; a period without a record leaves a hole.
    static func buckets(_ records: [StatsRecord], from start: UInt32, minutes: UInt32, count: UInt32) -> [StatsRecord] {
        let width = max(1, minutes / count)
        return Dictionary(grouping: records.filter { $0.minute >= start && $0.minute < start + minutes }) { ($0.minute - start) / width }
            .sorted { $0.key < $1.key }
            .map { mean($0.value, minute: start + $0.key * width) }
    }
}

extension StatsRecord {
    init(_ sample: MonitorSample) {
        let values: [Double?] = [sample.cpu, sample.memoryUsed, sample.memoryPressure, sample.diskUsed,
                                 sample.diskActivity?.read, sample.diskActivity?.write, sample.network?.down, sample.network?.up, sample.gpu]
        self.init(minute: UInt32(sample.date.timeIntervalSince1970 / 60), values: values.map { $0.map(Float.init) ?? .nan })
    }
}

nonisolated extension StatsRecord {
    /// One line a minute, shares from 0 to 1 and rates in bytes per second; a figure that was not read leaves its column empty.
    static func csv(_ records: [StatsRecord]) -> String {
        let header = (["date"] + Field.allCases.map { "\($0)" }).joined(separator: ",")
        let lines = records.map { record in
            let date = Date(timeIntervalSince1970: Double(record.minute) * 60).formatted(.iso8601)
            return ([date] + Field.allCases.map { field in record[field].map { String(format: field.isShare ? "%.3f" : "%.0f", $0) } ?? "" }).joined(separator: ",")
        }
        return ([header] + lines).joined(separator: "\n") + "\n"
    }
}

nonisolated enum StatsRange: String, CaseIterable, Identifiable {
    case hour, day, week, month

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .hour: "1 h"
        case .day: "24 h"
        case .week: "7 j"
        case .month: "30 j"
        }
    }

    var minutes: UInt32 {
        switch self {
        case .hour: 60
        case .day: 1440
        case .week: 7 * 1440
        case .month: 30 * 1440
        }
    }
}
