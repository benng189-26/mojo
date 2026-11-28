# Safety review (T22), 2026-11-28

Each AGENTS.md rule, how the code keeps it, and how it is tested. For Ben to
read before release.

| Rule | How it is kept | Tested by |
|---|---|---|
| Only FileEngine may move, rename, label, trash or remove files, or make or remove folders | Every such call is in MojoCore/Sources/MojoCore/FileEngine/. scripts/safety-check.sh fails on any file-changing call anywhere else. The only allowed lines are 14 in test helpers, each tagged and printed. The app only reads (lists folders, reads file details and contents) and calls FileEngine. | safety-check.sh, and its --self-test fixture |
| Nothing changes without the user's approval | FileEngine.apply and FileEngine.trash refuse a plan unless its Approval matches its id and SHA-256 hash. The app makes an Approval only when the wand or Move to Trash is pressed, for exactly the plan on screen. Undo, Put back and the "stopped partway" notice each ask first. | ApprovalTests, FileEngineTests, CleanUpTests |
| Never overwrite a file | Moves and put-backs use renamex_np with RENAME_EXCL. A taken name, ignoring capitals, gets a number (moves) or is reported (put back). The Trash names clashes itself. | FileEngineTests, UndoTests, SafetyTests |
| Never permanently delete a file | No delete calls exist except one: during Undo, a lone .DS_Store inside an otherwise empty folder Mojo made (approved by Ben 2026-11-27). Folders are removed only with rmdir, which only removes empty folders. Clear history only hides lines. | UndoTests, HistoryTests |
| Never empty the Trash | No code empties it; safety-check.sh fails on emptyTrash. Clean up says space is freed only when the user empties it. | safety-check.sh, CleanUpTests |
| When unsure, leave the file and say why | Rules has a fixed order and anything unclear stays with a reason (20 reasons, each with a sentence in Words.swift). Files are re-read just before acting and skipped if changed, busy, locked, online-only or no longer sortable. | RulesTests, PlannerTests, FileEngineTests |
| Test only on sample folders | Every test makes a fresh folder with scripts/make-sample-folder.sh in the temporary folder; helpers refuse other paths; Clean up tests use a folder beside the sample as the Trash. | SampleFolder.swift |
| Never weaken or skip a safety test | SafetyTests.swift and safety-check.sh are unchanged since T06 except Ben-approved sample changes. | git history |
| No network access | No network entitlement; safety-check.sh fails on URLSession and other network APIs and on network entitlements. | safety-check.sh |

## Things to know

- **Crash safety:** each step is written and flushed to the log before it
  happens. After a crash Mojo reports the run and never moves anything again
  on its own (T10 decision 3).
- **Trash and the sandbox:** putting back a trashed file from inside the
  sandbox may be refused by macOS. Mojo then says to use Finder's Put Back,
  which is missing for iCloud files (T01 Q4). Test this by hand (release
  checklist).
- **Links:** Mojo never follows links, and a file a link points to stays.
  Finder aliases can't be read without resolving them, so a file an alias
  points to can still move.
- **Reading contents:** Clean up reads file contents to compare duplicates,
  and image subfolders read photo headers. Neither writes. Online-only files
  are never read, so nothing is downloaded.
- **Suggestion:** add setxattr and removexattr to safety-check.sh's patterns,
  so label changes outside FileEngine are caught too (both are in FileEngine
  only today). Not done, because the card says not to change the script
  without Ben.
