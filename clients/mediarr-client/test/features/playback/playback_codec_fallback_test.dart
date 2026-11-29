import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_media_player.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';

/// Client error 2026-11-29 21:22: adult media 20 (AV1 720p) failed six opens with
/// `player error: Could not open codec.` — the TV's mediacodec lacks AV1. The player must fall back
/// to software decoding (dav1d) instead of leaving the item unplayable.
void main() {
  test('a codec-open failure switches to software decoding', () async {
    final player = FakeMediaPlayer();
    final service = PlaybackService(
      MediarrApiClient(),
      player: player,
      subtitleRenderer: FakeSubtitleRenderer(),
      retryDelay: const Duration(milliseconds: 20),
      maxOpenRetries: 1,
    );
    addTearDown(() async {
      await service.stop();
      await player.dispose();
    });

      await service.play(
        streamUrl: 'http://example.com/adult.mkv',
        title: 'AV1 title',
        mediaId: 20,
        mediaType: 'adult',
      );
      expect(player.hardwareDecodingSettings, isEmpty);

      player.emitError('Could not open codec.');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await service.stop();
    expect(player.hardwareDecodingSettings, [false]);
  });

  test('repeated codec errors switch to software decoding only once', () async {
    final player = FakeMediaPlayer();
    final service = PlaybackService(
      MediarrApiClient(),
      player: player,
      subtitleRenderer: FakeSubtitleRenderer(),
      retryDelay: const Duration(milliseconds: 10),
      maxOpenRetries: 2,
    );
    addTearDown(() async {
      await service.stop();
      await player.dispose();
    });

      await service.play(
        streamUrl: 'http://example.com/adult.mkv',
        title: 'AV1 title',
        mediaId: 20,
        mediaType: 'adult',
      );
      player.emitError('Could not open codec.');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      player.emitError('Could not open codec.');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await service.stop();
    expect(player.hardwareDecodingSettings, [false]);
  });
}
