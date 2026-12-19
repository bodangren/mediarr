// YouTube management on the TV (owner console #6, 2026-12-20): failed/pending queue rows with
// Retry / Download now, subscriptions with Poll now / Remove / Add-by-URL, and per-video
// Mark watched/unwatched + Delete file (confirmed). All backed by the existing /api/youtube routes
// plus the new POST /api/youtube/videos/:id/watched.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/library/youtube_manage_screen.dart';
import 'package:mediarr_client/shared/models/youtube_video.dart';

import '../../support/fakes/fake_api_client.dart';

const _failed = [
  YoutubeQueueVideo(
    id: 7,
    title: 'Broken download',
    status: 'FAILED',
    channel: 'Chan',
    attempts: 3,
    error: 'Read timed out',
  ),
];
const _pending = [
  YoutubeQueueVideo(id: 8, title: 'Waiting download', status: 'PENDING', channel: 'Chan'),
];
const _sources = [
  YoutubeSubscription(
    id: 1,
    kind: 'CHANNEL',
    url: 'https://youtube.com/@chan',
    title: 'My Channel',
  ),
  YoutubeSubscription(
    id: 2,
    kind: 'PLAYLIST',
    url: 'https://youtube.com/playlist?list=PL1',
  ),
];
const _videos = [
  YoutubeVideo(
    id: 11,
    videoId: 'v11',
    title: 'A downloaded video',
    streamUrl: '/api/youtube/videos/11/stream',
    thumbUrl: '/api/youtube/videos/11/thumbnail',
    channel: 'Chan',
  ),
];

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient()
      ..youtubeFailedReturn = _failed
      ..youtubePendingReturn = _pending
      ..youtubeSubscriptionsReturn = _sources
      ..youtubeVideosReturn = _videos
      ..youtubeQueueReturn = const YoutubeQueueSummary(
        available: 300,
        pending: 1,
        downloading: 0,
        failed: 1,
        retrying: 0,
        exhausted: 0,
        quarantined: 0,
        total: 302,
      );
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: YoutubeManageScreen(api: api)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('shows failed/pending downloads, sources and downloaded videos', (tester) async {
    await pumpScreen(tester);

    expect(find.text('YouTube management'), findsOneWidget);
    expect(find.text('QUEUE'), findsOneWidget);
    expect(find.textContaining('2 sources · 1 failed · 1 queued'), findsOneWidget);
    expect(find.text('Broken download'), findsOneWidget);
    expect(find.textContaining('failed ×3'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Waiting download'), findsOneWidget);
    expect(find.text('Download now'), findsOneWidget);
    expect(find.text('SOURCES'), findsOneWidget);
    expect(find.text('My Channel'), findsOneWidget);
    expect(find.text('Poll now'), findsNWidgets(2));
    expect(find.text('Add subscription'), findsOneWidget);
    expect(find.text('VIDEOS'), findsOneWidget);
    expect(find.text('A downloaded video'), findsOneWidget);
  });

  testWidgets('Retry queues a failed download and Download now starts a pending one',
      (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(api.youtubeRetryCalls, [7]);
    expect(find.text('Retry queued: Broken download'), findsOneWidget);

    await scrollTo(tester, find.text('Download now'));
    await tester.tap(find.text('Download now'));
    await tester.pumpAndSettle();
    expect(api.youtubeDownloadCalls, [8]);
    expect(find.text('Download finished: Waiting download'), findsOneWidget);
  });

  testWidgets('polls a source and removes it only after the confirmation', (tester) async {
    await pumpScreen(tester);

    await scrollTo(tester, find.text('Poll now').first);
    await tester.tap(find.text('Poll now').first);
    await tester.pumpAndSettle();
    expect(api.youtubePollCalls, [1]);
    expect(find.text('Polled: My Channel'), findsOneWidget);

    await scrollTo(tester, find.text('Remove').first);
    await tester.tap(find.text('Remove').first);
    await tester.pumpAndSettle();
    expect(find.text('Remove My Channel?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.youtubeRemoveCalls, isEmpty);

    await scrollTo(tester, find.text('Remove').first);
    await tester.tap(find.text('Remove').first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Remove'),
    ));
    await tester.pumpAndSettle();
    expect(api.youtubeRemoveCalls, [1]);
    expect(find.text('Removed: My Channel'), findsOneWidget);
  });

  testWidgets('adds a subscription through the URL dialog', (tester) async {
    await pumpScreen(tester);

    await scrollTo(tester, find.text('Add subscription'));
    await tester.tap(find.text('Add subscription'));
    await tester.pumpAndSettle();
    expect(find.text('Add YouTube subscription'), findsOneWidget);

    await tester.enterText(
      find.byType(TextField),
      'https://www.youtube.com/@newchannel',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(api.youtubeAddCalls, ['https://www.youtube.com/@newchannel']);
    expect(find.text('Subscription added'), findsOneWidget);
    expect(find.text('Add YouTube subscription'), findsNothing);
  });

  testWidgets('video menu marks watched and deletes the file only after confirming',
      (tester) async {
    await pumpScreen(tester);

    await scrollTo(tester, find.text('A downloaded video'));
    await tester.tap(find.text('A downloaded video'));
    await tester.pumpAndSettle();
    expect(find.text('Mark watched'), findsOneWidget);
    expect(find.text('Delete file'), findsOneWidget);
    await tester.tap(find.text('Mark watched'));
    await tester.pumpAndSettle();
    expect(api.youtubeWatchedCalls, [(id: 11, watched: true)]);
    expect(find.text('Marked watched: A downloaded video'), findsOneWidget);

    await scrollTo(tester, find.text('A downloaded video'));
    await tester.tap(find.text('A downloaded video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    expect(find.text('Delete the downloaded file?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(api.youtubeDeleteFileCalls, isEmpty);

    await scrollTo(tester, find.text('A downloaded video'));
    await tester.tap(find.text('A downloaded video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete file'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text('Delete file'),
    ));
    await tester.pumpAndSettle();
    expect(api.youtubeDeleteFileCalls, [11]);
    expect(find.text('Deleted file: A downloaded video'), findsOneWidget);
  });

  testWidgets('shows an error with Retry and recovers', (tester) async {
    api.youtubeManageError = Exception('server unreachable');
    await pumpScreen(tester);

    expect(find.text('Could not load YouTube management'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    api.youtubeManageError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('My Channel'), findsOneWidget);
    expect(find.text('Broken download'), findsOneWidget);
  });
}
