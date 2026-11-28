import Foundation
import XCTest
@testable import MojoCore

/// T15 and T16: Clean up suggestions and the Trash. Every test uses a fresh
/// sample folder, and "the Trash" is a folder beside the sample, so no test
/// ever touches the Trash of the Mac it runs on.
final class CleanUpTests: XCTestCase {
    var sample: URL!
    var engine: FileEngine!
    var trashFolder: URL!
    /// The sample's big-video.mov is 1 MB in tests.
    let finder = CleanUpFinder(limits: CleanUpLimits(installerAgeDays: 30, largeFileBytes: 1_000_000))

    override func setUpWithError() throws {
        sample = try SampleFolder.make()
        engine = FileEngine(logFolder: SampleFolder.logFolder(for: sample))
        trashFolder = sample.deletingLastPathComponent().appendingPathComponent("Trash", isDirectory: true)
        engine.testTrashFolder = trashFolder
    }

    private func suggestion(_ list: CleanUpList, _ name: String) -> Suggestion? {
        list.suggestions.first { $0.facts.name == name }
    }

    private func trash(_ names: [String], from list: CleanUpList) throws -> RunResult {
        let ticked = Set(list.suggestions.filter { names.contains($0.facts.name) }.map(\.id))
        let plan = finder.trashPlan(list, ticked: ticked)
        let items = list.suggestions.filter { ticked.contains($0.id) }.map(\.facts)
        return try engine.trash(items, approval: Approval(approving: plan), plan: plan)
    }

    // MARK: Finding (read only)

    func testFindingChangesNothing() throws {
        let before = try listing(sample)
        _ = try finder.find(in: sample)
        XCTAssertEqual(try listing(sample), before)
    }

    /// T15: duplicates are found by contents, not names. One copy is kept.
    func testDuplicatesAreFoundByContents() throws {
        let list = try finder.find(in: sample)
        guard case .duplicate(let kept)? = suggestion(list, "dup-b.pdf")?.reasons.first else {
            return XCTFail("dup-b.pdf should be a duplicate")
        }
        XCTAssertEqual(kept.lastPathComponent, "dup-a.pdf")
        XCTAssertNil(suggestion(list, "dup-a.pdf"), "the kept copy is never suggested")
        XCTAssertTrue(list.keptCopies.contains(kept))
        // Same size, different bytes: not duplicates.
        XCTAssertNil(suggestion(list, "same-size-1.pdf"))
        XCTAssertNil(suggestion(list, "same-size-2.pdf"))
    }

    func testOldInstallersAndLargeFiles() throws {
        let list = try finder.find(in: sample)
        XCTAssertTrue(suggestion(list, "old-installer.pkg")?.reasons.contains {
            if case .oldInstaller = $0 { return true } else { return false }
        } == true)
        XCTAssertNil(suggestion(list, "installer.dmg"), "a new installer is not suggested")
        XCTAssertEqual(suggestion(list, "big-video.mov")?.reasons, [.largeFile])
        // The default limit is 1 GB, so the 1 MB sample file is not large.
        XCTAssertNil(try CleanUpFinder().find(in: sample).suggestions.first { $0.facts.name == "big-video.mov" })
    }

    /// Spec: anything under What always stays is left out.
    func testWhatAlwaysStaysIsNeverSuggested() throws {
        let list = try finder.find(in: sample)
        for name in ["script.swift", "mystery.xyz", "link-outside", "link-inside", "locked.pdf",
                     "just-saved.docx", "linked.pdf", "movie.mp4.crdownload", "MyApp", "Documents"] {
            XCTAssertNil(suggestion(list, name), name)
        }
    }

    func testProjectFolderListsNothing() throws {
        let list = try finder.find(in: sample.appendingPathComponent("ProjectRoot"))
        XCTAssertTrue(list.suggestions.isEmpty)
    }

    /// Spec: Clean up also looks in folders Mojo created.
    func testLooksInFoldersMojoMade() throws {
        let (_, run) = try tidy(sample, engine: engine)
        let list = try finder.find(in: sample, mojoFolders: run.foldersCreated)
        XCTAssertEqual(suggestion(list, "big-video.mov")?.facts.url.deletingLastPathComponent().lastPathComponent, "Videos")
        XCTAssertNotNil(suggestion(list, "old-installer.pkg"))
    }

    func testNothingTickedMeansNothingToTrash() throws {
        let list = try finder.find(in: sample)
        XCTAssertTrue(finder.trashPlan(list, ticked: []).moves.isEmpty)
    }

    // MARK: Trash

    /// Spec test: a ticked junk file is confirmed → it moves to the Trash,
    /// which is not emptied.
    func testTickedFileGoesToTheTrashAndStaysThere() throws {
        let list = try finder.find(in: sample)
        let result = try trash(["old-installer.pkg"], from: list)
        XCTAssertEqual(result.moved.count, 1)
        XCTAssertFalse(exists(sample, "old-installer.pkg"))
        let place = try XCTUnwrap(result.moved.first?.to)
        XCTAssertTrue(FileManager.default.fileExists(atPath: place.path), "the file must still be in the Trash")
        XCTAssertEqual(try contents(trashFolder, "old-installer.pkg"), "old pkg")
        let log = try History(logFolder: engine.logFolder).entries(runID: result.runID)
        XCTAssertTrue(log.contains { $0.kind == .trashed && $0.to == place })
    }

    /// Spec test: every copy of a duplicate is ticked → one copy is still kept.
    func testEveryCopyTickedStillKeepsOne() throws {
        let list = try finder.find(in: sample)
        let all = Set(list.suggestions.map(\.id) + list.keptCopies)
        let plan = finder.trashPlan(list, ticked: all)
        XCTAssertFalse(plan.moves.contains { list.keptCopies.contains($0.source) })
        let items = list.suggestions.filter { all.contains($0.id) }.map(\.facts)
        _ = try engine.trash(items, approval: Approval(approving: plan), plan: plan)
        XCTAssertTrue(exists(sample, "dup-a.pdf"))
        XCTAssertFalse(exists(sample, "dup-b.pdf"))
    }

    func testKeptCopyCannotBeSentEvenByHand() throws {
        let list = try finder.find(in: sample)
        let plan = finder.trashPlan(list, ticked: [])
        let kept = try FolderScanner().facts(for: sample.appendingPathComponent("dup-a.pdf"))
        XCTAssertThrowsError(try engine.trash([kept], approval: Approval(approving: plan), plan: plan))
        XCTAssertTrue(exists(sample, "dup-a.pdf"))
    }

    func testDuplicateStaysIfTheKeptCopyIsGone() throws {
        let list = try finder.find(in: sample)
        try SampleFolder.rename(sample.appendingPathComponent("dup-a.pdf"), to: "elsewhere.pdf") // safety-check: allow test renames a file in its own sample
        let result = try trash(["dup-b.pdf"], from: list)
        XCTAssertTrue(result.moved.isEmpty)
        XCTAssertEqual(result.failed.count, 1)
        XCTAssertTrue(exists(sample, "dup-b.pdf"))
    }

    func testFileChangedAfterTheListIsSkipped() throws {
        let list = try finder.find(in: sample)
        try SampleFolder.touch(sample.appendingPathComponent("old-installer.pkg"))
        let result = try trash(["old-installer.pkg"], from: list)
        XCTAssertEqual(result.skipped.first?.reason, .changedSincePlan)
        XCTAssertTrue(exists(sample, "old-installer.pkg"))
    }

    func testChangedPlanNeedsANewApproval() throws {
        let list = try finder.find(in: sample)
        let plan = finder.trashPlan(list, ticked: Set(list.suggestions.map(\.id)))
        var other = plan
        other.moves.removeLast()
        XCTAssertThrowsError(try engine.trash([], approval: Approval(approving: plan), plan: other))
    }

    func testTrashOnlyTakesFilesFromTheChosenFolder() throws {
        let list = try finder.find(in: sample)
        var plan = finder.trashPlan(list, ticked: Set(list.suggestions.map(\.id)))
        plan.moves[0].source = sample.appendingPathComponent("MyApp/Sources/main.swift")
        XCTAssertThrowsError(try engine.trash([], approval: Approval(approving: plan), plan: plan))
    }

    func testApplyRefusesACleanUpPlan() throws {
        let list = try finder.find(in: sample)
        let plan = finder.trashPlan(list, ticked: Set(list.suggestions.map(\.id)))
        XCTAssertThrowsError(try engine.apply(plan, approval: Approval(approving: plan)))
        XCTAssertTrue(exists(sample, "old-installer.pkg"))
    }

    // MARK: Getting files back

    func testUndoBringsTrashedFilesBack() throws {
        let before = try listing(sample)
        let list = try finder.find(in: sample)
        let result = try trash(["old-installer.pkg", "dup-b.pdf", "big-video.mov"], from: list)
        XCTAssertEqual(result.moved.count, 3)
        let undone = try engine.undo(runID: result.runID)
        XCTAssertEqual(undone.moved.count, 3)
        XCTAssertEqual(try listing(sample), before)
    }

    func testPutBackOneTrashedFileFromHistory() throws {
        let list = try finder.find(in: sample)
        _ = try trash(["old-installer.pkg", "dup-b.pdf"], from: list)
        let item = try XCTUnwrap(try History(logFolder: engine.logFolder).items(matching: "old-inst").first)
        XCTAssertEqual(item.state, .inTrash)
        _ = try engine.putBack(entryID: item.id)
        XCTAssertTrue(exists(sample, "old-installer.pkg"))
        XCTAssertFalse(exists(sample, "dup-b.pdf"))
        XCTAssertEqual(try History(logFolder: engine.logFolder).items(matching: "old-inst").first?.state, .putBack)
    }
}
