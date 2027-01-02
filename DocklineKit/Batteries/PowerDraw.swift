import Foundation
import IOKit

/// What the Mac consumes now and where it comes from, in watts. macOS measures it about once a minute.
nonisolated struct PowerDraw: Equatable, Sendable {
    /// All the Mac uses, the charge of its battery apart.
    var load: Double
    /// What the cable brings; 0 when unplugged.
    var cable = 0.0
    /// The most the charger can bring, as it says.
    var charger: Double?
    var minutesLeft: Int?
    var isPluggedIn = false

    /// What goes into the battery: the cable brings more than the Mac uses.
    var charge: Double { max(cable - load, 0) }
    /// What comes out of the battery, even plugged in when the charger is too weak.
    var discharge: Double { max(load - cable, 0) }
    var total: Double { max(load, cable) }

    static func read() -> PowerDraw? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        guard let telemetry = value("PowerTelemetryData") as? [String: Any] else { return nil }
        let adapter = value("AdapterDetails") as? [String: Any], isPluggedIn = value("ExternalConnected") as? Bool ?? false
        return PowerDraw(load: telemetry["SystemLoad"] as? Int ?? 0, cable: telemetry["SystemPowerIn"] as? Int ?? 0, charger: adapter?["Watts"] as? Int,
                         minutesLeft: value("TimeRemaining") as? Int, isPluggedIn: isPluggedIn)
    }

    /// From the figures of the registry, in milliwatts. Nil until macOS has measured anything.
    init?(load: Int, cable: Int, charger: Int?, minutesLeft: Int?, isPluggedIn: Bool) {
        guard load > 0 else { return nil }
        // 65 535 minutes stands for « not known yet ».
        self.init(load: Double(load) / 1000, cable: isPluggedIn ? Double(max(cable, 0)) / 1000 : 0, charger: isPluggedIn ? charger.map(Double.init) : nil,
                  minutesLeft: minutesLeft.flatMap { 1..<6000 ~= $0 ? $0 : nil }, isPluggedIn: isPluggedIn)
    }

    init(load: Double, cable: Double = 0, charger: Double? = nil, minutesLeft: Int? = nil, isPluggedIn: Bool = false) {
        (self.load, self.cable, self.charger, self.minutesLeft, self.isPluggedIn) = (load, cable, charger, minutesLeft, isPluggedIn)
    }
}

#if DEBUG
extension PowerDraw {
    /// What the offscreen renders show in place of this Mac.
    @MainActor static var sample: PowerDraw?
}

/// `--power` prints what the page would say of this Mac, over six seconds.
enum PowerDebug {
    static func run() {
        Task {
            let old = await ProcessTable.read(network: false)
            try? await Task.sleep(for: .seconds(6))
            let usages = await ProcessTable.usages(from: old, to: ProcessTable.read(network: false), elapsed: 6), sum = usages.reduce(0) { $0 + ($1.power ?? 0) }
            let start = ContinuousClock.now, draw = PowerDraw.read(), spent = start.duration(to: .now)
            print(draw ?? "nothing measured", "apps", sum, "read in", spent)
            for usage in AppUsages.sorted(usages, by: .power).prefix(8) { print(usage.name, usage.powerText, usage.cpuText) }
            exit(0)
        }
        RunLoop.main.run()
    }
}
#endif
