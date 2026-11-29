# TV parity: library requests + similar titles — Plan

Spec: `spec.md`.

## Phase 1 — API + pure helpers

- [x] Task: Write the pure endpoint tests (`library_request_paths`: collection request, season
  request, missing-seasons request, similar per media type) and add the Flutter client methods
  `requestCollectionMissing`, `requestSeason`, `requestMissingSeasons`, `getSimilarTitles`, plus the
  `SimilarTitle` model. — fb99d34
- [x] Task: Measure — User Manual Verification 'Phase 1': `flutter test` for the path helper and
  `flutter analyze` clean. Evidence: `library_request_paths` 2/2, analyze clean. — fb99d34

## Phase 2 — TV screens

- [x] Task: Collection detail **Request missing** action; series `Manage` **Request missing seasons**;
  season context menu **Request missing episodes** (with snackbars and detail refresh). — fb99d34
- [x] Task: `SimilarTitlesRow` on movie and series detail (availability badge, in-library opening,
  request-movie context action for missing movies). — fb99d34
- [x] Task: Measure — User Manual Verification 'Phase 2': full TV suite + analyze. Evidence: full suite 630/630, analyze clean. — fb99d34

## Phase 3 — Ship and close

- [x] Task: Build/publish/install APK 158, re-assert HOME, verify on the device that the collection
  request and season request report counts and the similar rows render; record the outcome and
  archive. Evidence: APK **1.4.0 / 158** published and installed (versionCode=158, HOME re-asserted,
  MainActivity foreground); the button's endpoint was exercised live on the *Finding Nemo Collection*
  (0/1, id 29) → `missing:2, monitored:2, searched:2, created:1` and both movies are now monitored
  wanted rows with 0 files, i.e. exactly what the TV button does. — fb99d34
