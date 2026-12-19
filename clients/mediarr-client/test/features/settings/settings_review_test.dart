import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/widgets/netflix_scaffold.dart';
import 'package:mediarr_client/features/settings/settings_screen.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review 2026-12-17: Settings had three loose controls, two competing
/// `autofocus: true` rows, and no server reachability. It is now sectioned,
/// has exactly one autofocus (Autoplay), and reports connection status.
void main() {
  testWidgets('one autofocus, sections and a server status line', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => FakeMediarrApiClient())],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final autofocus = tester
        .widgetList<FocusableAction>(find.byType(FocusableAction))
        .where((action) => action.autofocus)
        .toList();
    expect(autofocus, hasLength(1));
    // The single autofocus belongs to the Playback section's Autoplay row.
    expect(find.text('Autoplay next episode'), findsOneWidget);

    expect(find.text('PLAYBACK'), findsOneWidget);
    expect(find.text('MANAGE'), findsOneWidget);
    expect(find.text('Wanted & missing'), findsOneWidget,
        reason: 'Manage opens the owner tools; Wanted & missing is the first one (API review #1).');
    expect(find.text('Downloads & activity'), findsOneWidget,
        reason: 'Downloads & activity is the second owner tool (API review #2).');
    expect(find.text('Subtitles'), findsOneWidget,
        reason: 'Subtitles (languages + providers) is the third owner tool (API review #3).');
    expect(find.text('Downloads & playback'), findsOneWidget,
        reason: 'Downloads & playback defaults is the fourth owner tool (API review #3).');
    expect(find.text('System'), findsOneWidget,
        reason: 'System is the fifth owner tool: storage, health, jobs, backups, logs (API review #5).');
    expect(find.text('CONNECTION & DEVICE'), findsOneWidget);
    expect(find.text('ABOUT'), findsOneWidget);
    expect(find.text('Status'), findsOneWidget);
    expect(find.text('Not connected'), findsWidgets);
    expect(find.text('Open Android home app'), findsOneWidget);
    expect(find.text('Change server'), findsOneWidget);

    // Round 2 (2026-12-18): the autoplay row reads as a toggle (a switch) and
    // the two navigation rows read as actions (a chevron), so the rows are no
    // longer three identical cards.
    expect(find.byKey(const Key('settings-autoplay-switch')), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsNWidgets(7),
        reason: 'The five Manage rows, Change server and Open Android home app each get a chevron.');
  });
}
