Task: T14, Wording and accessibility
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: Every reason something stays, every label colour and every warning in one place (Words.swift), shown on screen and read by VoiceOver. Colour is never used alone: each label shows its name.

May change:
- Mojo/App/Words.swift and accessibility labels in each screen
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- Grey is written the British way on screen; Finder's own name stays Gray in the tag.
- Keyboard: Return is the main button, Escape is Back, Cancel or Skip on every screen.
