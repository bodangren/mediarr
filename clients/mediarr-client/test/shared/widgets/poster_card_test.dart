import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/core/theme/mediarr_theme.dart';
import 'package:mediarr_client/shared/models/subtitle_availability.dart';
import 'package:mediarr_client/shared/widgets/poster_card.dart';
import 'package:mediarr_client/shared/widgets/subtitle_badge.dart';

void main() {
  Widget buildTestApp({required Widget child}) {
    return MaterialApp(theme: mediarrDarkTheme, home: Scaffold(body: child));
  }

  group('PosterCard', () {
    testWidgets('renders title', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'Inception'),
      ));

      expect(find.text('Inception'), findsWidgets); // title + placeholder
    });

    testWidgets('renders year when provided', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'Inception', year: 2010),
      ));

      expect(find.text('2010'), findsOneWidget);
    });

    testWidgets('renders quality badge when provided', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'Inception', quality: '1080p'),
      ));

      expect(find.text('1080p'), findsOneWidget);
    });

    testWidgets('renders placeholder when no poster URL', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'No Poster Movie'),
      ));

      // The placeholder now shows a monogram instead of a film icon, so a
      // posterless grid reads as designed rather than as failed loads.
      expect(find.text('N'), findsOneWidget);
      expect(find.byIcon(Icons.movie), findsNothing);
    });

    testWidgets('placeholder monogram skips a leading article', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'The Boys'),
      ));

      expect(find.text('B'), findsOneWidget);
      expect(find.text('T'), findsNothing);
    });

    testWidgets('placeholder monogram is deterministic for a title',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const Row(
          children: [
            SizedBox(
              width: 160,
              height: 240,
              child: PosterCard(title: 'Alien'),
            ),
            SizedBox(
              width: 160,
              height: 240,
              child: PosterCard(title: 'Alien'),
            ),
          ],
        ),
      ));

      expect(find.text('A'), findsNWidgets(2));
    });

    testWidgets('triggers onPressed', (tester) async {
      var pressed = false;
      await tester.pumpWidget(buildTestApp(
        child: PosterCard(
          title: 'Clickable',
          onPressed: () => pressed = true,
        ),
      ));

      await tester.tap(find.text('Clickable').first);
      expect(pressed, true);
    });

    // The old "shows green dot for downloaded" test only asserted that the card
    // rendered at all, so it kept passing after the dot was removed. The state
    // language is now covered by the 'status language' group below.

    testWidgets(
      'tile artwork fills the portrait frame with a crop (FR-1)',
      (tester) async {
        // Owner report 2026-11-16, corrected 2026-11-17: the frames are portrait
        // and the artwork must be a PORTRAIT poster. A landscape logo was being
        // stored in the poster column, so the fix belongs in the data (TVDB
        // /posters/ instead of /graphical/), not in the tile: the tile crops a
        // real poster to fill the 2:3 frame. Letterboxing landscape art inside
        // the tile was the wrong direction and is explicitly not what we want.
        await tester.pumpWidget(
          buildTestApp(
            child: const SizedBox(
              width: 165,
              height: 285,
              child: PosterCard(
                title: 'How I Met Your Mother',
                hasFile: true,
                posterUrl: '/api/images/poster-1.jpg',
              ),
            ),
          ),
        );

        final artwork = tester
            .widgetList<CachedNetworkImage>(find.byType(CachedNetworkImage))
            .toList();
        expect(artwork, hasLength(1),
            reason: 'One poster layer, not a blurred banner stack.');
        expect(artwork.single.fit, BoxFit.cover,
            reason: 'A portrait poster must fill the portrait tile.');
      },
    );
  });

  // Kimi K3.1's review (2026-11-17) called the grid cards "three status signals
  // with no legend": a coloured dot, a subtitle badge and a watched count. The
  // dot is gone; only the one state a viewer must act on is spelled out.
  group('status language', () {
    testWidgets('a downloaded title shows no state dot', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'Inception', hasFile: true, monitored: true),
      ));

      // No 8x8 circular state indicator anywhere on the card.
      final circles = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) {
            final decoration = c.decoration;
            return decoration is BoxDecoration &&
                decoration.shape == BoxShape.circle &&
                decoration.color == MediarrColors.statusSuccess;
          })
          .toList();
      expect(circles, isEmpty,
          reason: 'A green dot on every downloaded poster is noise; the poster '
              'itself is the evidence that the file exists.');
      expect(find.text('Missing'), findsNothing);
    });

    testWidgets('a monitored title with no file says Missing in words',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'Missing Film', hasFile: false, monitored: true),
      ));

      expect(find.text('Missing'), findsOneWidget,
          reason: 'The one state that needs attention must be readable at 10 feet, '
              'not a colour code.');
    });

    testWidgets('an unmonitored title with no file says nothing', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'Unmonitored', hasFile: false, monitored: false),
      ));

      expect(find.text('Missing'), findsNothing,
          reason: 'An unmonitored title is not a problem to flag.');
    });
  });

  // UI review round 2 (2026-12-18): the subtitle pill and the watched tick sat
  // on the artwork and covered poster titles ("中文" over 50 First Dates, "EN"
  // over Rock & Roll Hall of Fame, "无字幕" over Adele and Everything After).
  // They now live in the footer, and the series count says what it means.
  group('footer status line', () {
    testWidgets('subtitle badge sits below the art, not on it', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const SizedBox(
          width: 165,
          height: 285,
          child: PosterCard(
            title: '50 First Dates',
            posterUrl: '/api/images/poster-50.jpg',
            hasFile: true,
            monitored: true,
            subtitleAvailability: SubtitleAvailability(zh: true),
          ),
        ),
      ));

      final art = tester.getRect(find.byType(CachedNetworkImage));
      final badge = tester.getRect(find.byType(SubtitleBadge));
      expect(badge.top, greaterThanOrEqualTo(art.bottom),
          reason: 'The subtitle pill belongs under the artwork, not over it.');
      expect(find.text('中文'), findsOneWidget);
    });

    testWidgets('a watched movie says Watched in the footer', (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const SizedBox(
          width: 165,
          height: 285,
          child: PosterCard(
            title: '12 Angry Men',
            posterUrl: '/api/images/poster-12.jpg',
            hasFile: true,
            watched: true,
          ),
        ),
      ));

      expect(find.text('Watched'), findsOneWidget);
      expect(find.text('✓'), findsNothing,
          reason: 'The bare tick over the artwork is gone.');
    });

    testWidgets('a series shows the watched episode count as words',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const SizedBox(
          width: 165,
          height: 285,
          child: PosterCard(
            title: 'American Dad!',
            posterUrl: '/api/images/poster-ad.jpg',
            hasFile: true,
            watchedCount: 10,
          ),
        ),
      ));

      expect(find.text('10 watched'), findsOneWidget,
          reason: 'A series count is "10 watched", not a bare green "✓ 10" '
              'that means something different on a movie poster.');
      expect(find.text('✓ 10'), findsNothing);
    });

    testWidgets('a card can carry both subtitle and watched markers',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const SizedBox(
          width: 165,
          height: 285,
          child: PosterCard(
            title: '50 First Dates',
            posterUrl: '/api/images/poster-50.jpg',
            hasFile: true,
            subtitleAvailability: SubtitleAvailability(zh: true),
            watched: true,
          ),
        ),
      ));

      expect(find.byType(SubtitleBadge), findsOneWidget);
      expect(find.text('Watched'), findsOneWidget);
    });
  });

  group('title legibility', () {
    testWidgets('a long title gets two lines instead of an early ellipsis',
        (tester) async {
      await tester.pumpWidget(buildTestApp(
        child: const PosterCard(title: 'A Knight of the Seven Kingdoms'),
      ));

      final title = tester.widget<Text>(
        find.text('A Knight of the Seven Kingdoms').first,
      );
      expect(title.maxLines, 2,
          reason: 'One line ellipsized real titles at the TV viewport '
              '("A Knight of th…"), making shows indistinguishable.');
    });
  });
}
