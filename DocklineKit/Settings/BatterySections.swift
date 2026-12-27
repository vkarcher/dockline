import SwiftUI

public struct BatteryAlertsSection: View {
    let widgets: DockWidgets

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        @Bindable var options = widgets.options
        Section("Alertes") {
            LabeledContent {
                if options.batteries.warnsWhenLow {
                    Stepper("Seuil", value: $options.batteries.lowLevel, in: 5...50, step: 5).labelsHidden()
                }
                Toggle("Batterie faible", isOn: $options.batteries.warnsWhenLow).labelsHidden().toggleStyle(.switch)
                    .onChange(of: options.batteries.warnsWhenLow) { _, isOn in if isOn { askForNotifications() } }
            } label: {
                Text("Batterie faible")
                Text("Sous \(MetricFormat.percent(Double(options.batteries.lowLevel) / 100))")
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
                    BatteryPacePicker(device: $device)
                    ReorderButtons(items: $options.batteries.devices, id: device.id)
                }
            }
            CompactBatteryPicker(widgets: widgets)
        } header: {
            Text("Appareils")
        } footer: {
            Text("Les accessoires Bluetooth sont lus ensemble, au rythme le plus court.")
            Text("Les appareils apparaissent ici à leur première connexion. Un iPhone, un iPad ou une Apple Watch doit déjà faire confiance à ce Mac et partager son Wi-Fi.")
        }
    }
}
