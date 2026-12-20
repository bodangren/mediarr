// Add-title flow on the TV (owner console #6, 2026-12-20; review #9): Search screen -> "Add a
// title" -> metadata search (`GET /api/search`) -> Cancel-focused confirm -> POST /api/media.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/search/add_title_screen.dart';
import 'package:mediarr_client/shared/models/search_result.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _results = [
  SearchResult(
    tmdbId: 603,
    tvdbId: 0,
    title: 'The Matrix',
    year: 1999,
    overview: 'A computer hacker learns the truth about his reality.',
    mediaType: 'movie',
  ),
  SearchResult(
    tmdbId: 0,
    tvdbId: 12345,
    title: 'The Matrix: The Series',
    year: 2021,
    overview: 'A series result from the TVDB side.',
    mediaType: 'TV',
  ),
  SearchResult(
    tmdbId: 604,
    tvdbId: 0,
    title: 'The Matrix Reloaded',
    year: 2003,
    mediaType: 'movie',
  ),
];

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient()..metadataSearchReturn = _results;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: AddTitleScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String term) async {
    await tester.enterText(find.byType(TextField), term);
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
  }

  Future<void> tapAddInDialog(WidgetTester tester, String title) async {
    await tester.tap(find.text(title));
    await tester.pumpAndSettle();
    expect(find.textContaining('to the library?'), findsOneWidget);
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Add'),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('searches metadata and shows movies and series together', (tester) async {
    await pumpScreen(tester);
    expect(find.text('Add a title'), findsOneWidget);

    await search(tester, 'matrix');
    expect(api.metadataSearchCalls, [(query: 'matrix', mediaType: null)]);
    expect(find.text('The Matrix'), findsOneWidget);
    expect(find.text('The Matrix: The Series'), findsOneWidget);
    expect(find.text('1999 · Movie'), findsOneWidget);
    expect(find.text('2021 · Series'), findsOneWidget);
    expect(find.text('Add'), findsNWidgets(3));
  });

  testWidgets('adds a movie after the confirm and marks it Added', (tester) async {
    await pumpScreen(tester);
    await search(tester, 'matrix');

    await tapAddInDialog(tester, 'The Matrix');
    expect(api.addMovieCalls, hasLength(1));
    expect(api.addMovieCalls.single.tmdbId, 603);
    expect(api.addMovieCalls.single.title, 'The Matrix');
    expect(api.addMovieCalls.single.year, 1999);
    expect(api.addSeriesCalls, isEmpty);
    expect(find.text('Added movie: The Matrix'), findsOneWidget);
    expect(find.text('Added'), findsOneWidget);
  });

  testWidgets('adds a series with its tvdb id', (tester) async {
    await pumpScreen(tester);
    await search(tester, 'matrix');

    await tapAddInDialog(tester, 'The Matrix: The Series');
    expect(api.addSeriesCalls, hasLength(1));
    expect(api.addSeriesCalls.single.tvdbId, 12345);
    expect(api.addSeriesCalls.single.title, 'The Matrix: The Series');
    expect(api.addMovieCalls, isEmpty);
    expect(find.text('Added series: The Matrix: The Series'), findsOneWidget);
  });

  testWidgets('Cancel in the confirm adds nothing', (tester) async {
    await pumpScreen(tester);
    await search(tester, 'matrix');

    await tester.tap(find.text('The Matrix Reloaded'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.addMovieCalls, isEmpty);
    expect(api.addSeriesCalls, isEmpty);
  });

  testWidgets('shows an empty-state message when nothing matches', (tester) async {
    api.metadataSearchReturn = const [];
    await pumpScreen(tester);
    await search(tester, 'zzzznothing');

    expect(find.textContaining('No titles found for “zzzznothing”'), findsOneWidget);
  });

  testWidgets('reports a metadata failure with Retry and recovers', (tester) async {
    api.metadataSearchError = Exception('metadata provider down');
    await pumpScreen(tester);
    await search(tester, 'matrix');

    expect(find.text('Could not search the metadata providers'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    api.metadataSearchError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('The Matrix'), findsOneWidget);
  });

  testWidgets('Search without a term asks for a title and calls nothing', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    expect(find.text('Type a title first'), findsOneWidget);
    expect(api.metadataSearchCalls, isEmpty);
  });
}
