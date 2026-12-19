// Wanted & missing TV screen (API review item #1, 2026-12-19): the server's missing movies and
// episodes are listed, Select opens the release picker, Auto lets the server auto-search/grab, and
// Search all triggers the background search. Reached from Settings → Manage.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/library/wanted_missing_screen.dart';
import 'package:mediarr_client/shared/models/search_result.dart';
import 'package:mediarr_client/shared/models/wanted_item.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _movie = WantedItem(type: 'movie', id: 7, title: 'Alien: Earth', year: 2025);
const _episode = WantedItem(
  type: 'episode',
  id: 42,
  seriesId: 3,
  seriesTitle: 'The Expanse',
  seasonNumber: 4,
  episodeNumber: 10,
  title: 'Cibola Burn',
);

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient();
  });

  Future<void> pumpWanted(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: WantedMissingScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists missing movies and episodes with a count', (tester) async {
    api.wantedReturn = const [_movie, _episode];
    api.wantedTotalCount = 2;
    await pumpWanted(tester);

    expect(find.text('Wanted & missing'), findsOneWidget);
    expect(find.text('Alien: Earth (2025)'), findsOneWidget);
    expect(find.text('The Expanse · S04E10 · Cibola Burn'), findsOneWidget);
    expect(find.textContaining('2 missing'), findsOneWidget);
    expect(find.textContaining('1 movie'), findsOneWidget);
    expect(find.textContaining('1 episode'), findsOneWidget);
    expect(api.getWantedCalls, hasLength(1));
    expect(api.getWantedCalls.single.pageSize, 2000,
        reason: 'The TV fetches the whole wanted list in one page (1186 rows load in ~1.3 s).');
  });

  testWidgets('Select opens the release picker and a grab reports back', (tester) async {
    api.wantedReturn = const [_movie, _episode];
    api.wantedTotalCount = 2;
    api.searchReleasesReturn = [
      const Release(
        guid: 'g1',
        indexerId: 3,
        title: 'Alien Earth S01 1080p',
        size: 2000,
        seeders: 30,
      ),
    ];
    await pumpWanted(tester);

    // First row is focused: Select opens the release picker for the movie.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('Releases'), findsOneWidget);
    expect(
      api.searchReleasesCalls.single,
      (query: 'Alien: Earth', type: 'movie', season: null, episode: null),
    );

    // The release row is focused; Select grabs and returns to the wanted list.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.grabReleaseCalls, [(guid: 'g1', indexerId: 3)]);
    expect(find.text('Wanted & missing'), findsOneWidget);
    expect(find.text('Sent to downloader'), findsOneWidget,
        reason: 'The wanted screen confirms a successful grab.');
  });

  testWidgets('regular missing titles come before S00 specials', (tester) async {
    const special = WantedItem(
      type: 'episode',
      id: 99,
      seriesId: 3,
      seriesTitle: 'Supernatural',
      seasonNumber: 0,
      episodeNumber: 1,
      title: 'Unaired Pilot',
    );
    // The server returns the special first; the TV reorders it below the regular row.
    api.wantedReturn = const [special, _movie];
    api.wantedTotalCount = 2;
    await pumpWanted(tester);

    expect(find.text('SPECIAL EPISODES (S00) — rarely have releases'), findsOneWidget);
    expect(find.textContaining('2 missing'), findsOneWidget);
    expect(find.textContaining('2 specials last'), findsNothing);
    expect(find.textContaining('1 specials last'), findsOneWidget);
    final movieY = tester.getTopLeft(find.text('Alien: Earth (2025)')).dy;
    final specialY =
        tester.getTopLeft(find.text('Supernatural · S00E01 · Unaired Pilot')).dy;
    expect(movieY, lessThan(specialY),
        reason: 'The regular missing movie must be listed before the S00 special.');
    // The first row is the movie, so Select opens the release picker for it.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(api.searchReleasesCalls.single.query, 'Alien: Earth');
  });

  testWidgets('an episode row searches the series with its season and episode', (tester) async {
    api.wantedReturn = const [_episode];
    api.wantedTotalCount = 1;
    await pumpWanted(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('Releases'), findsOneWidget);
    expect(
      api.searchReleasesCalls.single,
      (query: 'The Expanse', type: 'tvsearch', season: 4, episode: 10),
      reason: 'An episode row must search its series title with that season/episode.',
    );
    expect(find.text('No releases found'), findsOneWidget);
  });

  testWidgets('Auto asks the server to auto-search the focused item', (tester) async {
    api.wantedReturn = const [_movie, _episode];
    api.wantedTotalCount = 2;
    await pumpWanted(tester);

    // First row is focused; Right moves to its Auto pill, Select runs it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.autoSearchCalls, [(id: 7, type: 'movie')]);
    expect(find.textContaining('Auto search done'), findsOneWidget);
  });

  testWidgets('Search all triggers the background wanted search', (tester) async {
    api.wantedReturn = const [_movie];
    api.wantedTotalCount = 1;
    await pumpWanted(tester);

    await tester.tap(find.text('Search all'));
    await tester.pumpAndSettle();

    expect(api.searchAllWantedCount, 1);
    expect(find.textContaining('Background search started'), findsOneWidget);
  });

  testWidgets('an empty wanted list says nothing is missing', (tester) async {
    api.wantedReturn = const [];
    api.wantedTotalCount = 0;
    await pumpWanted(tester);

    expect(find.text('Nothing missing'), findsOneWidget);
    expect(find.textContaining('Nothing is missing'), findsOneWidget);
  });

  testWidgets('a failed load shows the error and Retry reloads', (tester) async {
    api.wantedError = Exception('database busy');
    await pumpWanted(tester);

    expect(find.text('Could not load the wanted list'), findsWidgets);
    expect(find.textContaining('database busy'), findsOneWidget);

    api.wantedError = null;
    api.wantedReturn = const [_movie];
    api.wantedTotalCount = 1;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Alien: Earth (2025)'), findsOneWidget);
    expect(api.getWantedCalls.length, 2);
  });
}
