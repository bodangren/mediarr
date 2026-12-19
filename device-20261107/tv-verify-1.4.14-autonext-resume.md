# TV 1.4.14 / 172 — auto-advance resume fix (2026-12-19)

Track `fix_tv_autonext_resume_20261219`. Owner report 09:48: *"Automatic next episode play has been
jumping to the middle of the next Supernatural episode."*

## Measured

- S02E04 (id 1663, 42:15): the owner resumed it from Continue Watching at **26:07** (progress 1567 s
  saved when they paused at 07:40); it finished at 2530/2535 (09:47:11).
- The auto-advance opened S02E05 (id 1668, 40:05) — which had **no progress of its own** — at
  **26:07**. The owner saw it, reported at 09:48:48, and seeked back: the row was 66 s at 09:49:00.
- It recurred at S02E05's end: S02E06 (id 1673) reached 111 s at 10:30:14 (~2 min after the
  transition), i.e. the owner seeked back again; they stopped S02E06 at 319 s (13%) at 10:33:42 and
  sent **"Install"** at 10:44.
- Root cause: `PlaybackScreen._playCurrentItem` always seeded `resumeFrom` with
  `widget.resumeFrom` (the route's **opened** item resume) and took
  `max(manifest.resume, widget.resumeFrom)`. On an advance the manifest resume is the **next**
  item's own (0 for S02E05/S02E06), so the first item's 26:07 won. The same carryover affected
  YouTube Play all (next video opened at the first video's resume — measured 5:54 in the red test)
  and the error screen's Retry after an auto-advance failure (`onRetry: _playCurrentItem`).

## Fix — `d1969325`

- `_advancedToQueueItem` set in `_advanceToNext`, persists across `_playCurrentItem` (so Retry of an
  advanced item keeps the rule). `_playCurrentItem` seeds
  `resumeFrom = _advancedToQueueItem ? Duration.zero : widget.resumeFrom`; the manifest comparison
  is now `manifestResume > resumeFrom`. The opened item keeps `max(manifest, caller)`; Replay still
  passes `Duration.zero`; advanced episodes open at their own manifest position or 0:00; advanced
  YouTube videos open at 0:00. (Quirk kept: YouTube queue items carry no resume of their own, so
  "Play all" now starts later videos at 0:00 instead of the first video's resume.)
- Tests red first: no-progress next episode opened at **26:07** (now 0:00); next episode with a
  600 s own position opened at **26:07** (now 600 s); Retry at **26:07** (now 600 s); YouTube Play
  all next video at **5:54** (now 0:00). Targeted 258 playback + home tests, full **694 tests**,
  `flutter analyze --no-pub` clean (full suite ran at `--concurrency=2` while the owner watched
  S02E05 and the engine was in a `subtitle-sync` pass; the playback continued, no client errors).

## Build and install

- Built 10:06 (`53e6e3425429e9db856dcb57787be908072cac6003cb73d8800bd015de2c21bb`, 59,986,041
  bytes), published 10:07 (manifest versionCode **172** / versionName **1.4.14**).
- Installed 10:45 after the owner's "Install", with the TV idle (`/api/playback/session`
  `playing:false`, sessions `[]`); HOME re-asserted (`com.mediarr.mediarr_client/.MainActivity`,
  `isDefault=true`); `versionName=1.4.14`, `versionCode=172`; app resumed at Home.
- The TV was restored to Home at 10:50 and 11:07.

## TV check status

- Install, launch, HOME and version verified on the device.
- The auto-next **behaviour** is covered by the red→green tests above. An on-device replay was not
  separately captured: the natural next confirmation is the owner's S02E06 → S02E07 transition
  (S02E06 is at 319 s / 13%; S02E07 (id 1686) has no progress, so with 1.4.14 it must open at
  0:00 — the 1.4.13 carryover would open it at 319 s). The YouTube "Play all" device check was
  skipped because its next item (Reading Unhinged, resume 14:06) would have had its saved place
  overwritten; the 5:54 → 0:00 behaviour is unit-verified.

## Triage note

The only client records around the fix were `playback-frames` smoke (1.4.13, then 1.4.14 not yet
playing): no non-smoke errors since 2026-12-19T02:15:31Z; marks advanced through
`2026-12-19T02:36:31.014Z` (`080f1bb9`).
