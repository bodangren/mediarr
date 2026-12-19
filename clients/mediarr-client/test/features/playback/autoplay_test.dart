// FR-3 next-episode autoplay, on the real PlaybackScreen with FakeMediaPlayer.
//
// Before this phase the capability existed but was dead: `PlaybackScreen`
// accepted a `nextEpisode` callback and rendered a `Next Episode` button and a
// skip-next transport button, but no caller ever passed one, so nothing could
// ever advance.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/media_player.dart';
import 'package:mediarr_client/features/playback/playback_queue.dart';
import 'package:mediarr_client/features/playback/playback_screen.dart';
import 'package:mediarr_client/features/playback/playback_navigation.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/features/settings/settings_screen.dart';
import 'package:mediarr_client/shared/models/episode.dart';
import 'package:mediarr_client/shared/models/season.dart';
import 'package:mediarr_client/shared/models/series.dart';
import 'package:mediarr_client/shared/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/fakes/fake_media_player.dart';

List<PlaybackQueueItem> _queue() => const [
      PlaybackQueueItem(
        mediaId: 102,
        title: 'Cat\'s in the Bag...',
        seasonNumber: 1,
        episodeNumber: 2,
      ),
      PlaybackQueueItem(
        mediaId: 103,
        title: '...And the Bag\'s in the River',
        seasonNumber: 1,
        episodeNumber: 3,
      ),
    ];

void main() {
  late FakeMediaPlayer player;
  late FakeMediarrApiClient fakeApi;

  setUp(() {
    player = FakeMediaPlayer();
    fakeApi = FakeMediarrApiClient();
  });

  Future<void> pumpScreen(
    WidgetTester tester, {
    required int mediaId,
    String mediaType = 'episode',
    List<PlaybackQueueItem> queue = const [],
    bool autoplayEnabled = true,
    Duration resumeFrom = Duration.zero,
    int maxOpenRetries = defaultMaxOpenRetries,
  }) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) => fakeApi),
          autoplayNextEpisodeProvider.overrideWith((ref) async => autoplayEnabled),
          playbackServiceProvider.overrideWith((ref) => PlaybackService(
                ref.read(apiClientProvider.notifier),
                player: player,
                subtitleRenderer: FakeSubtitleRenderer(),
                maxOpenRetries: maxOpenRetries,
              )),
        ],
        child: MaterialApp(
          home: PlaybackScreen(
            streamUrl: 'http://example.com/$mediaId.mp4',
            title: 'Breaking Bad - S01E01',
            mediaId: mediaId,
            mediaType: mediaType,
            resumeFrom: resumeFrom,
            queue: queue,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  /// Ends the current episode, which is what the player reports at the end of
  /// a stream.
  Future<void> completeEpisode(WidgetTester tester) async {
    player.emitStatus(MediaPlayerStatus.completed);
    await tester.pump();
    await tester.pump();
  }

  group('FR-3 queue construction', () {
    test('builds the remaining episodes of the season, then the next season', () {
      final series = Series(
        id: 1,
        title: 'Breaking Bad',
        seasons: [
          Season(
            id: 10,
            seasonNumber: 1,
            episodes: List.generate(
              3,
              (i) => Episode(
                id: 100 + i + 1,
                seasonNumber: 1,
                episodeNumber: i + 1,
                title: 'S1E${i + 1}',
                hasFile: true,
              ),
            ),
          ),
          Season(
            id: 20,
            seasonNumber: 2,
            episodes: List.generate(
              2,
              (i) => Episode(
                id: 200 + i + 1,
                seasonNumber: 2,
                episodeNumber: i + 1,
                title: 'S2E${i + 1}',
                hasFile: true,
              ),
            ),
          ),
        ],
      );

      final queue = buildEpisodeQueue(series, episodeId: 101);

      expect(
        queue.map((item) => item.mediaId).toList(),
        [102, 103, 201, 202],
        reason: 'The queue must continue through the season and then into the '
            'next season.',
      );
      expect(queue.first.title, 'S1E2');
      expect(queue.last.seasonNumber, 2);
      expect(queue.last.episodeNumber, 2);
    });

    test('is empty for the last episode of the last season', () {
      final series = Series(
        id: 1,
        title: 'Breaking Bad',
        seasons: [
          Season(
            id: 10,
            seasonNumber: 1,
            episodes: [
              Episode(
                id: 101,
                seasonNumber: 1,
                episodeNumber: 1,
                hasFile: true,
              ),
            ],
          ),
        ],
      );

      expect(buildEpisodeQueue(series, episodeId: 101), isEmpty);
    });

    test('is empty when the episode is not in the series', () {
      final series = Series(
        id: 1,
        title: 'Breaking Bad',
        seasons: [
          Season(
            id: 10,
            seasonNumber: 1,
            episodes: [
              Episode(
                id: 101,
                seasonNumber: 1,
                episodeNumber: 1,
                hasFile: true,
              ),
            ],
          ),
        ],
      );

      expect(buildEpisodeQueue(series, episodeId: 999), isEmpty);
    });

    test('skips episodes whose files are missing and continues to the next playable one', () {
      final series = Series(
        id: 1,
        title: 'Breaking Bad',
        seasons: [
          Season(
            id: 10,
            seasonNumber: 1,
            episodes: [
              Episode(id: 101, seasonNumber: 1, episodeNumber: 1, hasFile: true),
              Episode(id: 102, seasonNumber: 1, episodeNumber: 2),
              Episode(id: 103, seasonNumber: 1, episodeNumber: 3, hasFile: true),
            ],
          ),
        ],
      );

      expect(
        buildEpisodeQueue(series, episodeId: 101).map((item) => item.mediaId).toList(),
        [103],
        reason: 'A metadata-only episode must never be offered as the next one.',
      );
    });

    test('is empty when every later episode is missing (The Expanse S04E10 -> S05/S06)', () {
      final series = Series(
        id: 56,
        title: 'The Expanse',
        seasons: [
          Season(
            id: 40,
            seasonNumber: 4,
            episodes: [
              Episode(id: 409, seasonNumber: 4, episodeNumber: 9, hasFile: true),
              Episode(id: 410, seasonNumber: 4, episodeNumber: 10, hasFile: true),
            ],
          ),
          Season(
            id: 50,
            seasonNumber: 5,
            episodes: [
              Episode(id: 501, seasonNumber: 5, episodeNumber: 1),
              Episode(id: 502, seasonNumber: 5, episodeNumber: 2),
            ],
          ),
        ],
      );

      expect(
        buildEpisodeQueue(series, episodeId: 410),
        isEmpty,
        reason: 'After the last playable episode Up Next must stop instead of opening a 404.',
      );
      expect(
        buildEpisodeQueue(series, episodeId: 409).map((item) => item.mediaId).toList(),
        [410],
      );
    });
  });

  group('FR-3 Up Next countdown', () {
    testWidgets('shows the next episode with a countdown when an episode ends',
        (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());

      await completeEpisode(tester);

      expect(find.text('Up Next'), findsOneWidget);
      expect(find.textContaining("Cat's in the Bag..."), findsWidgets);
      expect(find.text('Play now'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      // The countdown starts at 15 s (FR-3).
      expect(find.textContaining('15'), findsWidgets);
    });

    testWidgets('does not start the next episode before the countdown ends',
        (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.pump(const Duration(seconds: 14));

      expect(
        player.openCalls.length,
        opensBefore,
        reason: 'Nothing may start while the countdown is still running.',
      );
      expect(find.text('Up Next'), findsOneWidget);
    });

    testWidgets('starts the next episode when the countdown expires',
        (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.pump(const Duration(seconds: 16));

      expect(
        player.openCalls.length,
        opensBefore + 1,
        reason: 'The countdown expiry must start the next episode.',
      );
      expect(find.text('Up Next'), findsNothing);
    });

    testWidgets('a D-pad press cancels the countdown, so nothing auto-starts',
        (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      // Well past the original countdown window.
      await tester.pump(const Duration(seconds: 30));

      expect(
        player.openCalls.length,
        opensBefore,
        reason: 'A key press must cancel autoplay: nobody may be forced into '
            'watching something they did not choose.',
      );
      expect(find.text('Up Next'), findsOneWidget);
    });

    testWidgets('Play now starts the next episode immediately', (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.tap(find.text('Play now'));
      await tester.pump();
      await tester.pump();

      expect(player.openCalls.length, opensBefore + 1);
    });

    testWidgets('Cancel returns to the completed overlay with a Next control',
        (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(seconds: 30));

      expect(player.openCalls.length, opensBefore);
      expect(find.text('Up Next'), findsNothing);
      expect(find.text('Next Episode'), findsOneWidget);
      expect(find.text('Replay'), findsOneWidget);
    });
  });

  group('FR-3 when autoplay is off or there is nothing next', () {
    testWidgets('the toggle off stops anything from starting', (tester) async {
      await pumpScreen(
        tester,
        mediaId: 101,
        queue: _queue(),
        autoplayEnabled: false,
      );
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.pump(const Duration(seconds: 30));

      expect(player.openCalls.length, opensBefore);
      expect(find.text('Up Next'), findsNothing);
      expect(find.text('Playback Complete'), findsOneWidget);
    });

    testWidgets('the last episode offers no next control', (tester) async {
      await pumpScreen(tester, mediaId: 101);

      await completeEpisode(tester);

      expect(find.text('Up Next'), findsNothing);
      expect(find.text('Next Episode'), findsNothing);
      expect(find.text('Playback Complete'), findsOneWidget);
    });

    testWidgets('a movie never advances', (tester) async {
      await pumpScreen(tester, mediaId: 7, mediaType: 'movie');
      final opensBefore = player.openCalls.length;

      await completeEpisode(tester);
      await tester.pump(const Duration(seconds: 30));

      expect(
        player.openCalls.length,
        opensBefore,
        reason: 'Movies must never auto-advance, even with a queue present.',
      );
      expect(find.text('Playback Complete'), findsOneWidget);
    });
  });

  group('FR-3 route boundary', () {
    test('reads a well-formed queue', () {
      final queue = readPlaybackQueueFromExtra({
        'streamUrl': 'http://x/1',
        'queue': [
          {
            'mediaId': 102,
            'title': 'Next',
            'seasonNumber': 1,
            'episodeNumber': 2,
          },
        ],
      });

      expect(queue, hasLength(1));
      expect(queue.single.mediaId, 102);
      expect(queue.single.label, 'S01E02');
    });

    test('drops malformed entries instead of trusting them', () {
      final queue = readPlaybackQueueFromExtra({
        'queue': [
          'not an item',
          42,
          {'mediaId': 'nope', 'title': 'x', 'seasonNumber': 1, 'episodeNumber': 2},
          {'title': 'x', 'seasonNumber': 1, 'episodeNumber': 2},
          null,
        ],
      });

      expect(
        queue,
        isEmpty,
        reason: 'A malformed queue must disable autoplay, not crash playback.',
      );
    });

    test('returns an empty queue for a missing or foreign extra', () {
      expect(readPlaybackQueueFromExtra(null), isEmpty);
      expect(readPlaybackQueueFromExtra('nope'), isEmpty);
      expect(readPlaybackQueueFromExtra(<String, dynamic>{}), isEmpty);
    });
  });


  group('FR-3 auto-advance resume position (2026-12-19)', () {
    PlaybackManifest manifest({int? resumeSeconds}) => PlaybackManifest(
          streamUrl: 'http://example.com/manifest.mp4',
          metadata: const PlaybackManifestMetadata(
            mediaType: 'EPISODE',
            mediaId: 102,
            title: "Cat's in the Bag...",
          ),
          resume: resumeSeconds == null
              ? null
              : PlaybackManifestResume(
                  userId: 'lan-default',
                  position: resumeSeconds,
                  duration: 2405,
                  progress: resumeSeconds / 2405,
                  isWatched: false,
                  lastWatched: DateTime.utc(2026, 12, 1),
                ),
        );

    testWidgets(
        'auto-advance starts the next episode at 0:00, not at the first episode\'s resume',
        (tester) async {
      fakeApi.getPlaybackManifestReturn = manifest();
      await pumpScreen(
        tester,
        mediaId: 101,
        queue: _queue(),
        resumeFrom: const Duration(minutes: 26, seconds: 7),
      );
      expect(player.openStartCalls.single, const Duration(minutes: 26, seconds: 7),
          reason: 'The opened episode still resumes where the viewer left it.');

      await completeEpisode(tester);
      await tester.pump(const Duration(seconds: 16));

      expect(player.openCalls.length, 2);
      expect(player.openStartCalls.last, Duration.zero,
          reason: 'Owner report 2026-12-19: Supernatural S02E04 was resumed at 26:07 and '
              'auto-advance started S02E05 (no progress of its own) at 26:07. The first '
              'episode\'s resume must never be applied to the next one.');
    });

    testWidgets('auto-advance uses the next episode\'s own saved position',
        (tester) async {
      fakeApi.getPlaybackManifestReturn = manifest(resumeSeconds: 600);
      await pumpScreen(
        tester,
        mediaId: 101,
        queue: _queue(),
        resumeFrom: const Duration(minutes: 26, seconds: 7),
      );
      expect(player.openStartCalls.single, const Duration(minutes: 26, seconds: 7),
          reason: 'The opened episode keeps the furthest of its caller and manifest resume.');

      await completeEpisode(tester);
      await tester.pump(const Duration(seconds: 16));

      expect(player.openCalls.length, 2);
      expect(player.openStartCalls.last, const Duration(seconds: 600),
          reason: 'The next episode resumes from its own manifest position (600 s), '
              'not from the first episode\'s 26:07.');
    });

    testWidgets('Retry after a failed auto-advance keeps the next episode\'s own resume',
        (tester) async {
      fakeApi.getPlaybackManifestReturn = manifest(resumeSeconds: 600);
      await pumpScreen(
        tester,
        mediaId: 101,
        queue: _queue(),
        resumeFrom: const Duration(minutes: 26, seconds: 7),
        maxOpenRetries: 0,
      );
      expect(player.openStartCalls.single, const Duration(minutes: 26, seconds: 7));

      await completeEpisode(tester);
      player.throwOnOpen = true;
      await tester.pump(const Duration(seconds: 16));
      await tester.pump();
      expect(find.text("Couldn't play this video"), findsOneWidget);

      player.throwOnOpen = false;
      await tester.tap(find.text('Retry'));
      await tester.pump();
      await tester.pump();

      expect(player.openStartCalls.last, const Duration(seconds: 600),
          reason: 'Retry re-opens the auto-advanced item; it must keep that item\'s own '
              'resume (600 s), not the first episode\'s 26:07.');
    });
  });

  group('FR-3 settings toggle', () {
    testWidgets('is on by default and toggles to off', (tester) async {
      SharedPreferences.setMockInitialValues({});

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWith((ref) => FakeMediarrApiClient()),
          ],
          child: const MaterialApp(home: SettingsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Autoplay next episode'), findsOneWidget);
      expect(find.text('On'), findsOneWidget);

      await tester.tap(find.text('Autoplay next episode'));
      await tester.pumpAndSettle();

      expect(find.text('Off'), findsOneWidget);

      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getBool(kAutoplayNextEpisodeKey),
        isFalse,
        reason: 'The choice must persist, not live in memory.',
      );
    });
  });

  group('FR-3 transport', () {
    testWidgets('skip next is present when a next episode exists',
        (tester) async {
      await pumpScreen(tester, mediaId: 101, queue: _queue());

      // The transport overlay is visible after start.
      await tester.pump();
      expect(find.byIcon(Icons.skip_next), findsOneWidget);
    });

    testWidgets('skip next is absent for the last episode', (tester) async {
      await pumpScreen(tester, mediaId: 101);

      await tester.pump();
      expect(find.byIcon(Icons.skip_next), findsNothing);
    });
  });
}