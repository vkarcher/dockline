import Foundation
import IOKit

/// The cores of one kind, by their number in the kernel's order.
struct CoreGroup {
    /// « E » or « P », as the device tree writes it.
    let kind: String
    let cores: [Int]

    var title: LocalizedStringResource {
        switch kind {
        case "E": "\(cores.count) économes"
        case "P": "\(cores.count) performants"
        default: "\(cores.count) cœurs"
        }
    }

    /// Read once: they never change.
    static let all: [CoreGroup] = {
        let parent = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/cpus")
        guard parent != 0 else { return [] }
        defer { IOObjectRelease(parent) }
        var iterator: io_iterator_t = 0
        guard IORegistryEntryGetChildIterator(parent, "IODeviceTree", &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var kinds: [Int: String] = [:]
        while case let core = IOIteratorNext(iterator), core != 0 {
            defer { IOObjectRelease(core) }
            func property(_ name: String) -> Any? { IORegistryEntryCreateCFProperty(core, name as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
            guard let number = property("logical-cpu-id") as? NSNumber, let kind = property("cluster-type") as? Data else { continue }
            kinds[number.intValue] = String(decoding: kind.prefix { $0 != 0 }, as: UTF8.self)
        }
        return Dictionary(grouping: kinds.keys.sorted()) { kinds[$0] ?? "" }.map { CoreGroup(kind: $0.key, cores: $0.value) }.sorted { ($0.cores.first ?? 0) < ($1.cores.first ?? 0) }
    }()
}
