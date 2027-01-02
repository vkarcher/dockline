import CoreGraphics
import Foundation

/// One of the widgets that can sit beside the Dock.
public nonisolated enum DockWidget: String, CaseIterable, Codable, Identifiable, Sendable {
    case weather, stats, calendar, batteries, music, vpn, appInstaller, scenes, atelier

    /// Drawn by the app that carries the kit, and away while it has none to draw.
    static let hosted: [DockWidget] = [.vpn, .appInstaller, .scenes, .atelier]

    public var id: Self { self }

    public var title: LocalizedStringResource {
        switch self {
        case .weather: "Météo"
        case .stats: "Mesures"
        case .calendar: "Calendrier"
        case .batteries: "Batteries"
        case .music: "Musique"
        case .vpn: "VPN"
        case .appInstaller: "Installer un IPA"
        case .scenes: "Scènes"
        case .atelier: "Atelier"
        }
    }

    public var symbol: String {
        switch self {
        case .weather: "cloud.sun"
        case .stats: "chart.xyaxis.line"
        case .calendar: "calendar"
        case .batteries: "battery.75percent"
        case .music: "music.note"
        case .vpn: "globe"
        case .appInstaller: "square.and.arrow.down"
        case .scenes: "theatermasks"
        case .atelier: "pencil.and.ruler"
        }
    }
}

/// How much a drawer shows: a glance, then everything, as pages.
nonisolated enum DrawerLevel: String, CaseIterable, Codable {
    case glance, full

    /// What a click on the widget leads to, nil when it closes the drawer. A drawer set to open in full skips the glance; the
    /// others go back and forth, as leaving them is enough to close them.
    static func afterClick(on current: DrawerLevel?, first: DrawerLevel, levels: [DrawerLevel]) -> DrawerLevel? {
        guard let current else { return levels.contains(first) ? first : levels.first }
        return first == .full || levels.count < 2 ? nil : current == .glance ? .full : .glance
    }
}

extension DockWidget {
    /// The hosted ones say everything at a glance, as do the batteries of a Mac that has none of its own.
    var levels: [DrawerLevel] { self == .batteries && !Self.hasBattery || Self.hosted.contains(self) ? [.glance] : DrawerLevel.allCases }
    private static let hasBattery = SystemSampler.battery() != nil
}

nonisolated enum DockSide: String, CaseIterable, Codable, Identifiable {
    case left, right

    var id: Self { self }
    var title: LocalizedStringResource { self == .left ? "Gauche" : "Droite" }
    var other: DockSide { self == .left ? .right : .left }
}

nonisolated enum DockWidgetForm: String, CaseIterable, Codable, Identifiable {
    case compact, full

    var id: Self { self }
    var title: LocalizedStringResource { self == .compact ? "Compacte" : "Complète" }
}

/// Where one widget sits; the order of the list is the order on screen, from left to right on each side.
nonisolated struct DockWidgetPlacement: Codable, Equatable, Identifiable {
    let widget: DockWidget
    var side: DockSide
    var form: DockWidgetForm
    var isShown = true

    var id: DockWidget { widget }

    static let standard: [DockWidgetPlacement] = [
        .init(widget: .calendar, side: .left, form: .compact),
        .init(widget: .stats, side: .left, form: .full),
        .init(widget: .weather, side: .left, form: .compact),
        .init(widget: .batteries, side: .right, form: .compact),
        .init(widget: .music, side: .right, form: .full),
    ]

    /// Not a standard one: it joins the others once an app brings it.
    static func hosted(_ widget: DockWidget, on side: DockSide = .right) -> DockWidgetPlacement { DockWidgetPlacement(widget: widget, side: side, form: .compact) }

    /// Saved placements completed with the widgets added since they were saved, each widget once.
    static func completed(_ saved: [DockWidgetPlacement]) -> [DockWidgetPlacement] {
        var seen: Set<DockWidget> = []
        return (saved + standard).filter { seen.insert($0.widget).inserted }
    }
}

nonisolated enum DockLayout {
    /// Full widgets that share a side fill it exactly, but for the rounding.
    private static let tolerance: CGFloat = 0.01

    /// The indices kept when items of these widths share a length: in order, skipping each one that no longer fits.
    static func fitting(_ widths: [CGFloat], spacing: CGFloat, into length: CGFloat) -> [Int] {
        var used: CGFloat = 0
        var kept: [Int] = []
        for (index, width) in widths.enumerated() {
            let next = used + (kept.isEmpty ? 0 : spacing) + width
            guard next <= length + tolerance else { continue }
            used = next
            kept.append(index)
        }
        return kept
    }

    /// Each side in its order; what no longer fits on its own side joins the end of the other when there is room.
    static func arranged(_ placements: [DockWidgetPlacement], lengths: [DockSide: CGFloat], spacing: CGFloat,
                         width: (DockWidgetPlacement) -> CGFloat) -> (laidOut: [DockSide: [DockWidgetPlacement]], leftOut: Set<DockWidget>) {
        var laidOut: [DockSide: [DockWidgetPlacement]] = [:]
        var homeless: [DockWidgetPlacement] = []
        for side in DockSide.allCases {
            let wanted = placements.filter { $0.side == side }
            let kept = fitting(wanted.map(width), spacing: spacing, into: lengths[side] ?? 0)
            laidOut[side] = kept.map { wanted[$0] }
            homeless += wanted.indices.filter { !kept.contains($0) }.map { wanted[$0] }
        }
        for placement in homeless {
            let side = placement.side.other, candidates = (laidOut[side] ?? []) + [placement]
            if fitting(candidates.map(width), spacing: spacing, into: lengths[side] ?? 0).count == candidates.count { laidOut[side] = candidates }
        }
        let placed = Set(laidOut.values.joined().map(\.widget))
        return (laidOut, Set(placements.map(\.widget)).subtracting(placed))
    }

    /// Whether a side has room for every widget placed there.
    static func holds(_ side: DockSide, _ placements: [DockWidgetPlacement], height: CGFloat, lengths: [DockSide: CGFloat]) -> Bool {
        DockBarSize(height: height, holding: placements, lengths: lengths).width(placements.filter { $0.side == side }) <= (lengths[side] ?? 0) + tolerance
    }

    /// `order` as the Dock can show it: the widget it moves, enlarges or brings back turns compact on a side short of room, or stays as it was.
    static func settled(_ order: [DockWidgetPlacement], changing widget: DockWidget, from current: [DockWidgetPlacement],
                        laidOut: ([DockWidgetPlacement]) -> [DockSide: [DockWidgetPlacement]]) -> (order: [DockWidgetPlacement], notice: RoomNotice?) {
        guard let old = current.first(where: { $0.widget == widget }), let index = order.firstIndex(where: { $0.widget == widget }) else { return (order, nil) }
        let new = order[index], needsRoom = new.side != old.side || new.form == .full && old.form == .compact || !old.isShown
        guard new.isShown, needsRoom else { return (order, nil) }
        let before = laidOut(current)
        /// It stands where it was put, and costs the others neither their side nor their size.
        func fits(_ order: [DockWidgetPlacement]) -> Bool {
            let after = laidOut(order)
            func keeps(_ other: DockWidgetPlacement, on side: DockSide) -> Bool {
                after[side]?.contains { $0.widget == other.widget && ($0.form == other.form || other.form == .compact) } == true
            }
            return after[new.side]?.contains(order[index]) == true && DockSide.allCases.allSatisfy { side in
                before[side, default: []].allSatisfy { $0.widget == widget || keeps($0, on: side) || keeps($0, on: $0.side) }
            }
        }
        if fits(order) { return (order, nil) }
        var smaller = order
        smaller[index].form = .compact
        return smaller != order && smaller != current && fits(smaller) ? (smaller, .compact(new.side)) : (current, .refused(new.side))
    }

    /// `current` with a widget nobody placed yet: on the side with fewer of them, else on the other, else hidden. It costs the others nothing.
    static func joined(_ current: [DockWidgetPlacement], by widget: DockWidget, isAvailable: (DockWidget) -> Bool,
                       laidOut: ([DockWidgetPlacement]) -> [DockSide: [DockWidgetPlacement]]) -> [DockWidgetPlacement] {
        let seen = current.filter { $0.isShown && isAvailable($0.widget) }, left = seen.count { $0.side == .left }
        let first: DockSide = left < seen.count - left ? .left : .right
        var hidden = DockWidgetPlacement.hosted(widget, on: first)
        hidden.isShown = false
        let orders = [first, first.other].map { current + [.hosted(widget, on: $0)] }
        return orders.first { settled($0, changing: widget, from: current + [hidden], laidOut: laidOut).notice == nil } ?? current + [hidden]
    }

    /// Rather than send a widget to the other side or lose it, the full ones turn compact, from the end of the side that is short of room.
    static func fitted(_ wanted: [DockWidgetPlacement], height: CGFloat, lengths: [DockSide: CGFloat])
        -> (size: DockBarSize, laidOut: [DockSide: [DockWidgetPlacement]], leftOut: Set<DockWidget>) {
        var placements = wanted
        while true {
            let short = DockSide.allCases.filter { !holds($0, placements, height: height, lengths: lengths) }
            if let last = placements.lastIndex(where: { $0.form == .full && short.contains($0.side) }) {
                placements[last].form = .compact
                continue
            }
            let size = DockBarSize(height: height, holding: placements, lengths: lengths)
            let (laidOut, leftOut) = arranged(placements, lengths: lengths, spacing: DockWidgetMetrics.spacing) { size.width($0.form) }
            return (size, laidOut, leftOut)
        }
    }
}
