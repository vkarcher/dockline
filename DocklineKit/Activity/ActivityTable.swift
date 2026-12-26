import AppKit
import SwiftUI

/// The apps, each with its processes folded in. A click on a column sorts; the chosen row can be asked to quit.
struct ActivityTable: View {
    let usages: AppUsages
    let page: StatsPage
    let query: String
    @State private var order: [KeyPathComparator<AppUsage>]
    @State private var selection: String?
    @State private var opened: Set<String> = []
    @State private var quitting: AppUsage?
    /// The apps that have used the network since the page opened: a row that went quiet stays where it was looked for.
    @State private var talkers: Set<String> = []

    init(usages: AppUsages, page: StatsPage, query: String) {
        (self.usages, self.page, self.query) = (usages, page, query)
        _order = State(initialValue: Self.order(of: page))
    }

    private static func order(of page: StatsPage) -> [KeyPathComparator<AppUsage>] {
        switch page {
        case .memory: [KeyPathComparator(\AppUsage.memory, order: .reverse)]
        case .network: [KeyPathComparator(\AppUsage.down, order: .reverse)]
        default: [KeyPathComparator(\AppUsage.cpu, order: .reverse)]
        }
    }

    var body: some View {
        let rows = rows
        Group {
            switch usages.state {
            case .failed: note("Les apps n’ont pas pu être lues. Nouvel essai dans 3 s.")
            case .reading,
                 .ready where page == .network && !usages.hasNetwork: ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
            case .ready where rows.isEmpty: note(page == .network && query.isEmpty ? "Aucune app n’échange de données" : "Aucune app")
            case .ready: if page == .network { network(rows) } else { general(rows) }
            }
        }
        .onChange(of: usages.all, initial: true) {
            if page == .network, usages.hasNetwork { talkers.formUnion(usages.all.lazy.filter { ($0.down ?? 0) + ($0.up ?? 0) > 0 }.map(\.id)) }
        }
        // The table stays from one page to the next: a new one would freeze the slide of the tabs.
        .onChange(of: page) { order = Self.order(of: page) }
        .confirmationDialog(quitting.map(question) ?? Text(verbatim: ""), isPresented: Binding { quitting != nil } set: { if !$0 { quitting = nil } }, presenting: quitting) { usage in
            Button { usages.quit(usage) } label: { usage.quitTitle }
            Button("Forcer à quitter", role: .destructive) { usages.quit(usage, force: true) }
            Button("Annuler", role: .cancel) {}
        } message: { _ in Text("Forcer ferme tout de suite : le travail non enregistré est perdu.") }
    }

    private var rows: [AppUsage] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return usages.all.filter { (page != .network || $0.down != nil && (!query.isEmpty || talkers.contains($0.id))) && (query.isEmpty || $0.name.localizedStandardContains(query)) }.sorted(using: sorting)
    }

    /// A name breaks ties, so idle rows do not swap places. Compared by its bytes: the language's order took most of the page's time.
    private var sorting: [KeyPathComparator<AppUsage>] { order + [KeyPathComparator(\.name, comparator: String.StandardComparator.lexical)] }

    private func general(_ rows: [AppUsage]) -> some View {
        let busiest = rows.compactMap(\.cpu).max() ?? 0, largest = rows.map(\.memory).max() ?? 0
        return Table(of: AppUsage.self, selection: $selection, sortOrder: $order) {
            TableColumn("App", sortUsing: KeyPathComparator(\AppUsage.name, comparator: .localizedStandard)) { name($0) }.width(min: 180, ideal: 320)
            TableColumn("Processeur", sortUsing: KeyPathComparator(\AppUsage.cpu, order: .reverse)) { usage in
                figure(usage.cpuText, share(usage.cpu, of: busiest), .cpu, usage)
            }.width(min: 110, ideal: 130)
            TableColumn("Mémoire", sortUsing: KeyPathComparator(\AppUsage.memory, order: .reverse)) { usage in
                figure(usage.memoryText, share(usage.memory, of: largest), .memory, usage)
            }.width(min: 110, ideal: 130)
            TableColumn("Processus", sortUsing: KeyPathComparator(\AppUsage.processes.count, order: .reverse)) { usage in
                Text(verbatim: usage.isPart ? "PID \(usage.processes.first?.pid ?? 0)" : "\(usage.processes.count)").foregroundStyle(.secondary).monospacedDigit()
            }.width(min: 70, ideal: 80)
            TableColumn(Text(verbatim: "")) { quitButton($0) }.width(74)
        } rows: { tableRows(rows) }
        .modifier(ActivityTableStyle())
    }

    private func network(_ rows: [AppUsage]) -> some View {
        let largest = rows.flatMap { [$0.down ?? 0, $0.up ?? 0] }.max() ?? 0
        return Table(of: AppUsage.self, selection: $selection, sortOrder: $order) {
            TableColumn("App", sortUsing: KeyPathComparator(\AppUsage.name, comparator: .localizedStandard)) { name($0) }.width(min: 180, ideal: 320)
            TableColumn("Réception", sortUsing: KeyPathComparator(\AppUsage.down, order: .reverse)) { usage in
                figure(MetricFormat.rate(usage.down ?? 0), share(usage.down, of: largest), .down, usage)
            }.width(min: 130, ideal: 160)
            TableColumn("Envoi", sortUsing: KeyPathComparator(\AppUsage.up, order: .reverse)) { usage in
                figure(MetricFormat.rate(usage.up ?? 0), share(usage.up, of: largest), .up, usage)
            }.width(min: 130, ideal: 160)
            TableColumn(Text(verbatim: "")) { quitButton($0) }.width(74)
        } rows: { ForEach(rows) { TableRow($0) } }
        .modifier(ActivityTableStyle())
    }

    private func tableRows(_ rows: [AppUsage]) -> some TableRowContent<AppUsage> {
        ForEach(rows) { usage in
            if usage.processes.count > 1 {
                DisclosureTableRow(usage, isExpanded: Binding { opened.contains(usage.id) } set: { if $0 { opened.insert(usage.id) } else { opened.remove(usage.id) } }) {
                    // Their processes are looked up only once unfolded.
                    ForEach(opened.contains(usage.id) ? (usage.parts ?? []).sorted(using: sorting) : []) { TableRow($0) }
                }
            } else {
                TableRow(usage)
            }
        }
    }

    private func question(_ usage: AppUsage) -> Text {
        usage.isGroup ? Text("Quitter les \(usage.processes.count) processus \(usage.name) ?") : Text("Quitter \(usage.name) ?")
    }

    private func share(_ value: Double?, of largest: Double) -> Double { largest > 0 ? (value ?? 0) / largest : 0 }

    private func name(_ usage: AppUsage) -> some View {
        HStack(spacing: 7) {
            if !usage.isPart { ActivityIcon(usage: usage) }
            Text(verbatim: usage.name).truncationMode(.middle).foregroundStyle(usage.isPart ? .secondary : .primary)
        }
        .lineLimit(1)
        .padding(.leading, usage.isPart ? 24 : 0)
        .help(Text(verbatim: usage.isPart ? usage.processes.first?.program ?? "" : usage.id))
    }

    private func figure(_ text: String, _ share: Double, _ field: StatsRecord.Field, _ usage: AppUsage) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: text).monospacedDigit().lineLimit(1).frame(width: 66, alignment: .trailing)
            if !usage.isPart {
                RangeBar(end: share, colors: [field.tint, field.tint]).opacity(0.85)
            }
        }
    }

    @ViewBuilder private func quitButton(_ usage: AppUsage) -> some View {
        if selection == usage.id, usage.canQuit { Button("Quitter…") { quitting = usage }.buttonBorderShape(.capsule).controlSize(.small).accessibilityLabel(Text("Quitter \(usage.name)")) }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct ActivityTableStyle: ViewModifier {
    func body(content: Content) -> some View { content.scrollContentBackground(.hidden).alternatingRowBackgrounds(.disabled) }
}

private struct ActivityIcon: View {
    let usage: AppUsage
    /// The Finder draws them slowly, and the list comes back every three seconds.
    private static var icons: [String: NSImage] = [:]

    var body: some View {
        Group {
            if usage.isApp { Image(nsImage: icon).resizable() } else {
                Image(systemName: usage.id.hasPrefix("/System/") || usage.id.hasPrefix("/usr/") ? "gearshape" : "terminal").foregroundStyle(.secondary)
            }
        }
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
    }

    private var icon: NSImage {
        if let icon = Self.icons[usage.id] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: usage.id)
        Self.icons[usage.id] = icon
        return icon
    }
}
