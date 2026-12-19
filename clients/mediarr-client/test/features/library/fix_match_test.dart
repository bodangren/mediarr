// Fix match (owner console #4, 2026-12-19): metadata search prefilled with the current title,
// candidates filtered to the right media type, confirmation before rematch, then the detail
// screen refreshes. Never rematches without confirmation; never shows a candidate of the wrong type.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/library/fix_match_screen.dart';
import 'package:mediarr_client/shared/models/search_result.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _matrix = SearchResult(
  tmdbId: 603,
  tvdbId: 0,
  title: 'The Matrix',
  year: 1999,
  overview: 'Neo learns the truth.',
  mediaType: 'MOVIE',
);
const _reloaded = SearchResult(
  tmdbId: 604,
  tvdbId: 0,
  title: 'The Matrix Reloaded',
  year: 2003,
  mediaType: 'MOVIE',
);
const _rightShow = SearchResult(
  tmdbId: 0,
  tvdbId: 300,
  title: 'Right Show',
  year: 2020,
  overview: 'The right show.',
  mediaType: 'TV',
);
const _wrongType = SearchResult(
  tmdbId: 777,
  tvdbId: 0,
  title: 'A Movie Result',
  year: 2021,
  mediaType: 'MOVIE',
);

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient();
  });

  /// Pushes the FixMatchScreen from a host route; [results] receives what the screen pops with.
  Future<List<String?>> pumpFix(
    WidgetTester tester, {
    FixMatchKind kind = FixMatchKind.movie,
    int id = 7,
    String title = 'Wrong Film',
  }) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final results = <String?>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () async {
                    final result = await Navigator.of(context).push<String>(
                      MaterialPageRoute(
                        builder: (_) => FixMatchScreen(
                          kind: kind,
                          id: id,
                          currentTitle: title,
                        ),
                      ),
                    );
                    results.add(result);
                  },
                  child: const Text('Open fix match'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open fix match'));
    await tester.pumpAndSettle();
    return results;
  }

  testWidgets('movie: searches metadata, confirms, rematches and returns the matched title',
      (tester) async {
    api.metadataSearchReturn = const [_matrix, _reloaded];
    final results = await pumpFix(tester);

    expect(find.text('Fix match'), findsOneWidget);
    expect(find.textContaining('Currently matched to: Wrong Film'), findsOneWidget);
    expect(api.metadataSearchCalls.single, (query: 'Wrong Film', mediaType: 'MOVIE'));
    expect(find.text('The Matrix'), findsOneWidget);
    expect(find.textContaining('1999 · Movie'), findsOneWidget);
    expect(find.text('The Matrix Reloaded'), findsOneWidget);

    // First candidate is focused; Select asks before anything changes.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Match to this title?'), findsOneWidget);
    expect(find.textContaining('TMDB 603'), findsOneWidget);
    expect(api.rematchMovieCalls, isEmpty,
        reason: 'Nothing may be rematched before the confirmation.');

    // Cancel is focused; Right moves to Match.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.rematchMovieCalls, [(id: 7, tmdbId: 603)]);
    expect(find.text('Fix match'), findsNothing,
        reason: 'A successful match closes the fix-match screen.');
    expect(results, ['The Matrix']);
  });

  testWidgets('cancel in the confirmation leaves the title untouched', (tester) async {
    api.metadataSearchReturn = const [_matrix];
    final results = await pumpFix(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(api.rematchMovieCalls, isEmpty);
    expect(find.text('Fix match'), findsOneWidget,
        reason: 'Cancelling keeps the owner on the candidate list.');
    expect(results, isEmpty);
  });

  testWidgets('series: only TVDB candidates are shown and the rematch sends tvdbId',
      (tester) async {
    api.metadataSearchReturn = const [_wrongType, _rightShow];
    final results = await pumpFix(
      tester,
      kind: FixMatchKind.series,
      id: 5,
      title: 'Wrong Show',
    );

    expect(api.metadataSearchCalls.single, (query: 'Wrong Show', mediaType: 'TV'));
    expect(find.text('Right Show'), findsOneWidget);
    expect(find.text('A Movie Result'), findsNothing,
        reason: 'A movie result cannot fix a series match.');

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.textContaining('TVDB 300'), findsOneWidget);
    expect(find.textContaining('episodes of the old match are removed'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.rematchSeriesCalls, [(id: 5, tvdbId: 300, tmdbId: null)]);
    expect(results, ['Right Show']);
  });

  testWidgets('empty results say No matches; an edited query searches again', (tester) async {
    api.metadataSearchReturn = const [];
    await pumpFix(tester);

    expect(find.text('No matches'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'The Matrix');
    api.metadataSearchReturn = const [_matrix];
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(api.metadataSearchCalls.last, (query: 'The Matrix', mediaType: 'MOVIE'));
    // The field now also reads 'The Matrix', so identify the candidate row by its meta line.
    expect(find.textContaining('1999 · Movie'), findsOneWidget);
  });

  testWidgets('a failed search shows the error and Retry searches again', (tester) async {
    api.metadataSearchError = Exception('metadata provider down');
    await pumpFix(tester);

    expect(find.text('Metadata search failed'), findsOneWidget);
    expect(find.textContaining('metadata provider down'), findsOneWidget);

    api.metadataSearchError = null;
    api.metadataSearchReturn = const [_matrix];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('The Matrix'), findsOneWidget);
    expect(api.metadataSearchCalls.length, 2);
  });

  testWidgets('a failed rematch keeps the screen open and reports', (tester) async {
    api.metadataSearchReturn = const [_matrix];
    api.rematchError = Exception('metadata refresh failed');
    final results = await pumpFix(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.rematchMovieCalls, [(id: 7, tmdbId: 603)]);
    expect(find.text('Fix match'), findsOneWidget,
        reason: 'A failed rematch must not close the screen as if it worked.');
    expect(find.textContaining('Could not match to The Matrix'), findsOneWidget);
    expect(results, isEmpty);
  });
}
