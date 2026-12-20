// Owner inbox on the TV (owner console #6, 2026-12-20; review #22): the Downloads & activity screen
// now opens with a NOTIFICATIONS section fed by GET /api/notifications/inbox, with per-item
// Mark read and Mark all read (POST .../inbox/:id/read, .../read-all).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/activity/downloads_activity_screen.dart';
import 'package:mediarr_client/shared/models/inbox.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

InboxPage _page({required bool read}) => InboxPage(
      items: [
        InboxItem(
          id: 11,
          level: 'error',
          title: 'Import failed',
          message: 'Import failed: Deadpool.2.2018.UNRATED.1080p.BluRay.mkv',
          eventType: 'IMPORT_FAILED',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          readAt: read ? DateTime.now().subtract(const Duration(hours: 1)) : null,
        ),
        InboxItem(
          id: 9,
          level: 'error',
          title: 'Import failed',
          message: 'Import failed: Thor.Ragnarok.2017.1080p.BluRay.mkv',
          eventType: 'IMPORT_FAILED',
          createdAt: DateTime.now().subtract(const Duration(days: 2)),
          readAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
      ],
      unreadCount: read ? 0 : 1,
    );

void main() {
  late FakeMediarrApiClient api;

  setUp(() {
    api = FakeMediarrApiClient()..inboxReturn = _page(read: false);
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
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

  testWidgets('shows the notification inbox above downloads with unread state',
      (tester) async {
    await pumpScreen(tester);

    expect(find.text('NOTIFICATIONS'), findsOneWidget);
    expect(find.text('Import failed'), findsNWidgets(2));
    expect(find.textContaining('Deadpool.2.2018.UNRATED'), findsOneWidget);
    expect(find.text('Mark read'), findsOneWidget); // only the unread row
    expect(find.text('Mark all read (1)'), findsOneWidget);
    expect(find.textContaining('1 unread'), findsOneWidget); // header summary
    expect(find.text('Nothing needs attention'), findsNothing);
    expect(api.getInboxCalls, 1);
  });

  testWidgets('Mark read calls the endpoint and reloads', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Mark read'));
    await tester.pumpAndSettle();
    expect(api.markInboxReadCalls, [11]);
    expect(api.getInboxCalls, 2);
  });

  testWidgets('Mark all read calls read-all and reports the count', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Mark all read (1)'));
    await tester.pumpAndSettle();
    expect(api.markAllInboxReadCalls, 1);
    expect(find.text('Marked 1 read'), findsOneWidget);
  });

  testWidgets('a fully read inbox shows no Mark read controls or unread count',
      (tester) async {
    api.inboxReturn = _page(read: true);
    await pumpScreen(tester);

    expect(find.text('Import failed'), findsNWidgets(2));
    expect(find.text('Mark read'), findsNothing);
    expect(find.text('Mark all read (1)'), findsNothing);
    expect(find.textContaining('unread'), findsNothing);
  });

  testWidgets('an empty inbox says nothing needs attention', (tester) async {
    api.inboxReturn = InboxPage.empty;
    await pumpScreen(tester);

    expect(find.text('Nothing needs attention'), findsOneWidget);
    expect(find.text('Mark read'), findsNothing);
    expect(find.text('Mark all read (1)'), findsNothing);
  });
}
