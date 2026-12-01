import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/services/favorites_store.dart';
import 'package:harmony/src/services/local_music_service.dart';
import 'package:harmony/src/services/playlists_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('device folder covers persist by folder path across scans', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('harmony_folder_cover_');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });
    final folderPath = p.join(root.path, 'Album');
    await Directory(folderPath).create();

    final service = LocalMusicService.forTesting([root.path]);
    await service.scan();
    await service.updateFolderCover(folderPath, coverPath: '/covers/album.png');

    final reloadedService = LocalMusicService.forTesting([root.path]);
    await reloadedService.scan();

    final folder = reloadedService.folderPlaylists.value.single;
    expect(folder.path, folderPath);
    expect(folder.coverPath, '/covers/album.png');
  });

  test('scans folders as playlists and includes nested tracks', () async {
    final root = await Directory.systemTemp.createTemp('harmony_music_');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    final albumPath = p.join(root.path, 'Album');
    final nestedPath = p.join(albumPath, 'Disc 2');
    final emptyPath = p.join(root.path, 'Empty');
    await Directory(nestedPath).create(recursive: true);
    await Directory(emptyPath).create();
    await File(p.join(albumPath, 'first.mp3')).writeAsBytes([0]);
    await File(p.join(nestedPath, 'second.mp3')).writeAsBytes([0]);
    final looseTrackPath = p.join(root.path, 'loose.mp3');
    await File(looseTrackPath).writeAsBytes([0]);

    final service = LocalMusicService.forTesting([root.path]);
    final libraryTracks = await service.scan();
    final folders = service.folderPlaylists.value;

    expect(folders.map((folder) => folder.name), ['Album', 'Empty']);
    expect(
      folders.singleWhere((folder) => folder.name == 'Album').tracks,
      hasLength(2),
    );
    expect(
      folders.singleWhere((folder) => folder.name == 'Empty').tracks,
      isEmpty,
    );
    expect(libraryTracks, hasLength(3));
    expect(
      folders
          .expand((folder) => folder.tracks)
          .any((track) => track.path == looseTrackPath),
      isFalse,
    );
  });

  test('moves tracks to the Local playlist folder', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('harmony_move_local_');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    final albumPath = p.join(root.path, 'Album');
    final localPath = p.join(root.path, 'LOCAL');
    await Directory(albumPath).create();
    await Directory(localPath).create();
    final albumTrackPath = p.join(albumPath, 'from_album.mp3');
    final localTrackPath = p.join(localPath, 'already_local.mp3');
    await File(albumTrackPath).writeAsBytes([1]);
    await File(localTrackPath).writeAsBytes([2]);

    final service = LocalMusicService.forTesting([root.path]);
    final tracks = await service.scan();
    final movedTrack = await service.moveTrackToLocal(
      tracks.singleWhere((track) => track.path == albumTrackPath),
    );

    expect(movedTrack?.path, p.join(localPath, 'from_album.mp3'));
    expect(await File(albumTrackPath).exists(), isFalse);
    expect(await File(movedTrack!.path).exists(), isTrue);
    expect(
      (await service.scanLocalTracks()).map((track) => p.basename(track.path)),
      containsAll(['already_local.mp3', 'from_album.mp3']),
    );
    expect(
      service.folderPlaylists.value
          .singleWhere((folder) => folder.name == 'Album')
          .tracks,
      isEmpty,
    );
    expect(
      service.folderPlaylists.value.any((folder) => folder.name == 'LOCAL'),
      isFalse,
    );
  });

  test(
    'moves a Favorites track to Local when adding it to a playlist',
    () async {
      SharedPreferences.setMockInitialValues({});
      final root = await Directory.systemTemp.createTemp('harmony_favorites_');
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });

      final favoritesPath = p.join(root.path, 'FAVORITES');
      await Directory(favoritesPath).create();
      final sourcePath = p.join(favoritesPath, 'song.mp3');
      await File(sourcePath).writeAsBytes([0]);

      final service = LocalMusicService.forTesting([root.path]);
      final tracks = await service.scan();
      final track = tracks.single;
      final favorites = FavoritesStore.instance;
      await favorites.ready;
      expect(favorites.isFavorite(track), isTrue);

      final playlists = PlaylistsStore.instance;
      await playlists.ready;
      final playlistName = 'Favorites test ${root.path}';
      playlists.add(playlistName);
      addTearDown(() => playlists.remove(playlistName));
      final preparedTrack = await service.prepareTrackForPlaylistAddition(
        track,
      );
      playlists.addTrack(playlistName, preparedTrack);

      expect(preparedTrack.path, p.join(root.path, 'LOCAL', 'song.mp3'));
      expect(await File(sourcePath).exists(), isFalse);
      expect(await File(preparedTrack.path).exists(), isTrue);
      expect(favorites.isFavorite(preparedTrack), isTrue);
      expect(playlists.tracksOf(playlistName), [preparedTrack]);
    },
  );

  test('unliking an automatic favorite moves it out of Favorites', () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('harmony_unfavorite_');
    addTearDown(() async {
      if (await root.exists()) await root.delete(recursive: true);
    });

    final favoritesPath = p.join(root.path, 'FAVORITES');
    await Directory(favoritesPath).create();
    final sourcePath = p.join(favoritesPath, 'song.mp3');
    await File(sourcePath).writeAsBytes([0]);

    final service = LocalMusicService.forTesting([root.path]);
    final track = (await service.scan()).single;
    final favorites = FavoritesStore.instance;
    await favorites.ready;
    expect(favorites.isFavorite(track), isTrue);

    await service.toggleFavorite(track);

    expect(favorites.isFavorite(track), isFalse);
    expect(await File(sourcePath).exists(), isFalse);
    expect(await File(p.join(root.path, 'LOCAL', 'song.mp3')).exists(), isTrue);
  });

  test(
    'unliking a favorite already in Local removes its folder association',
    () async {
      SharedPreferences.setMockInitialValues({});
      final root = await Directory.systemTemp.createTemp(
        'harmony_unfavorite_local_',
      );
      addTearDown(() async {
        if (await root.exists()) await root.delete(recursive: true);
      });

      final favoritesPath = p.join(root.path, 'FAVORITES');
      await Directory(favoritesPath).create();
      final sourcePath = p.join(favoritesPath, 'song.mp3');
      await File(sourcePath).writeAsBytes([0]);

      final service = LocalMusicService.forTesting([root.path]);
      final track = (await service.scan()).single;
      final favorites = FavoritesStore.instance;
      await favorites.ready;
      final localTrack = await service.prepareTrackForPlaylistAddition(track);
      expect(favorites.isFavorite(localTrack), isTrue);

      await service.toggleFavorite(localTrack);

      expect(favorites.isFavorite(localTrack), isFalse);
      expect(await File(localTrack.path).exists(), isTrue);
      expect(await File(sourcePath).exists(), isFalse);
    },
  );
}
