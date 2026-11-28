Task: T16, Clean up rules and the Trash
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: Suggestions for old installers, duplicates and large files, and FileEngine.trash, which sends ticked files to the Trash, logs where each went, and never empties it. Undo and History's Put back bring trashed files back.

May change:
- MojoCore CleanUp/CleanUpFinder.swift, FileEngine/FileEngine+Trash.swift (new); FileEngine.swift (stub removed, test Trash hook); FileEngine+Undo.swift (trashed lines); Model (keptCopy, noTrash, aboutToTrash, Stay.size)
- MojoCore/Tests/MojoCoreTests/CleanUpTests.swift
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- Only files Mojo knows how to sort are suggested. Anything under What always stays, anything changed in the last 2 minutes, and anything a link points to is left out. A project folder lists nothing.
- A duplicate goes only while its kept copy is still there; the kept copy can't be sent even if asked.
- A drive with no Trash: the file stays and Mojo says why. It never deletes directly.
- Tests trash into a folder beside the sample, never the real Trash.
