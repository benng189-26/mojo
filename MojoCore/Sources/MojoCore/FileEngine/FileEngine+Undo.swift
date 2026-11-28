import Darwin
import Foundation

/// Undo and Put back (T11, approved by Ben 2026-11-28). Works only from the
/// move log: only files the log says Mojo moved are touched, and only if they
/// are still exactly where Mojo put them (same file ID). Nothing is ever
/// overwritten. The one delete is `.DS_Store` inside a folder this run made,
/// so that otherwise-empty folder can be removed (approved 2026-11-27).
extension FileEngine {
    /// One file Mojo moved in a run, rebuilt from the log.
    struct LoggedMove {
        var from: URL
        /// Every place it may be: the final one if it moved, or each place
        /// logged as "about to move" if the run stopped first.
        var places: [URL]
        var fileID: UInt64
        var labelsAdded: [String]
        var movedEntryID: UUID?
    }

    /// Undo one run, newest move first. The app asks the user first (T12).
    /// Files moved or renamed since are reported, not guessed (decision 2:
    /// the rest is still undone). A file edited since still goes back
    /// (decision 1). Undoing a run twice does nothing the second time.
    public func undo(runID: UUID) throws -> RunResult {
        // No log means Mojo moved nothing in that run: nothing to undo.
        let entries = (try? MoveLog.read(runID: runID, in: logFolder)) ?? []
        var result = RunResult(runID: runID)
        guard !entries.isEmpty, !entries.contains(where: { $0.kind == .runUndone }) else { return result }

        let log = try MoveLog(appendingTo: runID, in: logFolder)
        let done = Self.alreadyReturned(entries)
        for move in Self.loggedMoves(entries).reversed() where !done.contains(move.from) {
            try putBackOne(move, runID: runID, log: log, finalKind: .undone, into: &result)
        }

        // Folders this run made, newest first. Only removed if now empty
        // (or holding only .DS_Store). A renamed one is the user's (decision 3).
        let made = entries.filter { $0.kind == .folderCreated }.compactMap(\.to)
        for folder in made.reversed() {
            try removeIfEmpty(folder, runID: runID, log: log, into: &result)
        }

        try log.write(LogEntry(runID: runID, kind: .runUndone))
        return result
    }

    /// Put one moved file back (History's Put back), by the id of its "moved"
    /// log line. If that leaves a folder Mojo made in that run empty, the
    /// folder is removed too. A file Clean up sent to the Trash is put back
    /// the same way, from its "trashed" line (T16).
    public func putBack(entryID: UUID) throws -> RunResult {
        for entries in try MoveLog.allRuns(in: logFolder) {
            guard let entry = entries.first(where: { $0.id == entryID }) else { continue }
            let runID = entry.runID
            var result = RunResult(runID: runID)
            guard entry.kind == .moved || entry.kind == .trashed,
                  let move = Self.loggedMoves(entries).first(where: { $0.movedEntryID == entryID })
            else {
                throw MojoError.invalidPlan("That history line is not a moved file.")
            }
            if Self.alreadyReturned(entries).contains(move.from) || entries.contains(where: { $0.kind == .runUndone }) {
                return result
            }
            let log = try MoveLog(appendingTo: runID, in: logFolder)
            try putBackOne(move, runID: runID, log: log, finalKind: .putBack, into: &result)
            if result.moved.isEmpty == false, let place = move.places.first {
                // Its folder, then that folder's parent (an image subfolder
                // sits inside Images, T19), if this run made them.
                let made = entries.filter { $0.kind == .folderCreated }.compactMap(\.to)
                var folder = place.deletingLastPathComponent()
                for _ in 0..<2 {
                    guard made.contains(where: { $0.standardizedFileURL.path == folder.standardizedFileURL.path }) else { break }
                    try removeIfEmpty(folder, runID: runID, log: log, into: &result, reportIfNotEmpty: false)
                    folder = folder.deletingLastPathComponent()
                }
            }
            return result
        }
        throw MojoError.invalidPlan("Mojo has no record of that move.")
    }

    // MARK: - Steps

    private func putBackOne(_ move: LoggedMove, runID: UUID, log: MoveLog,
                            finalKind: LogEntry.Kind, into result: inout RunResult) throws {
        // Where is it now? Only the item with the same file ID counts.
        let current = move.places.first { place in
            (try? scanner.facts(for: place))?.fingerprint.fileID == move.fileID
        }
        guard let current else {
            // Stopped before it moved: still in its old place, nothing to do.
            if (try? scanner.facts(for: move.from))?.fingerprint.fileID == move.fileID { return }
            result.skipped.append(Stay(url: move.places.last ?? move.from, reason: .movedSince))
            return
        }

        let oldFolder = move.from.deletingLastPathComponent()
        guard Self.isRealFolder(oldFolder) else {
            result.failed.append(FailedItem(url: current, message: "Its old folder is gone, so it stayed where it is."))
            return
        }
        if Self.lowercasedNames(in: oldFolder).contains(move.from.lastPathComponent.lowercased()) {
            result.skipped.append(Stay(url: current, reason: .oldPlaceTaken))
            return
        }

        try log.write(LogEntry(runID: runID, kind: .aboutToUndo, from: current, to: move.from, fileID: move.fileID))
        if renamex_np(current.path, move.from.path, UInt32(RENAME_EXCL)) != 0 {
            let code = errno
            if code == EEXIST {
                result.skipped.append(Stay(url: current, reason: .oldPlaceTaken))
            } else {
                result.failed.append(FailedItem(url: current, message: "Mojo could not put it back: \(Self.errorText(code))."))
            }
            return
        }

        // Remove only the tag Mojo added. Tags changed since are left alone.
        if !move.labelsAdded.isEmpty {
            try log.write(LogEntry(runID: runID, kind: .labelRemoved, to: move.from,
                                   fileID: move.fileID, labels: move.labelsAdded))
            Self.removeLabels(move.labelsAdded, from: move.from)
        }

        try log.write(LogEntry(runID: runID, kind: finalKind, from: current, to: move.from, fileID: move.fileID))
        result.moved.append(MovedItem(from: current, to: move.from, labelsAdded: []))
    }

    private func removeIfEmpty(_ folder: URL, runID: UUID, log: MoveLog,
                               into result: inout RunResult, reportIfNotEmpty: Bool = true) throws {
        // Gone or renamed: the user's now. Their files were reported above.
        guard Self.isRealFolder(folder) else { return }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return }

        let onlyDSStore = names == [".DS_Store"]
            && Self.isRegularFile(folder.appendingPathComponent(".DS_Store"))
        guard names.isEmpty || onlyDSStore else {
            if reportIfNotEmpty { result.skipped.append(Stay(url: folder, reason: .folderNotEmpty)) }
            return
        }

        try log.write(LogEntry(runID: runID, kind: .aboutToRemoveFolder, to: folder))
        if onlyDSStore {
            // The one delete Mojo may make (AGENTS.md exception, 2026-11-27).
            guard unlink(folder.appendingPathComponent(".DS_Store").path) == 0 else {
                result.skipped.append(Stay(url: folder, reason: .folderNotEmpty))
                return
            }
        }
        // rmdir only ever removes an empty folder.
        if rmdir(folder.path) == 0 {
            try log.write(LogEntry(runID: runID, kind: .folderRemoved, to: folder))
        } else {
            result.skipped.append(Stay(url: folder, reason: .folderNotEmpty))
        }
    }

    // MARK: - Reading the log

    /// Files Mojo moved, or was about to move, in log order.
    static func loggedMoves(_ entries: [LogEntry]) -> [LoggedMove] {
        var order: [URL] = []
        var byFrom: [URL: LoggedMove] = [:]
        for entry in entries {
            guard let from = entry.from, let fileID = entry.fileID else { continue }
            switch entry.kind {
            case .aboutToMove, .aboutToTrash:
                if byFrom[from] == nil {
                    order.append(from)
                    byFrom[from] = LoggedMove(from: from, places: [], fileID: fileID, labelsAdded: [])
                }
                if let to = entry.to { byFrom[from]?.places.append(to) }
            case .moved, .trashed:
                guard let to = entry.to else { continue }
                byFrom[from]?.places = [to]
                byFrom[from]?.labelsAdded = entry.labels
                byFrom[from]?.movedEntryID = entry.id
            default:
                continue
            }
        }
        return order.compactMap { byFrom[$0] }
    }

    /// Old places of files already put back by an earlier Undo or Put back.
    static func alreadyReturned(_ entries: [LogEntry]) -> Set<URL> {
        Set(entries.filter { $0.kind == .undone || $0.kind == .putBack }.compactMap(\.to))
    }

    static func isRegularFile(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG
    }

    /// Takes out exactly the entries Mojo added, once each, keeping the rest
    /// in their order. Any failure leaves the tags as they are.
    static func removeLabels(_ added: [String], from url: URL) {
        var tags = rawTags(of: url)
        var changed = false
        for entry in added {
            if let index = tags.firstIndex(of: entry) { tags.remove(at: index); changed = true }
        }
        guard changed else { return }
        if tags.isEmpty {
            _ = removexattr(url.path, tagAttribute, XATTR_NOFOLLOW)
            return
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: tags, format: .binary, options: 0) else { return }
        _ = data.withUnsafeBytes { setxattr(url.path, tagAttribute, $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
    }
}
