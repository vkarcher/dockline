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

/// What a history chart draws, asleep or switched off moments taken out.
nonisolated struct StatsPeriod: Equatable {
    var records: [StatsRecord] = []
    /// The sleeps cut out, oldest first.
    var sleeps: [Sleep] = []

    struct Sleep: Equatable {
        /// The first minute drawn after it.
        let minute: UInt32
        /// How far the minutes drawn before it, up to the previous sleep, were moved.
        let shift: UInt32
    }

    /// When a minute of the chart really was.
    func date(of minute: UInt32) -> Date {
        let shift = sleeps.first { minute < $0.minute }?.shift ?? 0
        return Date(timeIntervalSince1970: Double(minute - shift) * 60)
    }

    /// Minutes missing in a row before the Mac counts as asleep.
    static let shortestSleep: UInt32 = 3
    /// A sleeping Mac wakes about every hour for its own upkeep, for less than this.
    private static let shortestUse = 5

    /// The stretches of use, oldest first. The last one counts however short: it may have just begun.
    static func uses(_ records: [StatsRecord]) -> [[StatsRecord]] {
        let stretches = records.sorted { $0.minute < $1.minute }.reduce(into: [[StatsRecord]]()) { stretches, record in
            if let last = stretches.last?.last, record.minute - last.minute <= shortestSleep {
                stretches[stretches.count - 1].append(record)
            } else {
                stretches.append([record])
            }
        }
        return stretches.enumerated().filter { $0.offset == stretches.count - 1 || $0.element.count >= shortestUse }.map(\.element)
    }

    /// The last minutes of use, side by side: earlier stretches move up to the next one.
    static func joined(_ uses: [[StatsRecord]], minutes: UInt32) -> StatsPeriod {
        guard let end = uses.last?.last?.minute, end >= minutes else { return StatsPeriod() }
        let start = end - minutes + 1
        var period = StatsPeriod(), next = end + 1
        for use in uses.reversed() {
            guard next > start, let first = use.first, let last = use.last else { break }
            let shift = next - 1 - last.minute
            if shift > 0 { period.sleeps.insert(Sleep(minute: next, shift: shift), at: 0) }
            period.records += use.map { StatsRecord(minute: $0.minute + shift, values: $0.values) }
            next = first.minute + shift
        }
        period.records = StatsRecord.buckets(period.records, from: start, minutes: minutes, count: minutes)
        return period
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
