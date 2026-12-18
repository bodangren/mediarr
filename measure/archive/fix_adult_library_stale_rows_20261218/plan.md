# Adult library rows whose files disappeared — Plan

Spec: [spec.md](./spec.md). Evidence: [device-20261107/adult-stale-row-20261218.md](../../../device-20261107/adult-stale-row-20261218.md).

## Phase 1 — Retire stale adult rows safely [checkpoint: 42014cf5]

- [x] Task: Retire not-seen adult rows only after a complete root scan, scoped to the root, and report `retired` — 42014cf5
      `importAdultLibrary`: `notSeen` still counts every not-seen row; rows are retired only when
      `scan.unreadableDirectories.length === 0` and the path starts with the normalized root
      prefix; summary gains `retired`; `AdultLibraryDatabase.adultItem` gains `deleteMany`
      (drizzle `inArray` delete in `createAdultLibraryDatabase`). Route and 05:05 scheduler log
      include `retired`.
- [x] Task: Cover complete-scan / unreadable-dir / out-of-root cases in tests; update route + scheduler summaries — 42014cf5
      `AdultLibraryService.test.ts` rewritten with 7 tests: complete scan retires in-root rows,
      unreadable directory keeps rows, out-of-root rows kept, mixed not-seen set retires only the
      in-root row, trailing-slash root, existing create/update, missing library. `AdultLibraryScan.test.ts`
      fixture includes `retired: 0`. Adult server suites 63 passed; `tsc` clean.

## Phase 2 — Deploy, repair and verify [checkpoint: 68a57751]

- [x] Task: tsc + vitest; restart engine idle; run the adult import once; verify 1924 retired and 199 rows remain — 68a57751
      Engine restarted 22:42:38 in an idle window (`playing:false`, TV offline), health 200.
      `POST /api/libraries/adult/import` → scanned 199, created 0, updated 199, notSeen 1,
      **retired 1**. DB: 200 → **199** rows; `AdultItem 1924` gone, 1792 intact; missing-file audit
      **0**; `/api/adult/items?pageSize=200` lists 199 items without 1924. Evidence note committed
      in `68a57751`; residual: keep/watched decisions on a retired duplicate are not carried to the
      new row (none were set on the owner's duplicate).
- [x] Task: Archive this track and update `measure/tracks.md` — 68a57751
      Archived to `measure/archive/fix_adult_library_stale_rows_20261218/`; registry line updated;
      triage ledger records the 6 player errors and the mark advance to
      `2026-12-18T14:27:46.730Z`.
