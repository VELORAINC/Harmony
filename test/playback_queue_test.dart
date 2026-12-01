import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/playback_queue.dart';

void main() {
  const tracks = [
    LocalTrack(path: '/one', title: 'One', artist: 'Artist One'),
    LocalTrack(path: '/two', title: 'Two', artist: 'Artist Two'),
    LocalTrack(path: '/three', title: 'Three', artist: 'Artist Three'),
    LocalTrack(path: '/four', title: 'Four', artist: 'Artist Four'),
  ];

  test('starts a shuffled playlist at the first track in shuffled order', () {
    final selection = createPlaybackQueue(
      tracks,
      shuffle: true,
      random: Random(5),
    );

    expect(selection.startIndex, 0);
    expect(selection.tracks.map((track) => track.path), [
      '/four',
      '/two',
      '/one',
      '/three',
    ]);
  });

  test('shuffles tracks even when they all have the same artist', () {
    final sameArtistTracks = tracks
        .map(
          (track) => LocalTrack(
            path: track.path,
            title: track.title,
            artist: 'Same Artist',
          ),
        )
        .toList();
    final selection = createPlaybackQueue(
      sameArtistTracks,
      shuffle: true,
      random: Random(5),
    );

    expect(selection.tracks.first, isNot(sameArtistTracks.first));
  });

  test('keeps an explicitly selected track at the start when shuffled', () {
    final selection = createPlaybackQueue(
      tracks,
      shuffle: true,
      selectedTrack: tracks[1],
      random: Random(5),
    );

    expect(selection.tracks[selection.startIndex], tracks[1]);
  });

  test('preserves order and starts at the first track when shuffle is off', () {
    final selection = createPlaybackQueue(tracks, shuffle: false);

    expect(selection.startIndex, 0);
    expect(selection.tracks, tracks);
  });

  test('inserts a track immediately after the current track', () {
    final selection = insertTrackNext(tracks, 1, tracks[3]);

    expect(selection.startIndex, 1);
    expect(selection.tracks, [tracks[0], tracks[1], tracks[3], tracks[2]]);
  });

  test('moves an already queued track to immediately after current', () {
    final selection = insertTrackNext(tracks, 2, tracks[0]);

    expect(selection.startIndex, 1);
    expect(selection.tracks, [tracks[1], tracks[2], tracks[0], tracks[3]]);
  });

  test('does not duplicate the currently playing track', () {
    final selection = insertTrackNext(tracks, 1, tracks[1]);

    expect(selection.startIndex, 1);
    expect(selection.tracks, tracks);
  });

  test('forces the requested next track even when shuffle is enabled', () {
    final nextIndex = nextPlaybackIndex(
      tracks,
      0,
      shuffle: true,
      forcedNextTrackPath: tracks[2].path,
      random: Random(5),
    );

    expect(nextIndex, 2);
  });
}
