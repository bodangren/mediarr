// Downloads & activity (API review item #2, 2026-12-19): torrents with progress/pause/resume/remove
// (explicit keep-vs-delete-files confirmation), the activity feed and failed-import retry.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/activity/downloads_activity_screen.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

TorrentItem _torrent({
  String infoHash = 'h1',
  String name = 'Big Buck Bunny 1080p',
  String status = 'downloading',
  double progress = 42,
  int downloadSpeed = 2 * 1024 * 1024,
  int size = 1500000000,
  int? eta = 300,
}) =>
    TorrentItem(
      infoHash: infoHash,
      name: name,
      status: status,
      progress: progress,
      downloadSpeed: downloadSpeed,
      uploadSpeed: 0,
      size: size,
      eta: eta,
    );

ActivityEvent _event({
  int id = 5,
  String eventType = 'IMPORT_FAILED',
  bool success = false,
  String summary = 'Import failed: Big Buck Bunny (2025)',
}) =>
    ActivityEvent(
      id: id,
      eventType: eventType,
      sourceModule: 'import',
      success: success,
      summary: summary,
      occurredAt: DateTime(2026, 12, 19, 15, 30),
    );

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
        child: const MaterialApp(home: DownloadsActivityScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('lists downloads and activity with a summary', (tester) async {
    api.torrentsReturn = [_torrent()];
    api.activityReturn = [
      _event(),
      _event(
        id: 4,
        eventType: 'DOWNLOAD_COMPLETED',
        success: true,
        summary: 'Downloaded Big Buck Bunny (2025)',
      ),
    ];
    await pumpScreen(tester);

    expect(find.text('Downloads & activity'), findsOneWidget);
    expect(find.textContaining('1 download · 1 failed import'), findsOneWidget);
    expect(find.text('Big Buck Bunny 1080p'), findsOneWidget);
    expect(find.textContaining('Downloading · 42%'), findsOneWidget);
    expect(find.textContaining('2.0 MB/s'), findsOneWidget);
    expect(find.textContaining('ETA 5m'), findsOneWidget);
    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Import failed: Big Buck Bunny (2025)'), findsOneWidget);
    expect(find.text('Downloaded Big Buck Bunny (2025)'), findsOneWidget);
    expect(find.text('Retry import'), findsOneWidget,
        reason: 'Only a failed IMPORT_FAILED event can be retried (the server rejects others).');
    expect(api.getActivityCalls.single.pageSize, 25);
  });

  testWidgets('Pause pauses the focused download and reloads', (tester) async {
    api.torrentsReturn = [_torrent()];
    await pumpScreen(tester);

    // The first download's Pause pill is focused on load.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.pauseTorrentCalls, ['h1']);
    expect(find.textContaining('Paused Big Buck Bunny'), findsOneWidget);
    expect(api.getTorrentsCalls, 2, reason: 'The list reloads after the action.');
  });

  testWidgets('a paused download shows Resume and resumes it', (tester) async {
    api.torrentsReturn = [_torrent(status: 'paused', downloadSpeed: 0)];
    await pumpScreen(tester);

    expect(find.text('Resume'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.resumeTorrentCalls, ['h1']);
    expect(find.textContaining('Resumed Big Buck Bunny'), findsOneWidget);
  });

  testWidgets('Remove asks first: Back cancels; Keep files removes without deleting data',
      (tester) async {
    api.torrentsReturn = [_torrent()];
    await pumpScreen(tester);

    // Pause is focused; Right reaches Remove.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(find.text('Remove download?'), findsOneWidget);
    expect(find.textContaining('Keep files removes the download'), findsOneWidget);

    // Back closes the dialog without removing anything.
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Remove download?'), findsNothing);
    expect(api.removeTorrentCalls, isEmpty,
        reason: 'Dismissing the confirmation must not remove the torrent.');

    // Reopen; the safe Cancel option holds focus; Right moves to Keep files.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Remove download?'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.removeTorrentCalls, [(infoHash: 'h1', deleteData: false)],
        reason: 'Keep files must send deleteData=false explicitly.');
    expect(find.textContaining('Removed Big Buck Bunny'), findsOneWidget);
  });

  testWidgets('Remove -> Delete files sends deleteData=true', (tester) async {
    api.torrentsReturn = [_torrent()];
    await pumpScreen(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    // Cancel -> Keep files -> Delete files.
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.removeTorrentCalls, [(infoHash: 'h1', deleteData: true)]);
  });

  testWidgets('a failed import retries from the Retry import pill', (tester) async {
    // No torrents, so the first action on the screen is the failed import's retry.
    api.activityReturn = [
      _event(),
      _event(
        id: 4,
        eventType: 'DOWNLOAD_COMPLETED',
        success: true,
        summary: 'Downloaded Big Buck Bunny (2025)',
      ),
    ];
    await pumpScreen(tester);

    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();

    expect(api.retryImportCalls, [5]);
    expect(find.text('Import retry started'), findsOneWidget);
  });

  testWidgets('empty downloads and activity say so', (tester) async {
    await pumpScreen(tester);

    expect(find.text('No active downloads'), findsOneWidget);
    expect(find.text('No recent activity'), findsOneWidget);
    expect(find.textContaining('0 downloads · 0 failed imports'), findsOneWidget);
  });

  testWidgets('a failed load shows the error and Retry reloads', (tester) async {
    api.getTorrentsError = Exception('engine busy');
    await pumpScreen(tester);

    expect(find.text('Could not load downloads'), findsOneWidget);
    expect(find.textContaining('engine busy'), findsOneWidget);

    api.getTorrentsError = null;
    api.torrentsReturn = [_torrent(name: 'After retry')];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('After retry'), findsOneWidget);
    expect(api.getTorrentsCalls, 2);
  });

  testWidgets('Refresh reloads both lists', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('Refresh'));
    await tester.pumpAndSettle();

    expect(api.getTorrentsCalls, 2);
    expect(api.getActivityCalls.length, 2);
  });
}
