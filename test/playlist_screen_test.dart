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
}
