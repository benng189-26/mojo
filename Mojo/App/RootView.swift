import SwiftUI
import MojoCore

/// The main window: one screen at a time, as in the wireframe (T12).
struct RootView: View {
    @StateObject private var folders: FoldersModel
    @StateObject private var sort: SortModel
    @StateObject private var cleanUp: CleanUpModel

    @MainActor init() {
        let folders = FoldersModel()
        _folders = StateObject(wrappedValue: folders)
        _sort = StateObject(wrappedValue: SortModel(folders: folders))
        _cleanUp = StateObject(wrappedValue: CleanUpModel(folders: folders))
    }

    var body: some View {
        Group {
            switch sort.screen {
            case .meet: MeetView(sort: sort)
            case .choose: ChooseView(sort: sort, folders: folders)
            case .looking: LookingView(text: "Looking only. Nothing moves yet.", cancel: sort.cancelLooking)
            case .plan: PlanView(sort: sort)
            case .wave: WaveView(sort: sort)
            case .summary: SummaryView(sort: sort, cleanUp: cleanUp)
            case .undone: UndoneView(sort: sort)
            case .cleanUp: CleanUpView(model: cleanUp, done: { sort.screen = .meet })
            case .history: HistoryView(done: { sort.screen = .meet }, folders: folders)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .overlay(alignment: .bottom) {
            if let problem = sort.problem {
                ProblemBar(text: problem) { sort.problem = nil }
            }
        }
    }
}

/// A plain notice along the bottom. Never hides a choice the user must make.
struct ProblemBar: View {
    let text: String
    let close: () -> Void

    var body: some View {
        HStack {
            Image(systemName: "exclamationmark.triangle").accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button("OK", action: close)
        }
        .padding(12)
        .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        .padding(16)
        .accessibilityElement(children: .combine)
    }
}

// MARK: Meet

/// First screen: what Mojo sorts, what it leaves alone, and its promises.
struct MeetView: View {
    @ObservedObject var sort: SortModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Hi, I'm Mojo.").font(.largeTitle.bold())
                Text("I tidy loose files into folders. You see the plan first, and you can undo it.")
                    .font(.title3).foregroundStyle(.secondary)

                ForEach(sort.interrupted) { run in
                    InterruptedBanner(run: run, undo: { sort.undoInterrupted(run) }, keep: { sort.keepInterrupted(run) })
                }

                HStack(alignment: .top, spacing: 20) {
                    Column(title: "I sort loose files", lines: FileCategory.allCases.map { (symbol: $0.symbol, text: $0.folderName) })
                    Column(title: "I leave alone", lines: [
                        ("gearshape", "System files and apps"),
                        ("hammer", "Project folders, whole"),
                        ("folder", "Folders you already have"),
                        ("eye.slash", "Hidden files"),
                        ("questionmark.circle", "Types I do not know"),
                    ])
                    Column(title: "Every time", lines: [
                        ("list.bullet.clipboard", "You see the plan first"),
                        ("trash.slash", "Nothing is deleted for good"),
                        ("doc.on.doc", "Nothing is overwritten"),
                        ("arrow.uturn.backward", "You can undo a tidy"),
                        ("hand.raised", "Only you empty the Trash"),
                    ])
                }

                HStack(spacing: 12) {
                    Button("Sort my files") { sort.startSort() }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.defaultAction)
                    Button("Clean up") { sort.screen = .cleanUp }
                        .controlSize(.large)
                    Button("History") { sort.screen = .history }
                        .controlSize(.large)
                    Spacer()
                    Button("Where should I look?") { sort.screen = .choose }
                }
            }
        }
    }
}

private struct Column: View {
    let title: String
    let lines: [(symbol: String, text: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline)
            ForEach(lines, id: \.text) { line in
                Label(line.text, systemImage: line.symbol)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

/// T10 decision: after a crash Mojo reports, and never moves a file again on its own.
private struct InterruptedBanner: View {
    let run: InterruptedRun
    let undo: () -> Void
    let keep: () -> Void
    @State private var asking = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("A tidy of \(run.folderName) stopped partway.").font(.headline)
            Text("\(Words.files(run.moved)) had moved when Mojo stopped. You can put them back, or keep them where they are.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Put them back…") { asking = true }
                Button("Keep as it is", action: keep)
            }
        }
        .padding(14)
        .background(.yellow.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
        .confirmationDialog("Put back what this tidy moved?", isPresented: $asking) {
            Button("Put back", action: undo)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only folders Mojo made, and only if they are empty, are removed.")
        }
    }
}

// MARK: Choose

struct ChooseView: View {
    @ObservedObject var sort: SortModel
    @ObservedObject var folders: FoldersModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            FoldersView(model: folders)
            HStack {
                Button("Back") { sort.screen = .meet }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Look in \(Words.folders(folders.readyFolders.count))") { sort.look() }
                    .buttonStyle(.borderedProminent)
                    .disabled(folders.readyFolders.isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

// MARK: Looking

/// Shown while Mojo reads. Cancel (or Escape) stops it; nothing has changed.
struct LookingView: View {
    let text: String
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            ProgressView().controlSize(.large)
            Text(text).font(.title3)
            Button("Skip", action: cancel)
                .keyboardShortcut(.cancelAction)
                .help("Stops looking. Nothing has changed.")
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}
