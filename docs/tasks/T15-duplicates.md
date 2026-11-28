Task: T15, Duplicate finder
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: Exact duplicates found by size first, then SHA-256 of the contents. The oldest copy (then the one nearest the top, then by name) is kept and never listed. Read only.

May change:
- MojoCore/Sources/MojoCore/CleanUp/CleanUpFinder.swift (new)
- MojoCore/Tests/MojoCoreTests/CleanUpTests.swift (new)
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- Duplicates are compared within one chosen folder (and the folders Mojo made in it), not across chosen folders.
