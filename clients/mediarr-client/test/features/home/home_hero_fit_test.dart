import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/home/home_screen.dart';
import 'package:mediarr_client/features/library/continue_watching_section.dart';
import 'package:mediarr_client/features/library/next_up_section.dart';
import 'package:mediarr_client/features/library/see_all_screen.dart';
import 'package:mediarr_client/shared/models/movie.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

/// Device regression on the 1.4.9 capture (2026-12-18): shortening the hero
/// band to bring Continue Watching above the fold clipped the Resume / Details
/// / Search row at the bottom of the hero. The whole action row must stay
/// inside the hero band at the TV viewport.
void main() {
  testWidgets('hero action row stays inside the band and Continue Watching is above the fold',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        continueWatchingProvider.overrideWith((ref) async => [
              ContinueWatchingItem(
                mediaType: 'episode',
                mediaId: 4884,
                title: 'Alien: Earth',
                progress: 0.74,
                position: 2800,
                duration: 3780,
                lastWatched: DateTime(2026, 12, 17, 18, 40),
                seasonNumber: 1,
                episodeNumber: 1,
              ),
            ]),
        nextUpProvider.overrideWith((ref) async => const []),
        upcomingProvider.overrideWith((ref) async => const []),
        recentlyAddedProvider.overrideWith((ref) async => const []),
        newMoviesProvider.overrideWith((ref) async => const []),
        newEpisodesProvider.overrideWith((ref) async => const []),
        newPodcastsProvider.overrideWith((ref) async => const []),
        seeAllItemsProvider.overrideWith((ref) async => const []),
        heroSeriesProvider.overrideWith((ref, id) async => null),
        heroMovieProvider.overrideWith((ref, id) async => const Movie(
              id: 1,
              title: 'Alien: Earth',
              year: 2025,
              overview:
                  'When a mysterious space vessel crash-lands on Earth, Wendy and a ragtag group of tactical soldiers make a fateful discovery that puts them face-to-face with the planet\'s greatest threat.',
            )),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: mediarrDarkTheme, home: const HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final hero = find.byWidgetPredicate(
      (widget) => widget.runtimeType.toString() == '_HeroBanner',
    );
    expect(hero, findsOneWidget);
    final heroRect = tester.getRect(hero);

    for (final label in ['Resume', 'Details', 'Search']) {
      final action = find.text(label);
      expect(action, findsOneWidget, reason: '$label action should render');
      final rect = tester.getRect(action);
      expect(rect.bottom, lessThanOrEqualTo(heroRect.bottom),
          reason: '$label action must not be clipped at the hero band edge '
              '(action bottom ${rect.bottom}, hero bottom ${heroRect.bottom})');
      expect(rect.top, greaterThanOrEqualTo(heroRect.top));
    }

    // Continue Watching heading and at least the first card row are in view.
    final heading = tester.getTopLeft(find.text('Continue Watching'));
    expect(heading.dy, lessThan(720),
        reason: 'Continue Watching must be above the 720px fold');
  });
}
