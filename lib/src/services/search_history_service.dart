import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/yt_track.dart';

class SearchHistoryService {
  SearchHistoryService._();
  static final instance = SearchHistoryService._();

  static const _key = 'search_history_tracks';

  Future<List<YtTrack>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      return list.whereType<Map>().map((e) => YtTrack(
            id: e['id']?.toString() ?? '',
            title: e['title']?.toString() ?? '',
            artist: e['artist']?.toString() ?? '',
            thumbnailUrl: e['thumbnailUrl']?.toString(),
            durationSeconds: (e['durationSeconds'] as num?)?.toInt() ?? 0,
          )).where((t) {
            if (t.id.isEmpty) return false;
            final a = t.artist.trim().toLowerCase();
            if (a.isEmpty || a == 'song' || a == 'video') return false;
            return true;
          }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> add(YtTrack track) async {
    final list = await load();
    list.removeWhere((t) => t.id == track.id);
    list.insert(0, track);
    if (list.length > 30) list.removeRange(30, list.length);
    await _save(list);
  }

  Future<void> remove(String id) async {
    final list = await load();
    list.removeWhere((t) => t.id == id);
    await _save(list);
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }

  Future<void> _save(List<YtTrack> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(list.map((t) => {
          'id': t.id,
          'title': t.title,
          'artist': t.artist,
          'thumbnailUrl': t.thumbnailUrl,
          'durationSeconds': t.durationSeconds,
        }).toList()));
  }
}
