import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/search/search_screen.dart';
import 'package:mediarr_client/shared/models/library_search_item.dart';
import 'package:mediarr_client/shared/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review 2026-12-17: the empty Search screen showed four "· 0" filter
/// chips and offered nothing to reuse — typing a title costs 15-40 D-pad
/// presses. Recents give the common case 1 press; chips wait for a query.
void main() {
  testWidgets('recents are shown and search with one press; zero chips wait',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      'search.recent.v1': <String>['ALIEN'],
    });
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
    await tester.pump();

    // The empty right pane now owns the recents (no duplicate field prompt);
    // no meaningless "All · 0 / Movies · 0 ..." chips.
    expect(find.textContaining('Type to search'), findsNothing);
    expect(find.text('Recent searches'), findsOneWidget);
    expect(find.text('Search your library'), findsNothing,
        reason: 'The recents replace the empty prompt.');
    expect(find.text('ALIEN'), findsOneWidget);
    expect(find.textContaining('All ·'), findsNothing);
    expect(find.textContaining('Movies ·'), findsNothing);

    await tester.tap(find.text('ALIEN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(api.lastLibrarySearchQuery, 'ALIEN');
    expect(find.textContaining('Movies · 1'), findsOneWidget);
  });
}
