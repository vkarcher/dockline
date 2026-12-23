import Foundation
import Observation
import UserNotifications

/// « Processeur au-dessus de 80 % pendant 30 s ».
nonisolated struct StatsAlertRule: Codable, Equatable, Identifiable {
    enum Subject: String, Codable { case cpu, memory, disk }

    let subject: Subject
    /// From 0 to 1.
    var threshold: Double
    var holdSeconds: Double
    var isOn = false

    var id: Subject { subject }

    static let standard = [
        StatsAlertRule(subject: .cpu, threshold: 0.8, holdSeconds: 30),
        StatsAlertRule(subject: .memory, threshold: 0.8, holdSeconds: 30),
        StatsAlertRule(subject: .disk, threshold: 0.85, holdSeconds: 0),
    ]
}

/// Tells when a rule has held long enough; each crossing fires once, until the figure falls clearly under the threshold.
nonisolated struct StatsAlertTracker {
    private var since: [StatsAlertRule.Subject: Date] = [:]
    private var fired: Set<StatsAlertRule.Subject> = []
    /// A figure hovering at the threshold must not notify at each crossing.
    private static let margin = 0.03

    mutating func evaluate(_ rule: StatsAlertRule, value: Double?, at date: Date) -> Bool {
        guard rule.isOn else {
            since[rule.subject] = nil
            fired.remove(rule.subject)
            return false
        }
        // A sample without this figure says nothing about it.
        guard let value else { return false }
        guard value > rule.threshold else {
            since[rule.subject] = nil
            if value < rule.threshold - Self.margin { fired.remove(rule.subject) }
            return false
        }
        let start = since[rule.subject] ?? date
        since[rule.subject] = start
        guard date.timeIntervalSince(start) >= rule.holdSeconds else { return false }
        return fired.insert(rule.subject).inserted
    }
}

@Observable
final class StatsAlerts: NSObject, UNUserNotificationCenterDelegate {
    enum Permission { case unknown, notAsked, granted, denied }

    var rules: [StatsAlertRule] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(rules), forKey: Self.key) }
    }
    private(set) var permission = Permission.unknown
    @ObservationIgnored private var tracker = StatsAlertTracker()
    private static let key = "dockWidgets.alertRules"

    override init() {
        rules = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([StatsAlertRule].self, from: $0) } ?? StatsAlertRule.standard
        super.init()
    }

    /// Without a delegate macOS shows no banner while Settings is in front.
    func start() {
        UNUserNotificationCenter.current().delegate = self
        Task { await refreshPermission() }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }

    func evaluate(_ sample: MonitorSample) {
        // Without permission nothing is marked as told, so the alert still comes once it is granted.
        guard permission == .granted else { return }
        for rule in rules {
            let value = switch rule.subject {
            case .cpu: sample.cpu
            case .memory: sample.memoryUsed
            case .disk: sample.diskUsed
            }
            if tracker.evaluate(rule, value: value, at: sample.date), let value { notify(rule, value: value) }
        }
    }

    func refreshPermission() async {
        permission = switch await UNUserNotificationCenter.current().notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .granted
        }
    }

    /// Only from a button or a switch of the Settings pane.
    func requestPermission() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        await refreshPermission()
    }

    private func notify(_ rule: StatsAlertRule, value: Double) {
        let content = UNMutableNotificationContent()
        content.title = rule.subject.title
        content.body = String(localized: "\(MetricFormat.percent(value)), au-dessus de ton seuil de \(MetricFormat.percent(rule.threshold)).")
        // One notification per rule: a second crossing replaces the first.
        UNUserNotificationCenter.current().add(.init(identifier: "stats.\(rule.subject.rawValue)", content: content, trigger: nil))
    }
}

extension StatsAlertRule.Subject {
    var title: String {
        switch self {
        case .cpu: String(localized: "Processeur très chargé")
        case .memory: String(localized: "Mémoire presque pleine")
        case .disk: String(localized: "Disque presque plein")
        }
    }
}
