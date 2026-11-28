import CryptoKit
import Foundation

/// Limits for Clean up suggestions. The spec left these open; Claude chose
/// the defaults on Ben's behalf on 2026-11-28 (docs/decisions.md, T16), and
/// the Clean up screen lets the user change them.
public struct CleanUpLimits: Hashable, Sendable {
    /// An installer (DMG, PKG) unchanged for at least this many days.
    public var installerAgeDays: Int
    /// A file at least this many bytes.
    public var largeFileBytes: Int64

    public init(installerAgeDays: Int = 30, largeFileBytes: Int64 = 1_000_000_000) {
        self.installerAgeDays = installerAgeDays
        self.largeFileBytes = largeFileBytes
    }
}

/// Why Mojo suggests a file.
public enum SuggestionReason: Hashable, Sendable, Codable {
    /// Same contents as `kept`, which always stays.
    case duplicate(kept: URL)
    case oldInstaller(days: Int)
    case largeFile
}

/// One file Mojo suggests moving to the Trash. Nothing is ticked in advance.
public struct Suggestion: Hashable, Sendable, Identifiable {
    public var facts: FileFacts
    public var reasons: [SuggestionReason]
    public var category: FileCategory
    public var id: URL { facts.url }
    public var size: Int64 { facts.fingerprint.size }

    public init(facts: FileFacts, reasons: [SuggestionReason], category: FileCategory) {
        self.facts = facts
        self.reasons = reasons
        self.category = category
    }
}

/// What Clean up found in one chosen folder.
public struct CleanUpList: Sendable {
    public var folder: URL
    public var suggestions: [Suggestion]
    /// One copy of each duplicate group. Never suggested.
    public var keptCopies: [URL]
    var keptSizes: [(URL, Int64)] = []
    /// The "up to" figure: duplicates can share storage and Time Machine can
    /// hold files, so this is never promised as exact (spec: Space freed).
    public func upTo(_ ticked: Set<URL>) -> Int64 {
        suggestions.filter { ticked.contains($0.id) }.reduce(0) { $0 + $1.size }
    }
}

/// Finds Clean up suggestions (T15 duplicates, T16 rules). Read only: it
/// lists folders and reads file contents to compare them, and changes nothing.
///
/// Looks at loose files in the chosen folder and in folders Mojo created
/// there (spec: Clean up storage). Only files Mojo knows how to sort are
/// listed: anything under What always stays, anything in use, and anything a
/// link points to is left out. A chosen folder that is a project lists nothing.
public struct CleanUpFinder: Sendable {
    public var rules = Rules()
    public var limits: CleanUpLimits
    public var busyWindow: TimeInterval = FileEngine.defaultBusyWindow
    public var now: @Sendable () -> Date

    public init(limits: CleanUpLimits = CleanUpLimits(), now: @escaping @Sendable () -> Date = { Date() }) {
        self.limits = limits
        self.now = now
    }

    /// - Parameter mojoFolders: folders Mojo created in `folder` (from the
    ///   move log). Each must sit directly in `folder` and be a real folder.
    public func find(in folder: URL, mojoFolders: [URL] = [],
                     isCancelled: @Sendable () -> Bool = { false }) throws -> CleanUpList {
        let scanner = FolderScanner()
        let top = try scanner.scan(folder: folder, isCancelled: isCancelled)
        var list = CleanUpList(folder: folder, suggestions: [], keptCopies: [])
        if try rules.isProjectFolder(topLevelNames: top.map(\.name)) { return list }

        let folderPath = folder.standardizedFileURL.resolvingSymlinksInPath().path
        var candidates: [(FileFacts, FileCategory)] = []
        var groups: [(folder: URL, items: [FileFacts])] = [(folder, top)]
        for sub in mojoFolders {
            let parent = sub.standardizedFileURL.deletingLastPathComponent().resolvingSymlinksInPath().path
            guard parent == folderPath, FileEngine.isRealFolder(sub) else { continue }
            if let items = try? scanner.scan(folder: sub, isCancelled: isCancelled) {
                if try rules.isProjectFolder(topLevelNames: items.map(\.name)) { continue }
                groups.append((sub, items))
            }
        }
        let time = now()
        for (here, items) in groups {
            let linked = Planner.namesLinkedTo(in: here, items: items)
            for item in items {
                if isCancelled() { throw MojoError.cancelled }
                guard case .sort(let category) = try rules.classify(item) else { continue }
                if linked.contains(item.name.lowercased()) { continue }
                if Planner.isBusy(item.fingerprint, now: time, window: busyWindow) { continue }
                candidates.append((item, category))
            }
        }

        var reasons: [URL: [SuggestionReason]] = [:]
        // Duplicates: same size first, then same contents (spec: compare
        // sizes first, then contents). The oldest copy is the one kept.
        let bySize = Dictionary(grouping: candidates.filter { $0.0.fingerprint.size > 0 }) { $0.0.fingerprint.size }
        for (_, sameSize) in bySize where sameSize.count > 1 {
            var byHash: [String: [FileFacts]] = [:]
            for (item, _) in sameSize {
                if isCancelled() { throw MojoError.cancelled }
                guard let hash = try? Self.contentHash(of: item.url, isCancelled: isCancelled) else { continue }
                byHash[hash, default: []].append(item)
            }
            for (_, copies) in byHash where copies.count > 1 {
                let ordered = copies.sorted(by: Self.keepFirst)
                let kept = ordered[0].url
                list.keptCopies.append(kept)
                list.keptSizes.append((kept, ordered[0].fingerprint.size))
                for copy in ordered.dropFirst() { reasons[copy.url, default: []].append(.duplicate(kept: kept)) }
            }
        }
        for (item, category) in candidates {
            let days = Int(time.timeIntervalSince(item.fingerprint.modified) / 86_400)
            if category == .installers && days >= limits.installerAgeDays {
                reasons[item.url, default: []].append(.oldInstaller(days: days))
            }
            if item.fingerprint.size >= limits.largeFileBytes, !list.keptCopies.contains(item.url) {
                reasons[item.url, default: []].append(.largeFile)
            }
        }
        list.suggestions = candidates.compactMap { item, category in
            guard let why = reasons[item.url], !list.keptCopies.contains(item.url) else { return nil }
            return Suggestion(facts: item, reasons: why, category: category)
        }
        .sorted { $0.size > $1.size }
        return list
    }

    /// The plan the user approves before anything goes to the Trash: one
    /// move per ticked file, aimed at the Trash. A kept copy is never in it,
    /// even if asked for (spec test: every copy of a duplicate is ticked →
    /// one copy is still kept). Kept copies are listed as stays, so FileEngine
    /// can check they are still there before trashing a duplicate.
    public func trashPlan(_ list: CleanUpList, ticked: Set<URL>) -> Plan {
        let kept = Set(list.keptCopies)
        let moves = list.suggestions
            .filter { ticked.contains($0.id) && !kept.contains($0.id) }
            .map { PlannedMove(source: $0.facts.url, fingerprint: $0.facts.fingerprint,
                               category: $0.category, targetFolderName: FileEngine.trashTarget) }
        let sizes = Dictionary(list.keptSizes, uniquingKeysWith: { a, _ in a })
        let stays = list.keptCopies.map { Stay(url: $0, reason: .keptCopy, size: sizes[$0]) }
        return Plan(folder: list.folder, moves: moves, stays: stays, warnings: [])
    }

    /// Oldest first; then the shorter path, so the copy at the top level
    /// wins over one inside a folder; then by name.
    static func keepFirst(_ a: FileFacts, _ b: FileFacts) -> Bool {
        if a.fingerprint.modified != b.fingerprint.modified { return a.fingerprint.modified < b.fingerprint.modified }
        if a.url.pathComponents.count != b.url.pathComponents.count {
            return a.url.pathComponents.count < b.url.pathComponents.count
        }
        return a.url.path < b.url.path
    }

    /// SHA-256 of a file's contents, read in 1 MB pieces. Read only.
    static func contentHash(of url: URL, isCancelled: @Sendable () -> Bool) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            if isCancelled() { throw MojoError.cancelled }
            let chunk = try handle.read(upToCount: 1 << 20) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
