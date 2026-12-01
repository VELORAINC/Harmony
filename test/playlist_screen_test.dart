import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/services/playlists_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('adds a playlist track to a different playlist from its row', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlaylistsStore.instance;
    await store.ready;
    store.add('Origen');
    store.add('Destino');
    const track = LocalTrack(
      path: '/music/song.mp3',
      title: 'Canción',
      artist: 'Artista',
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: PlaylistScreen(
          title: 'Origen',
          tracks: [track],
          showMiniPlayer: false,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final addButton = find.byTooltip('Add to another playlist');
    await tester.ensureVisible(addButton);
    await tester.tap(addButton);
    await tester.pumpAndSettle();

    final bottomSheet = find.byType(BottomSheet);
    expect(
      find.descendant(of: bottomSheet, matching: find.text('Origen')),
      findsNothing,
    );
    await tester.tap(
      find.descendant(of: bottomSheet, matching: find.text('Destino')),
    );
    await tester.pumpAndSettle();

    expect(store.tracksOf('Destino'), [track]);
    expect(store.tracksOf('Origen'), isEmpty);
  });

  testWidgets('swiping a playlist track removes its row', (
    WidgetTester tester,
  ) async {
    const track = LocalTrack(
      path: '/music/song.mp3',
      title: 'Canción',
      artist: 'Artista',
    );
    final dismissedTracks = <LocalTrack>[];

    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistScreen(
          title: 'Mi playlist',
          tracks: const [track],
          showMiniPlayer: false,
          onTrackDismissed: (dismissedTrack) async {
            dismissedTracks.add(dismissedTrack);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dismissible = find.byType(Dismissible);
    expect(dismissible, findsOneWidget);
    await tester.ensureVisible(dismissible);
    await tester.drag(dismissible, const Offset(-500, 0));
    await tester.pumpAndSettle();

    expect(dismissedTracks, [track]);
    expect(find.text('No tracks'), findsOneWidget);
  });

  testWidgets('swiping a track from left to right queues it next', (
    WidgetTester tester,
  ) async {
    const track = LocalTrack(
      path: '/music/song.mp3',
      title: 'Canción',
      artist: 'Artista',
    );
    final queuedTracks = <LocalTrack>[];

    await tester.pumpWidget(
      MaterialApp(
        home: PlaylistScreen(
          title: 'Mi playlist',
          tracks: const [track],
          showMiniPlayer: false,
          onTrackQueuedNext: (queuedTrack) async {
            queuedTracks.add(queuedTrack);
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    final dismissible = find.byType(Dismissible);
    await tester.ensureVisible(dismissible);
    await tester.drag(dismissible, const Offset(500, 0));
    await tester.pumpAndSettle();

    expect(queuedTracks, [track]);
    expect(find.text('Canción'), findsOneWidget);
    expect(find.text('No tracks'), findsNothing);
  });

  testWidgets(
    'Local playlist tracks can be queued next without being removed',
    (WidgetTester tester) async {
      const track = LocalTrack(
        path: '/music/song.mp3',
        title: 'Canción',
        artist: 'Artista',
      );

      final queuedTracks = <LocalTrack>[];

      await tester.pumpWidget(
        MaterialApp(
          home: PlaylistScreen(
            title: 'Local',
            tracks: const [track],
            showMiniPlayer: false,
            onTrackQueuedNext: (queuedTrack) async {
              queuedTracks.add(queuedTrack);
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final dismissible = find.byType(Dismissible);
      expect(dismissible, findsOneWidget);
      await tester.ensureVisible(dismissible);
      await tester.drag(dismissible, const Offset(500, 0));
      await tester.pumpAndSettle();

      expect(queuedTracks, [track]);
      expect(find.text('Canción'), findsOneWidget);
    },
  );
}
