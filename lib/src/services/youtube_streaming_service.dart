import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/yt_track.dart';
import 'track_text_cleaner.dart';

class YouTubeStreamingService {
  YouTubeStreamingService._();
  static final instance = YouTubeStreamingService._();

  final Map<String, YtTrack> _cache = {};

  static const _modulePath =
      '/home/saaarmyx/Desktop/NexoraLabsCo/Modules/harmony-media-streaming/stream.py';
  static String get _serviceUrl {
    if (Platform.isAndroid) return 'http://192.168.1.54:8765/stream';
    return 'http://127.0.0.1:8765/stream';
  }

  Future<YtTrack?> resolve(YtTrack track) async {
    final key = track.id.isNotEmpty ? track.id : track.title;
    if (_cache.containsKey(key)) return _cache[key];

    // Try HTTP service first (works on Android if server reachable).
    try {
      final uri = Uri.parse('$_serviceUrl?query=${Uri.encodeComponent(key)}');
      final res = await http.get(uri);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final resolved = YtTrack(
          id: data['id']?.toString() ?? track.id,
          title: data['title']?.toString() ?? track.title,
          artist: data['artist']?.toString() ?? track.artist,
          thumbnailUrl: data['thumbnailUrl']?.toString() ?? track.thumbnailUrl,
          durationSeconds: (data['duration'] is num)
              ? (data['duration'] as num).toInt()
              : track.durationSeconds,
          streamUrl: data['streamUrl']?.toString(),
        );
        if (resolved.streamUrl != null) {
          _cache[key] = resolved;
          return resolved;
        }
      }
    } catch (_) {}

    final module = File(_modulePath);
    if (module.existsSync()) {
      try {
        final res = await Process.run('python3', [
          module.path,
          track.id.isNotEmpty ? track.id : track.title,
        ]);
        if (res.exitCode == 0) {
          final data = jsonDecode(res.stdout as String) as Map<String, dynamic>;
          final resolved = YtTrack(
            id: data['id']?.toString() ?? track.id,
            title: TrackTextCleaner.cleanTitle(
              data['title']?.toString() ?? track.title,
            ),
            artist: TrackTextCleaner.cleanArtist(
              data['artist']?.toString() ?? track.artist,
            ),
            thumbnailUrl:
                data['thumbnailUrl']?.toString() ?? track.thumbnailUrl,
            durationSeconds: (data['duration'] is num)
                ? (data['duration'] as num).toInt()
                : track.durationSeconds,
            streamUrl: data['streamUrl']?.toString(),
          );
          _cache[key] = resolved;
          return resolved;
        }
      } catch (_) {}
    }
    // Fallback: resolve stream URL via youtube_explode_dart (works on Android).
    try {
      final yt = YoutubeExplode();
      final manifest = await yt.videos.streams.getManifest(
        track.id.isNotEmpty ? track.id : track.title,
      );
      final audio = manifest.audioOnly.withHighestBitrate();
      final url = audio.url.toString();
      yt.close();
      if (url.isNotEmpty) {
        final resolved = YtTrack(
          id: track.id,
          title: track.title,
          artist: track.artist,
          thumbnailUrl: track.thumbnailUrl,
          durationSeconds: track.durationSeconds,
          streamUrl: url,
        );
        _cache[key] = resolved;
        return resolved;
      }
    } catch (_) {}

    return null;
  }
}
