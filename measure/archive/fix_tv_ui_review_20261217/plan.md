# TV Client UI Review — Improvements — Plan

Spec: [spec.md](./spec.md). Screenshots: `device-20261107/screenshots/`.

## Phase 1 — Shared chrome: clock badge, focus ring, rail [checkpoint: f6bfed95]

- [x] Task: Dim and borderless-ify the clock badge (smaller type/padding, subtle scrim) — f6bfed95
- [x] Task: Unify custom-card focus rings (YouTube, Adult) to the white ring used by shared cards — f6bfed95
- [x] Task: Make all 8 rail destinations fit without clipping — f6bfed95

## Phase 2 — Home [checkpoint: f6bfed95]

- [x] Task: Bring Continue Watching above the fold; label the hero meta zero; two-line titles; brighter watched counts; hero progress bar — f6bfed95

## Phase 3 — Series detail [checkpoint: f6bfed95]

- [x] Task: Reserve the clock gutter so the top-right season chip is readable; move watched progress near the Play CTA; compact season chips — f6bfed95
      Follow-up `dbdbd800`: the selected chip's built-in white checkmark was a second tick beside
      the label's violet one; `showCheckmark: false` + widget test (episode_list suite 13). Episode
      rows already carry the violet `check_circle` for watched episodes (no code change needed).

## Phase 4 — Movies [checkpoint: f6bfed95]

- [x] Task: Lift Play/Manage above "More like this"; add a Back affordance; uniform two-line titles; loading shimmer instead of letter tiles; actionable Missing recs — f6bfed95

## Phase 5 — Music [checkpoint: f6bfed95]

- [x] Task: Truthful resume banner (threshold + elapsed/total); artist artwork/initials; compact header — f6bfed95

## Phase 6 — YouTube [checkpoint: f6bfed95]

- [x] Task: Owner-facing header; Latest row actions; Resume label/bar; consistent focus ring — f6bfed95

## Phase 7 — Search and Settings [checkpoint: f6bfed95]

- [x] Task: Search recents/suggestions; hide zero-count chips before a query; query focus ring; move Clear; left-aligned rows; distinct empty copy — f6bfed95
- [x] Task: Settings sections, single autofocus, consistent widths, clearer label, server status — f6bfed95

## Phase 8 — Adult [checkpoint: f6bfed95]

- [x] Task: "Needs review (N)" filter chip with warning accent; regroup chips and move Search to the header — f6bfed95

## Phase 9 — Playback HUD [checkpoint: f6bfed95]

- [x] Task: Fix time labels (no negative/zero total); buffering state/icon; labelled Stop; CC on/off state — f6bfed95
      Client change in `playback_screen.dart` (plus the FR-widget CC-icon expectation); the server
      `review=1` adult filter was deployed at 22:39:30 and verified live.

## Phase 10 — Verify and ship [checkpoint: c7fe21dc]

- [x] Task: `flutter analyze --no-pub`, full `flutter test --no-pub`, targeted tests for changed behaviour — f6bfed95
      643 client tests (4 new: playback HUD + search recents), analyze clean, server tsc clean,
      adult route tests 13/13. After the doubled-check fix (`dbdbd800`): analyze clean, full suite
      **644 passed**. After the extra coverage tests (`f15120b0`: Music resume threshold 3,
      Settings single autofocus 1): analyze clean, full suite **648 passed**. After the hero-band
      fit fix (`c7fe21dc` + `home_hero_fit_test.dart`): analyze clean, full suite **649 passed**.
- [x] Task: Build, publish, install and verify on the TV; re-capture screens — c7fe21dc
      **1.4.9 / 167** (sha `3703958c…`) installed 06:34 (versionName=1.4.9, HOME re-asserted) after
      the TV came back online at 06:30. On-device verification of 1.4.9:
      - Series detail (American Dad!, How I Met Your Mother): clock badge no longer overlaps the
        season chips; selected chip shows one violet check; watched progress (`10 of 405 watched` /
        `88 of 221 watched`) sits directly under Play; watched episode rows show `check_circle` and
        an in-progress row shows its bar; `Back` is visible.
      - Search: no `· 0` chips before a query; keyboard rows left-aligned; Clear separated from
        Backspace; focus ring on the `A` key; prompt intact.
      - Home: Continue Watching now leads above the fold and the hero meta/progress bar render,
        but the Resume/Details/Search row was clipped at the hero's bottom edge (band 0.32 was
        shorter than its content).
      - Fix `c7fe21dc`: band 0.34 + tightened gaps/title/overview + 720 px fit test.
      - **1.4.10 / 168** (sha `a60b174e…`) built, published 06:48, installed 06:50 after an idle
        `playing:false` window, versionName=1.4.10, HOME re-asserted. Home verified on device:
        the whole action row is inside the band and Continue Watching is above the fold.
      - Screenshots: `device-20261107/screenshots/after-1.4.9/` (Home 1.4.10 `00_home.png`, Series
        detail `01_series_detail.png` / `01b_series_detail_himym.png`, Search `08_search.png`).
- [x] Task: Archive this track and update the registry — c7fe21dc
