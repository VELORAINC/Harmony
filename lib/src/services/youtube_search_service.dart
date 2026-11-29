import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

import '../models/yt_track.dart';
import 'track_text_cleaner.dart';

class YouTubeSearchService {
  YouTubeSearchService._();
  static final instance = YouTubeSearchService._();
  String? lastError;

  static const _modulePath =
      '/home/saaarmyx/Desktop/NexoraLabsCo/Modules/harmony-search/search.py';
  static const _ytMusicModulePath =
      '/home/saaarmyx/Desktop/NexoraLabsCo/Modules/harmony-music-search/search.py';

  Future<List<YtTrack>> _searchYtMusicHttp(
    String query, {
    int limit = 20,
  }) async {
    try {
      final uri = Uri.parse(
        'https://music.youtube.com/youtubei/v1/search?alt=json&key=AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30',
      );
      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20240101.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'query': query,
        'params': 'EgWKAQIIAWoMEAMQBBAJEAoQBQ%3D%3D',
      });
      final res = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Origin': 'https://music.youtube.com',
          'Referer':
              'https://music.youtube.com/search?q=${Uri.encodeComponent(query)}',
        },
        body: body,
      );
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body);
      final out = <YtTrack>[];
      void walk(dynamic node) {
        if (node is Map) {
          if (node.containsKey('musicResponsiveListItemRenderer')) {
            final it = node['musicResponsiveListItemRenderer'] as Map;
            final vid = _extractVid(it);
            if (vid != null && vid.isNotEmpty) {
              final type = _extractType(it).toLowerCase();
              if (type == 'video' || type == 'episode')
                return; // skip videos/episodes
              final title = _extractTitle(it);
              final artist = _extractArtist(it);
              final thumb = _extractThumb(it, vid);
              final dur = _extractDuration(it);
              out.add(
                YtTrack(
                  id: vid,
                  title: TrackTextCleaner.cleanTitle(title),
                  artist: TrackTextCleaner.cleanArtist(artist),
                  thumbnailUrl: thumb,
                  durationSeconds: dur,
                ),
              );
            }
          }
          for (final v in node.values) {
            walk(v);
          }
        } else if (node is List) {
          for (final v in node) {
            walk(v);
          }
        }
      }

      walk(data);
      final seen = <String>{};
      final deduped = out.where((t) => seen.add(t.id)).toList();
      if (deduped.length > limit) return deduped.sublist(0, limit);
      return deduped;
    } catch (e) {
      lastError = 'HTTP: $e';
      return [];
    }
  }

  String? _extractVid(Map it) {
    try {
      return it['overlay']?['musicItemThumbnailOverlayRenderer']?['content']?['musicPlayButtonRenderer']?['playNavigationEndpoint']?['watchEndpoint']?['videoId']
          ?.toString();
    } catch (_) {
      return null;
    }
  }

  String _extractTitle(Map it) {
    try {
      final fc = it['flexColumns'] as List?;
      if (fc != null && fc.isNotEmpty) {
        final runs =
            fc[0]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
                as List?;
        if (runs != null)
          return runs.map((r) => r['text']?.toString() ?? '').join();
      }
    } catch (_) {}
    return '';
  }

  String _extractType(Map it) {
    try {
      final fc = it['flexColumns'] as List?;
      if (fc != null && fc.length > 1) {
        final runs =
            fc[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
                as List?;
        if (runs != null) {
          final text = runs.map((r) => r['text']?.toString() ?? '').join();
          final parts = text.split('•');
          if (parts.isNotEmpty) return parts.first.trim();
        }
      }
    } catch (_) {}
    return '';
  }

  String _extractArtist(Map it) {
    try {
      final fc = it['flexColumns'] as List?;
      if (fc != null && fc.length > 1) {
        final runs =
            fc[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
                as List?;
        if (runs != null) {
          final text = runs.map((r) => r['text']?.toString() ?? '').join();
          final parts = text.split('•');
          final knownTypes = {
            'song',
            'video',
            'single',
            'album',
            'ep',
            'artist',
            'episode',
          };
          for (final p in parts) {
            final t = p.trim();
            if (t.isEmpty) continue;
            final low = t.toLowerCase();
            if (knownTypes.contains(low)) continue;
            if (low.contains('views')) continue;
            if (RegExp(r'^\d+:\d+').hasMatch(t)) continue;
            return t;
          }
        }
      }
    } catch (_) {}
    return '';
  }

  int _extractDuration(Map it) {
    try {
      final fc = it['flexColumns'] as List?;
      if (fc != null && fc.length > 1) {
        final runs =
            fc[1]?['musicResponsiveListItemFlexColumnRenderer']?['text']?['runs']
                as List?;
        if (runs != null) {
          final text = runs.map((r) => r['text']?.toString() ?? '').join();
          final parts = text.split('•');
          for (final p in parts.reversed) {
            final t = p.trim();
            final m = RegExp(r'^(\d+):(\d{2})(?::(\d{2}))?$').firstMatch(t);
            if (m != null) {
              final a = int.parse(m.group(1)!);
              final b = int.parse(m.group(2)!);
              if (m.group(3) != null) {
                final c = int.parse(m.group(3)!);
                return a * 3600 + b * 60 + c;
              }
              return a * 60 + b;
            }
          }
        }
      }
    } catch (_) {}
    return 0;
  }

  String? _extractThumb(Map it, String vid) {
    try {
      final thumbs =
          it['thumbnail']?['musicThumbnailRenderer']?['thumbnail']?['thumbnails']
              as List?;
      if (thumbs != null && thumbs.isNotEmpty) {
        // Pick the highest-resolution thumbnail (prefer square album/artist art).
        final best = thumbs.reduce((a, b) {
          final aa = (a['width'] as num? ?? 0) * (a['height'] as num? ?? 0);
          final bb = (b['width'] as num? ?? 0) * (b['height'] as num? ?? 0);
          return aa >= bb ? a : b;
        });
        final url = best['url']?.toString();
        if (url != null && url.isNotEmpty) {
          return url;
        }
      }
    } catch (_) {}
    return 'https://i.ytimg.com/vi/$vid/hqdefault.jpg';
  }

  Future<int> fetchDuration(String videoId) async {
    try {
      final uri = Uri.parse(
        'https://music.youtube.com/youtubei/v1/player?alt=json&key=AIzaSyC9XL3ZjWddXya6X74dJoCTL-WEYFDNX30',
      );
      final body = jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': '1.20240101.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'videoId': videoId,
      });
      final res = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
          'Origin': 'https://music.youtube.com',
        },
        body: body,
      );
      if (res.statusCode != 200) return 0;
      final data = jsonDecode(res.body);
      final vd = data['videoDetails'];
      final len = vd?['lengthSeconds'];
      return int.tryParse(len?.toString() ?? '') ?? 0;
    } catch (_) {
      return 0;
    }
  }

  Future<List<YtTrack>> search(String query, {int limit = 20}) async {
    final combined = <YtTrack>[];
    final seen = <String>{};
    void addAll(Iterable<YtTrack> list) {
      for (final t in list) {
        if (t.id.isEmpty) continue;
        if (seen.add(t.id)) combined.add(t);
      }
    }

    // 1) YouTube Music HTTP API (best metadata/covers).
    final httpRes = await _searchYtMusicHttp(query, limit: limit);
    addAll(httpRes);

    // 2) YouTube Music Python module (desktop fallback).
    final ytModule = File(_ytMusicModulePath);
    if (ytModule.existsSync()) {
      try {
        final res = await Process.run('python3', [
          ytModule.path,
          query,
          '$limit',
        ]);
        if (res.exitCode == 0) {
          final data = jsonDecode(res.stdout as String) as List;
          final out = data
              .map(
                (e) => YtTrack(
                  id: e['id']?.toString() ?? '',
                  title: TrackTextCleaner.cleanTitle(
                    e['title']?.toString() ?? '',
                  ),
                  artist: TrackTextCleaner.cleanArtist(
                    e['artist']?.toString() ?? '',
                  ),
                  thumbnailUrl: e['thumbnailUrl']?.toString(),
                  durationSeconds: (e['durationSeconds'] as num?)?.toInt() ?? 0,
                ),
              )
              .where((t) => t.id.isNotEmpty)
              .toList();
          addAll(out);
        }
      } catch (_) {}
    }

    // 3) youtube_explode_dart (more results, incl. non-music).
    try {
      final yt = YoutubeExplode();
      final results = await yt.search.search(query);
      final out = <YtTrack>[];
      for (final v in results) {
        if (out.length >= limit) break;
        out.add(
          YtTrack(
            id: v.id.value,
            title: TrackTextCleaner.cleanTitle(v.title),
            artist: TrackTextCleaner.cleanArtist(v.author),
            thumbnailUrl: v.thumbnails.highResUrl,
            durationSeconds: v.duration?.inSeconds ?? 0,
          ),
        );
      }
      yt.close();
      addAll(out);
    } catch (_) {}

    if (combined.isNotEmpty) {
      lastError = null;
      if (combined.length > limit * 2) return combined.sublist(0, limit * 2);
      return combined;
    }
    lastError = lastError ?? 'Sin resultados';

    // Fallback: scrape YouTube search results.
    try {
      final uri = Uri.parse(
        'https://www.youtube.com/results?search_query=${Uri.encodeComponent(query)}',
      );
      final res = await http.get(uri, headers: {'User-Agent': 'Mozilla/5.0'});
      if (res.statusCode == 200) {
        final html = res.body;
        final reg = RegExp(
          r'"videoId":"([A-Za-z0-9_-]{11})".*?"title":\{"runs":\[\{"text":"([^"]+)"',
          dotAll: true,
        );
        final matches = reg.allMatches(html);
        final seen = <String>{};
        final out = <YtTrack>[];
        for (final m in matches) {
          final id = m.group(1)!;
          if (!seen.add(id)) continue;
          final title = m.group(2)!;
          out.add(
            YtTrack(
              id: id,
              title: TrackTextCleaner.cleanTitle(title),
              artist: '',
              thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
              durationSeconds: 0,
            ),
          );
          if (out.length >= limit) break;
        }
        if (out.isNotEmpty) return out;
      }
    } catch (_) {}

    // Optional desktop module fallback.
    final module = File(_modulePath);
    if (module.existsSync()) {
      try {
        final res = await Process.run('python3', [
          module.path,
          query,
          '$limit',
        ]);
        if (res.exitCode == 0) {
          final data = jsonDecode(res.stdout as String) as List;
          return data
              .map(
                (e) => YtTrack(
                  id: e['id']?.toString() ?? '',
                  title: TrackTextCleaner.cleanTitle(
                    e['title']?.toString() ?? '',
                  ),
                  artist: TrackTextCleaner.cleanArtist(
                    e['artist']?.toString() ?? '',
                  ),
                  thumbnailUrl: e['thumbnailUrl']?.toString(),
                  durationSeconds: 0,
                ),
              )
              .toList();
        }
      } catch (_) {}
    }
    return [];
  }
}
