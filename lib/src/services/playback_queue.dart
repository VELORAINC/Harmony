import 'dart:math';

import 'package:harmony/src/models/local_track.dart';

class PlaybackQueueSelection {
  const PlaybackQueueSelection({
    required this.tracks,
    required this.startIndex,
    this.nextTrackPath,
  });

  final List<LocalTrack> tracks;
  final int startIndex;
  final String? nextTrackPath;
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

PlaybackQueueSelection insertTrackNext(
  List<LocalTrack> tracks,
  int currentIndex,
  LocalTrack track,
) {
  final queue = List<LocalTrack>.of(tracks);
  if (!isLocalTrackPath(track.path)) {
    return PlaybackQueueSelection(
      tracks: queue,
      startIndex: currentIndex.clamp(0, queue.isEmpty ? 0 : queue.length - 1),
    );
  }
  if (queue.isEmpty) {
    return PlaybackQueueSelection(tracks: [track], startIndex: 0);
  }

  var selectedIndex = currentIndex.clamp(0, queue.length - 1);
  final trackKey = trackPathKey(track.path);
  if (trackPathKey(queue[selectedIndex].path) == trackKey) {
    return PlaybackQueueSelection(tracks: queue, startIndex: selectedIndex);
  }

  final existingIndex = queue.indexWhere(
    (queuedTrack) => trackPathKey(queuedTrack.path) == trackKey,
  );
  if (existingIndex >= 0) {
    queue.removeAt(existingIndex);
    if (existingIndex < selectedIndex) selectedIndex--;
  }
  queue.insert(selectedIndex + 1, track);
  return PlaybackQueueSelection(
    tracks: queue,
    startIndex: selectedIndex,
    nextTrackPath: track.path,
  );
}

int nextPlaybackIndex(
  List<LocalTrack> tracks,
  int currentIndex, {
  required bool shuffle,
  String? forcedNextTrackPath,
  Random? random,
}) {
  if (tracks.isEmpty) return 0;
  final safeCurrentIndex = currentIndex.clamp(0, tracks.length - 1);
  if (tracks.length == 1) return safeCurrentIndex;

  if (forcedNextTrackPath != null) {
    final forcedIndex = tracks.indexWhere(
      (track) => trackPathKey(track.path) == trackPathKey(forcedNextTrackPath),
    );
    if (forcedIndex >= 0 && forcedIndex != safeCurrentIndex) return forcedIndex;
  }
  if (!shuffle) return (safeCurrentIndex + 1) % tracks.length;

  var nextIndex = safeCurrentIndex;
  final rng = random ?? Random();
  while (nextIndex == safeCurrentIndex) {
    nextIndex = rng.nextInt(tracks.length);
  }
  return nextIndex;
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
