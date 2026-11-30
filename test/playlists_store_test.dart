import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/playlists_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('keeps a playlist created while stored playlists are loading', () async {
    SharedPreferences.setMockInitialValues({
      'harmony_playlists_store': jsonEncode({
        'playlists': [
          {'name': 'Saved playlist', 'color': Colors.blue.toARGB32()},
        ],
        'tracks': {},
      }),
    });
    final store = PlaylistsStore.instance;
    store.add('Created during load');

    await store.ready;

    expect(
      store.playlists.value.any((entry) => entry.name == 'Created during load'),
      isTrue,
    );
  });

  test(
    'playlist covers persist and deletion removes associated tracks',
    () async {
      SharedPreferences.setMockInitialValues({
        'harmony_playlists_store': jsonEncode({
          'playlists': [
            {'name': 'Legacy duplicates', 'color': Colors.blue.toARGB32()},
          ],
          'tracks': {
            'Legacy duplicates': [
              {
                'path': '/storage/emulated/0/Music/legacy.mp3',
                'title': 'Legacy',
                'artist': 'Artist',
              },
              {
                'path': '/sdcard/Music/legacy.mp3',
                'title': 'Legacy',
                'artist': 'Artist',
              },
            ],
          },
        }),
      });
      final store = PlaylistsStore.instance;
      await store.ready;

      expect(store.tracksOf('Legacy duplicates'), hasLength(1));
      final migratedStore = jsonDecode(
        (await SharedPreferences.getInstance()).getString(
          'harmony_playlists_store',
        )!,
      ) as Map<String, dynamic>;
      expect(
        (migratedStore['tracks'] as Map)['Legacy duplicates'],
        hasLength(1),
      );

      const name = 'Cover lifecycle test';
      store.add(name);
      store.addTrack(
        name,
        const LocalTrack(
          path: '/music/song.mp3',
          title: 'Song',
          artist: 'Artist',
        ),
      );
      await store.updateCover(name, coverPath: '/covers/custom.png');

      final entry = store.playlists.value.singleWhere(
        (item) => item.name == name,
      );
      expect(entry.coverPath, '/covers/custom.png');
      final preferences = await SharedPreferences.getInstance();
      final savedStore = jsonDecode(
        preferences.getString('harmony_playlists_store')!,
      ) as Map<String, dynamic>;
      final savedPlaylist = (savedStore['playlists'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((item) => item['name'] == name);
      expect(savedPlaylist['coverPath'], '/covers/custom.png');

      store.remove(name);

      expect(store.playlists.value.any((item) => item.name == name), isFalse);
      expect(store.tracksOf(name), isEmpty);
    },
  );

  test(
    'does not add the same Android track through equivalent paths',
    () async {
      final store = PlaylistsStore.instance;
      await store.ready;

      const name = 'Equivalent path test';
      store.add(name);
      store.addTrack(
        name,
        const LocalTrack(
          path: '/storage/emulated/0/Music/song.mp3',
          title: 'Song',
          artist: 'Artist',
        ),
      );
      store.addTrack(
        name,
        const LocalTrack(
          path: '/sdcard/Music/song.mp3',
          title: 'Song',
          artist: 'Artist',
        ),
      );

      expect(store.tracksOf(name), hasLength(1));
    },
  );

  test('older playlist data loads without custom cover metadata', () {
    final entry = PlaylistEntry.fromJson({
      'name': 'Legacy',
      'color': Colors.blue.toARGB32(),
    });

    expect(entry.coverPath, isNull);
    expect(entry.coverData, isNull);
  });
}
