import Foundation
import os

/// Thirty days of one record a minute, in one small file per day (58 KB), appended every ten minutes.
final class StatsHistory {
    nonisolated static let retentionDays: UInt32 = 30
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

    /// The range ending now, averaged down to what a chart can show. The hour is an hour of use: by the clock, it would be
    /// empty every morning.
    func period(over range: StatsRange, now: Date = .now) async -> StatsPeriod {
        let end = UInt32(now.timeIntervalSince1970 / 60) + 1
        return await Self.period(folder, unwritten: unwritten, range: range, end: end)
    }

    /// The minute under way counts too.
    private var unwritten: [StatsRecord] { pending + (current.first.map { [StatsRecord.mean(current, minute: $0.minute)] } ?? []) }

    /// Shows the range, then again as it grows, until the calling view's task is cancelled.
    func follow(_ range: StatsRange, show: (StatsPeriod) -> Void) async {
        while !Task.isCancelled {
            let read = await period(over: range)
            // A month takes longer to read than an hour picked just after it.
            if Task.isCancelled { return }
            show(read)
            // One record a minute: there is nothing newer to show before the next one.
            do { try await Task.sleep(for: .seconds(60)) } catch { return }
        }
    }

    /// Every minute of the range as it was kept, for an export.
    func minutes(over range: StatsRange, now: Date = .now) async -> [StatsRecord] {
        let end = UInt32(now.timeIntervalSince1970 / 60) + 1
        let start = end - range.minutes
        return StatsRecord.buckets(await Self.read(folder, days: (start / 1440)...(end / 1440)) + unwritten, from: start, minutes: range.minutes,
                                   count: range.minutes)
    }

    @concurrent private nonisolated static func period(_ folder: URL, unwritten: [StatsRecord], range: StatsRange, end: UInt32) async -> StatsPeriod {
        let start = end - range.minutes, today = end / 1440
        guard range == .hour else {
            let uses = StatsPeriod.uses(await read(folder, days: (start / 1440)...today) + unwritten)
            return StatsPeriod(records: StatsRecord.buckets(uses.flatMap(\.self), from: start, minutes: range.minutes, count: 120))
        }
        // Back to the days before until an hour of use is found.
        var records = unwritten, uses: [[StatsRecord]] = []
        for day in ((today - retentionDays)...today).reversed() {
            records += await read(folder, days: day...day)
            uses = StatsPeriod.uses(records)
            if uses.reduce(0, { $0 + $1.count }) > range.minutes { break }
        }
        return StatsPeriod.joined(uses, minutes: range.minutes)
    }

    @concurrent private nonisolated static func read(_ folder: URL, days: ClosedRange<UInt32>) async -> [StatsRecord] {
        days.flatMap { day in (try? Data(contentsOf: file(day: day, in: folder))).map(StatsRecord.parse) ?? [] }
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
