import AppKit
import SwiftUI

struct RedactedExportView: View {
    let report: ReportSummary
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Export Redacted Summary", systemImage: "lock.doc")
                .font(.title2.weight(.semibold))
            Text("This CSV includes counts and standard labels across all pages and filters. It omits filenames, paths, personal rules, websites and error details.")
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                Text(verbatim: report.csv)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            Text("Detailed reports stay in your logs. Save the summary in a private folder unless you intend to share it.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if failed {
                Text("Couldn’t save this summary. Choose another writable folder.")
                    .foregroundStyle(.red)
            }
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Choose Folder and Save…") { save() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 560, height: 475)
    }

    private func save() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Save Summary"
        panel.message = "Choose where to save a new redacted CSV."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        do {
            let file = try report.write(to: folder)
            dismiss()
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            failed = true
        }
    }
}
