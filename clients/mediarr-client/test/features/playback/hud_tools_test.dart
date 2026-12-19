// HUD round 3 — the three new tools: Audio track picker, Restart, and the safe top-bar cluster.
//
// 2026-12-19: the service always chose an audio track but nothing let the viewer change it;
// there was no way to restart from the beginning mid-video; the Audio picker must behave like the
// subtitle picker (Back closes it, the HUD returns, playback is not toggled).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/media_player.dart';
import 'package:mediarr_client/features/playback/playback_queue.dart';
import 'package:mediarr_client/features/playback/playback_screen.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/features/playback/track_selection.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/fakes/fake_media_player.dart';

void main() {
  late FakeMediaPlayer player;
  late FakeMediarrApiClient fakeApi;

  setUp(() {
    player = FakeMediaPlayer();
    fakeApi = FakeMediarrApiClient();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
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
        child: const MaterialApp(
          home: PlaybackScreen(
            streamUrl: 'http://example.com/film.mp4',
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

  Future<void> emitAudioTracks(WidgetTester tester) async {
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
      player.emitTracks(const MediaTrackLists(
        audio: [
          AudioTrackInfo(id: 'a-eng', language: 'eng', title: 'English'),
          AudioTrackInfo(id: 'a-spa', language: 'spa', title: 'Spanish'),
        ],
        subtitle: [
          SubtitleTrackInfo(id: 's-zho', language: 'zho', title: 'Chinese'),
        ],
      ));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
  }

  testWidgets('Audio opens the track picker; Down + Select switches the track',
      (tester) async {
    await pumpScreen(tester);
    await emitAudioTracks(tester);
    // The service's default audio is English (first / eng).
    expect(player.setAudioTrackCalls, ['a-eng']);

    await tester.tap(find.text('Audio'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('English · eng'), findsOneWidget);
    expect(find.text('Spanish · spa'), findsOneWidget);
    // The picker owns the remote: the HUD (and its focusable controls) must unmount behind it,
    // exactly like the subtitle picker. On the 1.4.16 TV check the dimmed HUD stayed in the tree.
    expect(find.text('Restart'), findsNothing,
        reason: 'The transport HUD must not render behind the audio picker.');
    expect(find.text('Audio'), findsOneWidget,
        reason: 'Only the picker title "Audio" remains; the HUD pill is unmounted.');

    // The active track holds focus; Down walks to Spanish, Select applies it.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(player.setAudioTrackCalls.last, 'a-spa',
        reason: 'Selecting a track must switch the player audio track.');
    expect(find.text('Spanish · spa'), findsNothing,
        reason: 'Choosing a track closes the picker.');
    expect(find.text('Restart'), findsOneWidget,
        reason: 'The HUD comes back after the picker closes.');
  });

  testWidgets('Back closes the audio picker and returns the remote to the HUD',
      (tester) async {
    await pumpScreen(tester);
    await emitAudioTracks(tester);

    await tester.tap(find.text('Audio'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('English · eng'), findsOneWidget);
    final playsBefore = player.playOrPauseCalls.length;

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('English · eng'), findsNothing,
        reason: 'Back must close the audio picker.');
    expect(find.text('Restart'), findsOneWidget,
        reason: 'The HUD must be visible again so focus has somewhere to land.');
    expect(player.playOrPauseCalls.length, playsBefore,
        reason: 'Closing the picker must not toggle playback.');
    expect(find.byType(PlaybackScreen), findsOneWidget,
        reason: 'Back closes the picker, it does not leave playback.');
  });

  testWidgets('Restart seeks back to 0:00 from the HUD', (tester) async {
    await pumpScreen(tester);
    await tester.runAsync(() async {
      await Future<void>.delayed(Duration.zero);
      player.emitPosition(const Duration(minutes: 12));
      await Future<void>.delayed(Duration.zero);
    });
    await tester.pump();
    player.seekCalls.clear();

    await tester.tap(find.text('Restart'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    expect(player.seekCalls.last, Duration.zero,
        reason: 'Restart must seek the player back to the beginning.');
  });
}
