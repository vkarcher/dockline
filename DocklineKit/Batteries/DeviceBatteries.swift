import BatterySources
import CoreAudio
import Foundation
import IOKit
import IOKit.ps
import Observation
import notify

/// The batteries of the Mac, its Bluetooth devices and the iPhone, iPad and Watch paired with it, read by OmniVolt's sources.
/// No Bluetooth permission: macOS's own report is read, and connections are seen as new audio outputs and input devices.
@Observable
public final class DeviceBatteries {
    private(set) var devices: [DeviceBattery] = []
    @ObservationIgnored var onChange: (([DeviceBattery]) -> Void)?
    @ObservationIgnored private var accessories: [Device] = []
    @ObservationIgnored private var phones: IOSDeviceBatterySource?
    @ObservationIgnored private var powerSource: CFRunLoopSource?
    @ObservationIgnored private var notificationPort: IONotificationPortRef?
    @ObservationIgnored private var audioDevices: AudioPropertyListener?
    @ObservationIgnored private var accessoryTokens: [Int32] = []
    @ObservationIgnored private var iterators: [io_iterator_t] = []
    @ObservationIgnored private var pendingRead: Task<Void, Never>?
    @ObservationIgnored private var periodicRead: Task<Void, Never>?
    @ObservationIgnored private var lastRead: Date?
    /// Where somebody can see the levels now.
    @ObservationIgnored private var places: Set<Place> = []
    public enum Place { case dock, menuBar, panel }
    private static let macName = Host.current().localizedName ?? String(localized: "Ce Mac")
    private static let refreshInterval: TimeInterval = 15 * 60
    /// Seconds, by device: phones, then accessories.
    @ObservationIgnored private var paces: (phones: [String: TimeInterval], accessories: [String: TimeInterval]) = ([:], [:])
    @ObservationIgnored private var followedInterval = refreshInterval
    /// A sleeping phone often refuses the first time. Each reading opens an encrypted session with it, some 100 ms of processor.
    private static let phoneInterval: TimeInterval = 5 * 60
    /// Out of reach for longer, a phone may be anywhere: its level no longer says anything.
    private static let phoneMemory: TimeInterval = 60 * 60
    /// Earbuds left in a closed case hardly discharge.
    private static let earbudsMemory: TimeInterval = 24 * 60 * 60

    #if DEBUG
    func show(_ devices: [DeviceBattery]) { self.devices = devices }
    #endif

    func start() {
        guard notificationPort == nil else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let batteries = Unmanaged<DeviceBatteries>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated { batteries.publish() }
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            powerSource = source
        }
        watchInputDevices(context)
        audioDevices = AudioPropertyListener(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDevices) { [weak self] in
            // A change may still arrive after the stop.
            if let self, notificationPort != nil { scheduleRead(after: 3) }
        }
        watchAccessories()
        phones = IOSDeviceBatterySource(every: Self.phoneInterval) { [weak self] in self?.publish() }
        phones?.setIntervals(paces.phones)
        publish()
        scheduleRead(after: 0)
    }

    func stop() {
        guard notificationPort != nil else { return }
        places = []
        followPlaces()
        pendingRead?.cancel()
        pendingRead = nil
        if let powerSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), powerSource, .commonModes) }
        powerSource = nil
        iterators.forEach { IOObjectRelease($0) }
        iterators = []
        if let notificationPort { IONotificationPortDestroy(notificationPort) }
        notificationPort = nil
        audioDevices = nil
        accessoryTokens.forEach { notify_cancel($0) }
        accessoryTokens = []
        phones?.stop()
        phones = nil
        accessories = []
        devices = []
        lastRead = nil
    }

    /// Reads each device at the pace its owner chose.
    func follow(_ devices: [BatteryPreferences.Device]) {
        func seconds(_ devices: some Sequence<BatteryPreferences.Device>) -> [String: TimeInterval] {
            Dictionary(devices.map { ($0.id, Double($0.pace) * 60) }) { first, _ in first }
        }
        let new = (phones: seconds(devices.filter(\.isMobile)), accessories: seconds(devices.filter { !$0.isMobile && !$0.isLive }))
        guard new != paces else { return }
        paces = new
        phones?.setIntervals(new.phones)
        adaptInterval()
    }

    /// One report gives every accessory at once: the shortest pace among those present counts.
    private func adaptInterval() {
        // Earbuds away keep a level from an earlier report.
        let present = accessories.filter { $0.updatedAt >= lastRead ?? .distantPast }
        let interval = DeviceBattery.grouped(present).compactMap { paces.accessories[$0.id] }.min() ?? Self.refreshInterval
        guard interval != followedInterval else { return }
        followedInterval = interval
        periodicRead?.cancel()
        periodicRead = nil
        followPlaces()
    }

    /// The levels are read again only while somebody can see them.
    public func setShown(_ shown: Bool, in place: Place) {
        guard notificationPort != nil else { return }
        if shown { places.insert(place) } else { places.remove(place) }
        followPlaces()
    }

    private func followPlaces() {
        let shown = !places.isEmpty
        guard shown != (periodicRead != nil) else { return }
        periodicRead?.cancel()
        periodicRead = shown ? Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let age = lastRead.map { -$0.timeIntervalSinceNow } ?? 0
                if age >= followedInterval { await read() }
                let wait = lastRead.map { self.followedInterval + $0.timeIntervalSinceNow } ?? followedInterval
                do { try await Task.sleep(for: .seconds(max(wait, 1)), tolerance: .seconds(min(60, followedInterval / 5))) } catch { return }
            }
        } : nil
    }

    // MARK: - Connections

    private func watchInputDevices(_ context: UnsafeMutableRawPointer) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, .main)
        notificationPort = port
        for kind in [kIOMatchedNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(port, kind, IOServiceMatching("IOHIDDevice"), { context, iterator in
                // Drained every time: an iterator left with entries never fires again.
                while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
                guard let context else { return }
                let batteries = Unmanaged<DeviceBatteries>.fromOpaque(context).takeUnretainedValue()
                MainActor.assumeIsolated { batteries.scheduleRead(after: 3) }
            }, context, &iterator)
            guard result == KERN_SUCCESS else { continue }
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
            iterators.append(iterator)
        }
    }

    /// macOS says when earbuds nearby, even in their case, have a new level: read at most once a minute, and only on screen.
    private func watchAccessories() {
        for event in ["attach", "timeremaining", "source"] {
            var token: Int32 = 0
            let status = notify_register_dispatch("com.apple.system.accpowersources.\(event)", &token, .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.periodicRead != nil else { return }
                    self.scheduleRead(after: max(3, 60 + (self.lastRead?.timeIntervalSinceNow ?? -60)))
                }
            }
            if status == NOTIFY_STATUS_OK { accessoryTokens.append(token) }
        }
    }

    /// A device reports its level a moment after it connects; several connections in a row make one read.
    private func scheduleRead(after seconds: Double) {
        pendingRead?.cancel()
        pendingRead = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            await self?.read()
        }
    }

    private func read() async {
        lastRead = .now
        // About 40 ms of processor time in its own process.
        let bluetooth = await BluetoothBatterySource().readings()
        let known = Set(bluetooth.map(\.id)), others = await HIDBatterySource().readings().filter { !known.contains($0.id) }
        // Stopped meanwhile: nothing may be published any more.
        guard notificationPort != nil else { return }
        let read = bluetooth.sorted { $0.name < $1.name } + others, present = Set(read.map(\.id))
        let silent = accessories.filter {
            [.leftEarbud, .rightEarbud, .chargingCase].contains($0.kind) && !present.contains($0.id) && -$0.updatedAt.timeIntervalSinceNow < Self.earbudsMemory
        }
        accessories = read + silent.map { earbud in
            var earbud = earbud
            earbud.isCharging = false
            return earbud
        }
        adaptInterval()
        publish()
    }

    private func publish() {
        Task { await publishAll() }
    }

    private func publishAll() async {
        let reached = await phones?.readings().filter { -$0.updatedAt.timeIntervalSinceNow < max(Self.phoneMemory, 2 * (paces.phones[$0.id] ?? 0)) }.sorted { $0.kind.order < $1.kind.order } ?? []
        guard notificationPort != nil else { return }
        var all = DeviceBattery.grouped(reached + accessories)
        if let mac = SystemSampler.battery() {
            all.insert(DeviceBattery(id: "mac", name: Self.macName,
                                     symbol: "laptopcomputer", levels: [.init(part: .main, value: mac.level)],
                                     isCharging: mac.isCharging), at: 0)
        }
        guard all != devices else { return }
        devices = all
        onChange?(all)
    }
}
