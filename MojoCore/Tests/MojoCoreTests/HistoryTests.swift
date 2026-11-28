import Foundation
import XCTest
@testable import MojoCore

/// T18 History and T19 image subfolders. Fresh sample folder each time.
final class HistoryTests: XCTestCase {
    var sample: URL!
    var engine: FileEngine!
    var history: History { History(logFolder: engine.logFolder) }

    override func setUpWithError() throws {
        sample = try SampleFolder.make()
        engine = FileEngine(logFolder: SampleFolder.logFolder(for: sample))
    }

    func testNoLogMeansEmptyHistory() throws {
        XCTAssertTrue(try history.search("").isEmpty)
        XCTAssertTrue(try history.runs().isEmpty)
    }

    func testSearchFindsTheNewPlaceIgnoringCapitals() throws {
        try tidy(sample, engine: engine)
        let hits = try history.items(matching: "SONG").filter { $0.name == "song.wav" }
        XCTAssertEqual(hits.count, 1)
        XCTAssertEqual(hits.first?.to?.path.hasSuffix("Audio/song.wav"), true)
        XCTAssertEqual(hits.first?.state, .movedByMojo)
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(hits.first?.to).path))
    }

    func testUndoneFilesShowAsPutBack() throws {
        let (_, run) = try tidy(sample, engine: engine)
        _ = try engine.undo(runID: run.runID)
        XCTAssertEqual(try history.items(matching: "song").first?.state, .putBack)
        XCTAssertEqual(try history.runs().first?.undone, true)
    }

    func testPutBackOneFileFromHistory() throws {
        try tidy(sample, engine: engine)
        let item = try XCTUnwrap(try history.items(matching: "song.wav").first)
        _ = try engine.putBack(entryID: item.id)
        XCTAssertTrue(exists(sample, "song.wav"))
        XCTAssertTrue(exists(sample, "Videos/clip.mp4"), "only that one file goes back")
    }

    func testRunsAreListedNewestFirst() throws {
        let (_, first) = try tidy(sample, engine: engine)
        _ = try engine.undo(runID: first.runID)
        let (_, second) = try tidy(sample, engine: engine)
        let runs = try history.runs()
        XCTAssertEqual(runs.map(\.id), [second.runID, first.runID])
        XCTAssertEqual(runs.first?.moved, second.moved.count)
        XCTAssertEqual(runs.first?.interrupted, false)
    }

    /// "Clear history" only hides lines; the log stays so Undo still works.
    func testClearedHistoryIsHiddenButUndoStillWorks() throws {
        let (_, run) = try tidy(sample, engine: engine)
        let hidden = History(logFolder: engine.logFolder, hiddenBefore: Date().addingTimeInterval(1))
        XCTAssertTrue(try hidden.items().isEmpty)
        XCTAssertFalse(try history.items().isEmpty)
        _ = try engine.undo(runID: run.runID)
        XCTAssertTrue(exists(sample, "song.wav"))
    }

    func testFoldersMojoMadeAreFoundUntilUndone() throws {
        let (_, run) = try tidy(sample, engine: engine)
        let made = try history.foldersMade(in: sample).map(\.lastPathComponent).sorted()
        XCTAssertEqual(made, run.foldersCreated.map(\.lastPathComponent).sorted())
        XCTAssertFalse(made.contains("Images"), "the user's own folder is not Mojo's")
        _ = try engine.undo(runID: run.runID)
        XCTAssertTrue(try history.foldersMade(in: sample).isEmpty)
    }

    // MARK: T19 image subfolders

    private func plan(_ style: ImageSubfolders, details: (URL) -> PhotoDetails?) throws -> Plan {
        let items = try FolderScanner().scan(folder: sample)
        let plan = try Planner().plan(folder: sample, items: items, isSynced: false, isFirstRun: false)
        return Planner().addingImageSubfolders(style, to: plan, details: details)
    }

    private func move(_ plan: Plan, _ name: String) -> PlannedMove? {
        plan.moves.first { $0.source.lastPathComponent == name }
    }

    /// Spec test: image subfolders are on and a photo has no date → it stays
    /// in the main Images folder. The sample photos have no details.
    func testPhotoWithoutDetailsStaysInImages() throws {
        let plan = try plan(.byMonth, details: PhotoDetails.read)
        XCTAssertNil(move(plan, "photo.jpg")?.subfolderName)
        let result = try engine.apply(plan, approval: Approval(approving: plan))
        XCTAssertTrue(result.failed.isEmpty)
        XCTAssertTrue(exists(sample, "Images/photo.jpg"))
    }

    func testPhotosGoIntoMonthFoldersAndUndoRemovesThem() throws {
        let taken = try XCTUnwrap(PhotoDetails.parse("2026:11:28 14:03:00"))
        let plan = try plan(.byMonth) { $0.lastPathComponent == "photo.jpg" ? PhotoDetails(taken: taken) : nil }
        XCTAssertEqual(move(plan, "photo.jpg")?.subfolderName, "2026-11")
        XCTAssertNil(move(plan, "photo.heic")?.subfolderName)
        XCTAssertNil(move(plan, "sample.pdf")?.subfolderName, "only images get subfolders")

        let result = try engine.apply(plan, approval: Approval(approving: plan))
        XCTAssertTrue(exists(sample, "Images/2026-11/photo.jpg"))
        XCTAssertTrue(exists(sample, "Images/photo.heic"))
        _ = try engine.undo(runID: result.runID)
        XCTAssertTrue(exists(sample, "photo.jpg"))
        XCTAssertFalse(exists(sample, "Images/2026-11"), "the subfolder Mojo made is removed")
        XCTAssertTrue(exists(sample, "Images"), "the user's own Images folder stays")
    }

    func testCameraNamesBecomePlainFolderNames() throws {
        let plan = try plan(.byCamera) { _ in PhotoDetails(camera: "Cam/Model: X ") }
        XCTAssertEqual(move(plan, "photo.jpg")?.subfolderName, "Cam-Model- X")
        XCTAssertNil(Planner.folderSafe(" .. "))
    }

    func testChangingFolderDropsTheSubfolder() throws {
        let taken = try XCTUnwrap(PhotoDetails.parse("2026:11:28 14:03:00"))
        var plan = try plan(.byMonth) { _ in PhotoDetails(taken: taken) }
        let photo = try XCTUnwrap(move(plan, "photo.jpg"))
        plan = Planner().retargeting(photo.source, to: .documents, in: plan)
        XCTAssertNil(move(plan, "photo.jpg")?.subfolderName)
    }

    func testSubfolderNameMustBePlain() throws {
        var plan = try plan(.off) { _ in nil }
        let index = try XCTUnwrap(plan.moves.firstIndex { $0.category == .images })
        plan.moves[index].subfolderName = "../escape"
        XCTAssertThrowsError(try engine.apply(plan, approval: Approval(approving: plan)))
    }
}
