# Adult library rows whose files disappeared — Plan

Spec: [spec.md](./spec.md).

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

## Phase 2 — Deploy, repair and verify [checkpoint: TBD]

- [~] Task: tsc + vitest; restart engine idle; run the adult import once; verify 1924 retired and 199 rows remain
- [ ] Task: Archive this track and update `measure/tracks.md`
