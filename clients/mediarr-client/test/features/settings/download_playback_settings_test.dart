// Downloads & playback defaults on the TV (owner console #3, 2026-12-19): D-pad cycles over the
// TV-safe PATCH /api/settings/client subset (active counts, speed limits, seeding limits, watched
// threshold). Each change sends only the touched field and applies the server's projection back.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/settings/download_playback_settings_screen.dart';
import 'package:mediarr_client/shared/models/tv_settings.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _defaults = TvSettings(
  torrentLimits: TvTorrentLimits(
    maxActiveDownloads: 3,
    maxActiveSeeds: 3,
    globalDownloadLimitKbps: null,
    globalUploadLimitKbps: null,
    seedRatioLimit: 0,
    seedTimeLimitMinutes: 0,
    seedLimitAction: 'pause',
  ),
  streaming: TvStreaming(watchedThreshold: 0.9, discoveryEnabled: true),
);

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient();
    api.clientSettingsReturn = _defaults;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: DownloadPlaybackSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows the current TV-safe settings', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Downloads & playback'), findsOneWidget);
    expect(find.text('DOWNLOADS'), findsOneWidget);
    expect(find.text('PLAYBACK'), findsOneWidget);
    expect(find.text('Max active downloads'), findsOneWidget);
    expect(find.text('Max active seeds'), findsOneWidget);
    expect(find.text('Download speed limit'), findsOneWidget);
    expect(find.text('Upload speed limit'), findsOneWidget);
    expect(find.text('Seed ratio limit'), findsOneWidget);
    expect(find.text('Seed time limit'), findsOneWidget);
    expect(find.text('When a seeding limit is reached'), findsOneWidget);
    expect(find.text('Mark watched at'), findsOneWidget);
    expect(find.text('Unlimited'), findsNWidgets(2));
    expect(find.text('90%'), findsOneWidget);
    expect(api.getClientSettingsCalls, 1);
  });

  testWidgets('Select cycles Max active downloads and patches only that field',
      (tester) async {
    await pumpScreen(tester);

    // First row is focused.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.patchClientSettingsCalls, [
      {
        'torrentLimits': {'maxActiveDownloads': 4},
      }
    ]);
    expect(find.text('4'), findsOneWidget,
        reason: 'The row shows the projection the server returned.');
  });

  testWidgets('Download speed limit cycles from Unlimited through MB/s values',
      (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Download speed limit'));
    await tester.pumpAndSettle();
    expect(api.patchClientSettingsCalls.last, {
      'torrentLimits': {'globalDownloadLimitKbps': 20480},
    });
    expect(find.text('20 MB/s'), findsOneWidget);

    await tester.tap(find.text('Download speed limit'));
    await tester.pumpAndSettle();
    expect(api.patchClientSettingsCalls.last, {
      'torrentLimits': {'globalDownloadLimitKbps': 10240},
    });
    expect(find.text('10 MB/s'), findsOneWidget);
  });

  testWidgets('seeding limit action toggles Pause -> Remove', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('When a seeding limit is reached'));
    await tester.pumpAndSettle();

    expect(api.patchClientSettingsCalls, [
      {
        'torrentLimits': {'seedLimitAction': 'remove'},
      }
    ]);
    expect(find.text('Remove'), findsOneWidget);
  });

  testWidgets('Mark watched at cycles the watched threshold', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Mark watched at'));
    await tester.pumpAndSettle();

    expect(api.patchClientSettingsCalls, [
      {
        'streaming': {'watchedThreshold': 0.95},
      }
    ]);
    expect(find.text('95%'), findsOneWidget);
  });

  testWidgets('a failed save surfaces the error and keeps the old value', (tester) async {
    api.patchClientSettingsError = Exception('engine busy');
    await pumpScreen(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.textContaining('Could not change Max active downloads'), findsOneWidget);
    expect(find.text('4'), findsNothing,
        reason: 'A failed save must not pretend the value changed.');
    expect(find.text('3'), findsNWidgets(2),
        reason: 'Max active downloads and Max active seeds both still read 3.');
  });

  testWidgets('a failed load shows the error and Retry reloads', (tester) async {
    api.clientSettingsError = Exception('engine busy');
    await pumpScreen(tester);

    expect(find.text('Could not load settings'), findsOneWidget);
    expect(find.textContaining('engine busy'), findsOneWidget);

    api.clientSettingsError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Max active downloads'), findsOneWidget);
    expect(api.getClientSettingsCalls, 2);
  });
}
