# YouTube retention by publish age + resumable downloads — Plan

Spec: `spec.md`.

## Phase 1 — Retention deletes by publish age [checkpoint: TBD]

- [x] Task: Write the failing retention tests — an unwatched subscription video published 8 days ago
      is eligible, 6 days ago is not, `publishedAt: null` counts as past the cutoff (owner
      directive), an old `IMPORT` row is eligible, a viewed podcast stays immediate, and the custom
      window still works (`YoutubeLibrary.test.ts`, `YoutubeRetentionService.test.ts`). Red against
      HEAD: unwatched/imported/undated rows are never eligible. — PENDING_SHA
- [x] Task: Implement the publish-age rule in `retentionEligible` + pass `publishedAt` through
      `YoutubeRetentionService.planYoutubeRetention` and `YoutubeAutomation.runRetention`. — PENDING_SHA
- [ ] Task: Measure — User Manual Verification 'Phase 1': YouTube suites + `npx tsc -p
      server/tsconfig.json --noEmit`.
- [ ] Task: Run the retention pass on the live library: dry run, then live, and report how many old
      files moved to `/data/Youtube/_quarantine` (DB rows `QUARANTINED`, receipt line written).

## Phase 2 — Long downloads resume instead of parking for a week [checkpoint: TBD]

- [ ] Task: Write the failing download tests — a yt-dlp timeout keeps the `.part` files and records a
      diagnosable cause; a timeout/network failure is transient and retried within 30 minutes; the
      non-transient ladder is capped at 24 h; the row's `durationSeconds` reaches the downloader
      (`YoutubeDownloadService.test.ts`, `YoutubeAutomation.retryPolicy.test.ts`).
- [ ] Task: Implement: keep partials on timeout, error message carries the cause, `-c` resume,
      transient classification for timeouts/network and the 24 h ladder cap in
      `downloadFailureRetryAt`.
- [ ] Task: Measure — User Manual Verification 'Phase 2': YouTube suites + server tsc.
- [ ] Task: Live: confirm the next long episode resumes (partial file survives an attempt and the
      next slot continues it) and completes.

## Phase 3 — Record and close

- [ ] Task: Record the owner report, measurements and fix in the triage ledger and
      `measure/lessons-learned.md`, update `measure/tracks.md`, archive this track.
