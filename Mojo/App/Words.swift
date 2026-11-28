import SwiftUI
import MojoCore

/// Every line Mojo shows about why something stays, and the label colours.
/// One place, so wording can be reviewed (T14) and VoiceOver hears the same
/// words the screen shows. Label names are always shown beside colours.
extension StayReason {
    var explanation: String {
        switch self {
        case .hidden: return "Hidden file. Stays."
        case .systemOrApp: return "System file or app. Stays."
        case .existingFolder: return "A folder you already have. Mojo never moves folders."
        case .projectFolder: return "Part of a project. Projects stay whole."
        case .library: return "A library, like Photos. Stays."
        case .codeFile: return "Code file. Stays with its project."
        case .unfinishedDownload: return "Still downloading. Stays."
        case .unknownType: return "Mojo doesn't know this type, so it stays."
        case .aliasOrLink: return "A link or alias. Mojo never follows links."
        case .locked: return "Locked. Mojo leaves locked files."
        case .readOnly: return "Mojo isn't allowed to change it, so it stays."
        case .onlineOnly: return "Stored only in iCloud. Mojo won't download it."
        case .notYetUploaded: return "Still uploading to iCloud. Stays for now."
        case .inUse: return "Changed in the last two minutes, so it may be in use."
        case .changedSincePlan: return "Changed after the plan was shown, so it was skipped."
        case .missing: return "No longer there."
        case .movedSince: return "Moved or renamed since, so Mojo left it where it is."
        case .oldPlaceTaken: return "Something new has its old name, so it stayed."
        case .folderNotEmpty: return "Has new things inside, so the folder stays."
        case .linkedTo: return "A link points to it, so it stays to keep the link working."
        case .keptCopy: return "The copy Mojo always keeps."
        case .noTrash: return "This drive has no Trash, so the file stays. Mojo never deletes directly."
        }
    }
}

extension LabelColor {
    var color: Color {
        switch self {
        case .gray: return .gray
        case .green: return .green
        case .purple: return .purple
        case .blue: return .blue
        case .yellow: return .yellow
        case .red: return .red
        case .orange: return .orange
        }
    }

    /// The name shown beside the colour, so colour is never used alone.
    var displayName: String { finderName == "Gray" ? "Grey" : finderName }
}

extension FileCategory {
    var symbol: String {
        switch self {
        case .documents: return "doc.text"
        case .images: return "photo"
        case .videos: return "film"
        case .audio: return "waveform"
        case .installers: return "shippingbox"
        case .zipFiles: return "doc.zipper"
        }
    }
}

extension PlanWarning {
    var text: String {
        switch self {
        case .syncedFolder:
            return "This folder syncs with iCloud. The moves will show on your other devices too."
        case .firstRunLinkedApps:
            return "First tidy: some apps, like video editors, remember where files were. If one says a file is missing, use Put back in History."
        }
    }
}

enum Words {
    static func files(_ n: Int) -> String { n == 1 ? "1 file" : "\(n) files" }
    static func folders(_ n: Int) -> String { n == 1 ? "1 folder" : "\(n) folders" }
    static func bytes(_ n: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: n, countStyle: .file)
    }
}
