import AppKit
import SwiftUI
import MojoCore

/// History (T18): search every file Mojo moved or sent to the Trash, Show in
/// Finder, Put back. Reads the move log; Put back goes through FileEngine.
struct HistoryView: View {
    let done: () -> Void
    @ObservedObject var folders: FoldersModel
    @State private var search = ""
    @State private var items: [HistoryItem] = []
    @State private var message: String?
    @State private var confirmClear = false
    @AppStorage("historyHiddenBefore") private var hiddenBefore: Double = 0

    private var history: History {
        History(logFolder: AppPaths.logs, hiddenBefore: hiddenBefore > 0 ? Date(timeIntervalSince1970: hiddenBefore) : nil)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("History").font(.largeTitle.bold())
            TextField("Search for a file name", text: $search)
                .textFieldStyle(.roundedBorder)
                .onChange(of: search) { _ in reload() }
            if items.isEmpty {
                Text(search.isEmpty ? "Mojo hasn't moved anything yet." : "No file named like that in Mojo's history.")
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                List(items) { item in
                    HistoryRow(item: item, show: { show(item) }, putBack: { putBack(item) })
                }
            }
            if let message {
                ProblemBar(text: message) { self.message = nil }
            }
            HStack {
                Button("Back", action: done).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Clear history…") { confirmClear = true }
                    .disabled(items.isEmpty && search.isEmpty)
            }
        }
        .onAppear(perform: reload)
        .confirmationDialog("Clear history?", isPresented: $confirmClear) {
            Button("Clear history") {
                hiddenBefore = Date().timeIntervalSince1970
                reload()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Mojo will stop showing these lines. Your files stay where they are, and Mojo keeps its record so a tidy can still be undone.")
        }
    }

    private func reload() {
        items = (try? history.items(matching: search)) ?? []
    }

    private func show(_ item: HistoryItem) {
        let place = item.state == .putBack ? item.from : item.to
        guard let place else { return }
        if FileManager.default.fileExists(atPath: place.path) {
            NSWorkspace.shared.activateFileViewerSelecting([place])
        } else {
            message = "\(item.name) is no longer at \(place.deletingLastPathComponent().path). It may have been moved since."
        }
    }

    private func putBack(_ item: HistoryItem) {
        guard let from = item.from, let saved = folders.readyFolders.first(where: {
            from.standardizedFileURL.path.hasPrefix(URL(fileURLWithPath: $0.path).standardizedFileURL.path + "/")
        }) else {
            message = "Choose the folder \(item.name) came from again first, so Mojo may open it."
            return
        }
        let id = item.id
        Task.detached(priority: .userInitiated) {
            let access = FolderAccess(store: DefaultsFolderStore())
            let engine = FileEngine(logFolder: AppPaths.logs)
            let text: String
            do {
                let result = try access.withAccess(to: saved) { _ in try engine.putBack(entryID: id) }
                if !result.moved.isEmpty {
                    text = "\(item.name) is back where it was."
                } else if let stay = result.skipped.first {
                    text = "\(item.name): \(stay.reason.explanation)"
                } else if let failed = result.failed.first {
                    text = "\(item.name): \(failed.message) If it is in the Trash, use Finder's Put Back."
                } else {
                    text = "\(item.name) was already back."
                }
            } catch {
                text = "Mojo couldn't put \(item.name) back."
            }
            await MainActor.run {
                message = text
                reload()
            }
        }
    }
}

private struct HistoryRow: View {
    let item: HistoryItem
    let show: () -> Void
    let putBack: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).bold()
                Text(where_).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Show in Finder", action: show)
            if item.state != .putBack {
                Button("Put back", action: putBack)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var where_: String {
        switch item.state {
        case .movedByMojo: return "Moved to \(item.to?.deletingLastPathComponent().path ?? "")"
        case .inTrash: return "In the Trash. It came from \(item.from?.deletingLastPathComponent().path ?? "")"
        case .putBack: return "Put back in \(item.from?.deletingLastPathComponent().path ?? "")"
        }
    }
}
