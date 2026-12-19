# Plan — TV owner console (#1–#6 + #7 audit)

Spec: [spec.md](./spec.md). Review: [device-20261107/backend-api-review-20261219.md](../../../device-20261107/backend-api-review-20261219.md).
Version train continues from 1.4.17 / 175.

## Phase 1 — #1 Releases & Wanted/Missing [checkpoint: TBD]

- [x] Task: Release picker + Grab from Movie/Series detail and a Wanted/Missing TV screen — 88dee9f2
      Client: `WantedItem` model + `getWanted` / `autoSearchMedia` / `searchAllWanted` API methods;
      `ReleasePickerScreen` (search results with seeders/size/quality/indexer, Select = Grab, Back,
      loading/empty/error); Movie detail Manage → "Search upgrades" and Series detail Manage →
      "Search missing episodes" + per-episode search open the picker (results no longer discarded);
      `WantedMissingScreen` (list of missing movies/episodes, Find releases + Auto search, Search
      all, Back) reached from a new **Manage** section in Settings. No backend change needed (all
      routes exist).
- [x] Task: Tests for the picker, wanted screen, detail wiring and Settings entry; full suite +
      analyze — ed758b34
      New release_picker_test / wanted_missing_test (10 tests), movie-detail Search-upgrades test
      now expects the picker, settings review expects the Manage section. Full suite **710
      passed**, analyze clean.
- [~] Task: Build/publish/install APK 1.4.18/176, TV verify the picker + Wanted/Missing (no real
      grabs on the TV), HOME re-assert — TBD
      Build started 16:33; the owner is watching Supernatural S02E06 (1673) — install waits for idle.

## Phase 2 — #2 Downloads & Activity [checkpoint: TBD]

- [ ] Task: Downloads & Activity TV screen (torrents with pause/resume/remove + progress; activity
      feed with failed-import retry; speed limits) reached from Settings → Manage — TBD
- [ ] Task: Client API additions + tests + build/publish/install 1.4.19/177 + TV verify — TBD

## Phase 3 — #3 TV-safe settings + subtitle settings [checkpoint: TBD]

- [ ] Task: Backend `GET/PATCH /api/settings/client` (redacted) and `GET/PUT /api/settings/subtitles`
      (wanted languages, provider status/keys write-only) with vitest + tsc — TBD
- [ ] Task: TV Settings sections: subtitle languages, providers status/keys, playback/download
      defaults; client API + tests + build/install + TV verify — TBD

## Phase 4 — #4 Library management + missing library routes [checkpoint: TBD]

- [ ] Task: Backend parity routes the SPA calls: `POST /api/library/rescan/movies|tv`,
      `DELETE /api/library/file`, `POST /api/library/link-movie`, plus fix-match/metadata search
      as needed; safe path allowlists; vitest + tsc — TBD
- [ ] Task: TV detail Manage actions: monitor/unmonitor, Rescan, Fix match, Delete (keep/delete
      files) with an in-TV confirmation defaulting to Keep/Cancel; deleteMovies/deleteSeries pass
      `deleteFiles`; tests + build/install + TV verify — TBD

## Phase 5 — #5 System panel [checkpoint: TBD]

- [ ] Task: Backend storage summary for all roots + DB + backups (extend `/api/dashboard/disk-space`
      or new `/api/system/storage`); tests + tsc — TBD
- [ ] Task: TV System screen: storage, health, scheduler jobs/trigger, tasks history, backups
      (list/create), logs tail, server version + update check; reached from Settings → Manage;
      client API + tests + build/install + TV verify — TBD

## Phase 6 — #6 YouTube & Music management [checkpoint: TBD]

- [ ] Task: YouTube management from TV: subscriptions list/add-by-URL/poll/remove, queue, per-video
      download/retry/delete-file; entry from the YouTube screen (`Manage`); tests + build/install +
      TV verify — TBD
- [ ] Task: Music management from TV: scan now, add by URL (ingest), delete track, receipts; entry
      from the Music screen; tests + build/install + TV verify — TBD

## Phase 7 — #6 Subtitle maintenance, add-title, activity/inbox, parity [checkpoint: TBD]

- [ ] Task: Subtitle maintenance on TV (delete/sync/scan, provider status) + backend
      language-profiles table/routes (`GET/POST/PUT/DELETE /api/subtitles/language-profiles`) —
      TBD
- [ ] Task: Add-title flow: metadata search from the TV Search screen (online tab) + request
      movie/series (`POST /api/media`, `POST /api/wanted`); `GET /api/discover/movies` +
      `/api/discover/movies/search` backend parity; tests + build/install + TV verify — TBD
- [ ] Task: Activity/notification centre: TV activity & notification surface + owner inbox/read
      state endpoint; cutoff-unmet (real implementation + routes), tags, import-series, series
      root-folders, movie refresh, per-file delete parity — TBD

## Phase 8 — #7 Security audit (report only) + archive [checkpoint: TBD]

- [ ] Task: Commit the read-only security audit (`device-20261107/security-audit-20261219.md`);
      verify key findings; **no code/config/DB actions on findings** — TBD
- [ ] Task: Archive this track and update `measure/tracks.md` — TBD
