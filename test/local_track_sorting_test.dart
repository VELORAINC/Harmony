import 'package:flutter_test/flutter_test.dart';
import 'package:harmony/src/models/local_track.dart';

void main() {
  group('sortTracksAlphabetically', () {
    test('sorts titles A to Z regardless of case or accents', () {
      const tracks = [
        LocalTrack(path: '/z', title: 'Zorro', artist: ''),
        LocalTrack(path: '/b', title: 'bravo', artist: ''),
        LocalTrack(path: '/a', title: 'Árbol', artist: ''),
        LocalTrack(path: '/n', title: 'Ñandú', artist: ''),
        LocalTrack(path: '/c', title: 'Casa', artist: ''),
      ];

      final sorted = sortTracksAlphabetically(tracks);

      expect(sorted.map((track) => track.title), [
        'Árbol',
        'bravo',
        'Casa',
        'Ñandú',
        'Zorro',
      ]);
    });

    test('uses the path to keep equal titles in a consistent order', () {
      const tracks = [
        LocalTrack(path: '/b', title: 'Música', artist: ''),
        LocalTrack(path: '/a', title: 'MUSICA', artist: ''),
      ];

      final sorted = sortTracksAlphabetically(tracks);

      expect(sorted.map((track) => track.path), ['/a', '/b']);
    });
  });

  test('sorts recently added tracks before older tracks', () {
    final oldTrack = LocalTrack(
      path: '/old',
      title: 'Older song',
      artist: '',
      modifiedAt: DateTime(2024),
    );
    final newTrack = LocalTrack(
      path: '/new',
      title: 'Newer song',
      artist: '',
      modifiedAt: DateTime(2025),
    );

    expect(sortTracksNewestFirst([oldTrack, newTrack]), [newTrack, oldTrack]);
  });
}
