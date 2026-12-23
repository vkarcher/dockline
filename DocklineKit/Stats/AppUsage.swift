import Darwin
import Foundation

/// One process at one instant, as `ps` reports it.
nonisolated struct ProcessReading: Equatable, Sendable {
    let pid: pid_t
    /// Processor seconds since it started.
    let time: Double
    /// Bytes.
    var memory: Double
    /// The name a process gives itself, often without its folder.
    let path: String
    /// Where its program really is; empty when macOS hides it.
    var executable = ""

    /// Reads `ps -axo pid=,time=,rss=,comm=`: three columns, then a path that may hold spaces.
    static func parse(_ data: Data) -> [ProcessReading] {
        String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            let columns = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard columns.count == 4, let pid = pid_t(columns[0]), let kilobytes = Double(columns[2]) else { return nil }
            // « 388:26.79 », minutes and seconds; hours come first if macOS ever adds them.
            let parts = columns[1].split(separator: ":").map { Double($0) }
            // « <defunct> » and « (sleep) » have ended already.
            guard !parts.contains(nil), !columns[3].hasPrefix("<"), !columns[3].hasPrefix("(") else { return nil }
            let seconds = parts.reduce(0) { $0 * 60 + ($1 ?? 0) }
            return ProcessReading(pid: pid, time: seconds, memory: kilobytes * 1024, path: columns[3].trimmingCharacters(in: .whitespaces))
        }
    }
}

/// An app with its helpers, or a process that belongs to none.
nonisolated struct AppUsage: Identifiable, Equatable, Sendable {
    /// The app's or the executable's path.
    let id: String
    let name: String
    /// Share of the whole processor, so the rows add up to the page's own figure; nil until a second reading.
    var cpu: Double?
    var memory: Double
    /// Each one's own program.
    var processes: [pid_t: String] = [:]

    /// Groups two readings by owner. A process born in between has no rate yet: it counts for its memory only.
    static func usages(from old: [ProcessReading], to new: [ProcessReading], elapsed: Double, cores: Int,
                       owner: (ProcessReading) -> String) -> [AppUsage] {
        let before = Dictionary(old.map { ($0.pid, $0) }) { first, _ in first }
        var usages: [String: AppUsage] = [:]
        for process in new {
            let id = owner(process)
            // A pid can be given again to another program between two readings.
            let previous = before[process.pid].flatMap { $0.path == process.path && $0.time <= process.time ? $0 : nil }
            let cpu = previous.map { elapsed > 0 ? ($0.time.distance(to: process.time)) / elapsed / Double(max(cores, 1)) : 0 }
            var usage = usages[id] ?? AppUsage(id: id, name: name(id), cpu: nil, memory: 0)
            if let cpu { usage.cpu = min((usage.cpu ?? 0) + cpu, 1) }
            usage.memory += process.memory
            usage.processes[process.pid] = process.executable
            usages[id] = usage
        }
        return Array(usages.values)
    }

    /// The Mac's own services come back at once, or take the session with them; a terminal's shell ignores the request.
    var canQuit: Bool {
        let system = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
        // Safari's pages run in services of the system: an app answers for its helpers.
        let programs = isApp ? [id] : Array(processes.values)
        let isSystem = programs.contains { program in
            program.isEmpty || system.contains { program.hasPrefix($0) } && !program.contains("/System/Applications/")
        }
        return !isSystem && !id.hasPrefix("-") && processes[getpid()] == nil && !processes.isEmpty
            && processes.keys.allSatisfy { kill($0, 0) == 0 || errno == ESRCH }
    }

    var isApp: Bool { id.hasSuffix(".app") }

    static func name(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? path
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }
}

/// Reads every process of the Mac. Costs about 50 ms of processor time, so only an open list may ask.
nonisolated enum ProcessTable {
    @concurrent static func read() async -> [ProcessReading] {
        // `ps` may read the processes of the system, which an app cannot. The C locale fixes its decimal point.
        guard let output = await ProcessOutput.read("/bin/ps", ["-axo", "pid=,time=,rss=,comm="], environment: ["LC_ALL": "C"]) else { return [] }
        return ProcessReading.parse(output).map { process in
            var process = process
            process.executable = ProcessOwner.executable(of: process.pid)
            if let footprint = footprint(process.pid) { process.memory = footprint }
            return process
        }
    }

    @concurrent static func usages(from old: [ProcessReading], to new: [ProcessReading], elapsed: Double) async -> [AppUsage] {
        let paths = Dictionary(new.map { ($0.pid, $0.path) }) { first, _ in first }
        return AppUsage.usages(from: old, to: new, elapsed: elapsed, cores: ProcessInfo.processInfo.activeProcessorCount) { process in
            if let app = ProcessOwner.bundlePath(of: process.path) { return app }
            // Safari's pages run in services of the system. A command typed in a terminal stays itself.
            if process.path.contains(".xpc/"), let owner = ProcessOwner.responsible(for: process.pid), let path = paths[owner],
               let app = ProcessOwner.bundlePath(of: path) { return app }
            return process.path
        }
    }

    /// The figure Activity Monitor calls « Mémoire »; refused for the system's own processes, which keep their resident size.
    private static func footprint(_ pid: pid_t) -> Double? {
        var usage = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        return result == 0 ? Double(usage.ri_phys_footprint) : nil
    }
}
