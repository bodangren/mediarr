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

/// UI review round 2 (2026-12-18): the API lists every row with
/// `position > 0`, so 3-second slivers of 43-minute episodes rendered as 0%/1%
/// cards with an empty bar next to real 74% cards. Continue Watching (and the
/// hero that reads the same list) must require both a minimum position and a
/// minimum fraction played.
void main() {
  ContinueWatchingItem item(
    String title, {
    required int position,
    required int duration,
    required double progress,
  }) =>
      ContinueWatchingItem(
        mediaType: 'episode',
        mediaId: title.hashCode,
        title: title,
        position: position,
        duration: duration,
        progress: progress,
        lastWatched: DateTime(2026, 12, 17, 18, 40),
        seasonNumber: 2,
        episodeNumber: 13,
      );

  group('isResumeWorthy', () {
    test('drops the slivers the live API returned on 2026-12-18', () {
      expect(
        isResumeWorthy(item('The Expanse', position: 3, duration: 2576, progress: 0.00116)),
        isFalse,
        reason: 'The Expanse S02E13 was 3 s into a 43-minute episode (0%).',
      );
      expect(
        isResumeWorthy(item('American Dad!', position: 17, duration: 1314, progress: 0.0129)),
        isFalse,
        reason: 'American Dad! S02E04 was 17 s in (1%); below the 30 s floor.',
      );
      expect(
        isResumeWorthy(item('How I Met Your Mother', position: 10, duration: 1291, progress: 0.0077)),
        isFalse,
      );
      expect(
        isResumeWorthy(item('Archer (2009)', position: 11, duration: 1292, progress: 0.0085)),
        isFalse,
      );
    });

    test('drops a long film barely started even when the position is > 30 s', () {
      expect(
        isResumeWorthy(item('Predator: Badlands', position: 31, duration: 6440, progress: 0.0048)),
        isFalse,
        reason: '31 s of a 1h47m film is 0% on the card: still unstarted.',
      );
    });

    test('keeps real progress', () {
      expect(isResumeWorthy(item('Alien: Earth', position: 2841, duration: 3830, progress: 0.7418)), isTrue);
      expect(isResumeWorthy(item('Ted Lasso', position: 31, duration: 219, progress: 0.1415)), isTrue);
      expect(isResumeWorthy(item('Ted Lasso', position: 466, duration: 1904, progress: 0.2447)), isTrue);
      expect(isResumeWorthy(item('Entourage', position: 838, duration: 1748, progress: 0.4794)), isTrue);
    });

    test('a card with exactly 30 s and 1% is kept', () {
      expect(isResumeWorthy(item('Boundary', position: 30, duration: 1000, progress: 0.01)), isTrue);
      expect(isResumeWorthy(item('Boundary', position: 29, duration: 1000, progress: 0.2)), isFalse);
      expect(isResumeWorthy(item('Boundary', position: 300, duration: 1000, progress: 0.009)), isFalse);
    });
  });

  testWidgets('Home row and hero ignore effectively-unstarted entries', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        continueWatchingProvider.overrideWith((ref) async => [
              item('The Expanse', position: 3, duration: 2576, progress: 0.00116),
              item('American Dad!', position: 17, duration: 1314, progress: 0.0129),
              item('Alien: Earth', position: 2841, duration: 3830, progress: 0.7418),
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
              overview: 'A mysterious space vessel crash-lands on Earth.',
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

    // The row keeps only the real 74 % entry.
    expect(find.text('The Expanse'), findsNothing,
        reason: 'A 3-second sliver is not Continue Watching.');
    expect(find.text('American Dad!'), findsNothing,
        reason: 'A 17-second start is below the 30 s floor.');
    expect(find.text('Alien: Earth'), findsWidgets,
        reason: 'The real 74 % item stays in the row and the hero.');

    // The hero is the real in-progress item, not the newest sliver.
    expect(find.text('Resume'), findsOneWidget,
        reason: 'The hero resumes the only genuinely in-progress title.');
    expect(find.text('Continue Watching'), findsOneWidget);
    expect(find.textContaining('0%'), findsNothing,
        reason: 'No 0% card is rendered in the row.');
    expect(find.textContaining('1%'), findsNothing);
  });
}
