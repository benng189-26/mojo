import SwiftUI
import MojoCore

/// Mojo > Settings (T19, T20). Every choice here is off or plain by default.
struct SettingsView: View {
    @AppStorage("imageSubfolders") private var imageSubfolders = ImageSubfolders.off.rawValue
    @AppStorage("showFairy") private var showFairy = false

    var body: some View {
        Form {
            Section("Sorting") {
                Picker("Images", selection: $imageSubfolders) {
                    Text("All in one Images folder").tag(ImageSubfolders.off.rawValue)
                    Text("In folders by month taken").tag(ImageSubfolders.byMonth.rawValue)
                    Text("In folders by camera").tag(ImageSubfolders.byCamera.rawValue)
                }
                Text("A photo without a date or camera stays in the main Images folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Wave") {
                Toggle("Show the fairy instead of the wand", isOn: $showFairy)
                Text("When Reduce Motion is on, nothing flies either way. Mojo makes no sounds.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Clean up") {
                CleanUpLimitsForm()
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
        .padding()
    }
}

/// Help > Mojo Help (T21). The same words as docs/help.md.
struct HelpView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Mojo Help").font(.largeTitle.bold())
                ForEach(HelpText.sections, id: \.title) { section in
                    Text(section.title).font(.title3.bold())
                    Text(section.body).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
        }
        .frame(minWidth: 480, minHeight: 480)
    }
}

enum HelpText {
    static let sections: [(title: String, body: String)] = [
        ("What Mojo does",
         "Mojo tidies loose files in the folders you choose into six folders: Documents, Images, Videos, Audio, Installers and ZIP files. Each file gets a Finder colour label, and its name is shown beside the colour."),
        ("Nothing changes until you say so",
         "Mojo first looks and shows you a plan. Untick anything you want left alone, or change its folder. Files move only when you wave the wand."),
        ("What Mojo leaves alone",
         "System files and apps, project folders (whole), folders you already have, hidden files, links and aliases, locked files, files changed in the last two minutes, files stored only in iCloud, and any type Mojo does not know."),
        ("Nothing is lost",
         "Mojo never overwrites a file: if a name is taken, the new one gets a number. Mojo never deletes a file and never empties the Trash."),
        ("Undo and History",
         "After a tidy, Undo puts every file back and removes the folders Mojo made, if they are empty. History lets you search for any file Mojo moved, show it in Finder, or put just that one back."),
        ("Clean up",
         "Clean up suggests old installers, exact duplicates and very large files. Nothing is ticked for you, and one copy of each duplicate always stays. Ticked files go to the Trash, where you can still get them back. Space is freed only when you empty the Trash yourself."),
        ("If Mojo stops partway",
         "If Mojo quits during a tidy, it tells you next time and lets you put those files back or keep them. It never moves anything again on its own."),
        ("Privacy",
         "Mojo works only on this Mac. It has no network access and sends nothing anywhere."),
    ]
}
