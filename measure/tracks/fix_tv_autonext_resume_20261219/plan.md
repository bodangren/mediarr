# Plan — Auto-advance resume carryover

Spec: [spec.md](./spec.md).

## Phase 1 — Fix and test [checkpoint: d1969325]

- [x] Task: Failing tests for the carryover — episode auto-advance, Retry, YouTube Play all — d1969325
      Next episode with no resume / its own resume, Retry after an auto-advance failure, and
      YouTube Play all. Red first: S02E04 resumed at 26:07 → auto-advance opened S02E05 at **26:07** instead of
      0:00; with a 600 s own position it opened at **26:07** instead of 600; Retry after a failed
      auto-advance open at **26:07** instead of 600; YouTube Play all's next video at **5:54**
      instead of 0:00. Probe episode: S02E04 (1663) resumed at 26:07, finished 2530/2535 at
      09:47:11; S02E05 (1668) had no progress of its own.
- [x] Task: Bind the initial resume to the opened item only; queue items use their own manifest resume — d1969325
      `playback_screen.dart`: `_advancedToQueueItem` (set in `_advanceToNext`, persists across
      `_playCurrentItem` so the error screen's `onRetry: _playCurrentItem` keeps the rule).
      `_playCurrentItem` seeds `resumeFrom = _advancedToQueueItem ? Duration.zero :
      widget.resumeFrom`; the manifest comparison is now `manifestResume > resumeFrom` (no
      `widget.resumeFrom` on the right), so an advanced item opens at its own manifest position
      (or 0) and the initial item keeps `max(manifest, caller)`. Replay still passes
      `resumeFrom: Duration.zero` directly. YouTube Play all: no manifest branch, advanced →
      `Duration.zero`.
- [x] Task: Targeted tests, full `flutter test --no-pub`, `flutter analyze --no-pub` — d1969325
      Targeted 258 playback + home tests green; `flutter analyze --no-pub`: clean; full suite
      **694 passed** (ran at `--concurrency=2` while the owner watched S02E05, engine also in the
      09:57 `subtitle-sync` heavy pass — the playback continued; no client errors). Full suite log
      `/tmp/full_suite_1.4.14.log` on the host.

## Phase 2 — Ship and verify [checkpoint: TBD]

- [~] Task: Build/publish/install APK 1.4.14/172 in an idle window, HOME re-assert, TV check —
      TBD
      Built 10:06 (sha256 `53e6e3425429e9db856dcb57787be908072cac6003cb73d8800bd015de2c21bb`,
      59,986,041 bytes), published 10:07 (manifest versionCode 172 / versionName 1.4.14).
      **Install pending an idle window:** the owner is watching Supernatural S02E05 (id 1668,
      playing; ~27/40 min at 10:14, ends ~10:28); I will not restart the app mid-episode. The
      running 1.4.13 route keeps S02E04's 26:07 resume, so its auto-next at the end will jump
      again until 1.4.14 is installed. Device check planned on the idle window: play YouTube
      "SpaceX Insider" (9:31, own resume 8:35) to the end and let the countdown auto-advance —
      the next video must start at 00:00, not 8:35 (the 1.4.13 carryover); re-check Back
      hide/exit. Then HOME re-assert, version 1.4.14/172 verified, archive.
- [ ] Task: Archive this track and update `measure/tracks.md` — TBD
      Evidence doc to write: `device-20261107/tv-verify-1.4.14-autonext-resume.md`; captures
      `screenshots/after-1.4.14/`.
