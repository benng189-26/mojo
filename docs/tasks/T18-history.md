Task: T18, History
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: Search every file Mojo moved or sent to the Trash, ignoring capitals; Show in Finder; Put back one file; Clear history.

May change:
- MojoCore/Sources/MojoCore/History/History.swift
- MojoCore/Tests/MojoCoreTests/HistoryTests.swift (new)
- Mojo/App/HistoryView.swift (new)
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- Clear history only hides lines from the screen. Mojo's log stays, so Undo and Put back keep working, and nothing is deleted.
