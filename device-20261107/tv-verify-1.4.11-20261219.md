# TV verification — 1.4.11 / 169 changed screens (2026-12-19 05:57–06:14)

Track `fix_tv_ui_review_round2_20261218`, Phase 6. APK **1.4.11 / 169** (built 2026-12-18 21:55,
published 21:56, installed 22:08:42) had its changed screens re-captured on the TV after it came back
online at ~05:55 on 2026-12-19. Captures: `device-20261107/screenshots/after-1.4.11/` (1920×1080).

## Device state

- `dumpsys package com.mediarr.mediarr_client`: `versionName=1.4.11`, `versionCode=169`.
- HOME still resolves to the client: `cmd package resolve-activity --brief -a MAIN -c HOME` →
  `com.mediarr.mediarr_client/.MainActivity` (`isDefault=true`). No reinstall/re-assert needed.
- Engine health 200; `/api/playback/session` `playing:false` before and after the capture pass.
  The app was left on Home; the owner's playback was not touched.
- The TV had been off since 22:33; it answered ping and `adb connect 192.168.10.60:5555` at 05:56.

## Per-screen results

| # | Screen | What was confirmed on 1.4.11 | Evidence |
|---|--------|------------------------------|----------|
| 1 | Home | Hero `Alien: Earth`; Continue Watching shows Alien: Earth 74%, Ted Lasso 24%, Ted Lasso 14%, Predator: Badlands 9%. The API returned The Expanse at 0.12% (3 s), American Dad! at 1.29% (17 s) and How I Met Your Mother at 0.77% (10 s); all three are absent from the row and hero (threshold = position ≥ 30 s and ≥ 1%). | `00_home.png`; `/api/playback/continue-watching` read-only |
| 2 | Movies | Footer badges `✓ Watched` on 50 First Dates / The Accountant / The Accountant²; `Sort & filter` trigger; menu shows `SORT` (Title A–Z, Year newest, Recently added) and `SHOW` (All movies, Monitored, Unmonitored). | `02_movies.png`, `02_movies_sort_menu.png`; UI dump |
| 3 | Series | Footers `✓ 10 watched` (American Dad!), `✓ 45 watched` (Archer), `✓ 14 watched` (Firefly); `Sort & filter`; menu `SORT` (Title A–Z, Year newest, Most watched) and `SHOW` (All series, Monitored, Unwatched, Missing episodes). | `03_series.png`, `03_series_sort_menu.png`; UI dump |
| 4 | Series detail (Archer) | Season chips end with `· N watched`: `S3 10/10 · 10 watched`, `S4 13/13 · 3 watched`, `S8 8/8 · 6 watched`, etc.; `Resume S08E06 · 13:24`; `45 of 151 watched`. | `01_series_detail.png`; UI dump |
| 5 | Movie detail (50 First Dates) | Subtitle chip `中文`; `Subtitles` heading with the `Search` button immediately after it; `File on disk` card; subtitle rows include `中文`. | `10_movie_detail.png`, `10_movie_detail_subtitles.png`; UI dump |
| 6 | Music | Artists tab header `21 artists`, initials+pills tiles with `N albums · N songs`; Albums tab header `46 albums`, opaque cards with art + album title + artist + song count; Songs tab `464 songs` header, `Songs · 464`, `played` legend with ✓, 464-row list. | `04_music.png`, `04_music_albums.png`, `04_music_songs.png`; UI dump |
| 7 | YouTube | Header `22 videos · 1 new`; `NEW · today` on Jim Cramer in the Latest row and on the same card in All videos; All videos grid shows NEW badges; the selected rail pill is fully inside the 5 px inset. | `06_youtube.png`, `06_youtube_all_videos.png`; UI dump |
| 8 | Adult | Header `Adult · 199 items`; chip rows show `1080p (92)`, `720p (54)`, **`4k (4)`**, **`480p (2)`**, `Asian (29)`, … and **`More tags (62)`**; the More tags dialog (`All tags`, 1080p/720p/Asian/…) opens; cards show title/quality/KEPT with no `No metadata` line. | `07_adult_header_strip.png` (top strip), `07_adult_redacted.png` (grid blacked out), `07_adult_more_tags.png` (dialog only); UI dump |
| 9 | Settings | `Autoplay next episode` switch (On); `Change server` and `Open Android home app` rows with chevrons; `Server http://192.168.10.65:5174`, `Status Connected`; `Client build 1.4.11 (169)`. | `09_settings.png`; UI dump |
| 10 | Search | Empty state `Search your library / Type a title to begin.`; `Hide keyboard` button; hiding it makes the field full-width and shows `Show keyboard`; typed `ARCHER` on the on-screen keys → `All · 7 / Movies · 0 / Series · 1 / Episodes · 6`, results start at x=278 (full width) with the keyboard hidden, `Show keyboard` at the top right. Query cleared afterwards; no recent search was left behind. | `08_search.png`, `08_search_keyboard_hidden.png`, `08_search_results.png`, `08_search_results_full.png`; UI dump |

Also confirmed on the changed screens: the 1.4.11 text-scale labels (`S8 8/8 · 6 watched`),
the poster footer lines only show a subtitle pill + status (no badge over the art), and the
`Watched`/`N watched` labels are in the footer.

## Observations (not blockers)

- **Stale YouTube freshness after the box sleeps.** The YouTube screen loaded at ~22:27 on
  2026-12-18 (when 5 videos were inside the 24 h window) was still showing `5 new` after the box
  woke at 05:55; the All videos grid, which loaded fresh, correctly showed only `1 new`
  (Jim Cramer, published 17.9 h earlier) and one NEW badge. Navigating Home → YouTube reloaded
  both to `22 videos · 1 new` (the state captured in `06_youtube*.png`). The 1.4.11 NEW logic is
  correct; the stale screen is a pre-existing resume-refresh gap, recorded for a future item.
- Adult captures are redacted/cropped (explicit thumbnails blacked out or excluded); no full
  explicit screenshot was added for 1.4.11.
- 1.4.11 telemetry after the wake was not needed for this pass; the last record remains
  `2026-12-18T14:27:46.730Z` and the triage mark is there.

## Capture inventory

```
00_home.png                 01_series_detail.png        02_movies.png
02_movies_sort_menu.png     03_series.png               03_series_sort_menu.png
04_music.png                04_music_albums.png         04_music_songs.png
06_youtube.png              06_youtube_all_videos.png   07_adult_header_strip.png
07_adult_redacted.png       07_adult_more_tags.png      08_search.png
08_search_keyboard_hidden.png 08_search_results.png     08_search_results_full.png
09_settings.png             10_movie_detail.png         10_movie_detail_subtitles.png
```
