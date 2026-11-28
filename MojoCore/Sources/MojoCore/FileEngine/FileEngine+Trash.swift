import Darwin
import Foundation

/// Clean up (T16): send ticked files to the Trash, and log where each went
/// so History and Undo can bring it back. Never deletes and never empties the
/// Trash. A drive with no Trash means the file stays (spec: No Trash on a drive).
extension FileEngine {
    /// The target folder name a Clean up plan uses for every move.
    public static let trashTarget = "Trash"

    /// - Parameters:
    ///   - items: the files the user ticked. Each must be in the approved plan.
    ///   - approval: made by the app when the user confirmed, for this plan.
    ///   - plan: from `CleanUpFinder.trashPlan`. Every move aims at the Trash.
    public func trash(_ items: [FileFacts], approval: Approval, plan: Plan) throws -> RunResult {
        guard approval.matches(plan) else { throw MojoError.approvalMismatch }

        // Check the whole plan before touching anything.
        let folder = plan.folder.standardizedFileURL
        guard Self.isRealFolder(folder) else { throw MojoError.folderUnavailable(folder) }
        let folderReal = folder.resolvingSymlinksInPath().path
        for move in plan.moves {
            guard move.targetFolderName == Self.trashTarget else {
                throw MojoError.invalidPlan("\(move.source.lastPathComponent) is not aimed at the Trash")
            }
            guard Self.isInside(move.source, folder: folderReal) else {
                throw MojoError.invalidPlan("\(move.source.lastPathComponent) is not a loose file of \(folder.lastPathComponent)")
            }
        }
        let planned = Dictionary(plan.moves.map { ($0.source.standardizedFileURL.path, $0) }, uniquingKeysWith: { a, _ in a })
        let chosen = try items.map { item -> PlannedMove in
            guard let move = planned[item.url.standardizedFileURL.path] else {
                throw MojoError.invalidPlan("\(item.name) was not in the plan you confirmed")
            }
            return move
        }
        let kept = plan.stays.filter { $0.reason == .keptCopy }
        if let clash = chosen.first(where: { move in kept.contains { $0.url.standardizedFileURL == move.source.standardizedFileURL } }) {
            throw MojoError.invalidPlan("\(clash.source.lastPathComponent) is the copy Mojo always keeps")
        }

        let runID = UUID()
        var result = RunResult(runID: runID)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        if try rules.isProjectFolder(topLevelNames: names) {
            result.skipped = chosen.map { Stay(url: $0.source, reason: .projectFolder) }
            return result
        }
        if chosen.isEmpty { return result }

        let log = try MoveLog(folder: logFolder, runID: runID)
        try log.write(LogEntry(runID: runID, kind: .runStarted, from: folder))
        for move in chosen {
            let source = move.source.standardizedFileURL
            switch try trashOne(move, source: source, keptCopies: kept, log: log, runID: runID) {
            case .done(let item): result.moved.append(item)
            case .skipped(let reason): result.skipped.append(Stay(url: source, reason: reason))
            case .failed(let message): result.failed.append(FailedItem(url: source, message: message))
            }
        }
        try log.write(LogEntry(runID: runID, kind: .runFinished, from: folder))
        return result
    }

    private enum TrashOutcome {
        case done(MovedItem)
        case skipped(StayReason)
        case failed(String)
    }

    private func trashOne(_ move: PlannedMove, source: URL, keptCopies: [Stay],
                          log: MoveLog, runID: UUID) throws -> TrashOutcome {
        // 1. Read the file again, just before acting.
        guard let facts = try? scanner.facts(for: source) else { return .skipped(.missing) }
        guard facts.fingerprint == move.fingerprint else { return .skipped(.changedSincePlan) }
        if case .stay(let reason) = try rules.classify(facts) { return .skipped(reason) }
        if Planner.isBusy(facts.fingerprint, now: Date(), window: busyWindow) { return .skipped(.inUse) }

        // 2. A duplicate goes only while its kept copy is still there, the
        //    same size (one copy of every duplicate is always kept).
        let keptOfThisSize = keptCopies.filter { $0.size == facts.fingerprint.size }
        if !keptOfThisSize.isEmpty {
            let stillThere = keptOfThisSize.contains { kept in
                Self.isRegularFile(kept.url) && (try? scanner.facts(for: kept.url))?.fingerprint.size == kept.size
            }
            if !stillThere { return .failed("The copy Mojo keeps is no longer there, so this one stayed.") }
        }

        // 3. Log first, and flush, so a crash leaves a record.
        try log.write(LogEntry(runID: runID, kind: .aboutToTrash, from: source, fileID: facts.fingerprint.fileID))

        // 4. To the Trash. Finder gives a clashing name a number; nothing is replaced.
        let place: URL
        if let testTrash = testTrashFolder {
            guard let moved = Self.moveExclusively(source, into: testTrash) else {
                return .failed("Mojo could not move this file to the Trash: \(Self.errorText()).")
            }
            place = moved
        } else {
            var resulting: NSURL?
            do {
                try FileManager.default.trashItem(at: source, resultingItemURL: &resulting)
            } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFeatureUnsupportedError {
                return .skipped(.noTrash)
            } catch {
                return .failed("Mojo could not move this file to the Trash: \(error.localizedDescription)")
            }
            guard let resulting = resulting as URL? else {
                return .failed("The file went to the Trash, but Mojo could not see where. Look in the Trash.")
            }
            place = resulting
        }

        // 5. Done: log where in the Trash it went, for History and Put back.
        try log.write(LogEntry(runID: runID, kind: .trashed, from: source, to: place, fileID: facts.fingerprint.fileID))
        return .done(MovedItem(from: source, to: place, labelsAdded: []))
    }

    /// A loose file of the chosen folder, or of one of Mojo's six folders
    /// directly in it (where Mojo sorted files). Nothing deeper, nothing
    /// through a link, and no other folder of the user's.
    static func isInside(_ source: URL, folder folderReal: String) -> Bool {
        let standard = source.standardizedFileURL
        guard isPlainName(standard.lastPathComponent) else { return false }
        let parent = standard.deletingLastPathComponent()
        if parent.resolvingSymlinksInPath().path == folderReal { return true }
        let mojoNames = Set(FileCategory.allCases.map { $0.folderName.lowercased() })
        return isRealFolder(parent) && mojoNames.contains(parent.lastPathComponent.lowercased())
            && parent.deletingLastPathComponent().resolvingSymlinksInPath().path == folderReal
    }

    /// Tests only: an exclusive rename into `folder`, numbered on a clash.
    static func moveExclusively(_ source: URL, into folder: URL) -> URL? {
        if kind(of: folder) == .missing, mkdir(folder.path, 0o755) != 0 { return nil }
        for number in 1..<10_000 {
            let destination = folder.appendingPathComponent(numbered(source.lastPathComponent, number))
            if renamex_np(source.path, destination.path, UInt32(RENAME_EXCL)) == 0 { return destination }
            if errno != EEXIST { return nil }
        }
        return nil
    }
}
