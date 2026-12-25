import Darwin
import Foundation
import IOKit
import IOKit.ps

/// Reads the raw system figures. CPU and network are rates: each call measures since the previous one.
public struct SystemSampler {
    public struct Battery {
        public var level: Int
        public var isCharging: Bool
    }

    /// A baseline older than this says nothing about the current load, so the rate waits for the next sample.
    var maxBaselineAge: TimeInterval = 5
    /// Two calls closer than this would measure a handful of ticks: the previous rate is kept instead.
    private static let minInterval: TimeInterval = 0.2
    /// Measured 8 to 37 ms per read on the main thread, for a figure that moves slowly.
    private static let diskCacheAge: TimeInterval = 30
    private static let ignoredInterfaces = ["utun", "awdl", "llw", "bridge", "anpi"]

    /// mach_host_self() adds a port reference on every call, so it is taken once.
    private let hostPort = mach_host_self()
    private var cpuBaseline: (ticks: [UInt32], time: TimeInterval)?
    private var cpuUsage: Double?
    private var coreBaseline: (ticks: [Int32], time: TimeInterval)?
    private var coreUsage: [Double]?
    /// What the last CPU figure is made of; the rest is idle.
    private(set) var cpuSplit: (user: Double, system: Double)?
    private var networkBaseline: (counters: [String: (down: UInt32, up: UInt32)], time: TimeInterval)?
    private var networkRates: (down: Double, up: Double)?
    private var diskBaseline: (read: UInt64, write: UInt64, reads: UInt64, writes: UInt64, time: TimeInterval)?
    private var diskRates: (read: Double, write: Double)?
    /// Operations per second behind the last disk rates.
    private(set) var diskOperations: (read: Double, write: Double)?
    private var diskCache: (value: (free: Double, total: Double), time: TimeInterval)?

    /// Share of CPU time spent busy since the previous call, from 0 to 1.
    mutating func cpu() -> Double? {
        var load = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let port = hostPort
        let result = withUnsafeMutablePointer(to: &load) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(port, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = [load.cpu_ticks.0, load.cpu_ticks.1, load.cpu_ticks.2, load.cpu_ticks.3]
        let now = ProcessInfo.processInfo.systemUptime
        if let baseline = cpuBaseline, now - baseline.time < Self.minInterval { return cpuUsage }
        defer { cpuBaseline = (ticks, now) }
        guard let baseline = cpuBaseline, now - baseline.time < maxBaselineAge else {
            cpuUsage = nil
            cpuSplit = nil
            return nil
        }
        let delta = zip(ticks, baseline.ticks).map { Double($0 &- $1) }
        let total = delta.reduce(0, +)
        cpuUsage = total > 0 ? 1 - delta[Int(CPU_STATE_IDLE)] / total : nil
        cpuSplit = total > 0 ? ((delta[Int(CPU_STATE_USER)] + delta[Int(CPU_STATE_NICE)]) / total, delta[Int(CPU_STATE_SYSTEM)] / total) : nil
        return cpuUsage
    }

    /// The same for each core, in the kernel's order.
    mutating func cores() -> [Double]? {
        var count: natural_t = 0, info: processor_info_array_t?, size: mach_msg_type_number_t = 0
        guard host_processor_info(hostPort, PROCESSOR_CPU_LOAD_INFO, &count, &info, &size) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(size) * vm_size_t(MemoryLayout<integer_t>.size)) }
        let ticks = Array(UnsafeBufferPointer(start: info, count: Int(size))), now = ProcessInfo.processInfo.systemUptime
        if let baseline = coreBaseline, now - baseline.time < Self.minInterval { return coreUsage }
        defer { coreBaseline = (ticks, now) }
        guard let baseline = coreBaseline, now - baseline.time < maxBaselineAge, baseline.ticks.count == ticks.count else {
            coreUsage = nil
            return nil
        }
        let states = Int(CPU_STATE_MAX)
        coreUsage = (0..<Int(count)).map { core in
            let delta = (0..<states).map { Double(UInt32(bitPattern: ticks[core * states + $0] &- baseline.ticks[core * states + $0])) }, total = delta.reduce(0, +)
            return total > 0 ? 1 - delta[Int(CPU_STATE_IDLE)] / total : 0
        }
        return coreUsage
    }

    /// Files macOS keeps in memory and gives back at once, in bytes, as of the last memory figure.
    private(set) var cachedMemory: Double?

    /// Active, wired and compressed memory, and the installed total, in bytes.
    mutating func memory() -> (used: Double, total: Double)? {
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let port = hostPort
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(port, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        cachedMemory = (Double(stats.external_page_count) + Double(stats.purgeable_count)) * Double(getpagesize())
        let pages = Double(stats.active_count) + Double(stats.wire_count) + Double(stats.compressor_page_count)
        return (pages * Double(getpagesize()), Double(ProcessInfo.processInfo.physicalMemory))
    }

    /// The figure `memory_pressure` prints, reversed: macOS publishes the share still available.
    static func memoryPressure() -> Double? {
        var available: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_level", &available, &size, nil, 0) == 0 else { return nil }
        return min(max(1 - Double(available) / 100, 0), 1)
    }

    /// 1, 2 or 4: normal, high, critical, as the kernel judges it.
    static func memoryPressureLevel() -> Int32? {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 ? level : nil
    }

    /// Bytes per second read and written since the previous call, over every disk.
    mutating func diskActivity() -> (read: Double, write: Double)? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator) == KERN_SUCCESS
        else { return nil }
        defer { IOObjectRelease(iterator) }
        var read: UInt64 = 0, write: UInt64 = 0, reads: UInt64 = 0, writes: UInt64 = 0
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let counters = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] else { continue }
            read += (counters["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            write += (counters["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            reads += (counters["Operations (Read)"] as? NSNumber)?.uint64Value ?? 0
            writes += (counters["Operations (Write)"] as? NSNumber)?.uint64Value ?? 0
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let baseline = diskBaseline, now - baseline.time < Self.minInterval { return diskRates }
        defer { diskBaseline = (read, write, reads, writes, now) }
        // A disk unplugged since the previous call takes its counters away: no rate rather than a wrapped one.
        guard let baseline = diskBaseline, now - baseline.time < maxBaselineAge, read >= baseline.read, write >= baseline.write,
              reads >= baseline.reads, writes >= baseline.writes else {
            diskRates = nil
            diskOperations = nil
            return nil
        }
        let elapsed = now - baseline.time
        diskRates = (Double(read - baseline.read) / elapsed, Double(write - baseline.write) / elapsed)
        diskOperations = (Double(reads - baseline.reads) / elapsed, Double(writes - baseline.writes) / elapsed)
        return diskRates
    }

    /// How busy the graphics processor is, from 0 to 1, as its driver publishes it.
    static func gpu() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOAccelerator"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        let figures = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? [String: Any]
        return (figures?["Device Utilization %"] as? NSNumber).map { min(max($0.doubleValue / 100, 0), 1) }
    }

    /// Free space as the Finder reports it (purgeable space counted as free), and capacity, in bytes.
    mutating func disk() -> (free: Double, total: Double)? {
        let now = ProcessInfo.processInfo.systemUptime
        if let cached = diskCache, now - cached.time < Self.diskCacheAge { return cached.value }
        // A new URL each time because URL caches its resource values.
        let values = try? URL(filePath: "/").resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey,
                                                                     .volumeTotalCapacityKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, let total = values?.volumeTotalCapacity else {
            return nil
        }
        diskCache = ((Double(free), Double(total)), now)
        return diskCache?.value
    }

    /// Bytes per second received and sent since the previous call, over physical interfaces that are up.
    mutating func network() -> (down: Double, up: Double)? {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0 else { return nil }
        defer { freeifaddrs(head) }
        var counters: [String: (down: UInt32, up: UInt32)] = [:]
        var cursor = head
        while let entry = cursor?.pointee {
            cursor = entry.ifa_next
            guard entry.ifa_addr?.pointee.sa_family == sa_family_t(AF_LINK),
                  entry.ifa_flags & UInt32(IFF_UP) != 0, entry.ifa_flags & UInt32(IFF_LOOPBACK) == 0,
                  let data = entry.ifa_data?.assumingMemoryBound(to: if_data.self).pointee else { continue }
            let name = String(cString: entry.ifa_name)
            guard !Self.ignoredInterfaces.contains(where: name.hasPrefix) else { continue }
            counters[name] = (data.ifi_ibytes, data.ifi_obytes)
        }
        let now = ProcessInfo.processInfo.systemUptime
        if let baseline = networkBaseline, now - baseline.time < Self.minInterval { return networkRates }
        defer { networkBaseline = (counters, now) }
        guard let baseline = networkBaseline, now - baseline.time < maxBaselineAge else {
            networkRates = nil
            return nil
        }
        // The counters are 32 bits: subtracting with wrapping survives a rollover. A counter that fell from its lower half is
        // an interface that restarted at zero, not a rollover.
        func difference(_ new: UInt32, _ old: UInt32) -> Double { new < old && old < .max / 2 ? 0 : Double(new &- old) }
        var down = 0.0, up = 0.0
        for (name, current) in counters {
            guard let previous = baseline.counters[name] else { continue }
            down += difference(current.down, previous.down)
            up += difference(current.up, previous.up)
        }
        let elapsed = now - baseline.time
        networkRates = (down / elapsed, up / elapsed)
        return networkRates
    }

    /// The internal battery, or nil on a Mac without one.
    public static func battery() -> Battery? {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { continue }
            return Battery(level: current * 100 / max, isCharging: info[kIOPSIsChargingKey] as? Bool ?? false)
        }
        return nil
    }
}
