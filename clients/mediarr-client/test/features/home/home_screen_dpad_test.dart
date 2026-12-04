// Home D-pad navigation contract (FR-11), measured on the REAL HomeScreen.
//
// Replaces the previous `_DpadHomeProbe` mock suite (see F9 in
// measure/tracks/chore_replace_jellyfin_consolidation_20260920/tv-ux-investigation-20260924.md):
// that suite re-implemented the layout and could not fail. Every test below
// mounts production widgets and asserts where the remote actually lands.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/core/widgets/leanback_scaffold.dart';
import 'package:mediarr_client/features/home/home_screen.dart';
import 'package:mediarr_client/features/library/continue_watching_section.dart';
import 'package:mediarr_client/features/library/movie_detail_screen.dart';
import 'package:mediarr_client/features/library/movies_screen.dart';
import 'package:mediarr_client/features/library/series_detail_screen.dart';
import 'package:mediarr_client/features/library/series_screen.dart';
import 'package:mediarr_client/shared/models/library_item.dart';
import 'package:mediarr_client/shared/models/movie.dart';
import 'package:mediarr_client/shared/models/series.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/focus_probe.dart';

const _continueWatching = 'Rick and Morty';
const _recentFirst = 'The Matrix';
const _moviesFirst = 'Inception';
const _seriesFirst = 'Severance';
const _episodesFirst = 'The Bad Guys';

List<Override> _overrides(FakeMediarrApiClient api) => [
      apiClientProvider.overrideWith((ref) => api),
      continueWatchingProvider.overrideWith((ref) async => [
            ContinueWatchingItem(
              mediaType: 'episode',
              mediaId: 11,
              seriesId: 41,
              title: 'Rick and Morty',
              position: 615,
              duration: 1320,
              progress: 0.47,
              lastWatched: DateTime.now().subtract(const Duration(hours: 2)),
              episodeTitle: 'Salute Your Morts',
              seasonNumber: 9,
              episodeNumber: 9,
            ),
          ]),
      upcomingProvider.overrideWith((ref) async => const []),
      recentlyAddedProvider.overrideWith((ref) async => const [
            LibraryItem(id: 22, title: _recentFirst, type: 'movie', year: 1999),
            LibraryItem(id: 21, title: 'Rick and Morty', type: 'series', year: 2025),
          ]),
      newMoviesProvider.overrideWith((ref) async => const [
            LibraryItem(id: 31, title: _moviesFirst, type: 'movie', year: 2010),
            LibraryItem(id: 32, title: 'Heat', type: 'movie', year: 1995),
          ]),
      newEpisodesProvider.overrideWith((ref) async => const [
            LibraryItem(
              id: 41,
              title: _episodesFirst,
              type: 'episode',
              seriesTitle: _seriesFirst,
              seasonNumber: 1,
              episodeNumber: 1,
            ),
          ]),
      newPodcastsProvider.overrideWith((ref) async => const []),
      moviesProvider.overrideWith((ref) async => const [
            Movie(id: 31, title: _moviesFirst, year: 2010),
          ]),
      seriesListProvider.overrideWith((ref) async => const [
            Series(id: 41, title: _seriesFirst, year: 2022),
          ]),
    ];

Future<GoRouter> _pumpShell(
  WidgetTester tester,
  FakeMediarrApiClient api,
) async {
  tester.view.physicalSize = const Size(1280, 720);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  final container = ProviderContainer(overrides: _overrides(api));
  addTearDown(container.dispose);

  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      ShellRoute(
        builder: (context, state, child) => LeanbackScaffold(
          currentPath: state.uri.path,
          child: child,
        ),
        routes: [
          GoRoute(path: '/home', builder: (_, __) => const HomeScreen()),
          GoRoute(path: '/movies', builder: (_, __) => const MoviesScreen()),
          GoRoute(path: '/series', builder: (_, __) => const SeriesScreen()),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: mediarrDarkTheme,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('hero primary autofocused on entry, on a visible control',
      (tester) async {
    await _pumpShell(tester, FakeMediarrApiClient());

    expectVisibleFocus('entry');
    // FR-2: the hero primary action is state-aware. This fixture has a
    // continue-watching entry, so the label is `Resume`, not `Play`.
    expect(focusedText(), contains('Resume'));
  });

  testWidgets(
      'Down walks Continue Watching -> Recently Added -> New in Movies -> New in Episodes, '
      'and every stop is a visible control', (tester) async {
    await _pumpShell(tester, FakeMediarrApiClient());

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleFocus('down 1');
    expect(focusedText(), contains(_continueWatching));

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleFocus('down 2');
    expect(focusedText(), contains(_recentFirst));

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleFocus('down 3');
    expect(focusedText(), contains(_moviesFirst));

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleFocus('down 4');
    expect(focusedText(), contains(_episodesFirst));
  });

  testWidgets('Select on a Recently Added poster opens it, and the detail '
      'screen prints the year once', (tester) async {
    final api = FakeMediarrApiClient()
      ..getMovieReturn = const Movie(id: 22, title: _recentFirst, year: 1999);
    await _pumpShell(tester, api);

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedText(), contains(_recentFirst));

    await pressDpad(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.byType(MovieDetailScreen), findsOneWidget);
    // F12: the year must appear once, not twice (hero subtitle + metadata).
    expect(
      find.text('1999'),
      findsOneWidget,
      reason: 'The detail screen must print the year exactly once.',
    );
  });

  testWidgets('Select on a Movies poster opens its detail screen',
      (tester) async {
    final api = FakeMediarrApiClient()
      ..getMovieReturn = const Movie(id: 31, title: _moviesFirst, year: 2010);
    await _pumpShell(tester, api);

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expect(focusedText(), contains(_moviesFirst));

    await pressDpad(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.byType(MovieDetailScreen), findsOneWidget);
  });

  testWidgets('Left from the hero reaches the rail; Down walks it; Select '
      'navigates to that screen', (tester) async {
    await _pumpShell(tester, FakeMediarrApiClient());

    await pressDpad(tester, LogicalKeyboardKey.arrowLeft);
    expectVisibleFocus('left to rail');
    expect(focusedText(), contains('Home'));

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleFocus('rail down 1');
    expect(focusedText(), contains('Movies'));

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    expectVisibleFocus('rail down 2');
    expect(focusedText(), contains('Series'));

    await pressDpad(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.byType(SeriesScreen), findsOneWidget);
  });

  testWidgets('long D-pad session never lands on an invisible stop',
      (tester) async {
    await _pumpShell(tester, FakeMediarrApiClient());

    const sequence = <LogicalKeyboardKey>[
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowRight,
    ];
    for (var i = 0; i < sequence.length; i++) {
      await pressDpad(tester, sequence[i]);
      expectVisibleFocus('press ${i + 1} (${sequence[i].keyLabel})');
    }
  });

  testWidgets('Back on the detail screen returns to the browse screen',
      (tester) async {
    final api = FakeMediarrApiClient()
      ..getMovieReturn = const Movie(id: 22, title: _recentFirst, year: 1999);
    await _pumpShell(tester, api);

    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    await pressDpad(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(MovieDetailScreen), findsOneWidget);

    // FR-7 (owner report 2026-11-16): entry focus is the primary Play action,
    // not Back. The remote path to Back is one Up from Play, then Select.
    expect(find.text('Back'), findsOneWidget);
    await pressDpad(tester, LogicalKeyboardKey.arrowUp);
    expect(
      focusedText(),
      contains('Back'),
      reason: 'Up from the first action must reach Back; focus was '
          '"${focusedText()}".',
    );
    await pressDpad(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.byType(MovieDetailScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('New in Episodes row is D-pad reachable and its card is visible',
      (tester) async {
    await _pumpShell(tester, FakeMediarrApiClient());

    for (var i = 0; i < 4; i++) {
      await pressDpad(tester, LogicalKeyboardKey.arrowDown);
    }
    expectVisibleFocus('episodes row');
    expect(focusedText(), contains(_episodesFirst));
    expect(focusedText(), contains(_seriesFirst), reason: 'The card names its series.');
  });

  testWidgets('Select on the hero Details pill opens the detail screen, not playback',
      (tester) async {
    // The hero's Details action called the resume path, so pressing Select with
    // the ring visibly on "Details" started the video (device capture
    // 2026-11-08). It must open the series detail instead.
    final api = FakeMediarrApiClient();
    api.getSeriesByIdReturn = const Series(id: 41, title: 'Rick and Morty', year: 2025);
    final router = await _pumpShell(tester, api);

    await pressDpad(tester, LogicalKeyboardKey.arrowRight);
    expect(focusedText(), contains('Details'));

    await pressDpad(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.byType(SeriesDetailScreen), findsOneWidget);
    expect(api.getSeriesByIdCalls, contains(41));
    expect(router.routerDelegate.currentConfiguration.uri.path, isNot('/playback'));
  });

  testWidgets('the hero rotates to the newest item when the resume is stale',
      (tester) async {
    // A continue-watching entry older than the window must not own the hero
    // forever: the first screen should show something new.
    final api = FakeMediarrApiClient();
    final container = ProviderContainer(overrides: [
      apiClientProvider.overrideWith((ref) => api),
      continueWatchingProvider.overrideWith((ref) async => [
            ContinueWatchingItem(
              mediaType: 'episode',
              mediaId: 11,
              seriesId: 41,
              title: 'Old Resume',
              position: 600,
              duration: 1200,
              progress: 0.5,
              lastWatched: DateTime.now().subtract(const Duration(days: 30)),
            ),
          ]),
      upcomingProvider.overrideWith((ref) async => const []),
      recentlyAddedProvider.overrideWith((ref) async => const [
            LibraryItem(id: 99, title: 'Brand New Show', type: 'series', year: 2026),
          ]),
      newMoviesProvider.overrideWith((ref) async => const []),
      newEpisodesProvider.overrideWith((ref) async => const []),
      newPodcastsProvider.overrideWith((ref) async => const []),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: mediarrDarkTheme,
        home: const Scaffold(body: HomeScreen()),
      ),
    ));
    await tester.pumpAndSettle();

    // The hero features the new item; the stale resume is still listed in
    // Continue Watching (so the viewer can pick it up deliberately).
    expect(find.text('FEATURED'), findsOneWidget);
    expect(find.text('Brand New Show'), findsWidgets);
    expect(find.text('Old Resume'), findsOneWidget);
  });
}
