# Spec — YouTube retention must delete by publish age, and downloads must not park for a week

Owner report 2026-12-08 (verbatim): *"Existing Youtube videos are not being deleted after seven days.
There are still more than 100 videos on disk. Not all newly published videos from subscriptions are
being downloaded in a timely manner."* Follow-up directive: *"You can assume that any video without
'Published at' is past the cutoff."*

## Defect 1 — Retention deletes only *watched* videos

`retentionEligible` (`server/src/services/YoutubeLibrary.ts:162`) requires `isWatched`; the only
age-based rule uses `watchedAt`. The owner asked for **all YouTube videos older than a week** to go
(2026-12-05), but today nothing is deleted unless it was watched.

Measured against the live library (2026-12-08 06:40):

- 433 video files on disk, **412 older than 7 days** (18 fresh).
- 681 `AVAILABLE` rows: 251 `IMPORT` (old archive, 2026-11-08), 378 `SUBSCRIPTION` rows from
  2026-11-08/09 whose subscription was removed, plus 52 current-subscription rows.
- 586 `AVAILABLE` rows have **`publishedAt` null** (all from the 2026-11-08/09 import).
- The nightly `youtube-retention` job has produced `candidates: 0` on every run since 2026-12-02
  (`/config/youtube-retention-receipts.jsonl`), so the disk never shrank.

## Defect 2 — Long downloads time out, lose their progress, and park for up to a week

- `YoutubeDownloadService` runs yt-dlp with a fixed **600 s** timeout and deletes the `.part` files on
  failure (`cleanupPartial`). Long RCP podcast episodes (~1 h, 1080p over the Astrill tunnel) cannot
  finish in 600 s, so every attempt restarts from zero.
- `downloadFailureRetryAt` (`YoutubeAutomation.ts:319`) walks `30 min → 6 h → 24 h → 7 days` for
  anything that is not "Requested format is not available". Live rows: `id 1117/1110/1111/1107/1105/…`
  sit `FAILED` with `retryAt` on 2026-12-09…13; `id 1120` failed twice today and was pushed to
  2026-12-08 12:50. Short videos download fine, so the queue is not starved — long episodes just
  never complete.
- The stored error is only `Command failed: <the whole command line>` (417 chars), with no stderr, so
  the failure cause is invisible in the DB and receipts.

## Requirements

1. Retention is **publish-age based**: an `AVAILABLE` YouTube video whose publish date is older than
   `retentionDays` (7) is quarantined — watched or not. A video with **no publish date counts as past
   the cutoff** (owner directive). Applies to subscription rows and to imported archive rows (the
   owner counts them as "videos on disk"); the quarantine engine keeps every file recoverable.
   Viewed podcast episodes still leave on the daily pass immediately (owner request 2026-12-05) and
   the hourly keep-newest-N pass is unchanged.
2. A timed-out yt-dlp download **keeps its partial files** so the next attempt resumes, and a timeout
   (or a network failure) is **transient**: retried within ~30 minutes, not parked for days. The
   retry ladder for real failures is capped at **24 h** instead of 7 days.
3. The stored failure message names the cause (timeout vs. stderr tail) so receipts are diagnosable.

## Acceptance

- Red-first tests: an unwatched subscription video published 8 days ago is eligible; one published 6
  days ago is not; `publishedAt: null` is eligible; an old `IMPORT` row is eligible; a fresh viewed
  podcast is still eligible. Download tests: a timeout keeps the `.part` files and is classified
  transient (retry ≤ 30 min), and `retryDelayMs` never exceeds 24 h.
- `npx vitest run` for the YouTube suites and `npx tsc -p server/tsconfig.json --noEmit` clean.
- Live: run the retention plan against the real library (dry run first, then live) — the 400+ old
  files move to `/data/Youtube/_quarantine` with a receipt, and the DB rows become `QUARANTINED`.
- Live: the next long download resumes instead of restarting and completes over consecutive slots.
