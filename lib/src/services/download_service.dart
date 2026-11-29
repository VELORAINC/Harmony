import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/local_track.dart';
import 'local_music_service.dart';

class DownloadService {
  DownloadService._();
  static final instance = DownloadService._();
  String? lastError;

  Future<Directory> _outputDir() async {
    String base;
    if (Platform.isAndroid) {
      base = '/storage/emulated/0/Music/Harmony';
    } else if (Platform.isWindows) {
      final user = Platform.environment['USERNAME'] ?? 'User';
      base = 'C:\\Users\\$user\\Music\\Harmony';
    } else {
      final user = Platform.environment['USER'] ?? 'user';
      base = '/home/$user/Music/Harmony';
      if (!Directory('/home/$user').existsSync()) {
        base = p.join(Directory.current.path, 'Music', 'Harmony');
      }
    }
    final dir = Directory(base);
    await dir.create(recursive: true);
    return dir;
  }

  String _safeName(String title) {
    final cleaned = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'track' : cleaned;
  }

  String? _videoId(LocalTrack track) {
    if (!track.path.startsWith('http')) return null;
    try {
      final uri = Uri.parse(track.path);
      if (uri.host.contains('youtube.com')) {
        if (uri.pathSegments.contains('embed')) return uri.pathSegments.last;
        return uri.queryParameters['v'];
      }
    } catch (_) {}
    return null;
  }

  bool _fileMatches(File f, LocalTrack t) {
    final name = p.basename(f.path).toLowerCase();
    final title = t.title.toLowerCase().trim();
    if (title.isEmpty) return false;
    if (name.contains(title)) return true;
    for (final w in title.split(RegExp(r'\s+'))) {
      if (w.length > 3 && name.contains(w)) return true;
    }
    return false;
  }

  Future<bool> isTrackDownloaded(LocalTrack track) async {
    if (!track.path.startsWith('http')) return true;
    final dir = await _outputDir();
    if (!dir.existsSync()) return false;
    final files = dir.listSync().whereType<File>().toList();
    return files.any((f) => _fileMatches(f, track));
  }

  Future<bool> isDownloaded(List<LocalTrack> tracks) async {
    if (tracks.isEmpty) return false;
    for (final t in tracks) {
      if (!await isTrackDownloaded(t)) return false;
    }
    return true;
  }

  Future<bool> downloadTrack(
    LocalTrack track, {
    void Function(double)? onProgress,
  }) async {
    if (!track.path.startsWith('http')) return true;
    if (await isTrackDownloaded(track)) return true;

    final id = _videoId(track);
    if (id == null || id.isEmpty) return false;

    final dir = await _outputDir();
    final safe = _safeName(track.title);
    final outPath = p.join(dir.path, '$safe.mp3');

    try {
      final yt = YoutubeExplode();
      final manifest = await yt.videos.streamsClient.getManifest(id);
      yt.close();

      // Prefer audio-only, then any audio stream.
      StreamInfo? chosen;
      if (manifest.audioOnly.isNotEmpty) {
        chosen = manifest.audioOnly.reduce(
          (a, b) => (a.bitrate.bitsPerSecond > b.bitrate.bitsPerSecond) ? a : b,
        );
      } else if (manifest.audio.isNotEmpty) {
        chosen = manifest.audio.reduce(
          (a, b) => (a.bitrate.bitsPerSecond > b.bitrate.bitsPerSecond) ? a : b,
        );
      } else if (manifest.muxed.isNotEmpty) {
        chosen = manifest.muxed.first;
      }
      if (chosen == null) {
        lastError = 'No audio stream found';
        return false;
      }

      final client = http.Client();
      final request = http.Request('GET', chosen.url);
      request.headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';
      request.headers['Accept'] = '*/*';
      request.headers['Accept-Language'] = 'en-US,en;q=0.9';
      request.headers['Range'] = 'bytes=0-';
      final req = await client.send(request);
      if (req.statusCode != 200 && req.statusCode != 206) {
        lastError = 'HTTP ${req.statusCode}';
        client.close();
        return false;
      }
      final total = req.contentLength ?? 0;
      int received = 0;
      final file = File(outPath);
      final sink = file.openWrite();
      await for (final chunk in req.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) onProgress?.call(received / total);
      }
      await sink.close();
      client.close();
      return true;
    } catch (e) {
      lastError = e.toString();
      return false;
    }
  }

  Future<int> downloadPlaylist(
    List<LocalTrack> tracks, {
    void Function(int done, int total)? onProgress,
  }) async {
    final pending = <LocalTrack>[];
    for (final t in tracks) {
      if (!await isTrackDownloaded(t)) pending.add(t);
    }
    if (pending.isEmpty) return 0;

    int done = 0;
    final total = pending.length;
    for (final t in pending) {
      final ok = await downloadTrack(t);
      if (ok) done++;
      onProgress?.call(done, total);
    }
    if (done > 0) unawaited(LocalMusicService.instance.refresh());
    return done;
  }
}
