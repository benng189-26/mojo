import Foundation
import XCTest
@testable import MojoCore

/// T11: Undo and Put back. Every test uses a fresh sample folder.
final class UndoTests: XCTestCase {
    var sample: URL!
    var logFolder: URL!
    var engine: FileEngine!

    override func setUpWithError() throws {
        sample = try SampleFolder.make()
        logFolder = SampleFolder.logFolder(for: sample)
        engine = FileEngine(logFolder: logFolder)
    }

    private func rawTags(_ relative: String) -> [String] {
        FileEngine.rawTags(of: sample.appendingPathComponent(relative))
    }

    func testUndoRestoresEveryFileAndLabel() throws {
        let before = try listing(sample)
        let tagsBefore = ["tagged.pdf", "photo.jpg", "sample.pdf"].map(rawTags)
        let (_, run) = try tidy(sample, engine: engine)
        XCTAssertNotEqual(try listing(sample), before)

        let result = try engine.undo(runID: run.runID)
        XCTAssertEqual(try listing(sample), before)
        XCTAssertEqual(["tagged.pdf", "photo.jpg", "sample.pdf"].map(rawTags), tagsBefore)
        XCTAssertEqual(result.moved.count, run.moved.count)
        XCTAssertTrue(result.skipped.isEmpty, "\(result.skipped)")
        XCTAssertTrue(result.failed.isEmpty, "\(result.failed)")
        XCTAssertEqual(try contents(sample, "Documents/invoice.pdf"), "old invoice")
        XCTAssertEqual(try contents(sample, "invoice.pdf"), "new invoice")
        XCTAssertEqual(try listing(sample, "Documents"), ["invoice.pdf", "report.pdf"])
    }

    func testFileMovedSinceIsReportedNotGuessed() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.rename(sample.appendingPathComponent("Documents/sample.pdf"), to: "mine.pdf") // safety-check: allow test renames a file in its own sample
        let result = try engine.undo(runID: run.runID)
        XCTAssertTrue(exists(sample, "Documents/mine.pdf"), "Mojo moved a file the user had renamed")
        XCTAssertFalse(exists(sample, "sample.pdf"))
        XCTAssertTrue(result.skipped.contains { $0.reason == .movedSince && $0.url.lastPathComponent == "sample.pdf" })
        XCTAssertTrue(exists(sample, "sample.docx"), "the rest was not undone")
    }

    func testOldPlaceTakenIsNotOverwritten() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.addFile(named: "song.mp3", in: sample)
        let result = try engine.undo(runID: run.runID)
        XCTAssertEqual(try contents(sample, "song.mp3"), "new")
        XCTAssertEqual(try contents(sample, "Audio/song.mp3"), "aud mp3")
        XCTAssertTrue(result.skipped.contains { $0.reason == .oldPlaceTaken })
        XCTAssertTrue(result.skipped.contains { $0.reason == .folderNotEmpty && $0.url.lastPathComponent == "Audio" })
    }

    /// Capital letters count as the same name on a Mac disk (T01 Q6).
    func testOldPlaceTakenIgnoringCapitals() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.addFile(named: "SONG.WAV", in: sample)
        _ = try engine.undo(runID: run.runID)
        XCTAssertEqual(try contents(sample, "SONG.WAV"), "new")
        XCTAssertTrue(exists(sample, "Audio/song.wav"))
    }

    func testFolderHoldingOnlyDSStoreIsRemoved() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.addFile(named: ".DS_Store", in: sample.appendingPathComponent("Installers"))
        _ = try engine.undo(runID: run.runID)
        XCTAssertFalse(exists(sample, "Installers"))
        XCTAssertTrue(exists(sample, "installer.dmg"))
    }

    func testFolderWithAnotherHiddenFileStays() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.addFile(named: ".notes", in: sample.appendingPathComponent("Installers"))
        _ = try engine.undo(runID: run.runID)
        XCTAssertTrue(exists(sample, "Installers/.notes"))
    }

    /// Decision 1: a file edited since still goes back.
    func testEditedFileStillGoesBack() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.touch(sample.appendingPathComponent("Videos/clip.mp4"))
        _ = try engine.undo(runID: run.runID)
        XCTAssertEqual(try contents(sample, "clip.mp4"), "vid mp4 edited")
        XCTAssertFalse(exists(sample, "Videos"))
    }

    /// Decision 3: a Mojo folder renamed by the user is theirs now.
    func testRenamedMojoFolderIsLeftAlone() throws {
        let (_, run) = try tidy(sample, engine: engine)
        try SampleFolder.rename(sample.appendingPathComponent("Videos"), to: "My videos") // safety-check: allow test renames a folder in its own sample
        let result = try engine.undo(runID: run.runID)
        XCTAssertEqual(try listing(sample, "My videos"), ["big-video.mov", "clip.mov", "clip.mp4"])
        XCTAssertEqual(result.skipped.filter { $0.reason == .movedSince }.count, 3)
    }

    func testUndoingTwiceChangesNothing() throws {
        let (_, run) = try tidy(sample, engine: engine)
        _ = try engine.undo(runID: run.runID)
        let after = try listing(sample)
        let second = try engine.undo(runID: run.runID)
        XCTAssertTrue(second.moved.isEmpty && second.skipped.isEmpty && second.failed.isEmpty)
        XCTAssertEqual(try listing(sample), after)
    }

    func testUndoAfterCrashClearsTheInterruptedRun() throws {
        engine.crashAfterMoves = 2
        let items = try FolderScanner().scan(folder: sample)
        let plan = try Planner().plan(folder: sample, items: items, isSynced: false, isFirstRun: false)
        let before = try listing(sample)
        _ = try? engine.apply(plan, approval: Approval(approving: plan))
        let runID = try XCTUnwrap(try engine.interruptedRuns().first)
        _ = try engine.undo(runID: runID)
        XCTAssertEqual(try listing(sample), before)
        XCTAssertEqual(try engine.interruptedRuns(), [])
    }

    func testPutBackOneFileThenUndoTheRest() throws {
        let before = try listing(sample)
        let (_, run) = try tidy(sample, engine: engine)
        let entries = try MoveLog.read(runID: run.runID, in: logFolder)
        let movedZip = try XCTUnwrap(entries.first { $0.kind == .moved && $0.from?.lastPathComponent == "archive.zip" })

        let one = try engine.putBack(entryID: movedZip.id)
        XCTAssertEqual(one.moved.count, 1)
        XCTAssertTrue(exists(sample, "archive.zip"))
        XCTAssertFalse(exists(sample, "ZIP files"), "empty Mojo folder left behind")
        XCTAssertTrue(exists(sample, "Documents/sample.pdf"), "Put back moved more than one file")

        let rest = try engine.undo(runID: run.runID)
        XCTAssertTrue(rest.skipped.isEmpty, "\(rest.skipped)")
        XCTAssertEqual(try listing(sample), before)
    }

    func testEveryUndoStepIsLoggedFirst() throws {
        let (_, run) = try tidy(sample, engine: engine)
        _ = try engine.undo(runID: run.runID)
        let entries = try MoveLog.read(runID: run.runID, in: logFolder)
        for done in entries where done.kind == .undone {
            let about = entries.firstIndex { $0.kind == .aboutToUndo && $0.to == done.to }
            let doneIndex = entries.firstIndex(of: done)
            XCTAssertNotNil(about)
            if let about, let doneIndex { XCTAssertLessThan(about, doneIndex) }
        }
        XCTAssertEqual(entries.last?.kind, .runUndone)
    }
}
