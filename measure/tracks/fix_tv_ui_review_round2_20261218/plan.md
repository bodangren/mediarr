# TV Client UI Review — Round 2 (1.4.11) — Plan

Spec: [spec.md](./spec.md). 1.4.10/168 device captures: `/tmp` review set; final captures go to
`device-20261107/screenshots/after-1.4.11/`.

## Phase 1 — Home, posters, menus, series chip [checkpoint: d1c1fa87]

- [x] Task: Home Continue Watching drops effectively-unstarted items (row + hero) — d1c1fa87
      `isResumeWorthy` in `continue_watching_section.dart`: position >= 30 s AND progress >= 1%.
      Applied in `HomeScreen` so the Continue Watching row and the hero selection share the
      filtered list. New `home_continue_watching_threshold_test.dart` pins the four live slivers
      (3 s / 17 s / 10 s / 11 s), a >30 s film at 0.48 %, the boundary, and a Home widget test.
- [x] Task: Move poster subtitle/watched markers off the art into the footer; label series watched counts — d1c1fa87
      `PosterCard`: artwork is clean; fixed 18 px footer status line shows the subtitle pill and
      `Watched` (movie) / `N watched` (series). Footer tests assert the badge rect is below the
      art, `Watched`/`10 watched` wording, and both markers together.
- [x] Task: Group Sort & filter into Sort / Show; rename the trigger to "Sort & filter" — d1c1fa87
      `TvContextAction.heading` (non-focusable; first action keeps autofocus); Movies and Series
      menus grouped; Movies trigger is `Sort & filter` at wide widths and `Sort` at narrow widths
      (the 800 px router test otherwise overflowed with Collections + search); Series always
      `Sort & filter`. `series_screen_test` asserts SORT/SHOW; `library_dpad_test` tracks the
      new focus label.
- [x] Task: Selected season chip shows "N watched" instead of a second tick — d1c1fa87
      `episode_list.dart`; `series_detail_screen_test` now expects `2 watched` and no `✓2`.

## Phase 2 — Music [checkpoint: 04d8ea9b]

- [x] Task: Album tiles get an opaque caption, visible artist, and generated fallback cover — 04d8ea9b
      Opaque `DecoratedBox` (no purple caption from the focus glow), artist under the title
      (`artistId` mapped from the loaded artists; Unknown Album tiles resolve to Iron Maiden /
      Megadeth / Metallica), initials gradient fallback cover; `_ArtistAvatar` and the fallback
      share a full-name-hashed palette colour. `music_round2_test` covers artist names, `IM`/`M`
      covers, the opaque tile colour.
- [x] Task: Tab-aware Music header, full Songs load, and a legend for the played ✓ — 04d8ea9b
      Header follows the tab (artists/albums/songs); Songs page limit 500 and `Songs · N` when
      complete (the 500 cap is still stated if partial); `played` legend when a played track is
      shown. `music_round2_test` asserts `3 albums`, limit 500, `Songs · 2`, legend.

## Phase 3 — Detail surfaces, Adult, Settings [checkpoint: 2ae3304d]

- [x] Task: Movie detail friendly subtitle names, Search beside the heading, labelled file card — 2ae3304d
      `_languageName` handles ISO 639-2/B + region tags (zho/chi/zh -> 中文, eng -> English);
      Search button sits 12 px after the Subtitles heading; `FileInfoCard` shows `File on disk`.
      Tests: `subtitle_models_test` (4 groups), `movie_detail_round2_test` (中文, Search within
      120 px of the heading, file label), file-card label assertion.
- [x] Task: Adult tags reach 4k/480p via state-tag dedupe + More tags; hide "No metadata" — 2ae3304d
      Full tag list kept; state tags render in row 1 only; quality tags first in row 2 (4k/480p
      visible), top 8 other tags, active hidden tags appended, `More tags (N)` opens
      `_AdultTagPickerDialog` (multi-select, applies live). `No metadata` line hidden when empty.
      Tests: `adult_round2_test` (4k/480p chips, no duplicate state tags, picker toggle),
      `adult_item_card_test` no-`No metadata`.
- [x] Task: Settings autoplay switch and navigation chevrons — 2ae3304d
      `_SettingsSwitch` (key `settings-autoplay-switch`), chevrons on Change server and Open
      Android home app; `settings_review_test` and `autoplay_test` pass.

## Phase 4 — YouTube and rail [checkpoint: 5c78b08d]

- [x] Task: YouTube All videos marks NEW items from publishedAt; inset the rail focus ring — 5c78b08d
      `YoutubeVideo.publishedAt` + `withLocalFreshness` (24 h window; today < 22 h else
      yesterday) applied to `_filtered`; rail `ListView` horizontal padding 5 px. Tests:
      `youtube_freshness_test`, `youtube_all_videos_test` NEW badge, `leanback_scaffold_test`
      rail inset.

## Phase 5 — Search [checkpoint: 2996b50e]

- [x] Task: Search keyboard hide/show toggle and a useful, non-duplicated empty state — 2996b50e
      Hide keyboard -> full-width results, focus on first result; Show keyboard -> first key.
      Empty pane shows Recent searches (large chips) or `Search your library`; no duplicate
      `Type to search...` prompt. `SearchKeyboard` accepts a focus node for its first key.
      Tests: `search_keyboard_toggle_test`, updated `search_screen_test` / `search_recents_test`.

## Phase 6 — Verify and ship [checkpoint: TBD]

- [x] Task: Targeted tests, full `flutter test --no-pub`, `flutter analyze --no-pub` — 2996b50e
      `flutter analyze --no-pub`: No issues found. Full `flutter test --no-pub`: **678 passed**
      (was 649; +29 new/updated tests across the 11 items). One intermediate failure — the
      800 px router test overflowed the Movies header after the trigger rename — fixed with the
      responsive `Sort` label (`d1c1fa87`).
- [~] Task: Build/publish/install APK 1.4.11/169, verify on the TV, re-capture changed screens
      **Built** `build/app/outputs/flutter-apk/app-release.apk` (60.0 MB, 21:55); **published** 1.4.11 /
      169 (sha256 `3d55a952…`, manifest 21:56). **Installed** 22:08:42 in a confirmed idle window
      (`playing:false` twice, 5 s apart); HOME re-asserted (`com.mediarr.mediarr_client/.MainActivity`);
      `versionName=1.4.11`, `versionCode=169`. On-device so far: the Adult screen shows the new
      `4k (4)` / `480p (2)` chips; 1.4.11/169 telemetry is arriving (29 smoke records before 22:27;
      the 6 adult-1924 player errors led to the stale-row track above). **Remaining:** the owner
      turned the TV off at ~22:33 (adb offline, ping no reply), so the changed screens have not yet
      been re-captured; the capture set `device-20261107/screenshots/after-1.4.11/` awaits the TV
      being back online. No functional regression seen on 1.4.11 in the telemetry.
- [ ] Task: Archive this track and update `measure/tracks.md`
      **TV re-capture checklist (pending; TV off since 22:33, re-checked 23:32–23:35 — adb empty, ping
      100% loss, LAN scan found no host on :5555).** Before capturing, confirm `playing:false` twice
      5 s apart; never tap while the owner is playing. Capture set goes to
      `device-20261107/screenshots/after-1.4.11/` (same names as the 1.4.10 baseline where possible):
      1. Home — Continue Watching excludes 0%/1% items; poster footers show `Watched` / `N watched`.
      2. Movies — poster footer badges; `Sort & filter` trigger; menu has `Sort` and `Show` headings.
      3. Series — same footer badges and grouped menu.
      4. Series detail — season chip ends with `· N watched`.
      5. Movie detail — subtitles show `中文`/`English`; Search sits ~12 px after the Subtitles
         heading; file card label `File on disk`.
      6. Music — opaque album cards with artist names / initials fallback; tab-aware header count;
         `Songs · N` (full list); `played` legend.
      7. YouTube → All videos — `NEW` badge on <24 h items; rail focus ring inset on any screen.
      8. Adult — `4k (4)` / `480p (2)` chips, `More tags (N)` picker; no `No metadata` on cards.
         Do not capture explicit art (omit or redact as in `07_adult_redacted.png`).
      9. Settings — autoplay switch; chevrons on `Change server` and `Open Android home app`.
      10. Search — Hide/Show keyboard toggle; full-width results; `Recent searches` /
          `Search your library` empty state; no duplicated prompt.
      Also re-confirm `dumpsys package com.mediarr.mediarr_client | grep versionName` = 1.4.11 / 169
      and HOME still resolves (`tv-launcher-recover.sh` if needed). Then update this task `[x]` with
      the capture commit, write `metadata.json`, archive the folder and mark the registry ARCHIVED.
