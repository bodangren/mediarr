import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediarr_client/features/music/music_library_screen.dart';
import 'package:mediarr_client/features/music/music_resume_store.dart';
import 'package:mediarr_client/shared/models/music.dart';
import 'package:mediarr_client/shared/services/api_client.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fakes/fake_api_client.dart';

/// UI review 2026-12-17: the Music screen opened with a focused
/// "Continue listening · Rock You Like a Hurricane — at 0:00" banner. A fresh
/// start (or a finished track) is not a resume; a real position is.
void main() {
  String snapshotJson(int positionSeconds, {int durationSeconds = 281}) {
    final snapshot = MusicResumeSnapshot(
      tracks: [
        MusicTrack(
          id: 1,
          title: 'Rock You Like a Hurricane',
          albumId: 1,
          artistId: 1,
          durationSeconds: durationSeconds,
        ),
      ],
      index: 0,
      position: Duration(seconds: positionSeconds),
      savedAt: DateTime(2026, 12, 17),
    );
    return encodeMusicResumeJson(snapshot);
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FakeMediarrApiClient()
      ..musicArtistsReturn = const [
        MusicArtist(id: 1, name: 'Scorpions', albumCount: 1, trackCount: 5),
      ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWith((ref) => api)],
        child: const MaterialApp(home: MusicLibraryScreen()),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  testWidgets('a zero-position snapshot is not offered as a resume', (tester) async {
    SharedPreferences.setMockInitialValues({
      MusicResumeStore.storageKey: snapshotJson(0),
    });
    await pump(tester);
    expect(find.textContaining('Continue listening'), findsNothing);
    // First artist still gets focus when there is no resume banner.
    expect(find.text('Scorpions'), findsWidgets);
  });

  testWidgets('a finished track (>= 90 %) is not offered as a resume', (tester) async {
    SharedPreferences.setMockInitialValues({
      MusicResumeStore.storageKey: snapshotJson(260),
    });
    await pump(tester);
    expect(find.textContaining('Continue listening'), findsNothing);
  });

  testWidgets('a real position shows elapsed / total and a progress bar',
      (tester) async {
    SharedPreferences.setMockInitialValues({
      MusicResumeStore.storageKey: snapshotJson(102),
    });
    await pump(tester);
    expect(
      find.textContaining('Rock You Like a Hurricane — 1:42 / 4:41'),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsWidgets);
  });
}
