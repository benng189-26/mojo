import Foundation
import MojoCore

/// Where Mojo keeps its own files: the move log, inside the app's container.
/// Nothing Mojo keeps is written into the user's folders.
enum AppPaths {
    static var support: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Mojo", isDirectory: true)
    }
    static var logs: URL { support.appendingPathComponent("Logs", isDirectory: true) }
}

/// A Cancel button the background scan can check.
final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
    func cancel() { lock.lock(); value = true; lock.unlock() }
}

/// One chosen folder's plan: what Mojo found, and the user's changes.
struct FolderPlan: Identifiable, Sendable {
    let saved: SavedFolder
    let original: Plan
    var unticked: Set<URL> = []
    var retargeted: [URL: FileCategory] = [:]
    var id: UUID { saved.id }

    /// The plan as the user has it now. Any change makes a new hash, so the
    /// Approval is only ever made from this, when the wand is pressed.
    var current: Plan {
        let planner = Planner()
        var plan = original
        for (source, category) in retargeted { plan = planner.retargeting(source, to: category, in: plan) }
        return planner.unticking(unticked, from: plan)
    }

    /// Top-level items that are files, not folders: the "before" count.
    var looseCount: Int {
        original.moves.count + original.stays.filter { $0.reason != .existingFolder }.count
    }
}

/// What one tidy did in one folder.
struct FolderRun: Identifiable, Sendable {
    let saved: SavedFolder
    let result: RunResult
    let looseBefore: Int
    var id: UUID { result.runID }
}

/// A tidy that stopped partway (quit, crash, unplugged drive), found on launch.
struct InterruptedRun: Identifiable {
    let id: UUID
    let saved: SavedFolder?
    let folderName: String
    let moved: Int
}

/// The Sort flow (T12): look, plan, wave, summary, undo. Every file change
/// goes through MojoCore's FileEngine, inside the folder's own access.
@MainActor
final class SortModel: ObservableObject {
    enum Screen { case meet, choose, looking, plan, wave, summary, undone, cleanUp, history }

    @Published var screen: Screen = .meet
    @Published var plans: [FolderPlan] = []
    @Published var runs: [FolderRun] = []
    @Published var undoResults: [FolderRun] = []
    @Published var interrupted: [InterruptedRun] = []
    @Published var problem: String?
    @Published var working = false

    let folders: FoldersModel
    private var cancelFlag = CancelFlag()
    private static let tidiedKey = "hasTidied"
    private static let seenInterruptedKey = "seenInterruptedRuns"

    init(folders: FoldersModel) {
        self.folders = folders
        findInterruptedRuns()
    }

    // MARK: Look

    func startSort() {
        problem = nil
        folders.refresh()
        screen = folders.readyFolders.isEmpty ? .choose : .looking
        if screen == .looking { look() }
    }

    /// Scan every ready folder in the background and build its plan.
    /// Reads only. Cancel stops it.
    func look() {
        let ready = folders.readyFolders
        guard !ready.isEmpty else { screen = .choose; return }
        screen = .looking
        problem = nil
        let flag = CancelFlag()
        cancelFlag = flag
        let firstRun = !UserDefaults.standard.bool(forKey: Self.tidiedKey)
        let subfolders = ImageSubfolders(rawValue: UserDefaults.standard.string(forKey: "imageSubfolders") ?? "") ?? .off
        Task.detached(priority: .userInitiated) { [weak self] in
            let access = FolderAccess(store: DefaultsFolderStore())
            var made: [FolderPlan] = []
            var unreadable: [String] = []
            for saved in ready {
                do {
                    let plan = try access.withAccess(to: saved) { url -> Plan in
                        let items = try FolderScanner().scan(folder: url, isCancelled: { flag.isCancelled })
                        let plan = try Planner().plan(folder: url, items: items,
                                                      isSynced: SortModel.isSynced(url), isFirstRun: firstRun)
                        // T19: read photo details only when the user turned subfolders on.
                        return Planner().addingImageSubfolders(subfolders, to: plan, details: PhotoDetails.read)
                    }
                    made.append(FolderPlan(saved: saved, original: plan))
                } catch MojoError.cancelled {
                    await MainActor.run { self?.screen = .meet }
                    return
                } catch {
                    unreadable.append(saved.name)
                }
            }
            await MainActor.run {
                guard let self, !flag.isCancelled else { return }
                self.plans = made
                if !unreadable.isEmpty {
                    self.problem = "Mojo couldn't read \(unreadable.joined(separator: ", ")). Choose it again under Where should I look."
                }
                self.screen = made.isEmpty ? .choose : .plan
            }
        }
    }

    func cancelLooking() {
        cancelFlag.cancel()
        screen = .meet
    }

    nonisolated static func isSynced(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isUbiquitousItemKey])
        return values?.isUbiquitousItem == true || url.path.contains("/Library/Mobile Documents/")
    }

    // MARK: Plan changes

    func isTicked(_ move: PlannedMove, in plan: FolderPlan) -> Bool {
        !plan.unticked.contains(move.source)
    }

    func toggle(_ move: PlannedMove, in planID: UUID) {
        guard let index = plans.firstIndex(where: { $0.id == planID }) else { return }
        if plans[index].unticked.contains(move.source) {
            plans[index].unticked.remove(move.source)
        } else {
            plans[index].unticked.insert(move.source)
        }
    }

    func category(of move: PlannedMove, in plan: FolderPlan) -> FileCategory {
        plan.retargeted[move.source] ?? move.category
    }

    func retarget(_ move: PlannedMove, to category: FileCategory, in planID: UUID) {
        guard let index = plans.firstIndex(where: { $0.id == planID }) else { return }
        plans[index].retargeted[move.source] = category == move.category ? nil : category
    }

    var tickedCount: Int { plans.reduce(0) { $0 + $1.current.moves.count } }

    // MARK: Wave

    /// The user pressed the wand. This is the only place an Approval is made,
    /// for exactly the plans on screen. The files move first; the animation
    /// then shows what really happened.
    func wave() {
        guard tickedCount > 0, !working else { return }
        let finals = plans.map { (saved: $0.saved, plan: $0.current, loose: $0.looseCount) }
        let approved = finals.map { (saved: $0.saved, plan: $0.plan, approval: Approval(approving: $0.plan), loose: $0.loose) }
        working = true
        problem = nil
        Task.detached(priority: .userInitiated) { [weak self] in
            let access = FolderAccess(store: DefaultsFolderStore())
            let engine = FileEngine(logFolder: AppPaths.logs)
            var done: [FolderRun] = []
            var trouble: [String] = []
            for item in approved where !item.plan.moves.isEmpty {
                do {
                    let result = try access.withAccess(to: item.saved) { _ in
                        try engine.apply(item.plan, approval: item.approval)
                    }
                    done.append(FolderRun(saved: item.saved, result: result, looseBefore: item.loose))
                } catch {
                    trouble.append(item.saved.name)
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.working = false
                self.runs = done
                UserDefaults.standard.set(true, forKey: SortModel.tidiedKey)
                if !trouble.isEmpty {
                    self.problem = "Nothing moved in \(trouble.joined(separator: ", ")). Check the folder and try again."
                }
                self.screen = done.isEmpty ? .plan : .wave
                self.findInterruptedRuns()
            }
        }
    }

    func finishWave() { screen = .summary }

    var movedCount: Int { runs.reduce(0) { $0 + $1.result.moved.count } }
    var looseBefore: Int { runs.reduce(0) { $0 + $1.looseBefore } }
    var looseAfter: Int { max(0, looseBefore - movedCount) }

    /// Moved files per folder name, for the summary and the animation.
    var countsByFolder: [(name: String, count: Int)] {
        var counts: [String: Int] = [:]
        var order: [String] = []
        for run in runs {
            for item in run.result.moved {
                let name = item.to.deletingLastPathComponent().lastPathComponent
                if counts[name] == nil { order.append(name) }
                counts[name, default: 0] += 1
            }
        }
        return order.map { ($0, counts[$0] ?? 0) }
    }

    var newFolderNames: [String] {
        runs.flatMap { $0.result.foldersCreated.map(\.lastPathComponent) }
    }

    // MARK: Undo

    /// Undo the last tidy. The screen has already asked "Undo this tidy?".
    func undoLastTidy() {
        let targets = runs.map { (saved: $0.saved, runID: $0.result.runID, loose: $0.looseBefore) }
        undo(targets)
    }

    /// Undo an interrupted run found on launch, after the user confirmed.
    func undoInterrupted(_ run: InterruptedRun) {
        guard let saved = run.saved else {
            problem = "Choose \(run.folderName) again first, so Mojo may open it."
            return
        }
        undo([(saved: saved, runID: run.id, loose: 0)])
    }

    private func undo(_ targets: [(saved: SavedFolder, runID: UUID, loose: Int)]) {
        guard !working else { return }
        working = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let access = FolderAccess(store: DefaultsFolderStore())
            let engine = FileEngine(logFolder: AppPaths.logs)
            var done: [FolderRun] = []
            var trouble: [String] = []
            for target in targets {
                do {
                    let result = try access.withAccess(to: target.saved) { _ in try engine.undo(runID: target.runID) }
                    done.append(FolderRun(saved: target.saved, result: result, looseBefore: target.loose))
                } catch {
                    trouble.append(target.saved.name)
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.working = false
                self.undoResults = done
                if !trouble.isEmpty {
                    self.problem = "Mojo couldn't open \(trouble.joined(separator: ", ")) to undo. Choose it again, then use History."
                }
                self.screen = .undone
                self.findInterruptedRuns()
            }
        }
    }

    // MARK: Interrupted runs

    func findInterruptedRuns() {
        let engine = FileEngine(logFolder: AppPaths.logs)
        let seen = Set(UserDefaults.standard.stringArray(forKey: Self.seenInterruptedKey) ?? [])
        let ids = (try? engine.interruptedRuns()) ?? []
        interrupted = ids.filter { !seen.contains($0.uuidString) }.map { id in
            let summary = (try? engine.runSummary(runID: id)) ?? (folder: nil, moved: 0)
            let saved = summary.folder.flatMap { folders.saved(forPath: $0.path) }
            return InterruptedRun(id: id, saved: saved,
                                  folderName: summary.folder?.lastPathComponent ?? "a folder",
                                  moved: summary.moved)
        }
    }

    /// "Keep as it is": stop showing the notice. The log stays for History.
    func keepInterrupted(_ run: InterruptedRun) {
        var seen = UserDefaults.standard.stringArray(forKey: Self.seenInterruptedKey) ?? []
        seen.append(run.id.uuidString)
        UserDefaults.standard.set(seen, forKey: Self.seenInterruptedKey)
        findInterruptedRuns()
    }

    func startAgain() {
        plans = []
        runs = []
        undoResults = []
        problem = nil
        screen = .meet
    }
}
