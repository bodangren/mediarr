# Client-error triage loop bookkeeping — Plan

Spec: `spec.md`.

## Phase 1 — Keep the high-water mark honest [checkpoint: TBD]

- [~] Task: Keep the triage loop's bookkeeping under Measure. Advance
      `device-20261107/client-errors-seen.txt` to the newest triaged `receivedAt` whenever the log
      grows, record each new fingerprint's disposition in the plan, and route any P0/P1 fix to the
      track that owns it.
- [ ] Task: When the scheduled triage loop is retired, close this track (mark the mark-file
      hand-off in the scheduled task's own docs) and archive it.

## Triage ledger

| Date | Fingerprint | Severity | Disposition |
|---|---|---|---|
| 2026-11-27 22:09 | `resume seek did not take effect (enforceResume)` | playback | P2 fixed in `6fe5c1fa`, shipped APK 1.3.97/155 — owned by `feature_tv_home_redesign_20260924` |
| 2026-11-28 10:37 | `Health check failed: server unreachable` (route `/discovery`) | network | P2, transient engine stall (loop stalls 0.3–0.8 s during sidecar/embedded sweeps); no code change; residual follow-up owned by `fix_engine_stall_playback_20261126` |
| 2026-11-28 12:11 | 24 × `HTTP network GET /api/youtube/{queue,latest,videos}` / `GET /api/music/artists` :: receiveTimeout after 30 s | http | P1, engine starved by ffsubsync (event loop stalled 392 s) — fixed in `449b5fa`, track `fix_subtitle_sync_cpu_starvation_20261128` archived |
| 2026-11-28 12:37 | `HTTP network POST /api/youtube/videos/1069/progress :: connection errored` | http | P2, **operator-induced**: the engine was reloaded at 12:35 while the TV was mid-playback (the restart cut the progress POST). No code change; the mark and this table record it so the restart is not mistaken for a client defect |
| 2026-11-28 12:20 | Found during triage: `YoutubeVideo` 1069 AVAILABLE but audio-only → TV blank picture at 4.9 fps | playback-quality | P1, transcode-output validation added in `7bf155ee`, row repaired (720p re-fetch + profile transcode); track `fix_youtube_audioonly_available_20261128` archived |
| 2026-12-04 18:48 | `Health check failed: server unreachable` + 4 × `HTTP network GET /api/{music/artists,music/tracks,music/albums,series} :: connectionTimeout after 5 s` (route `/discovery`, APK 1.4.2/160) | network/http | P2, transient LAN outage as the TV rejoined the network after being offline since 2026-11-29 — the engine was healthy (health 200 in 2–6 ms; no restart since 11-29 20:45; no loop stall over 1.3 s in the window) and the burst produced no repeats; no code change. TV is back online and running the latest client. |
| 2026-12-05 14:10 | `HTTP network POST /api/playback/progress :: connectionError "No route to host"` (route `/playback`, APK 1.4.5/163) | http | P2, transient box network drop — `No route to host` is EHOSTUNREACH from the TV box; the engine was healthy (no relevant stall, server up), the box stayed awake on wlan0 (no suspend/resume in dmesg) and GMS logged `No real network` at 14:05. Only the final progress report of a stopped session was lost (last persisted progress 13:01). No code change; noted that a wired Ethernet link would remove this class of blip. |
| 2026-12-07 07:30 | **no records since 2026-12-06T04:46:13.311Z** although the owner watched until 22:04 | telemetry | **P1, found by auditing the silence**: the 2026-12-06 log holds exactly **60** records (59 `smoke` + 1 `http`) and then nothing, while `PlaybackProgress` (19:01, 21:17, 22:00, 22:04) and the engine's continuous "deferred while a playback session is active" lines (21:34–22:04) prove playback happened. `ErrorReporter` shared one `maxReportsPerSession = 60` cap across every severity, and the playback screen emits a `smoke` probe every 30 s — 30 minutes of viewing spent the budget, after which real failures were dropped silently for the rest of the app process (2026-11-28 and 2026-12-05 show the same 60-report ceilings). **Fixed in `8d281bb`** (own track `fix_client_telemetry_smoke_cap_20261207`): smoke gets a separate 480-report budget, failures keep 60; red-first tests pin both directions, full client suite 637 passed, analyze clean, published as APK **1.4.6 / 164**, installed 19:00 the same day (HOME re-asserted) and **live-verified**: the first 1.4.6 process logged **62 smoke probes** in one session, past the 60-record ceiling that used to silence telemetry. |
| 2026-12-06 12:12 | `HTTP network GET /api/series/58/similar :: receiveTimeout after 30 s` (route `/playback`, APK 1.4.5/163) | http | P2, first occurrence of this fingerprint in 928 records: the playback screen's similar-titles row (`_SimilarTitlesRowState._load` → `api_client.dart:1397`) hit Dio's 30 s receive timeout while `/api/series/:id/similar` needs a TVDB→TMDB find plus `/recommendations` + `/similar` round trips. The engine was not stalled at 12:12 (host Wi-Fi had no link events; largest loop stall that minute 775 ms) and a live probe of the same endpoint returns 200 in 3.7 s, so this was an upstream TMDB latency spike in the minute the box rejoined Wi-Fi. No code change; if it recurs, cache similar titles per media id (the payload is static) and cap the TMDB fetch timeout so the row hides instead of hanging. |
