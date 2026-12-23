import AppKit
import ApplicationServices
import Observation
import SwiftUI

/// The Accessibility grant, shared by every part of the app that needs it, so one loop watches it for all.
@MainActor
@Observable
public final class Accessibility {
    public static let shared = Accessibility()

    public private(set) var isTrusted = AXIsProcessTrusted()

    @ObservationIgnored private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]
    @ObservationIgnored private var wait: Task<Void, Never>?
    @ObservationIgnored private var activation: (any NSObjectProtocol)?

    private init() {}

    /// Opens Privacy & Security, Accessibility, with the guide. The system prompt would only cover it and lead to the same list.
    public func request() { Task { await requestGuided() } }

    @discardableResult
    public func requestGuided() async -> PermissionOutcome {
        await PermissionGuide.shared.open(.accessibility) {
            self.refresh()
            return self.isTrusted
        }
    }

    public func refresh() { update(AXIsProcessTrusted()) }

    /// Returns once the grant is given, or as soon as the calling task is cancelled.
    public func untilTrusted() async {
        refresh()
        let id = UUID()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if isTrusted || Task.isCancelled {
                    continuation.resume()
                    return
                }
                waiters[id] = continuation
                startWaiting()
            }
        } onCancel: {
            Task { @MainActor in self.release(id) }
        }
    }

    private func update(_ trusted: Bool) {
        if trusted != isTrusted { isTrusted = trusted }
        guard trusted else { return }
        let continuations = waiters.values
        waiters = [:]
        continuations.forEach { $0.resume() }
        stopWaiting()
    }

    private func release(_ id: UUID) {
        waiters.removeValue(forKey: id)?.resume()
        if waiters.isEmpty { stopWaiting() }
    }

    private func startWaiting() {
        guard wait == nil else { return }
        // The owner usually grants in System Settings, then comes back to the app.
        activation = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification,
                                                            object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Accessibility.shared.refresh() }
        }
        // shortcut: polls with backoff because macOS posts no public notification when Accessibility is granted.
        wait = Task {
            var delay = 1
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                refresh()
                delay = min(delay * 2, 30)
            }
        }
    }

    private func stopWaiting() {
        wait?.cancel()
        wait = nil
        if let activation { NotificationCenter.default.removeObserver(activation) }
        activation = nil
    }
}

/// The Accessibility line of a Settings pane; it keeps the grant watched while it is on screen.
public struct AccessibilityRow: View {
    /// What the grant is for, in the pane that asks for it.
    private let purpose: String?
    private let accessibility = Accessibility.shared

    public init(purpose: String? = nil) { self.purpose = purpose }

    public var body: some View {
        LabeledContent {
            if accessibility.isTrusted {
                GrantedStatus()
            } else {
                Button("Autoriser l’accès…") { accessibility.request() }
            }
        } label: {
            Text("Accessibilité")
            if let purpose { Text(purpose) }
        }
        .task { await accessibility.untilTrusted() }
    }
}

#Preview {
    Form { AccessibilityRow() }.formStyle(.grouped)
}
