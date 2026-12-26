import SwiftUI

/// Compact: the chosen device, else the one closest to empty. Full: up to three devices with their bars.
struct BatteriesWidget: View {
    let batteries: DeviceBatteries
    let options: DockWidgetOptions
    let isCompact: Bool
    @Environment(\.dockScale) private var scale

    var body: some View {
        let devices = batteries.shown(options)
        if devices.isEmpty {
            WidgetNotice(symbol: "battery.0percent", text: "Aucun appareil", isCompact: isCompact)
        } else if isCompact, let device = devices.first(where: { $0.id == options.batteries.pinned }) ?? devices.min(by: { $0.lowest < $1.lowest }) {
            VStack(spacing: 2 * scale) {
                Image(systemName: device.symbol).dockFont(15, .medium).foregroundStyle(device.color).frame(height: 18 * scale)
                Text(verbatim: MetricFormat.percent(device.share)).dockFont(11, .bold).monospacedDigit()
            }
            .lineLimit(1).minimumScaleFactor(0.8)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: "\(device.name), \(MetricFormat.percent(device.share))"))
        } else {
            HStack(spacing: 12 * scale) {
                ForEach(devices.prefix(3)) { device in
                    VStack(alignment: .leading, spacing: 5 * scale) {
                        HStack(spacing: 4 * scale) {
                            Image(systemName: device.symbol).dockFont(11)
                            Text(verbatim: MetricFormat.percent(device.share)).dockFont(12, .bold).monospacedDigit()
                        }
                        RangeBar(end: device.share, colors: [device.color, device.color], height: 3 * scale)
                    }
                    .lineLimit(1)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(verbatim: "\(device.name), \(MetricFormat.percent(device.share))"))
                }
                if devices.count > 3 {
                    Text(verbatim: "+\(devices.count - 3)").dockFont(10, .semibold).foregroundStyle(.secondary)
                        .help(Text(verbatim: devices.dropFirst(3).map(\.name).joined(separator: ", ")))
                }
            }
            .padding(.horizontal, 12 * scale)
        }
    }
}

extension DeviceBatteries {
    public func shown(_ options: DockWidgetOptions, withHidden: Bool = false) -> [DeviceBattery] {
        options.batteries.arranged(devices, withHidden: withHidden)
    }
}

extension DeviceBattery {
    public var share: Double { Double(lowest) / 100 }
    /// As iOS colours a battery: red from 20 %, unless it charges.
    var color: Color { lowest <= 20 && !isCharging ? .red : .green }
}

public struct BatteriesDrawer: View {
    let batteries: DeviceBatteries
    let options: DockWidgetOptions

    public init(batteries: DeviceBatteries, options: DockWidgetOptions) { (self.batteries, self.options) = (batteries, options) }

    public var body: some View {
        let devices = batteries.shown(options)
        if devices.isEmpty {
            DrawerNotice(symbol: "battery.0percent", title: "Aucun appareil", detail: "Connecte des AirPods, un iPhone ou un clavier.") {}
        } else {
            VStack(spacing: 11) { ForEach(devices.prefix(7)) { row($0) } }.padding(14)
        }
    }

    private func row(_ device: DeviceBattery) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: device.symbol).font(.system(size: 14)).frame(width: 22, height: 18)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    Text(verbatim: device.name).font(.system(size: 11.5, weight: .semibold))
                    Spacer(minLength: 4)
                    if device.isCharging {
                        Image(systemName: "bolt.fill").font(.system(size: 9)).foregroundStyle(.green).accessibilityLabel(Text("En charge"))
                    }
                    Text(verbatim: MetricFormat.percent(device.share)).font(.system(size: 12.5, weight: .bold)).monospacedDigit()
                }
                RangeBar(end: device.share, colors: [device.color, device.color])
                if device.levels.count > 1 {
                    Text(verbatim: device.levels.map { "\(String(localized: $0.part.title)) \(MetricFormat.percent(Double($0.value) / 100))" }
                        .joined(separator: "   ")).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                }
                if let readAt = device.readAt, -readAt.timeIntervalSinceNow > 20 * 60 {
                    Text("Relevé \(readAt.formatted(.relative(presentation: .numeric)))").font(.system(size: 10)).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}
