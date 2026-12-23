import SwiftUI

public struct BatteryAlertsSection: View {
    let widgets: DockWidgets

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        @Bindable var options = widgets.options
        Section("Alertes") {
            Toggle("Batterie faible", isOn: $options.batteries.warnsWhenLow)
                .onChange(of: options.batteries.warnsWhenLow) { _, isOn in if isOn { askForNotifications() } }
            if options.batteries.warnsWhenLow {
                Stepper(value: $options.batteries.lowLevel, in: 5...50, step: 5) {
                    LabeledContent("Sous", value: MetricFormat.percent(Double(options.batteries.lowLevel) / 100))
                }
            }
            Toggle("Charge terminée", isOn: $options.batteries.warnsWhenFull)
                .onChange(of: options.batteries.warnsWhenFull) { _, isOn in if isOn { askForNotifications() } }
        }
    }

    private func askForNotifications() { Task { await widgets.alerts.requestPermission() } }
}

/// The devices in their order, each with its name and its level.
public struct BatteryDevicesSection: View {
    let widgets: DockWidgets

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        @Bindable var options = widgets.options
        Section {
            if options.batteries.devices.isEmpty { Text("Aucun appareil").foregroundStyle(.secondary) }
            ForEach($options.batteries.devices) { $device in
                let battery = widgets.batteries.devices.first { $0.id == device.id }
                HStack(spacing: 8) {
                    Toggle("Afficher \(device.title)", isOn: Binding(get: { !device.isHidden }, set: { device.isHidden = !$0 }))
                        .labelsHidden().toggleStyle(.checkbox)
                    TextField("Nom", text: $device.name, prompt: Text(verbatim: device.original)).labelsHidden()
                    Group {
                        if let battery { Text(verbatim: MetricFormat.percent(battery.share)).monospacedDigit() } else { Text("Absent") }
                    }
                    .foregroundStyle(.secondary).fixedSize()
                    ReorderButtons(items: $options.batteries.devices, id: device.id)
                }
            }
            Picker("Widget compact", selection: $options.batteries.pinned) {
                Text("Le plus déchargé").tag(String?.none)
                ForEach(options.batteries.devices) { Text(verbatim: $0.title).tag(String?.some($0.id)) }
            }
        } header: {
            Text("Appareils")
        } footer: {
            Text("Les appareils apparaissent ici à leur première connexion. Un iPhone, un iPad ou une Apple Watch doit déjà faire confiance à ce Mac et partager son Wi-Fi.")
        }
    }
}
