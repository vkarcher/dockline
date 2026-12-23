import AppKit
import ApplicationServices

/// The private window-server calls every window switcher relies on: no public API links an Accessibility window to its
/// CGWindowID, tells a real window from a closed one, or brings one window of another Space forward. A missing symbol
/// degrades the feature, never crashes it.
public nonisolated enum WindowServer {
    private typealias MainConnection = @convention(c) () -> Int32
    private typealias CopySpaces = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    private typealias CopyDisplaySpaces = @convention(c) (Int32) -> Unmanaged<CFArray>?
    private typealias CreateSpace = @convention(c) (Int32, Int32, Int32) -> UInt64
    private typealias SetSpaceLevel = @convention(c) (Int32, UInt64, Int32) -> Int32
    private typealias ShowSpaces = @convention(c) (Int32, CFArray) -> Int32
    private typealias MoveToSpace = @convention(c) (Int32, UInt64, CFArray, Int32) -> Int32
    private typealias CaptureWindows = @convention(c) (Int32, UnsafePointer<CGWindowID>, Int32, UInt32) -> Unmanaged<CFArray>?
    private typealias WindowID = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private typealias ProcessForPID = @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>) -> OSStatus
    private typealias SetFrontProcess = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, CGWindowID, UInt32) -> CGError
    private typealias PostEventRecord = @convention(c) (UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>) -> CGError

    private nonisolated(unsafe) static let skyLight = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    private nonisolated(unsafe) static let services = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY)

    private static func symbol<T>(_ name: String, in library: UnsafeMutableRawPointer?, as type: T.Type) -> T? {
        library.flatMap { dlsym($0, name) }.map { unsafeBitCast($0, to: type) }
    }

    private static let connection = symbol("SLSMainConnectionID", in: skyLight, as: MainConnection.self)?()
    private static let copySpaces = symbol("SLSCopySpacesForWindows", in: skyLight, as: CopySpaces.self)
    private static let captureWindows = symbol("SLSHWCaptureWindowList", in: skyLight, as: CaptureWindows.self)
        ?? symbol("CGSHWCaptureWindowList", in: skyLight, as: CaptureWindows.self)
    private static let windowID = symbol("_AXUIElementGetWindow", in: services, as: WindowID.self)
    private static let processForPID = symbol("GetProcessForPID", in: services, as: ProcessForPID.self)
    private static let setFrontProcess = symbol("_SLPSSetFrontProcessWithOptions", in: skyLight, as: SetFrontProcess.self)
    private static let postEventRecord = symbol("SLPSPostEventRecordTo", in: skyLight, as: PostEventRecord.self)

    private static let moveToSpace = symbol("SLSSpaceAddWindowsAndRemoveFromSpaces", in: skyLight, as: MoveToSpace.self)
    /// Shown along with the others, at their level: its windows keep their rank among all. It ends with the app.
    private static let stillSpace: UInt64? = {
        guard let connection, let create = symbol("SLSSpaceCreate", in: skyLight, as: CreateSpace.self),
              let setLevel = symbol("SLSSpaceSetAbsoluteLevel", in: skyLight, as: SetSpaceLevel.self),
              let show = symbol("SLSShowSpaces", in: skyLight, as: ShowSpaces.self) else { return nil }
        let space = create(connection, 1, 0)
        guard space != 0 else { return nil }
        _ = setLevel(connection, space, 0)
        _ = show(connection, [space] as CFArray)
        return space
    }()

    /// Keeps a window still while macOS slides from one Space to another, as the Dock's: even one that joins every Space
    /// slides with them on the way to a full-screen app.
    public static func holdStill(_ id: CGWindowID) {
        guard let connection, let moveToSpace, let stillSpace else { return }
        _ = moveToSpace(connection, stillSpace, [id] as CFArray, 7)
    }

    private static let copyDisplaySpaces = symbol("SLSCopyManagedDisplaySpaces", in: skyLight, as: CopyDisplaySpaces.self)

    /// Whether a full-screen app stands on each side of the Space a display shows; nil when macOS does not tell.
    public static func fullScreenNeighbours(on display: CGDirectDisplayID) -> (left: Bool, right: Bool)? {
        guard let connection, let displays = copyDisplaySpaces?(connection)?.takeRetainedValue() as? [[String: Any]] else { return nil }
        let uuid = CGDisplayCreateUUIDFromDisplayID(display).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String }
        // Displays that share their Spaces come as a single one, named « Main ».
        guard let shown = displays.first(where: { $0["Display Identifier"] as? String == uuid }) ?? displays.first,
              let spaces = shown["Spaces"] as? [[String: Any]], let current = (shown["Current Space"] as? [String: Any])?["id64"] as? UInt64,
              let index = spaces.firstIndex(where: { $0["id64"] as? UInt64 == current }) else { return nil }
        let isFullScreen = { (index: Int) in spaces.indices.contains(index) && spaces[index]["type"] as? Int == 4 }
        return (isFullScreen(index - 1), isFullScreen(index + 1))
    }

    public static func id(of element: AXUIElement) -> CGWindowID? {
        var id: CGWindowID = 0
        guard let windowID, windowID(element, &id) == .success, id != 0 else { return nil }
        return id
    }

    /// False for closed windows an app keeps around and for background tabs: they belong to no Space.
    public static func isOnSomeSpace(_ id: CGWindowID) -> Bool {
        guard let connection, let copySpaces else { return true }
        // 7 asks for every kind of Space: current, others, full screen.
        let spaces = copySpaces(connection, 7, [NSNumber(value: id)] as CFArray)?.takeRetainedValue()
        return spaces.map { CFArrayGetCount($0) > 0 } ?? false
    }

    /// The last drawn image of a window ScreenCaptureKit refuses: minimized, or full screen on another Space.
    public static func lastImage(of id: CGWindowID) -> CGImage? {
        guard let connection, let captureWindows else { return nil }
        var id = id
        // Ignore the global clip shape, at nominal resolution: the image is scaled down right after.
        let options: UInt32 = 1 << 11 | 1 << 9
        let images = captureWindows(connection, &id, 1, options)?.takeRetainedValue() as? [CGImage]
        return images?.first
    }

    /// Brings an app forward without choosing a window.
    public static func bringForward(_ pid: pid_t) {
        var process = ProcessSerialNumber()
        guard let processForPID, let setFrontProcess, processForPID(pid, &process) == noErr else { return }
        _ = setFrontProcess(&process, 0, requestedByUser)
    }

    private static let requestedByUser: UInt32 = 0x200

    /// Brings one window's app forward with that window as the front one, switching Space when needed.
    /// Returns false when the symbols are missing, so the caller can fall back to the public activation.
    public static func bringForward(_ id: CGWindowID, of pid: pid_t) -> Bool {
        guard let processForPID, let setFrontProcess, let postEventRecord else { return false }
        var process = ProcessSerialNumber()
        guard processForPID(pid, &process) == noErr, setFrontProcess(&process, id, requestedByUser) == .success else { return false }
        // A synthetic mouse down and up addressed to the window's frame makes it key, which the call above does not.
        var record = [UInt8](repeating: 0, count: 0xF8)
        record[0x04] = 0xF8
        record[0x3A] = 0x10
        withUnsafeBytes(of: id) { record.replaceSubrange(0x3C..<0x40, with: $0) }
        record.replaceSubrange(0x20..<0x30, with: repeatElement(0xFF, count: 0x10))
        for phase: UInt8 in [1, 2] {
            record[0x08] = phase
            _ = postEventRecord(&process, &record)
        }
        return true
    }
}
