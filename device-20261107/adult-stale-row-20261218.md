# Adult stale-row failure — 2026-12-18

Triage of the fresh 1.4.11/169 telemetry while the owner browsed the Adult library on the TV.

- **22:12:51–22:13:05 local (14:12:51–14:13:05Z)**: 6 ×
  `player error: Failed to open http://192.168.10.65:5174/api/adult/items/1924/stream`.
  The TV card rendered `No preview` / `Sakura Lin XXX 1080p MP4 WRB[XC]`; every retry failed.
- **DB (read-only)**: `AdultItem 1924` path
  `/data/Porn/LittleAsians.26.11.04.Sakura.Lin.XXX.1080p.MP4-WRB[XC] [b6b6e455].mp4` does not
  exist; its `lastSeenAt` was still its add time (2026-11-15). The same 6,587,976,62 bytes exist
  as `AdultItem 1792` (`keep`, `isWatched`) at `/data/Porn/littleasians.26.11.04.sakura.lin.mp4`.
  The library had exactly 1 missing-file row out of 200.
- **Root cause**: `importAdultLibrary` was additive and only counted `notSeen`; the dead row stayed
  in the list and the stream route correctly returned 404 `FILE_MISSING`. The scan never retired
  rows whose files disappeared (e.g. a rename that registered a new path).
- **Fix (`42014cf5`)**: `importAdultLibrary` retires not-seen rows only when the scan enumerated
  the root with no `unreadableDirectories` and the row's path is inside the root; out-of-root and
  partial-scan rows are kept. New `retired` count flows to the import route and the 05:05
  `adult-library-scan` log; `AdultLibraryDatabase.adultItem.deleteMany` (drizzle `inArray` delete)
  implements it. Adult server suites 63 passed; `tsc` clean.
- **Deploy + repair (22:42 local)**: engine restarted in an idle window (`playing:false`, TV
  offline), health 200. `POST /api/libraries/adult/import` returned
  `scanned 199, created 0, updated 199, notSeen 1, retired 1`. DB: 200 → **199** rows, 1924 gone,
  1792 intact; audit now reports **0 missing files**; `/api/adult/items?pageSize=200` lists 199
  items without 1924.
- **Residual**: `keep`/`isWatched` decisions on a retired duplicate are not carried to the new
  row (out of scope here; the owner's duplicate had neither, and 1792 already carried both).
