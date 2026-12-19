# Plan — Auto-advance resume carryover

Spec: [spec.md](./spec.md).

## Phase 1 — Fix and test [checkpoint: TBD]

- [ ] Task: Failing tests for the carryover — episode auto-advance (no next resume, next's own
      resume), Retry after auto-advance failure, YouTube Play all.
- [ ] Task: Bind the initial resume to the opened item only; queue items use their own manifest
      resume — TBD
- [ ] Task: Targeted tests, full `flutter test --no-pub`, `flutter analyze --no-pub` — TBD

## Phase 2 — Ship and verify [checkpoint: TBD]

- [ ] Task: Build/publish/install APK 1.4.14/172 in an idle window, HOME re-assert, TV check —
      TBD
- [ ] Task: Archive this track and update `measure/tracks.md` — TBD
