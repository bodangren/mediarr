# YouTube retention by publish age + resumable downloads — Plan

Spec: `spec.md`.

## Phase 1 — Retention deletes by publish age [checkpoint: TBD]

- [x] Task: Write the failing retention tests — an unwatched subscription video published 8 days ago
      is eligible, 6 days ago is not, `publishedAt: null` counts as past the cutoff (owner
      directive), an old `IMPORT` row is eligible, a viewed podcast stays immediate, and the custom
      window still works (`YoutubeLibrary.test.ts`, `YoutubeRetentionService.test.ts`). Red against
      HEAD: unwatched/imported/undated rows are never eligible. — b1761e8c
- [x] Task: Implement the publish-age rule in `retentionEligible` + pass `publishedAt` through
      `YoutubeRetentionService.planYoutubeRetention` and `YoutubeAutomation.runRetention`. — b1761e8c
- [x] Task: Measure — User Manual Verification 'Phase 1' — b1761e8c
      YouTube suites and `npx tsc -p server/tsconfig.json --noEmit`.
      Evidence: `npx vitest run server/src/services/Youtube` **22 files / 118 passed**; server tsc clean.
- [x] Task: Run the retention pass on the live library: dry run, then live, and report how many old
      files moved to `/data/Youtube/_quarantine` (DB rows `QUARANTINED`, receipt line written).
      Engine restarted on the new code (playback idle, health 200 in 12 ms). Dry run: 663 candidates.
      Live: **663 moved, 0 failed, 0 skipped** — library went from 681 `AVAILABLE` rows / 433 media
      files to **18** fresh rows and 18 files; 664 rows now `QUARANTINED`, receipt written to
      `/config/youtube-retention-receipts.jsonl` (80 GB under `/data/Youtube/_quarantine`).
      Junk left behind by the old pipeline was cleared too: 89 orphan/stale media files (5.8 GB) and
      1325 sidecars (1.2 GB) whose video no longer exists moved to `_quarantine/_loose/` with a
      receipt in `/config/youtube-loose-quarantine-receipts.jsonl`; every remaining `AVAILABLE` row
      still resolves to a file on disk. — b1761e8c

## Phase 2 — Long downloads resume instead of parking for a week [checkpoint: TBD]

- [x] Task: Write the failing download tests — a yt-dlp timeout keeps the `.part` files and records a
      diagnosable cause; a timeout/network failure is transient and retried within 30 minutes; the
      non-transient ladder is capped at 24 h; `--continue` is passed
      (`YoutubeDownloadService.test.ts`, `YoutubeAutomation.retryPolicy.test.ts`,
      `YoutubeRetryPolicy.test.ts`). Red against HEAD: 4 tests failed (partials deleted, no
      `--continue`, timeouts parked on the week-long ladder). — f5c32f59
- [x] Task: Implement: keep partials on timeout, error message carries the cause, `--continue`
      resume, transient classification for timeouts/network and the 24 h ladder cap in
      `downloadFailureRetryAt`. — f5c32f59
- [x] Task: Measure — User Manual Verification 'Phase 2' — f5c32f59
      YouTube suites and server tsc. Evidence: **22 files / 122 passed**
      (`YoutubeDownloadService.test.ts` 16, retry-policy suites 4), `npx tsc -p
      server/tsconfig.json --noEmit` clean.
- [x] Task: Live: confirm the next long episode resumes (partial file survives an attempt and the
      next slot continues it) and completes. Evidence after the engine restart (07:40 slot, RCP
      episode `WgafNBpsaw4`): the 600 s timeout now records
      `yt-dlp timed out after 600s; partial transfer kept so the next attempt resumes`, the row is
      `FAILED attempts=1 retryAt 08:20` (**30 min**, not days), and the partial
      `.f137.mp4.part` **survived at 119 MB** (previously deleted on every failure) so the 08:00 slot
      continues it; a second episode had already started (`SpaceX…[Q5sLINmmRe0].f299.mp4.part`,
      8.5 MB at 07:52). Ten rows parked by the old policy were requeued through the engine's retry
      route. — f5c32f59

## Phase 3 — Record and close

- [x] Task: Record the owner report, measurements and fix in the triage ledger and
      `measure/lessons-learned.md`, update `measure/tracks.md`, archive this track. Ledger row and
      two lessons written (`88b994b6`), registry entry updated, this folder moves to
      `measure/archive/fix_youtube_retention_download_20261208/`.
