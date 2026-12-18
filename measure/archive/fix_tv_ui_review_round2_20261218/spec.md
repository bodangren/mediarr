# TV Client UI Review — Round 2 (1.4.11) — Spec

Opened 2026-12-18 from the owner request *"Implement the plan for 1.4.11"* after the second
screen-by-screen review of the live 1.4.10/168 TV client (Home, Movies, Movie detail, Series,
Series detail, Music ×4 tabs, YouTube ×2 views, Adult, Search ×2 states, Settings, playback HUD).
The owner's only interface is the TV client, so every change must be visible and D-pad usable on
the living-room screen. The items and evidence are in the preceding review message; the
screenshots were taken on the TV at 1920x1080 (physical) on 1.4.10/168.

The previous round (`archive/fix_tv_ui_review_20261217/`) is archived and its fixes still hold.
This round is client-only: no server/API contract change, no new rail destination or screen.

## Problems (verified on 1.4.10/168)

1. **Home — Continue Watching shows effectively-unstarted episodes as 0%/1% cards.**
   `/api/playback/continue-watching` returns `The Expanse S02E13` at 3 s, `American Dad! S02E04`
   at 17 s, `HIMYM S05E01` at 10 s and `Archer S01E01` at 11 s; they render as empty grey bars
   reading 0%/1% next to real 74%/24% cards. The hero selection also reads the same list.
2. **Movies/Series posters — subtitle pills and the watched tick sit on top of the artwork**
   (`中文` over *50 First Dates*, `EN` over *Rock & Roll Hall of Fame*, `无字幕` over
   *Adele and Everything After*). The green tick also means two different things: a watched movie
   on Movies, but a watched-episode count (`✓ 10`) on Series.
3. **Movies/Series "View" opens a dialog titled "Sort & filter"** with three sort rows and three
   filter rows in one unlabeled list and two check marks at once (Title A–Z + All movies).
4. **Music album tiles** turn their caption area purple when focused (transparent caption over the
   focus glow) while every other card stays dark; album tiles show no artist, and "Recently Added"
   opens with three indistinguishable `Unknown Album` cards (the artists are Iron Maiden, Megadeth
   and Metallica; the album model carries `artistId` and the artist list is already loaded) with a
   grey disc placeholder.
5. **Movie detail** — the subtitle list shows the raw code `ZHO` instead of 中文; the `Search`
   button is at the far right edge ~1,000 px from the `Subtitles` heading; the only extra info card
   is the raw `/data/Movies/... (1957)` path + `9.2 GB` with no label.
6. **Adult** — the tag strip is the top 10 tags and three slots are state tags already shown in
   row 1, so `quality:4k` (4 items) and `quality:480p` (2) never appear. Most cards also repeat
   the placeholder `No metadata`.
7. **Settings** — `Autoplay next episode` is styled exactly like the navigation rows; its state is
   a small `On` at the far right and the two nav rows have no chevron.
8. **Music** — the header keeps `21 artists` on Albums / Recently Added / Songs; `Songs · 200 of
   464` is a hard page limit with no way to see the remaining 264 except searching; the green ✓ on
   two songs means "played" but has no legend.
9. **YouTube** — the header says `7 new` but nothing marks new items in **All videos** (only the
   Latest row shows `NEW · today`; the list endpoint sends `publishedAt` but not
   `isNew`/`ageLabel`). The focused rail tile's white ring starts at x=0 (physical pixels 0–3) and
   can be clipped by TV overscan.
10. **Series detail** — the selected season chip shows two ticks: the violet selection tick plus
    the green watched count (`✓ S2 16/16 · ✓3`).
11. **Search** (optional) — the on-screen keyboard keeps the left column (400 logical px) even
    when results are visible, so results stay at 3 columns; the empty right pane repeats the query
    field's placeholder (`Type to search…` vs `Search movies, series and episodes`).

## Requirements

- All changes are in `clients/mediarr-client/`, testable with `flutter test --no-pub` and
  `flutter analyze --no-pub`, and shipped as an APK installed on the TV (build 1.4.11 / 169).
- Keep the owner-requested behaviours from round 1: clock badge, white focus rings, Home hero fit,
  Series Play + watched progress above the fold, single selection tick, Playback HUD semantics
  (Back toggles HUD, Stop exits), Search recents + query focus ring, Settings single autofocus.
- **Home:** drop items from Continue Watching (and hero selection) that are effectively unstarted
  — require both a minimum position (30 s) and a minimum progress (1%) — while keeping real
  in-progress items. No server change.
- **Posters:** the art itself is clean (no subtitle pill/tick overlay). Subtitle status and watched
  state move into the footer meta line; a series shows `N watched`, a watched movie shows a
  watched label/tick in the footer; titles/years stay. Same card used by Movies and Series.
- **Sort & filter:** the dialog groups rows under `Sort` and `Show` headings; the grid trigger
  reads `Sort & filter`; the current selections stay visible.
- **Music:** album captions are opaque `surfaceCard` (no purple), show the artist name and song
  count, and albums without cover art get a generated initials cover instead of the grey disc.
  The header count follows the tab (artists / albums / songs) and the Songs tab exposes all
  loaded songs or an honest count; the played ✓ gets a legend/label.
- **Movie detail:** subtitle language codes map to friendly names (`ZHO` → 中文, etc.); the
  `Search` button sits next to the `Subtitles` heading; the file card is labelled and keeps the
  path/size (no misleading raw card).
- **Adult:** state tags are not counted in the top-10 tag slots and a `More tags` affordance
  reaches the full tag set (including `quality:4k` / `quality:480p`); `No metadata` is hidden.
- **Settings:** the autoplay row shows a distinct switch, and the two navigation rows show a
  chevron; single autofocus and server status stay.
- **Music counts/limit:** initial Songs load covers the library (or the header states the cap
  honestly); tab-aware header; played legend.
- **YouTube:** All videos marks the NEW items (computed from `publishedAt`, within 24 h) the header
  counts; the rail focus ring is inset so it does not touch x=0.
- **Series detail:** the selected chip's watched count reads `N watched` (only the selection tick
  remains); the overall "X of Y watched" and episode ticks stay.
- **Search:** a keyboard hide/show toggle exists; hiding it lets the results use the full width
  and focus reaches the results; the empty right pane shows a useful, non-duplicated empty state
  (recents/suggestions when available) rather than repeating the placeholder.
- No regressions on device: install only when `GET /api/playback/session` says `playing:false`;
  re-assert HOME after `adb install -r`; verify the changed screens on the TV after install.

## Acceptance

- `flutter analyze --no-pub` clean; full `flutter test --no-pub` green; targeted widget/model tests
  added or updated for every behavioural change (Home threshold + hero, poster footer labels,
  sort/filter grouping, series chip text, album caption/artist/fallback, music counts, movie
  subtitle labels/Search placement/file card, adult tag access, settings switch/chevron, YouTube
  NEW computation, rail inset, search keyboard toggle/empty state).
- APK 1.4.11 / 169 built, published, installed on the TV (idle window), HOME re-asserted,
  `versionName=1.4.11`, and the changed screens captured and confirmed on device.
- Track archived to `measure/archive/fix_tv_ui_review_round2_20261218/` with `metadata.json`;
  `tracks.md` line marked `[x] ... ARCHIVED`.
