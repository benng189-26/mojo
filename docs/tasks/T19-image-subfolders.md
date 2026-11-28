Task: T19, Image subfolders
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: Optional: photos go into folders inside Images by month taken (2026-11) or by camera, read from the photo's own details with ImageIO. A photo without that detail stays in the main Images folder. Off by default.

May change:
- MojoCore Scanner/PhotoDetails.swift (new); Planner.addingImageSubfolders; PlannedMove.subfolderName; FileEngine makes and logs the subfolder; Undo removes it if empty
- MojoCore/Tests/MojoCoreTests/HistoryTests.swift (subfolder tests)
- Mojo/App/SettingsView.swift (new)
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- Changing a photo's folder on the plan screen drops its subfolder.
