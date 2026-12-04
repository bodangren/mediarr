# Spec — Owner music follow-up: cover art for the requested albums + a large classic-rock best-of

## Owner request (2026-12-04)

> *"You fetched the albums I requested correctly, but didn't fetch album cover art. I additionally
> want a large beest-of classic rock collection."*

Two deliverables:

1. **Album cover art** on the fourteen albums requested on 2026-12-03 (Metallica, Megadeth and Iron
   Maiden first four each; Brad Sucks first two).
2. **A large best-of classic-rock collection** added to the music library, like the existing
   *100 Greatest Hair Metal / Heavy Metal Songs* compilations.

## Findings (measured before starting)

- All 14 albums were registered with **`artworkPath = null`**: the music scan sets artwork only when it
  *creates* an album (`MusicScanner.ts:189`, `createAlbum({ artworkPath: findFolderArtwork(...) })`), and
  these albums were created before any cover existed. `findFolderArtwork` accepts
  `cover|folder|front|album|albumart.(jpg|jpeg|png|webp)` in the album folder.
- `GET /api/music/albums/:id/artwork` (`musicRoutes.ts:139`) serves, in order: `artworkPath` → the cache
  file `/config/cache/music-artwork/album-<id>.jpg` → **embedded artwork extracted from the album's first
  track** via ffmpeg → 404. Since the DB cannot be written by the operator and the scan does not update
  an existing album's `artworkPath`, the durable path is to **embed the cover into every track** (the
  route's designed fallback), and also place `cover.jpg` in each folder so future re-scans/other tools see it.
- The archive.org source items carried no usable cover files, so covers come from the **iTunes Search API**
  (official releases; `artworkUrl100` upscaled to 600×600).
- Classic-rock collection: The Pirate Bay has *"VA - 100 Greatest Classic Rock (2020) Mp3 320kbps"*
  (946 MiB, 20 seeders, PMEDIA-style like the existing library compilations); its magnet carries trackers.
  Transmission's download dir is on the 4 TB volume, so `beet import -l` can hardlink the files into the
  library and keep the torrent seeding.

## Delivery

- `cover.jpg` in each of the 14 album folders and an ID3 APIC cover embedded in all 125 tracks; the
  artwork endpoint then serves each album (cache file created on first request).
- A new music album under `/data/Music` for the classic-rock collection, tagged `albumartist=Various
  Artists`, registered by the engine `music-scan`, with a folder `cover.jpg` where the torrent provides one.
- Receipts in `/config/music-ingest-receipts.jsonl`; the artwork behaviour and the compilation-import rule
  recorded in the `music-operator` skill.

## Acceptance

- `GET /api/music/albums/<id>/artwork` returns `image/jpeg` for all 14 album ids (and the cache files exist).
- 125 tracks still readable with correct tags after the cover embedding.
- The collection is on disk with its tracks registered in `MusicTrack`/`MusicAlbum` (artist "Various
  Artists"), playable on the TV; receipts written; owner report with counts and anything blocked.
