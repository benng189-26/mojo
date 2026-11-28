# Release checklist (T23)

Ben does every step that signs, uploads or releases.

## 1. Build and tests (Ben's Mac)

```
swift test --package-path MojoCore
bash scripts/safety-check.sh
bash scripts/safety-check.sh --self-test     # checks the check: it must catch the planted fixture
xcodebuild -project Mojo/Mojo.xcodeproj -scheme Mojo -configuration Release build
```

All tests pass, the safety check passes, and the self-test catches the fixture.

## 2. Hand test with a sample folder only

Make one with `bash scripts/make-sample-folder.sh ~/Desktop/MojoTest` (never a real folder).

- [ ] Where should I look? → choose the sample. Quit and reopen: still Ready. Rename it in Finder → Check again asks to choose again (T09, T01 Q8).
- [ ] Sort my files → plan shows moves with label names, Always stays with reasons. Untick one, change one folder.
- [ ] Wave → about 3 seconds, Escape skips. Turn on Reduce Motion: no flying.
- [ ] Summary counts match Finder. Labels show in Finder beside existing ones.
- [ ] Undo → everything back, Mojo's folders gone, your existing Images folder stays.
- [ ] Clean up with Large files at 100 MB: dup-b.pdf, old-installer.pkg and big-video.mov listed, dup-a.pdf not. Nothing ticked. Move two to the Trash; they're in the Trash.
- [ ] History → search for one → Show in Finder, then Put back. If macOS refuses, the message says to use Finder's Put Back.
- [ ] Settings → image subfolders by month, then sort a folder with a real photo from your phone.
- [ ] Quit Mojo during a big tidy (`--many 2000`): on reopening it says the tidy stopped partway and offers Put them back.
- [ ] VoiceOver: each row reads its name, folder and label name.

## 3. Before signing

- [ ] Final name chosen and trademark checked; replace "Mojo" in the app, Info, docs/store-text.md.
- [ ] App icon and the fairy drawing.
- [ ] Version 1.0, build 1. Bundle id set to Ben's team.
- [ ] Entitlements: App Sandbox and user-selected read-write only. No network.
- [ ] docs/safety-review.md read.

## 4. Ship (Ben)

- App Store: Archive in Xcode → Distribute → App Store Connect; fill in docs/store-text.md; privacy "Data Not Collected"; submit for review.
- Or direct download: Archive → Developer ID → notarise → staple → zip or DMG.
