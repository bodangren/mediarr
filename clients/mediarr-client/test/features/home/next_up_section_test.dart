import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/library/next_up_section.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

/// Owner request 2026-11-22: partially watched series with the next episode up, newest first, on the
/// TV Home page. Selecting a card opens the series.
void main() {
  NextUpItem item(int id, String title, {int season = 3, int episode = 18}) => NextUpItem(
        seriesId: id,
        title: title,
        watchedCount: 61,
        totalCount: 208,
        nextEpisodeId: id * 100,
        nextSeasonNumber: season,
        nextEpisodeNumber: episode,
        nextEpisodeTitle: 'Rebound Bro',
        lastWatchedAt: 1795300000000,
      );

  testWidgets('renders one card per series with the episode label and opens it on Select', (tester) async {
    final opened = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: NextUpSection(
          isLoading: false,
          items: [item(1, 'Firefly', season: 1, episode: 4), item(2, 'How I Met Your Mother')],
          onOpenSeries: (next) => opened.add(next.seriesId),
        ),
      ),
    ));
    await tester.pump();

    expect(find.text('Next up'), findsOneWidget);
    expect(find.text('Firefly'), findsOneWidget);
    expect(find.text('S01E04'), findsOneWidget);
    expect(find.text('S03E18'), findsOneWidget);
    expect(find.text('61/208 watched'), findsNWidgets(2));

    // Select the first card.
    await tester.tap(find.text('Firefly'));
    await tester.pump();
    expect(opened, [1]);
  });

  testWidgets('is absent when nothing is in progress', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(
        body: NextUpSection(isLoading: false, items: [], onOpenSeries: _noop),
      ),
    ));
    expect(find.text('Next up'), findsNothing);
  });
}

void _noop(NextUpItem _) {}
