# Spec — TV home: "New in movies / episodes / podcasts" rows, and daily removal of viewed podcasts

## Owner request (2026-12-05, local 06:37)

> *"I need some minor changes to the client home page. 1. Remove the movies and series sections
> because they are redundant. 2. replace them with "new in {movies|eiposodes|podcasts}". Also, 3. You
> should automatically remove all viewed youtube podcasts daily. Continue to remove all youtube videos
> older than one week."*

## Interpretation

1. **Home rows.** Remove the existing *Movies* and *TV Shows* rows from the TV home screen (they
   duplicate the Movies/Series rail destinations and the mixed Recently Added row). In their place add
   three focused discover rows:
   - **New in Movies** — the most recently filed movies (by library-added time).
   - **New in Episodes** — the most recently filed episodes (by variant file time), opening the
     episode in the player.
   - **New in Podcasts** — the newest available episodes from podcast-shaped YouTube sources, with age
     labels.
2. **YouTube retention.** A daily pass must remove **viewed podcast episodes** (any podcast source
   marked podcast-shaped by `options.podcast === true` / `keepLatest >= 1`) regardless of how recently
   they were watched; everything else keeps the existing rule — a watched subscription video is
   retired once `watchedAt` is older than one week. Files leave through the quarantine engine, so a
   mistake is recoverable.

## Measured state before the change

- `home_screen.dart` renders: hero, Next up (in-tree WIP), Continue Watching, *Recently Added* (mixed
  movies+series from `/api/media/library`), *Movies* (all movies), *TV Shows* (all series). The last
  two rows are the redundant ones.
- `/api/media/library` only unifies movies and series (`mediaRoutes.ts`); there is no episode feed, so
  `type=episode` is not supported yet.
- `/api/youtube/latest` returns the newest videos across **every** source with no podcast filter.
- Retention: `retentionEligible` retires a watched `SUBSCRIPTION` video only when `watchedAt` is at
  least 7 days old (`YoutubeLibrary.ts`); `youtube-retention` runs daily at 05:45. Podcast-shaped
  sources already get the keep-newest-N pass hourly, but a **watched** episode inside the keep window
  is not removed until it ages out of that window.
- The engine has been running since 2026-11-29, so new/changed routes need an idle-time reload; the
  TV runs APK 1.4.2 / 160 and is the only acceptance surface.

## Delivery

- Server: `GET /api/media/library?type=episode` returns filed episodes newest first with
  `type: "episode"`, `seriesId`, `seriesTitle`, `seasonNumber`, `episodeNumber`, `posterUrl`,
  `backdropUrl`, `added`; `GET /api/youtube/latest?podcast=1` filters to podcast-shaped sources;
  `retentionEligible` gains a podcast rule so the daily 05:45 job quarantines viewed podcast episodes;
  all covered by route/service tests.
- TV client: the two rows are replaced by **New in Movies**, **New in Episodes**, **New in
  Podcasts** (landscape cards, D-pad focusable, opening the item); APK published and installed.
- Docs: the retention rule and the new row data sources recorded in the Measure track + lessons.

## Acceptance

- Server route tests and service tests green, `npx tsc -p server/tsconfig.json --noEmit` clean.
- `flutter test --no-pub` and `flutter analyze --no-pub` clean; home tests assert the two removed rows
  are gone and the three new rows render.
- Live: after an idle engine reload, `/api/media/library?type=episode` and
  `/api/youtube/latest?podcast=1` answer with real rows; the daily retention plan shows viewed podcast
  candidates; APK **1.4.3 / 161** installed and HOME re-asserted (the TV is online and playing).
