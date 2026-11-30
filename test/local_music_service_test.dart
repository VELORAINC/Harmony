import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/services/local_music_service.dart';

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
}
