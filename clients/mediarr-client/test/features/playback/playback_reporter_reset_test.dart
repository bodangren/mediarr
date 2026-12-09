import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/playback/playback_screen.dart';
import 'package:mediarr_client/features/playback/playback_service.dart';
import 'package:mediarr_client/features/playback/subtitle_renderer.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/fakes/fake_media_player.dart';

/// Regression for the 2026-12-09 episode-progress loss.
///
/// `PlaybackService` is one app-wide provider and every playback screen installs its progress
/// reporter on it. The screen used to assign only when it had an override, so the YouTube reporter
/// installed by a previous `openYoutubePlayback` screen survived into the next episode playback and
/// posted the episode id to `/api/youtube/videos/<id>/progress` (404) — `PlaybackProgress` never
/// advanced. A screen without an override must clear the stale reporter.
void main() {
  testWidgets('a screen without a reporter clears the previous screen\'s reporter', (tester) async {
    final apiClient = FakeMediarrApiClient();
    final player = FakeMediaPlayer();
    final service = PlaybackService(
      apiClient,
      player: player,
      subtitleRenderer: FakeSubtitleRenderer(),
    );
    Future<void> staleReporter({
      required int mediaId,
      required String type,
      required int positionSeconds,
      required int durationSeconds,
    }) async {}
    service.progressReporter = staleReporter;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) => apiClient),
          playbackServiceProvider.overrideWith((ref) => service),
        ],
        child: const MaterialApp(
          home: PlaybackScreen(
            streamUrl: 'http://example.com/episode.mp4',
            title: 'S01E03',
            mediaId: 1555,
            mediaType: 'episode',
          ),
        ),
      ),
    );
    await tester.pump();

    expect(service.progressReporterForTesting, isNull);
  });
}
