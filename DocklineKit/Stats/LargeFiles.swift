import AppKit
import SwiftUI

/// The biggest files of the home folder, from Spotlight's index: no folder is opened, so macOS asks for no permission.
struct LargeFiles: View {
    @State private var files: [LargeFile]?
    @State private var hasFailed = false
    @State private var reading = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Fichiers volumineux").font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Button { reading += 1 } label: {
                    Image(systemName: "arrow.clockwise").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary).frame(width: 16, height: 20)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(Text("Chercher à nouveau")).help(Text("Chercher à nouveau"))
            }
            if let files, !files.isEmpty {
                ForEach(files) { row($0) }
            } else {
                Group {
                    if hasFailed { Text("Spotlight n’a pas répondu") } else if files == nil { ProgressView().controlSize(.small) } else {
                        Text("Aucun fichier de plus de 100 Mo")
                    }
                }
                    .font(.system(size: 10.5)).foregroundStyle(.secondary).frame(maxWidth: .infinity).frame(height: 26)
            }
        }
        .padding(.top, 2)
        .task(id: reading) {
            files = nil
            hasFailed = false
            let found = await LargeFile.read()
            guard !Task.isCancelled else { return }
            files = found
            hasFailed = found == nil
        }
    }

    private func row(_ file: LargeFile) -> some View {
        Button { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: file.path)]) } label: {
            HStack(spacing: 8) {
                Text(verbatim: file.name).font(.system(size: 11.5, weight: .semibold)).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(verbatim: MetricFormat.bytes(file.size)).font(.system(size: 11, weight: .semibold, design: .monospaced))
            }
            .lineLimit(1).frame(height: 26).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(Text("Montrer dans le Finder : \(file.path)"))
    }
}

nonisolated struct LargeFile: Identifiable, Equatable, Sendable {
    let path: String
    let size: Double

    var id: String { path }
    var name: String { path.split(separator: "/").last.map(String.init) ?? path }

    /// Nil when Spotlight cannot answer.
    static func read() async -> [LargeFile]? {
        let query = "kMDItemPhysicalSize > 100000000"
        guard let output = await ProcessOutput.read("/usr/bin/mdfind", ["-onlyin", NSHomeDirectory(), "-attr", "kMDItemPhysicalSize", query]) else { return nil }
        return Array(parse(output).prefix(8))
    }

    /// The room taken on the disk: a virtual machine announces far more than it fills. Lines of `/path/to a file   kMDItemPhysicalSize = 123`, the biggest first.
    static func parse(_ data: Data) -> [LargeFile] {
        String(decoding: data, as: UTF8.self).split(separator: "\n").compactMap { line in
            guard let mark = line.range(of: "   kMDItemPhysicalSize = ", options: .backwards), let size = Double(line[mark.upperBound...]) else { return nil }
            return LargeFile(path: String(line[..<mark.lowerBound]), size: size)
        }
        .sorted { $0.size > $1.size }
    }
}
