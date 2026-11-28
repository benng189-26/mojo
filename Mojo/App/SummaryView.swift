import SwiftUI
import MojoCore

/// After the wave (T12): before and after, where things went, what was
/// skipped or failed and why, and Undo with its confirmation.
struct SummaryView: View {
    @ObservedObject var sort: SortModel
    @ObservedObject var cleanUp: CleanUpModel
    @State private var confirmUndo = false

    private var skipped: [Stay] { sort.runs.flatMap(\.result.skipped) }
    private var failed: [FailedItem] { sort.runs.flatMap(\.result.failed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("All tidy!").font(.largeTitle.bold())
            HStack(spacing: 24) {
                Count(title: "Loose files before", value: sort.looseBefore)
                Image(systemName: "arrow.right").font(.title).accessibilityHidden(true)
                Count(title: "Loose files now", value: sort.looseAfter)
            }

            List {
                Section("Moved \(Words.files(sort.movedCount))") {
                    ForEach(sort.countsByFolder, id: \.name) { item in
                        Label("\(item.name): \(Words.files(item.count))", systemImage: "folder")
                    }
                }
                if !skipped.isEmpty {
                    Section("Left where they were (\(skipped.count))") {
                        ForEach(skipped, id: \.url) { stay in
                            VStack(alignment: .leading) {
                                Text(stay.url.lastPathComponent)
                                Text(stay.reason.explanation).font(.caption).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
                if !failed.isEmpty {
                    Section("Could not move (\(failed.count))") {
                        ForEach(failed, id: \.url) { item in
                            VStack(alignment: .leading) {
                                Text(item.url.lastPathComponent)
                                Text(item.message).font(.caption).foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }

            HStack {
                Button("Undo…") { confirmUndo = true }
                    .disabled(sort.working || sort.runs.isEmpty)
                Spacer()
                Button("Start again") { sort.startAgain() }
                Button("Clean up next") {
                    sort.screen = .cleanUp
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .sheet(isPresented: $confirmUndo) {
            UndoConfirm(sort: sort, isPresented: $confirmUndo)
        }
    }
}

private struct Count: View {
    let title: String
    let value: Int

    var body: some View {
        VStack(alignment: .leading) {
            Text("\(value)").font(.system(size: 40, weight: .bold))
            Text(title).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Undo this tidy?" with exactly what will happen, before anything changes.
private struct UndoConfirm: View {
    @ObservedObject var sort: SortModel
    @Binding var isPresented: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Undo this tidy?").font(.title2.bold())
            Text("\(Words.files(sort.movedCount)) will go back where they were.")
            if !sort.newFolderNames.isEmpty {
                Text("These new folders will be removed: \(sort.newFolderNames.joined(separator: ", ")).")
                Text("Only folders I made, and only if they are empty. A folder with anything new inside stays.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Undo") {
                    isPresented = false
                    sort.undoLastTidy()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 440)
    }
}

/// After Undo: what went back, and anything left behind with the reason
/// (T11 decision: a partial undo reports the files left behind).
struct UndoneView: View {
    @ObservedObject var sort: SortModel

    private var back: Int { sort.undoResults.reduce(0) { $0 + $1.result.moved.count } }
    private var leftBehind: [Stay] { sort.undoResults.flatMap(\.result.skipped) }
    private var failed: [FailedItem] { sort.undoResults.flatMap(\.result.failed) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Back as it was").font(.largeTitle.bold())
            Text("\(Words.files(back)) went back where they were.")
            if !leftBehind.isEmpty || !failed.isEmpty {
                Text("Some things stayed where they are now:").font(.headline)
                List {
                    ForEach(leftBehind, id: \.url) { stay in
                        VStack(alignment: .leading) {
                            Text(stay.url.lastPathComponent)
                            Text(stay.reason.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    ForEach(failed, id: \.url) { item in
                        VStack(alignment: .leading) {
                            Text(item.url.lastPathComponent)
                            Text(item.message).font(.caption).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } else {
                Spacer()
            }
            HStack {
                Spacer()
                Button("Done") { sort.startAgain() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}
