// 2026-12-19: an episode started straight from Home (the New in Episodes row, or the hero) used
// to be pushed with no queue, so it ended with no Up Next / skip-next while the same episode
// started from Series detail or Continue Watching got one. The episode feed already carries the
// series id; Home now builds the same queue.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/home/home_screen.dart';
import 'package:mediarr_client/features/library/continue_watching_section.dart';
import 'package:mediarr_client/features/playback/playback_screen.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/shared/models/episode.dart';
import 'package:mediarr_client/shared/models/library_item.dart';
import 'package:mediarr_client/shared/models/season.dart';
import 'package:mediarr_client/shared/models/series.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/fakes/fake_media_player.dart';

Series _series() => Series(
      id: 7,
      title: 'How I Met Your Mother',
      seasons: [
        Season(
          id: 70,
          seasonNumber: 1,
          episodeCount: 4,
          episodeFileCount: 3,
          episodes: [
            Episode(id: 101, seasonNumber: 1, episodeNumber: 1, title: 'Pilot', hasFile: true),
            Episode(id: 102, seasonNumber: 1, episodeNumber: 2, title: 'Purple Giraffe', hasFile: true),
            Episode(id: 103, seasonNumber: 1, episodeNumber: 3, title: 'Sweet Taste of Liberty', hasFile: true),
            Episode(id: 104, seasonNumber: 1, episodeNumber: 4, title: 'Return of the Shirt'),
          ],
        ),
      ],
    );

void main() {
  testWidgets('starting an episode from the New in Episodes row builds the play queue',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = FakeMediarrApiClient()..getSeriesDetailReturn = _series();
    final player = FakeMediaPlayer();
    final container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWith((ref) => fake),
        continueWatchingProvider.overrideWith((ref) async => const []),
        recentlyAddedProvider.overrideWith((ref) async => const []),
        newMoviesProvider.overrideWith((ref) async => const []),
        newEpisodesProvider.overrideWith(
          (ref) async => const [
            LibraryItem(
              id: 101,
              title: 'Pilot',
              type: 'episode',
              seriesId: 7,
              seriesTitle: 'How I Met Your Mother',
              seasonNumber: 1,
              episodeNumber: 1,
            ),
          ],
        ),
        newPodcastsProvider.overrideWith((ref) async => const []),
        playbackServiceProvider.overrideWith((ref) => PlaybackService(
              ref.read(apiClientProvider.notifier),
              player: player,
              subtitleRenderer: FakeSubtitleRenderer(),
            )),
      ],
    );

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: mediarrDarkTheme,
          home: const HomeScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.text('Pilot');
    expect(card, findsWidgets, reason: 'The New in Episodes row renders the filed episode card.');
    await tester.ensureVisible(card.first);
    await tester.tap(card.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(
      fake.getSeriesDetailCalls,
      contains(7),
      reason: 'Starting an episode from Home must fetch its series to build the play queue.',
    );

    final screen = tester.widget<PlaybackScreen>(find.byType(PlaybackScreen));
    expect(
      screen.queue.map((item) => item.mediaId).toList(),
      [102, 103],
      reason: 'The queue must hold the playable episodes after S01E01 and skip the missing S01E04.',
    );

    // Dispose in-body: the overlay auto-hide timer re-arms while the service is alive.
    await container.read(playbackServiceProvider.notifier).stop();
    container.dispose();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
}
