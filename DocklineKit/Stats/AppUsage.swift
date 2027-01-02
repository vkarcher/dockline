import AppKit
import Darwin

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
    /// Joules spent since it started; nil for the system's own processes, which macOS hides.
    var energy: Double?
    /// Bytes over its open connections; nil when not asked for, or when it has none.
    var network: NetworkCount?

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

nonisolated struct NetworkCount: Equatable, Sendable {
    let received, sent: Double

    /// Reads `nettop -P -x -L 1 -n -J bytes_in,bytes_out`: « name.pid,1234,567, », where the name is cut short and may hold commas.
    static func parse(_ data: Data) -> [pid_t: NetworkCount] {
        String(decoding: data, as: UTF8.self).split(separator: "\n").reduce(into: [:]) { counts, line in
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard fields.count >= 4, let received = Double(fields[fields.count - 3]), let sent = Double(fields[fields.count - 2]),
                  let mark = fields[fields.count - 4].lastIndex(of: "."), let pid = pid_t(fields[fields.count - 4][mark...].dropFirst()) else { return }
            counts[pid] = NetworkCount(received: received, sent: sent)
        }
    }
}

/// One process of an app.
nonisolated struct ProcessUsage: Equatable, Sendable {
    let pid: pid_t
    /// Empty when macOS hides it.
    let program: String
    var cpu: Double?
    var memory = 0.0
}

/// An app with its helpers, or a process that belongs to none.
public nonisolated struct AppUsage: Identifiable, Equatable, Sendable {
    /// The app's or the executable's path.
    public let id: String
    public let name: String
    /// Share of the whole processor, so the rows add up to the page's own figure; nil until a second reading.
    public internal(set) var cpu: Double?
    var memory: Double
    /// Watts, over the processes macOS lets an app measure.
    var power: Double?
    /// Bytes per second.
    var down: Double?
    var up: Double?
    var processes: [ProcessUsage] = []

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
            if let energy = process.energy, let old = previous?.energy, elapsed > 0 { usage.power = (usage.power ?? 0) + max(energy - old, 0) / elapsed }
            if let count = process.network, elapsed > 0 {
                // shortcut: a connection closed since takes its count away, so short ones are missed. A per-flow reader when it matters.
                usage.down = (usage.down ?? 0) + (previous?.network.map { max(count.received - $0.received, 0) / elapsed } ?? 0)
                usage.up = (usage.up ?? 0) + (previous?.network.map { max(count.sent - $0.sent, 0) / elapsed } ?? 0)
            }
            usage.processes.append(ProcessUsage(pid: process.pid, program: process.executable, cpu: cpu, memory: process.memory))
            usages[id] = usage
        }
        return Array(usages.values)
    }

    /// The Mac's own services come back at once, or take the session with them; a terminal's shell ignores the request.
    var canQuit: Bool {
        let system = ["/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/", "/Library/Apple/"]
        // Safari's pages run in services of the system: an app answers for its helpers.
        let programs = isApp ? [id] : processes.map(\.program)
        let isSystem = programs.contains { program in
            program.isEmpty || system.contains { program.hasPrefix($0) } && !program.contains("/System/Applications/")
        }
        // An extension runs as root and is not the owner's to stop: its app still is.
        let own = processes.filter { !$0.program.contains(".systemextension/") }
        // A helper of this very app has its path first in its own.
        return !isSystem && !id.hasPrefix("-") && !id.hasPrefix(Bundle.main.bundlePath) && !processes.contains { $0.pid == getpid() } && !own.isEmpty
            && own.allSatisfy { kill($0.pid, 0) == 0 || errno == ESRCH }
    }

    var isApp: Bool { id.hasSuffix(".app") }

    /// Several commands that only share their program: quitting the row stops them all.
    var isGroup: Bool { !isApp && processes.count > 1 }

    /// One of an app's processes, on a row of its own.
    var isPart: Bool { processes.count == 1 && id.hasSuffix(Self.mark(processes[0].pid)) }

    /// The app or program the row belongs to.
    var owner: String { isPart ? String(id.dropLast(Self.mark(processes[0].pid).count)) : id }

    private static func mark(_ pid: pid_t) -> String { "#\(pid)" }

    /// One row per process, when there are several.
    var parts: [AppUsage]? {
        guard processes.count > 1 else { return nil }
        return processes.map { process in
            AppUsage(id: id + Self.mark(process.pid), name: process.program.isEmpty ? name : Self.name(process.program), cpu: process.cpu, memory: process.memory, processes: [process])
        }
    }

    /// Of one core, as Activity Monitor counts: an app on four cores shows 400 %.
    @MainActor var cpuText: String {
        cpu.map { "\(MetricFormat.number($0 * 100 * Double(ProcessInfo.processInfo.activeProcessorCount), decimals: 1))\(MetricFormat.space)%" } ?? MetricFormat.pending
    }

    /// In binary units, as the memory figure of the Mac.
    @MainActor var memoryText: String {
        memory >= 1_073_741_824 ? "\(MetricFormat.gibibytes(memory))\(MetricFormat.space)Go" : "\(Int(memory / 1_048_576))\(MetricFormat.space)Mo"
    }

    @MainActor var powerText: String { power.map(MetricFormat.watts) ?? MetricFormat.pending }

    static func name(_ path: String) -> String {
        let last = path.split(separator: "/").last.map(String.init) ?? path
        return last.hasSuffix(".app") ? String(last.dropLast(4)) : last
    }
}

/// Reads every process of the Mac. Costs about 50 ms of processor time, so only an open list may ask.
nonisolated enum ProcessTable {
    @concurrent static func read(network: Bool) async -> [ProcessReading] {
        async let counts = network ? connections() : [:]
        // `ps` may read the processes of the system, which an app cannot. The C locale fixes its decimal point.
        guard let output = await ProcessOutput.read("/bin/ps", ["-axo", "pid=,time=,rss=,comm="], environment: ["LC_ALL": "C"]) else { return [] }
        let networks = await counts
        return ProcessReading.parse(output).map { process in
            var process = process
            process.network = networks[process.pid]
            process.executable = ProcessOwner.executable(of: process.pid)
            if let usage = resources(process.pid) { (process.memory, process.energy) = (Double(usage.ri_phys_footprint), Double(usage.ri_energy_nj) / 1e9) }
            return process
        }
    }

    /// No permission needed, for 50 ms of processor time. « external » leaves out what stays inside the Mac.
    @concurrent private static func connections() async -> [pid_t: NetworkCount] {
        await ProcessOutput.read("/usr/bin/nettop", ["-P", "-x", "-L", "1", "-n", "-t", "external", "-J", "bytes_in,bytes_out"]).map(NetworkCount.parse) ?? [:]
    }

    @concurrent static func usages(from old: [ProcessReading], to new: [ProcessReading], elapsed: Double) async -> [AppUsage] {
        let running = NSWorkspace.shared.runningApplications.compactMap { app in
            app.bundleIdentifier.flatMap { id in app.bundleURL.map { (id: id, path: $0.path(percentEncoded: false)) } }
        }
        let paths = Dictionary(new.map { ($0.pid, $0.path) }) { first, _ in first }
        return AppUsage.usages(from: old, to: new, elapsed: elapsed, cores: ProcessInfo.processInfo.activeProcessorCount) { process in
            if let app = ProcessOwner.bundlePath(of: process.path) { return app }
            // Safari's pages run in services of the system. A command typed in a terminal stays itself.
            if process.path.contains(".xpc/"), let owner = ProcessOwner.responsible(for: process.pid), let path = paths[owner],
               let app = ProcessOwner.bundlePath(of: path) { return app }
            return ProcessOwner.extensionOwner(of: process.path, among: running) ?? process.path
        }
    }

    /// With the figure Activity Monitor calls « Mémoire », and the energy spent; refused for the system's own processes, which keep their resident size.
    private static func resources(_ pid: pid_t) -> rusage_info_v6? {
        var usage = rusage_info_v6()
        let result = withUnsafeMutablePointer(to: &usage) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V6, $0) }
        }
        return result == 0 ? usage : nil
    }
}
