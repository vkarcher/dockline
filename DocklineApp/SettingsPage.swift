import DocklineKit
import ServiceManagement
import SwiftUI

struct SettingsPage: View {
    let tab: SettingsTab
    let widgets: DockWidgets

    var body: some View {
        Form {
            switch tab {
            case .general: GeneralSections()
            case .widgets: DockWidgetsSections(widgets: widgets)
            case .batteries:
                BatteryAlertsSection(widgets: widgets)
                BatteryDevicesSection(widgets: widgets)
            }
        }
        .formStyle(.grouped)
    }
}

private struct GeneralSections: View {
    /// Read on appear: the status is a call to launchd, too slow to run on each init of this struct.
    @State private var launchAtLogin = false

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: "Dockline").font(.title2.weight(.semibold))
                    Text("Version \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "–")").foregroundStyle(.secondary)
                }
            }
        } footer: {
            Text("Pour revenir ici, rouvre Dockline ou fais un clic droit sur un widget.")
        }
        Section {
            Toggle("Ouvrir à l’ouverture de session", isOn: Binding(get: { launchAtLogin }, set: setLaunchAtLogin))
            AccessibilityRow(purpose: String(localized: "Pour suivre la place du Dock"))
        }
        .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
        Section {
            LabeledContent("Quitter Dockline") { Button("Quitter") { NSApp.terminate(nil) } }
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do { if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch {}
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }
}

#Preview {
    SettingsPage(tab: .general, widgets: DockWidgets(monitor: Monitor(), historyFolder: .temporaryDirectory)).frame(width: 600, height: 620)
}
