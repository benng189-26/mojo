import Foundation

/// One file Mojo moved or sent to the Trash, as History shows it (T18).
public struct HistoryItem: Hashable, Sendable, Identifiable {
    public enum State: Hashable, Sendable {
        /// Still where Mojo put it, as far as the log knows.
        case movedByMojo
        case inTrash
        /// Put back by Undo or Put back.
        case putBack
    }

    /// The "moved" or "trashed" log line. Put back uses its id.
    public var entry: LogEntry
    public var state: State
    public var id: UUID { entry.id }
    public var date: Date { entry.date }
    public var from: URL? { entry.from }
    public var to: URL? { entry.to }
    public var name: String { (entry.from ?? entry.to)?.lastPathComponent ?? "" }
}

/// One tidy or clean up, for History's list of runs.
public struct HistoryRun: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var date: Date
    public var folder: URL?
    public var moved: Int
    public var trashed: Int
    public var undone: Bool
    /// Stopped partway (quit, crash, unplugged drive).
    public var interrupted: Bool
}

/// Read-only view of the move log for the History screen (T18). Never
/// writes: it only reads the log files FileEngine wrote.
public struct History: Sendable {
    public let logFolder: URL
    /// Entries before this date are hidden ("Clear history"). The log files
    /// themselves stay, so Undo and Put back keep working (decision T18).
    public var hiddenBefore: Date?

    public init(logFolder: URL, hiddenBefore: Date? = nil) {
        self.logFolder = logFolder
        self.hiddenBefore = hiddenBefore
    }

    /// Every logged entry whose old or new name contains `text`, ignoring
    /// capitals and accents, newest first. An empty search finds everything.
    public func search(_ text: String) throws -> [LogEntry] {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return try visibleRuns().flatMap { $0 }
            .filter { entry in
                guard !wanted.isEmpty else { return true }
                return [entry.from, entry.to].compactMap { $0?.lastPathComponent }.contains {
                    $0.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) != nil
                }
            }
            .sorted { $0.date > $1.date }
    }

    /// All entries of one run, in the order they happened.
    public func entries(runID: UUID) throws -> [LogEntry] {
        try MoveLog.read(runID: runID, in: logFolder)
    }

    /// Files Mojo moved or trashed whose name contains `text`, newest first,
    /// each with whether it has been put back since.
    public func items(matching text: String = "") throws -> [HistoryItem] {
        let wanted = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var items: [HistoryItem] = []
        for entries in try visibleRuns() {
            let returned = FileEngine.alreadyReturned(entries)
            let runUndone = entries.contains { $0.kind == .runUndone }
            for entry in entries where entry.kind == .moved || entry.kind == .trashed {
                let name = entry.from?.lastPathComponent ?? ""
                if !wanted.isEmpty,
                   name.range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) == nil,
                   (entry.to?.lastPathComponent ?? "").range(of: wanted, options: [.caseInsensitive, .diacriticInsensitive]) == nil {
                    continue
                }
                let back = runUndone || entry.from.map(returned.contains) == true
                let state: HistoryItem.State = back ? .putBack : (entry.kind == .trashed ? .inTrash : .movedByMojo)
                items.append(HistoryItem(entry: entry, state: state))
            }
        }
        return items.sorted { $0.date > $1.date }
    }

    /// Every run, newest first.
    public func runs() throws -> [HistoryRun] {
        try visibleRuns().compactMap { entries -> HistoryRun? in
            guard let first = entries.first else { return nil }
            return HistoryRun(
                id: first.runID, date: first.date,
                folder: entries.first { $0.kind == .runStarted }?.from,
                moved: entries.filter { $0.kind == .moved }.count,
                trashed: entries.filter { $0.kind == .trashed }.count,
                undone: entries.contains { $0.kind == .runUndone },
                interrupted: entries.contains { $0.kind == .runStarted }
                    && !entries.contains { $0.kind == .runFinished || $0.kind == .runUndone })
        }
        .sorted { $0.date > $1.date }
    }

    /// Folders Mojo made directly inside `folder` that are still there, for
    /// Clean up (spec: it looks in folders it created). Hidden history counts.
    public func foldersMade(in folder: URL) throws -> [URL] {
        let wanted = folder.standardizedFileURL.resolvingSymlinksInPath().path
        var made: [URL] = []
        for entries in try MoveLog.allRuns(in: logFolder) {
            let removed = Set(entries.filter { $0.kind == .folderRemoved }.compactMap { $0.to?.standardizedFileURL.path })
            for entry in entries where entry.kind == .folderCreated {
                guard let url = entry.to?.standardizedFileURL, !removed.contains(url.path),
                      url.deletingLastPathComponent().resolvingSymlinksInPath().path == wanted,
                      FileEngine.isRealFolder(url),
                      !made.contains(where: { $0.path.lowercased() == url.path.lowercased() })
                else { continue }
                made.append(url)
            }
        }
        return made
    }

    private func visibleRuns() throws -> [[LogEntry]] {
        let all = try MoveLog.allRuns(in: logFolder)
        guard let hiddenBefore else { return all }
        return all.filter { ($0.first?.date ?? .distantPast) >= hiddenBefore }
    }
}
