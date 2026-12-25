import Darwin
import Foundation

/// Which app a process belongs to.
public nonisolated enum ProcessOwner {
    /// Empty when macOS hides it.
    public static func executable(of process: pid_t) -> String {
        withUnsafeTemporaryAllocation(of: CChar.self, capacity: 4 * Int(MAXPATHLEN)) { path in
            guard let base = path.baseAddress, proc_pidpath(process, base, UInt32(path.count)) > 0 else { return "" }
            return String(cString: base)
        }
    }

    /// Climbs from a helper to the app that carries it, but stops at a whole app stored inside another (Simulator in Xcode).
    public static func bundlePath(of executable: String) -> String? {
        let parts = executable.split(separator: "/", omittingEmptySubsequences: false)
        let apps = parts.indices.filter { parts[$0].hasSuffix(".app") }
        guard var owner = apps.first else { return nil }
        let helperFolders: Set<Substring> = ["Frameworks", "Helpers", "XPCServices", "PlugIns", "MacOS", "Library", "Resources"]
        for app in apps.dropFirst() where helperFolders.isDisjoint(with: parts[owner..<app]) { owner = app }
        return parts[...owner].joined(separator: "/")
    }

    /// A network extension runs from a folder of the system: its identifier begins with that of the app that brought it.
    static func extensionOwner(of executable: String, among apps: [(id: String, path: String)]) -> String? {
        guard let bundle = executable.split(separator: "/").first(where: { $0.hasSuffix(".systemextension") }) else { return nil }
        return apps.first { bundle.hasPrefix($0.id + ".") }.map { $0.path.hasSuffix("/") ? String($0.path.dropLast()) : $0.path }
    }

    /// Safari's pages and sound run in system services whose path names no app; only this private call links the two.
    public static func responsible(for process: pid_t) -> pid_t? {
        guard let responsible = responsibleCall?(process), responsible > 0, responsible != process else { return nil }
        return responsible
    }

    private static let responsibleCall = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: (@convention(c) (pid_t) -> pid_t).self) }
}
