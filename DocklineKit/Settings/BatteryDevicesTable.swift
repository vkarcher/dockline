import SwiftUI

/// The devices in their order, with where each one shows; the host may add its own column for the menu bar.
public struct BatteryDevicesTable: View {
    private let widgets: DockWidgets
    private let menuBar: ((String) -> Binding<Bool>)?
    private static let rowHeight: CGFloat = 74, columnWidth: CGFloat = 130

    public init(widgets: DockWidgets, menuBar: ((String) -> Binding<Bool>)? = nil) { (self.widgets, self.menuBar) = (widgets, menuBar) }

    public var body: some View {
        @Bindable var options = widgets.options
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Appareil")
                Spacer()
                Text("Lecture").frame(width: Self.columnWidth)
                Text("Widget du Dock").frame(width: Self.columnWidth)
                if menuBar != nil { Text("Barre des menus").frame(width: Self.columnWidth) }
                Spacer().frame(width: 34)
            }
            .font(.callout.weight(.semibold)).foregroundStyle(.secondary).frame(height: 40)
            if options.batteries.devices.isEmpty {
                Divider()
                Text("Aucun appareil").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: Self.rowHeight)
            }
            ForEach($options.batteries.devices) { $device in
                row($device, widgets.batteries.devices.first { $0.id == device.id }, $options.batteries.devices)
            }
        }
        .padding(.horizontal, 18)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 24, style: .continuous))
    }

    private func row(_ device: Binding<BatteryPreferences.Device>, _ battery: DeviceBattery?, _ devices: Binding<[BatteryPreferences.Device]>) -> some View {
        let id = device.wrappedValue.id, title = device.wrappedValue.title
        return HStack(spacing: 0) {
            BatteryRing(battery: battery).padding(.trailing, 14)
            VStack(alignment: .leading, spacing: 0) {
                Group {
                    if let battery { Text(verbatim: MetricFormat.percent(battery.share)).monospacedDigit() } else { Text("Absent").foregroundStyle(.secondary) }
                }
                .font(.title2.bold())
                TextField("Nom", text: device.name, prompt: Text(verbatim: device.wrappedValue.original))
                    .textFieldStyle(.plain).labelsHidden().foregroundStyle(.secondary).help(Text("Clique pour renommer"))
            }
            Spacer(minLength: 12)
            BatteryPacePicker(device: device).frame(width: Self.columnWidth)
            tick("Afficher \(title) dans le widget du Dock", Binding(get: { !device.wrappedValue.isHidden }, set: { device.wrappedValue.isHidden = !$0 }))
            if let menuBar { tick("Afficher \(title) dans la barre des menus", menuBar(id)) }
            ReorderHandle(items: devices, id: id, rowHeight: Self.rowHeight).frame(width: 34, alignment: .trailing)
        }
        .frame(height: Self.rowHeight)
        .overlay(alignment: .top) { Divider() }
    }

    private func tick(_ title: LocalizedStringKey, _ isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(TickToggleStyle()).labelsHidden().font(.title2).frame(width: Self.columnWidth)
    }
}

/// How often a device is read; this Mac's own battery tells its changes itself.
struct BatteryPacePicker: View {
    @Binding var device: BatteryPreferences.Device

    var body: some View {
        if device.isLive {
            Text("En direct").foregroundStyle(.secondary)
        } else {
            Picker("Lecture de \(device.title)", selection: $device.pace) {
                ForEach(BatteryPreferences.Device.paces, id: \.self) { minutes in
                    Text(verbatim: Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))).tag(minutes)
                }
            }
            .labelsHidden().fixedSize()
        }
    }
}

/// A round tick, in the lists where one chooses; a dash when only a part is chosen.
public struct TickToggleStyle: ToggleStyle {
    private let showsLabel: Bool

    public init(showsLabel: Bool = false) { self.showsLabel = showsLabel }

    public func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: configuration.isMixed ? "minus.circle.fill" : configuration.isOn ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(configuration.isOn || configuration.isMixed ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .imageScale(showsLabel ? .large : .medium).frame(minWidth: 24, minHeight: 24)
                if showsLabel { configuration.label }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation { Toggle(configuration).toggleStyle(.checkbox) }
    }
}

private struct BatteryRing: View {
    let battery: DeviceBattery?

    var body: some View {
        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: 5)
            if let battery {
                Circle().trim(from: 0, to: battery.share)
                    .stroke(battery.lowest <= 20 && !battery.isCharging ? Color.orange : .green, style: .init(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
            }
            Image(systemName: battery?.symbol ?? "questionmark").foregroundStyle(battery == nil ? .secondary : .primary)
        }
        .frame(width: 48, height: 48)
        .accessibilityHidden(true)
    }
}

/// Which device the compact widget shows.
public struct CompactBatteryPicker: View {
    private let widgets: DockWidgets

    public init(widgets: DockWidgets) { self.widgets = widgets }

    public var body: some View {
        @Bindable var options = widgets.options
        Picker("Widget compact", selection: $options.batteries.pinned) {
            Text("Le plus déchargé").tag(String?.none)
            ForEach(options.batteries.devices) { Text(verbatim: $0.title).tag(String?.some($0.id)) }
        }
    }
}

#Preview {
    BatteryDevicesTable(widgets: DockWidgets(monitor: Monitor(), historyFolder: .temporaryDirectory)) { _ in .constant(true) }.padding().frame(width: 800)
}
