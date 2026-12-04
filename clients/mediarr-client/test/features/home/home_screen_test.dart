import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/home/home_screen.dart';
import 'package:mediarr_client/features/library/continue_watching_section.dart';
import 'package:mediarr_client/shared/models/library_item.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

/// Widget tests for the Netflix-style HomeScreen (FR-11).
///
/// Layout: hero banner (real media item) + horizontal rows (Continue Watching,
/// Recently Added, New in Movies / Episodes / Podcasts). Recently Added fetches real media via
/// `/api/media/library?sortBy=added&sortDir=desc`, NOT the activity log.
void main() {
  group('HomeScreen', () {
    ProviderContainer createContainer({
      List<Override> overrides = const [],
    }) {
      return ProviderContainer(
        overrides: [
          continueWatchingProvider.overrideWith((ref) async => const []),
          // Override upcomingProvider for any leftover callers.
          upcomingProvider.overrideWith((ref) async => const []),
          recentlyAddedProvider.overrideWith((ref) async => const <LibraryItem>[]),
          newMoviesProvider.overrideWith((ref) async => const []),
          newEpisodesProvider.overrideWith((ref) async => const []),
          newPodcastsProvider.overrideWith((ref) async => const []),
          ...overrides,
        ],
      );
    }

    void setLargeViewport(WidgetTester tester) {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
    }

    testWidgets('renders all horizontal row headers (Netflix layout)',
        (tester) async {
      final container = createContainer();
      addTearDown(container.dispose);
      setLargeViewport(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Continue Watching'), findsNothing,
          reason:
              'Empty Continue Watching row is hidden (it returns SizedBox.shrink).');
      expect(find.text('Recently Added'), findsOneWidget);
      expect(find.text('New in Movies'), findsOneWidget);
      expect(find.text('New in Episodes'), findsOneWidget);
      expect(find.text('New in Podcasts'), findsOneWidget);
    });

    testWidgets('New in Episodes cards name the series and episode number',
        (tester) async {
      final container = createContainer(
        overrides: [
          newEpisodesProvider.overrideWith((ref) async => const [
                LibraryItem(
                  id: 5032,
                  title: 'Fortress of Solitude',
                  type: 'episode',
                  seriesTitle: 'Shrinking',
                  seasonNumber: 1,
                  episodeNumber: 2,
                ),
              ]),
        ],
      );
      addTearDown(container.dispose);
      setLargeViewport(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(find.text('New in Episodes'), findsOneWidget);
      expect(find.text('Fortress of Solitude'), findsOneWidget);
      expect(find.text('Shrinking · S01E02'), findsOneWidget);
    });

    testWidgets('renders continue watching items when present', (tester) async {
      final container = createContainer(
        overrides: [
          continueWatchingProvider.overrideWith(
            (ref) async => [
              ContinueWatchingItem(
                mediaId: 1,
                mediaType: 'movie',
                title: 'Test Movie',
                progress: 0.5,
                position: 1800,
                duration: 3600,
                lastWatched: DateTime.now(),
              ),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      setLargeViewport(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Test Movie'), findsWidgets);
      // FR-3: the card shows the percent at the progress bar and, under the
      // title, the episode that will continue. Time remaining was removed on
      // 2026-11-17 (owner: "Should be short S##E## format. Don't need time
      // remaining there.").
      expect(find.text('50%'), findsOneWidget);
      // This fixture is a movie, so there is no episode code: a movie keeps just
      // its resume position and never shows time remaining.
      expect(find.text('Resume at 30:00'), findsOneWidget);
      expect(find.textContaining('m left'), findsNothing);
      expect(find.text('Continue Watching'), findsOneWidget);
    });

    testWidgets(
      'hero shows the continue-watching item title + synopsis NOT the '
      'generic "Welcome to Mediarr" fallback',
      (tester) async {
        final container = createContainer(
          overrides: [
            continueWatchingProvider.overrideWith(
              (ref) async => [
                ContinueWatchingItem(
                  mediaId: 7,
                  mediaType: 'movie',
                  title: 'Hero Movie',
                  progress: 0.2,
                  position: 600,
                  duration: 3000,
                  lastWatched: DateTime.now(),
                  backdropUrl: 'https://example.com/hero.jpg',
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);
        setLargeViewport(tester);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: mediarrDarkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Hero Movie'), findsWidgets,
            reason:
                'Hero must surface the continue-watching item title instead '
                'of the generic "Welcome to Mediarr" fallback when one '
                'exists.');
        expect(find.text('Welcome to Mediarr'), findsNothing);
      },
    );

    testWidgets(
      'Recently Added row uses real media items (posters + titles), NOT '
      'the activity log labels',
      (tester) async {
        final container = createContainer(
          overrides: [
            recentlyAddedProvider.overrideWith(
              (ref) async => [
                LibraryItem(
                  id: 1,
                  title: 'The Matrix',
                  type: 'movie',
                  year: 1999,
                  posterUrl: 'https://image.tmdb.org/t/p/w500/poster.jpg',
                  added: DateTime.parse('2026-09-21T22:18:24Z'),
                ),
                LibraryItem(
                  id: 2,
                  title: 'Rick and Morty',
                  type: 'series',
                  year: 2025,
                  posterUrl: 'https://image.tmdb.org/t/p/w500/poster2.jpg',
                  added: DateTime.parse('2026-09-22T12:29:55Z'),
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);
        setLargeViewport(tester);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: mediarrDarkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('The Matrix'), findsWidgets,
            reason:
                'Recently Added must render real media items (movie titles) '
                'instead of activity-log labels like "Newest"/"Older".');
        expect(find.text('Rick and Morty'), findsWidgets);
        expect(find.text('Newest'), findsNothing,
            reason: 'The activity-log "Newest" label must not appear.');
        expect(find.text('Older'), findsNothing,
            reason: 'The activity-log "Older" label must not appear.');
      },
    );

    testWidgets(
      'a recently-added series hero offers View series instead of a dead Play',
      (tester) async {
        final container = createContainer(
          overrides: [
            recentlyAddedProvider.overrideWith(
              (ref) async => const [
                LibraryItem(
                  id: 7,
                  title: 'Recently Added Series',
                  type: 'series',
                  year: 2025,
                  overview: 'A series hero overview.',
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);
        setLargeViewport(tester);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: mediarrDarkTheme,
              home: const HomeScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Recently Added Series'), findsWidgets);
        expect(find.text('View series'), findsOneWidget,
            reason: 'A series has no single stream; its primary action opens the '
                'series detail screen rather than pretending to play.');
        expect(find.text('Play'), findsNothing);
      },
    );

    testWidgets(
      'hero falls back to first recently-added media item when no continue-watching entry',
      (tester) async {
        final container = createContainer(
          overrides: [
            recentlyAddedProvider.overrideWith(
              (ref) async => const [
                LibraryItem(
                  id: 1,
                  title: 'Recently Added Movie',
                  type: 'movie',
                  year: 2024,
                  overview: 'A test overview that the hero must show.',
                  posterUrl: 'https://example.com/poster.jpg',
                ),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);
        setLargeViewport(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
        await tester.pumpAndSettle();

        expect(find.text('Recently Added Movie'), findsWidgets,
            reason: 'Hero must surface the first recently-added media item '
                'when no continue-watching item is available.');
        expect(find.text('A test overview that the hero must show.'),
            findsOneWidget,
            reason: 'Hero must render the media item synopsis.');
        expect(find.text('Welcome to Mediarr'), findsNothing);
      },
    );

    testWidgets('shows fallback copy in Recently Added when empty',
        (tester) async {
      final container = createContainer();
      addTearDown(container.dispose);
      setLargeViewport(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No recent media'), findsOneWidget);
    });

    testWidgets('hides Continue Watching when empty and not loading',
        (tester) async {
      final container = createContainer();
      addTearDown(container.dispose);
      setLargeViewport(tester);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: const HomeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Continue Watching'), findsNothing);
    });
  });
}
