// YouTube "Resume · 8:35 / 9:31" cards must actually resume (found on the TV 2026-12-19).
//
// `openYoutubePlayback` built the PlaybackScreen without a resumeFrom, so every YouTube tap
// started at 0:00 even when the card showed a saved position. The position shown on the card is
// `YoutubeVideo.position`; a watched video starts over.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/playback_navigation.dart';
import 'package:mediarr_client/features/playback/playback_queue.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/shared/models/youtube_video.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/fakes/fake_media_player.dart';

YoutubeVideo _video({required int position, bool isWatched = false}) => YoutubeVideo(
      id: 1146,
      videoId: 'ufv9matC2_Q',
      title: 'SpaceX Insider: Why Superintelligence Is Key To Mars',
      streamUrl: '/stream/1146',
      thumbUrl: '',
      channel: 'Solving The Money Problem',
      position: position,
      isWatched: isWatched,
    );

void main() {
  late FakeMediaPlayer player;
  late FakeMediarrApiClient fakeApi;

  setUp(() {
    player = FakeMediaPlayer();
    fakeApi = FakeMediarrApiClient();
  });

  Future<void> tapCard(WidgetTester tester, YoutubeVideo video) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) => fakeApi),
          autoplayNextEpisodeProvider.overrideWith((ref) async => true),
          playbackServiceProvider.overrideWith((ref) => PlaybackService(
                ref.read(apiClientProvider.notifier),
                player: player,
                subtitleRenderer: FakeSubtitleRenderer(),
              )),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => openYoutubePlayback(
                    context,
                    client: fakeApi,
                    video: video,
                  ),
                  child: const Text('Play card'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Play card'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('a card showing Resume opens at its saved position', (tester) async {
    await tapCard(tester, _video(position: 515));

    expect(player.openCalls, hasLength(1));
    expect(player.openStartCalls.single, const Duration(seconds: 515),
        reason: 'SpaceX Insider showed "Resume · 8:35 / 9:31" (515 s) but started at 0:00; '
            'the tapped card must open where the list says it will.');
  });

  testWidgets('a watched card starts over at 0:00', (tester) async {
    await tapCard(tester, _video(position: 571, isWatched: true));

    expect(player.openStartCalls.single, Duration.zero,
        reason: 'A finished video must not open at its end position.');
  });

  testWidgets('a card with no saved position starts at 0:00', (tester) async {
    await tapCard(tester, _video(position: 0));

    expect(player.openStartCalls.single, Duration.zero);
  });
}
