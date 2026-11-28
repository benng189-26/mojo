import Foundation

/// Finder label colours, by Finder's own label number. Stored by number
/// because the colour names Finder shows depend on the Mac's language.
public enum LabelColor: Int, Codable, CaseIterable, Sendable {
    case gray = 1, green = 2, purple = 3, blue = 4, yellow = 5, red = 6, orange = 7

    /// Finder's standard English name for the colour. Finder shows a standard
    /// colour tag in the Mac's own language (T10 decision 2).
    public var finderName: String {
        switch self {
        case .gray: return "Gray"
        case .green: return "Green"
        case .purple: return "Purple"
        case .blue: return "Blue"
        case .yellow: return "Yellow"
        case .red: return "Red"
        case .orange: return "Orange"
        }
    }

    /// The tag as Finder stores it on disk: name, new line, colour number.
    public var tagEntry: String { "\(finderName)\n\(rawValue)" }
}

/// The folders Mojo sorts into (spec: Sorting rules).
public enum FileCategory: String, Codable, CaseIterable, Sendable {
    case documents, images, videos, audio, installers, zipFiles

    /// Name of the folder Mojo makes or adds to.
    public var folderName: String {
        switch self {
        case .documents: return "Documents"
        case .images: return "Images"
        case .videos: return "Videos"
        case .audio: return "Audio"
        case .installers: return "Installers"
        case .zipFiles: return "ZIP files"
        }
    }

    /// Label Mojo adds beside any existing labels.
    public var label: LabelColor {
        switch self {
        case .documents: return .blue
        case .images: return .green
        case .videos: return .orange
        case .audio: return .purple
        case .installers: return .gray
        case .zipFiles: return .yellow
        }
    }
}

/// Why an item stays where it is. Each case maps to a line of plain text the
/// app shows the user (spec: "When unsure, leave the file where it is and say why").
public enum StayReason: String, Codable, CaseIterable, Sendable {
    case hidden
    case systemOrApp
    case existingFolder
    case projectFolder          // chosen folder holds .git, Package.swift, etc.
    case library
    case codeFile
    case unfinishedDownload
    case unknownType
    case aliasOrLink
    case locked
    case readOnly
    case onlineOnly             // iCloud or other cloud: not downloaded
    case notYetUploaded         // iCloud: still uploading (T01 finding)
    case inUse
    case changedSincePlan
    case missing
    /// Undo: the file is no longer where Mojo put it (moved, renamed or gone).
    case movedSince
    /// Undo: something now has the file's old name, so it was not put back.
    case oldPlaceTaken
    /// Undo: a folder Mojo made now holds something else, so it stays.
    case folderNotEmpty
    /// A link in the same folder points to this file, so moving it would
    /// break the link (Ben's decision, 2026-11-28).
    case linkedTo
    /// Clean up: the one copy of a duplicate that always stays (T15).
    case keptCopy
    /// Clean up: the drive has no Trash, so the file stays. Never deleted directly.
    case noTrash
}
