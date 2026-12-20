// Music management on the TV (owner console #6, 2026-12-20): Scan library (POST /api/music/scan
// with a summary), Add by URL (POST /api/music/ingest -> receipt outcome) and the ingest receipts
// (GET /api/music/receipts). Track deletion lives in the Music screen's track menu.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/music/music_manage_screen.dart';
import 'package:mediarr_client/shared/models/music.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient()
      ..musicReceiptsReturn = const MusicReceiptsPage(
        receipts: [
          MusicReceipt(
            at: '2026-12-20T07:00:00.000Z',
            videoId: 'abc123',
            status: 'FILED',
          ),
          MusicReceipt(
            at: '2026-12-20T06:00:00.000Z',
            videoId: 'def456',
            status: 'FAILED',
            reason: 'yt-dlp failed',
          ),
        ],
        attempted: 2,
        filed: 1,
        review: 0,
        failed: 1,
        skipped: 0,
      )
      ..musicScanResult = const MusicScanResult(
        scanned: 480,
        artists: 12,
        albums: 30,
        tracks: 470,
        unreadable: 1,
      );
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: MusicManageScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows receipts with the summary and the add/scan actions', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Music management'), findsOneWidget);
    expect(find.textContaining('2 attempted · 1 filed · 0 review · 1 failed'), findsOneWidget);
    expect(find.text('LIBRARY'), findsOneWidget);
    expect(find.text('Scan library'), findsOneWidget);
    expect(find.text('ADD BY URL'), findsOneWidget);
    expect(find.text('Add by URL'), findsOneWidget);
    expect(find.text('RECEIPTS'), findsOneWidget);
    expect(find.text('abc123'), findsOneWidget);
    expect(find.text('FILED'), findsOneWidget);
    expect(find.text('FAILED'), findsOneWidget);
    expect(find.text('yt-dlp failed'), findsOneWidget);
  });

  testWidgets('Scan library calls the scan and reports the summary', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Scan library'));
    await tester.pumpAndSettle();

    expect(api.musicScanCalls, 1);
    expect(
      find.text('Scan finished: 480 files · 12 artists · 30 albums · 470 tracks'),
      findsOneWidget,
    );
    expect(find.textContaining('Last scan: 480 files'), findsOneWidget);
    expect(find.textContaining('1 unreadable'), findsOneWidget);
  });

  testWidgets('Add by URL opens the dialog, ingests and reports the outcome', (tester) async {
    await pumpScreen(tester);

    await tester.ensureVisible(find.text('Add by URL'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add by URL'));
    await tester.pumpAndSettle();
    expect(find.text('Add song from YouTube'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'https://youtu.be/xyz');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ingest'));
    await tester.pumpAndSettle();

    expect(api.musicIngestCalls, ['https://youtu.be/xyz']);
    expect(find.text('Ingested and filed: vid-1'), findsOneWidget);
    expect(find.text('Add song from YouTube'), findsNothing);
  });

  testWidgets('shows an error with Retry and recovers', (tester) async {
    api.musicManageError = Exception('server unreachable');
    await pumpScreen(tester);

    expect(find.text('Could not load music management'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    api.musicManageError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('abc123'), findsOneWidget);
  });
}
