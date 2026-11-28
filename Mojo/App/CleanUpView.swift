import AppKit
import SwiftUI
import MojoCore

/// Clean up limits the user can change (T16 defaults chosen by Claude on
/// Ben's behalf: installers older than 30 days, files of 1 GB or more).
enum CleanUpSettings {
    static let installerDaysKey = "cleanUpInstallerDays"
    static let largeBytesKey = "cleanUpLargeBytes"
    static let installerChoices = [7, 30, 90, 365]
    static let largeChoices: [Int64] = [100_000_000, 500_000_000, 1_000_000_000, 5_000_000_000]

    static var limits: CleanUpLimits {
        let defaults = UserDefaults.standard
        let days = defaults.object(forKey: installerDaysKey) as? Int ?? 30
        let bytes = (defaults.object(forKey: largeBytesKey) as? NSNumber)?.int64Value ?? 1_000_000_000
        return CleanUpLimits(installerAgeDays: days, largeFileBytes: bytes)
    }
}

struct FolderCleanUp: Identifiable, Sendable {
    let saved: SavedFolder
    let list: CleanUpList
    var id: UUID { saved.id }
}

/// The Clean up flow (T17): look, suggestions with nothing ticked, confirm,
/// Trash, cleaned. Every file change goes through FileEngine.trash.
@MainActor
final class CleanUpModel: ObservableObject {
    enum Step { case intro, looking, list, trashing, cleaned }

    @Published var step: Step = .intro
    @Published var lists: [FolderCleanUp] = []
    @Published var ticked: Set<URL> = []
    @Published var results: [FolderRun] = []
    @Published var problem: String?

    let folders: FoldersModel
    private var cancelFlag = CancelFlag()

    init(folders: FoldersModel) { self.folders = folders }

    var suggestionCount: Int { lists.reduce(0) { $0 + $1.list.suggestions.count } }
    var upTo: Int64 { lists.reduce(0) { $0 + $1.list.upTo(ticked) } }
    var tickedCount: Int { lists.reduce(0) { total, item in total + item.list.suggestions.filter { ticked.contains($0.id) }.count } }

    /// Sizes of what went to the Trash: "ready to free" until the user
    /// empties the Trash. Mojo never empties it.
    var readyToFree: Int64 {
        let sizes = Dictionary(lists.flatMap(\.list.suggestions).map { ($0.id, $0.size) }, uniquingKeysWith: { a, _ in a })
        return results.flatMap(\.result.moved).reduce(0) { $0 + (sizes[$1.from] ?? 0) }
    }

    func reset() {
        lists = []
        ticked = []
        results = []
        problem = nil
        step = .intro
    }

    /// Read only: lists folders and compares file contents.
    func look() {
        let ready = folders.readyFolders
        guard !ready.isEmpty else {
            problem = "Choose a folder first, under Where should I look."
            return
        }
        step = .looking
        problem = nil
        ticked = []
        let flag = CancelFlag()
        cancelFlag = flag
        let limits = CleanUpSettings.limits
        Task.detached(priority: .userInitiated) { [weak self] in
            let access = FolderAccess(store: DefaultsFolderStore())
            let history = History(logFolder: AppPaths.logs)
            let finder = CleanUpFinder(limits: limits)
            var found: [FolderCleanUp] = []
            var unreadable: [String] = []
            for saved in ready {
                do {
                    let list = try access.withAccess(to: saved) { url -> CleanUpList in
                        let made = (try? history.foldersMade(in: url)) ?? []
                        return try finder.find(in: url, mojoFolders: made, isCancelled: { flag.isCancelled })
                    }
                    found.append(FolderCleanUp(saved: saved, list: list))
                } catch MojoError.cancelled {
                    return
                } catch {
                    unreadable.append(saved.name)
                }
            }
            await MainActor.run {
                guard let self, !flag.isCancelled else { return }
                self.lists = found
                if !unreadable.isEmpty {
                    self.problem = "Mojo couldn't read \(unreadable.joined(separator: ", "))."
                }
                self.step = .list
            }
        }
    }

    func cancelLooking() {
        cancelFlag.cancel()
        step = .intro
    }

    func toggle(_ suggestion: Suggestion) {
        if ticked.contains(suggestion.id) { ticked.remove(suggestion.id) } else { ticked.insert(suggestion.id) }
    }

    /// The user confirmed. The Approval is made here, for exactly what is ticked.
    func trash() {
        let jobs = lists.map { item -> (saved: SavedFolder, plan: Plan, items: [FileFacts]) in
            let plan = CleanUpFinder(limits: CleanUpSettings.limits).trashPlan(item.list, ticked: ticked)
            let items = item.list.suggestions.filter { ticked.contains($0.id) }.map(\.facts)
            return (item.saved, plan, items)
        }.filter { !$0.items.isEmpty }
        guard !jobs.isEmpty else { return }
        let approved = jobs.map { (saved: $0.saved, plan: $0.plan, items: $0.items, approval: Approval(approving: $0.plan)) }
        step = .trashing
        Task.detached(priority: .userInitiated) { [weak self] in
            let access = FolderAccess(store: DefaultsFolderStore())
            let engine = FileEngine(logFolder: AppPaths.logs)
            var done: [FolderRun] = []
            var trouble: [String] = []
            for job in approved {
                do {
                    let result = try access.withAccess(to: job.saved) { _ in
                        try engine.trash(job.items, approval: job.approval, plan: job.plan)
                    }
                    done.append(FolderRun(saved: job.saved, result: result, looseBefore: 0))
                } catch {
                    trouble.append(job.saved.name)
                }
            }
            // Let the drift into the Trash show for a moment (T17).
            try? await Task.sleep(nanoseconds: 900_000_000)
            await MainActor.run {
                guard let self else { return }
                self.results = done
                if !trouble.isEmpty {
                    self.problem = "Nothing went to the Trash from \(trouble.joined(separator: ", "))."
                }
                self.step = .cleaned
            }
        }
    }

    func undo() {
        let targets = results
        Task.detached(priority: .userInitiated) { [weak self] in
            let access = FolderAccess(store: DefaultsFolderStore())
            let engine = FileEngine(logFolder: AppPaths.logs)
            var back = 0
            var left = 0
            for run in targets {
                if let result = try? access.withAccess(to: run.saved, { _ in try engine.undo(runID: run.result.runID) }) {
                    back += result.moved.count
                    left += result.skipped.count + result.failed.count
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.problem = left == 0
                    ? "\(Words.files(back)) came back from the Trash."
                    : "\(Words.files(back)) came back. \(Words.files(left)) could not, so use Finder's Put Back in the Trash."
                self.reset()
            }
        }
    }
}

struct CleanUpView: View {
    @ObservedObject var model: CleanUpModel
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.step {
            case .intro: intro
            case .looking: LookingView(text: "Looking only. Nothing moves yet.", cancel: model.cancelLooking)
            case .list: SuggestionList(model: model, back: { model.reset(); done() })
            case .trashing: Trashing(count: model.tickedCount)
            case .cleaned: cleaned
            }
            if let problem = model.problem {
                ProblemBar(text: problem) { model.problem = nil }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Clean up").font(.largeTitle.bold())
            Text("I'll look for old installers, exact duplicates and very large files in the folders you chose. You pick what goes to the Trash. Nothing is ticked for you.")
                .fixedSize(horizontal: false, vertical: true)
            CleanUpLimitsForm()
            Spacer()
            HStack {
                Button("Back", action: done).keyboardShortcut(.cancelAction)
                Spacer()
                Button("Look for clean up") { model.look() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var cleaned: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Cleaned").font(.largeTitle.bold())
            Text("\(Words.files(model.results.reduce(0) { $0 + $1.result.moved.count })) went to the Trash.")
            HStack(alignment: .firstTextBaseline) {
                Text(Words.bytes(model.readyToFree)).font(.system(size: 36, weight: .bold))
                Text("ready to free").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Text("Space is freed when you empty the Trash. Mojo never empties it, so until then you can still get these files back.")
                .fixedSize(horizontal: false, vertical: true)
            let skipped = model.results.flatMap(\.result.skipped)
            let failed = model.results.flatMap(\.result.failed)
            if !skipped.isEmpty || !failed.isEmpty {
                List {
                    ForEach(skipped, id: \.url) { stay in
                        VStack(alignment: .leading) {
                            Text(stay.url.lastPathComponent)
                            Text(stay.reason.explanation).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    ForEach(failed, id: \.url) { item in
                        VStack(alignment: .leading) {
                            Text(item.url.lastPathComponent)
                            Text(item.message).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                Spacer()
            }
            HStack {
                Button("Put them back") { model.undo() }
                Spacer()
                Button("Done") { model.reset(); done() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }
}

struct CleanUpLimitsForm: View {
    @AppStorage(CleanUpSettings.installerDaysKey) private var installerDays = 30
    @AppStorage(CleanUpSettings.largeBytesKey) private var largeBytes = 1_000_000_000

    var body: some View {
        Form {
            Picker("Old installers: unchanged for", selection: $installerDays) {
                ForEach(CleanUpSettings.installerChoices, id: \.self) { Text("\($0) days").tag($0) }
            }
            Picker("Large files: at least", selection: $largeBytes) {
                ForEach(CleanUpSettings.largeChoices, id: \.self) { Text(Words.bytes($0)).tag(Int($0)) }
            }
        }
        .frame(maxWidth: 420)
    }
}

private struct SuggestionList: View {
    @ObservedObject var model: CleanUpModel
    let back: () -> Void
    @State private var confirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Clean up suggestions").font(.largeTitle.bold())
            Text("Nothing is ticked. One copy of each duplicate always stays. Projects are never listed.")
                .foregroundStyle(.secondary)
            if model.suggestionCount == 0 {
                Text("Nothing to clean up. Everything here looks needed.").padding(.vertical)
                Spacer()
            } else {
                List {
                    ForEach(model.lists) { item in
                        if !item.list.suggestions.isEmpty {
                            Section(item.saved.name) {
                                ForEach(item.list.suggestions) { suggestion in
                                    SuggestionRow(suggestion: suggestion,
                                                  ticked: model.ticked.contains(suggestion.id),
                                                  toggle: { model.toggle(suggestion) })
                                }
                            }
                        }
                    }
                }
            }
            HStack {
                Button("Back", action: back).keyboardShortcut(.cancelAction)
                Spacer()
                Text("Up to \(Words.bytes(model.upTo))").foregroundStyle(.secondary)
                Button("Move to Trash (\(Words.files(model.tickedCount)))…") { confirming = true }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.tickedCount == 0)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .confirmationDialog("Move \(Words.files(model.tickedCount)) to the Trash?", isPresented: $confirming) {
            Button("Move to Trash") { model.trash() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Nothing is permanently deleted. You can still get these files back.")
        }
    }
}

private struct SuggestionRow: View {
    let suggestion: Suggestion
    let ticked: Bool
    let toggle: () -> Void

    var body: some View {
        HStack {
            Toggle(isOn: Binding(get: { ticked }, set: { _ in toggle() })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(suggestion.facts.name).lineLimit(1).truncationMode(.middle)
                    Text(why).font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.checkbox)
            Spacer()
            Text(Words.bytes(suggestion.size)).monospacedDigit().foregroundStyle(.secondary)
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([suggestion.facts.url])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Show in Finder")
            .accessibilityLabel("Show \(suggestion.facts.name) in Finder")
        }
        .accessibilityElement(children: .contain)
    }

    private var why: String {
        suggestion.reasons.map { reason in
            switch reason {
            case .duplicate(let kept): return "Same as \(kept.lastPathComponent), which stays"
            case .oldInstaller(let days): return "Installer, unchanged for \(days) days"
            case .largeFile: return "Large file"
            }
        }.joined(separator: ". ")
    }
}

/// Ticked files drift toward the Trash while FileEngine works (T17).
private struct Trashing: View {
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            ZStack {
                Image(systemName: "trash").font(.system(size: 64))
                if !reduceMotion {
                    ForEach(0..<min(5, count), id: \.self) { index in
                        Image(systemName: "doc.fill")
                            .foregroundStyle(.secondary)
                            .offset(x: drift ? 0 : CGFloat(index - 2) * 50, y: drift ? 0 : -120)
                            .opacity(drift ? 0 : 1)
                    }
                }
            }
            Text("Moving \(Words.files(count)) to the Trash…").font(.title3)
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .onAppear { withAnimation(.easeIn(duration: 0.8)) { drift = true } }
        .accessibilityElement(children: .combine)
    }
}
