import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/library/adult_library_screen.dart';
import 'package:mediarr_client/shared/models/adult_item.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review round 2 (2026-12-18): the Adult tag strip was the top 10 tags and
/// three slots were state tags rendered again in row 1, so `quality:4k` (4
/// items) and `quality:480p` (2) could never be selected. The live tag order
/// is mirrored below.
AdultItem item(int id, String title) => AdultItem(
      id: id,
      fileName: '$title.mp4',
      path: '/data/Adult/$title.mp4',
      sizeBytes: 1000,
      title: title,
    );

void main() {
  const liveTags = [
    AdultTagCount(tag: 'unwatched', count: 173),
    AdultTagCount(tag: 'quality:1080p', count: 93),
    AdultTagCount(tag: 'quality:720p', count: 54),
    AdultTagCount(tag: 'asian', count: 29),
    AdultTagCount(tag: 'kept', count: 28),
    AdultTagCount(tag: 'watched', count: 28),
    AdultTagCount(tag: 'studio:littleasians', count: 26),
    AdultTagCount(tag: 'year:2026', count: 18),
    AdultTagCount(tag: 'studio:bffs', count: 16),
    AdultTagCount(tag: 'compilation', count: 15),
    AdultTagCount(tag: 'anal', count: 14),
    AdultTagCount(tag: 'year:2022', count: 13),
    AdultTagCount(tag: 'year:2025', count: 12),
    AdultTagCount(tag: 'studio:blacked-raw', count: 8),
    AdultTagCount(tag: 'quality:4k', count: 4),
    AdultTagCount(tag: 'quality:480p', count: 2),
  ];

  testWidgets('quality tags 4k and 480p are reachable, state tags are not duplicated',
      (tester) async {
    tester.view.physicalSize = const Size(3000, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = FakeMediarrApiClient()
      ..adultTagsReturn = liveTags
      ..adultItemsReturn = AdultItemsPage(
        items: [item(1, 'Scene One')],
        page: 1,
        pageSize: 24,
        totalCount: 1,
        needsReview: 0,
      );

    await tester.pumpWidget(MaterialApp(
      home: AdultLibraryScreen(api: api, autofocusFirst: false),
    ));
    await tester.pump();
    await tester.pump();

    // Before: 4k/480p fell off the top-10 cut. Now every quality tag is shown
    // first in the tag row, so they are on screen without scrolling.
    expect(find.text('4k (4)'), findsOneWidget,
        reason: 'quality:4k must be a selectable chip.');
    expect(find.text('480p (2)'), findsOneWidget,
        reason: 'quality:480p must be a selectable chip.');
    expect(find.text('Unwatched (173)'), findsOneWidget,
        reason: 'A state tag lives in row 1 only, not again in the tag row.');

    // The full tag set (63 non-state tags live) is behind More tags.
    expect(find.textContaining('More tags ('), findsOneWidget);

    await tester.tap(find.text('4k (4)'));
    await tester.pump();
    await tester.pump();
    expect(
      api.getAdultItemsCalls.any((call) => call.tags.contains('quality:4k')),
      isTrue,
      reason: 'Selecting the 4k chip must filter the grid.',
    );
  });

  testWidgets('More tags opens the full tag picker', (tester) async {
    tester.view.physicalSize = const Size(3000, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = FakeMediarrApiClient()
      ..adultTagsReturn = liveTags
      ..adultItemsReturn = AdultItemsPage(
        items: [item(1, 'Scene One')],
        page: 1,
        pageSize: 24,
        totalCount: 1,
        needsReview: 0,
      );

    await tester.pumpWidget(MaterialApp(
      home: AdultLibraryScreen(api: api, autofocusFirst: false),
    ));
    await tester.pump();
    await tester.pump();

    await tester.tap(find.textContaining('More tags ('));
    await tester.pumpAndSettle();

    expect(find.text('All tags'), findsOneWidget,
        reason: 'The picker exposes every non-state tag.');

    // Toggle a tag from the picker: the filter is applied immediately.
    await tester.tap(find.text('Asian'));
    await tester.pump();
    await tester.pump();
    expect(
      api.getAdultItemsCalls.any((call) => call.tags.contains('asian')),
      isTrue,
      reason: 'Toggling a tag in the picker filters the library.',
    );
  });
}
