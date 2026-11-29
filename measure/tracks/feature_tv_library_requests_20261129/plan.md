# TV parity: library requests + similar titles — Plan

Spec: `spec.md`.

## Phase 1 — API + pure helpers

- [ ] Task: Write the pure endpoint tests (`library_request_paths`: collection request, season
  request, missing-seasons request, similar per media type) and add the Flutter client methods
  `requestCollectionMissing`, `requestSeason`, `requestMissingSeasons`, `getSimilarTitles`, plus the
  `SimilarTitle` model.
- [ ] Task: Measure — User Manual Verification 'Phase 1': `flutter test` for the path helper and
  `flutter analyze` clean.

## Phase 2 — TV screens

- [ ] Task: Collection detail **Request missing** action; series `Manage` **Request missing seasons**;
  season context menu **Request missing episodes** (with snackbars and detail refresh).
- [ ] Task: `SimilarTitlesRow` on movie and series detail (availability badge, in-library opening,
  request-movie context action for missing movies).
- [ ] Task: Measure — User Manual Verification 'Phase 2': full TV suite + analyze.

## Phase 3 — Ship and close

- [ ] Task: Build/publish/install APK 158, re-assert HOME, verify on the device that the collection
  request and season request report counts and the similar rows render; record the outcome and
  archive.
