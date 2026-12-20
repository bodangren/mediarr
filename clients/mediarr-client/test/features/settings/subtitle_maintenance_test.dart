// Subtitle maintenance on the TV (owner console #6, 2026-12-20): per-title providers status
// (redacted), Scan / Match sidecars / Sync actions and per-track Delete (Cancel-focused confirm).
// Reached from a Movie/Series detail's Manage menu ("Subtitles…").

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/settings/subtitle_maintenance_screen.dart';
import 'package:mediarr_client/shared/models/subtitle_models.dart';
import 'package:mediarr_client/shared/models/tv_settings.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _settings = SubtitleSettings(
  wantedLanguages: ['en', 'zh'],
  providers: [
    SubtitleProviderStatus(
      id: 'opensubtitles',
      name: 'OpenSubtitles',
      available: true,
      configured: false,
      status: 'disabled',
    ),
    SubtitleProviderStatus(
      id: 'assrt',
      name: 'ASSRT',
      available: true,
      configured: true,
      status: 'active',
    ),
  ],
);

const _movieVariants = [
  VariantInventory(
    variantId: 76,
    path: '/data/Movies/12 Angry Men (1957)/12 Angry Men (1957).mkv',
    subtitleTracks: [
      SubtitleTrack(
        id: 225,
        source: 'embedded',
        languageCode: 'en',
        isForced: false,
        isHi: false,
      ),
      SubtitleTrack(
        id: 300,
        source: 'external',
        languageCode: 'zh',
        isForced: false,
        isHi: false,
        filePath: '/data/Movies/12 Angry Men (1957)/12 Angry Men (1957).zho.srt',
      ),
    ],
    missingSubtitles: [],
  ),
];

const _seriesEpisodes = [
  SeriesSubtitleEpisode(
    episodeId: 1,
    seasonNumber: 1,
    episodeNumber: 1,
    subtitleTracks: [
      SubtitleTrack(source: 'embedded', languageCode: 'en', isForced: false, isHi: false),
    ],
    missingSubtitles: [MissingSubtitle(languageCode: 'zh', isForced: false, isHi: false)],
  ),
  SeriesSubtitleEpisode(
    episodeId: 2,
    seasonNumber: 1,
    episodeNumber: 2,
    subtitleTracks: [
      SubtitleTrack(source: 'external', languageCode: 'zh', isForced: false, isHi: false),
    ],
    missingSubtitles: [],
  ),
];

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient()
      ..subtitleSettingsReturn = _settings
      ..getMovieSubtitlesReturn = _movieVariants
      ..seriesSubtitlesReturn = _seriesEpisodes;
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    SubtitleMaintenanceKind kind = SubtitleMaintenanceKind.movie,
    int id = 1,
    String title = '12 Angry Men',
  }) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: MaterialApp(
          home: SubtitleMaintenanceScreen(kind: kind, id: id, title: title),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows providers, the actions and the movie subtitle tracks', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Subtitles'), findsOneWidget);
    expect(find.textContaining('12 Angry Men · 1 file(s)'), findsOneWidget);
    expect(find.textContaining('1 of 2 provider(s) configured'), findsOneWidget);
    expect(find.text('OpenSubtitles'), findsOneWidget);
    expect(find.text('ASSRT'), findsOneWidget);
    expect(find.text('no key'), findsOneWidget);
    expect(find.text('configured'), findsOneWidget);
    expect(find.text('Scan for subtitles'), findsOneWidget);
    expect(find.text('Match sidecars'), findsOneWidget);
    expect(find.text('Sync subtitles'), findsOneWidget);
    expect(find.text('12 Angry Men (1957).mkv'), findsOneWidget);
    expect(find.textContaining('English · embedded'), findsOneWidget);
    expect(find.textContaining('中文 · external'), findsOneWidget);
    expect(find.text('Delete'), findsNWidgets(2));
  });

  testWidgets('Delete asks first; Cancel keeps the track, Delete removes it', (tester) async {
    await pumpScreen(tester);

    await tester.ensureVisible(find.text('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').first);
    await tester.pumpAndSettle();
    expect(find.text('Delete subtitle?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.deleteSubtitleTrackCalls, isEmpty);

    await tester.ensureVisible(find.text('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Delete subtitle'),
    ));
    await tester.pumpAndSettle();
    expect(api.deleteSubtitleTrackCalls, [225]);
    expect(find.textContaining('Deleted subtitle:'), findsOneWidget);
  });

  testWidgets('Scan, Match sidecars and Sync call the engine and report the result',
      (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Scan for subtitles'));
    await tester.pumpAndSettle();
    expect(api.scanSubtitleCalls, [1]);
    expect(find.text('Scan finished: 3 subtitle(s), 1 new'), findsWidgets);

    await tester.ensureVisible(find.text('Match sidecars'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Match sidecars'));
    await tester.pumpAndSettle();
    expect(api.matchSidecarCalls, [1]);
    expect(find.text('Sidecars matched: 2 matched, 1 unmatched'), findsOneWidget);

    await tester.ensureVisible(find.text('Sync subtitles'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sync subtitles'));
    await tester.pumpAndSettle();
    expect(api.syncSubtitleCalls, [1]);
    expect(find.text('Sync finished: 3 file(s) scanned'), findsOneWidget);
  });

  testWidgets('series view summarises episodes and lists those missing subtitles',
      (tester) async {
    await pumpScreen(tester,
        kind: SubtitleMaintenanceKind.series, id: 6, title: 'A Knight of the Seven Kingdoms');

    expect(find.textContaining('A Knight of the Seven Kingdoms · 2 episode(s)'), findsOneWidget);
    expect(find.textContaining('1 missing a wanted language'), findsOneWidget);
    expect(find.text('S01E01'), findsOneWidget);
    expect(find.textContaining('missing zh'), findsOneWidget);

    await tester.tap(find.text('Scan for subtitles'));
    await tester.pumpAndSettle();
    expect(api.scanSubtitleCalls, [6]);
    expect(find.text('Scan finished: 5 subtitle(s), 2 new'), findsWidgets);
  });

  testWidgets('shows an error with Retry and recovers', (tester) async {
    api.getMovieSubtitlesError = Exception('server unreachable');
    await pumpScreen(tester);

    expect(find.text('Could not load the subtitle inventory'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    api.getMovieSubtitlesError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('12 Angry Men (1957).mkv'), findsOneWidget);
  });
}
