import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/media_player.dart';
import 'package:mediarr_client/features/playback/playback_screen.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/fakes/fake_media_player.dart';

/// UI review 2026-12-17: the playback HUD used to show "42:26" beside
/// "00:00 --42:26" while the duration was unknown, a bare square as the only
/// way out, and a Play triangle while the stream was buffering.
void main() {
  late FakeMediarrApiClient apiClient;
  late FakeMediaPlayer player;
  late FakeSubtitleRenderer renderer;

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) => apiClient),
          playbackServiceProvider.overrideWith((ref) {
            return PlaybackService(
              ref.read(apiClientProvider.notifier),
              player: player,
              subtitleRenderer: renderer,
            );
          }),
        ],
        child: const MaterialApp(
          home: PlaybackScreen(
            streamUrl: 'http://example.com/movie.mp4',
            title: 'Some Movie',
            mediaId: 7,
            mediaType: 'movie',
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  setUp(() {
    apiClient = FakeMediarrApiClient();
    player = FakeMediaPlayer();
    renderer = FakeSubtitleRenderer();
  });

  testWidgets('duration and remaining stay hidden until the duration is known',
      (tester) async {
    await pumpScreen(tester);

    // Position only; the total (-remaining) was rendering as 00:00 --42:26.
    expect(find.text('00:00'), findsOneWidget);
    expect(find.textContaining('-'), findsNothing);

    await tester.runAsync(() async {
      player.emitDuration(const Duration(minutes: 27, seconds: 49));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();

    expect(find.text('27:49'), findsOneWidget);
    expect(find.text('-27:49'), findsOneWidget);
  });

  testWidgets('buffering reads as active and explains the way out',
      (tester) async {
    await pumpScreen(tester);

    // Before any status, the transport shows the paused/loading glyph.
    expect(find.byIcon(Icons.play_circle_filled), findsOneWidget);

    await tester.runAsync(() async {
      player.emitStatus(MediaPlayerStatus.buffering);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();

    expect(find.text('Buffering…'), findsOneWidget);
    expect(find.textContaining('press Stop'), findsOneWidget);
    // Buffering is not a pause: a Play triangle invited a restart press.
    expect(find.byIcon(Icons.pause_circle_filled), findsOneWidget);
  });

  testWidgets('the deliberate exit carries a visible Stop label',
      (tester) async {
    await pumpScreen(tester);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
  });

  testWidgets('buffering with the HUD hidden names Back as the exit',
      (tester) async {
    await pumpScreen(tester);
    await tester.runAsync(() async {
      player.emitStatus(MediaPlayerStatus.playing);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('Some Movie'), findsNothing, reason: 'HUD auto-hid while playing');

    await tester.runAsync(() async {
      player.emitStatus(MediaPlayerStatus.buffering);
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();

    expect(find.text('Buffering…'), findsOneWidget);
    expect(find.textContaining('press Back to exit'), findsOneWidget,
        reason: 'With the HUD hidden, Back is the exit the viewer can use.');
    expect(find.textContaining('press Stop'), findsNothing,
        reason: 'The hidden HUD has no Stop on screen to press.');
  });
}
