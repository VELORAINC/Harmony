import 'dart:async';

import 'package:harmony/src/models/local_track.dart';
import 'package:harmony/src/services/player_service.dart';
import 'package:harmony/src/services/youtube_search_service.dart';


class RelatedTracksService {
  RelatedTracksService._();
  static final instance = RelatedTracksService._();

  final Set<String> _fetched = <String>{};

  Future<void> fetchAndEnqueue(LocalTrack track) async {
    final key = track.path.isNotEmpty ? track.path : track.title;
    if (!_fetched.add(key)) return;

    final query = track.artist.trim().isNotEmpty
        ? '${track.artist} ${track.title}'
        : track.title;
    if (query.trim().isEmpty) return;

    final results = await YouTubeSearchService.instance.search(query, limit: 10);
    if (results.isEmpty) return;

    final toAdd = <LocalTrack>[];
    for (final r in results) {
      if (toAdd.length >= 8) break;
      final candidatePath = 'https://www.youtube.com/watch?v=${r.id}';
      if (r.id.isNotEmpty && candidatePath == track.path) continue;
      if (r.title == track.title && r.artist == track.artist) continue;
      if (toAdd.any((t) => t.title == r.title && t.artist == r.artist)) continue;
      if (PlayerService.instance.queue.any((q) => q.title == r.title && q.artist == r.artist)) continue;
      toAdd.add(LocalTrack(
        path: 'https://www.youtube.com/watch?v=${r.id}',
        title: r.title,
        artist: r.artist,
        album: '',
        durationMs: r.durationSeconds * 1000,
        coverPath: r.thumbnailUrl,
      ));
    }
    if (toAdd.isNotEmpty) {
      PlayerService.instance.addToQueue(toAdd);
    }
  }
}