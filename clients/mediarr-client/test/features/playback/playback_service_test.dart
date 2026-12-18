import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/media_player.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/features/playback/track_selection.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_media_player.dart';

void main() {
  group('normalizeResumeOffset', () {
    test('keeps positive offsets unchanged', () {
      expect(
        normalizeResumeOffset(const Duration(seconds: 90)),
        const Duration(seconds: 90),
      );
    });

    test('clamps negative offsets to zero', () {
      expect(
        normalizeResumeOffset(const Duration(seconds: -5)),
        Duration.zero,
      );
    });
  });

  group('PlaybackState', () {
    test('default state is idle', () {
      const state = PlaybackState();
      expect(state.status, PlaybackStatus.idle);
      expect(state.position, Duration.zero);
      expect(state.duration, Duration.zero);
      expect(state.mediaTitle, isNull);
      expect(state.mediaId, isNull);
      expect(state.mediaType, isNull);
      expect(state.error, isNull);
      // FR-7: hidden by default. `showOverlay()` brings it up (startup and
      // every input) and the 4 s window hides it again.
      expect(state.overlayVisible, false);
      expect(state.subtitleTracks, isEmpty);
      expect(state.selectedSubtitleIndex, isNull);
    });

    test('progress is 0 when duration is 0', () {
      const state = PlaybackState();
      expect(state.progress, 0.0);
    });

    test('progress computes correctly', () {
      const state = PlaybackState(
        position: Duration(seconds: 30),
        duration: Duration(seconds: 120),
      );
      expect(state.progress, 0.25);
    });

    test('progress at 100%', () {
      const state = PlaybackState(
        position: Duration(seconds: 60),
        duration: Duration(seconds: 60),
      );
      expect(state.progress, 1.0);
    });

    test('copyWith preserves unchanged fields', () {
      const original = PlaybackState(
        status: PlaybackStatus.playing,
        mediaTitle: 'Test Movie',
        mediaId: 42,
        mediaType: 'movie',
        position: Duration(seconds: 10),
        duration: Duration(minutes: 2),
      );

      final updated = original.copyWith(position: const Duration(seconds: 20));

      expect(updated.status, PlaybackStatus.playing);
      expect(updated.mediaTitle, 'Test Movie');
      expect(updated.mediaId, 42);
      expect(updated.mediaType, 'movie');
      expect(updated.position, const Duration(seconds: 20));
      expect(updated.duration, const Duration(minutes: 2));
    });

    test('copyWith can change status', () {
      const state = PlaybackState(status: PlaybackStatus.playing);
      final paused = state.copyWith(status: PlaybackStatus.paused);
      expect(paused.status, PlaybackStatus.paused);
    });

    test('copyWith can set error', () {
      const state = PlaybackState();
      final errorState = state.copyWith(
        status: PlaybackStatus.error,
        error: 'Network timeout',
      );
      expect(errorState.status, PlaybackStatus.error);
      expect(errorState.error, 'Network timeout');
    });

    test('copyWith can update overlay visibility', () {
      const state = PlaybackState(overlayVisible: true);
      final hidden = state.copyWith(overlayVisible: false);
      expect(hidden.overlayVisible, false);
    });

    test('copyWith can update subtitle tracks', () {
      const state = PlaybackState();
      final withSubs = state.copyWith(
        subtitleTracks: [
          SubtitleTrackInfo(id: 's1', language: 'eng', title: 'English'),
          SubtitleTrackInfo(id: 's2', language: 'spa', title: 'Spanish'),
        ],
        selectedSubtitleIndex: 0,
      );
      expect(withSubs.subtitleTracks.length, 2);
      expect(withSubs.subtitleTracks.first.language, 'eng');
      expect(withSubs.selectedSubtitleIndex, 0);
    });
  });

  group('PlaybackStatus', () {
    test('has all expected values', () {
      expect(PlaybackStatus.values, contains(PlaybackStatus.idle));
      expect(PlaybackStatus.values, contains(PlaybackStatus.loading));
      expect(PlaybackStatus.values, contains(PlaybackStatus.playing));
      expect(PlaybackStatus.values, contains(PlaybackStatus.paused));
      expect(PlaybackStatus.values, contains(PlaybackStatus.buffering));
      expect(PlaybackStatus.values, contains(PlaybackStatus.error));
      expect(PlaybackStatus.values, contains(PlaybackStatus.completed));
    });
  });

  group('PlaybackService — resume (owner defect 2026-11-07)', () {
    late FakeMediaPlayer player;
    late FakeSubtitleRenderer renderer;
    late PlaybackService service;

    setUp(() {
      player = FakeMediaPlayer();
      renderer = FakeSubtitleRenderer();
      service = PlaybackService(
        MediarrApiClient(),
        player: player,
        subtitleRenderer: renderer,
      );
    });

    tearDown(() async {
      await service.stop();
      await player.dispose();
    });

    test('resume position is applied through open(), not a post-open seek', () async {
      await service.play(
        streamUrl: 'http://example.com/ep.mkv',
        title: 'Episode',
        mediaId: 959,
        mediaType: 'episode',
        resumeFrom: const Duration(seconds: 600),
      );

      // The player load path owns the start position. A seek after open() is
      // discarded by mpv when the file finishes loading, which restarted every
      // resume at 0:00 on the TV (measured 2026-11-07).
      expect(player.openStartCalls, [const Duration(seconds: 600)]);
      // No seek is issued *before* the media loads; the enforced seek happens
      // only after the first duration report (see the dedicated test).
      expect(player.seekCalls, isEmpty);
    });

    testWidgets(
        'seeks to the resume point once the media reports a duration', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await service.play(
          streamUrl: 'http://example.com/ep.mkv',
          title: 'Episode',
          mediaId: 959,
          mediaType: 'episode',
          resumeFrom: const Duration(seconds: 600),
        );
        // The load signal: the player only knows a duration once the file is
        // open. `Media.start` alone did not move playback on the Android box,
        // so the service must seek after this point.
        player.emitDuration(const Duration(seconds: 1365));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        player.emitPosition(const Duration(seconds: 600));
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      });

      expect(
        player.seekCalls,
        isNotEmpty,
        reason: 'A resume must be enforced after the media loads.',
      );
      expect(
        player.seekCalls.every((call) => call == const Duration(seconds: 600)),
        isTrue,
      );
    });

    testWidgets('seeks immediately when the duration is already known', (
      tester,
    ) async {
      await tester.runAsync(() async {
        // Simulate the load completing before play() returns: the broadcast
        // duration stream has already emitted, so the service must use the
        // current state instead of waiting for a second event.
        player.emitDurationOnOpen = const Duration(seconds: 1365);
        await service.play(
          streamUrl: 'http://example.com/ep.mkv',
          title: 'Episode',
          mediaId: 959,
          mediaType: 'episode',
          resumeFrom: const Duration(seconds: 600),
        );
        player.emitPosition(const Duration(seconds: 600));
        await Future<void>.delayed(const Duration(milliseconds: 1200));
      });

      expect(
        player.seekCalls,
        contains(const Duration(seconds: 600)),
        reason: 'An already-loaded media must still be resumed.',
      );
    });

    test('a zero resume plays from the start without a start offset', () async {
      await service.play(
        streamUrl: 'http://example.com/ep.mkv',
        title: 'Episode',
        mediaId: 959,
        mediaType: 'episode',
      );

      expect(player.openStartCalls, [Duration.zero]);
      expect(player.seekCalls, isEmpty);
    });

    test('no progress is reported while the stream is still opening', () async {
      final reports = <int>[];
      service = PlaybackService(
        _RecordingApiClient(reports),
        player: player,
        subtitleRenderer: renderer,
      );

      await service.play(
        streamUrl: 'http://example.com/ep.mkv',
        title: 'Episode',
        mediaId: 959,
        mediaType: 'episode',
        resumeFrom: const Duration(seconds: 600),
      );

      // status == loading; position is the optimistic resume value. Writing it
      // would be harmless, but writing a *zero* position here is what corrupted
      // the stored bookmark (846 s -> 32 s on the device).
      await service.stop();
      expect(reports, isEmpty,
          reason: 'Progress must not be written from the loading state.');
      // The pending resume enforcement must not throw after stop().
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
  });

  group('PlaybackService — slow/failed open retry (2026-11-07)', () {
    late FakeMediaPlayer player;
    late FakeSubtitleRenderer renderer;
    late PlaybackService service;

    setUp(() {
      player = FakeMediaPlayer();
      renderer = FakeSubtitleRenderer();
      service = PlaybackService(
        MediarrApiClient(),
        player: player,
        subtitleRenderer: renderer,
        retryDelay: const Duration(milliseconds: 20),
        maxOpenRetries: 1,
      );
    });

    tearDown(() async {
      await service.stop();
      await player.dispose();
    });

    testWidgets('a failed open is retried automatically instead of erroring', (
      tester,
    ) async {
      await tester.runAsync(() async {
        await service.play(
          streamUrl: 'http://example.com/ep.mkv',
          title: 'Episode',
          mediaId: 1094,
          mediaType: 'episode',
        );
        expect(player.openCalls, hasLength(1));

        // libmpv reports this when the server is briefly too slow (event-loop
        // stall / drive spin-up), even though the file serves 206 a moment
        // later.
        player.emitError(
          'Failed to open http://example.com/ep.mkv.',
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });

      expect(
        player.openCalls.length,
        greaterThanOrEqualTo(2),
        reason: 'The service must retry a failed open before surfacing it as '
            'a playback error.',
      );
    });

    test('the open-retry budget rides out a stalled engine', () {
      // 2026-11-26: the TV gave up after 3 quick opens while the engine was
      // stalled for minutes (player error: Failed to open .../stream).
      expect(defaultMaxOpenRetries, greaterThanOrEqualTo(6));
      expect(maxOpenRetryDelay, const Duration(seconds: 15));
    });

    test('open retries back off exponentially and then cap', () {
      const base = Duration(milliseconds: 1500);
      expect(openRetryBackoff(base, 1), const Duration(milliseconds: 1500));
      expect(openRetryBackoff(base, 2), const Duration(seconds: 3));
      expect(openRetryBackoff(base, 3), const Duration(seconds: 6));
      expect(openRetryBackoff(base, 4), const Duration(seconds: 12));
      expect(openRetryBackoff(base, 5), const Duration(seconds: 15));
      expect(openRetryBackoff(base, 9), const Duration(seconds: 15));
    });

    test('retry budget is bounded so a dead URL cannot loop forever', () async {
      await service.play(
        streamUrl: 'http://example.com/gone.mkv',
        title: 'Episode',
        mediaId: 5,
        mediaType: 'episode',
      );
      player.emitError('Failed to open');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      player.emitError('Failed to open');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      player.emitError('Failed to open');
      await Future<void>.delayed(const Duration(milliseconds: 200));

      // 1 initial open + at most maxOpenRetries retries.
      expect(player.openCalls.length, lessThanOrEqualTo(2));
    });

    test('an open failure stays buffering while a retry remains and only errors when the budget is spent', () async {
      await service.play(
        streamUrl: 'http://example.com/gone.mkv',
        title: 'Episode',
        mediaId: 5,
        mediaType: 'episode',
      );
      player.emitError('Failed to open');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(service.state.status, PlaybackStatus.buffering,
          reason: 'The error screen must not flash while an automatic retry is pending.');
      expect(service.state.error, isNull);

      await Future<void>.delayed(const Duration(milliseconds: 60)); // the single retry fires
      player.emitError('Failed to open');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(service.state.status, PlaybackStatus.error);
      expect(service.state.error, contains('Failed to open'));
    });
  });

  group('PlaybackService — default track selection (FR-6)', () {
    late FakeMediaPlayer player;
    late FakeSubtitleRenderer renderer;
    late PlaybackService service;

    setUp(() {
      player = FakeMediaPlayer();
      renderer = FakeSubtitleRenderer();
      service = PlaybackService(
        MediarrApiClient(),
        player: player,
        subtitleRenderer: renderer,
      );
    });

    tearDown(() async {
      await service.stop();
      await player.dispose();
    });

    testWidgets(
      'multi-track fixture (eng+jpn audio, zho+eng subs) selects eng/zho',
      (tester) async {
        await tester.runAsync(() async {
          // Pump microtasks so the service's `_listenToPlayer` subscriptions
          // are wired before we emit on the streams.
          await Future<void>.delayed(Duration.zero);

          player.emitTracks(const MediaTrackLists(
            audio: [
              AudioTrackInfo(id: 'a-jpn', language: 'jpn', title: 'Japanese'),
              AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
            ],
            subtitle: [
              SubtitleTrackInfo(id: 's-eng', language: 'eng', title: 'English'),
              SubtitleTrackInfo(id: 's-zho', language: 'zho', title: 'Chinese'),
            ],
          ));

          // Allow the stream event to land on the listener.
          await Future<void>.delayed(Duration.zero);
        });

        expect(service.state.audioTracks.length, 2);
        expect(service.state.subtitleTracks.length, 2);
        expect(service.state.selectedAudioIndex, 1,
            reason: 'English audio track must be selected over Japanese.');
        expect(service.state.selectedSubtitleIndex, 1,
            reason: 'Chinese Simplified subtitle track must be selected '
                'over English.');
        expect(player.setAudioTrackCalls, contains('a-eng'));
        expect(player.setSubtitleTrackCalls, contains('s-zho'));
      },
    );

    testWidgets(
      'eng-only audio + zho-only subs fixture selects eng/no-sub fallback '
      'path is unreachable here',
      (tester) async {
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
          player.emitTracks(const MediaTrackLists(
            audio: [
              AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
            ],
            subtitle: [
              SubtitleTrackInfo(id: 's-zho', language: 'zho', title: 'Chinese'),
            ],
          ));
          await Future<void>.delayed(Duration.zero);
        });

        expect(service.state.selectedAudioIndex, 0);
        expect(service.state.selectedSubtitleIndex, 0);
        expect(player.setAudioTrackCalls, contains('a-eng'));
        expect(player.setSubtitleTrackCalls, contains('s-zho'));
      },
    );

    testWidgets(
      'no-eng fixture (jpn audio, eng subs) selects first-audio/no-subs',
      (tester) async {
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
          player.emitTracks(const MediaTrackLists(
            audio: [
              AudioTrackInfo(id: 'a-jpn', language: 'jpn', title: 'Japanese'),
              AudioTrackInfo(id: 'a-spa', language: 'spa', title: 'Spanish'),
            ],
            subtitle: [
              SubtitleTrackInfo(id: 's-eng', language: 'eng', title: 'English'),
            ],
          ));
          await Future<void>.delayed(Duration.zero);
        });

        expect(service.state.selectedAudioIndex, 0,
            reason:
                'No English audio track — first audio track must be chosen.');
        expect(service.state.selectedSubtitleIndex, isNull,
            reason: 'No Chinese Simplified sub — must NOT silently fall '
                'back to English.');
        expect(player.setSubtitleTrackCalls.last, isNull,
            reason: 'Subtitle must be explicitly disabled (not left on '
                'a non-zho track).');
      },
    );

    testWidgets(
      'zh-Hans + zh-Hant fixture picks Simplified (zh-Hans)',
      (tester) async {
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
          player.emitTracks(const MediaTrackLists(
            audio: [
              AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
            ],
            subtitle: [
              SubtitleTrackInfo(id: 's-hant', language: 'zh-Hant', title: 'Traditional'),
              SubtitleTrackInfo(id: 's-hans', language: 'zh-Hans', title: 'Simplified'),
            ],
          ));
          await Future<void>.delayed(Duration.zero);
        });

        expect(service.state.selectedSubtitleIndex, 1);
        expect(player.setSubtitleTrackCalls, contains('s-hans'));
      },
    );

    testWidgets(
      'attaches an external Chinese track and selects its stable ID',
      (tester) async {
        const external = ExternalSubtitleSource(
          id: 101,
          url: 'http://mediarr.local/api/playback/subtitles/101',
          languageCode: 'zho',
          format: 'srt',
        );

        await tester.runAsync(() async {
          await service.play(
            streamUrl: 'http://mediarr.local/api/stream/42?type=movie',
            title: 'Inception',
            mediaId: 42,
            mediaType: 'movie',
            externalSubtitles: const [external],
          );
          await Future<void>.delayed(Duration.zero);
          player.emitTracks(MediaTrackLists(
            subtitle: [
              SubtitleTrackInfo(
                id: external.trackId,
                language: external.languageCode,
                title: external.title,
              ),
            ],
          ));
          await Future<void>.delayed(Duration.zero);
        });

        expect(player.attachExternalSubtitlesCalls, hasLength(1));
        expect(player.attachExternalSubtitlesCalls.single, const [external]);
        expect(service.state.subtitleTracks.single.id, 'external:101');
        expect(service.state.selectedSubtitleIndex, 0);
        expect(player.setSubtitleTrackCalls, contains('external:101'));
      },
    );

    testWidgets(
      'empty subtitle list leaves selection null and disables subs',
      (tester) async {
        await tester.runAsync(() async {
          await Future<void>.delayed(Duration.zero);
          player.emitTracks(const MediaTrackLists(
            audio: [
              AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
            ],
          ));
          await Future<void>.delayed(Duration.zero);
        });

        expect(service.state.subtitleTracks, isEmpty);
        expect(service.state.selectedSubtitleIndex, isNull);
        expect(player.setSubtitleTrackCalls, isNotEmpty);
        expect(player.setSubtitleTrackCalls.last, isNull);
      },
    );

    testWidgets('manual selectSubtitle overrides the default', (tester) async {
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
        player.emitTracks(const MediaTrackLists(
          audio: [
            AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
          ],
          subtitle: [
            SubtitleTrackInfo(id: 's-zho', language: 'zho', title: 'Chinese'),
            SubtitleTrackInfo(id: 's-eng', language: 'eng', title: 'English'),
            SubtitleTrackInfo(id: 's-jpn', language: 'jpn', title: 'Japanese'),
          ],
        ));
        await Future<void>.delayed(Duration.zero);
      });

      // Default selection: Chinese.
      expect(service.state.selectedSubtitleIndex, 0);

      service.selectSubtitle(2);
      expect(service.state.selectedSubtitleIndex, 2);
      expect(player.setSubtitleTrackCalls.last, 's-jpn');
    });

    testWidgets('selectSubtitle(null) disables subtitles and clears index',
        (tester) async {
      await tester.runAsync(() async {
        await Future<void>.delayed(Duration.zero);
        player.emitTracks(const MediaTrackLists(
          audio: [
            AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
          ],
          subtitle: [
            SubtitleTrackInfo(id: 's-zho', language: 'zho', title: 'Chinese'),
          ],
        ));
        await Future<void>.delayed(Duration.zero);
      });

      service.selectSubtitle(0);
      expect(service.state.selectedSubtitleIndex, 0);

      service.selectSubtitle(null);
      expect(service.state.selectedSubtitleIndex, isNull);
      expect(player.setSubtitleTrackCalls.last, isNull);
    });

    test('applies the readable subtitle font size when playback starts',
        () async {
      await service.play(
        streamUrl: 'http://example.com/movie.mp4',
        title: 'Test Movie',
        mediaId: 42,
        mediaType: 'movie',
      );

      expect(defaultSubtitleFontSize, greaterThanOrEqualTo(100));
      expect(renderer.appliedFontSizes, contains(defaultSubtitleFontSize));
    });
  });

  group('PlaybackService — transport auto-hide (UX review 2026-11-07)', () {
    late FakeMediaPlayer player;
    late FakeSubtitleRenderer renderer;
    late PlaybackService service;

    setUp(() {
      player = FakeMediaPlayer();
      renderer = FakeSubtitleRenderer();
      service = PlaybackService(
        MediarrApiClient(),
        player: player,
        subtitleRenderer: renderer,
      );
    });

    tearDown(() async {
      await service.stop();
      await player.dispose();
    });

    testWidgets('the overlay stays up while playback is paused', (tester) async {
      await tester.runAsync(() async {
        await service.play(
          streamUrl: 'http://example.com/ep.mkv',
          title: 'Episode',
          mediaId: 1,
          mediaType: 'episode',
        );
        player.emitStatus(MediaPlayerStatus.playing);
        await Future<void>.delayed(Duration.zero);

        service.showOverlay();
        player.emitStatus(MediaPlayerStatus.paused);
        await Future<void>.delayed(const Duration(seconds: 6));
      });

      expect(
        service.state.overlayVisible,
        isTrue,
        reason: 'A paused screen with hidden controls looks frozen and gives '
            'the viewer no obvious way to resume.',
      );
    });

    testWidgets('the overlay hides 5 s after input while playing', (tester) async {
      await tester.runAsync(() async {
        await service.play(
          streamUrl: 'http://example.com/ep.mkv',
          title: 'Episode',
          mediaId: 1,
          mediaType: 'episode',
        );
        player.emitStatus(MediaPlayerStatus.playing);
        await Future<void>.delayed(Duration.zero);
        service.showOverlay();
        await Future<void>.delayed(const Duration(seconds: 6));
      });

      expect(service.state.overlayVisible, isFalse);
    });
  });

  group('PlaybackService — subtitle timing nudge (FR-7)', () {
    late FakeMediaPlayer player;
    late FakeSubtitleRenderer renderer;
    late PlaybackService service;

    setUp(() {
      player = FakeMediaPlayer();
      renderer = FakeSubtitleRenderer();
      service = PlaybackService(
        MediarrApiClient(),
        player: player,
        subtitleRenderer: renderer,
      );
    });

    tearDown(() async {
      await service.stop();
      await player.dispose();
    });

    test('nudgeSubtitleDelay accumulates offsets', () async {
      await service.nudgeSubtitleDelay(const Duration(milliseconds: 500));
      await service.nudgeSubtitleDelay(const Duration(seconds: 1));
      expect(service.state.subtitleDelay, const Duration(milliseconds: 1500));
      expect(renderer.setDelays, [
        const Duration(milliseconds: 500),
        const Duration(milliseconds: 1500),
      ]);
    });

    test('nudgeSubtitleDelay clamps to ±60s', () async {
      for (var i = 0; i < 20; i++) {
        await service.nudgeSubtitleDelay(const Duration(seconds: 5));
      }
      expect(service.state.subtitleDelay, const Duration(seconds: 60));

      for (var i = 0; i < 30; i++) {
        await service.nudgeSubtitleDelay(const Duration(seconds: -5));
      }
      expect(service.state.subtitleDelay, const Duration(seconds: -60));
    });

    test('nudgeSubtitleDelay sets a toast label', () async {
      await service.nudgeSubtitleDelay(const Duration(milliseconds: 500));
      expect(service.state.subtitleDelayToast, 'Subs +0.5s');
    });

    test('resetSubtitleDelay returns offset and renderer to zero', () async {
      await service.nudgeSubtitleDelay(const Duration(seconds: 5));
      await service.nudgeSubtitleDelay(const Duration(seconds: 1));
      expect(service.state.subtitleDelay, const Duration(seconds: 6));

      await service.resetSubtitleDelay();
      expect(service.state.subtitleDelay, Duration.zero);
      expect(renderer.setDelays.last, Duration.zero);
      expect(service.state.subtitleDelayToast, isNull);
    });

    test('renderer receives the shifted timestamps (sub-delay contract)', () async {
      await service.nudgeSubtitleDelay(const Duration(milliseconds: 1500));
      // The renderer must receive exactly the cumulative offset; the player
      // converts this into the actual libmpv sub-delay property in
      // production. Tests assert the contract here.
      expect(renderer.setDelays.last, const Duration(milliseconds: 1500));

      await service.resetSubtitleDelay();
      expect(renderer.setDelays.last, Duration.zero);
    });

    test(
      'per-media reset: play() clears subtitleDelay even after nudges',
      () async {
        await service.nudgeSubtitleDelay(const Duration(seconds: 3));
        expect(service.state.subtitleDelay, const Duration(seconds: 3));

        await service.play(
          streamUrl: 'http://example.com/movie.mp4',
          title: 'Some Movie',
          mediaId: 7,
          mediaType: 'movie',
        );

        expect(service.state.subtitleDelay, Duration.zero);
        expect(service.state.subtitleDelayToast, isNull);
        expect(renderer.setDelays.last, Duration.zero);
      },
    );

    test(
      'per-media reset: a fresh nudge on the new media item starts from zero',
      () async {
        await service.play(
          streamUrl: 'http://example.com/movie-a.mp4',
          title: 'Movie A',
          mediaId: 1,
          mediaType: 'movie',
        );
        await service.nudgeSubtitleDelay(const Duration(seconds: 2));

        await service.play(
          streamUrl: 'http://example.com/movie-b.mp4',
          title: 'Movie B',
          mediaId: 2,
          mediaType: 'movie',
        );

        // Fresh media — offset reset.
        expect(service.state.subtitleDelay, Duration.zero);

        await service.nudgeSubtitleDelay(const Duration(milliseconds: 500));
        expect(service.state.subtitleDelay, const Duration(milliseconds: 500));
      },
    );

    test('subtitleNudgeSteps covers the Kodi-style set', () {
      expect(subtitleNudgeSteps, contains(const Duration(milliseconds: -5000)));
      expect(subtitleNudgeSteps, contains(const Duration(milliseconds: -1000)));
      expect(subtitleNudgeSteps, contains(const Duration(milliseconds: -500)));
      expect(subtitleNudgeSteps, contains(const Duration(milliseconds: 500)));
      expect(subtitleNudgeSteps, contains(const Duration(milliseconds: 1000)));
      expect(subtitleNudgeSteps, contains(const Duration(milliseconds: 5000)));
    });
  });

  group('PlaybackService — hidden seek feedback (2026-12-19)', () {
    test('the toast carries the resulting position, not just the delta', () async {
      final player = FakeMediaPlayer();
      final service = PlaybackService(
        MediarrApiClient(),
        player: player,
        subtitleRenderer: FakeSubtitleRenderer(),
      );
      addTearDown(() async {
        await service.stop();
        await player.dispose();
      });

      await service.play(
        streamUrl: 'http://example.com/movie.mp4',
        title: 'Movie',
        mediaId: 7,
        mediaType: 'movie',
      );
      await service.seekWithFeedback(const Duration(seconds: 30));

      expect(service.state.seekToast, '+30s · 00:30');
      expect(formatPlaybackClock(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    });
  });
}

/// Captures `reportPlaybackProgress` position values for resume assertions.
class _RecordingApiClient extends MediarrApiClient {
  _RecordingApiClient(this.reports);

  final List<int> reports;

  @override
  Future<void> reportPlaybackProgress({
    required int mediaId,
    required String type,
    required int positionSeconds,
    required int durationSeconds,
  }) async {
    reports.add(positionSeconds);
  }
}
