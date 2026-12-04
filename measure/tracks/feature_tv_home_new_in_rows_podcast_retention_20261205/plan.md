# TV home "New in …" rows + viewed-podcast retention — Plan

Spec: `spec.md`.

## Phase 1 — Clean baseline for the home file

- [~] Task: Commit the in-tree 2026-11-22 Next-up leftovers (server `/api/playback/next-up` route,
  repository/service, client `next_up_section.dart`, home wiring, tests) after running their tests, so
  the home file is committed cleanly before this track's changes.

## Phase 2 — Server: episode feed, podcast filter, viewed-podcast retention

- [ ] Task: `GET /api/media/library?type=episode` — filed episodes newest first with series context;
  failing route test first, then implement.
- [ ] Task: `GET /api/youtube/latest?podcast=1` — include only podcast-shaped subscriptions (options
  `podcast: true` / `keepLatest >= 1`); failing route test first, then implement.
- [ ] Task: Daily viewed-podcast removal — `retentionEligible`/`planYoutubeRetention`/`runRetention`
  gain the podcast rule (viewed podcast episodes are candidates regardless of watchedAt age); unit
  tests for the rule and the daily plan; existing watched+7d rule unchanged.

## Phase 3 — TV client home rows

- [ ] Task: Client API `getLibrary(type: …)` episode support + `getYoutubeLatest(podcast: true)`;
  providers for New in Movies / Episodes / Podcasts.
- [ ] Task: Replace the Movies and TV Shows rows with the three "New in …" rows (landscape cards,
  focusable, opening movies/episodes/YouTube playback) and remove the now-unused providers/row widgets.
- [ ] Task: Update/extend widget tests (removed rows gone, new rows render from data); `flutter test
  --no-pub`, `flutter analyze --no-pub`.

## Phase 4 — Ship, verify, close

- [ ] Task: Build/publish/install APK **1.4.3 / 161**, re-assert HOME; reload the engine when playback
  is idle; verify the two live routes and the daily retention plan with real data.
- [ ] Task: Commit with notes, record the retention rule where operators look, archive the track.
