import SwiftUI
import MojoCore

/// The wand animation (T13). The files have already moved: this only shows
/// what really happened. About 3 seconds, at most 5 file trips, Skip or
/// Escape ends it, and Reduce Motion turns the trips into a fade.
struct WaveView: View {
    @ObservedObject var sort: SortModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("showFairy") private var showFairy = false
    @State private var progress: CGFloat = 0
    @State private var finished = false

    static let duration: Double = 3
    static let maxTrips = 5

    private var targets: [(name: String, count: Int)] { Array(sort.countsByFolder.prefix(6)) }

    var body: some View {
        VStack(spacing: 24) {
            Text("Wave!").font(.largeTitle.bold())
            GeometryReader { geo in
                ZStack {
                    // Where the loose files start.
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 40))
                        .position(x: geo.size.width / 2, y: 40)
                        .opacity(1 - progress)
                    WandOrFairy(fairy: showFairy)
                        .font(.system(size: 44))
                        .rotationEffect(.degrees(reduceMotion ? 0 : Double(progress) * 40 - 20))
                        .position(x: geo.size.width / 2 - 80, y: 40)
                    ForEach(Array(targets.enumerated()), id: \.offset) { index, target in
                        let x = geo.size.width * (CGFloat(index) + 0.5) / CGFloat(max(targets.count, 1))
                        VStack(spacing: 4) {
                            Image(systemName: "folder.fill").font(.system(size: 36)).foregroundStyle(.blue)
                            Text(target.name).font(.caption)
                            Text("\(target.count)").font(.caption.bold())
                        }
                        .position(x: x, y: geo.size.height - 50)
                    }
                    if !reduceMotion {
                        ForEach(0..<min(Self.maxTrips, sort.movedCount), id: \.self) { trip in
                            let target = targets.isEmpty ? 0 : trip % targets.count
                            let endX = geo.size.width * (CGFloat(target) + 0.5) / CGFloat(max(targets.count, 1))
                            let start = CGFloat(trip) / CGFloat(Self.maxTrips + 1)
                            let t = min(1, max(0, (progress - start * 0.5) * 2))
                            Image(systemName: "doc.fill")
                                .foregroundStyle(.secondary)
                                .position(x: geo.size.width / 2 + (endX - geo.size.width / 2) * t,
                                          y: 40 + (geo.size.height - 90) * t - sin(t * .pi) * 40)
                                .opacity(t >= 1 ? 0 : 1)
                        }
                    }
                }
            }
            .frame(height: 260)
            .accessibilityElement()
            .accessibilityLabel("Mojo moved \(Words.files(sort.movedCount)) into \(Words.folders(targets.count)).")

            Button("Skip") { finish() }
                .keyboardShortcut(.cancelAction)
        }
        .task {
            withAnimation(reduceMotion ? .easeInOut(duration: 0.6) : .easeInOut(duration: Self.duration)) {
                progress = 1
            }
            try? await Task.sleep(nanoseconds: UInt64((reduceMotion ? 0.8 : Self.duration + 0.3) * 1_000_000_000))
            finish()
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        sort.finishWave()
    }
}

/// T20: the wand by default; a small fairy if the user turns her on.
/// The fairy here is a placeholder made from symbols; Ben draws the real one.
struct WandOrFairy: View {
    let fairy: Bool

    var body: some View {
        if fairy {
            ZStack {
                Image(systemName: "sparkles").offset(x: 18, y: -14).font(.system(size: 20))
                Image(systemName: "figure.wave")
            }
            .foregroundStyle(.pink)
            .accessibilityLabel("Fairy")
        } else {
            Image(systemName: "wand.and.stars")
                .foregroundStyle(.purple)
                .accessibilityLabel("Wand")
        }
    }
}
