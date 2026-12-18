# Adult library rows whose files disappeared — Spec

Opened 2026-12-18 from the fresh 1.4.11/169 client telemetry while the owner browsed the Adult
library on the TV.

## Problem

The TV logged 6 × `player error: Failed to open http://192.168.10.65:5174/api/adult/items/1924/stream`
at 22:12:51–22:13:05 local (14:12:51–14:13:05Z), each retry of the player's open loop. On the TV the
card rendered with `No preview` and the title `Sakura Lin XXX 1080p MP4 WRB[XC]`; tapping it failed.

Measured read-only in `/config/mediarr.db`:

- `AdultItem 1924` path `/data/Porn/LittleAsians.26.11.04.Sakura.Lin.XXX.1080p.MP4-WRB[XC] [b6b6e455].mp4`
  does **not exist**; its `lastSeenAt` is still its original add time (1794690855, 2026-11-15) while
  the library's other 199 rows were last seen in the 2026-12-16/17 scans.
- The same bytes (6,587,976,62 B) exist as `AdultItem 1792` at
  `/data/Porn/littleasians.26.11.04.sakura.lin.mp4` — the release-named duplicate is the stale row;
  1792 is `keep` + `isWatched` and was seen by the latest scan.
- The adult import (`AdultLibraryService.importAdultLibrary`) is additive by design: rows not seen
  in a scan are only counted (`notSeen`) and never retired, so the dead row stays in the list and
  every play attempt ends in the stream route's 404 `FILE_MISSING`.
- The library had exactly 1 missing-file row out of 200 (the rest of the audit was clean).

## Requirement

The adult library must not keep presenting rows for files that are gone from the root, while
staying safe when the filesystem could not be fully read:

- `importAdultLibrary` retires (`delete`) rows that were not seen in this scan **only when**:
  1. the scan enumerated the root without any `unreadableDirectories`, and
  2. the row's path is inside the scanned root (a row left over from an older root is kept, not
     silently deleted).
  In every other case the rows stay and the `notSeen` count is reported as before.
- The summary carries a `retired` count; the route (`/api/libraries/adult/import`) and the 05:05
  `adult-library-scan` scheduler log include it. No file is moved or deleted by the import.
- The `AdultLibraryDatabase` adapter gets a `deleteMany` operation (drizzle `inArray` delete) used
  only for the retired ids.
- A rename/duplicate keeps the newer row (the file's current path); carrying `keep`/`isWatched`
  decisions from a retired duplicate is out of scope (the owner's duplicate had neither; recorded
  in the plan).
- Tests pin: retirement on a complete scan; no retirement with an unreadable directory; no
  retirement for paths outside the root; the retired count; existing create/update behaviour.

## Acceptance

- `npx vitest run server/src/services/AdultLibraryService.test.ts server/src/services/AdultLibraryScan.test.ts`
  (plus any route tests touching the import summary) green; `npx tsc -p server/tsconfig.json --noEmit`
  clean.
- Engine restarted in an idle window (TV is off / `playing:false`), the adult import run once, and
  the live DB shows `AdultItem 1924` retired (199 rows, 1 fewer than before), with the existing
  file for 1792 still present; the 404 `FILE_MISSING` route behaviour is unchanged for a genuinely
  missing file.
- Track archived to `measure/archive/fix_adult_library_stale_rows_20261218/` with `metadata.json`;
  triage ledger and high-water mark updated with the evidence.
