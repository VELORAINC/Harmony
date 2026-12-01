import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/screens/one/playlist_screen.dart';
import 'package:harmony/src/screens/one/playlists_screen.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/playlists_store.dart';
import 'package:harmony/src/shared/widgets/playlist_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('long pressing a playlist asks before deleting it', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlaylistsStore.instance;
    await store.ready;
    const name = 'Long press test';
    store.add(name);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlaylistsScreen())),
    );
    await tester.pumpAndSettle();

    final playlistTile = find.byWidgetPredicate(
      (widget) => widget is GestureDetector && widget.onLongPress != null,
    );
    expect(playlistTile, findsOneWidget);

    await tester.longPress(playlistTile);
    await tester.pumpAndSettle();
    expect(find.text('Delete playlist'), findsOneWidget);

    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(store.playlists.value.any((entry) => entry.name == name), isFalse);
  });

  testWidgets('creates a playlist from the library screen', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlaylistsStore.instance;
    await store.ready;

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlaylistsScreen())),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('New playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Created in library');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();

    expect(
      store.playlists.value.any((entry) => entry.name == 'Created in library'),
      isTrue,
    );
    expect(find.text('Created in library'), findsOneWidget);
  });

  testWidgets('orders favorites, Local, and all other playlists by name', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = PlaylistsStore.instance;
    await store.ready;
    store.playlists.value = [
      const PlaylistEntry(name: 'Zulu', color: Colors.blue),
      const PlaylistEntry(name: 'Local', color: Colors.green),
      const PlaylistEntry(name: 'Charlie', color: Colors.orange),
      const PlaylistEntry(name: 'Alpha', color: Colors.purple),
    ];
    final service = LocalMusicService.instance;
    service.folderPlaylists.value = [
      DeviceFolderPlaylist(
        name: 'Bravo',
        path: '/music/Harmony/Bravo',
        tracks: const <LocalTrack>[],
      ),
    ];
    addTearDown(() {
      store.playlists.value = const [
        PlaylistEntry(name: 'Local', color: Colors.green),
      ];
      service.folderPlaylists.value = const [];
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    tester.view.physicalSize = const Size(600, 1500);
    tester.view.devicePixelRatio = 1;

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlaylistsScreen())),
    );
    await tester.pumpAndSettle();

    final favorites = tester.getTopLeft(
      find.byKey(const ValueKey('library-favorites')),
    );
    final local = tester.getTopLeft(
      find.byKey(const ValueKey('library-playlist-Local')),
    );
    final alpha = tester.getTopLeft(
      find.byKey(const ValueKey('library-playlist-Alpha')),
    );
    final bravo = tester.getTopLeft(
      find.byKey(const ValueKey('library-folder-Bravo')),
    );
    final charlie = tester.getTopLeft(
      find.byKey(const ValueKey('library-playlist-Charlie')),
    );
    final zulu = tester.getTopLeft(
      find.byKey(const ValueKey('library-playlist-Zulu')),
    );

    expect(favorites.dy, local.dy);
    expect(favorites.dx, lessThan(local.dx));
    expect(local.dy, lessThan(alpha.dy));
    expect(alpha.dy, bravo.dy);
    expect(alpha.dx, lessThan(bravo.dx));
    expect(bravo.dy, lessThan(charlie.dy));
    expect(charlie.dy, zulu.dy);
    expect(charlie.dx, lessThan(zulu.dx));
  });

  testWidgets('device folders open as editable-cover playlists', (
    WidgetTester tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final service = LocalMusicService.instance;
    service.folderPlaylists.value = [
      DeviceFolderPlaylist(
        name: 'Device Albums',
        path: '/music/Harmony/Device Albums',
        tracks: const <LocalTrack>[],
      ),
    ];
    addTearDown(() => service.folderPlaylists.value = const []);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: PlaylistsScreen())),
    );
    await tester.pumpAndSettle();

    final folderCover = find.byType(PlaylistArtwork);
    expect(folderCover, findsOneWidget);
    final folderTile = find
        .ancestor(of: folderCover, matching: find.byType(GestureDetector))
        .first;
    await tester.longPress(folderTile);
    await tester.pumpAndSettle();
    expect(find.text('Delete playlist'), findsNothing);

    await tester.tap(folderTile);
    await tester.pumpAndSettle();

    final playlist = tester.widget<PlaylistScreen>(find.byType(PlaylistScreen));
    expect(playlist.title, 'Device Albums');
    expect(playlist.canEditCover, isTrue);
    expect(playlist.tracks, isEmpty);
    expect(playlist.onTrackDismissed, isNotNull);
  });
}
