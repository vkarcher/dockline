import Foundation
import os

/// Thirty days of one record a minute, in one small file per day (58 KB), appended every ten minutes.
final class StatsHistory {
    static let retentionDays: UInt32 = 30
    private static let batch = 10
    private static let logger = Logger(subsystem: HostApp.identifier, category: "StatsHistory")

    private let folder: URL
    /// The samples of the minute under way.
    private var current: [StatsRecord] = []
    /// Finished minutes not written yet.
    private var pending: [StatsRecord] = []

    init(folder: URL) { self.folder = folder }

    func add(_ record: StatsRecord) {
        if let minute = current.first?.minute, minute != record.minute { closeMinute() }
        current.append(record)
        if pending.count >= Self.batch { flush() }
    }

    /// Also called before sleep and when the app quits, so at most the last minutes of a crash are lost.
    func flush() {
        closeMinute()
        guard !pending.isEmpty else { return }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for (day, records) in Dictionary(grouping: pending, by: { $0.minute / 1440 }) {
                try append(records.reduce(into: Data()) { $0.append($1.data) }, to: Self.file(day: day, in: folder))
            }
            pending = []
            removeOldDays()
        } catch {
            Self.logger.error("history not written: \(error.localizedDescription)")
            // Kept for the next batch, within a day.
            pending = pending.suffix(1440)
        }
    }

    /// The records of the range ending now, averaged down to what a chart can show.
    func records(over range: StatsRange, now: Date = .now) async -> [StatsRecord] {
        let end = UInt32(now.timeIntervalSince1970 / 60) + 1
        let unwritten = pending + (current.first.map { [StatsRecord.mean(current, minute: $0.minute)] } ?? [])
        return await Self.read(folder, unwritten: unwritten, from: end - range.minutes, minutes: range.minutes)
    }

    /// Every minute of the range as it was kept, for an export.
    func minutes(over range: StatsRange, now: Date = .now) async -> [StatsRecord] {
        let end = UInt32(now.timeIntervalSince1970 / 60) + 1
        return await Self.read(folder, unwritten: pending, from: end - range.minutes, minutes: range.minutes, count: nil)
    }

    /// `count` averages the minutes down to that many records; nil keeps them all.
    @concurrent private nonisolated static func read(_ folder: URL, unwritten: [StatsRecord], from start: UInt32, minutes: UInt32,
                                                     count: UInt32? = 120) async -> [StatsRecord] {
        var records: [StatsRecord] = []
        for day in (start / 1440)...((start + minutes) / 1440) {
            if let data = try? Data(contentsOf: file(day: day, in: folder)) { records += StatsRecord.parse(data) }
        }
        return StatsRecord.buckets(records + unwritten, from: start, minutes: minutes, count: count ?? minutes)
    }

    private func closeMinute() {
        guard let minute = current.first?.minute else { return }
        pending.append(.mean(current, minute: minute))
        current = []
    }

    private func append(_ data: Data, to file: URL) throws {
        guard FileManager.default.fileExists(atPath: file.path) else {
            try data.write(to: file)
            return
        }
        let handle = try FileHandle(forWritingTo: file)
        defer { try? handle.close() }
        // Whole records only: a write cut short would shift every record after it.
        let end = try handle.seekToEnd()
        try handle.seek(toOffset: end - end % UInt64(StatsRecord.byteCount))
        try handle.write(contentsOf: data)
    }

    private func removeOldDays() {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let oldest = UInt32(Date.now.timeIntervalSince1970 / 86400) - Self.retentionDays
        for file in files where file.pathExtension == Self.format {
            if let day = UInt32(file.deletingPathExtension().lastPathComponent), day < oldest {
                try? FileManager.default.removeItem(at: file)
            }
        }
    }

    /// Changes with the size of a record: a file of another size would read as noise.
    private nonisolated static let format = "stats2"

    /// Named by days since 1970, so no time zone change can split or merge two days.
    private nonisolated static func file(day: UInt32, in folder: URL) -> URL { folder.appending(path: "\(day).\(format)") }
}
