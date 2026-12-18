import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/search/search_screen.dart';
import 'package:mediarr_client/shared/models/library_search_item.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review round 2 (2026-12-18): the on-screen keyboard held the left 400 px
/// even while results were on screen, so the grids stayed at 3 columns. The
/// Search screen now has Hide keyboard / Show keyboard; hiding gives the
/// results the full width and puts the remote on the first result.
void main() {
  testWidgets('Hide keyboard widens the results and focuses the first one',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = FakeMediarrApiClient()
      ..librarySearchReturn = const [
        LibrarySearchItem(type: 'movie', id: 1, title: 'Alien', year: 1979),
      ];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: MaterialApp(theme: mediarrDarkTheme, home: const SearchScreen()),
      ),
    );
    await tester.pump();

    // Type ALIEN on the in-app keyboard.
    for (final letter in ['A', 'L', 'I', 'E', 'N']) {
      await tester.tap(find.text(letter));
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.text('Hide keyboard'), findsOneWidget);
    expect(find.text('A'), findsOneWidget);
    final widthWithKeyboard = tester.getSize(find.byType(GridView).first).width;

    await tester.tap(find.text('Hide keyboard'));
    await tester.pumpAndSettle();

    // Keyboard gone; results get the full width and the remote lands on the
    // first result.
    expect(find.text('Hide keyboard'), findsNothing);
    expect(find.text('Show keyboard'), findsOneWidget);
    expect(find.text('A'), findsNothing);
    expect(find.text('Movies · 1'), findsOneWidget);
    final widthWithoutKeyboard = tester.getSize(find.byType(GridView).first).width;
    expect(widthWithoutKeyboard, greaterThan(widthWithKeyboard + 200),
        reason: 'The results grid must use the width the keyboard gave up.');
    expect(FocusManager.instance.primaryFocus?.debugLabel, contains('SearchResult'),
        reason: 'Hiding the keyboard must not strand the remote on a removed key.');

    await tester.tap(find.text('Show keyboard'));
    await tester.pumpAndSettle();

    expect(find.text('Hide keyboard'), findsOneWidget);
    expect(find.text('A'), findsOneWidget,
        reason: 'Show keyboard brings the key grid back.');
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'SearchScreen.keyboard',
        reason: 'Show keyboard hands focus to the first key.');
  });
}
