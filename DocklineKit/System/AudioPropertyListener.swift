import CoreAudio

/// Calls back on the main actor each time a Core Audio property changes, for as long as it is held.
/// The C function form on purpose: removing a listener block from Swift returns noErr and leaves it in place (measured
/// on 27.3), since each call wraps the closure in a new block.
public nonisolated final class AudioPropertyListener {
    private final class Target: Sendable {
        let onChange: @MainActor @Sendable () -> Void
        init(_ onChange: @escaping @MainActor @Sendable () -> Void) { self.onChange = onChange }
    }

    private let object: AudioObjectID
    private var address: AudioObjectPropertyAddress
    private let target: Unmanaged<Target>

    public init(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
         scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
         onChange: @escaping @MainActor @Sendable () -> Void) {
        self.object = object
        address = PropertyAddress(selector, scope: scope)
        target = .passRetained(Target(onChange))
        AudioObjectAddPropertyListener(object, &address, Self.changed, target.toOpaque())
    }

    deinit {
        AudioObjectRemovePropertyListener(object, &address, Self.changed, target.toOpaque())
        // A call may already be under way on Core Audio's own thread: its target outlives it.
        let target = target.takeRetainedValue()
        Task.detached {
            try? await Task.sleep(for: .seconds(1))
            withExtendedLifetime(target) {}
        }
    }

    private static let changed: AudioObjectPropertyListenerProc = { _, _, _, client in
        guard let client else { return noErr }
        let target = Unmanaged<Target>.fromOpaque(client).takeUnretainedValue()
        Task { @MainActor in target.onChange() }
        return noErr
    }
}
