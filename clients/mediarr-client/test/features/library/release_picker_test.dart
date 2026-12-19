// TV release picker (API review item #1, 2026-12-19): release search results are shown with
// seeders/size/quality/indexer and Select on a row grabs it through POST /api/releases/grab.
// Before this the detail screens threw the results away and grabRelease had no call site.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/library/release_picker_screen.dart';
import 'package:mediarr_client/shared/models/search_result.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

Release _release({
  required String guid,
  required int indexerId,
  required String title,
  int seeders = 10,
  int size = 1073741824,
  String? quality,
  String? indexerName,
}) =>
    Release(
      guid: guid,
      indexerId: indexerId,
      title: title,
      size: size,
      seeders: seeders,
      quality: quality,
      indexerName: indexerName,
    );

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient();
  });

  Future<void> pumpPicker(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ReleasePickerScreen(
                        subject: 'Alien: Earth (2025)',
                        query: 'Alien: Earth',
                        type: MediarrApiClient.searchTypeMovie,
                        year: 2025,
                      ),
                    ),
                  ),
                  child: const Text('Open picker'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open picker'));
    await tester.pumpAndSettle();
  }

  testWidgets('lists releases with seeders/size/quality/indexer and Select grabs one',
      (tester) async {
    api.searchReleasesReturn = [
      _release(
        guid: 'g1',
        indexerId: 3,
        title: 'Alien Earth S01 1080p WEB-DL',
        seeders: 42,
        size: 4294967296,
        quality: '1080p',
        indexerName: 'Indexer A',
      ),
      _release(
        guid: 'g2',
        indexerId: 4,
        title: 'Alien Earth S01 720p',
        seeders: 7,
        size: 1073741824,
        quality: '720p',
        indexerName: 'Indexer B',
      ),
    ];
    await pumpPicker(tester);

    expect(find.text('Releases'), findsOneWidget);
    expect(find.text('Alien: Earth (2025)'), findsOneWidget);
    expect(find.text('Alien Earth S01 1080p WEB-DL'), findsOneWidget);
    expect(find.textContaining('42 seeders'), findsOneWidget);
    expect(find.textContaining('4.00 GB'), findsOneWidget);
    expect(find.textContaining('Indexer A'), findsOneWidget);
    expect(
      api.searchReleasesCalls.single,
      (query: 'Alien: Earth', type: 'movie', season: null, episode: null),
      reason: 'The picker must run the same release search the detail screens used to.',
    );

    // First row is focused; Select grabs it through /api/releases/grab.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.grabReleaseCalls, [(guid: 'g1', indexerId: 3)],
        reason: 'Select on the first release must call grabRelease with its guid + indexer.');
    expect(find.text('Releases'), findsNothing,
        reason: 'A successful grab closes the picker and returns to the caller.');
    expect(find.text('Open picker'), findsOneWidget);
  });

  testWidgets('empty results show No releases found', (tester) async {
    api.searchReleasesReturn = const [];
    await pumpPicker(tester);

    expect(find.text('No releases found'), findsOneWidget);
    expect(find.text('Releases'), findsOneWidget);
  });

  testWidgets('a failed search shows the error and Retry searches again', (tester) async {
    api.searchReleasesError = Exception('indexers unreachable');
    await pumpPicker(tester);

    expect(find.text('Release search failed'), findsOneWidget);
    expect(find.textContaining('indexers unreachable'), findsOneWidget);

    api.searchReleasesError = null;
    api.searchReleasesReturn = [
      _release(guid: 'g3', indexerId: 9, title: 'Alien Earth S01 1080p', seeders: 5),
    ];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Alien Earth S01 1080p'), findsOneWidget);
    expect(api.searchReleasesCalls.length, 2);
  });
}
