import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/library/movie_detail_screen.dart';
import 'package:mediarr_client/shared/models/movie.dart';
import 'package:mediarr_client/shared/models/subtitle_models.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review round 2 (2026-12-18): on the 1.4.10 movie detail the subtitle
/// list read "English / English · HI / ZHO", the Search button sat at the far
/// right edge (~1,000 px from the Subtitles heading), and the file card was an
/// unlabeled raw path + size.
void main() {
  testWidgets('friendly subtitle names, Search beside the heading, labelled file card',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = FakeMediarrApiClient();
    const movie = Movie(
      id: 1,
      title: '12 Angry Men',
      year: 1957,
      overview: 'The defense and the prosecution have rested.',
      monitored: true,
      hasFile: true,
      runtime: 96,
      path: '/data/Movies/12 Angry Men (1957)',
      sizeOnDisk: 9 * 1024 * 1024 * 1024,
    );
    fake.getMovieReturn = movie;
    fake.getMovieSubtitlesReturn = [
      const VariantInventory(
        variantId: 1,
        path: '/data/Movies/12 Angry Men (1957)/12 Angry Men (1957).mkv',
        subtitleTracks: [
          SubtitleTrack(
            source: 'external',
            languageCode: 'eng',
            isForced: false,
            isHi: false,
          ),
          SubtitleTrack(
            source: 'external',
            languageCode: 'zho',
            isForced: false,
            isHi: false,
          ),
        ],
        missingSubtitles: [],
      ),
    ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => fake)],
        child: MaterialApp(
          theme: mediarrDarkTheme,
          home: const Scaffold(body: MovieDetailScreen(movie: movie)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. The sidecar track reads 中文 instead of the raw ZHO code.
    expect(find.text('中文'), findsOneWidget);
    expect(find.text('English'), findsOneWidget);
    expect(find.text('ZHO'), findsNothing);

    // 2. The Search button sits beside the Subtitles heading, not at the far
    // right edge of the page.
    final heading = tester.getRect(find.text('Subtitles'));
    final search = tester.getRect(find.text('Search'));
    expect(search.left - heading.right, lessThan(120),
        reason: 'Search must be next to the Subtitles heading; it was at the '
            'far right edge (heading right ${heading.right}, search left ${search.left}).');

    // 3. The file card says what it is.
    expect(find.text('File on disk'), findsOneWidget);
    expect(find.text('/data/Movies/12 Angry Men (1957)'), findsOneWidget);
    expect(find.textContaining('GB'), findsOneWidget);
  });
}
