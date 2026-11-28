Task: T13, Wand animation
Level: Smart
Status: built by Claude 2026-11-28 after Ben said "don't need to wait me - finish all the remaining steps"; waiting for a run on Ben's Mac

Goal: The wave after the files have moved: about 3 seconds, at most 5 file trips, Skip or Escape goes to the summary, Reduce Motion fades instead of flying.

May change:
- Mojo/App/WaveView.swift (new)
- docs/handoff.md, docs/decisions.md, this card

Must not change: SafetyTests.swift, scripts/safety-check.sh, entitlements

Notes:
- The files move first; the animation only shows the real result (spec: Animation rules).
- No sound.
