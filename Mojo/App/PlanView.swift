import SwiftUI
import MojoCore

/// The plan (T12): every move with a tick box, the folder it goes to and its
/// label (name beside the colour), then what always stays and why.
/// Nothing moves until the wand is pressed.
struct PlanView: View {
    @ObservedObject var sort: SortModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Here's my plan").font(.largeTitle.bold())
            Text("Untick anything you want left where it is. Nothing moves until you wave the wand.")
                .foregroundStyle(.secondary)

            List {
                ForEach(sort.plans) { plan in
                    Section {
                        ForEach(plan.current.warnings, id: \.self) { warning in
                            Label(warning.text, systemImage: "info.circle")
                                .foregroundStyle(.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        if plan.original.moves.isEmpty {
                            Text("Nothing to sort here.").foregroundStyle(.secondary)
                        }
                        ForEach(plan.original.moves, id: \.source) { move in
                            MoveRow(move: move, plan: plan, sort: sort)
                        }
                        if !plan.original.stays.isEmpty {
                            DisclosureGroup("Always stays (\(plan.original.stays.count))") {
                                ForEach(plan.original.stays, id: \.url) { stay in
                                    StayRow(stay: stay)
                                }
                            }
                        }
                    } header: {
                        Text(plan.saved.name).font(.headline)
                    }
                }
            }

            HStack {
                Button("Back") { sort.startAgain() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                if sort.working { ProgressView().controlSize(.small) }
                Button {
                    sort.wave()
                } label: {
                    Label("Wave the wand (\(Words.files(sort.tickedCount)))", systemImage: "wand.and.stars")
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(sort.tickedCount == 0 || sort.working)
                .keyboardShortcut(.defaultAction)
            }
        }
    }
}

private struct MoveRow: View {
    let move: PlannedMove
    let plan: FolderPlan
    @ObservedObject var sort: SortModel

    var body: some View {
        let category = sort.category(of: move, in: plan)
        let ticked = sort.isTicked(move, in: plan)
        HStack {
            Toggle(isOn: Binding(get: { ticked }, set: { _ in sort.toggle(move, in: plan.id) })) {
                Text(move.source.lastPathComponent).lineLimit(1).truncationMode(.middle)
            }
            .toggleStyle(.checkbox)
            Spacer()
            Image(systemName: "arrow.right").foregroundStyle(.secondary).accessibilityHidden(true)
            Picker("Folder", selection: Binding(get: { category }, set: { sort.retarget(move, to: $0, in: plan.id) })) {
                ForEach(FileCategory.allCases, id: \.self) { choice in
                    Text(choice.folderName).tag(choice)
                }
            }
            .labelsHidden()
            .frame(width: 130)
            .help("Change folder")
            .disabled(!ticked)
            if let sub = plan.current.moves.first(where: { $0.source == move.source })?.subfolderName {
                Text(sub).font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("in \(sub)")
            }
            LabelChip(color: category.label)
        }
        .opacity(ticked ? 1 : 0.5)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(move.source.lastPathComponent), \(ticked ? "goes to \(category.folderName), \(category.label.displayName) label" : "stays")")
    }
}

/// A colour dot with its name, so colour is never the only sign.
struct LabelChip: View {
    let color: LabelColor

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(color.color).frame(width: 10, height: 10).accessibilityHidden(true)
            Text(color.displayName).font(.caption).foregroundStyle(.secondary)
        }
        .frame(width: 64, alignment: .leading)
        .accessibilityLabel("\(color.displayName) label")
    }
}

private struct StayRow: View {
    let stay: Stay

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: "pin").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(stay.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
            Spacer()
            Text(stay.reason.explanation).font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
