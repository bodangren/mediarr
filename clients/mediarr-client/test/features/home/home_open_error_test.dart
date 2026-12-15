import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/home/home_screen.dart';
import 'package:mediarr_client/features/library/continue_watching_section.dart';
import 'package:mediarr_client/features/library/next_up_section.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

/// Triage 2026-12-15: a Dio connection timeout escaped `_openSeriesById` from a Home "Next up"
/// card and was logged by the TV as severity `uncaught` (route `/playback`). A failed open must be
/// handled, never throw, and the next tap must retry.
void main() {
  testWidgets('a failed Next up open is handled and retries instead of throwing uncaught',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = FakeMediarrApiClient()
      ..nextUpItems = [
        const NextUpItem(
          seriesId: 24,
          title: 'Firefly',
          watchedCount: 1,
          totalCount: 10,
          nextEpisodeId: 2401,
          nextSeasonNumber: 1,
          nextEpisodeNumber: 2,
          nextEpisodeTitle: 'The Train Job',
          lastWatchedAt: 1795300000000,
        ),
      ]
      ..getSeriesByIdError = DioException(
        requestOptions: RequestOptions(path: '/api/series/24'),
        type: DioExceptionType.connectionTimeout,
        message: 'The request connection took longer than 5 s',
      );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiClientProvider.overrideWith((ref) => api),
          continueWatchingProvider.overrideWith((ref) async => <ContinueWatchingItem>[]),
          nextUpProvider.overrideWith((ref) async => api.nextUpItems),
          recentlyAddedProvider.overrideWith((ref) async => const []),
          newMoviesProvider.overrideWith((ref) async => const []),
          newEpisodesProvider.overrideWith((ref) async => const []),
          newPodcastsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(theme: mediarrDarkTheme, home: const HomeScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();

    await tester.tap(find.text('Firefly'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(tester.takeException(), isNull,
        reason: 'a connection timeout must be handled, not escape as an uncaught exception');
    expect(api.getSeriesByIdCalls, [24]);
    // Still on Home (no detail screen pushed), and a second tap retries the fetch.
    expect(find.text('Next up'), findsOneWidget);
    await tester.tap(find.text('Firefly'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(api.getSeriesByIdCalls, [24, 24]);
  });
}
