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

## Phase 10 — Verify and ship

- [x] Task: `flutter analyze --no-pub`, full `flutter test --no-pub`, targeted tests for changed behaviour — f6bfed95
      643 client tests (4 new: playback HUD + search recents), analyze clean, server tsc clean,
      adult route tests 13/13. After the doubled-check fix (`dbdbd800`): analyze clean, full suite
      **644 passed**. After the extra coverage tests (`f15120b0`: Music resume threshold 3,
      Settings single autofocus 1): analyze clean, full suite **648 passed**.
- [~] Task: Build APK 1.4.9 / 167, publish, install on the TV, re-assert HOME, re-capture screenshots
      Built **1.4.9 / 167** (59.9 MB) and published (manifest sha256 `55a14db4…`, 2026-12-17T14:43:28Z);
      engine restarted 22:39:30 after `playing:false` and the new `review=1` filter verified live
      (`/api/adult/items?review=1` → total 1, the one needsReview item). **INSTALL PENDING:** at
      22:45 the TV was offline (`ping` 100 % loss, ARP FAILED, `adb` No route to host), so the APK is
      not on the device yet. When the TV is back:
      `adb -s 192.168.10.60:5555 install -r /data/mediarr-config/client-updates/mediarr-client-167.apk`,
      `bash automation/scripts/tv-launcher-recover.sh`, confirm `versionName=1.4.9`, re-capture the
      screens (Home, Series detail, Playback HUD, Search) and archive this track.
- [ ] Task: Archive this track and update the registry
