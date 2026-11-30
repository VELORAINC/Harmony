import 'dart:math';

import 'package:harmony/src/models/local_track.dart';

class PlaybackQueueSelection {
  const PlaybackQueueSelection({
    required this.tracks,
    required this.startIndex,
  });

  final List<LocalTrack> tracks;
  final int startIndex;
}

PlaybackQueueSelection createPlaybackQueue(
  List<LocalTrack> tracks, {
  required bool shuffle,
  LocalTrack? selectedTrack,
  Random? random,
}) {
  var queue = tracks.where((track) => isLocalTrackPath(track.path)).toList();
  if (shuffle && queue.length > 1) {
    queue = _shuffleTracks(queue, random ?? Random());
  }
  var startIndex = selectedTrack == null
      ? 0
      : queue.indexWhere((track) => track.path == selectedTrack.path);
  if (startIndex < 0) startIndex = 0;
  return PlaybackQueueSelection(tracks: queue, startIndex: startIndex);
}

List<LocalTrack> _shuffleTracks(List<LocalTrack> tracks, Random random) {
  final byArtist = <String, List<LocalTrack>>{};
  for (final track in tracks) {
    byArtist.putIfAbsent(track.artist, () => []).add(track);
  }
  for (final list in byArtist.values) {
    list.shuffle(random);
  }
  final artists = byArtist.keys.toList()..shuffle(random);
  final result = <LocalTrack>[];
  final maxLen = byArtist.values
      .map((list) => list.length)
      .fold<int>(0, (a, b) => a > b ? a : b);
  for (int i = 0; i < maxLen; i++) {
    for (final artist in artists) {
      final list = byArtist[artist]!;
      if (i < list.length) result.add(list[i]);
    }
  }
  for (int i = 0; i < result.length; i++) {
    if (random.nextDouble() < 0.35 && i + 1 < result.length) {
      final j = (i + 1 + random.nextInt(2)).clamp(0, result.length - 1);
      final tmp = result[i];
      result[i] = result[j];
      result[j] = tmp;
    }
  }
  return result;
}
