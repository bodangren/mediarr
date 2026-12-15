# Home navigation must not throw uncaught exceptions on a network timeout — Spec

Opened 2026-12-15 from client-error triage: the TV logged severity **`uncaught`**,
`DioException [connection timeout] … 0:00:05` with route `/playback` and stack:

```
#0 DioMixin.fetch (dio_mixin.dart:523)
#1 MediarrApiClient.getSeriesById (api_client.dart:1181)
#2 _HomeScreenState._openSeriesById (home_screen.dart:449)
```

At the same moment (18:50 local) the engine's event loop was stalled under a 10-minute
`youtube-download` pass (0.3–1.2 s stalls) and the TV's health check / music / movies / series /
playback-session requests all hit the 5 s connect timeout.

## Problem

`HomeScreen`'s navigation helpers await `client.getMovie(...)` / `client.getSeriesById(...)` with no
error handling:

- `_openContinueWatchingDetail` (movie and series branches),
- `_openSeriesById` (the "Next up" card path the uncaught record came from),
- `_openLibraryItem` (movie and series branches).

A transient network failure therefore escapes as an uncaught async exception instead of a handled
one. `_resumeContinueWatching` already catches and continues with an empty autoplay queue.

## Fix

Give each of those open helpers a `try/catch`: on failure return without pushing anything, and let the
next tap retry. (Home uses `NetflixScaffold`, a focus wrapper with no Material `Scaffold`, so a
SnackBar has no surface — the first implementation asserted in the test with
`ScaffoldMessenger.showSnackBar was called, but there are currently no descendant Scaffolds`; it was
removed and the failure is swallowed. The telemetry already records the underlying `http` record.)

## Acceptance

- Red-first widget test: a `Next up` card whose `getSeriesById` throws a connection timeout opens
  nothing and produces **no uncaught exception** (`tester.takeException()` is null); the fetch was
  attempted for the right id, and a second tap retries it.
- `flutter test --no-pub test/features/home/` and `flutter analyze --no-pub` clean.
- Shipped as an APK and installed on the TV (the TV is the only interface the owner uses).
