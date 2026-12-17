# TV Client UI Review — Improvements — Plan

Spec: [spec.md](./spec.md). Screenshots: `device-20261107/screenshots/`.

## Phase 1 — Shared chrome: clock badge, focus ring, rail

- [~] Task: Dim and borderless-ify the clock badge (smaller type/padding, subtle scrim)
- [ ] Task: Unify custom-card focus rings (YouTube, Adult) to the white ring used by shared cards
- [ ] Task: Make all 8 rail destinations fit without clipping

## Phase 2 — Home

- [ ] Task: Bring Continue Watching above the fold; label the hero meta zero; two-line titles; brighter watched counts; hero progress bar

## Phase 3 — Series detail

- [ ] Task: Reserve the clock gutter so the top-right season chip is readable; move watched progress near the Play CTA; compact season chips

## Phase 4 — Movies

- [ ] Task: Lift Play/Manage above "More like this"; add a Back affordance; uniform two-line titles; loading shimmer instead of letter tiles; actionable Missing recs

## Phase 5 — Music

- [ ] Task: Truthful resume banner (threshold + elapsed/total); artist artwork/initials; compact header

## Phase 6 — YouTube

- [ ] Task: Owner-facing header; Latest row actions; Resume label/bar; consistent focus ring

## Phase 7 — Search and Settings

- [ ] Task: Search recents/suggestions; hide zero-count chips before a query; query focus ring; move Clear; left-aligned rows; distinct empty copy
- [ ] Task: Settings sections, single autofocus, consistent widths, clearer label, server status

## Phase 8 — Adult

- [ ] Task: "Needs review (N)" filter chip with warning accent; regroup chips and move Search to the header

## Phase 9 — Playback HUD

- [ ] Task: Fix time labels (no negative/zero total); buffering state/icon; labelled Stop; CC on/off state

## Phase 10 — Verify and ship

- [ ] Task: `flutter analyze --no-pub`, full `flutter test --no-pub`, targeted tests for changed behaviour
- [ ] Task: Build APK 1.4.9 / 167, publish, install on the TV, re-assert HOME, re-capture screenshots
- [ ] Task: Archive this track and update the registry
