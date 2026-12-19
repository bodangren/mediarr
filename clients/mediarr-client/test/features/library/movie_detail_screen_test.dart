import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/features/library/movie_detail_screen.dart';
import 'package:mediarr_client/shared/models/media_file_variant.dart';
import 'package:mediarr_client/shared/models/movie.dart';
import 'package:mediarr_client/shared/models/subtitle_models.dart';
import 'package:mediarr_client/shared/services/api_client.dart';
import 'package:mediarr_client/shared/widgets/media_detail/action_bar.dart';
import 'package:mediarr_client/shared/widgets/media_detail/file_info_card.dart';
import 'package:mediarr_client/shared/widgets/media_detail/media_hero.dart';
import 'package:mediarr_client/shared/widgets/media_detail/metadata_section.dart';

import '../../support/fakes/fake_api_client.dart';
import '../../support/focus_probe.dart';

/// Widget tests for `MovieDetailScreen` (Phase 3 of
/// `feature_flutter_media_detail_20260508`).
///
/// Per `test-strategy.md` §4 guardrail #1: the screen receives a fully-loaded
/// `Movie` via `Navigator.push` (no go_router `:id` paths). Per §4 guardrail
/// #3: the screen is composed of the **shared** `MediaHero`, `MetadataSection`,
/// `ActionBar`, `FileInfoCard` widgets (Phase 2 Green) — not bespoke header /
/// overview / file-info / action rows.
///
/// Per §5 Phase 3:
///   - Loading/error/success surfaced for the subtitle fetch via the
///     `Completer` trick (this file's `getMovieSubtitlesCompleter`).
///   - Play action asserts `getStreamUrl(7, 'movie')` was called with the
///     loaded `movieId` and `type='movie'`. We intentionally do NOT mount
///     `PlaybackScreen` — its `VideoController` from `media_kit` is not
///     available in the Flutter widget test environment.
///   - Delete is wired through `ActionBar`'s `isDestructive: true` flow
///     (AlertDialog → Confirm/Cancel).
///   - maintenance and destructive actions live behind the Manage sheet
///   - Search Upgrades is wired to the API client and surfaces a `SnackBar`
///     for user feedback.
///
/// These tests are intentionally RED at HEAD: the current `MovieDetailScreen`
/// builds bespoke header / overview / file-info / action rows inline, has no
/// Delete action, exposes only the in-sheet "Search for Upgrade" (not the
/// in-place "Search Upgrades" required by Phase 3), and shows no distinct
/// error UI for subtitle-fetch failures (catches the exception and re-renders
/// the empty-state placeholder). Each failing test below is the proof that
/// the contract is incomplete; Phase 3 implement (Green) is the role that
/// must land the changes that flip them to GREEN.

/// Opens the Manage sheet (owner + Kimi review 2026-11-17: maintenance and
/// destructive actions must not sit in the same row as Play) and taps [label].
Future<void> tapManageAction(WidgetTester tester, String label) async {
  await tester.tap(find.text('Manage'));
  await tester.pumpAndSettle();
  expect(find.text(label), findsOneWidget,
      reason: 'Manage must offer the "$label" action.');
  // The Manage sheet scrolls now that it carries up to six rows; bring the action into view
  // before tapping (owner console #4 added Monitor, Rescan and Fix match).
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  group('MovieDetailScreen', () {
    late FakeMediarrApiClient fakeClient;

    const inception = Movie(
      id: 7,
      title: 'Inception',
      year: 2010,
      overview: 'A thief who steals corporate secrets through dream-sharing.',
      monitored: true,
      hasFile: true,
      quality: 'Bluray-1080p',
      runtime: 148,
      path: '/media/movies/inception.mkv',
      sizeOnDisk: 15 * 1024 * 1024 * 1024,
    );

    const inceptionNoFile = Movie(
      id: 8,
      title: 'Untitled Project',
      year: 2024,
      overview: 'Not yet downloaded.',
      monitored: true,
      hasFile: false,
    );

    setUp(() {
      fakeClient = FakeMediarrApiClient();
      fakeClient.getMovieReturn = inception;
      fakeClient.getMovieSubtitlesReturn = const [];
    });

    Future<void> pumpDetail(
      WidgetTester tester, {
      Movie? movie,
      bool settle = true,
    }) async {
      // MovieDetailScreen renders a 300px poster sidebar + Expanded details
      // column whose Quality Upgrade / Subtitles rows overflow at the default
      // 800×600 surface (and still do after refactor — overflow is fatal in
      // tests). Use a TV-sized surface so the row fits without overflowing.
      // (Same trick as Phase 1 `library_screen_navigation_test.dart`.)
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWith((ref) => fakeClient),
          ],
          child: MaterialApp(
            theme: mediarrDarkTheme,
            home: Scaffold(
              body: MovieDetailScreen(movie: movie ?? inception),
            ),
          ),
        ),
      );
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        // Single frame for async fetches that we deliberately want to hold
        // open (e.g. via [Completer] — the loading-state test).
        await tester.pump();
      }
    }

    testWidgets(
      'shows a loading indicator while the subtitle fetch is pending',
      (tester) async {
        final completer = Completer<List<VariantInventory>>();
        fakeClient.getMovieSubtitlesCompleter = completer;

        // settle:false — pumpDetail uses a single pump so the screen sits
        // in its loading state with the subtitle fetch still pending.
        await pumpDetail(tester, settle: false);
        expect(find.byType(CircularProgressIndicator), findsWidgets,
            reason:
                'MovieDetailScreen must show a loading indicator while a '
                'subtitle fetch is in flight (Completer pending).');

        completer.complete(const []);
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      'shows a distinct error state when the subtitle fetch fails '
      '(not just the empty-state placeholder)',
      (tester) async {
        fakeClient.getMovieSubtitlesError =
            Exception('Subtitle service unavailable');

        await pumpDetail(tester);

        // The screen must surface the failure as a distinguishable UI element,
        // not as the generic "No subtitle data available" placeholder that
        // currently also covers the failure path.
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Text &&
                (w.data?.toLowerCase().contains('error') ?? false),
          ),
          findsOneWidget,
          reason:
              'MovieDetailScreen must surface subtitle-fetch failures with a '
              'distinguishable error UI element, not silently fall through to '
              'the empty-state placeholder.',
        );
      },
    );

    testWidgets(
      'success state composes the shared MediaHero, MetadataSection, '
      'FileInfoCard, and ActionBar widgets',
      (tester) async {
        await pumpDetail(tester);

        expect(find.byType(MediaHero), findsOneWidget,
            reason:
                'MovieDetailScreen must render its header through the shared '
                'MediaHero widget (Phase 2).');
        expect(find.byType(MetadataSection), findsOneWidget,
            reason:
                'MovieDetailScreen must render its overview / metadata '
                'through the shared MetadataSection widget.');
        expect(find.byType(FileInfoCard), findsOneWidget,
            reason:
                'MovieDetailScreen must render its file-info block through '
                'the shared FileInfoCard widget.');
        expect(find.byType(ActionBar), findsOneWidget,
            reason:
                'MovieDetailScreen must render its actions through the shared '
                'ActionBar widget (Phase 2 contract for Play / Search Upgrades '
                '/ Delete).');
      },
    );

    testWidgets(
      'Play action is exposed via the shared ActionBar and requests a stream '
      'URL with the loaded movieId and type=movie',
      (tester) async {
        await pumpDetail(tester);

        // Play must live inside the shared ActionBar (Phase 3 refactor
        // contract — the bespoke header button is being replaced).
        expect(
          find.descendant(
            of: find.byType(ActionBar),
            matching: find.text('Play'),
          ),
          findsOneWidget,
          reason:
              'Play must be exposed through the shared ActionBar widget '
              '(Phase 3 refactor — bespoke ElevatedButton.icon is being '
              'replaced).',
        );

        await tester.tap(find.text('Play'));
        // Assert synchronously, BEFORE any further pump. The tap handler
        // runs synchronously, calls getStreamUrl, and pushes the player
        // route. We MUST NOT pumpAndSettle here: the pushed PlaybackScreen
        // instantiates a media_kit VideoController in initState, which
        // crashes the widget test environment because MediaKit is not
        // initialized outside the production runtime. Asserting on the
        // recorded call before any pump is the correct contract test.
        expect(
          fakeClient.getStreamUrlCalls,
          contains((movieId: 7, type: 'movie')),
          reason:
              'Play must ask the API client for the stream URL with the '
              'loaded movie id (7) and type=movie.',
        );
      },
    );

    testWidgets(
      'Delete action shows an AlertDialog; only fires the API on confirm; '
      'cancelling leaves the API untouched',
      (tester) async {
        await pumpDetail(tester);

        // Delete is the destructive entry inside the Manage sheet.
        expect(find.text('Manage'), findsOneWidget,
            reason: 'Destructive actions live behind Manage, not next to Play.');

        // Manage → Delete movie → AlertDialog appears.
        await tapManageAction(tester, 'Delete movie');
        expect(find.byType(AlertDialog), findsOneWidget,
            reason:
                'Tapping Delete must show a confirmation dialog before any '
                'destructive API call fires.');
        // No API call has fired yet.
        expect(fakeClient.deleteMovieCalls, isEmpty);

        // Tap Cancel → dialog dismissed, no API call.
        final cancelButton = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Cancel'),
        );
        expect(cancelButton, findsOneWidget);
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing,
            reason: 'Cancel must dismiss the dialog without firing the API.');
        expect(fakeClient.deleteMovieCalls, isEmpty,
            reason: 'Cancelling must not delete the movie.');

        // Manage → Delete movie again → Keep files → dialog dismissed, API called with
        // deleteFiles=false (owner console #4: the choice is explicit, safe default Keep files).
        await tapManageAction(tester, 'Delete movie');
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Keep files'), findsOneWidget);
        expect(find.text('Delete files'), findsOneWidget);
        await tester.tap(find.text('Keep files'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing,
            reason:
                'Confirm must dismiss the dialog AND fire the underlying API '
                'call exactly once.');
        expect(fakeClient.deleteMovieCalls, equals(<int>[inception.id]),
            reason:
                'Confirming Delete must call DELETE /api/movies/:id exactly '
                'once for the displayed movie.');
        expect(fakeClient.deleteMovieDeleteFilesCalls, equals(<bool>[false]),
            reason: 'Keep files must send deleteFiles=false explicitly.');
      },
    );

    testWidgets('Delete → Delete files sends deleteFiles=true', (tester) async {
      await pumpDetail(tester);

      await tapManageAction(tester, 'Delete movie');
      expect(find.text('Delete files'), findsOneWidget);
      await tester.tap(find.text('Delete files'));
      await tester.pumpAndSettle();

      expect(fakeClient.deleteMovieCalls, equals(<int>[inception.id]));
      expect(fakeClient.deleteMovieDeleteFilesCalls, equals(<bool>[true]),
          reason: 'Delete files must send deleteFiles=true so the server removes the files too.');
    });

    testWidgets('Manage → Unmonitor movie toggles monitoring', (tester) async {
      await pumpDetail(tester);

      await tapManageAction(tester, 'Unmonitor movie');

      expect(fakeClient.setMovieMonitoredCalls, [(id: 7, monitored: false)]);
      expect(find.textContaining('Unmonitored Inception'), findsOneWidget);
    });

    testWidgets('Manage → Rescan files calls the rescan endpoint and reports', (tester) async {
      fakeClient.rescanMovieResult = const {'filesLinked': 3};
      await pumpDetail(tester);

      await tapManageAction(tester, 'Rescan files');

      expect(fakeClient.rescanMovieCalls, [7]);
      expect(find.textContaining('Rescan finished — 3 file(s) linked'), findsOneWidget);
    });

    testWidgets('Manage → Fix match opens the metadata search prefilled with the title',
        (tester) async {
      await pumpDetail(tester);

      await tapManageAction(tester, 'Fix match');

      expect(find.text('Fix match'), findsOneWidget);
      expect(find.textContaining('Currently matched to: Inception'), findsOneWidget);
      expect(fakeClient.metadataSearchCalls.single.query, 'Inception');
      expect(fakeClient.metadataSearchCalls.single.mediaType, 'MOVIE');
    });

    testWidgets(
      'Search Upgrades action opens the release picker',
      (tester) async {
        await pumpDetail(tester);

        // The in-place "Search Upgrades" action (Phase 3 contract) is a
        // distinct label from the current in-sheet "Search for Upgrade" —
        // the former is asserted here so the test fails RED until Phase 3
        // wires it.
        await tester.tap(find.text('Manage'));
        await tester.pumpAndSettle();
        expect(find.text('Search upgrades'), findsOneWidget,
            reason:
                'MovieDetailScreen must expose an in-place "Search Upgrades" '
                'action (not the existing in-sheet "Search for Upgrade" '
                'launcher).');

        // Tapping the row opens the release picker (API review item #1, 2026-12-19).
        // Before this the results were discarded and only a SnackBar appeared.
        await tester.tap(find.text('Search upgrades'));
        await tester.pumpAndSettle();
        expect(find.text('Releases'), findsOneWidget,
            reason:
                'Search upgrades must open the release picker (the results '
                'used to be thrown away).');
        expect(find.text('No releases found'), findsOneWidget,
            reason: 'The fake returns no releases, so the picker shows its empty state.');
      },
    );

    testWidgets(
      'Play, FileInfoCard, and subtitles appear when hasFile is false but a '
      'non-empty path is present',
      (tester) async {
        const movieWithPath = Movie(
          id: 11,
          title: 'Imported Via Path',
          year: 2024,
          overview: 'No hasFile but has path.',
          monitored: true,
          hasFile: false,
          path: '/media/movies/imported-via-path.mkv',
        );

        await pumpDetail(tester, movie: movieWithPath);

        expect(find.text('Play'), findsOneWidget,
            reason:
                'A movie with a non-empty path must expose Play even when '
                'hasFile is false.');
        expect(find.byType(FileInfoCard), findsOneWidget,
            reason:
                'A movie with a non-empty path must show the FileInfoCard.');
        expect(find.text('Subtitles'), findsOneWidget,
            reason:
                'A movie with a non-empty path must show the subtitles section.');
        expect(fakeClient.getMovieSubtitlesCalls, contains(11),
            reason:
                'A movie with a non-empty path must fetch subtitles.');
      },
    );

    testWidgets(
      'Play, FileInfoCard, and subtitles appear when hasFile is false but '
      'fileVariants are present',
      (tester) async {
        const movieWithVariants = Movie(
          id: 12,
          title: 'Imported Via Variants',
          year: 2024,
          overview: 'No hasFile but has fileVariants.',
          monitored: true,
          hasFile: false,
          fileVariants: [
            MediaFileVariant(
              path: '/media/movies/imported-via-variants.mkv',
              quality: 'Bluray-1080p',
            ),
          ],
        );

        await pumpDetail(tester, movie: movieWithVariants);

        expect(find.text('Play'), findsOneWidget,
            reason:
                'A movie with non-empty fileVariants must expose Play even '
                'when hasFile is false.');
        expect(find.byType(FileInfoCard), findsOneWidget,
            reason:
                'A movie with non-empty fileVariants must show the FileInfoCard.');
        expect(find.text('Subtitles'), findsOneWidget,
            reason:
                'A movie with non-empty fileVariants must show the subtitles section.');
        expect(fakeClient.getMovieSubtitlesCalls, contains(12),
            reason:
                'A movie with non-empty fileVariants must fetch subtitles.');
      },
    );

    testWidgets(
      'movies without a file still compose the shared components but hide '
      'Play and FileInfoCard',
      (tester) async {
        await pumpDetail(tester, movie: inceptionNoFile);

        // The screen must still render its shared scaffolding when the
        // movie has no file on disk — refactor must not regress to a
        // bespoke empty screen for the no-file case.
        expect(find.byType(MediaHero), findsOneWidget,
            reason:
                'Movies without a file must still render the shared '
                'MediaHero (refactor must be uniform).');
        expect(find.byType(MetadataSection), findsOneWidget,
            reason:
                'Movies without a file must still render the shared '
                'MetadataSection.');
        expect(find.byType(ActionBar), findsOneWidget,
            reason:
                'Movies without a file must still render the shared '
                'ActionBar so Search Upgrades stays available (per '
                'test-strategy.md §6 edge case).');

        // No Play button when there is no file (per test-strategy.md §6
        // edge case "Movie with hasFile: false").
        expect(find.text('Play'), findsNothing,
            reason:
                'Movies without a file must not expose a Play action.');
        // FileInfoCard must not be shown for hasFile == false — the
        // file-info block is meaningless without a file (per
        // test-strategy.md §6).
        expect(find.byType(FileInfoCard), findsNothing,
            reason:
                'Movies without a file must hide the FileInfoCard '
                '(Phase 3 contract — the file-info block is meaningless '
                'without a file).');
      },
    );

  testWidgets(
    'collapses an identical track that both variants carry',
    (tester) async {
      // Two variants for the same movie used to print "No subtitle tracks"
      // twice; tracks from every variant must be listed exactly once each.
      VariantInventory variant(int id, List<SubtitleTrack> tracks) => VariantInventory(
            variantId: id,
            path: '/data/Movies/Inception (2010)/Inception (2010).mkv',
            subtitleTracks: tracks,
            missingSubtitles: const [],
          );

      fakeClient.getMovieSubtitlesReturn = [
        variant(1, const [
          SubtitleTrack(
            source: 'eng',
            languageCode: 'eng',
            isForced: false,
            isHi: false,
          ),
        ]),
        variant(2, const [
          SubtitleTrack(
            source: 'zho',
            languageCode: 'zho',
            isForced: false,
            isHi: false,
          ),
        ]),
      ];

      await pumpDetail(tester);

      // Identical tracks across variants collapse to one entry each.
      expect(find.textContaining('No subtitle'), findsNothing);
      expect(find.byIcon(Icons.subtitles), findsNWidgets(2));
    },
  );

  testWidgets(
    'the same subtitle track on two variants is listed once',
    (tester) async {
      // Duplicate releases share the same embedded tracks; the detail screen
      // must not list "English" twice.
      VariantInventory variantWith(int id, List<SubtitleTrack> tracks) => VariantInventory(
            variantId: id,
            path: '/data/Movies/12 Angry Men (1957)/12 Angry Men (1957).mkv',
            subtitleTracks: tracks,
            missingSubtitles: const [],
          );
      const english = SubtitleTrack(
        source: 'eng',
        languageCode: 'eng',
        isForced: false,
        isHi: false,
      );

      fakeClient.getMovieSubtitlesReturn = [
        variantWith(1, const [english]),
        variantWith(2, const [english]),
      ];

      await pumpDetail(tester);

      expect(find.byIcon(Icons.subtitles), findsOneWidget);
    },
  );

    PlaybackManifest manifestWith(PlaybackManifestResume resume) => PlaybackManifest(
          streamUrl: 'http://example.com/stream',
          metadata: const PlaybackManifestMetadata(
            mediaType: 'movie',
            mediaId: 7,
            title: 'Inception',
          ),
          resume: resume,
        );

    testWidgets('shows a resume chip with progress and position', (tester) async {
      fakeClient.getPlaybackManifestReturn = manifestWith(
        PlaybackManifestResume(
          userId: 'lan-default',
          position: 300,
          duration: 900,
          progress: 0.38,
          isWatched: false,
          lastWatched: DateTime.utc(2026, 11, 8),
        ),
      );

      await pumpDetail(tester);

      expect(find.byKey(const Key('movie-watch-chip')), findsOneWidget);
      // The chip and the primary Resume action both communicate progress now.
      expect(find.textContaining('38%'), findsWidgets);
      expect(find.text('Resume · 38%'), findsOneWidget);
      expect(find.text('Start over'), findsOneWidget,
          reason: 'A resumed movie must offer Start over as a separate action.');
      expect(find.textContaining('5:00'), findsOneWidget);
    });

    testWidgets('shows a watched chip for a watched movie', (tester) async {
      fakeClient.getPlaybackManifestReturn = manifestWith(
        PlaybackManifestResume(
          userId: 'lan-default',
          position: 900,
          duration: 900,
          progress: 1,
          isWatched: true,
          lastWatched: DateTime.utc(2026, 11, 8),
        ),
      );

      await pumpDetail(tester);

      expect(find.byKey(const Key('movie-watch-chip')), findsOneWidget);
      expect(find.text('✓ Watched'), findsOneWidget);
    });

    testWidgets('shows no chip when playback state has no progress', (tester) async {
      fakeClient.getPlaybackManifestReturn = null;

      await pumpDetail(tester);

      expect(find.byKey(const Key('movie-watch-chip')), findsNothing);
    });

    testWidgets('Mark Watched calls the API and updates the chip', (tester) async {
      fakeClient.getPlaybackManifestReturn = null;

      await pumpDetail(tester);

      expect(find.byKey(const Key('movie-watch-chip')), findsNothing);
      // Watch state is a maintenance action, so it lives in Manage.
      await tapManageAction(tester, 'Mark watched');

      expect(fakeClient.setWatchedCalls, [(mediaType: 'movie', mediaId: 7, watched: true)]);
      expect(find.byKey(const Key('movie-watch-chip')), findsOneWidget);
      expect(find.text('✓ Watched'), findsOneWidget);
      // Re-opening Manage now offers the inverse action.
      await tester.tap(find.text('Manage'));
      await tester.pumpAndSettle();
      expect(find.text('Mark unwatched'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    });

    testWidgets('an in-progress movie offers Resume and Start over',
        (tester) async {
      fakeClient.getPlaybackManifestReturn = PlaybackManifest(
        streamUrl: '/api/stream/7?type=movie',
        metadata: const PlaybackManifestMetadata(
          mediaType: 'movie',
          mediaId: 7,
          title: 'Inception',
        ),
        resume: PlaybackManifestResume(
          userId: 'lan-default',
          position: 592,
          duration: 8880,
          progress: 0.066,
          isWatched: false,
          lastWatched: DateTime(2026, 11, 10),
        ),
      );

      await pumpDetail(tester);

      expect(find.textContaining('Resume'), findsWidgets);
      expect(find.text('Start over'), findsOneWidget,
          reason: 'A resume CTA must always sit next to Start over.');
    });

    testWidgets(
      'initial focus lands on the primary Play action, not Back (FR-7)',
      (tester) async {
        // Owner report 2026-11-16: "In the individual movie page, initial
        // focus is on back and not on play / continue." The Back control had
        // autofocus:true, so the viewer's first press selected Back and left
        // the screen.
        await pumpDetail(tester);

        final text = focusedText().toLowerCase();
        expect(
          text.contains('back'),
          isFalse,
          reason:
              'Initial focus must not sit on Back — focused control rendered '
              '"${focusedText()}" (node: ${focusLabel()}).',
        );
        expect(
          text.contains('play') || text.contains('resume'),
          isTrue,
          reason:
              'Initial focus must sit on the primary Play/Resume action, but '
              'the focused control rendered "${focusedText()}" '
              '(node: ${focusLabel()}).',
        );
      },
    );
  });
}
