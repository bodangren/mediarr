// Subtitles settings on the TV (owner console #3, 2026-12-19): wanted-language priority and
// provider status/keys via the write-only GET/PUT /api/settings/subtitles endpoint. Keys are never
// shown after saving.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/settings/subtitle_settings_screen.dart';
import 'package:mediarr_client/shared/models/tv_settings.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

const _providers = [
  SubtitleProviderStatus(
    id: 'opensubtitles',
    name: 'OpenSubtitles',
    available: true,
    configured: true,
    status: 'active',
  ),
  SubtitleProviderStatus(
    id: 'assrt',
    name: 'ASSRT',
    available: true,
    configured: false,
    status: 'disabled',
  ),
  SubtitleProviderStatus(
    id: 'subdl',
    name: 'SubDL',
    available: false,
    configured: false,
    status: 'unavailable',
    unavailableReason: 'No SubDL key',
  ),
  SubtitleProviderStatus(
    id: 'embedded',
    name: 'Embedded',
    available: true,
    configured: true,
    status: 'active',
  ),
];

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient();
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: SubtitleSettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists priority languages and provider statuses without keys', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en', 'zh'],
      providers: _providers,
    );
    await pumpScreen(tester);

    expect(find.text('Subtitles'), findsOneWidget);
    expect(find.textContaining('English → Chinese'), findsOneWidget);
    expect(find.textContaining('2 of 4 providers active'), findsOneWidget);
    expect(find.text('English (en)'), findsOneWidget);
    expect(find.text('Chinese (zh)'), findsOneWidget);
    expect(find.text('OpenSubtitles'), findsOneWidget);
    expect(find.text('Active'), findsNWidgets(2));
    expect(find.text('ASSRT'), findsOneWidget);
    expect(find.text('Disabled — no key configured'), findsOneWidget);
    expect(find.text('SubDL'), findsOneWidget);
    expect(find.textContaining('Unavailable — No SubDL key'), findsOneWidget);
    expect(find.text('Embedded'), findsOneWidget);
    // Set key for the unconfigured API provider; Change key for the configured one.
    expect(find.text('Set key'), findsOneWidget);
    expect(find.text('Change key'), findsOneWidget);
    expect(find.text('Clear key'), findsOneWidget);
    expect(api.getSubtitleSettingsCalls, 1);
  });

  testWidgets('Down on the first language swaps priority and saves the order', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en', 'zh'],
      providers: _providers,
    );
    await pumpScreen(tester);

    // First row is English; its first pill is Down (no Up on the top row).
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.putSubtitleSettingsCalls, [
      {
        'wantedLanguages': ['zh', 'en'],
      }
    ]);
    expect(find.textContaining('Chinese → English'), findsOneWidget);
    final zhY = tester.getTopLeft(find.text('Chinese (zh)')).dy;
    final enY = tester.getTopLeft(find.text('English (en)')).dy;
    expect(zhY, lessThan(enY), reason: 'Chinese must now be the first priority.');
  });

  testWidgets('Remove drops a language from the priority list', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en', 'zh'],
      providers: _providers,
    );
    await pumpScreen(tester);

    // First row: Down is focused; Right reaches Remove.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.putSubtitleSettingsCalls, [
      {
        'wantedLanguages': ['zh'],
      }
    ]);
    expect(find.text('English (en)'), findsNothing);
    expect(find.text('Chinese (zh)'), findsOneWidget);
  });

  testWidgets('Add a language opens the picker and appends the chosen code', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en', 'zh'],
      providers: _providers,
    );
    await pumpScreen(tester);

    await tester.tap(find.text('Add a language'));
    await tester.pumpAndSettle();
    expect(find.text('Add a language'), findsWidgets);
    // First common language not already wanted is Thai (th), autofocused.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.putSubtitleSettingsCalls, [
      {
        'wantedLanguages': ['en', 'zh', 'th'],
      }
    ]);
    expect(find.textContaining('English → Chinese → Thai'), findsOneWidget);
  });

  testWidgets('Set key saves write-only and never shows the key again', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en'],
      providers: _providers,
    );
    await pumpScreen(tester);

    await tester.tap(find.text('Set key'));
    await tester.pumpAndSettle();
    expect(find.text('ASSRT API key'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'assrt-secret-123');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(api.putSubtitleSettingsCalls, [
      {
        'providers': {'assrt': 'assrt-secret-123'},
      }
    ]);
    expect(find.text('ASSRT API key'), findsNothing);
    expect(find.textContaining('assrt-secret-123'), findsNothing,
        reason: 'The key is write-only: the server never echoes it and the TV never shows it.');
    expect(find.text('Disabled — no key configured'), findsNothing,
        reason: 'ASSRT is configured now, so its row reads Active.');
    expect(find.textContaining('Saved the ASSRT key'), findsOneWidget);
  });

  testWidgets('Clear key sends null and disables the provider', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en'],
      providers: _providers,
    );
    await pumpScreen(tester);

    await tester.tap(find.text('Clear key'));
    await tester.pumpAndSettle();

    expect(api.putSubtitleSettingsCalls, [
      {
        'providers': {'opensubtitles': null},
      }
    ]);
    expect(find.text('Disabled — no key configured'), findsWidgets);
    expect(find.textContaining('Removed the OpenSubtitles key'), findsOneWidget);
  });

  testWidgets('a failed load shows the error and Retry reloads', (tester) async {
    api.subtitleSettingsError = Exception('engine busy');
    await pumpScreen(tester);

    expect(find.text('Could not load subtitle settings'), findsOneWidget);
    expect(find.textContaining('engine busy'), findsOneWidget);

    api.subtitleSettingsError = null;
    api.subtitleSettingsReturn = const SubtitleSettings(
      wantedLanguages: ['en'],
      providers: _providers,
    );
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('English (en)'), findsOneWidget);
    expect(api.getSubtitleSettingsCalls, 2);
  });

  testWidgets('empty settings show the empty hints', (tester) async {
    api.subtitleSettingsReturn = const SubtitleSettings();
    await pumpScreen(tester);

    expect(find.text('No wanted languages — add one below.'), findsOneWidget);
    expect(find.text('No subtitle providers are registered.'), findsOneWidget);
    expect(find.textContaining('No wanted languages'), findsWidgets);
  });
}
