import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/music/music_library_screen.dart';
import 'package:mediarr_client/shared/models/music.dart';
import 'package:mediarr_client/shared/services/api_client.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review round 2 (2026-12-18): album tiles had a transparent caption that
/// turned purple under the focus glow, showed no artist (three identical
/// "Unknown Album" tiles), and fell back to a grey disc. The Music header kept
/// "21 artists" on every tab, and the Songs tab showed only 200 of 464 with no
/// way to reach the rest.
void main() {
  const artists = [
    MusicArtist(id: 106, name: 'Iron Maiden', albumCount: 2, trackCount: 5),
    MusicArtist(id: 107, name: 'Megadeth', albumCount: 5, trackCount: 36),
    MusicArtist(id: 108, name: 'Metallica', albumCount: 5, trackCount: 38),
  ];

  const albums = [
    MusicAlbum(id: 135, artistId: 106, title: 'Unknown Album', trackCount: 3),
    MusicAlbum(id: 136, artistId: 107, title: 'Unknown Album', trackCount: 3),
    MusicAlbum(id: 137, artistId: 108, title: 'Unknown Album', trackCount: 3),
  ];

  const tracks = [
    MusicTrack(id: 11, title: 'Hells Bells', albumId: 7, artistId: 106, trackNumber: 1, isPlayed: true),
    MusicTrack(id: 12, title: 'Thunderstruck', albumId: 8, artistId: 106, trackNumber: 2),
  ];

  Future<FakeMediarrApiClient> pumpMusic(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FakeMediarrApiClient()
      ..musicArtistsReturn = artists
      ..musicAlbumsReturn = albums
      ..musicTracksReturn = tracks;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: MusicLibraryScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
    return api;
  }

  /// Tap a section chip (the chips are focusable Select targets too).
  Future<void> tapSection(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
  }

  testWidgets('the header count follows the tab', (tester) async {
    await pumpMusic(tester);
    expect(find.text('3 artists'), findsOneWidget);

    await tapSection(tester, 'Albums');
    expect(find.text('3 albums'), findsOneWidget,
        reason: 'The header must not keep saying "3 artists" on Albums.');
    expect(find.text('3 artists'), findsNothing);
  });

  testWidgets('album tiles show the artist, an opaque caption and initials covers',
      (tester) async {
    await pumpMusic(tester);
    await tapSection(tester, 'Albums');

    // Artist names distinguish the three "Unknown Album" tiles.
    expect(find.text('Iron Maiden'), findsOneWidget);
    expect(find.text('Megadeth'), findsOneWidget);
    expect(find.text('Metallica'), findsOneWidget);

    // Generated covers: initial(s) instead of a grey disc-only placeholder.
    expect(find.text('IM'), findsOneWidget);
    expect(find.text('M'), findsNWidgets(2));
    expect(find.byIcon(Icons.album), findsNWidgets(3));

    // The caption is opaque, so the focus glow can no longer tint it purple.
    final tile = tester.widget<DecoratedBox>(find.byKey(const ValueKey('album-card-135')));
    final decoration = tile.decoration as BoxDecoration;
    expect(decoration.color, const Color(0xFF111827),
        reason: 'The album tile has an opaque card background.');
  });

  testWidgets('Songs loads the whole library, says so, and explains the played check',
      (tester) async {
    final api = await pumpMusic(tester);
    await tapSection(tester, 'Songs');

    expect(api.lastMusicTracksLimit, 500,
        reason: 'The old 200-row page silently hid 264 songs.');
    expect(find.text('2 songs'), findsOneWidget,
        reason: 'The header is song-aware on the Songs tab.');
    expect(find.text('Songs · 2'), findsOneWidget,
        reason: 'All songs loaded: no misleading "200 of 464".');
    expect(find.textContaining('of 2'), findsNothing);
    expect(find.text('played'), findsOneWidget,
        reason: 'The green check on a played track needs a legend.');
  });
}
