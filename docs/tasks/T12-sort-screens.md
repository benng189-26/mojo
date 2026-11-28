Task: T12, Sort screens
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: Meet, choose folders, looking, plan, summary, undo confirm, undone, and the notice for a tidy that stopped partway. The Approval is made only when the wand is pressed, for exactly the plan on screen.

May change:
- Mojo/App/RootView.swift, PlanView.swift, SummaryView.swift, SortModel.swift, Words.swift (new)
- Mojo/App/MojoApp.swift, FoldersModel.swift, FoldersView.swift; ContentView.swift removed
- Mojo/Mojo.xcodeproj/project.pbxproj (new files)
- MojoCore Planner.retargeting ("change folder"); FileEngine step 1 accepts a user-chosen category
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- Any change on the plan screen (untick, change folder) makes a new plan and a new hash, so an old Approval can't be reused.
- Scanning and moving run off the main thread inside the folder's own access; Cancel (Escape) stops looking.
- Undo asks "Undo this tidy?" first and lists the folders that will be removed.
- A tidy that stopped partway shows on the first screen with Put them back… (asks first) and Keep as it is. Mojo never acts on it by itself (T10 decision 3).
