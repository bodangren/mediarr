# TV home "New in …" rows + viewed-podcast retention — Plan

Spec: `spec.md`.

## Phase 1 — Clean baseline for the home file

- [x] Task: Commit the in-tree 2026-11-22 Next-up leftovers — be414161 (server `/api/playback/next-up` route,
  repository/service, client `next_up_section.dart`, home wiring, tests) after running their tests, so
  the home file is committed cleanly before this track's changes.

## Phase 2 — Server: episode feed, podcast filter, viewed-podcast retention

- [x] Task: `GET /api/media/library?type=episode` — 4db4222b — filed episodes newest first with series context;
  failing route test first, then implement.
- [x] Task: `GET /api/youtube/latest?podcast=1` — 4db4222b — include only podcast-shaped subscriptions (options
  `podcast: true` / `keepLatest >= 1`); failing route test first, then implement.
- [x] Task: Daily viewed-podcast removal — 4db4222b — `retentionEligible`/`planYoutubeRetention`/`runRetention`
  gain the podcast rule (viewed podcast episodes are candidates regardless of watchedAt age); unit
  tests for the rule and the daily plan; existing watched+7d rule unchanged.

## Phase 3 — TV client home rows

- [x] Task: Client API `getLibrary(type: …)` episode support — 4db4222b + `getYoutubeLatest(podcast: true)`;
  providers for New in Movies / Episodes / Podcasts.
- [x] Task: Replace the Movies and TV Shows rows — 4db4222b with the three "New in …" rows (landscape cards,
  focusable, opening movies/episodes/YouTube playback) and remove the now-unused providers/row widgets.
- [x] Task: Update/extend widget tests — e5f15acd (removed rows gone, new rows render from data); `flutter test
  --no-pub`, `flutter analyze --no-pub`.

## Phase 4 — Ship, verify, close

- [x] Task: Build/publish/install the APK, re-assert HOME; reload the engine when playback is idle; verify
  the two live routes and the daily retention wiring with real data. — The 161 build exposed a real
  defect on the device: the New in Episodes cards had no SxxExx line because `LibraryItem.fromJson`
  did not parse the new fields; fixed and pinned (`e5f15acd`), final build **1.4.5 / 163** published,
  installed and re-asserted (screenshot verified: New in Movies / New in Episodes with
  `Shrinking · S01E02` / New in Podcasts with channel·age, and the old Movies/TV Shows rows gone).
- [x] Task: Commit with notes, record the retention rule — 0e9bf4e5 where operators look, archive the track.
